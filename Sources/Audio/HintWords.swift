import Foundation

/// Picks the script words worth hinting to the speech recognizer: names, brands, acronyms and unusual words.
/// It already knows everyday words, and only a limited number of hints is allowed.
enum HintWords {
    static func pick(from text: String, limit: Int = 100) -> [String] {
        struct Entry { var surface: String; var score: Double; var count: Int; let order: Int }
        var entries: [String: Entry] = [:]
        var startsSentence = true
        var insideNote = false

        for raw in text.split(whereSeparator: \.isWhitespace) {
            if raw.contains("[") { insideNote = true }
            defer { if raw.contains("]") { insideNote = false } }
            let word = raw.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            let first = startsSentence
            if let last = raw.last(where: { !"\"')]”’»".contains($0) }) { startsSentence = ".!?…:".contains(last) }
            guard !insideNote, word.count >= 2, word.contains(where: \.isLetter) else { continue }

            let key = word.lowercased()
            let capitals = word.filter(\.isUppercase).count
            var score = 0.0
            if capitals >= 2 { score += 4 }                               // NASA, iPhone, McKenzie
            else if capitals == 1 && !first { score += 3 }                // a name in the middle of a sentence
            if word.contains(where: \.isNumber) { score += 2 }            // B2B, GPT4
            score += Double(max(0, min(word.count, 14) - 6)) * 0.35       // long words are usually rarer
            if var e = entries[key] {
                e.count += 1
                if score > e.score { e.score = score; e.surface = word }
                entries[key] = e
            } else {
                entries[key] = Entry(surface: word, score: score, count: 1, order: entries.count)
            }
        }
        return entries.values
            .filter { $0.score > 0 }
            .sorted { a, b in
                let (x, y) = (a.score + Double(min(a.count, 4)) * 0.2, b.score + Double(min(b.count, 4)) * 0.2)
                return x != y ? x > y : a.order < b.order
            }
            .prefix(limit).map(\.surface)
    }
}
