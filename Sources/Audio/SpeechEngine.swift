import Foundation
import Speech
import AVFoundation
import NaturalLanguage

enum Languages {
    static let supported: [Locale] = SFSpeechRecognizer.supportedLocales()
        .map { (locale: $0, name: displayName($0)) }
        .sorted { $0.name < $1.name }
        .map(\.locale)

    static func displayName(_ locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    static func shortCode(_ locale: Locale) -> String {
        (locale.language.languageCode?.identifier ?? locale.identifier).uppercased()
    }

    /// Detects the dominant language of a script and returns a supported recognition locale for it.
    static func detect(text: String) -> Locale {
        let fallback = supported.first { $0.identifier == Locale.current.identifier }
            ?? supported.first { $0.identifier.hasPrefix("en_US") || $0.identifier.hasPrefix("en-US") }
            ?? Locale(identifier: "en-US")
        let recognizer = NLLanguageRecognizer()
        // strip bracketed comments before detecting
        let clean = text.replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
        recognizer.processString(String(clean.prefix(4000)))
        guard let lang = recognizer.dominantLanguage?.rawValue else { return fallback }
        let code = String(lang.prefix(2))
        let candidates = supported.filter { $0.language.languageCode?.identifier == code }
        if candidates.isEmpty { return fallback }
        let region = Locale.current.region?.identifier
        return candidates.first { $0.region?.identifier == region } ?? candidates.first { fallback.identifier == $0.identifier } ?? candidates[0]
    }

    static func resolve(preference: String, text: String) -> Locale {
        preference == "auto" ? detect(text: text) : Locale(identifier: preference)
    }
}

enum SpeechPermissions {
    /// Only asks when macOS hasn't recorded a decision yet; otherwise answers immediately.
    static func request(_ done: @escaping (Bool, String?) -> Void) {
        if SFSpeechRecognizer.authorizationStatus() == .authorized,
           AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
            done(true, nil); return
        }
        SFSpeechRecognizer.requestAuthorization { status in
            AVCaptureDevice.requestAccess(for: .audio) { mic in
                DispatchQueue.main.async {
                    if status != .authorized {
                        done(false, "TelePrompter can't follow you without speech recognition. Turn it on under Privacy & Security in System Settings.")
                    } else if !mic {
                        done(false, "TelePrompter can't hear you yet. Turn on the microphone under Privacy & Security in System Settings.")
                    } else {
                        done(true, nil)
                    }
                }
            }
        }
    }

    static func requestMic(_ done: @escaping (Bool) -> Void) {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { done(true); return }
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { done(ok) } }
    }
}

/// Continuous speech recognition fed from AudioInput buffers. Restarts tasks automatically
/// (recognition tasks end after a pause or about a minute) and reports the running transcript as words.
final class SpeechEngine {
    var onWords: (([String], _ taskID: Int) -> Void)?
    var onError: ((String) -> Void)?

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var taskID = 0
    private var active = false
    private var failures = 0
    private let lock = NSLock()
    var contextualStrings: [String] = []

    func start(locale: Locale) {
        stop()
        recognizer = SFSpeechRecognizer(locale: locale)
        guard let recognizer, recognizer.isAvailable else {
            onError?("\(Languages.displayName(locale)) isn't ready on this Mac. Add it under Keyboard > Dictation in System Settings, then try again.")
            return
        }
        active = true
        failures = 0
        beginTask()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let r = request; lock.unlock()
        r?.append(buffer)
    }

    func stop() {
        active = false
        lock.lock()
        request?.endAudio()
        request = nil
        lock.unlock()
        task?.cancel()
        task = nil
    }

    private func beginTask() {
        guard active, let recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = Array(contextualStrings.prefix(100))
        lock.lock(); request = req; lock.unlock()
        taskID += 1
        let myID = taskID
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let words = result.bestTranscription.segments.map { $0.substring }
                DispatchQueue.main.async {
                    guard self.active, myID == self.taskID else { return }
                    self.failures = 0
                    self.onWords?(words, myID)
                }
            }
            if error != nil || (result?.isFinal ?? false) {
                DispatchQueue.main.async {
                    guard self.active, myID == self.taskID else { return }
                    if let error = error as NSError?, result == nil {
                        // 1110 = no speech detected; benign. Count other errors.
                        if error.code != 1110 && error.code != 216 && error.code != 301 { self.failures += 1 }
                    }
                    if self.failures >= 5 {
                        self.active = false
                        self.onError?("Listening stopped after several tries. Check your microphone, and that this language is added under Keyboard > Dictation in System Settings.")
                        return
                    }
                    self.lock.lock(); self.request?.endAudio(); self.lock.unlock()
                    DispatchQueue.main.asyncAfter(deadline: .now() + (self.failures > 0 ? 0.5 : 0.05)) { self.beginTask() }
                }
            }
        }
    }
}
