import Foundation

/// "1.10.2"-style version numbers, compared part by part.
struct AppVersion: Comparable {
    let parts: [Int]
    init?(_ s: String) {
        let trimmed = s.hasPrefix("v") ? String(s.dropFirst()) : s
        let numbers = trimmed.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !numbers.isEmpty, numbers.allSatisfy({ $0 != nil }) else { return nil }
        parts = numbers.map { $0! }
    }
    private func part(_ i: Int) -> Int { i < parts.count ? parts[i] : 0 }
    static func == (a: Self, b: Self) -> Bool { !(a < b) && !(b < a) }
    static func < (a: Self, b: Self) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) where a.part(i) != b.part(i) { return a.part(i) < b.part(i) }
        return false
    }
}
