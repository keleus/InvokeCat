import Foundation

public enum ClipboardFilterKey: String, CaseIterable, Equatable, Hashable, Sendable {
    case app
    case type
    case pin
    case time

    public var displayName: String {
        switch self {
        case .app: return "应用"
        case .type: return "类型"
        case .pin: return "置顶"
        case .time: return "时间"
        }
    }

    public var hintText: String {
        switch self {
        case .app: return "app="
        case .type: return "type="
        case .pin: return "pin="
        case .time: return "time="
        }
    }

    static func parse(_ rawKey: String) -> ClipboardFilterKey? {
        switch rawKey.lowercased() {
        case "app":
            return .app
        case "type", "kind":
            return .type
        case "pin", "pinned":
            return .pin
        case "time", "date":
            return .time
        default:
            return nil
        }
    }
}

public enum ClipboardFilterOperator: String, Equatable, Hashable, Sendable {
    case equals = "="
    case notEquals = "!="
}

public struct ClipboardFilterToken: Identifiable, Equatable, Sendable {
    public let id: String
    public let key: ClipboardFilterKey
    public let op: ClipboardFilterOperator
    public let value: String
    public let rawToken: String
    public let range: Range<String.Index>

    public init(
        key: ClipboardFilterKey,
        op: ClipboardFilterOperator,
        value: String,
        rawToken: String,
        range: Range<String.Index>,
        offset: Int
    ) {
        self.id = "\(offset):\(key.rawValue)\(op.rawValue)\(value)"
        self.key = key
        self.op = op
        self.value = value
        self.rawToken = rawToken
        self.range = range
    }
}

public struct ClipboardIncompleteFilter: Equatable, Sendable {
    public let key: ClipboardFilterKey
    public let op: ClipboardFilterOperator
    public let partialValue: String
    public let range: Range<String.Index>
}

public struct ClipboardSearchQuery: Equatable, Sendable {
    public let rawQuery: String
    public let filters: [ClipboardFilterToken]
    public let keywords: [String]
    public let activeIncompleteFilter: ClipboardIncompleteFilter?

    public var isEmpty: Bool {
        filters.isEmpty && keywords.isEmpty
    }

    /// Parses a GitLab-style clipboard search query into structured filters and plain content keywords.
    ///
    /// Examples:
    /// - `hello world` -> searches content for both `hello` AND `world` (never matches app name)
    /// - `app=Chrome react` -> sourceApp matches `Chrome` AND content contains `react`
    /// - `app="Google Chrome" type=image` -> quoted app name + image kind
    /// - `app!=WeChat pin=true` -> excludes WeChat AND pinned items only
    public static func parse(_ input: String) -> ClipboardSearchQuery {
        var filters: [ClipboardFilterToken] = []
        var keywords: [String] = []
        var activeIncomplete: ClipboardIncompleteFilter?

        var idx = input.startIndex
        let end = input.endIndex

        while idx < end {
            while idx < end && input[idx].isWhitespace {
                idx = input.index(after: idx)
            }
            guard idx < end else { break }

            let tokenStart = idx
            let startedWithQuote = (input[idx] == "\"" || input[idx] == "'")
            var activeQuote: Character?
            var prevChar: Character?

            while idx < end {
                let ch = input[idx]
                if let quote = activeQuote {
                    if ch == quote {
                        activeQuote = nil
                    }
                    prevChar = ch
                    idx = input.index(after: idx)
                } else {
                    if ch.isWhitespace {
                        break
                    }
                    if (ch == "\"" || ch == "'") && (idx == tokenStart || prevChar == "=" || prevChar == "＝") {
                        activeQuote = ch
                    }
                    prevChar = ch
                    idx = input.index(after: idx)
                }
            }

            let tokenEnd = idx
            let tokenRange = tokenStart..<tokenEnd
            let rawToken = String(input[tokenRange])
            let isAtEndOfInput = (tokenEnd == end)

            if startedWithQuote {
                let unquoted = stripQuotes(rawToken).text
                if !unquoted.isEmpty {
                    keywords.append(unquoted)
                }
                continue
            }

            if let parsed = parseFilterToken(
                rawToken: rawToken,
                range: tokenRange,
                offset: input.distance(from: input.startIndex, to: tokenStart)
            ) {
                if !parsed.value.isEmpty {
                    filters.append(ClipboardFilterToken(
                        key: parsed.key,
                        op: parsed.op,
                        value: parsed.value,
                        rawToken: rawToken,
                        range: tokenRange,
                        offset: parsed.offset
                    ))
                }
                if isAtEndOfInput && !parsed.isClosedQuoted {
                    activeIncomplete = ClipboardIncompleteFilter(
                        key: parsed.key,
                        op: parsed.op,
                        partialValue: parsed.value,
                        range: tokenRange
                    )
                }
            } else {
                keywords.append(rawToken)
            }
        }

        return ClipboardSearchQuery(
            rawQuery: input,
            filters: filters,
            keywords: keywords,
            activeIncompleteFilter: activeIncomplete
        )
    }

    public func matches(_ item: ClipboardItem, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        matches(item, now: now, calendar: calendar, index: { PinyinIndex(text: $0) })
    }

    fileprivate func matches(_ item: ClipboardItem, now: Date, calendar: Calendar,
                             index: (String) -> PinyinIndex) -> Bool {
        // 1. Structured filters (AND)
        for filter in filters {
            let matched = Self.matchesFilter(filter, item: item, now: now, calendar: calendar)
            switch filter.op {
            case .equals:
                if !matched { return false }
            case .notEquals:
                if matched { return false }
            }
        }

        // 2. Default plain keywords: ONLY search content (AND)
        // Supports direct contiguous substring AND contiguous Chinese Pinyin / initials matching.
        if !keywords.isEmpty {
            let rawContent = item.searchableText
            let contentLower = rawContent.lowercased()
            var cachedPinyinIndex: PinyinIndex?
            var didBuildPinyinIndex = false

            for keyword in keywords {
                let kwLower = keyword.lowercased()
                if contentLower.contains(kwLower) {
                    continue
                }
                if !didBuildPinyinIndex {
                    didBuildPinyinIndex = true
                    if PinyinEngine.containsCJK(rawContent) {
                        cachedPinyinIndex = index(rawContent)
                    }
                }
                if let pinyinIndex = cachedPinyinIndex,
                   PinyinEngine.match(query: keyword, in: pinyinIndex) != nil {
                    continue
                }
                return false
            }
        }

        return true
    }

    public func filter(_ items: [ClipboardItem], now: Date = Date(), calendar: Calendar = .current) -> [ClipboardItem] {
        guard !isEmpty else { return items }
        return items.filter { matches($0, now: now, calendar: calendar) }
    }

    // MARK: - Query Manipulation Helpers (for GitLab-style Chip Bar)

    public func removingFilter(_ token: ClipboardFilterToken) -> String {
        guard token.range.lowerBound >= rawQuery.startIndex,
              token.range.upperBound <= rawQuery.endIndex else {
            return rawQuery
        }
        var updated = rawQuery
        updated.removeSubrange(token.range)
        let collapsed = updated
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return collapsed
    }

    public func applyingSuggestion(
        key: ClipboardFilterKey,
        op: ClipboardFilterOperator = .equals,
        value: String
    ) -> String {
        let cleanedValue = value.replacingOccurrences(of: "\"", with: "")
        let formattedValue = cleanedValue.contains(where: { $0.isWhitespace })
            ? "\"\(cleanedValue)\""
            : cleanedValue
        let tokenText = "\(key.rawValue)\(op.rawValue)\(formattedValue)"

        if let incomplete = activeIncompleteFilter,
           incomplete.key == key,
           incomplete.range.lowerBound >= rawQuery.startIndex,
           incomplete.range.upperBound <= rawQuery.endIndex {
            var updated = rawQuery
            updated.replaceSubrange(incomplete.range, with: "\(tokenText) ")
            return updated
        }

        if rawQuery.isEmpty {
            return "\(tokenText) "
        }
        if rawQuery.last?.isWhitespace == true {
            return "\(rawQuery)\(tokenText) "
        }
        return "\(rawQuery) \(tokenText) "
    }

    public func insertingFilterPrefix(_ key: ClipboardFilterKey) -> String {
        if let active = activeIncompleteFilter, active.key == key, active.partialValue.isEmpty {
            return rawQuery
        }
        let prefix = "\(key.rawValue)="
        if rawQuery.isEmpty {
            return prefix
        }
        if rawQuery.last?.isWhitespace == true {
            return "\(rawQuery)\(prefix)"
        }
        return "\(rawQuery) \(prefix)"
    }

    // MARK: - Filter Matching Implementation

    private static func matchesFilter(
        _ filter: ClipboardFilterToken,
        item: ClipboardItem,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        switch filter.key {
        case .app:
            return matchesApp(filter.value, item: item)
        case .type:
            return matchesType(filter.value, item: item)
        case .pin:
            return matchesPin(filter.value, item: item)
        case .time:
            return matchesTime(filter.value, item: item, now: now, calendar: calendar)
        }
    }

    public static func matchesAppName(_ query: String, appName: String, bundleID: String? = nil) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }

        let nameLower = appName.lowercased()
        if !nameLower.isEmpty {
            if nameLower.contains(q) {
                return true
            }
            let compactName = nameLower.replacingOccurrences(of: " ", with: "")
            let compactQuery = q.replacingOccurrences(of: " ", with: "")
            if !compactQuery.isEmpty && compactName.contains(compactQuery) {
                return true
            }
            let acronym = FuzzyMatcher.acronym(for: appName)
            if !acronym.isEmpty && acronym.hasPrefix(compactQuery) {
                return true
            }
            if PinyinEngine.matchesContiguously(query: q, in: appName) {
                return true
            }
            if compactQuery != q && PinyinEngine.matchesContiguously(query: compactQuery, in: appName) {
                return true
            }
        }

        if let bundle = bundleID?.lowercased(), !bundle.isEmpty {
            if q.contains(".") && bundle.contains(q) {
                return true
            }
            if let lastSegment = bundle.split(separator: ".").last, lastSegment.contains(q) {
                return true
            }
        }

        return false
    }

    private static func matchesApp(_ value: String, item: ClipboardItem) -> Bool {
        let name = item.sourceAppName ?? ""
        let bundle = item.sourceAppBundleID
        guard !name.isEmpty || !(bundle ?? "").isEmpty else { return false }
        return matchesAppName(value, appName: name, bundleID: bundle)
    }

    private static func matchesType(_ value: String, item: ClipboardItem) -> Bool {
        guard let targetKind = resolveKind(value) else { return false }
        return item.kind == targetKind
    }

    private static func resolveKind(_ value: String) -> ClipboardItemKind? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !v.isEmpty else { return nil }
        switch v {
        case "text", "txt", "t", "文本", "文字":
            return .text
        case "image", "img", "pic", "photo", "i", "图片", "图":
            return .image
        case "file", "files", "f", "文件":
            return .file
        default:
            if v.count >= 2 {
                if "text".hasPrefix(v) { return .text }
                if "image".hasPrefix(v) { return .image }
                if "file".hasPrefix(v) { return .file }
            }
            return nil
        }
    }

    private static func matchesPin(_ value: String, item: ClipboardItem) -> Bool {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch v {
        case "true", "yes", "1", "y", "on", "是", "置顶", "已置顶":
            return item.isPinned
        case "false", "no", "0", "n", "off", "否", "未置顶":
            return !item.isPinned
        default:
            if v.count >= 2 && "true".hasPrefix(v) { return item.isPinned }
            if v.count >= 2 && "false".hasPrefix(v) { return !item.isPinned }
            return false
        }
    }

    private static func matchesTime(
        _ value: String,
        item: ClipboardItem,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !v.isEmpty else { return false }

        switch v {
        case "today", "今天", "今日":
            return calendar.isDate(item.createdAt, inSameDayAs: now)
        case "yesterday", "昨天", "昨日":
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return false }
            return calendar.isDate(item.createdAt, inSameDayAs: yesterday)
        case "week", "本周", "7天":
            return item.createdAt >= now.addingTimeInterval(-7 * 86400)
        case "month", "本月", "30天":
            return item.createdAt >= now.addingTimeInterval(-30 * 86400)
        default:
            break
        }

        // Relative duration: e.g. 30m, 2h, 7d
        if v.count >= 2, let unit = v.last, let num = Int(v.dropLast()), num > 0 {
            let seconds: TimeInterval
            switch unit {
            case "m": seconds = TimeInterval(num) * 60
            case "h": seconds = TimeInterval(num) * 3600
            case "d": seconds = TimeInterval(num) * 86400
            default: seconds = -1
            }
            if seconds > 0 {
                return item.createdAt >= now.addingTimeInterval(-seconds)
            }
        }

        // Exact calendar day: YYYY-MM-DD
        let parts = v.split(separator: "-")
        if parts.count == 3,
           let year = Int(parts[0]),
           let month = Int(parts[1]),
           let day = Int(parts[2]),
           let targetDate = calendar.date(from: DateComponents(year: year, month: month, day: day)) {
            return calendar.isDate(item.createdAt, inSameDayAs: targetDate)
        }

        return false
    }

    // MARK: - Token Parsing Helpers

    private struct ParsedFilterParts {
        let key: ClipboardFilterKey
        let op: ClipboardFilterOperator
        let value: String
        let isClosedQuoted: Bool
        let offset: Int
    }

    private static func parseFilterToken(
        rawToken: String,
        range: Range<String.Index>,
        offset: Int
    ) -> ParsedFilterParts? {
        guard let eqIndex = rawToken.firstIndex(where: { $0 == "=" || $0 == "＝" }) else {
            return nil
        }

        let op: ClipboardFilterOperator
        let keySlice: Substring

        if eqIndex > rawToken.startIndex {
            let beforeEq = rawToken.index(before: eqIndex)
            if rawToken[beforeEq] == "!" || rawToken[beforeEq] == "！" {
                op = .notEquals
                keySlice = rawToken[rawToken.startIndex..<beforeEq]
            } else {
                op = .equals
                keySlice = rawToken[rawToken.startIndex..<eqIndex]
            }
        } else {
            return nil
        }

        guard let key = ClipboardFilterKey.parse(String(keySlice)) else {
            return nil
        }

        let rawValue = String(rawToken[rawToken.index(after: eqIndex)...])
        let unquoted = stripQuotes(rawValue)

        return ParsedFilterParts(
            key: key,
            op: op,
            value: unquoted.text,
            isClosedQuoted: unquoted.isClosedQuoted,
            offset: offset
        )
    }

    private static func stripQuotes(_ text: String) -> (text: String, isClosedQuoted: Bool) {
        guard let first = text.first, first == "\"" || first == "'" else {
            return (text, false)
        }
        if text.count >= 2 && text.last == first {
            return (String(text.dropFirst().dropLast()), true)
        }
        return (String(text.dropFirst()), false)
    }
}

/// Serializes index creation off the UI thread. Only misses in literal searches need pinyin.
public actor ClipboardSearchIndex {
    private final class Entry {
        let value: PinyinIndex
        init(_ text: String) { value = PinyinIndex(text: text) }
    }

    private let indexes = NSCache<NSString, Entry>()

    public init() {
        indexes.totalCostLimit = 48 * 1024 * 1024
        indexes.countLimit = 4096
    }

    public func filter(_ items: [ClipboardItem], query: ClipboardSearchQuery,
                       now: Date = Date(), calendar: Calendar = .current) throws -> [ClipboardItem] {
        try Task.checkCancellation()
        guard !query.isEmpty else { return items }
        var results: [ClipboardItem] = []
        for item in items {
            try Task.checkCancellation()
            let matched = query.matches(item, now: now, calendar: calendar) { text in
                let key = item.contentHash as NSString
                if let cached = indexes.object(forKey: key) { return cached.value }
                let entry = Entry(text)
                // Estimate storage for characters, readings and their UTF-8 bytes.
                indexes.setObject(entry, forKey: key, cost: entry.value.units.count * 192)
                return entry.value
            }
            if matched { results.append(item) }
        }
        return results
    }
}
