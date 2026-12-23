import Foundation

public enum LLMTranslateService {
    public struct Config: Sendable {
        public let baseURL: String
        public let apiKey: String
        public let model: String
        public let systemPrompt: String

        public init(baseURL: String, apiKey: String, model: String, systemPrompt: String) {
            self.baseURL = baseURL
            self.apiKey = apiKey
            self.model = model
            self.systemPrompt = systemPrompt
        }
    }

    public static func resolvedEndpointURL(from baseURL: String) -> URL? {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        return URL(string: trimmed + "/chat/completions")
    }

    /// Streams translation tokens from any OpenAI-compatible `/chat/completions` endpoint.
    public static func streamTranslate(
        text: String,
        targetLanguage: String,
        config: Config,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> EngineTranslationOutput {
        let targetName = LanguageDetector.displayName(for: targetLanguage)
        let userMessage = "目标语言：\(targetName)\n待翻译内容：\n\(text)"
        return try await streamCompletion(
            systemPrompt: config.systemPrompt,
            userMessage: userMessage,
            config: config,
            onChunk: onChunk
        )
    }

    /// Streams concise AI summary tokens from an OpenAI-compatible `/chat/completions` endpoint.
    public static func streamSummarize(
        text: String,
        targetLanguage: String = "zh-Hans",
        config: Config,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> EngineTranslationOutput {
        let userMessage = BilibiliTranslateService.buildSummaryPrompt(text: text, targetLanguage: targetLanguage)
        return try await streamCompletion(
            systemPrompt: BilibiliTranslateService.summarySystemPrompt,
            userMessage: userMessage,
            config: config,
            onChunk: onChunk
        )
    }

    private static func streamCompletion(
        systemPrompt: String,
        userMessage: String,
        config: Config,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> EngineTranslationOutput {
        guard let url = resolvedEndpointURL(from: config.baseURL) else {
            throw NSError(domain: "LLMTranslate", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "无效的大模型 Base URL"
            ])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "model": config.model,
            "stream": true,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userMessage]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "LLMTranslate", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "大模型请求无响应"
            ])
        }

        guard (200...299).contains(http.statusCode) else {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line
                if errorBody.count > 300 { break }
            }
            throw NSError(domain: "LLMTranslate", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "大模型 API 错误 (HTTP \(http.statusCode)) \(errorBody.prefix(120))"
            ])
        }

        var accumulated = ""
        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            // Handle SSE "data: ..." format
            if line.hasPrefix("data:") {
                let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                if let delta = extractDeltaContent(from: payload), !delta.isEmpty {
                    accumulated += delta
                    onChunk(accumulated)
                }
            } else if line.hasPrefix("{") {
                // Fallback for non-streaming JSON returned by some compatible gateways
                if let nonStream = extractFullMessageContent(from: line), !nonStream.isEmpty {
                    accumulated = nonStream
                    onChunk(accumulated)
                    break
                }
            }
        }

        let final = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !final.isEmpty else {
            throw NSError(domain: "LLMTranslate", code: -3, userInfo: [
                NSLocalizedDescriptionKey: "大模型返回内容为空"
            ])
        }

        return EngineTranslationOutput(
            engine: .llm,
            translatedText: final
        )
    }

    private static func extractDeltaContent(from jsonString: String) -> String? {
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

    private static func extractFullMessageContent(from jsonString: String) -> String? {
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
