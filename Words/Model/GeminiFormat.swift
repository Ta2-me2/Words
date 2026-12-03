import Foundation

/// Google's generateContent, streamed.
nonisolated enum GeminiFormat {

    static func request(_ parts: APIRequestParts) -> URLRequest? {
        guard let base = parts.connection.baseURL else { return nil }
        let model = parts.connection.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let escaped = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        // The query is part of the address, so it is not built with `appending(path:)`.
        guard let url = URL(string: base.absoluteString + "/models/\(escaped):streamGenerateContent?alt=sse")
        else { return nil }

        var contents: [[String: Any]] = []
        for message in parts.history {
            switch message {
            case .user(let text, let image):
                var items: [[String: Any]] = [["text": text]]
                if let image { items.append(["inlineData": ["mimeType": image.mediaType, "data": image.base64]]) }
                contents.append(["role": "user", "parts": items])
            case .assistant(let text, let calls, _):
                var items: [[String: Any]] = []
                if !text.isEmpty { items.append(["text": text]) }
                for call in calls {
                    var item: [String: Any] = ["functionCall": ["name": call.name,
                                                                "args": APIFormat.decode(call.argumentsJSON) ?? [:]] as [String: Any]]
                    if let signature = call.signature { item["thoughtSignature"] = signature }
                    items.append(item)
                }
                if !items.isEmpty { contents.append(["role": "model", "parts": items]) }
            case .toolResults(let results):
                contents.append(["role": "user", "parts": results.map { result -> [String: Any] in
                    ["functionResponse": ["name": result.name, "response": ["result": result.content]] as [String: Any]]
                }])
            }
        }

        var generation: [String: Any] = ["maxOutputTokens": parts.options.maximumTokens]
        if parts.sendsTemperature { generation["temperature"] = parts.options.temperature }
        let lower = model.lowercased()
        if parts.options.thinks, thinks(lower) {
            // As long as the model likes, and its thoughts summed up to show.
            // Gemini 3 thinks its deepest unless told otherwise.
            var config: [String: Any] = ["includeThoughts": true]
            if lower.hasPrefix("gemini-2.5") { config["thinkingBudget"] = -1 }
            generation["thinkingConfig"] = config
            generation["maxOutputTokens"] = parts.options.maximumTokens + AIOptions.thinkingRoom
        } else if lower.hasPrefix("gemini-2.5-flash") {
            // Thinking spends the output budget, and an example asks for very little.
            generation["thinkingConfig"] = ["thinkingBudget": 0]
        } else if lower.hasPrefix("gemini-3.5-flash-lite") {
            // It cannot be turned off there; this is the least.
            generation["thinkingConfig"] = ["thinkingLevel": "minimal"]
        } else if lower.hasPrefix("gemini-3") {
            generation["thinkingConfig"] = ["thinkingLevel": "low"]
        }

        var body: [String: Any] = ["contents": contents, "generationConfig": generation]
        if !parts.instructions.isEmpty {
            body["systemInstruction"] = ["parts": [["text": parts.instructions]]]
        }
        if !parts.tools.isEmpty {
            body["tools"] = [["functionDeclarations": parts.tools.map { tool -> [String: Any] in
                var declaration: [String: Any] = ["name": tool.name, "description": tool.description]
                if !tool.parameters.isEmpty { declaration["parameters"] = APIFormat.schema(tool.parameters) }
                return declaration
            }]]
        }

        var request = APIFormat.post(url)
        if let key = parts.key, !key.isEmpty { request.setValue(key, forHTTPHeaderField: "x-goog-api-key") }
        request.httpBody = APIFormat.encode(body)
        return request
    }

    /// Gemini 2.5 and later think, and can show it.
    static func thinks(_ model: String) -> Bool {
        let name = model.lowercased().split(separator: "/").last.map(String.init) ?? ""
        guard name.hasPrefix("gemini-") else { return false }
        let version = name.dropFirst("gemini-".count).prefix { $0.isNumber || $0 == "." }
        return (Double(version) ?? 0) >= 2.5
    }

    private static let refusals: Set<String> = ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII", "RECITATION"]

    static func take(_ event: SSEEvent, model: String, into state: inout APIStreamState) throws {
        guard let object = APIFormat.decode(event.data) else { return }
        if object["error"] != nil { throw APIFormat.failure(streamError: object, model: model) }
        if let feedback = object["promptFeedback"] as? [String: Any], feedback["blockReason"] != nil {
            throw AIFailure.refused
        }
        guard let candidate = (object["candidates"] as? [[String: Any]])?.first else { return }

        let content = candidate["content"] as? [String: Any]
        for part in content?["parts"] as? [[String: Any]] ?? [] {
            if part["thought"] as? Bool == true {
                state.think(part["text"] as? String ?? "", startsBlock: false)
                continue
            }
            if let text = part["text"] as? String { state.text += text }
            if let call = part["functionCall"] as? [String: Any] {
                let name = call["name"] as? String ?? ""
                state.calls.append(APIToolCall(
                    id: call["id"] as? String ?? "\(name)-\(state.calls.count)",
                    name: name,
                    argumentsJSON: APIFormat.compact(call["args"] ?? [String: Any]()),
                    signature: part["thoughtSignature"] as? String
                ))
            }
        }
        if let reason = candidate["finishReason"] as? String, !reason.isEmpty {
            if refusals.contains(reason) { throw AIFailure.refused }
            state.isFinished = true
        }
    }
}
