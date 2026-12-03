import Foundation

/// A picture ready to go into a request.
nonisolated struct APIImage: Equatable, Sendable {
    let mediaType: String
    let base64: String

    /// The type is read from the file's first bytes; a file that is none of
    /// the four kinds the services take is not sent.
    init?(data: Data) {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            mediaType = "image/png"
        } else if bytes.starts(with: [0xFF, 0xD8, 0xFF]) {
            mediaType = "image/jpeg"
        } else if bytes.starts(with: Array("GIF8".utf8)) {
            mediaType = "image/gif"
        } else if bytes.count >= 12, bytes.starts(with: Array("RIFF".utf8)), Array(bytes[8..<12]) == Array("WEBP".utf8) {
            mediaType = "image/webp"
        } else {
            return nil
        }
        base64 = data.base64EncodedString()
    }
}

/// A call the model asked for.
nonisolated struct APIToolCall: Equatable, Sendable {
    var id: String
    var name: String
    /// The arguments as the service sent them, assembled from its pieces.
    /// OpenAI wants the same text back.
    var argumentsJSON: String
    /// Gemini's `thoughtSignature`, handed back as it came.
    var signature: String? = nil

    var arguments: [String: String] { Self.arguments(from: argumentsJSON) }

    /// A JSON object as strings: numbers and booleans as their text, anything
    /// nested as compact JSON. Not an object — nothing.
    static func arguments(from json: String) -> [String: String] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var result: [String: String] = [:]
        for (key, value) in object {
            switch value {
            case let text as String:
                result[key] = text
            case let number as NSNumber:
                // A JSON boolean is an NSNumber too.
                if CFGetTypeID(number) == CFBooleanGetTypeID() {
                    result[key] = number.boolValue ? "true" : "false"
                } else {
                    result[key] = number.stringValue
                }
            case is NSNull:
                result[key] = ""
            default:
                let nested = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
                result[key] = nested.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            }
        }
        return result
    }
}

/// One block of an Anthropic answer. Thinking blocks are sent back exactly as
/// they came, where they came: the service checks their signatures, and a
/// block left out or moved before a tool's result is refused or dropped.
nonisolated enum APIBlock: Equatable, Sendable {
    case text(String)
    /// The summary shown (empty when the service keeps it to itself), and the
    /// signature that vouches for it.
    case thinking(text: String, signature: String)
    /// A block the service encrypted: its `data`.
    case redactedThinking(String)
    /// Holds the call's id until the call is whole.
    case toolUse(APIToolCall)

    var isThinking: Bool {
        switch self {
        case .thinking, .redactedThinking: true
        case .text, .toolUse: false
        }
    }
}

nonisolated struct APIToolResult: Equatable, Sendable {
    let callID: String
    let name: String
    let content: String
}

/// One turn of a conversation, before it is put into any one service's words.
nonisolated enum APIMessage: Equatable, Sendable {
    case user(text: String, image: APIImage?)
    /// `blocks`: Anthropic's content of this turn in the order it came, so
    /// its thinking blocks go back unchanged and in place; empty for the
    /// other services and for turns from a saved chat.
    case assistant(text: String, calls: [APIToolCall], blocks: [APIBlock] = [])
    case toolResults([APIToolResult])
}

/// A tool as the services are told about it.
nonisolated struct APIToolSpec: Equatable, Sendable {
    let name: String
    let description: String
    let parameters: [AITool.Parameter]

    init(name: String, description: String, parameters: [AITool.Parameter]) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }

    init(_ tool: AITool) {
        self.init(name: tool.name, description: tool.description, parameters: tool.parameters)
    }
}

nonisolated struct APIRequestParts: Sendable {
    var connection: APIConnection
    var key: String?
    var instructions: String
    var history: [APIMessage]
    var tools: [APIToolSpec]
    var options: AIOptions
    /// Some models refuse a temperature; a request that was refused for it is
    /// sent again without.
    var sendsTemperature = true
}

/// What has been read of one answer so far.
nonisolated struct APIStreamState: Sendable {
    /// The text of this round.
    var text = ""
    /// What the model thought this round, as far as the service shows it.
    var thought = ""
    /// Anthropic's blocks of this round, by their index in the stream.
    var blocks: [Int: APIBlock] = [:]
    /// Calls the model finished asking for, in order.
    var calls: [APIToolCall] = []
    /// The service said the answer is complete.
    var isFinished = false
    /// Calls still arriving in pieces, by their index in the stream.
    var pending: [Int: APIToolCall] = [:]

    /// The answer is complete: calls still in pieces are whole now.
    mutating func settleCalls() {
        for index in pending.keys.sorted() {
            if let call = pending[index] {
                calls.append(call)
                if case .toolUse? = blocks[index] { blocks[index] = .toolUse(call) }
            }
        }
        pending.removeAll()
    }

    /// Anthropic's blocks in the order they came; `keeping` is the calls that
    /// stay in the turn, so a call left out takes its block with it.
    func orderedBlocks(keeping kept: [APIToolCall]) -> [APIBlock] {
        let ids = Set(kept.map(\.id))
        return blocks.keys.sorted().compactMap { index in
            guard let block = blocks[index] else { return nil }
            if case .toolUse(let call) = block, !ids.contains(call.id) { return nil }
            return block
        }
    }

    /// A piece of thought; a new block of thoughts starts a new paragraph.
    mutating func think(_ piece: String, startsBlock: Bool) {
        guard !piece.isEmpty else { return }
        if startsBlock, !thought.isEmpty, !thought.hasSuffix("\n\n") { thought += "\n\n" }
        thought += piece
    }
}
