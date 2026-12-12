import Foundation

public struct PinyinMatch: Equatable, Sendable {
    public let score: Int
    public let startUnit: Int
    public let endUnit: Int
    public let isFullPinyin: Bool
}

public struct PinyinIndex: Sendable, Hashable {
    struct Unit: Sendable, Hashable {
        let char: Character
        let isCJK: Bool
        let isSeparator: Bool
        let isWhitespace: Bool
        let readings: [String]
        let readingBytes: [[UInt8]]
        let asciiByte: UInt8
    }

    let units: [Unit]
    public let hasCJK: Bool
    public let fullPinyin: String
    public let initials: String

    public init(text: String, maxLength: Int = 4096) {
        var builtUnits: [Unit] = []
        builtUnits.reserveCapacity(min(text.count, maxLength))

        var foundCJK = false
        var fullParts: [String] = []
        var initialChars: [Character] = []
        var prevWasASCIIAlnum = false
        var prevWasLowerASCII = false
        var count = 0

        for ch in text {
            if count >= maxLength { break }
            count += 1

            let firstScalar = ch.unicodeScalars.first
            if let scalar = firstScalar, ch.unicodeScalars.count == 1 {
                let readings = PinyinTable.readings(for: scalar)
                if !readings.isEmpty {
                    foundCJK = true
                    let rBytes = readings.map { Array($0.utf8) }
                    builtUnits.append(Unit(
                        char: ch,
                        isCJK: true,
                        isSeparator: false,
                        isWhitespace: false,
                        readings: readings,
                        readingBytes: rBytes,
                        asciiByte: 0
                    ))
                    let primary = readings[0]
                    fullParts.append(primary)
                    if let firstChar = primary.first {
                        initialChars.append(firstChar)
                    }
                    prevWasASCIIAlnum = false
                    prevWasLowerASCII = false
                    continue
                }
            }

            if ch.isWhitespace {
                builtUnits.append(Unit(
                    char: " ",
                    isCJK: false,
                    isSeparator: true,
                    isWhitespace: true,
                    readings: [],
                    readingBytes: [],
                    asciiByte: 0
                ))
                prevWasASCIIAlnum = false
                prevWasLowerASCII = false
                continue
            }

            let isAlnum = ch.isLetter || ch.isNumber
            if isAlnum {
                let lowerStr = ch.lowercased()
                let lowerChar = lowerStr.first ?? ch
                var asciiByte: UInt8 = 0
                if let scalar = lowerChar.unicodeScalars.first, scalar.isASCII {
                    asciiByte = UInt8(scalar.value)
                }
                builtUnits.append(Unit(
                    char: lowerChar,
                    isCJK: false,
                    isSeparator: false,
                    isWhitespace: false,
                    readings: [],
                    readingBytes: [],
                    asciiByte: asciiByte
                ))
                fullParts.append(lowerStr)
                if !prevWasASCIIAlnum || (ch.isUppercase && prevWasLowerASCII) {
                    initialChars.append(lowerChar)
                }
                prevWasASCIIAlnum = true
                prevWasLowerASCII = ch.isLowercase
            } else {
                builtUnits.append(Unit(
                    char: ch,
                    isCJK: false,
                    isSeparator: true,
                    isWhitespace: false,
                    readings: [],
                    readingBytes: [],
                    asciiByte: 0
                ))
                prevWasASCIIAlnum = false
                prevWasLowerASCII = false
            }
        }

        self.units = builtUnits
        self.hasCJK = foundCJK
        self.fullPinyin = foundCJK ? fullParts.joined() : ""
        self.initials = foundCJK ? String(initialChars) : ""
    }
}

public enum PinyinEngine {
    /// Quick O(n) check whether `text` contains any Hanzi supported by the built-in Pinyin table.
    public static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (v >= PinyinTable.cjkStart && v <= PinyinTable.cjkEnd) || v == 0x3007
        }
    }

    /// Returns all toneless Mandarin Pinyin readings for a single Hanzi scalar (primary first).
    public static func readings(for scalar: UnicodeScalar) -> [String] {
        PinyinTable.readings(for: scalar)
    }

    /// Converts text into (fullPinyinWithoutSpaces, initials) using the built-in offline lexicon.
    /// Returns ("", "") if `text` contains no Hanzi characters.
    public static func pinyinForms(for text: String) -> (full: String, initials: String) {
        guard containsCJK(text) else { return ("", "") }
        let idx = PinyinIndex(text: text)
        return (idx.fullPinyin, idx.initials)
    }

    /// Computes a contiguous Pinyin/initials/hybrid match score for `query` against `text`.
    /// Never performs non-contiguous subsequence matching across skipped characters.
    public static func match(query: String, in text: String, maxLength: Int = 4096) -> PinyinMatch? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, containsCJK(text) else { return nil }
        let index = PinyinIndex(text: text, maxLength: maxLength)
        return match(query: trimmed, in: index)
    }

    /// Computes a contiguous Pinyin/initials/hybrid match against a precomputed `PinyinIndex`.
    public static func match(query: String, in index: PinyinIndex) -> PinyinMatch? {
        guard index.hasCJK else { return nil }
        let normalizedQuery = normalizeQuery(query)
        guard !normalizedQuery.isEmpty else { return nil }

        let qChars = Array(normalizedQuery)
        let qBytes: [UInt8] = qChars.map { ch in
            if let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1, scalar.isASCII {
                return UInt8(scalar.value)
            }
            return 0
        }

        let units = index.units
        let uCount = units.count
        guard uCount > 0 else { return nil }

        // Precompute non-separator unit prefix/suffix counts for fast exact/prefix scoring
        var firstNonSep = uCount
        var lastNonSep = -1
        for i in 0..<uCount where !units[i].isSeparator {
            if firstNonSep == uCount { firstNonSep = i }
            lastNonSep = i
        }
        guard firstNonSep < uCount else { return nil }

        var bestMatch: PinyinMatch?

        for start in firstNonSep...lastNonSep {
            let startUnit = units[start]
            if startUnit.isSeparator { continue }

            // Fast O(1) first-character pre-filter
            if !unitCanStart(startUnit, firstChar: qChars[0], firstByte: qBytes[0]) {
                continue
            }

            if let candidate = matchFrom(
                start: start,
                units: units,
                qChars: qChars,
                qBytes: qBytes,
                firstNonSep: firstNonSep,
                lastNonSep: lastNonSep
            ) {
                if bestMatch == nil || candidate.score > bestMatch!.score {
                    bestMatch = candidate
                    // Early exit on perfect full-pinyin exact whole-text match
                    if candidate.score >= 690 {
                        return candidate
                    }
                }
            }
        }

        return bestMatch
    }

    /// Convenience boolean check for contiguous Pinyin/initials matching.
    public static func matchesContiguously(query: String, in text: String, maxLength: Int = 4096) -> Bool {
        match(query: query, in: text, maxLength: maxLength) != nil
    }

    // MARK: - Internal Matcher

    private struct PathState {
        var fullSyllables: Int
        var cjkMatched: Int
        var hadPrefixTail: Bool
        var usedSecondaryReading: Bool

        /// Returns true if `self` is strictly better than `other`.
        func isBetter(than other: PathState) -> Bool {
            if fullSyllables != other.fullSyllables { return fullSyllables > other.fullSyllables }
            if hadPrefixTail != other.hadPrefixTail { return !hadPrefixTail }
            if usedSecondaryReading != other.usedSecondaryReading { return !usedSecondaryReading }
            return cjkMatched > other.cjkMatched
        }
    }

    private static func matchFrom(
        start: Int,
        units: [PinyinIndex.Unit],
        qChars: [Character],
        qBytes: [UInt8],
        firstNonSep: Int,
        lastNonSep: Int
    ) -> PinyinMatch? {
        let qLen = qChars.count
        let uCount = units.count

        // Frontier at current unit offset: maps qIdx -> best PathState
        var current: [Int: PathState] = [
            0: PathState(fullSyllables: 0, cjkMatched: 0, hadPrefixTail: false, usedSecondaryReading: false)
        ]

        var bestResult: PinyinMatch?
        var uIdx = start

        while uIdx < uCount && !current.isEmpty {
            let unit = units[uIdx]
            var next: [Int: PathState] = [:]

            func record(_ targetQ: Int, _ state: PathState) {
                if targetQ == qLen {
                    guard state.cjkMatched > 0 else { return }
                    let scored = scoreMatch(
                        start: start,
                        endExclusive: uIdx + 1,
                        units: units,
                        firstNonSep: firstNonSep,
                        lastNonSep: lastNonSep,
                        state: state
                    )
                    if bestResult == nil || scored.score > bestResult!.score {
                        bestResult = scored
                    }
                    return
                }
                if let existing = next[targetQ] {
                    if state.isBetter(than: existing) {
                        next[targetQ] = state
                    }
                } else {
                    next[targetQ] = state
                }
            }

            if unit.isSeparator {
                let canSkipWhitespace = unit.isWhitespace && isAdjacentToCJK(units: units, index: uIdx)
                for (qIdx, state) in current {
                    if qChars[qIdx] == unit.char || (unit.isWhitespace && qChars[qIdx].isWhitespace) {
                        record(qIdx + 1, state)
                    }
                    if canSkipWhitespace && qIdx > 0 {
                        record(qIdx, state)
                    }
                }
            } else if !unit.isCJK {
                for (qIdx, state) in current {
                    if qChars[qIdx] == unit.char {
                        record(qIdx + 1, state)
                    }
                }
            } else {
                // CJK unit: match exact Hanzi OR any valid Pinyin reading (full / initial / zh-ch-sh / tail prefix)
                let readings = unit.readingBytes
                for (qIdx, state) in current {
                    // 1. Exact Hanzi character match (supports mixed queries like "招商yhk")
                    if qChars[qIdx] == unit.char {
                        var s = state
                        s.fullSyllables += 1
                        s.cjkMatched += 1
                        record(qIdx + 1, s)
                    }

                    // 2. ASCII Pinyin match
                    let qb = qBytes[qIdx]
                    guard qb != 0 else { continue }
                    let remaining = qLen - qIdx

                    for rIdx in 0..<readings.count {
                        let rBytes = readings[rIdx]
                        guard !rBytes.isEmpty && rBytes[0] == qb else { continue }
                        let rLen = rBytes.count
                        let isSecondary = rIdx > 0

                        // 2a. Full syllable match
                        if remaining >= rLen && bytesEqual(qBytes, qIdx, rBytes, rLen) {
                            var s = state
                            s.fullSyllables += 1
                            s.cjkMatched += 1
                            if isSecondary { s.usedSecondaryReading = true }
                            record(qIdx + rLen, s)
                        }

                        // 2b. Initial (first letter) match
                        if rLen > 1 {
                            var s = state
                            s.cjkMatched += 1
                            if isSecondary { s.usedSecondaryReading = true }
                            record(qIdx + 1, s)
                        }

                        // 2c. Double consonant initial (zh / ch / sh)
                        if rLen > 2 && remaining >= 2 &&
                           rBytes[1] == UInt8(ascii: "h") &&
                           (rBytes[0] == UInt8(ascii: "z") || rBytes[0] == UInt8(ascii: "c") || rBytes[0] == UInt8(ascii: "s")) &&
                           qBytes[qIdx + 1] == UInt8(ascii: "h") {
                            var s = state
                            s.cjkMatched += 1
                            if isSecondary { s.usedSecondaryReading = true }
                            record(qIdx + 2, s)
                        }

                        // 2d. Partial syllable prefix on the final unit (e.g. "weixi" -> "微信")
                        if remaining > 1 && remaining < rLen && bytesEqual(qBytes, qIdx, rBytes, remaining) {
                            var s = state
                            s.cjkMatched += 1
                            s.hadPrefixTail = true
                            if isSecondary { s.usedSecondaryReading = true }
                            record(qLen, s)
                        }
                    }
                }
            }

            current = next
            uIdx += 1
        }

        return bestResult
    }

    private static func scoreMatch(
        start: Int,
        endExclusive: Int,
        units: [PinyinIndex.Unit],
        firstNonSep: Int,
        lastNonSep: Int,
        state: PathState
    ) -> PinyinMatch {
        let isAtStart = (start == firstNonSep)
        let isWholeText = isAtStart && (endExclusive - 1 >= lastNonSep)
        let isWordBoundary = isAtStart || (start > 0 && units[start - 1].isSeparator)

        let allFull = state.fullSyllables == state.cjkMatched
        let allFullOrPrefixTail = allFull || (state.hadPrefixTail && state.fullSyllables == state.cjkMatched - 1)

        // Count trailing non-separator units after match for prefix length penalty
        var trailingUnits = 0
        if endExclusive <= lastNonSep {
            for i in endExclusive...lastNonSep where !units[i].isSeparator {
                trailingUnits += 1
            }
        }

        var score: Int
        if isWholeText && allFull {
            score = 690
        } else if isWholeText && allFullOrPrefixTail {
            score = 665
        } else if isWholeText {
            score = 640 + min(15, state.fullSyllables * 3)
        } else if isAtStart && allFullOrPrefixTail {
            score = 630 - min(80, trailingUnits * 4)
        } else if isAtStart {
            score = 595 - min(80, trailingUnits * 4) + min(15, state.fullSyllables * 3)
        } else if isWordBoundary && allFullOrPrefixTail {
            score = 560 - min(80, start * 3)
        } else if allFullOrPrefixTail {
            score = 535 - min(80, start * 3)
        } else if isWordBoundary {
            score = 510 - min(80, start * 3) + min(12, state.fullSyllables * 2)
        } else {
            score = 485 - min(80, start * 3) + min(12, state.fullSyllables * 2)
        }

        if state.usedSecondaryReading {
            score -= 5
        }

        return PinyinMatch(
            score: max(1, score),
            startUnit: start,
            endUnit: endExclusive,
            isFullPinyin: allFullOrPrefixTail
        )
    }

    private static func unitCanStart(_ unit: PinyinIndex.Unit, firstChar: Character, firstByte: UInt8) -> Bool {
        if unit.isCJK {
            if unit.char == firstChar { return true }
            guard firstByte != 0 else { return false }
            for rBytes in unit.readingBytes {
                if !rBytes.isEmpty && rBytes[0] == firstByte {
                    return true
                }
            }
            return false
        }
        return unit.char == firstChar
    }

    private static func isAdjacentToCJK(units: [PinyinIndex.Unit], index: Int) -> Bool {
        var i = index - 1
        while i >= 0 && units[i].isWhitespace { i -= 1 }
        if i >= 0 && units[i].isCJK { return true }

        var j = index + 1
        while j < units.count && units[j].isWhitespace { j += 1 }
        if j < units.count && units[j].isCJK { return true }

        return false
    }

    private static func bytesEqual(_ a: [UInt8], _ aOffset: Int, _ b: [UInt8], _ length: Int) -> Bool {
        for i in 0..<length {
            if a[aOffset + i] != b[i] { return false }
        }
        return true
    }

    private static func normalizeQuery(_ query: String) -> String {
        query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "ü", with: "v")
    }
}
