import Foundation
import NaturalLanguage

public struct LanguageDetectionResult: Equatable, Sendable {
    public let detectedCode: String      // e.g. "en", "zh-Hans", "ja"
    public let targetCode: String        // e.g. "zh-Hans"
    public let isDifferentFromTarget: Bool
    public let isSingleWordOrShortPhrase: Bool

    public init(
        detectedCode: String,
        targetCode: String,
        isDifferentFromTarget: Bool,
        isSingleWordOrShortPhrase: Bool
    ) {
        self.detectedCode = detectedCode
        self.targetCode = targetCode
        self.isDifferentFromTarget = isDifferentFromTarget
        self.isSingleWordOrShortPhrase = isSingleWordOrShortPhrase
    }
}

public enum LanguageDetector {
    public static func systemPreferredLanguageCode() -> String {
        let preferred = Locale.preferredLanguages.first ?? "zh-Hans"
        return normalizeLanguageCode(preferred)
    }

    public static func normalizeLanguageCode(_ code: String) -> String {
        let lower = code.lowercased().replacingOccurrences(of: "_", with: "-")
        if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
            return "zh-Hant"
        }
        if lower.hasPrefix("zh") {
            return "zh-Hans"
        }
        if let primary = lower.split(separator: "-").first {
            return String(primary)
        }
        return lower
    }

    public static func displayName(for code: String) -> String {
        switch normalizeLanguageCode(code) {
        case "zh-Hans": return "简体中文"
        case "zh-Hant": return "繁体中文"
        case "en": return "英语"
        case "ja": return "日语"
        case "ko": return "韩语"
        case "fr": return "法语"
        case "de": return "德语"
        case "es": return "西班牙语"
        case "ru": return "俄语"
        case "pt": return "葡萄牙语"
        case "it": return "意大利语"
        case "ar": return "阿拉伯语"
        default: return code
        }
    }

    /// Detects the language of `text` and determines whether it differs from `targetLanguageCode`.
    /// Returns `nil` when the input contains no translatable natural language (e.g. pure numbers or symbols).
    public static func analyze(
        _ text: String,
        targetLanguageCode: String = systemPreferredLanguageCode()
    ) -> LanguageDetectionResult? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Must contain at least one letter (avoid triggering translation on pure numbers/symbols)
        let letters = Array(trimmed.unicodeScalars.filter { CharacterSet.letters.contains($0) })
        guard !letters.isEmpty else { return nil }

        // Skip pure URLs or file paths
        if looksLikeURLOrPath(trimmed) {
            return nil
        }

        let normalizedTarget = normalizeLanguageCode(targetLanguageCode)
        guard let detected = detectLanguageCode(trimmed, letters: letters) else {
            return nil
        }

        let isDifferent = !languagesMatch(detected, normalizedTarget)
        let wordCount = trimmed.split(whereSeparator: { $0.isWhitespace }).count
        let isWordOrPhrase = wordCount <= 3 && trimmed.count <= 40 && !trimmed.contains("\n")

        return LanguageDetectionResult(
            detectedCode: detected,
            targetCode: normalizedTarget,
            isDifferentFromTarget: isDifferent,
            isSingleWordOrShortPhrase: isWordOrPhrase
        )
    }

    public static func languagesMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = normalizeLanguageCode(lhs)
        let b = normalizeLanguageCode(rhs)
        if a == b { return true }
        // Treat zh-Hans and zh-Hant as Chinese family only if exact match isn't needed?
        // Actually users with Simplified Chinese system rarely need Traditional translated unless asked,
        // wait: treating exact match on zh-Hans vs zh-Hant is safer; keep zh-Hans == zh-Hans.
        return false
    }

    private static func detectLanguageCode(_ text: String, letters: [UnicodeScalar]) -> String? {
        var hanCount = 0
        var kanaCount = 0
        var hangulCount = 0
        var latinCount = 0
        var cyrillicCount = 0
        var arabicCount = 0

        for scalar in letters {
            let v = scalar.value
            switch v {
            case 0x3040...0x30FF, 0x31F0...0x31FF:
                kanaCount += 1
            case 0xAC00...0xD7AF, 0x1100...0x11FF:
                hangulCount += 1
            case 0x4E00...0x9FFF, 0x3400...0x4DBF:
                hanCount += 1
            case 0x0041...0x005A, 0x0061...0x007A, 0x00C0...0x024F:
                latinCount += 1
            case 0x0400...0x04FF:
                cyrillicCount += 1
            case 0x0600...0x06FF:
                arabicCount += 1
            default:
                break
            }
        }

        let total = max(1, letters.count)
        if kanaCount > 0 {
            return "ja"
        }
        if Double(hangulCount) / Double(total) >= 0.25 {
            return "ko"
        }
        if Double(hanCount) / Double(total) >= 0.3 {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            if recognizer.dominantLanguage == .traditionalChinese {
                return "zh-Hant"
            }
            return "zh-Hans"
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 3)

        if let best = hypotheses.max(by: { $0.value < $1.value }) {
            let code = normalizeLanguageCode(best.key.rawValue)
            // For short Latin text, NLLanguageRecognizer can misclassify English words as Dutch/German/French
            if Double(latinCount) / Double(total) >= 0.85 {
                let wordCount = text.split(whereSeparator: { $0.isWhitespace }).count
                if wordCount <= 2 && best.value < 0.78 {
                    return "en"
                }
            }
            if best.value >= 0.45 {
                return code
            }
        }

        if Double(latinCount) / Double(total) >= 0.6 {
            return "en"
        }
        if Double(cyrillicCount) / Double(total) >= 0.5 {
            return "ru"
        }
        if Double(arabicCount) / Double(total) >= 0.5 {
            return "ar"
        }
        if let dominant = recognizer.dominantLanguage {
            return normalizeLanguageCode(dominant.rawValue)
        }
        return nil
    }

    private static func looksLikeURLOrPath(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("ftp://") {
            return !lower.contains(" ")
        }
        if (text.hasPrefix("/") || text.hasPrefix("~/")) && !text.contains(" ") && text.contains("/") {
            return true
        }
        return false
    }
}
