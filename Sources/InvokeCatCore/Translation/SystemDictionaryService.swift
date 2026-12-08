import CoreServices
import Foundation

public enum SystemDictionaryService {
    /// Looks up a word or short phrase in macOS's built-in system dictionaries (offline, instantaneous).
    public static func lookup(_ text: String) -> EngineTranslationOutput? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 48 else { return nil }

        let nsStr = trimmed as NSString
        let range = CFRange(location: 0, length: nsStr.length)
        guard let cfDef = DCSCopyTextDefinition(nil, trimmed as CFString, range) else {
            return nil
        }

        let raw = cfDef.takeRetainedValue() as String
        let cleaned = formatDefinition(raw)
        guard !cleaned.isEmpty else { return nil }

        return EngineTranslationOutput(
            engine: .systemDictionary,
            translatedText: cleaned,
            phonetic: extractPhonetic(from: raw),
            dictionaryEntries: []
        )
    }

    private static func extractPhonetic(from raw: String) -> String? {
        // macOS dictionary often encloses IPA between | ... | or / ... /
        let pattern = #"\|([^|\n]{1,40})\|"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range(at: 1), in: raw) {
            let ipa = String(raw[range]).trimmingCharacters(in: .whitespaces)
            if !ipa.isEmpty {
                return "/\(ipa)/"
            }
        }
        return nil
    }

    private static func formatDefinition(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        // Keep definition concise for floating popover while preserving full readability
        if trimmed.count > 360 {
            return String(trimmed.prefix(360)) + "…"
        }
        return trimmed
    }
}
