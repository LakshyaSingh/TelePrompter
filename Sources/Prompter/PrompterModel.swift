import Foundation
import Combine

/// Central state for the open script: tokens, reading position, playback and recognition.
final class PrompterModel: ObservableObject {
    static let shared = PrompterModel()

    @Published private(set) var scriptID: UUID?
    @Published private(set) var rawText: String = ""
    @Published private(set) var text: String = ""
    @Published private(set) var textRevision = 0
    private(set) var tokens: [Token] = []
    private(set) var matcher = VoiceMatcher(tokens: [])

    /// Reading position in word space (index of the next matchable word to read). Fractional for smooth modes.
    /// Not @Published: the reader polls it every frame, and nothing else in the UI shows it.
    var wordPos: Double = 0
    /// Bumped when the view should jump without animation.
    @Published private(set) var snapRevision = 0

    @Published private(set) var isPlaying = false
    @Published var isEditing = false
    @Published private(set) var locale = Locale(identifier: "en-US")
    @Published private(set) var heardWords = ""
    @Published var errorMessage: String?
    @Published var isHovering = false
    @Published var userScrolling = false

    let audio = AudioInput()
    let progress = ReadingProgress()
    private let speech = RecognitionEngine()
    private var prefs: PrefsStore { .shared }
    private var cancellables = Set<AnyCancellable>()

    private var lastTaskID = -1
    private var aligner = TranscriptAligner()
    private var skipWords = 0          // transcript words spoken before the last manual position change
    private var lastSeenCount = 0
    private var commandChecked = 0
    private var pendingSkip = false
    private var gate = NoiseGate()
    private var pace = ReadingPace()
    private var lead = GlideLead()
    private var progressAge: TimeInterval = 0
    private var commandCooldown: Date = .distantPast
    private var lastShownCursor = -1

    private init() {
        speech.onWords = { [weak self] words, id in self?.handle(words: words, taskID: id) }
        speech.onError = { [weak self] msg in
            self?.errorMessage = msg
            self?.pause()
        }
        audio.onBuffer = { [weak self] buf in self?.speech.append(buf) }
        audio.onRestart = { [weak self] in
            // The audio format may have changed (e.g. Bluetooth hands-free); give recognition a fresh request.
            guard let self, self.isPlaying, self.mode == .voice else { return }
            self.lastTaskID = -1
            self.speech.start(locale: self.locale)
        }
        audio.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)

        // React to setting changes that affect an open session.
        prefs.$prefs
            .map { ($0.style.mode, $0.language, $0.audioDeviceUID) }
            .removeDuplicates { $0 == $1 }
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.settingsChanged() }
            }
            .store(in: &cancellables)
        prefs.$prefs.map(\.removeEmptyLines).removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.reloadText(keepPosition: true) } }
            .store(in: &cancellables)
    }

    var mode: ScrollingMode { prefs.style.mode }
    var hasScript: Bool { scriptID != nil }
    var atEnd: Bool { wordPos >= Double(max(0, matcher.words.count - 1)) }

    var statusText: String {
        if isEditing { return "editing" }
        switch mode {
        case .voice: return isPlaying ? "...listening" : "paused"
        case .sound: return isPlaying ? "listening" : "paused"
        case .constant: return isPlaying ? "playing" : "paused"
        }
    }

    // MARK: Opening

    func open(_ script: Script) {
        scriptID = script.id
        rawText = script.text
        if !script.isDemo { ScriptLibrary.shared.touch(id: script.id) }
        locale = Languages.resolve(preference: prefs.prefs.language, text: script.text)
        pace = ReadingPace()
        reloadText(keepPosition: false)
        isEditing = false
        errorMessage = nil
        play()
    }

    func close() {
        stopInputs()
        isPlaying = false
        isEditing = false
        scriptID = nil
    }

    private func reloadText(keepPosition: Bool) {
        let keep = wordPos
        text = Tokenizer.prepare(rawText, removeEmptyLines: prefs.prefs.removeEmptyLines)
        tokens = Tokenizer.tokenize(text)
        matcher = VoiceMatcher(tokens: tokens)
        speech.contextualStrings = HintWords.pick(from: text)
        wordPos = keepPosition ? min(keep, Double(max(0, matcher.words.count - 1))) : 0
        textRevision += 1
        snapRevision += 1
        lastTaskID = -1
    }

    // MARK: Playback

    func play() {
        guard hasScript, !isEditing else { return }
        if atEnd && mode != .voice { wordPos = 0; snapRevision += 1 }
        errorMessage = nil
        switch mode {
        case .voice:
            SpeechPermissions.request { [weak self] ok, msg in
                guard let self else { return }
                guard ok else { self.errorMessage = msg; self.isPlaying = false; return }
                self.startVoice()
            }
        case .sound:
            SpeechPermissions.requestMic { [weak self] ok in
                guard let self else { return }
                guard ok else {
                    self.errorMessage = "TelePrompter can't hear you yet. Turn on the microphone under Privacy & Security in System Settings."
                    return
                }
                self.speech.stop()
                self.audio.start(deviceUID: self.prefs.prefs.audioDeviceUID)
                self.isPlaying = true
            }
        case .constant:
            stopInputs()
            isPlaying = true
        }
    }

    private func startVoice() {
        lastTaskID = -1
        audio.start(deviceUID: prefs.prefs.audioDeviceUID)
        speech.start(locale: locale)
        isPlaying = true
    }

    func pause() {
        isPlaying = false
        stopInputs()
    }

    func toggle() { isPlaying ? pause() : play() }

    private func stopInputs() {
        gate.reset()
        lead.reset()
        speech.stop()
        audio.stop()
        heardWords = ""
    }

    private func settingsChanged() {
        guard hasScript else { return }
        locale = Languages.resolve(preference: prefs.prefs.language, text: rawText)
        if isPlaying { pause(); play() }
    }

    func setLanguage(_ id: String) {
        prefs.prefs.language = id
    }

    // MARK: Position

    func restart() {
        wordPos = 0
        snapRevision += 1
        pendingSkip = true // ignore the rest of the current utterance
        lead.reset()
    }

    func jump(toToken t: Int) {
        wordPos = Double(matcher.wordIndex(forToken: t))
        lead.reset()
        pendingSkip = true
    }

    /// Called after the user scrolled manually and paused.
    func pickUp(atToken t: Int) {
        wordPos = Double(matcher.wordIndex(forToken: t))
        lead.reset()
        pendingSkip = true
    }

    /// Where the text should scroll to: the reading position plus a short glide while the reader is talking.
    var scrollPosition: Double {
        guard mode == .voice, lead.words > 0, wordPos > 0 else { return wordPos }
        return min(wordPos + lead.words, max(wordPos, Double(matcher.words.count - 1)))
    }

    /// Token index and fraction toward the next word for the current reading position.
    func tokenPosition() -> (token: Int, next: Int, frac: Double) { tokenPosition(at: wordPos) }

    func tokenPosition(at wordPos: Double) -> (token: Int, next: Int, frac: Double) {
        let n = matcher.words.count
        guard n > 0 else { return (0, 0, 0) }
        if wordPos >= Double(n) {
            let last = matcher.token(forWord: n - 1, tokenCount: tokens.count)
            return (last + 1, last + 1, 0)
        }
        let w = max(0, min(wordPos, Double(n - 1)))
        let i = Int(w.rounded(.down))
        let t = matcher.token(forWord: i, tokenCount: tokens.count)
        let tn = matcher.token(forWord: min(i + 1, n - 1), tokenCount: tokens.count)
        return (t, tn, w - Double(i))
    }

    /// Advance for Sound / Constant modes. Called every frame by the view.
    func tick(dt: TimeInterval) {
        guard hasScript else { return }
        let style = prefs.style
        progressAge += dt
        if progressAge > 0.25 {
            progressAge = 0
            progress.update(position: wordPos, total: matcher.words.count,
                            wordsPerSecond: style.mode == .voice ? pace.wordsPerSecond : style.speed)
        }
        guard isPlaying, !isEditing, !userScrolling else { return }
        if style.mode == .voice {
            let talking = gate.isTalking(level: audio.level, sensitivity: 75, dt: dt)
            lead.tick(dt: dt, talking: talking, pace: pace.wordsPerSecond)
            return
        }
        if style.pauseOnHover && isHovering && !prefs.prefs.followMouse { return }
        if style.mode == .sound {
            guard gate.isTalking(level: audio.level, sensitivity: style.sensitivity, dt: dt) else { return }
        }
        let before = Int(wordPos)
        wordPos = min(Double(max(0, matcher.words.count - 1)), wordPos + style.speed * dt)
        if style.mode == .sound, Int(wordPos) > before { StatsStore.shared.wordsSpoken += Int(wordPos) - before }
        if atEnd { pause() }
    }

    // MARK: Voice

    private func handle(words: [String], taskID: Int) {
        guard isPlaying, mode == .voice, !isEditing else { return }
        let norm = words.map(Tokenizer.normalize).filter { !$0.isEmpty }
        heardWords = words.suffix(5).joined(separator: " ")
        let cur = Int(wordPos.rounded())

        if taskID != lastTaskID {
            // new recognition session: anchor at the current position
            lastTaskID = taskID
            skipWords = 0
            commandChecked = 0
            lastSeenCount = 0
            pendingSkip = false
            aligner.reset(anchor: cur)
            lastShownCursor = cur
        } else if pendingSkip || cur != lastShownCursor {
            // moved by click, scroll, navigation or a command: ignore what was said before, start from here
            pendingSkip = false
            skipWords = min(lastSeenCount, norm.count)
            aligner.reset(anchor: cur)
            lastShownCursor = cur
        }
        lastSeenCount = norm.count

        if prefs.prefs.voiceCommandsEnabled, norm.count > commandChecked {
            let from = commandChecked
            commandChecked = norm.count
            if let cmd = detectCommand(in: norm, newFrom: from) { run(command: cmd); return }
        }

        let transcript = Array(norm.dropFirst(skipWords))
        guard !transcript.isEmpty else { return }
        let pos = aligner.align(transcript, matcher: matcher,
                                range: Int(prefs.prefs.listeningRange),
                                behind: prefs.prefs.backwardScrolling ? 400 : 2)
        // Only move forward: recognizers revise recent words, which must not pull the reader back.
        // (Backward scrolling, when enabled, needs a clear jump of several words.)
        if pos > cur || (prefs.prefs.backwardScrolling && pos < cur - 3) { show(pos) }
    }

    private func show(_ next: Int) {
        let cursor = Int(wordPos.rounded())
        let target = min(next, matcher.words.count)   // == count means the last word was read
        let diff = target - cursor
        guard diff != 0 else { lastShownCursor = target; return }
        if diff > 0 && diff <= 12 { StatsStore.shared.wordsSpoken += diff }
        wordPos = Double(target)
        lastShownCursor = target
        pace.advanced(by: diff, at: ProcessInfo.processInfo.systemUptime)
        lead.confirmed(diff)
    }

    private func detectCommand(in norm: [String], newFrom: Int) -> VoiceCommand? {
        guard Date() > commandCooldown else { return nil }
        let lang = locale.language.languageCode?.identifier ?? "en"
        for cmd in VoiceCommand.allCases {
            let phrase = prefs.phrase(for: cmd, language: lang)
            let parts = phrase.split(separator: " ").map { Tokenizer.normalize(String($0)) }.filter { !$0.isEmpty }
            guard !parts.isEmpty, parts.count <= norm.count else { continue }
            let tail = Array(norm.suffix(parts.count))
            guard tail == parts, norm.count - parts.count + parts.count > newFrom else { continue }
            // A phrase that appears in the script near the reading position is treated as script text.
            let cursor = Int(wordPos.rounded())
            let lo = max(0, cursor - 2), hi = min(matcher.words.count, cursor + 6)
            if hi - lo >= parts.count {
                var inScript = false
                for i in lo...(hi - parts.count) where Array(matcher.words[i..<(i + parts.count)]) == parts { inScript = true; break }
                if inScript { continue }
            }
            return cmd
        }
        return nil
    }

    func run(command: VoiceCommand) {
        commandCooldown = Date().addingTimeInterval(0.8)
        switch command {
        case .start: goStart()
        case .end: goEnd()
        case .nextParagraph: nextParagraph()
        case .previousParagraph: previousParagraph()
        case .nextSentence: nextSentence()
        case .previousSentence: previousSentence()
        case .toggleMirroring: prefs.prefs.style.mirrorVertical.toggle()
        case .toggleFollowMouse: prefs.prefs.followMouse.toggle()
        }
        pendingSkip = true
    }

    // MARK: Navigation

    func goStart() { wordPos = 0; lead.reset(); snapRevision += 1 }
    func goEnd() { wordPos = Double(max(0, matcher.words.count - 1)); lead.reset(); snapRevision += 1 }

    private var currentToken: Token? {
        let t = tokenPosition().token
        return t < tokens.count ? tokens[t] : nil
    }

    private func firstWord(where pred: (Token) -> Bool, from: Int, backward: Bool) -> Int? {
        let n = matcher.words.count
        if backward {
            var w = from
            while w >= 0 { if pred(tokens[matcher.token(forWord: w, tokenCount: tokens.count)]) { return w }; w -= 1 }
        } else {
            var w = from
            while w < n { if pred(tokens[matcher.token(forWord: w, tokenCount: tokens.count)]) { return w }; w += 1 }
        }
        return nil
    }

    private func startOfGroup(_ w: Int, key: (Token) -> Int) -> Int {
        guard w < matcher.words.count else { return w }
        let k = key(tokens[matcher.token(forWord: w, tokenCount: tokens.count)])
        var s = w
        while s > 0, key(tokens[matcher.token(forWord: s - 1, tokenCount: tokens.count)]) == k { s -= 1 }
        return s
    }

    func nextParagraph() {
        guard let cur = currentToken else { return }
        if let w = firstWord(where: { $0.paragraph > cur.paragraph }, from: Int(wordPos), backward: false) { set(w) }
    }

    func previousParagraph() {
        guard currentToken != nil else { return }
        let w = Int(wordPos)
        let start = startOfGroup(w, key: \.paragraph)
        if w - start > 1 { set(start); return }
        if start > 0 { set(startOfGroup(start - 1, key: \.paragraph)) } else { set(0) }
    }

    private func sentenceLetterCount(startingAt w: Int) -> Int {
        guard w < matcher.words.count else { return 0 }
        let s = tokens[matcher.token(forWord: w, tokenCount: tokens.count)].sentence
        var count = 0, i = w
        while i < matcher.words.count, tokens[matcher.token(forWord: i, tokenCount: tokens.count)].sentence == s {
            count += matcher.words[i].count; i += 1
        }
        return count
    }

    func nextSentence() {
        guard let cur = currentToken else { return }
        var from = Int(wordPos)
        var sentence = cur.sentence
        while let w = firstWord(where: { $0.sentence > sentence }, from: from, backward: false) {
            if sentenceLetterCount(startingAt: w) >= 20 { set(w); return }
            sentence = tokens[matcher.token(forWord: w, tokenCount: tokens.count)].sentence
            from = w
        }
    }

    func previousSentence() {
        guard currentToken != nil else { return }
        let w = Int(wordPos)
        var start = startOfGroup(w, key: \.sentence)
        if w - start > 1 { set(start); return }
        while start > 0 {
            start = startOfGroup(start - 1, key: \.sentence)
            if sentenceLetterCount(startingAt: start) >= 20 { break }
        }
        set(start)
    }

    private func set(_ w: Int) {
        wordPos = Double(max(0, min(w, matcher.words.count - 1)))
        lead.reset()
        pendingSkip = true
    }

    // MARK: Editing

    func beginEditing() {
        guard hasScript else { return }
        pause()
        isEditing = true
    }

    /// Character offset in rawText of the current word (used to place the editor caret).
    func rawCaretLocation() -> Int {
        let tp = tokenPosition()
        // count visible tokens before the active token, then find the same token in the raw text
        let n = tp.token
        let raw = rawText as NSString
        var count = 0, i = 0
        while i < raw.length {
            while i < raw.length, isWS(raw.character(at: i)) { i += 1 }
            if i >= raw.length { break }
            if count == n { return i }
            while i < raw.length, !isWS(raw.character(at: i)) { i += 1 }
            count += 1
        }
        return 0
    }

    func saveEditing(newText: String, caret: Int) {
        guard let id = scriptID else { return }
        // which raw word holds the caret?
        let ns = newText as NSString
        var tokenIdx = 0, i = 0
        while i < min(caret, ns.length) {
            while i < ns.length, isWS(ns.character(at: i)) { i += 1 }
            if i >= caret { break }
            while i < ns.length, !isWS(ns.character(at: i)) { i += 1 }
            if i < caret { tokenIdx += 1 }
        }
        if id == DemoScript.id {
            let s = ScriptLibrary.shared.add(text: newText)
            scriptID = s.id
        } else {
            ScriptLibrary.shared.update(id: id, text: newText)
        }
        rawText = newText
        isEditing = false
        reloadText(keepPosition: false)
        jump(toToken: min(tokenIdx, max(0, tokens.count - 1)))
    }

    func cancelEditing() { isEditing = false; snapRevision += 1 }

    private func isWS(_ c: unichar) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 || c == 0xA0 }
}
