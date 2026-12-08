import Foundation

public enum FuzzyMatcher {
    /// Returns a positive match score (higher is better) or nil if query does not match candidate.
    public static func score(query: String, candidate: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let c = candidate.lowercased()
        guard !q.isEmpty, !c.isEmpty else { return nil }

        if c == q { return 1000 }
        if c.hasPrefix(q) { return 850 - min(200, c.count - q.count) }

        if let range = c.range(of: q) {
            let offset = c.distance(from: c.startIndex, to: range.lowerBound)
            let isBoundary = offset == 0 || isWordBoundary(c, at: range.lowerBound)
            return (isBoundary ? 700 : 550) - min(150, offset * 3)
        }

        // Subsequence match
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

    /// Converts Chinese text to (fullPinyinWithoutSpaces, initials) using system CFStringTransform.
    public static func pinyinForms(for text: String) -> (full: String, initials: String) {
        let hasCJK = text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        guard hasCJK else { return ("", "") }

        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let latin = (mutable as String).lowercased()

        let tokens = latin
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        let full = tokens.joined()
        let initials = tokens.compactMap { $0.first }.map(String.init).joined()
        return (full, initials)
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

    private static func isWordBoundary(_ text: String, at index: String.Index) -> Bool {
        guard index > text.startIndex else { return true }
        let prev = text[text.index(before: index)]
        return !prev.isLetter && !prev.isNumber
    }
}
