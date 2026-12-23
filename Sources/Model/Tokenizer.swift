import Foundation

struct Token {
    let range: NSRange          // range in the displayed (NSString) text
    let normalized: String      // lowercase, punctuation stripped, diacritics folded
    let isComment: Bool         // inside [square brackets]
    let paragraph: Int
    let sentence: Int
}

enum Tokenizer {
    /// Removes blank lines if requested; trims trailing whitespace.
    static func prepare(_ text: String, removeEmptyLines: Bool) -> String {
        var t = text.replacingOccurrences(of: "\r\n", with: "\n")
        if removeEmptyLines {
            t = t.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .joined(separator: "\n")
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    static func tokenize(_ text: String) -> [Token] {
        let ns = text as NSString
        var tokens: [Token] = []
        var depth = 0
        var paragraph = 0
        var sentence = 0
        var i = 0
        let len = ns.length
        var sentenceHasContent = false

        while i < len {
            let c = ns.character(at: i)
            if c == 10 { // newline
                paragraph += 1
                if sentenceHasContent { sentence += 1; sentenceHasContent = false }
                i += 1; continue
            }
            if isSpace(c) { i += 1; continue }
            // read a word until whitespace
            let start = i
            while i < len, !isSpace(ns.character(at: i)), ns.character(at: i) != 10 { i += 1 }
            let range = NSRange(location: start, length: i - start)
            let word = ns.substring(with: range)

            // bracket tracking — a word may open and close brackets
            let opens = word.filter { $0 == "[" }.count
            let closes = word.filter { $0 == "]" }.count
            let commentBefore = depth > 0
            depth += opens
            let isComment = commentBefore || opens > 0
            depth = max(0, depth - closes)

            let norm = normalize(word)
            if norm.isEmpty && !isComment {
                // pure punctuation (e.g. "-"): show but treat as comment so it is skipped
                tokens.append(Token(range: range, normalized: "", isComment: false, paragraph: paragraph, sentence: sentence))
                continue
            }
            tokens.append(Token(range: range, normalized: norm, isComment: isComment, paragraph: paragraph, sentence: sentence))
            if !isComment { sentenceHasContent = true }
            if !isComment, let last = word.trimmingCharacters(in: CharacterSet(charactersIn: "\"')]»”’")).last, ".!?…".contains(last) {
                sentence += 1
                sentenceHasContent = false
            }
        }
        return tokens
    }

    private static func isSpace(_ c: unichar) -> Bool {
        c == 32 || c == 9 || c == 0xA0 || c == 13 || c == 0x2028 || c == 0x2029
    }
}
