import Foundation

/// Decides whether someone is talking, compared with how noisy the room is.
/// The background is the quietest moment of the last few seconds: speech always has short gaps, a fan doesn't.
struct NoiseGate {
    private static let slice: TimeInterval = 0.5
    private var minimums: [Float] = []      // quietest level in each recent half second
    private var current: Float = 1
    private var elapsed: TimeInterval = 0
    private var hold: TimeInterval = 0

    var background: Float { min(current, minimums.min() ?? current) }

    /// - Parameters:
    ///   - level: microphone level, 0...1
    ///   - sensitivity: 0...100; higher reacts to quieter speech
    /// - Returns: true while someone is talking, and briefly afterwards so gaps between words don't count
    mutating func isTalking(level: Float, sensitivity: Double, dt: TimeInterval) -> Bool {
        current = min(current, level)
        elapsed += dt
        if elapsed >= Self.slice {
            minimums.append(current)
            if minimums.count > 8 { minimums.removeFirst() }
            current = level
            elapsed = 0
        }
        let margin = Float(0.30 - 0.0024 * min(100, max(0, sensitivity)))
        if level > max(0.08, background + margin) { hold = 0.45 } else { hold -= dt }
        return hold > 0
    }

    mutating func reset() { self = NoiseGate() }
}
