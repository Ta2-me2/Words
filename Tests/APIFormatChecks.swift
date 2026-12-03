import Foundation

/// The API adapters' words: the server-sent stream, what is sent to each
/// service, what comes back, and how each service's errors read — all against
/// recorded answers, with no network.

func fixture(_ name: String) -> Data {
    (try? Data(contentsOf: URL(fileURLWithPath: "Fixtures/API/\(name)"))) ?? Data()
}

/// The same text with `\r\n` for `\n`.
func crlf(_ data: Data) -> Data {
    Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: "\r\n").utf8)
}

/// Runs bytes through the parser and the format, in pieces of `chunk` bytes.
func readStream(_ data: Data, _ provider: APIProvider, model: String = "m", chunk: Int) throws -> APIStreamState {
    var parser = SSEParser()
    var state = APIStreamState()
    let bytes = [UInt8](data)
    var start = 0
    while start < bytes.count {
        let end = min(start + chunk, bytes.count)
        for event in parser.feed(bytes[start..<end]) {
            try APIFormat.take(event, provider: provider, model: model, into: &state)
        }
        start = end
    }
    for event in parser.finish() { try APIFormat.take(event, provider: provider, model: model, into: &state) }
    return state
}

private func events(_ pieces: [String]) -> [SSEEvent] {
    var parser = SSEParser()
    var result: [SSEEvent] = []
    for piece in pieces { result += parser.feed(Array(piece.utf8)) }
    return result + parser.finish()
}

func checkServerSentEvents() {
    section("Server-sent events")

    check("one event", events(["data: hello\n\n"]) == [SSEEvent(event: nil, data: "hello")])
    check("two data lines are joined by a line break",
          events(["data: a\ndata: b\n\n"]) == [SSEEvent(event: nil, data: "a\nb")])
    check("the event name is kept", events(["event: ping\ndata: {}\n\n"]) == [SSEEvent(event: "ping", data: "{}")])
    check("a comment is skipped", events([": keep-alive\n\ndata: x\n\n"]) == [SSEEvent(event: nil, data: "x")])
    check("no space after the colon", events(["data:x\n\n"]) == [SSEEvent(event: nil, data: "x")])
    check("an event without data is none", events(["event: ping\n\n"]).isEmpty)
    check("the name does not carry over to the next event",
          events(["event: a\n\ndata: x\n\n"]) == [SSEEvent(event: nil, data: "x")])
    check("\\r\\n ends a line like \\n", events(["data: a\r\n\r\n"]) == [SSEEvent(event: nil, data: "a")])
    check("a lone \\r ends a line too", events(["data: a\r\r"]) == [SSEEvent(event: nil, data: "a")])
    check("\\r and \\n in two pieces are one line end",
          events(["data: a\r", "\n\n"]) == [SSEEvent(event: nil, data: "a")])
    var parser = SSEParser()
    var result: [SSEEvent] = []
    for byte in Array("data: groß ✓\n\n".utf8) { result += parser.feed([byte]) }
    check("…fed one byte at a time", result == [SSEEvent(event: nil, data: "groß ✓")])

    check("an event with no closing blank line is dropped", events(["data: half\n"]).isEmpty)
    check("a byte order mark at the start is skipped",
          events(["\u{FEFF}data: a\n\n"]) == [SSEEvent(event: nil, data: "a")])
}

func checkAPIStreams() throws {
    section("Each format, whole and byte by byte")

    let answer = "Das Haus ist groß. Привет ✓"
    let formats: [(String, APIProvider)] = [("openai", .openAICompatible), ("anthropic", .anthropic), ("gemini", .gemini)]

    for (name, provider) in formats {
        let text = fixture("\(name)-text.sse")
        for chunk in [4096, 7, 1] {
            let state = try readStream(text, provider, chunk: chunk)
            check("\(name): the answer in pieces of \(chunk) bytes",
                  state.text == answer && state.isFinished && state.calls.isEmpty)
        }
        let withCRLF = try readStream(crlf(text), provider, chunk: 5)
        check("\(name): with \\r\\n line ends", withCRLF.text == answer && withCRLF.isFinished)

        let cut = try readStream(fixture("\(name)-cut.sse"), provider, chunk: 3)
        check("\(name): a stream cut short is not finished", !cut.isFinished && !cut.text.isEmpty)

        let tools = try readStream(fixture("\(name)-tools.sse"), provider, chunk: 1)
        let ids = ["openai": "call_1", "anthropic": "toolu_1", "gemini": "search_library-0"]
        check("\(name): one tool call with its arguments",
              tools.calls.count == 1 && tools.calls[0].name == "search_library"
              && tools.calls[0].arguments == ["keyword": "water"] && tools.calls[0].id == ids[name]
              && tools.isFinished)
    }
    let anthropicTools = try readStream(fixture("anthropic-tools.sse"), .anthropic, chunk: 1)
    check("anthropic: the words before the call are kept", anthropicTools.text == "Let me look.")
    let geminiTools = try readStream(fixture("gemini-tools.sse"), .gemini, chunk: 1)
    check("gemini: the thought signature is kept", geminiTools.calls.first?.signature == "c2lnLTE=")

    section("Refusals and errors inside a stream")

    func failure(_ data: Data, _ provider: APIProvider) -> AIFailure? {
        do { _ = try readStream(data, provider, chunk: 16); return nil } catch { return error as? AIFailure }
    }
    check("openai: content filter", failure(fixture("openai-filter.sse"), .openAICompatible) == .refused)
    check("gemini: a blocked answer", failure(fixture("gemini-safety.sse"), .gemini) == .refused)
    check("gemini: a blocked question",
          failure(Data("data: {\"promptFeedback\":{\"blockReason\":\"SAFETY\"}}\n\n".utf8), .gemini) == .refused)
    check("anthropic: a refusal",
          failure(Data("data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"refusal\"}}\n\n".utf8), .anthropic) == .refused)
    check("openai: an error object in the stream", failure(fixture("openai-stream-error.sse"), .openAICompatible) == .rateLimited)
    check("anthropic: an overloaded service", failure(fixture("anthropic-overloaded.sse"), .anthropic) == .serverError)

    let thought = try readStream(
        Data("data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"hmm\",\"thought\":true},{\"text\":\"Ja\"}]}}]}\n\n".utf8),
        .gemini, chunk: 64)
    check("gemini: thinking is not part of the answer", thought.text == "Ja")
}

func checkAPIFailures() {
    section("Provider errors by kind")

    let table: [(String, Int, String, AIFailure)] = [
        ("openai-401.json", 401, "m", .badKey),
        ("openai-429.json", 429, "m", .rateLimited),
        ("openai-400-context.json", 400, "m", .contextFull),
        ("openai-502.html", 502, "m", .serverError),
        ("ollama-404.json", 404, "llama3.2", .modelMissing("llama3.2")),
        ("anthropic-401.json", 401, "m", .badKey),
        ("anthropic-429.json", 429, "m", .rateLimited),
        ("anthropic-529.json", 529, "m", .serverError),
        ("anthropic-400-context.json", 400, "m", .contextFull),
        ("gemini-400-key.json", 400, "m", .badKey),
        ("gemini-429.json", 429, "m", .rateLimited),
        ("gemini-404.json", 404, "gemini-9", .modelMissing("gemini-9")),
        ("gemini-503.json", 503, "m", .serverError),
    ]
    for (file, status, model, expected) in table {
        check("\(file) (\(status)) is \(expected)",
              APIFormat.failure(status: status, body: fixture(file), model: model) == expected)
    }
    if case .other(let text) = APIFormat.failure(status: 418, body: Data("teapot".utf8), model: "m") {
        check("anything else is described, with its code", text.contains("418"))
    } else {
        check("anything else is described, with its code", false)
    }
    check("an overloaded service in a 200-less reply with no body",
          APIFormat.failure(status: 500, body: Data(), model: "m") == .serverError)
}

private let pixelPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")!

private func parts(_ provider: APIProvider, address: String, model: String, key: String? = "sk-test",
                   tools: Bool = true) -> APIRequestParts {
    let call = APIToolCall(id: "call_1", name: "search_library", argumentsJSON: "{\"keyword\":\"water\"}", signature: "c2lnLTE=")
    return APIRequestParts(
        connection: APIConnection(provider: provider, address: address, model: model),
        key: key,
        instructions: "Be brief.",
        history: [
            .user(text: "Haus?", image: APIImage(data: pixelPNG)),
            .assistant(text: "", calls: [call]),
            .toolResults([APIToolResult(callID: "call_1", name: "search_library", content: "Wasser")]),
        ],
        tools: tools ? [APIToolSpec(name: "search_library", description: "Looks up words.",
                                    parameters: [.init(name: "keyword", description: "A keyword")])] : [],
        options: AIOptions(temperature: 0.3, maximumTokens: 200)
    )
}

private func json(_ any: Any?) -> [String: Any] { any as? [String: Any] ?? [:] }
private func list(_ any: Any?) -> [[String: Any]] { any as? [[String: Any]] ?? [] }
private func sent(_ request: URLRequest?) -> [String: Any] {
    guard let body = request?.httpBody,
          let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [:] }
    return object
}

func checkAPIRequests() {
    section("What is sent")

    let openAI = APIFormat.request(parts(.openAICompatible, address: "https://api.openai.com/v1/", model: "gpt-4o"))
    let ollama = APIFormat.request(parts(.openAICompatible, address: "http://localhost:11434/v1", model: "llama3.2", key: nil))
    let anthropic = APIFormat.request(parts(.anthropic, address: "https://api.anthropic.com", model: "claude-sonnet-4-5", key: "sk-ant"))
    let gemini = APIFormat.request(parts(.gemini, address: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-2.5-flash", key: "AIza"))

    check("addresses",
          openAI?.url?.absoluteString == "https://api.openai.com/v1/chat/completions"
          && ollama?.url?.absoluteString == "http://localhost:11434/v1/chat/completions"
          && anthropic?.url?.absoluteString == "https://api.anthropic.com/v1/messages"
          && gemini?.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:streamGenerateContent?alt=sse")
    check("every request is a POST that asks for a stream",
          [openAI, ollama, anthropic, gemini].allSatisfy {
              $0?.httpMethod == "POST" && $0?.value(forHTTPHeaderField: "Accept") == "text/event-stream"
          })
    check("keys go in headers",
          openAI?.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test"
          && anthropic?.value(forHTTPHeaderField: "x-api-key") == "sk-ant"
          && anthropic?.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01"
          && gemini?.value(forHTTPHeaderField: "x-goog-api-key") == "AIza")
    check("a server on this Mac with no key sends no header", ollama?.value(forHTTPHeaderField: "Authorization") == nil)
    check("a key is never in an address",
          !(openAI?.url?.absoluteString.contains("sk-test") ?? true)
          && !(anthropic?.url?.absoluteString.contains("sk-ant") ?? true)
          && !(gemini?.url?.absoluteString.contains("AIza") ?? true))

    // OpenAI
    let o = sent(openAI)
    let oMessages = list(o["messages"])
    check("openai: stream on, instructions first", o["stream"] as? Bool == true && oMessages.first?["role"] as? String == "system")
    let oImage = list(oMessages[1]["content"]).last
    check("openai: the picture is a data address",
          (json(oImage?["image_url"])["url"] as? String)?.hasPrefix("data:image/png;base64,") == true)
    let oCalls = list(oMessages[2]["tool_calls"])
    check("openai: the call goes back with its arguments as text",
          json(oCalls.first?["function"])["arguments"] as? String == "{\"keyword\":\"water\"}")
    check("openai: the result names its call",
          oMessages[3]["role"] as? String == "tool" && oMessages[3]["tool_call_id"] as? String == "call_1")
    let oTool = json(json(list(o["tools"]).first?["function"])["parameters"])
    check("openai: the tool's parameter is a required string",
          json(json(oTool["properties"])["keyword"])["type"] as? String == "string"
          && oTool["required"] as? [String] == ["keyword"])
    check("openai: the limit is named as OpenAI names it",
          o["max_completion_tokens"] as? Int == 200 && o["max_tokens"] == nil)
    check("elsewhere it is max_tokens", sent(ollama)["max_tokens"] as? Int == 200 && sent(ollama)["max_completion_tokens"] == nil)
    let reasoning = APIFormat.request(parts(.openAICompatible, address: "https://api.openai.com/v1", model: "gpt-5-mini"))
    check("a reasoning model is sent no temperature, others are",
          sent(reasoning)["temperature"] == nil && o["temperature"] != nil)

    // Anthropic
    let a = sent(anthropic)
    let aMessages = list(a["messages"])
    check("anthropic: system, limit", a["system"] as? String == "Be brief." && a["max_tokens"] as? Int == 200)
    let aFirst = list(aMessages[0]["content"])
    check("anthropic: the picture comes first", json(aFirst[0]["source"])["media_type"] as? String == "image/png"
          && aFirst[0]["type"] as? String == "image")
    check("anthropic: the call goes back as an object",
          json(list(aMessages[1]["content"]).first?["input"])["keyword"] as? String == "water")
    check("anthropic: the result names its call",
          list(aMessages[2]["content"]).first?["tool_use_id"] as? String == "call_1")
    check("anthropic: the tool has a schema",
          json(json(list(a["tools"]).first?["input_schema"])["properties"])["keyword"] != nil)

    // Gemini
    let g = sent(gemini)
    let gContents = list(g["contents"])
    check("gemini: instructions", list(json(g["systemInstruction"])["parts"]).first?["text"] as? String == "Be brief.")
    check("gemini: the picture", list(gContents[0]["parts"]).contains { json($0["inlineData"])["mimeType"] as? String == "image/png" })
    let gCall = list(gContents[1]["parts"]).first
    check("gemini: the call goes back with its signature",
          json(gCall?["functionCall"])["name"] as? String == "search_library" && gCall?["thoughtSignature"] as? String == "c2lnLTE=")
    check("gemini: the result", json(json(list(gContents[2]["parts"]).first?["functionResponse"])["response"])["result"] as? String == "Wasser")
    check("gemini: the tool is declared",
          json(list(json(list(g["tools"]).first)["functionDeclarations"]).first)["name"] as? String == "search_library")
    check("gemini: limit and no thinking",
          json(g["generationConfig"])["maxOutputTokens"] as? Int == 200
          && json(json(g["generationConfig"])["thinkingConfig"])["thinkingBudget"] as? Int == 0)

    check("no tools, no tools key",
          [(APIProvider.openAICompatible, "https://api.openai.com/v1", "gpt-4o"),
           (.anthropic, "https://api.anthropic.com", "claude-sonnet-4-5"),
           (.gemini, "https://generativelanguage.googleapis.com/v1beta", "gemini-2.5-flash")].allSatisfy {
              sent(APIFormat.request(parts($0.0, address: $0.1, model: $0.2, tools: false)))["tools"] == nil
          })

    check("a connection without a model makes no request",
          APIFormat.request(parts(.openAICompatible, address: "https://api.openai.com/v1", model: "")) == nil)
    check("neither does a plain-http address off this Mac",
          APIFormat.request(parts(.openAICompatible, address: "http://example.com/v1", model: "m")) == nil)
    check("neither does an address that is no address",
          APIFormat.request(parts(.openAICompatible, address: "not a url", model: "m")) == nil)
}

func checkAPIConnection() throws {
    section("Connections and what models can do")

    check("a PNG", APIImage(data: pixelPNG)?.mediaType == "image/png")
    check("a JPEG", APIImage(data: Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]))?.mediaType == "image/jpeg")
    check("anything else is not sent", APIImage(data: Data([1, 2, 3, 4])) == nil)

    let groq = APIConnection(provider: .openAICompatible, address: "https://api.groq.com/openai/v1", model: "llama")
    check("the key account names provider and host", groq.keyAccount == "openai@api.groq.com")
    check("this Mac is this Mac", APIConnection(provider: .openAICompatible, address: "http://localhost:1234/v1", model: "m").isOnThisMac
          && APIConnection(provider: .openAICompatible, address: "http://127.0.0.1:11434/v1", model: "m").isOnThisMac)
    check("OpenAI is not", !APIConnection(provider: .openAICompatible, address: "https://api.openai.com/v1", model: "m").isOnThisMac
          && groq.needsKey)

    func caps(_ provider: APIProvider, _ model: String, checked: AICapabilities? = nil) -> AICapabilities {
        APIModels.capabilities(of: APIConnection(provider: provider, address: provider.defaultAddress, model: model,
                                                  checkedCapabilities: checked?.rawValue))
    }
    let both: AICapabilities = [.seesPictures, .toolCalling]
    let thinking = both.union(.thinks)
    check("known models", caps(.anthropic, "claude-sonnet-4-5") == thinking && caps(.gemini, "gemini-2.5-flash") == thinking
          && caps(.openAICompatible, "gpt-4o") == both && caps(.openAICompatible, "anthropic/claude-sonnet-4.5") == both)
    check("a model that only calls tools", caps(.openAICompatible, "deepseek-chat") == [.toolCalling])
    check("an unknown model is text only", caps(.openAICompatible, "llama3.2").isEmpty)
    check("until a check says more", caps(.openAICompatible, "llama3.2", checked: [.seesPictures]) == [.seesPictures])
    check("a failed check takes nothing from a known model", caps(.anthropic, "claude-sonnet-4-5", checked: []) == thinking)

    let encoded = try JSONEncoder().encode(groq)
    check("the key is not part of a connection", !String(decoding: encoded, as: UTF8.self).lowercased().contains("key"))

    check("\"api\" is a choice of its own", AIEngineChoice(stored: "api") == .api && AIEngineChoice.api.stored == "api")
    check("an API that is not set up says which", AIText.problem(.needsSetup("Anthropic"))?.contains("Anthropic") == true)
    check("the new failures are among the examples to cover",
          AIFailure.examples.contains(.serverError) && AIFailure.examples.contains(.interrupted))
}
