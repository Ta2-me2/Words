import Foundation

/// Anthropic's Messages API.
nonisolated enum AnthropicFormat {

    static func request(_ parts: APIRequestParts) -> URLRequest? {
        guard let base = parts.connection.baseURL else { return nil }
        let model = parts.connection.model.trimmingCharacters(in: .whitespacesAndNewlines)

        var messages: [[String: Any]] = []
        for message in parts.history {
            switch message {
            case .user(let text, let image):
                var content: [[String: Any]] = []
                if let image {
                    content.append(["type": "image",
                                    "source": ["type": "base64", "media_type": image.mediaType, "data": image.base64]])
                }
                content.append(["type": "text", "text": text])
                messages.append(["role": "user", "content": content])
            case .assistant(let text, let calls):
                var content: [[String: Any]] = []
                if !text.isEmpty { content.append(["type": "text", "text": text]) }
                for call in calls {
                    content.append(["type": "tool_use", "id": call.id, "name": call.name,
                                    "input": APIFormat.decode(call.argumentsJSON) ?? [:]])
                }
                // An empty text block is refused; a turn with nothing in it is left out.
                if !content.isEmpty { messages.append(["role": "assistant", "content": content]) }
            case .toolResults(let results):
                messages.append(["role": "user", "content": results.map { result -> [String: Any] in
                    ["type": "tool_result", "tool_use_id": result.callID, "content": result.content]
                }])
            }
        }

        var body: [String: Any] = [
            "model": model, "stream": true, "messages": messages,
            "max_tokens": parts.options.maximumTokens,
        ]
        if parts.sendsTemperature { body["temperature"] = min(1, parts.options.temperature) }
        if !parts.instructions.isEmpty { body["system"] = parts.instructions }
        if !parts.tools.isEmpty {
            body["tools"] = parts.tools.map { tool -> [String: Any] in
                ["name": tool.name, "description": tool.description,
                 "input_schema": APIFormat.schema(tool.parameters)]
            }
        }

        var request = APIFormat.post(base.appending(path: "v1/messages"))
        if let key = parts.key, !key.isEmpty { request.setValue(key, forHTTPHeaderField: "x-api-key") }
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.httpBody = APIFormat.encode(body)
        return request
    }

    static func take(_ event: SSEEvent, model: String, into state: inout APIStreamState) throws {
        guard let object = APIFormat.decode(event.data) else { return }
        let type = object["type"] as? String ?? event.event ?? ""
        let index = object["index"] as? Int ?? 0

        switch type {
        case "content_block_start":
            if let block = object["content_block"] as? [String: Any], block["type"] as? String == "tool_use" {
                state.pending[index] = APIToolCall(
                    id: block["id"] as? String ?? "toolu_\(index)",
                    name: block["name"] as? String ?? "",
                    argumentsJSON: ""
                )
            }
        case "content_block_delta":
            guard let delta = object["delta"] as? [String: Any] else { return }
            if let text = delta["text"] as? String, delta["type"] as? String == "text_delta" {
                state.text += text
            } else if let piece = delta["partial_json"] as? String {
                state.pending[index]?.argumentsJSON += piece
            }
        case "message_delta":
            if let delta = object["delta"] as? [String: Any], delta["stop_reason"] as? String == "refusal" {
                throw AIFailure.refused
            }
        case "message_stop":
            state.isFinished = true
            state.settleCalls()
        case "error":
            throw APIFormat.failure(streamError: object, model: model)
        default:
            break
        }
    }
}
