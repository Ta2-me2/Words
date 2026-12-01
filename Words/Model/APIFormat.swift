import Foundation

/// The three services' words behind one door. What each one sends and reads
/// is in its own file.
nonisolated enum APIFormat {

    /// `nil` when the connection lacks an address or a model.
    static func request(_ parts: APIRequestParts) -> URLRequest? {
        guard parts.connection.isComplete else { return nil }
        let request: URLRequest? = switch parts.connection.provider {
        case .openAICompatible: OpenAIFormat.request(parts)
        case .anthropic: AnthropicFormat.request(parts)
        case .gemini: GeminiFormat.request(parts)
        }
        return request
    }

    /// One event of the stream, folded into what has been read. Throws only
    /// `AIFailure`.
    static func take(_ event: SSEEvent, provider: APIProvider, model: String, into state: inout APIStreamState) throws {
        switch provider {
        case .openAICompatible: try OpenAIFormat.take(event, model: model, into: &state)
        case .anthropic: try AnthropicFormat.take(event, model: model, into: &state)
        case .gemini: try GeminiFormat.take(event, model: model, into: &state)
        }
    }

    // MARK: - Shared pieces

    /// A POST that asks for a stream.
    static func post(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept") // not UI: an HTTP header
        return request
    }

    static func encode(_ object: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    static func decode(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// An object compacted into text (the arguments of a call).
    static func compact(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return "{}" }
        return text
    }

    /// The parameters of a tool as a JSON schema; every one a required string.
    static func schema(_ parameters: [AITool.Parameter]) -> [String: Any] {
        var properties: [String: Any] = [:]
        for parameter in parameters {
            var property: [String: Any] = ["type": "string", "description": parameter.description]
            if let choices = parameter.choices { property["enum"] = choices }
            properties[parameter.name] = property
        }
        return [
            "type": "object",
            "properties": properties,
            "required": parameters.filter(\.isRequired).map(\.name),
        ]
    }

    // MARK: - Errors

    /// A reply that was not a success: its code and body as a kind of failure.
    ///
    /// The services disagree on where they say what went wrong, so the body is
    /// read loosely and the first rule that fits wins.
    static func failure(status: Int, body: Data, model: String) -> AIFailure {
        classify(status: status, fields: ErrorFields(body: body), model: model)
    }

    /// How long the service asks to wait before asking again.
    static func retryAfter(body: Data) -> TimeInterval? { ErrorFields(body: body).retryAfter }

    /// An error inside the stream (OpenRouter, Anthropic's `error` event).
    static func failure(streamError object: [String: Any], model: String) -> AIFailure {
        let fields = ErrorFields(object: object)
        return classify(status: fields.numericCode ?? 0, fields: fields, model: model)
    }

    private struct ErrorFields {
        var message = ""
        var type = ""
        var code = ""
        var statusText = ""
        var reason = ""
        var numericCode: Int?
        /// Google's names of the limits that ran out.
        var quotas: [String] = []
        var retryAfter: TimeInterval?

        init(body: Data) {
            self.init(object: (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:])
        }

        init(object: [String: Any]) {
            // {"error": "text"} is Ollama's; {"error": {...}} the others'.
            if let text = object["error"] as? String {
                message = text
                return
            }
            guard let error = object["error"] as? [String: Any] else { return }
            message = error["message"] as? String ?? ""
            type = error["type"] as? String ?? ""
            statusText = error["status"] as? String ?? ""
            switch error["code"] {
            case let text as String:
                code = text
            case let number as Int:
                code = String(number)
                numericCode = number
            default:
                break
            }
            if let details = error["details"] as? [[String: Any]] {
                reason = details.lazy.compactMap { $0["reason"] as? String }.first ?? ""
                quotas = details.flatMap { $0["violations"] as? [[String: Any]] ?? [] }
                    .compactMap { $0["quotaId"] as? String }
                // "34s" or "34.07s".
                retryAfter = details.lazy.compactMap { $0["retryDelay"] as? String }.first
                    .flatMap { $0.hasSuffix("s") ? TimeInterval($0.dropLast()) : nil }
            }
        }
    }

    private static func classify(status: Int, fields: ErrorFields, model: String) -> AIFailure {
        let message = fields.message.lowercased()

        if status == 401 || status == 403 { return .badKey }
        if fields.reason == "API_KEY_INVALID" || (status == 400 && message.contains("api key")) { return .badKey } // not UI: matched against a service's own error message
        if status == 429, fields.quotas.contains(where: { $0.contains("PerDay") }) { return .dailyLimit }
        if status == 429 || fields.type == "rate_limit_error" || fields.code == "rate_limit_exceeded"
            || fields.statusText == "RESOURCE_EXHAUSTED" { return .rateLimited }
        if status == 404 || fields.type == "not_found_error" || fields.statusText == "NOT_FOUND" {
            return .modelMissing(model)
        }
        if status == 408 { return .timeout }
        let full = ["context length", "context window", "prompt is too long", "too many tokens", // not UI: matched against a service's own error message
                    "exceeds the maximum number of tokens"] // not UI: matched against a service's own error message
        if fields.code == "context_length_exceeded" || full.contains(where: message.contains) { return .contextFull }
        if (500...599).contains(status) || ["overloaded_error", "api_error"].contains(fields.type)
            || ["UNAVAILABLE", "INTERNAL"].contains(fields.statusText) { return .serverError }

        if !fields.message.isEmpty { return .other(fields.message) }
        if status > 0 { return .other(String(localized: "The service answered with code \(status).")) }
        return .other(String(localized: "The service reported an error."))
    }
}
