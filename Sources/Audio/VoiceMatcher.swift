import Foundation

/// Aligns recognized speech with the script and returns the new reading position.
struct VoiceMatcher {
    /// Normalized words of matchable tokens and their indices in the full token array.
    private(set) var words: [String] = []
    private(set) var tokenIndex: [Int] = []
    /// For every token index, the matchable word index at or after it.
    private var wordAt: [Int] = []
    /// How much hearing each script word says about the position: long, rare words a lot; "the" very little.
    private var weights: [Double] = []

    init(tokens: [Token]) {
        wordAt = Array(repeating: 0, count: tokens.count + 1)
        for (i, t) in tokens.enumerated() where !t.isComment && !t.normalized.isEmpty {
            words.append(t.normalized)
            tokenIndex.append(i)
        }
        var counts: [String: Int] = [:]
        for w in words { counts[w, default: 0] += 1 }
        weights = words.map { w in
            let length = w.count >= 5 ? 1.2 : w.count == 4 ? 1.0 : w.count == 3 ? 0.55 : 0.25
            let rarity = switch counts[w]! { case 1: 1.0; case 2: 0.85; case 3...4: 0.7; default: 0.5 }
            return length * rarity
        }
        // wordAt[i] = first word whose token index >= i
        var j = 0
        for i in 0...tokens.count {
            while j < tokenIndex.count && tokenIndex[j] < i { j += 1 }
            wordAt[i] = j
        }
    }

    func wordIndex(forToken t: Int) -> Int { wordAt[max(0, min(t, wordAt.count - 1))] }
    func token(forWord w: Int, tokenCount: Int) -> Int { w < tokenIndex.count ? tokenIndex[w] : tokenCount }

    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        var x = a, y = b
        if let fast = x.withUTF8({ p in y.withUTF8 { q in similarASCII(p, q) } }) { return fast }
        let short = min(a.count, b.count)
        if short <= 3 { return false }                 // short words are strict
        if a.hasPrefix(b) || b.hasPrefix(a) { return short >= 4 }
        if short >= 5 { return levenshtein(a, b) <= (short >= 8 ? 2 : 1) }
        return false
    }

    /// Same rules as `similar` on raw bytes, giving up as soon as the words can't match.
    /// Returns nil if either word isn't plain ASCII, where bytes and characters differ.
    private static func similarASCII(_ a: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>) -> Bool? {
        guard a.allSatisfy({ $0 < 128 }), b.allSatisfy({ $0 < 128 }) else { return nil }
        let short = min(a.count, b.count)
        if short <= 3 { return false }
        var common = 0
        while common < short && a[common] == b[common] { common += 1 }
        if common == short { return true }              // one is a prefix of the other
        let limit = short >= 8 ? 2 : 1
        if short < 5 || abs(a.count - b.count) > limit { return false }
        return withUnsafeTemporaryAllocation(of: Int.self, capacity: b.count + 1) { row in
            for j in 0...b.count { row[j] = j }
            for i in 1...a.count {
                var diagonal = row[0]
                row[0] = i
                var least = i
                for j in 1...b.count {
                    let up = row[j]
                    row[j] = min(up + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                    diagonal = up
                    least = min(least, row[j])
                }
                if least > limit { return false }
            }
            return row[b.count] <= limit
        }
    }

    /// Matches one spoken word against the next few script words. `cursor` is the index of the next word
    /// to read (word space). Returns the new cursor, or nil if the word isn't there.
    func advance(word: String, previous: String?, cursor: Int, tentative: Bool) -> Int? {
        guard !word.isEmpty else { return nil }
        let end = min(cursor + (word.count <= 3 ? 3 : 8), words.count)
        var j = cursor
        while j < end {
            // a word still being recognized can be a prefix of the script word ("thir" → "thirty")
            if Self.similar(word, words[j])
                || (tentative && j - cursor <= 1 && word.count >= 3 && words[j].hasPrefix(word)) {
                // Skipping more than 2 words requires the previous spoken word to confirm
                if j - cursor <= 2 { return j + 1 }
                if let previous, Self.similar(previous, words[j - 1]) { return j + 1 }
                return nil
            }
            j += 1
        }
        return nil
    }

    /// Finds where the speaker is from their recent words, tolerating paraphrased, extra and skipped words.
    /// Aligns the last spoken words (newest first) against the script with small gaps allowed on both sides,
    /// scores by word distinctiveness, and returns the position after the best match if it is unambiguous.
    func relocate(recent: [String], cursor: Int, ahead: Int, behind: Int) -> Int? {
        let tail = Array(recent.suffix(8)).filter { !$0.isEmpty }
        guard tail.count >= 3, !words.isEmpty else { return nil }
        let lo = max(0, cursor - behind)
        let hi = min(words.count, cursor + max(ahead, 20))
        guard lo < hi else { return nil }

        var best: (score: Double, next: Int)?
        var runnerUp: (score: Double, next: Int)?
        for e in lo..<hi {
            // The script word at e must match one of the two most recent spoken words (the anchor).
            var anchorIdx: Int? = nil
            for a in stride(from: tail.count - 1, through: max(0, tail.count - 2), by: -1) where Self.similar(tail[a], words[e]) {
                anchorIdx = a; break
            }
            guard let a = anchorIdx else { continue }
            var score = weights[e]
            var matched = 1
            var j = e
            var i = a - 1
            var misses = 0
            // walk backwards through spoken words, allowing up to 3 skipped script words per step
            while i >= 0 && j > 0 && misses <= 3 {
                var hit: Int? = nil
                var k = j - 1
                while k >= max(0, j - 4) {
                    if Self.similar(tail[i], words[k]) { hit = k; break }
                    k -= 1
                }
                if let h = hit { score += weights[h]; matched += 1; j = h; misses = 0 } else { misses += 1 }
                i -= 1
            }
            guard matched >= 3 else { continue }
            // prefer positions just ahead of the reader; backwards needs to be clearly better
            let dist = e - cursor
            score -= dist >= 0 ? Double(dist) * 0.004 : Double(-dist) * 0.01 + 0.8
            let candidate = (score: score, next: e + 1)
            if best == nil || score > best!.score {
                if let b = best, abs(b.next - candidate.next) > 3 { runnerUp = b }
                best = candidate
            } else if abs(best!.next - candidate.next) > 3, runnerUp == nil || score > runnerUp!.score {
                runnerUp = candidate
            }
        }
        guard let b = best, b.score >= 2.6 else { return nil }
        // ambiguous: a repeated phrase elsewhere scores about the same
        if let r = runnerUp, r.score > b.score - 0.6 { return nil }
        return min(b.next, words.count)
    }

    /// If the speaker is repeating something just read rather than moving on to `next`, returns where in the
    /// earlier text they are: their last words fit there better than the text leading up to `next`.
    func reread(recent: [String], cursor: Int, next: Int?) -> (position: Int, words: Int, weight: Double)? {
        guard recent.count >= 2, cursor > 1, let last = recent.last else { return nil }
        let forward = next.map { support(for: recent, endingAt: $0 - 1, newFrom: cursor).weight } ?? 0
        for end in stride(from: min(cursor, words.count) - 1, through: max(0, cursor - 60), by: -1)
        where Self.similar(last, words[end]) {
            let behind = support(for: recent, endingAt: end)
            if behind.count >= 2 && behind.weight > forward + 0.1 { return (end + 1, behind.count, behind.weight) }
        }
        return nil
    }

    /// How much of an unbroken run the last spoken words make with the script, ending at word `end`.
    /// With `newFrom`, one gap is allowed, but after it only words from there on count: having read the
    /// earlier text says nothing about whether the speaker has moved past the gap.
    private func support(for recent: [String], endingAt end: Int, newFrom: Int? = nil) -> (count: Int, weight: Double) {
        var count = 0, weight = 0.0, i = end, gap = false
        for spoken in recent.reversed() {
            guard i >= 0, !gap || i >= newFrom! else { break }
            if Self.similar(spoken, words[i]) {
                count += 1; weight += weights[i]; i -= 1
            } else if newFrom != nil, !gap {
                gap = true
            } else {
                break
            }
        }
        return (count, weight)
    }

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }
}

/// Re-aligns the whole transcript of the current recognition session against the script on every update.
/// Recognizers keep rewriting recent words; recomputing from a fixed anchor (with cached prefix states)
/// means rewrites can never leave the position in a wrong place, and unchanged prefixes cost nothing.
struct TranscriptAligner {
    private struct State { var cursor: Int; var recent: [String] }

    private var words: [String] = []
    private var states: [State] = [State(cursor: 0, recent: [])]

    mutating func reset(anchor: Int) {
        words = []
        states = [State(cursor: anchor, recent: [])]
    }

    /// Returns the reading position after `transcript` (normalized words, oldest first).
    mutating func align(_ transcript: [String], matcher: VoiceMatcher, range: Int, behind: Int) -> Int {
        var common = 0
        while common < min(transcript.count, words.count) && transcript[common] == words[common] { common += 1 }
        // the previous last word was matched tentatively; recompute it
        if !words.isEmpty { common = min(common, words.count - 1) }
        states.removeLast(states.count - (common + 1))
        words = transcript

        var k = common
        while k < transcript.count {
            var st = states[k]
            let w = transcript[k]
            let isLast = k == transcript.count - 1
            let previous = st.recent.last
            st.recent.append(w)
            if st.recent.count > 10 { st.recent.removeFirst() }
            let step = matcher.advance(word: w, previous: previous, cursor: st.cursor, tentative: isLast)
            let repeating = matcher.reread(recent: st.recent, cursor: st.cursor, next: step)
            if let step, repeating == nil {
                st.cursor = step
            } else if behind > 2, let r = repeating, r.position < st.cursor, r.words >= 3, r.weight >= 1.5 {
                st.cursor = r.position      // going back is allowed, and three words in a row is a clear repeat
            } else if let r = matcher.relocate(recent: st.recent, cursor: st.cursor, ahead: range, behind: behind),
                      r <= st.cursor || matcher.reread(recent: st.recent, cursor: st.cursor, next: r) == nil {
                st.cursor = r
            }
            states.append(st)
            k += 1
        }
        return states.last!.cursor
    }
}
