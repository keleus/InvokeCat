import Foundation

public enum GoogleTranslateService {
    public static func translate(
        text: String,
        targetLanguage: String,
        officialAPIKey: String = ""
    ) async throws -> EngineTranslationOutput {
        let trimmedKey = officialAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            return try await translateWithOfficialAPI(
                text: text,
                targetLanguage: targetLanguage,
                apiKey: trimmedKey
            )
        }
        return try await translateWithFreeEndpoint(text: text, targetLanguage: targetLanguage)
    }

    private static func googleTargetCode(_ code: String) -> String {
        let norm = LanguageDetector.normalizeLanguageCode(code)
        switch norm {
        case "zh-Hans": return "zh-CN"
        case "zh-Hant": return "zh-TW"
        default: return norm
        }
    }

    private static func translateWithFreeEndpoint(
        text: String,
        targetLanguage: String
    ) async throws -> EngineTranslationOutput {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: googleTargetCode(targetLanguage)),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "dt", value: "bd"),
            URLQueryItem(name: "dt", value: "rm"),
            URLQueryItem(name: "q", value: text)
        ]

        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 12
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "GoogleTranslate", code: status, userInfo: [
                NSLocalizedDescriptionKey: "Google 翻译请求失败 (HTTP \(status))"
            ])
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [Any] else {
            throw NSError(domain: "GoogleTranslate", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "无法解析 Google 翻译响应"
            ])
        }

        // root[0] = array of translation segments + optional romanization
        var translatedParts: [String] = []
        var phonetic: String?

        if let segments = root.first as? [Any] {
            for seg in segments {
                guard let arr = seg as? [Any] else { continue }
                if let translated = arr.first as? String {
                    translatedParts.append(translated)
                } else if arr.count >= 4, let srcPhonetic = arr[3] as? String, !srcPhonetic.isEmpty {
                    phonetic = srcPhonetic
                }
            }
        }

        // root[1] = dictionary entries [[pos, [terms...], ...], ...]
        var dictEntries: [DictionaryEntry] = []
        if root.count > 1, let dictArray = root[1] as? [Any] {
            for item in dictArray {
                guard let entryArr = item as? [Any],
                      let pos = entryArr.first as? String,
                      entryArr.count > 1,
                      let terms = entryArr[1] as? [String],
                      !terms.isEmpty else { continue }
                dictEntries.append(DictionaryEntry(partOfSpeech: pos, terms: Array(terms.prefix(6))))
            }
        }

        let detectedLang = root.count > 2 ? (root[2] as? String) : nil
        let finalTranslation = translatedParts.joined().trimmingCharacters(in: .whitespacesAndNewlines)

        guard !finalTranslation.isEmpty else {
            throw NSError(domain: "GoogleTranslate", code: -3, userInfo: [
                NSLocalizedDescriptionKey: "Google 翻译返回空结果"
            ])
        }

        return EngineTranslationOutput(
            engine: .google,
            translatedText: finalTranslation,
            phonetic: phonetic,
            dictionaryEntries: dictEntries,
            detectedSourceLanguage: detectedLang
        )
    }

    private static func translateWithOfficialAPI(
        text: String,
        targetLanguage: String,
        apiKey: String
    ) async throws -> EngineTranslationOutput {
        var components = URLComponents(string: "https://translation.googleapis.com/language/translate/v2")!
        components.queryItems = [URLQueryItem(name: "key", value: apiKey)]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "q": text,
            "target": googleTargetCode(targetLanguage),
            "format": "text"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "GoogleTranslate", code: status, userInfo: [
                NSLocalizedDescriptionKey: "Google 官方 API 请求失败 (HTTP \(status))"
            ])
        }

        struct OfficialResponse: Decodable {
            struct DataBox: Decodable {
                struct Translation: Decodable {
                    let translatedText: String
                    let detectedSourceLanguage: String?
                }
                let translations: [Translation]
            }
            let data: DataBox
        }

        let decoded = try JSONDecoder().decode(OfficialResponse.self, from: data)
        guard let first = decoded.data.translations.first else {
            throw NSError(domain: "GoogleTranslate", code: -3, userInfo: [
                NSLocalizedDescriptionKey: "Google 官方 API 返回空结果"
            ])
        }

        return EngineTranslationOutput(
            engine: .google,
            translatedText: first.translatedText,
            detectedSourceLanguage: first.detectedSourceLanguage
        )
    }
}
