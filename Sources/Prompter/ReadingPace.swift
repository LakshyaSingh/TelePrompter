import Foundation

/// The reader's own speed, learned while they read. Starts from a typical 2.5 words per second.
struct ReadingPace {
    private var words = 20.0
    private var seconds = 8.0
    private var last: TimeInterval?

    var wordsPerSecond: Double { words / seconds }

    /// Call when the reader moves on by `count` words. Long gaps are pauses, not slow reading.
    mutating func advanced(by count: Int, at time: TimeInterval) {
        if let last, count > 0, count <= 12, time - last < 2.5 {
            words += Double(count)
            seconds += max(0.05, time - last)
        }
        last = time
    }
}

/// Lets the text glide slightly ahead of the last recognized word while the reader is talking,
/// to make up for the moment recognition takes. It holds still in pauses and never moves the highlight.
struct GlideLead {
    private(set) var words = 0.0
    private var sinceMatch: TimeInterval = .infinity

    mutating func confirmed(_ count: Int) {
        words = count > 0 && count <= 12 ? max(0, words - Double(count)) : 0
        sinceMatch = 0
    }

    mutating func tick(dt: TimeInterval, talking: Bool, pace: Double) {
        sinceMatch += dt
        guard talking, sinceMatch < 1.2 else { return }
        let limit = min(3, pace * 0.9)
        words = min(limit, words + pace * max(0, 1 - words / limit) * dt)
    }

    mutating func reset() { self = GlideLead() }
}

/// How far through the script the reader is, for the progress line and time left.
/// Separate from the model so that updating it redraws only those two.
final class ReadingProgress: ObservableObject {
    @Published private(set) var fraction = 0.0
    @Published private(set) var timeLeft = ""

    func update(position: Double, total: Int, wordsPerSecond: Double) {
        guard total > 0, wordsPerSecond > 0 else { set(0, ""); return }
        let left = max(0, Double(total) - position)
        set(min(1, position / Double(total)), Self.describe(seconds: left / wordsPerSecond))
    }

    private func set(_ f: Double, _ t: String) {
        let rounded = (f * 500).rounded() / 500
        if rounded != fraction { fraction = rounded }
        if t != timeLeft { timeLeft = t }
    }

    /// Rounded to five seconds, so it doesn't flicker as the pace estimate settles.
    static func describe(seconds: Double) -> String {
        if seconds < 1 { return "Done" }
        let s = max(5, Int((seconds / 5).rounded()) * 5)
        if s >= 3600 { return String(format: "%d:%02d:%02d left", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%d:%02d left", s / 60, s % 60)
    }
}
