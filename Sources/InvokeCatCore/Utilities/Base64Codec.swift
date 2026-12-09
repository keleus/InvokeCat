import Foundation

public struct Base64DetectionResult: Equatable, Sendable {
    public let originalBase64: String
    public let decodedText: String
    public let isURLSafe: Bool

    public init(originalBase64: String, decodedText: String, isURLSafe: Bool) {
        self.originalBase64 = originalBase64
        self.decodedText = decodedText
        self.isURLSafe = isURLSafe
    }
}

public enum Base64Codec {
    private static let allowedCharset = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=-_"
    )

    /// Encodes UTF-8 string into standard Base64 format.
    public static func encode(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    /// Encodes UTF-8 string into URL-safe Base64 without padding.
    public static func encodeURLSafe(_ text: String) -> String {
        encode(text)
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Detects whether `raw` is valid Base64 encoding of readable UTF-8 text,
    /// avoiding false positives on ordinary words or numbers.
    public static func detectAndDecode(_ raw: String) -> Base64DetectionResult? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return nil }

        // Strip matching surrounding quotes (e.g., JSON/code literals like "SGVsbG8=")
        if trimmed.count >= 6,
           let first = trimmed.first,
           let last = trimmed.last,
           first == last,
           (first == "\"" || first == "'" || first == "`") {
            trimmed = String(trimmed.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Support Data URI text payloads like data:text/plain;base64,SGVsbG8=
        if trimmed.lowercased().hasPrefix("data:"),
           let range = trimmed.range(of: ";base64,", options: .caseInsensitive) {
            trimmed = String(trimmed[range.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard trimmed.count >= 4 else { return nil }

        // Strip internal line breaks allowed in MIME Base64, but reject spaces/tabs
        if trimmed.contains(" ") || trimmed.contains("\t") {
            return nil
        }
        let compact = trimmed
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")

        guard compact.count >= 4 else { return nil }
        guard compact.unicodeScalars.allSatisfy({ allowedCharset.contains($0) }) else {
            return nil
        }

        // Reject mixed standard and URL-safe special characters
        let hasStandardSpecial = compact.contains("+") || compact.contains("/")
        let hasURLSpecial = compact.contains("-") || compact.contains("_")
        if hasStandardSpecial && hasURLSpecial {
            return nil
        }

        // Padding '=' may only appear at the end (max 2)
        if let firstEq = compact.firstIndex(of: "=") {
            let suffix = compact[firstEq...]
            if suffix.count > 2 || !suffix.allSatisfy({ $0 == "=" }) {
                return nil
            }
        }

        // Convert URL-safe characters and normalize padding
        var normalized = compact
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let remainder = normalized.count % 4
        if remainder == 1 {
            return nil
        } else if remainder > 0 {
            // Only allow missing padding when input had no '=' already
            if normalized.contains("=") { return nil }
            normalized += String(repeating: "=", count: 4 - remainder)
        }

        guard let data = Data(base64Encoded: normalized), !data.isEmpty else {
            return nil
        }

        // Verify canonical Base64 round-trip (eliminates non-zero trailing pad bits)
        guard data.base64EncodedString() == normalized else {
            return nil
        }

        // Must decode to valid UTF-8 text
        guard let decoded = String(data: data, encoding: .utf8), !decoded.isEmpty else {
            return nil
        }

        // Verify all scalars are printable text (or standard whitespace \t, \r, \n)
        for scalar in decoded.unicodeScalars {
            if scalar == "\u{FFFD}" { return nil }
            let v = scalar.value
            if v < 0x20 {
                if v != 0x09 && v != 0x0A && v != 0x0D {
                    return nil
                }
            } else if v == 0x7F || (v >= 0x80 && v <= 0x9F) {
                return nil
            }
        }

        // Avoid decoding whitespace-only strings
        if decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }

        // Anti-false-positive heuristic for short unpadded plain words (e.g. "home", "pure", "Base64", "2024")
        let hasExplicitBase64Marker = compact.contains("=") || hasStandardSpecial || hasURLSpecial
        if !hasExplicitBase64Marker && compact.count <= 12 {
            // Reject purely numeric strings like "12345678"
            if compact.allSatisfy({ $0.isASCII && $0.isNumber }) {
                return nil
            }
            // Reject purely lowercase or purely uppercase short words unless decoded contains CJK
            let isAllLower = compact.allSatisfy({ $0.isASCII && $0.isLowercase })
            let isAllUpper = compact.allSatisfy({ $0.isASCII && $0.isUppercase })
            let decodedHasCJK = decoded.unicodeScalars.contains {
                (0x4E00...0x9FFF).contains($0.value) ||
                (0x3040...0x30FF).contains($0.value) ||
                (0xAC00...0xD7AF).contains($0.value)
            }
            if (isAllLower || isAllUpper) && !decodedHasCJK {
                return nil
            }
            // For short mixed-case alphanumeric without '=', ensure decoded looks like genuine text
            // (all ASCII printable or CJK, no weird high-Unicode private/symbol garbage)
            if !decodedHasCJK {
                let asciiReadable = decoded.unicodeScalars.allSatisfy {
                    ($0.value >= 0x20 && $0.value <= 0x7E) || $0.value == 0x09 || $0.value == 0x0A || $0.value == 0x0D
                }
                if !asciiReadable {
                    return nil
                }
                // Short 4-char mixed-case like "Test" decodes to 3 bytes — usually noise unless padded
                if compact.count == 4 {
                    return nil
                }
            }
        }

        return Base64DetectionResult(
            originalBase64: compact,
            decodedText: decoded,
            isURLSafe: hasURLSpecial
        )
    }
}
