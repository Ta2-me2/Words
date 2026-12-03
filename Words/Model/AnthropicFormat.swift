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
            case .assistant(let text, let calls, let blocks):
                var content: [[String: Any]] = []
                if blocks.isEmpty {
                    if !text.isEmpty { content.append(["type": "text", "text": text]) }
                    for call in calls { content.append(use(call)) }
                } else {
                    // As it came: thinking blocks unchanged and in their places.
                    for block in blocks {
                        switch block {
                        case .text(let text):
                            if !text.isEmpty { content.append(["type": "text", "text": text]) }
                        case .thinking(let text, let signature):
                            content.append(["type": "thinking", "thinking": text, "signature": signature])
                        case .redactedThinking(let data):
                            content.append(["type": "redacted_thinking", "data": data])
                        case .toolUse(let call):
                            content.append(use(call))
                        }
                    }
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
        let thinking = parts.options.thinks ? Thinking(model: model) : nil
        switch thinking {
        case .adaptive:
            // The model decides how long to think; "summarized" so there is
            // something to show while it does (newer models show nothing by
            // default, which looks like a long pause).
            body["thinking"] = ["type": "adaptive", "display": "summarized"]
        case .budget:
            body["thinking"] = ["type": "enabled", "budget_tokens": budget]
        case nil:
            break
        }
        if thinking != nil {
            body["max_tokens"] = parts.options.maximumTokens + AIOptions.thinkingRoom
        } else if parts.sendsTemperature {
            // A thinking model takes no temperature.
            body["temperature"] = min(1, parts.options.temperature)
        }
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

    private static func use(_ call: APIToolCall) -> [String: Any] {
        ["type": "tool_use", "id": call.id, "name": call.name, "input": APIFormat.decode(call.argumentsJSON) ?? [:]]
    }

    /// How a Claude model is asked to think.
    enum Thinking: Equatable {
        /// 4.6 and later: it decides how much.
        case adaptive
        /// 3.7 up to 4.5: a budget of tokens.
        case budget

        /// `nil` for a model that cannot think (3.5 and older) or is not Claude.
        init?(model: String) {
            let name = model.lowercased().split(separator: "/").last.map(String.init) ?? ""
            guard name.hasPrefix("claude-") else { return nil }
            // The old names put the version first: claude-3-7-sonnet, claude-3-5-haiku.
            if name.hasPrefix("claude-3") {
                guard name.hasPrefix("claude-3-7") else { return nil }
                self = .budget
                return
            }
            // claude-<family>-<major>[-<minor>][-<date>]; OpenRouter writes 4.6.
            let words = name.split { $0 == "-" || $0 == "." }.dropFirst(2)
            guard let major = words.first.flatMap({ Int($0) }) else { return nil }
            // A minor version is one or two digits; eight are a date.
            let minor = words.dropFirst().first.flatMap { $0.count <= 2 ? Int($0) : nil } ?? 0
            if major >= 5 || (major == 4 && minor >= 6) { self = .adaptive }
            else if major == 4 { self = .budget }
            else { return nil }
        }
    }

    /// The older models' thinking budget: enough for a tutor's question.
    static let budget = 4_096

    static func take(_ event: SSEEvent, model: String, into state: inout APIStreamState) throws {
        guard let object = APIFormat.decode(event.data) else { return }
        let type = object["type"] as? String ?? event.event ?? ""
        let index = object["index"] as? Int ?? 0

        switch type {
        case "content_block_start":
            guard let block = object["content_block"] as? [String: Any] else { return }
            switch block["type"] as? String {
            case "tool_use":
                let call = APIToolCall(
                    id: block["id"] as? String ?? "toolu_\(index)",
                    name: block["name"] as? String ?? "",
                    argumentsJSON: ""
                )
                state.pending[index] = call
                state.blocks[index] = .toolUse(call)
            case "text":
                let text = block["text"] as? String ?? ""
                state.text += text
                state.blocks[index] = .text(text)
            case "thinking":
                let text = block["thinking"] as? String ?? ""
                state.think(text, startsBlock: true)
                state.blocks[index] = .thinking(text: text, signature: block["signature"] as? String ?? "")
            case "redacted_thinking":
                state.blocks[index] = .redactedThinking(block["data"] as? String ?? "")
            default:
                break
            }
        case "content_block_delta":
            guard let delta = object["delta"] as? [String: Any] else { return }
            switch delta["type"] as? String {
            case "text_delta":
                let text = delta["text"] as? String ?? ""
                state.text += text
                if case .text(let earlier)? = state.blocks[index] { state.blocks[index] = .text(earlier + text) }
            case "thinking_delta":
                let piece = delta["thinking"] as? String ?? ""
                guard case .thinking(let earlier, let signature)? = state.blocks[index] else {
                    state.think(piece, startsBlock: false)
                    return
                }
                state.think(piece, startsBlock: earlier.isEmpty)
                state.blocks[index] = .thinking(text: earlier + piece, signature: signature)
            case "signature_delta":
                if case .thinking(let text, let earlier)? = state.blocks[index] {
                    state.blocks[index] = .thinking(text: text, signature: earlier + (delta["signature"] as? String ?? ""))
                }
            case "input_json_delta":
                state.pending[index]?.argumentsJSON += delta["partial_json"] as? String ?? ""
            default:
                // Older events had no type on a JSON piece.
                if let piece = delta["partial_json"] as? String { state.pending[index]?.argumentsJSON += piece }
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
