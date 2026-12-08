import Foundation

public enum TranslationEngineKind: String, CaseIterable, Identifiable, Sendable {
    case systemDictionary
    case bilibili
    case google
    case llm

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .systemDictionary: return "系统词典"
        case .bilibili: return "Bilibili 翻译"
        case .google: return "Google 翻译"
        case .llm: return "大模型翻译"
        }
    }

    public var badgeText: String {
        switch self {
        case .systemDictionary: return "词典"
        case .bilibili: return "Bilibili"
        case .google: return "Google"
        case .llm: return "LLM"
        }
    }
}

public struct DictionaryEntry: Equatable, Sendable {
    public let partOfSpeech: String
    public let terms: [String]

    public init(partOfSpeech: String, terms: [String]) {
        self.partOfSpeech = partOfSpeech
        self.terms = terms
    }
}

public struct EngineTranslationOutput: Equatable, Sendable {
    public let engine: TranslationEngineKind
    public let translatedText: String
    public let phonetic: String?
    public let dictionaryEntries: [DictionaryEntry]
    public let detectedSourceLanguage: String?

    public init(
        engine: TranslationEngineKind,
        translatedText: String,
        phonetic: String? = nil,
        dictionaryEntries: [DictionaryEntry] = [],
        detectedSourceLanguage: String? = nil
    ) {
        self.engine = engine
        self.translatedText = translatedText
        self.phonetic = phonetic
        self.dictionaryEntries = dictionaryEntries
        self.detectedSourceLanguage = detectedSourceLanguage
    }
}

public enum TranslationEngineState: Equatable, Sendable {
    case idle
    case loading
    case streaming(String)
    case success(EngineTranslationOutput)
    case failure(String)

    public var copyableText: String? {
        switch self {
        case .success(let output):
            return output.translatedText
        case .streaming(let partial) where !partial.isEmpty:
            return partial
        default:
            return nil
        }
    }
}
