import CryptoKit
import Foundation

public enum TextTransformKind: String, Codable, Equatable, Hashable, Sendable {
    case base64Decode
    case base64Encode
    case base64URLSafeEncode
    case urlDecode
    case urlEncodeComponent
    case urlEncodeFull
    case jwtDecode
    case unicodeDecode
    case unicodeEncode
    case htmlDecode
    case htmlEncode
    case hexDecode
    case hexEncode
    case jsonPretty
    case jsonMinify
    case timestampToDate
    case dateToTimestamp
    case md5Hash
    case sha256Hash
    case uppercase
    case lowercase
}

public enum TextTransformCategory: String, Sendable {
    case detected = "智能识别"
    case url = "URL 编解码"
    case base64 = "Base64"
    case escape = "Unicode / HTML / Hex"
    case structured = "JSON / 时间戳 / 摘要"
    case textCase = "文本格式"
}

public struct TextTransformCandidate: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: TextTransformKind
    public let category: TextTransformCategory
    public let badge: String
    public let title: String
    public let output: String
    public let isAutoDetectedDecode: Bool

    public init(
        kind: TextTransformKind,
        category: TextTransformCategory,
        badge: String,
        title: String,
        output: String,
        isAutoDetectedDecode: Bool = false
    ) {
        self.id = kind.rawValue
        self.kind = kind
        self.category = category
        self.badge = badge
        self.title = title
        self.output = output
        self.isAutoDetectedDecode = isAutoDetectedDecode
    }
}

public enum TextTransformCodec {
    // MARK: - Primary Auto-Detections (shown automatically on level 1)

    /// Detects structured encodings in `raw` that should be surfaced automatically (Base64, JWT, URL-encoded, Unicode escape, HTML entities, Unix timestamp, Hex).
    public static func autoDetectDecodes(_ raw: String) -> [TextTransformCandidate] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [TextTransformCandidate] = []

        // 1. JWT (check before Base64 so JWT gets rich header+payload decode)
        if let jwt = decodeJWT(trimmed) {
            results.append(TextTransformCandidate(
                kind: .jwtDecode,
                category: .detected,
                badge: "JWT 解码",
                title: "JWT Header & Payload",
                output: jwt,
                isAutoDetectedDecode: true
            ))
        }

        // 2. Base64
        if let b64 = Base64Codec.detectAndDecode(trimmed) {
            results.append(TextTransformCandidate(
                kind: .base64Decode,
                category: .detected,
                badge: b64.isURLSafe ? "Base64 URL 解码" : "Base64 解码",
                title: "解码明文",
                output: b64.decodedText,
                isAutoDetectedDecode: true
            ))
        }

        // 3. URL Percent-Encoded
        if let urlDecoded = detectAndDecodeURL(trimmed) {
            results.append(TextTransformCandidate(
                kind: .urlDecode,
                category: .detected,
                badge: "URL 解码",
                title: "URL Decode 结果",
                output: urlDecoded,
                isAutoDetectedDecode: true
            ))
        }

        // 4. Unicode Escape (\uXXXX)
        if let uniDecoded = detectAndDecodeUnicode(trimmed) {
            results.append(TextTransformCandidate(
                kind: .unicodeDecode,
                category: .detected,
                badge: "Unicode 解码",
                title: "Unicode 反转义结果",
                output: uniDecoded,
                isAutoDetectedDecode: true
            ))
        }

        // 5. HTML Entities
        if let htmlDecoded = detectAndDecodeHTML(trimmed) {
            results.append(TextTransformCandidate(
                kind: .htmlDecode,
                category: .detected,
                badge: "HTML 解码",
                title: "HTML 实体解码结果",
                output: htmlDecoded,
                isAutoDetectedDecode: true
            ))
        }

        // 6. Hex String (0x... or \x...)
        if let hexDecoded = detectAndDecodeHex(trimmed) {
            results.append(TextTransformCandidate(
                kind: .hexDecode,
                category: .detected,
                badge: "Hex 解码",
                title: "十六进制解码文本",
                output: hexDecoded,
                isAutoDetectedDecode: true
            ))
        }

        // 7. Unix Timestamp (10 or 13 digits)
        if let dateStr = detectAndConvertTimestamp(trimmed) {
            results.append(TextTransformCandidate(
                kind: .timestampToDate,
                category: .detected,
                badge: "时间戳",
                title: "本地时间转换",
                output: dateStr,
                isAutoDetectedDecode: true
            ))
        }

        return results
    }

    // MARK: - Secondary Submenu Candidates (full encode/decode/format toolkit)

    /// Generates the full ordered list of secondary-menu transforms for a given input string.
    /// Auto-applicable decodes and formatters are placed first, followed by URL Encode/Decode, Base64, Unicode/HTML/Hex, JSON/Timestamp, Hashes, and Case transforms.
    public static func secondaryMenuCandidates(for raw: String) -> [TextTransformCandidate] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }

        var list: [TextTransformCandidate] = []
        var seen = Set<TextTransformKind>()

        func appendUnique(_ item: TextTransformCandidate) {
            if seen.insert(item.kind).inserted {
                list.append(item)
            }
        }

        // 1. Applicable decodes first (so chained transforms like Base64 -> URL Decode sit right at the top!)
        for detected in autoDetectDecodes(raw) {
            appendUnique(detected)
        }

        // 2. URL Encode & Decode (always directly available in secondary menu)
        if let decoded = decodeURL(raw), decoded != raw {
            appendUnique(TextTransformCandidate(
                kind: .urlDecode,
                category: .url,
                badge: "URL",
                title: "URL Decode（解码）",
                output: decoded
            ))
        }
        appendUnique(TextTransformCandidate(
            kind: .urlEncodeComponent,
            category: .url,
            badge: "URL",
            title: "URL Encode（参数值编码）",
            output: urlEncodeComponent(raw)
        ))
        let fullEncoded = urlEncodeFull(raw)
        if fullEncoded != urlEncodeComponent(raw) {
            appendUnique(TextTransformCandidate(
                kind: .urlEncodeFull,
                category: .url,
                badge: "URL",
                title: "URL Encode（保留链接结构）",
                output: fullEncoded
            ))
        }

        // 3. Base64
        let stdB64 = Base64Codec.encode(raw)
        appendUnique(TextTransformCandidate(
            kind: .base64Encode,
            category: .base64,
            badge: "Base64",
            title: "Base64 编码（标准）",
            output: stdB64
        ))
        let urlSafeB64 = Base64Codec.encodeURLSafe(raw)
        if urlSafeB64 != stdB64 {
            appendUnique(TextTransformCandidate(
                kind: .base64URLSafeEncode,
                category: .base64,
                badge: "Base64",
                title: "Base64 编码（URL-Safe 无填充）",
                output: urlSafeB64
            ))
        }

        // 4. JSON formatting / minifying (when valid JSON)
        if let prettyJSON = formatJSON(trimmed, pretty: true) {
            appendUnique(TextTransformCandidate(
                kind: .jsonPretty,
                category: .structured,
                badge: "JSON",
                title: "JSON 美化格式化",
                output: prettyJSON
            ))
        }
        if let minJSON = formatJSON(trimmed, pretty: false), minJSON != trimmed {
            appendUnique(TextTransformCandidate(
                kind: .jsonMinify,
                category: .structured,
                badge: "JSON",
                title: "JSON 压缩为单行",
                output: minJSON
            ))
        }

        // 5. Date -> Unix Timestamp
        if let ts = convertDateStringToTimestamp(trimmed) {
            appendUnique(TextTransformCandidate(
                kind: .dateToTimestamp,
                category: .structured,
                badge: "时间戳",
                title: "转为 Unix 时间戳（秒）",
                output: ts
            ))
        }

        // 6. Unicode / HTML / Hex
        let uniEncoded = encodeUnicode(raw)
        if uniEncoded != raw {
            appendUnique(TextTransformCandidate(
                kind: .unicodeEncode,
                category: .escape,
                badge: "Unicode",
                title: "Unicode 编码 (\\uXXXX)",
                output: uniEncoded
            ))
        }

        let htmlEncoded = encodeHTML(raw)
        if htmlEncoded != raw {
            appendUnique(TextTransformCandidate(
                kind: .htmlEncode,
                category: .escape,
                badge: "HTML",
                title: "HTML 实体编码",
                output: htmlEncoded
            ))
        }

        appendUnique(TextTransformCandidate(
            kind: .hexEncode,
            category: .escape,
            badge: "Hex",
            title: "Hex（十六进制 UTF-8）编码",
            output: encodeHex(raw)
        ))

        // 7. Cryptographic hashes (MD5 / SHA-256)
        appendUnique(TextTransformCandidate(
            kind: .md5Hash,
            category: .structured,
            badge: "MD5",
            title: "计算 MD5 摘要",
            output: md5Hex(raw)
        ))
        appendUnique(TextTransformCandidate(
            kind: .sha256Hash,
            category: .structured,
            badge: "SHA256",
            title: "计算 SHA-256 摘要",
            output: sha256Hex(raw)
        ))

        // 8. Case transforms (only when text contains ASCII letters that actually change)
        let upper = raw.uppercased()
        if upper != raw {
            appendUnique(TextTransformCandidate(
                kind: .uppercase,
                category: .textCase,
                badge: "ABC",
                title: "转为全大写 (UPPERCASE)",
                output: upper
            ))
        }
        let lower = raw.lowercased()
        if lower != raw {
            appendUnique(TextTransformCandidate(
                kind: .lowercase,
                category: .textCase,
                badge: "abc",
                title: "转为全小写 (lowercase)",
                output: lower
            ))
        }

        return list
    }

    // MARK: - URL Encode / Decode

    public static func urlEncodeComponent(_ text: String) -> String {
        // RFC 3986 unreserved characters: A-Z a-z 0-9 - _ . ~
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    public static func urlEncodeFull(_ text: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: ":/?#[]@!$&'()*+,;=-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    public static func decodeURL(_ text: String) -> String? {
        // Support '+' as space only for query-like form encoding if no literal spaces exist and '%' or '=' present
        let candidate: String
        if !text.contains(" ") && text.contains("+") && (text.contains("=") || text.contains("%")) {
            candidate = text.replacingOccurrences(of: "+", with: " ")
        } else {
            candidate = text
        }
        return candidate.removingPercentEncoding
    }

    public static func detectAndDecodeURL(_ text: String) -> String? {
        guard text.contains("%") else { return nil }
        let pattern = #"%[0-9A-Fa-f]{2}"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else {
            return nil
        }
        guard let decoded = decodeURL(text), decoded != text else { return nil }
        return decoded
    }

    // MARK: - JWT Decode

    public static func decodeJWT(_ text: String) -> String? {
        guard !text.contains(" "), !text.contains("\n") else { return nil }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].hasPrefix("eyJ"), parts[1].hasPrefix("eyJ") else {
            return nil
        }
        guard let headerData = decodeBase64URLRaw(String(parts[0])),
              let payloadData = decodeBase64URLRaw(String(parts[1])),
              let headerObj = try? JSONSerialization.jsonObject(with: headerData),
              let payloadObj = try? JSONSerialization.jsonObject(with: payloadData) else {
            return nil
        }

        let headerJSON = prettyPrintedObject(headerObj) ?? ""
        let payloadJSON = prettyPrintedObject(payloadObj) ?? ""

        var lines: [String] = []
        lines.append("Header:\n\(headerJSON)")
        lines.append("Payload:\n\(payloadJSON)")

        if let dict = payloadObj as? [String: Any] {
            var timeNotes: [String] = []
            for key in ["iat", "nbf", "exp"] {
                if let num = dict[key] as? TimeInterval {
                    let formatted = formatDate(Date(timeIntervalSince1970: num))
                    timeNotes.append("\(key): \(formatted)")
                } else if let num = dict[key] as? Int {
                    let formatted = formatDate(Date(timeIntervalSince1970: TimeInterval(num)))
                    timeNotes.append("\(key): \(formatted)")
                }
            }
            if !timeNotes.isEmpty {
                lines.append("时间解析: " + timeNotes.joined(separator: " | "))
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func decodeBase64URLRaw(_ str: String) -> Data? {
        var s = str
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem == 1 { return nil }
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: s)
    }

    // MARK: - Unicode Escape (\uXXXX)

    public static func encodeUnicode(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x20 && scalar.value <= 0x7E {
                out.append(Character(scalar))
            } else if scalar.value <= 0xFFFF {
                out += String(format: "\\u%04x", scalar.value)
            } else {
                // UTF-16 surrogate pair
                let adjusted = scalar.value - 0x10000
                let high = 0xD800 + (adjusted >> 10)
                let low = 0xDC00 + (adjusted & 0x3FF)
                out += String(format: "\\u%04x\\u%04x", high, low)
            }
        }
        return out
    }

    public static func detectAndDecodeUnicode(_ text: String) -> String? {
        guard text.contains("\\u") || text.contains("\\U") else { return nil }
        let pattern = #"\\u[0-9A-Fa-f]{4}"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else {
            return nil
        }
        // Use JSON string decoding for accurate surrogate pair & \uXXXX handling
        let escapedQuotes = text
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        let wrapped = "\"\(escapedQuotes)\""
        if let data = wrapped.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(String.self, from: data),
           decoded != text {
            return decoded
        }
        return nil
    }

    // MARK: - HTML Entities

    public static func encodeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    public static func detectAndDecodeHTML(_ text: String) -> String? {
        guard text.contains("&") && text.contains(";") else { return nil }
        let pattern = #"&(?:#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]{2,8});"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return nil }

        let named: [String: String] = [
            "&amp;": "&",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&apos;": "'",
            "&nbsp;": " ",
            "&copy;": "©",
            "&reg;": "®",
            "&trade;": "™",
            "&mdash;": "—",
            "&ndash;": "–",
            "&hellip;": "…"
        ]

        var result = text
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let entity = String(result[range])
            if let rep = named[entity] {
                result.replaceSubrange(range, with: rep)
            } else if entity.hasPrefix("&#x") || entity.hasPrefix("&#X") {
                let hex = entity.dropFirst(3).dropLast()
                if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                    result.replaceSubrange(range, with: String(scalar))
                }
            } else if entity.hasPrefix("&#") {
                let dec = entity.dropFirst(2).dropLast()
                if let code = UInt32(dec, radix: 10), let scalar = UnicodeScalar(code) {
                    result.replaceSubrange(range, with: String(scalar))
                }
            }
        }

        return result != text ? result : nil
    }

    // MARK: - Hex Encode / Decode

    public static func encodeHex(_ text: String) -> String {
        Data(text.utf8).map { String(format: "%02x", $0) }.joined()
    }

    public static func detectAndDecodeHex(_ text: String) -> String? {
        var hexBody = text
        var hasExplicitPrefix = false

        if hexBody.lowercased().hasPrefix("0x") {
            hexBody = String(hexBody.dropFirst(2))
            hasExplicitPrefix = true
        } else if hexBody.contains("\\x") {
            hexBody = hexBody.replacingOccurrences(of: "\\x", with: "")
            hasExplicitPrefix = true
        } else {
            // Without explicit 0x or \x prefix, require >= 8 chars (4 bytes) and at least one a-f hex letter
            // so ordinary decimal numbers or timestamps aren't misinterpreted as Hex
            guard hexBody.count >= 8,
                  hexBody.contains(where: { ("a"..."f").contains($0.lowercased()) }) else {
                return nil
            }
        }

        let compact = hexBody.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 4, compact.count % 2 == 0 else { return nil }
        guard compact.allSatisfy({ $0.isHexDigit }) else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(compact.count / 2)
        var idx = compact.startIndex
        while idx < compact.endIndex {
            let next = compact.index(idx, offsetBy: 2)
            guard let byte = UInt8(compact[idx..<next], radix: 16) else { return nil }
            bytes.append(byte)
            idx = next
        }

        guard let decoded = String(bytes: bytes, encoding: .utf8), !decoded.isEmpty else {
            return nil
        }

        // Require readable printable text
        for scalar in decoded.unicodeScalars {
            let v = scalar.value
            if scalar == "\u{FFFD}" { return nil }
            if v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D { return nil }
            if v == 0x7F || (v >= 0x80 && v <= 0x9F) { return nil }
        }

        if !hasExplicitPrefix {
            // Extra check: avoid noise strings without explicit prefix
            let readableASCIIorCJK = decoded.unicodeScalars.allSatisfy {
                ($0.value >= 0x20 && $0.value <= 0x7E) || (0x4E00...0x9FFF).contains($0.value) || $0.value == 0x0A || $0.value == 0x09
            }
            if !readableASCIIorCJK { return nil }
        }

        return decoded
    }

    // MARK: - JSON Format / Minify

    public static func formatJSON(_ text: String, pretty: Bool) -> String? {
        guard (text.hasPrefix("{") && text.hasSuffix("}")) || (text.hasPrefix("[") && text.hasSuffix("]")) else {
            return nil
        }
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        let options: JSONSerialization.WritingOptions = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        guard let out = try? JSONSerialization.data(withJSONObject: obj, options: options),
              let str = String(data: out, encoding: .utf8) else {
            return nil
        }
        return str
    }

    private static func prettyPrintedObject(_ obj: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Unix Timestamp <-> Date

    public static func detectAndConvertTimestamp(_ text: String) -> String? {
        guard text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let seconds: TimeInterval
        let unitLabel: String

        if text.count == 10, let val = Double(text), val >= 946684800, val <= 4102444800 {
            // 2000-01-01 to 2100-01-01 in seconds
            seconds = val
            unitLabel = "秒级"
        } else if text.count == 13, let val = Double(text), val >= 946684800000, val <= 4102444800000 {
            seconds = val / 1000.0
            unitLabel = "毫秒级"
        } else {
            return nil
        }

        let date = Date(timeIntervalSince1970: seconds)
        return "\(formatDate(date)) (\(unitLabel))"
    }

    public static func convertDateStringToTimestamp(_ text: String) -> String? {
        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "yyyy/MM/dd HH:mm:ss",
            "yyyy/MM/dd"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current

        for fmt in formats {
            formatter.dateFormat = fmt
            if let date = formatter.date(from: text) {
                return "\(Int(date.timeIntervalSince1970))"
            }
        }

        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: text) {
            return "\(Int(date.timeIntervalSince1970))"
        }
        return nil
    }

    private static func formatDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = .current
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fmt.string(from: date)
    }

    // MARK: - Hashes

    public static func md5Hex(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
