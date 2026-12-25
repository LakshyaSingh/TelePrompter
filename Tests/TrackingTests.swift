import XCTest

final class TrackingTests: XCTestCase {
    /// Speaks `said` one word at a time and returns the next word the prompter expects.
    private func nextWord(_ script: String, _ said: String, behind: Int = 2) -> String {
        let matcher = VoiceMatcher(tokens: Tokenizer.tokenize(script))
        var aligner = TranscriptAligner()
        aligner.reset(anchor: 0)
        var heard: [String] = [], shown = 0
        for word in said.split(separator: " ").map({ Tokenizer.normalize(String($0)) }) where !word.isEmpty {
            heard.append(word)
            let p = aligner.align(heard, matcher: matcher, range: 150, behind: behind)
            if p > shown || (behind > 2 && p < shown - 3) { shown = p }
        }
        return shown < matcher.words.count ? matcher.words[shown] : "END"
    }

    private let demo = "First we listen to customers. Then we build small prototypes quickly. Finally we ship and measure results."

    func testReadsToTheEnd() { XCTAssertEqual(nextWord(demo, demo), "END") }
    func testRereadingALineStaysPut() {
        XCTAssertEqual(nextWord(demo, "first we listen to customers then we build small prototypes quickly then we build small"), "finally")
    }
    func testContinuesAfterRereading() {
        XCTAssertEqual(nextWord(demo, "first we listen to customers then we build small prototypes quickly then we build small prototypes quickly finally we ship"), "and")
    }
    func testRereadingGoesBackWhenAllowed() {
        XCTAssertEqual(nextWord(demo, "first we listen to customers then we build small prototypes quickly first we listen to", behind: 400), "customers")
    }
    func testSkippingAhead() { XCTAssertEqual(nextWord(demo, "first we listen finally we ship and measure"), "results") }
    func testNumbersSpokenAsWords() {
        XCTAssertEqual(nextWord("We reached 12,500 customers in total this spring", "we reached twelve thousand five hundred customers in"), "total")
    }
    func testHyphensAndFillers() {
        XCTAssertEqual(nextWord("An AI-powered platform for teams today", "an um ai powered platform uh for"), "teams")
    }
    func testChatterDoesNotMove() { XCTAssertEqual(nextWord(demo, "can you hear me okay let me fix the lights"), "first") }
    func testBracketsAreSkipped() { XCTAssertEqual(nextWord("Hello there [wave] everyone", "hello there"), "everyone") }
    func testRepeatedPhraseLaterInScript() {
        let s = "Thank you for coming tonight. We have a show for you with music and stories. Thank you for watching tonight."
        XCTAssertEqual(nextWord(s, "thank you for coming"), "tonight")
    }

    func testHintsPreferNamesOverEverydayWords() {
        let filler = Array(repeating: "Always bring another colorful notebook because everything matters.", count: 40).joined(separator: " ")
        let hints = HintWords.pick(from: filler + " We spoke with Siobhan at OpenAI about Zurich. [ask Bartholomew]", limit: 3)
        XCTAssertEqual(Set(hints), ["Siobhan", "OpenAI", "Zurich"])
    }

    // MARK: Sound mode

    private func talkingShare(_ levels: [Float]) -> Double {
        var gate = NoiseGate()
        let on = levels.map { gate.isTalking(level: $0, sensitivity: 75, dt: 0.02) }.suffix(levels.count / 2).filter { $0 }.count
        return Double(on) / Double(levels.count / 2)
    }
    func testSteadyFanIsNotSpeech() { XCTAssertEqual(talkingShare((0..<800).map { 0.5 + 0.02 * sin(Float($0)) }), 0, accuracy: 0.01) }
    func testSpeechOverAFan() { XCTAssertGreaterThan(talkingShare((0..<800).map { $0 % 20 < 13 ? 0.75 : 0.5 }), 0.95) }
    func testQuietSpeechInAQuietRoom() { XCTAssertGreaterThan(talkingShare((0..<800).map { $0 % 20 < 13 ? 0.25 : 0.03 }), 0.95) }
    func testSilence() { XCTAssertEqual(talkingShare(Array(repeating: 0.01, count: 400)), 0) }

    // MARK: Pace and progress

    func testPaceLearnsAndIgnoresPauses() {
        var pace = ReadingPace(), t = 0.0
        for i in 0..<400 { t += i % 50 == 0 ? 20 : 0.25; pace.advanced(by: 1, at: t) }
        XCTAssertEqual(pace.wordsPerSecond, 4, accuracy: 0.3)
    }
    func testGlideStaysShortAndStopsInPauses() {
        var lead = GlideLead()
        lead.tick(dt: 1, talking: true, pace: 3); XCTAssertEqual(lead.words, 0)     // nothing recognized yet
        lead.confirmed(1)
        for _ in 0..<200 { lead.tick(dt: 0.02, talking: true, pace: 3) }
        XCTAssertLessThanOrEqual(lead.words, 2.7); XCTAssertGreaterThan(lead.words, 1)
        let held = lead.words
        lead.confirmed(1); let afterWord = lead.words
        XCTAssertEqual(afterWord, held - 1, accuracy: 0.001)
        lead.tick(dt: 0.5, talking: false, pace: 3); XCTAssertEqual(lead.words, afterWord)
    }
    func testTimeLeft() {
        XCTAssertEqual(ReadingProgress.describe(seconds: 0), "Done")
        XCTAssertEqual(ReadingProgress.describe(seconds: 2), "0:05 left")
        XCTAssertEqual(ReadingProgress.describe(seconds: 83), "1:25 left")
        XCTAssertEqual(ReadingProgress.describe(seconds: 3725), "1:02:05 left")
    }
}
