import Foundation

public enum BilibiliTranslateModel: String, Codable, CaseIterable, Identifiable, Sendable {
    case flagship35B = "Index-Translate-35B-A3B"
    case balanced9B = "Index-Translate-9B"
    case fast2B = "Index-Translate-2B"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .flagship35B: return "Index-Translate-35B-A3B（旗舰 · 默认）"
        case .balanced9B: return "Index-Translate-9B（均衡）"
        case .fast2B: return "Index-Translate-2B（极速轻量）"
        }
    }
}

public enum BilibiliTranslateService {
    public static let apiBase = "https://index-translate.bilibili.com/v1"
    public static let endpointURL = URL(string: "\(apiBase)/chat/completions")!

    /// Maps normalized BCP-47 language codes to the canonical Chinese language names used by Index-Translate.
    public static func canonicalLanguageName(for code: String) -> String {
        let norm = LanguageDetector.normalizeLanguageCode(code)
        switch norm {
        case "zh-Hans", "zh-Hant", "zh": return "中文"
        case "en": return "英语"
        case "ja": return "日语"
        case "ko": return "韩语"
        case "de": return "德语"
        case "fr": return "法语"
        case "es": return "西班牙语"
        case "pt": return "葡萄牙语"
        case "ru": return "俄语"
        case "ar": return "阿拉伯语"
        case "it": return "意大利语"
        default: return LanguageDetector.displayName(for: code)
        }
    }

    public static let summarySystemPrompt = "你是一个专业的内容提炼与总结助手。不要翻译原文，不要逐句复述。请严格提炼核心观点，用 1~4 条简洁的要点（以 • 开头）输出，每条尽量精炼，直接输出要点，不要寒暄。"

    public static func buildTextPrompt(text: String, targetLanguage: String) -> String {
        let tgtName = canonicalLanguageName(for: targetLanguage)
        return "请将以下文本翻译为\(tgtName)，直接输出翻译结果，不要进行任何解释。\n\n\(text.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    public static func buildSummaryPrompt(text: String, targetLanguage: String) -> String {
        let tgtName = canonicalLanguageName(for: targetLanguage)
        return "请用简洁清晰的\(tgtName)提炼以下内容的核心要点：\n\n\(text.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    public static func stripThinkTags(_ text: String) -> String {
        var result = text
        if let range = result.range(of: "</think>") {
            result = String(result[range.upperBound...])
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("<think>") {
            result = String(result.dropFirst("<think>".count))
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Streams text translation from Bilibili Index-Translate free public API.
    public static func streamTranslateText(
        text: String,
        targetLanguage: String,
        model: String = BilibiliTranslateModel.flagship35B.rawValue,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> EngineTranslationOutput {
        let prompt = buildTextPrompt(text: text, targetLanguage: targetLanguage)
        let messages: [[String: Any]] = [
            ["role": "user", "content": prompt]
        ]
        return try await performStreamRequest(messages: messages, model: model, temperature: 0.0, onChunk: onChunk)
    }

    /// Streams concise bullet-point AI summary using Bilibili Index-Translate free public API.
    public static func streamSummarizeText(
        text: String,
        targetLanguage: String = "zh-Hans",
        model: String = BilibiliTranslateModel.flagship35B.rawValue,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> EngineTranslationOutput {
        let prompt = buildSummaryPrompt(text: text, targetLanguage: targetLanguage)
        let messages: [[String: Any]] = [
            ["role": "system", "content": summarySystemPrompt],
            ["role": "user", "content": prompt]
        ]
        return try await performStreamRequest(messages: messages, model: model, temperature: 0.2, onChunk: onChunk)
    }

    private static func performStreamRequest(
        messages: [[String: Any]],
        model: String,
        temperature: Double = 0.0,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> EngineTranslationOutput {
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Index-Translate-Client/1.0", forHTTPHeaderField: "User-Agent")

        let payload: [String: Any] = [
            "model": model,
            "messages": messages,
            "temperature": temperature,
            "max_tokens": 4096,
            "stream": true,
            "chat_template_kwargs": ["enable_thinking": false]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "BilibiliTranslate", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Bilibili 翻译无响应"
            ])
        }

        guard (200...299).contains(http.statusCode) else {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line
                if errorBody.count > 240 { break }
            }
            throw NSError(domain: "BilibiliTranslate", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Bilibili 翻译请求失败 (HTTP \(http.statusCode)) \(errorBody.prefix(100))"
            ])
        }

        var accumulated = ""
        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("data:") {
                let body = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if body == "[DONE]" { break }
                if let delta = extractContent(from: body), !delta.isEmpty {
                    accumulated += delta
                    onChunk(stripThinkTags(accumulated))
                }
            } else if line.hasPrefix("{") {
                if let full = extractFullContent(from: line), !full.isEmpty {
                    accumulated = full
                    onChunk(stripThinkTags(accumulated))
                    break
                }
            }
        }

        let final = stripThinkTags(accumulated)
        guard !final.isEmpty else {
            throw NSError(domain: "BilibiliTranslate", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "Bilibili 翻译返回内容为空"
            ])
        }

        return EngineTranslationOutput(
            engine: .bilibili,
            translatedText: final
        )
    }

    private static func extractContent(from jsonString: String) -> String? {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first else {
            return nil
        }
        if let delta = first["delta"] as? [String: Any], let content = delta["content"] as? String {
            return content
        }
        if let message = first["message"] as? [String: Any], let content = message["content"] as? String {
            return content
        }
        return nil
    }

    private static func extractFullContent(from jsonString: String) -> String? {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }
        return content
    }
}
