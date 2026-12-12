import Foundation

public enum FuzzyMatcher {
    /// Strict contiguous match score (exact > prefix > word-boundary substring > substring).
    /// Never performs non-contiguous subsequence matching.
    public static func contiguousScore(query: String, candidate: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let c = candidate.lowercased()
        guard !q.isEmpty, !c.isEmpty else { return nil }

        if c == q { return 1000 }
        if c.hasPrefix(q) { return 880 - min(120, (c.count - q.count) * 2) }

        if let range = c.range(of: q) {
            let offset = c.distance(from: c.startIndex, to: range.lowerBound)
            let isBoundary = offset == 0 || isWordBoundary(c, at: range.lowerBound)
            return (isBoundary ? 780 : 720) - min(120, offset * 3)
        }

        return nil
    }

    /// Contiguous Chinese Pinyin / initials / hybrid match score powered by the built-in offline lexicon.
    /// Never performs non-contiguous subsequence matching.
    public static func pinyinMatchScore(query: String, candidate: String) -> Int? {
        PinyinEngine.match(query: query, in: candidate)?.score
    }

    /// Unified search score supporting direct contiguous text, contiguous Chinese Pinyin/initials,
    /// and optional non-contiguous subsequence matching (disabled by default to avoid noisy false positives).
    public static func matchScore(
        query: String,
        candidate: String,
        allowSubsequence: Bool = false
    ) -> Int? {
        var best = contiguousScore(query: query, candidate: candidate)
        if let py = pinyinMatchScore(query: query, candidate: candidate) {
            if best == nil || py > best! {
                best = py
            }
        }
        if let best {
            return best
        }
        guard allowSubsequence else { return nil }
        return subsequenceScore(query: query, candidate: candidate)
    }

    /// Returns a positive match score (higher is better) or nil if query does not match candidate.
    /// Includes non-contiguous subsequence fallback (suitable for short English app names like "sfr" -> "Safari").
    public static func score(query: String, candidate: String) -> Int? {
        if let direct = contiguousScore(query: query, candidate: candidate) {
            return direct
        }
        return subsequenceScore(query: query, candidate: candidate)
    }

    /// Converts Chinese text to (fullPinyinWithoutSpaces, initials) using the built-in offline Pinyin lexicon.
    public static func pinyinForms(for text: String) -> (full: String, initials: String) {
        PinyinEngine.pinyinForms(for: text)
    }

    /// Extracts uppercase/word-boundary initials for English app names, e.g. "Visual Studio Code" -> "vsc"
    public static func acronym(for text: String) -> String {
        var result = ""
        let chars = Array(text)
        for i in 0..<chars.count {
            let ch = chars[i]
            if !ch.isLetter && !ch.isNumber { continue }
            if i == 0 {
                result.append(ch.lowercased())
            } else {
                let prev = chars[i - 1]
                if !prev.isLetter && !prev.isNumber {
                    result.append(ch.lowercased())
                } else if ch.isUppercase && prev.isLowercase {
                    result.append(ch.lowercased())
                }
            }
        }
        return result
    }

    private static func subsequenceScore(query: String, candidate: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let c = candidate.lowercased()
        guard !q.isEmpty, !c.isEmpty else { return nil }

        let qChars = Array(q)
        let cChars = Array(c)
        var qi = 0
        var score = 0
        var consecutive = 0
        var lastMatchIndex = -2

        for ci in 0..<cChars.count {
            if qi < qChars.count && cChars[ci] == qChars[qi] {
                if ci == lastMatchIndex + 1 {
                    consecutive += 1
                    score += 18 + consecutive * 6
                } else {
                    consecutive = 0
                    let boundaryBonus = (ci == 0 || !cChars[ci - 1].isLetter && !cChars[ci - 1].isNumber) ? 25 : 0
                    score += 10 + boundaryBonus
                }
                lastMatchIndex = ci
                qi += 1
            }
        }

        guard qi == qChars.count else { return nil }
        let lengthPenalty = max(0, cChars.count - qChars.count)
        return max(1, 200 + score - lengthPenalty)
    }

    private static func isWordBoundary(_ text: String, at index: String.Index) -> Bool {
        guard index > text.startIndex else { return true }
        let prev = text[text.index(before: index)]
        return !prev.isLetter && !prev.isNumber
    }
}
