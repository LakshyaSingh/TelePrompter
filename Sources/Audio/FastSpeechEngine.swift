import Foundation
import Speech
import AVFoundation

/// Low-latency on-device transcription using SpeechAnalyzer + SpeechTranscriber (macOS 26).
/// Reports the running transcript of the session (finalized words + the live, still-changing words).
final class FastSpeechEngine {
    struct StartError: LocalizedError { let errorDescription: String? }

    var onWords: (([String], Int) -> Void)?
    var onFailure: ((String) -> Void)?
    var contextualStrings: [String] = []

    private var analyzer: SpeechAnalyzer?
    private var resultsTask: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?
    private let lock = NSLock()
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var targetFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var converterInput: AVAudioFormat?

    private var finalized: [String] = []
    private var volatile: [String] = []
    private var session = 0
    private var generation = 0

    /// The speech model is being downloaded. Main thread only.
    private(set) static var isPreparing = false

    /// Downloads the speech model ahead of time if this Mac doesn't have it.
    static func prepare(locale: Locale) {
        Task {
            guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return }
            let transcriber = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                                reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            guard await AssetInventory.status(forModules: [transcriber]) != .installed,
                  let request = try? await AssetInventory.assetInstallationRequest(supporting: [transcriber]) else { return }
            await MainActor.run { isPreparing = true }
            try? await request.downloadAndInstall()
            await MainActor.run { isPreparing = false }
        }
    }

    func start(locale: Locale) {
        stop()
        generation += 1
        let gen = generation
        let hints = Array(contextualStrings.prefix(100))
        setupTask = Task { [weak self] in
            do {
                guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
                    throw StartError(errorDescription: "Fast transcription doesn't support \(locale.identifier).")
                }
                let transcriber = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                                    reportingOptions: [.volatileResults, .fastResults],
                                                    attributeOptions: [])
                if await AssetInventory.status(forModules: [transcriber]) != .installed,
                   let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    try await request.downloadAndInstall()
                }
                let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
                let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(128))
                let analyzer = SpeechAnalyzer(modules: [transcriber],
                                              options: .init(priority: .userInitiated, modelRetention: .lingering))
                if !hints.isEmpty {
                    let ctx = AnalysisContext()
                    ctx.contextualStrings[.general] = hints
                    try? await analyzer.setContext(ctx)
                }
                try await analyzer.prepareToAnalyze(in: format)

                let stillCurrent = await MainActor.run { self?.generation == gen }
                guard stillCurrent, let self else { cont.finish(); await analyzer.cancelAndFinishNow(); return }

                self.lock.lock()
                self.targetFormat = format
                self.continuation = cont
                self.lock.unlock()
                await MainActor.run { self.analyzer = analyzer }

                self.resultsTask = Task { [weak self] in
                    do {
                        for try await result in transcriber.results {
                            let words = String(result.text.characters)
                                .split(whereSeparator: { $0.isWhitespace })
                                .map(String.init)
                            let isFinal = result.isFinal
                            await MainActor.run { self?.receive(words, final: isFinal, gen: gen) }
                        }
                    } catch {
                        await MainActor.run {
                            guard let self, self.generation == gen else { return }
                            self.onFailure?(error.localizedDescription)
                        }
                    }
                }
                try await analyzer.start(inputSequence: stream)
            } catch {
                await MainActor.run {
                    guard let self, self.generation == gen else { return }
                    self.onFailure?(error.localizedDescription)
                }
            }
        }
    }

    private func receive(_ words: [String], final: Bool, gen: Int) {
        guard gen == generation else { return }
        if final {
            finalized.append(contentsOf: words)
            volatile = []
            // keep sessions short so alignment stays cheap; the reader re-anchors on a new session
            if finalized.count > 160 {
                finalized.removeAll()
                session += 1
            }
        } else {
            volatile = words
        }
        onWords?(finalized + volatile, session)
    }

    /// Called from the audio thread with hardware-format buffers.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let cont = continuation, let target = targetFormat else { return }
        if converter == nil || converterInput != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converterInput = buffer.format
        }
        guard let converter else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, out.frameLength > 0 { cont.yield(AnalyzerInput(buffer: out)) }
    }

    func stop() {
        generation += 1
        lock.lock()
        continuation?.finish()
        continuation = nil
        targetFormat = nil
        converter = nil
        converterInput = nil
        lock.unlock()
        resultsTask?.cancel(); resultsTask = nil
        setupTask?.cancel(); setupTask = nil
        if let a = analyzer { Task { await a.cancelAndFinishNow() } }
        analyzer = nil
        finalized = []
        volatile = []
        session += 1
    }
}

/// Uses the fast engine when available and falls back to SFSpeechRecognizer otherwise.
final class RecognitionEngine {
    var onWords: (([String], Int) -> Void)?
    var onError: ((String) -> Void)?
    var contextualStrings: [String] = [] {
        didSet { fast.contextualStrings = contextualStrings; legacy.contextualStrings = contextualStrings }
    }

    private let fast = FastSpeechEngine()
    private let legacy = SpeechEngine()
    private var usingLegacy = false
    private var legacyLocales = Set<String>()

    init() {
        fast.onWords = { [weak self] w, s in self?.onWords?(w, s) }
        // keep legacy session ids distinct from fast ones
        legacy.onWords = { [weak self] w, s in self?.onWords?(w, 1_000_000 + s) }
        legacy.onError = { [weak self] m in self?.onError?(m) }
    }

    func start(locale: Locale) {
        stop()
        if legacyLocales.contains(locale.identifier) { startLegacy(locale); return }
        usingLegacy = false
        fast.onFailure = { [weak self] _ in
            guard let self else { return }
            self.legacyLocales.insert(locale.identifier)
            self.fast.stop()
            self.startLegacy(locale)
        }
        fast.start(locale: locale)
    }

    private func startLegacy(_ locale: Locale) {
        usingLegacy = true
        legacy.start(locale: locale)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        if usingLegacy { legacy.append(buffer) } else { fast.append(buffer) }
    }

    func stop() {
        fast.stop()
        legacy.stop()
    }
}
