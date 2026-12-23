import Foundation

public struct TimeFormatOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let value: String
    public let detail: String

    public init(id: String, label: String, value: String, detail: String) {
        self.id = id
        self.label = label
        self.value = value
        self.detail = detail
    }
}

public struct TimeConversionResult: Equatable, Sendable {
    public let date: Date
    public let sourceDescription: String
    public let hasMilliseconds: Bool
    public let relativeDescription: String
    public let options: [TimeFormatOption]

    public init(
        date: Date,
        sourceDescription: String,
        hasMilliseconds: Bool,
        relativeDescription: String,
        options: [TimeFormatOption]
    ) {
        self.date = date
        self.sourceDescription = sourceDescription
        self.hasMilliseconds = hasMilliseconds
        self.relativeDescription = relativeDescription
        self.options = options
    }
}

public enum TimeConverter {
    public struct ParsedTimestamp: Equatable, Sendable {
        public let date: Date
        public let unitLabel: String
        public let hasMilliseconds: Bool
    }

    /// Parses 10-digit (seconds), 13-digit (milliseconds), 16-digit (microseconds),
    /// 19-digit (nanoseconds), or decimal-second Unix timestamps.
    /// Automatically strips surrounding quotes, backticks, whitespace, and trailing punctuation from JSON/logs.
    public static func parseTimestamp(_ raw: String) -> ParsedTimestamp? {
        let cleaned = stripTimestampWrappers(raw)
        guard !cleaned.isEmpty else { return nil }

        // Decimal seconds (e.g. 1766470930.456)
        if cleaned.contains(".") {
            let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  parts[0].count == 10,
                  parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
                  !parts[1].isEmpty, parts[1].count <= 9,
                  parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
                  let val = Double(cleaned),
                  val >= 100_000_000, val <= 4_102_444_800 else {
                return nil
            }
            let ms = Int((val.truncatingRemainder(dividingBy: 1.0) * 1000.0).rounded()) % 1000
            return ParsedTimestamp(
                date: Date(timeIntervalSince1970: val),
                unitLabel: "秒级时间戳",
                hasMilliseconds: ms != 0
            )
        }

        guard cleaned.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }

        switch cleaned.count {
        case 10:
            guard let val = Double(cleaned), val >= 100_000_000, val <= 4_102_444_800 else { return nil }
            return ParsedTimestamp(
                date: Date(timeIntervalSince1970: val),
                unitLabel: "秒级时间戳",
                hasMilliseconds: false
            )
        case 13:
            guard let intVal = Int64(cleaned),
                  intVal >= 100_000_000_000, intVal <= 4_102_444_800_000 else { return nil }
            let seconds = Double(intVal) / 1000.0
            return ParsedTimestamp(
                date: Date(timeIntervalSince1970: seconds),
                unitLabel: "毫秒级时间戳",
                hasMilliseconds: (intVal % 1000) != 0
            )
        case 16:
            guard let intVal = Int64(cleaned),
                  intVal >= 100_000_000_000_000, intVal <= 4_102_444_800_000_000 else { return nil }
            let seconds = Double(intVal) / 1_000_000.0
            return ParsedTimestamp(
                date: Date(timeIntervalSince1970: seconds),
                unitLabel: "微秒级时间戳",
                hasMilliseconds: ((intVal / 1000) % 1000) != 0
            )
        case 19:
            guard let val = Double(cleaned),
                  val >= 100_000_000_000_000_000, val <= 4_102_444_800_000_000_000 else { return nil }
            let seconds = val / 1_000_000_000.0
            let ms = Int((seconds.truncatingRemainder(dividingBy: 1.0) * 1000.0).rounded()) % 1000
            return ParsedTimestamp(
                date: Date(timeIntervalSince1970: seconds),
                unitLabel: "纳秒级时间戳",
                hasMilliseconds: ms != 0
            )
        default:
            return nil
        }
    }

    /// Formats a parsed timestamp cleanly as local datetime (with `.SSS` only when milliseconds are non-zero).
    public static func formatNormalDateTime(
        _ date: Date,
        includeMilliseconds: Bool = false,
        timeZone: TimeZone = .current
    ) -> String {
        format(date, pattern: includeMilliseconds ? "yyyy-MM-dd HH:mm:ss.SSS" : "yyyy-MM-dd HH:mm:ss", timeZone: timeZone)
    }

    /// Parses an arbitrary date, datetime, timestamp, ISO-8601, Chinese date, or relative expression.
    public static func parse(
        _ raw: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> (date: Date, sourceDescription: String, hasMilliseconds: Bool, isFromTimestamp: Bool)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            return (now, "当前时间", false, false)
        }

        let lower = trimmed.lowercased()

        // 1. Named relative keywords
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        switch lower {
        case "now", "现在", "当前", "当前时间", "此刻":
            return (now, "当前时间", false, false)
        case "today", "今天", "今日":
            return (calendar.startOfDay(for: now), "今天零点", false, false)
        case "yesterday", "昨天", "昨日":
            if let d = calendar.date(byAdding: .day, value: -1, to: now) {
                return (d, "昨天此时", false, false)
            }
        case "tomorrow", "明天", "明日":
            if let d = calendar.date(byAdding: .day, value: 1, to: now) {
                return (d, "明天此时", false, false)
            }
        case "前天":
            if let d = calendar.date(byAdding: .day, value: -2, to: now) {
                return (d, "前天此时", false, false)
            }
        case "后天":
            if let d = calendar.date(byAdding: .day, value: 2, to: now) {
                return (d, "后天此时", false, false)
            }
        default:
            break
        }

        // 2. Relative offset (e.g. "now + 1d", "now-2h", "+30m", "-7天", "+1周")
        if let offsetDate = parseRelativeOffset(trimmed, now: now, calendar: calendar) {
            return (offsetDate, "相对时间偏移", false, false)
        }

        // 3. Unix timestamp (10 / 13 / 16 / 19 digits or decimal seconds)
        if let ts = parseTimestamp(trimmed) {
            return (ts.date, ts.unitLabel, ts.hasMilliseconds, true)
        }

        let unquoted = stripTimestampWrappers(trimmed)

        // 4. Compact pure numeric dates (yyyyMMdd / yyyyMMddHHmmss / yyyyMMddHHmmssSSS)
        if let compact = parseCompactNumericDate(unquoted, timeZone: timeZone) {
            return (compact.date, "紧凑日期格式", compact.hasMs, false)
        }

        // 5. ISO 8601 / RFC 3339
        if let isoDate = parseISO8601(unquoted) {
            let hasMs = unquoted.contains(".")
            return (isoDate, "ISO 8601 时间", hasMs, false)
        }

        // 6. Chinese date/time strings (e.g. 2026年12月23日 14时22分10秒 / 12月23日 14:22)
        if let cnDate = parseChineseDate(unquoted, now: now, timeZone: timeZone) {
            return (cnDate, "中文日期格式", false, false)
        }

        // 7. Common DateFormatter patterns (dash, slash, dot, RFC2822, English, time-only)
        if let formatted = parseCommonDateFormats(unquoted, now: now, timeZone: timeZone) {
            return (formatted.date, formatted.source, formatted.hasMs, false)
        }

        return nil
    }

    /// Converts an arbitrary time/timestamp input into all commonly needed output formats.
    public static func convert(
        _ raw: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> TimeConversionResult? {
        guard let parsed = parse(raw, now: now, timeZone: timeZone) else { return nil }
        let date = parsed.date
        let secondsInt = Int64(date.timeIntervalSince1970.rounded(.towardZero))
        let millisInt = Int64((date.timeIntervalSince1970 * 1000.0).rounded())

        let localStandard = format(date, pattern: "yyyy-MM-dd HH:mm:ss", timeZone: timeZone)
        let localMillis = format(date, pattern: "yyyy-MM-dd HH:mm:ss.SSS", timeZone: timeZone)
        let isoLocal = formatISO8601(date, timeZone: timeZone, includeMilliseconds: parsed.hasMilliseconds)
        let isoUTC = formatISO8601(date, timeZone: TimeZone(secondsFromGMT: 0)!, includeMilliseconds: parsed.hasMilliseconds)
        let utcStandard = format(date, pattern: "yyyy-MM-dd HH:mm:ss", timeZone: TimeZone(secondsFromGMT: 0)!) + " UTC"
        let chineseDate = formatChineseWithWeekday(date, timeZone: timeZone)
        let compact = format(date, pattern: "yyyyMMddHHmmss", timeZone: timeZone)
        let tzLabel = timeZoneShortOffset(timeZone, for: date)

        let localOpt = TimeFormatOption(
            id: "local",
            label: "本地时间",
            value: localStandard,
            detail: "标准格式 (\(tzLabel))"
        )
        let localMsOpt = TimeFormatOption(
            id: "localMs",
            label: "本地时间（含毫秒）",
            value: localMillis,
            detail: "精确到毫秒 (\(tzLabel))"
        )
        let tsSecOpt = TimeFormatOption(
            id: "tsSec",
            label: "Unix 时间戳（秒）",
            value: "\(secondsInt)",
            detail: "10 位秒级时间戳"
        )
        let tsMsOpt = TimeFormatOption(
            id: "tsMs",
            label: "Unix 时间戳（毫秒）",
            value: "\(millisInt)",
            detail: "13 位毫秒级时间戳"
        )
        let isoLocalOpt = TimeFormatOption(
            id: "isoLocal",
            label: "ISO 8601（本地时区）",
            value: isoLocal,
            detail: "RFC 3339 带时区偏移"
        )
        let isoUTCOpt = TimeFormatOption(
            id: "isoUTC",
            label: "ISO 8601（UTC）",
            value: isoUTC,
            detail: "国际标准零时区"
        )
        let utcOpt = TimeFormatOption(
            id: "utc",
            label: "UTC 标准时间",
            value: utcStandard,
            detail: "协调世界时"
        )
        let cnOpt = TimeFormatOption(
            id: "chinese",
            label: "中文日期时间",
            value: chineseDate,
            detail: "含星期"
        )
        let compactOpt = TimeFormatOption(
            id: "compact",
            label: "紧凑数字格式",
            value: compact,
            detail: "yyyyMMddHHmmss"
        )

        var options: [TimeFormatOption] = []
        if parsed.isFromTimestamp {
            options.append(localOpt)
            if parsed.hasMilliseconds {
                options.append(localMsOpt)
            }
            options.append(tsMsOpt)
            options.append(tsSecOpt)
            options.append(isoLocalOpt)
            options.append(isoUTCOpt)
            options.append(utcOpt)
            options.append(cnOpt)
            options.append(compactOpt)
        } else {
            options.append(tsMsOpt)
            options.append(tsSecOpt)
            options.append(localOpt)
            if parsed.hasMilliseconds {
                options.append(localMsOpt)
            }
            options.append(isoLocalOpt)
            options.append(isoUTCOpt)
            options.append(utcOpt)
            options.append(cnOpt)
            options.append(compactOpt)
        }

        return TimeConversionResult(
            date: date,
            sourceDescription: parsed.sourceDescription,
            hasMilliseconds: parsed.hasMilliseconds,
            relativeDescription: relativeString(from: date, to: now),
            options: options
        )
    }

    /// Converts direct launcher queries with explicit time prefixes (e.g. `ts 2026-12-23`, `time now`, `时间 昨天`)
    /// or direct non-timestamp date strings (e.g. `2026-12-23 14:22:10`).
    public static func convertFromLauncherQuery(
        _ raw: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> TimeConversionResult? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let prefixes = ["ts ", "time ", "date ", "timestamp ", "时间 ", "时间戳 "]
        let lower = trimmed.lowercased()
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                let payload = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return convert(payload, now: now, timeZone: timeZone)
            }
        }

        // Direct date string without prefix (avoid matching plain numbers or short words like "now"/"今天" in main search)
        guard looksLikeExplicitDateString(trimmed) else { return nil }
        return convert(trimmed, now: now, timeZone: timeZone)
    }

    // MARK: - Private Helpers

    private static func stripTimestampWrappers(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = s.last, last == "," || last == ";" {
            s.removeLast()
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let pairs: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("`", "`")]
        for (open, close) in pairs {
            if s.count >= 2, s.first == open, s.last == close {
                s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return s
    }

    private static func looksLikeExplicitDateString(_ text: String) -> Bool {
        let unquoted = stripTimestampWrappers(text)
        guard unquoted.count >= 6 else { return false }
        // Exclude pure numbers (timestamps are handled by TextTransformCodec.autoDetectDecodes, numbers by ChineseNumeralConverter)
        if unquoted.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) {
            return false
        }
        let hasDateSeparator = unquoted.contains("-") || unquoted.contains("/") || unquoted.contains("年") || unquoted.contains("T")
        guard hasDateSeparator, unquoted.contains(where: { $0.isASCII && $0.isNumber }) else {
            return false
        }
        return true
    }

    private static func parseRelativeOffset(_ text: String, now: Date, calendar: Calendar) -> Date? {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if body.hasPrefix("now") {
            body = String(body.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if body.hasPrefix("现在") || body.hasPrefix("当前") {
            body = String(body.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let signChar = body.first, signChar == "+" || signChar == "-" else { return nil }
        let sign = (signChar == "-") ? -1 : 1
        let rest = String(body.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }

        let digitPrefix = rest.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digitPrefix.isEmpty, let amount = Int(digitPrefix), amount <= 100_000 else { return nil }
        let unit = String(rest.dropFirst(digitPrefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)

        let delta = sign * amount
        switch unit {
        case "s", "sec", "secs", "second", "seconds", "秒":
            return calendar.date(byAdding: .second, value: delta, to: now)
        case "m", "min", "mins", "minute", "minutes", "分", "分钟":
            return calendar.date(byAdding: .minute, value: delta, to: now)
        case "h", "hr", "hrs", "hour", "hours", "时", "小时":
            return calendar.date(byAdding: .hour, value: delta, to: now)
        case "d", "day", "days", "天", "日":
            return calendar.date(byAdding: .day, value: delta, to: now)
        case "w", "wk", "week", "weeks", "周", "星期":
            return calendar.date(byAdding: .weekOfYear, value: delta, to: now)
        default:
            return nil
        }
    }

    private static func parseCompactNumericDate(_ text: String, timeZone: TimeZone) -> (date: Date, hasMs: Bool)? {
        guard text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let pattern: String
        let hasMs: Bool
        switch text.count {
        case 8:
            pattern = "yyyyMMdd"
            hasMs = false
        case 14:
            pattern = "yyyyMMddHHmmss"
            hasMs = false
        case 17:
            pattern = "yyyyMMddHHmmssSSS"
            hasMs = !text.hasSuffix("000")
        default:
            return nil
        }

        // Guard plausible year range (1970...2100) so arbitrary 8-digit numbers don't false-match
        guard let year = Int(text.prefix(4)), (1970...2100).contains(year) else { return nil }
        let fmt = makeFormatter(pattern: pattern, timeZone: timeZone)
        fmt.isLenient = false
        guard let date = fmt.date(from: text) else { return nil }
        return (date, hasMs)
    }

    private static func parseISO8601(_ text: String) -> Date? {
        guard text.contains("T") || text.contains("t") else { return nil }
        let normalized = text.replacingOccurrences(of: "t", with: "T").replacingOccurrences(of: "z", with: "Z")

        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: normalized) { return d }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let d = standard.date(from: normalized) { return d }

        // Handle timezone without colon (e.g. +0800) or without timezone (treat as local)
        let patterns = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm"
        ]
        for pattern in patterns {
            let fmt = makeFormatter(pattern: pattern, timeZone: .current)
            if let d = fmt.date(from: normalized) { return d }
        }
        return nil
    }

    private static func parseChineseDate(_ text: String, now: Date, timeZone: TimeZone) -> Date? {
        guard text.contains("年") || text.contains("月") else { return nil }
        var normalized = text
            .replacingOccurrences(of: "点", with: "时")
            .replacingOccurrences(of: "号", with: "日")
        // Strip trailing weekday if present (e.g. "星期三" / "周三")
        if let range = normalized.range(of: #"\s*(星期|周)[一二三四五六日天]$"#, options: .regularExpression) {
            normalized.removeSubrange(range)
        }
        normalized = normalized.trimmingCharacters(in: .whitespacesAndNewlines)

        let fullPatterns = [
            "yyyy年M月d日 HH时mm分ss秒",
            "yyyy年M月d日 H时m分s秒",
            "yyyy年M月d日 HH时mm分",
            "yyyy年M月d日 H时m分",
            "yyyy年M月d日 HH:mm:ss",
            "yyyy年M月d日 HH:mm",
            "yyyy年M月d日HH:mm:ss",
            "yyyy年M月d日HH:mm",
            "yyyy年M月d日"
        ]
        for pattern in fullPatterns {
            let fmt = makeFormatter(pattern: pattern, timeZone: timeZone)
            fmt.isLenient = false
            if let d = fmt.date(from: normalized) { return d }
        }

        // Month-day without year (defaults to current year)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let currentYear = cal.component(.year, from: now)
        let withYear = "\(currentYear)年\(normalized)"
        for pattern in fullPatterns {
            let fmt = makeFormatter(pattern: pattern, timeZone: timeZone)
            fmt.isLenient = false
            if let d = fmt.date(from: withYear) { return d }
        }

        return nil
    }

    private static func parseCommonDateFormats(
        _ text: String,
        now: Date,
        timeZone: TimeZone
    ) -> (date: Date, source: String, hasMs: Bool)? {
        let patterns: [(pattern: String, source: String, hasMs: Bool)] = [
            ("yyyy-MM-dd HH:mm:ss.SSS", "标准日期时间", true),
            ("yyyy-MM-dd HH:mm:ss", "标准日期时间", false),
            ("yyyy-MM-dd HH:mm", "日期时间", false),
            ("yyyy-MM-dd", "日期", false),
            ("yyyy-M-d H:m:s", "日期时间", false),
            ("yyyy-M-d H:m", "日期时间", false),
            ("yyyy-M-d", "日期", false),
            ("yyyy/MM/dd HH:mm:ss.SSS", "斜杠日期时间", true),
            ("yyyy/MM/dd HH:mm:ss", "斜杠日期时间", false),
            ("yyyy/MM/dd HH:mm", "斜杠日期时间", false),
            ("yyyy/MM/dd", "斜杠日期", false),
            ("yyyy/M/d H:m:s", "斜杠日期时间", false),
            ("yyyy/M/d H:m", "斜杠日期时间", false),
            ("yyyy/M/d", "斜杠日期", false),
            ("yyyy.MM.dd HH:mm:ss", "点分日期时间", false),
            ("yyyy.MM.dd HH:mm", "点分日期时间", false),
            ("yyyy.MM.dd", "点分日期", false),
            ("yyyy.M.d", "点分日期", false),
            ("yyyy-MM-dd HH:mm:ss Z", "带时区日期时间", false),
            ("yyyy-MM-dd HH:mm:ss zzz", "带时区日期时间", false),
            ("MM/dd/yyyy HH:mm:ss", "美式日期时间", false),
            ("MM/dd/yyyy", "美式日期", false),
            ("EEE, dd MMM yyyy HH:mm:ss zzz", "RFC 2822 时间", false),
            ("EEE, d MMM yyyy HH:mm:ss Z", "RFC 2822 时间", false),
            ("dd MMM yyyy HH:mm:ss zzz", "英文日期时间", false),
            ("MMM d, yyyy HH:mm:ss", "英文日期时间", false),
            ("MMM d, yyyy", "英文日期", false),
            ("yyyy MMM d", "英文日期", false)
        ]

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = timeZone
        fmt.isLenient = false

        for entry in patterns {
            fmt.dateFormat = entry.pattern
            if let date = fmt.date(from: text) {
                return (date, entry.source, entry.hasMs)
            }
        }

        // Time-only input (e.g. 14:22:10 or 14:22) -> combine with today's local date
        let todayPrefix = format(now, pattern: "yyyy-MM-dd", timeZone: timeZone)
        let timeOnlyPatterns: [(String, Bool)] = [
            ("yyyy-MM-dd HH:mm:ss.SSS", true),
            ("yyyy-MM-dd HH:mm:ss", false),
            ("yyyy-MM-dd HH:mm", false),
            ("yyyy-MM-dd H:m:s", false),
            ("yyyy-MM-dd H:m", false)
        ]
        if text.contains(":") && !text.contains("-") && !text.contains("/") && !text.contains(" ") {
            let combined = "\(todayPrefix) \(text)"
            for (pattern, hasMs) in timeOnlyPatterns {
                fmt.dateFormat = pattern
                if let date = fmt.date(from: combined) {
                    return (date, "今日时刻", hasMs)
                }
            }
        }

        return nil
    }

    private static func makeFormatter(pattern: String, timeZone: TimeZone) -> DateFormatter {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = timeZone
        fmt.dateFormat = pattern
        return fmt
    }

    private static func format(_ date: Date, pattern: String, timeZone: TimeZone) -> String {
        makeFormatter(pattern: pattern, timeZone: timeZone).string(from: date)
    }

    private static func formatISO8601(_ date: Date, timeZone: TimeZone, includeMilliseconds: Bool) -> String {
        let iso = ISO8601DateFormatter()
        iso.timeZone = timeZone
        iso.formatOptions = includeMilliseconds
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return iso.string(from: date)
    }

    private static func formatChineseWithWeekday(_ date: Date, timeZone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let weekdays = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
        let weekdayIdx = max(0, min(6, cal.component(.weekday, from: date) - 1))
        let base = format(date, pattern: "yyyy年MM月dd日 HH:mm:ss", timeZone: timeZone)
        return "\(base) \(weekdays[weekdayIdx])"
    }

    private static func timeZoneShortOffset(_ timeZone: TimeZone, for date: Date) -> String {
        let sec = timeZone.secondsFromGMT(for: date)
        let sign = sec >= 0 ? "+" : "-"
        let absSec = abs(sec)
        let hours = absSec / 3600
        let mins = (absSec % 3600) / 60
        if mins == 0 {
            return String(format: "UTC%@%02d:00", sign, hours)
        }
        return String(format: "UTC%@%02d:%02d", sign, hours, mins)
    }

    private static func relativeString(from target: Date, to now: Date) -> String {
        let diff = Int(target.timeIntervalSince(now).rounded())
        let absDiff = abs(diff)
        if absDiff < 5 { return "当前时刻" }
        let suffix = diff < 0 ? "前" : "后"
        if absDiff < 60 { return "\(absDiff) 秒\(suffix)" }
        if absDiff < 3600 { return "\(absDiff / 60) 分钟\(suffix)" }
        if absDiff < 86400 { return "\(absDiff / 3600) 小时\(suffix)" }
        if absDiff < 86400 * 365 { return "\(absDiff / 86400) 天\(suffix)" }
        let years = Double(absDiff) / (86400.0 * 365.0)
        return String(format: "%.1f 年%@", years, suffix)
    }
}
