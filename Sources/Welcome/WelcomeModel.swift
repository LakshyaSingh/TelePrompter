import AppKit
import AVFoundation
import Combine
import Speech

/// The first launch: a hello, the two permissions, one line read out loud, and where the app lives.
final class WelcomeModel: ObservableObject {
    enum Step: Int { case hello, listen, read, home }
    enum Access { case unknown, on, off }

    @Published private(set) var step: Step = .hello
    @Published private(set) var microphone: Access = .unknown
    @Published private(set) var speech: Access = .unknown
    @Published private(set) var asking = false

    /// Words of the practice line already spoken.
    @Published private(set) var spoken = 0
    /// Something is in the way of the practice line, in words the reader can act on.
    @Published private(set) var hint: String?

    static let practice = Tokenizer.tokenize(practiceText)
    static let practiceText = "My voice moves the script. When I stop, it waits."
    static let practiceWords = practiceText.split(separator: " ").map(String.init)

    let audio = AudioInput()
    private let recognition = RecognitionEngine()
    private let matcher = VoiceMatcher(tokens: practice)
    private var aligner = TranscriptAligner()
    private var session = Int.min
    private var hintTimer: Timer?
    private var watchers = Set<AnyCancellable>()
    private let locale = Languages.detect(text: practiceText)

    var finishedReading: Bool { spoken >= Self.practiceWords.count }
    var allowed: Bool { microphone == .on && speech == .on }
    var refused: Bool { microphone == .off || speech == .off }

    init() {
        refreshAccess()
        recognition.contextualStrings = []
        recognition.onWords = { [weak self] words, id in self?.heard(words, session: id) }
        recognition.onError = { [weak self] message in self?.hint = message }
        audio.onBuffer = { [weak self] in self?.recognition.append($0) }
        audio.onRestart = { [weak self] in
            guard let self, self.step == .read, !self.finishedReading else { return }
            self.recognition.start(locale: self.locale)
        }
        audio.$lastError.compactMap { $0 }.sink { [weak self] in self?.hint = $0 }.store(in: &watchers)
        // Access may have been changed in System Settings
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refreshAccess() }.store(in: &watchers)
        PrefsStore.shared.$prefs.map(\.audioDeviceUID).removeDuplicates().dropFirst()
            .sink { [weak self] uid in
                guard let self, self.audio.isRunning else { return }
                self.hint = nil
                self.audio.start(deviceUID: uid)
                self.recognition.start(locale: self.locale)
                self.waitForVoice()
            }.store(in: &watchers)
        // A new Mac downloads the speech model on first use. Starting now means it's usually there in time.
        FastSpeechEngine.prepare(locale: locale)
    }

    // MARK: Moving on

    func next() {
        switch step {
        case .hello: go(to: allowed ? .read : .listen)
        case .listen: allowed ? go(to: .read) : ask()
        case .read: go(to: .home)
        case .home: break
        }
    }

    func skip() {
        go(to: .home)
    }

    func go(to new: Step) {
        guard new != step else { return }
        if step == .read { stopListening() }
        step = new
        if new == .read { startListening() }
    }

    // MARK: Permissions

    private func refreshAccess() {
        let mic = switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: Access.on
            case .notDetermined: Access.unknown
            default: Access.off
        }
        let rec = switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: Access.on
            case .notDetermined: Access.unknown
            default: Access.off
        }
        if mic != microphone { microphone = mic }
        if rec != speech { speech = rec }
        if step == .listen, allowed, !asking { continueSoon() }
    }

    /// macOS asks its two questions, one after the other.
    private func ask() {
        guard !asking else { return }
        asking = true
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
            DispatchQueue.main.async { self?.refreshAccess() }
            SFSpeechRecognizer.requestAuthorization { _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.asking = false
                    self.refreshAccess()
                    WelcomeWindowController.shared.comeForward()
                }
            }
        }
    }

    /// Leaves the two checkmarks up long enough to be seen.
    private func continueSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.step == .listen, self.allowed else { return }
            self.go(to: .read)
        }
    }

    // MARK: The practice line

    private func startListening() {
        spoken = 0
        hint = nil
        session = .min
        audio.start(deviceUID: PrefsStore.shared.prefs.audioDeviceUID)
        recognition.start(locale: locale)
        waitForVoice()
    }

    func stopListening() {
        hintTimer?.invalidate()
        recognition.stop()
        audio.stop()
    }

    private func waitForVoice() {
        hintTimer?.invalidate()
        hintTimer = Timer.scheduledTimer(withTimeInterval: 9, repeats: false) { [weak self] _ in
            guard let self, self.spoken == 0, self.hint == nil else { return }
            self.hint = FastSpeechEngine.isPreparing
                ? "Your Mac is still downloading its speech model. This happens once."
                : "I can't hear you yet. Try a little louder, or pick another microphone."
        }
    }

    func heard(_ words: [String], session id: Int) {
        guard step == .read, !finishedReading else { return }
        if id != session { session = id; aligner.reset(anchor: spoken) }
        let said = words.map(Tokenizer.normalize).filter { !$0.isEmpty }
        guard !said.isEmpty else { return }
        let position = aligner.align(said, matcher: matcher, range: 12, behind: 2)
        guard position > spoken else { return }
        spoken = position
        hint = nil
        if finishedReading {
            stopListening()
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    #if DEBUG || WELCOME_PREVIEW
    /// Shows a state without a microphone or macOS prompts.
    func preview(step: Step, microphone: Access = .unknown, speech: Access = .unknown, spoken: Int = 0, hint: String? = nil) {
        self.step = step; self.microphone = microphone; self.speech = speech; self.spoken = spoken; self.hint = hint
    }
    /// Listens to whatever is handed to `audio.onBuffer` instead of the microphone.
    func previewListening() { recognition.start(locale: locale) }
    #endif
}
