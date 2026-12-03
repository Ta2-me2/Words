import Foundation

/// Chat Completions: OpenAI, OpenRouter, Groq, DeepSeek, Ollama, LM Studio.
nonisolated enum OpenAIFormat {

    static func request(_ parts: APIRequestParts) -> URLRequest? {
        guard let base = parts.connection.baseURL else { return nil }
        let model = parts.connection.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOpenAI = parts.connection.host == "api.openai.com"

        var messages: [[String: Any]] = []
        if !parts.instructions.isEmpty {
            messages.append(["role": "system", "content": parts.instructions])
        }
        for message in parts.history {
            switch message {
            case .user(let text, let image):
                if let image {
                    messages.append(["role": "user", "content": [
                        ["type": "text", "text": text],
                        ["type": "image_url", "image_url": ["url": "data:\(image.mediaType);base64,\(image.base64)"]],
                    ] as [[String: Any]]])
                } else {
                    messages.append(["role": "user", "content": text])
                }
            case .assistant(let text, let calls, _):
                var entry: [String: Any] = ["role": "assistant", "content": text.isEmpty ? NSNull() : text as Any]
                if !calls.isEmpty {
                    entry["tool_calls"] = calls.map { call -> [String: Any] in
                        ["id": call.id, "type": "function",
                         "function": ["name": call.name, "arguments": call.argumentsJSON]]
                    }
                }
                messages.append(entry)
            case .toolResults(let results):
                for result in results {
                    messages.append(["role": "tool", "tool_call_id": result.callID, "content": result.content])
                }
            }
        }

        var body: [String: Any] = ["model": model, "stream": true, "messages": messages]
        body[isOpenAI ? "max_completion_tokens" : "max_tokens"] = parts.options.maximumTokens
        // OpenAI's reasoning models refuse a temperature.
        let lower = model.lowercased()
        let reasoning = ["gpt-5", "o1", "o3", "o4"].contains(where: lower.hasPrefix)
        if !(isOpenAI && reasoning), parts.sendsTemperature { body["temperature"] = parts.options.temperature }
        // Only OpenRouter is asked to think: it passes the request on in each
        // vendor's words and streams the thoughts back as `reasoning`.
        if parts.options.thinks, APIModels.isOpenRouter(parts.connection) {
            body["reasoning"] = ["effort": "medium"]
            body["max_tokens"] = parts.options.maximumTokens + AIOptions.thinkingRoom
        }
        if !parts.tools.isEmpty {
            body["tools"] = parts.tools.map { tool -> [String: Any] in
                ["type": "function",
                 "function": ["name": tool.name, "description": tool.description,
                              "parameters": APIFormat.schema(tool.parameters)] as [String: Any]]
            }
        }

        var request = APIFormat.post(base.appending(path: "chat/completions"))
        if let key = parts.key, !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") // not UI: an HTTP header
        }
        request.httpBody = APIFormat.encode(body)
        return request
    }

    static func take(_ event: SSEEvent, model: String, into state: inout APIStreamState) throws {
        let data = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
        if data == "[DONE]" {
            state.isFinished = true
            state.settleCalls()
            return
        }
        guard let object = APIFormat.decode(data) else { return }
        if object["error"] != nil {
            throw APIFormat.failure(streamError: object, model: model)
        }
        guard let choice = (object["choices"] as? [[String: Any]])?.first else { return }

        if let delta = choice["delta"] as? [String: Any] {
            if let text = delta["content"] as? String { state.text += text }
            // DeepSeek's reasoner, LM Studio: `reasoning_content`; OpenRouter: `reasoning`.
            // Shown, never sent back.
            if let piece = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String) {
                state.think(piece, startsBlock: false)
            }
            for piece in delta["tool_calls"] as? [[String: Any]] ?? [] {
                let index = piece["index"] as? Int ?? 0
                var call = state.pending[index] ?? APIToolCall(id: "call_\(index)", name: "", argumentsJSON: "")
                if let id = piece["id"] as? String, !id.isEmpty { call.id = id }
                if let function = piece["function"] as? [String: Any] {
                    if let name = function["name"] as? String, !name.isEmpty { call.name = name }
                    if let arguments = function["arguments"] as? String { call.argumentsJSON += arguments }
                }
                state.pending[index] = call
            }
        }
        if let reason = choice["finish_reason"] as? String, !reason.isEmpty {
            if reason == "content_filter" { throw AIFailure.refused }
            state.isFinished = true
            state.settleCalls()
        }
    }
}
