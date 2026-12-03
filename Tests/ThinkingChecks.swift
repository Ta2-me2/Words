import Foundation

/// Thinking before answering (F47) and the answer typed out (F48): what each
/// service is asked, how its thoughts are read, Anthropic's thinking blocks
/// going back unchanged between tool calls, thoughts kept in a chat, and the
/// pace of the typing.

private func sse(_ events: [[String: Any]], named: Bool = false) -> Data {
    var text = ""
    for event in events {
        let data = (try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys])) ?? Data()
        if named, let type = event["type"] as? String { text += "event: \(type)\n" }
        text += "data: \(String(decoding: data, as: UTF8.self))\n\n"
    }
    return Data(text.utf8)
}

private func body(_ request: URLRequest?) -> [String: Any] {
    guard let data = request?.httpBody,
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

private func thinkingParts(_ provider: APIProvider, address: String, model: String, thinks: Bool,
                           history: [APIMessage] = [.user(text: "Haus?", image: nil)]) -> APIRequestParts {
    APIRequestParts(
        connection: APIConnection(provider: provider, address: address, model: model),
        key: "sk-test", instructions: "Be brief.", history: history, tools: [],
        options: AIOptions(temperature: 0.3, maximumTokens: 500, thinks: thinks))
}

/// An Anthropic answer that thinks, says a word, thinks again and calls a tool.
private let anthropicThinking = sse([
    ["type": "message_start", "message": ["id": "msg_1"]],
    ["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": "", "signature": ""]],
    ["type": "content_block_delta", "index": 0, "delta": ["type": "thinking_delta", "thinking": "The learner asks "]],
    ["type": "content_block_delta", "index": 0, "delta": ["type": "thinking_delta", "thinking": "about water."]],
    ["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "sig-"]],
    ["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "one"]],
    ["type": "content_block_stop", "index": 0],
    ["type": "content_block_start", "index": 1, "content_block": ["type": "text", "text": ""]],
    ["type": "content_block_delta", "index": 1, "delta": ["type": "text_delta", "text": "Let me look."]],
    ["type": "content_block_stop", "index": 1],
    ["type": "content_block_start", "index": 2, "content_block": ["type": "redacted_thinking", "data": "secret"]],
    ["type": "content_block_stop", "index": 2],
    ["type": "content_block_start", "index": 3, "content_block": ["type": "thinking", "thinking": "", "signature": ""]],
    ["type": "content_block_delta", "index": 3, "delta": ["type": "thinking_delta", "thinking": "Search it."]],
    ["type": "content_block_delta", "index": 3, "delta": ["type": "signature_delta", "signature": "sig-two"]],
    ["type": "content_block_stop", "index": 3],
    ["type": "content_block_start", "index": 4,
     "content_block": ["type": "tool_use", "id": "toolu_1", "name": "search_library", "input": [String: Any]()]],
    ["type": "content_block_delta", "index": 4, "delta": ["type": "input_json_delta", "partial_json": "{\"keyword\":"]],
    ["type": "content_block_delta", "index": 4, "delta": ["type": "input_json_delta", "partial_json": "\"water\"}"]],
    ["type": "content_block_stop", "index": 4],
    ["type": "message_delta", "delta": ["stop_reason": "tool_use"]],
    ["type": "message_stop"],
], named: true)

private let anthropicAnswer = sse([
    ["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": "", "signature": ""]],
    ["type": "content_block_delta", "index": 0, "delta": ["type": "thinking_delta", "thinking": "Found it."]],
    ["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "sig-three"]],
    ["type": "content_block_start", "index": 1, "content_block": ["type": "text", "text": ""]],
    ["type": "content_block_delta", "index": 1, "delta": ["type": "text_delta", "text": "Wasser."]],
    ["type": "message_stop"],
], named: true)

func checkThinkingFormats() throws {
    section("Which models can think (F47)")

    let thinking = AnthropicFormat.Thinking.init(model:)
    check("Claude 4.6 and later decide how much they think",
          ["claude-opus-4-6", "claude-sonnet-4-6", "claude-opus-5-5", "claude-fable-5-2", "claude-haiku-5-5",
           "anthropic/claude-opus-4.6"].allSatisfy { thinking($0) == .adaptive })
    check("Claude 3.7 up to 4.5 get a budget",
          ["claude-3-7-sonnet-latest", "claude-sonnet-4-5", "claude-haiku-4-5", "claude-opus-4-1-20250805",
           "claude-sonnet-4-20250514"].allSatisfy { thinking($0) == .budget })
    check("older Claude and other models cannot",
          ["claude-3-5-sonnet-latest", "claude-3-opus-20240229", "gpt-4o", ""].allSatisfy { thinking($0) == nil })
    check("Gemini 2.5 and later can, earlier cannot",
          GeminiFormat.thinks("gemini-2.5-flash") && GeminiFormat.thinks("gemini-3-pro-preview")
          && GeminiFormat.thinks("google/gemini-3.5-flash") && !GeminiFormat.thinks("gemini-2.0-flash")
          && !GeminiFormat.thinks("gemini-1.5-pro"))
    let openRouter = APIConnection(provider: .openAICompatible, address: "https://openrouter.ai/api/v1", model: "deepseek/deepseek-r1")
    let deepSeek = APIConnection(provider: .openAICompatible, address: "https://api.deepseek.com", model: "deepseek-reasoner")
    check("over OpenAI's words, only OpenRouter is asked to think",
          APIModels.capabilities(of: openRouter).contains(.thinks) && !APIModels.capabilities(of: deepSeek).contains(.thinks))

    section("What is sent to think")

    let claude = "https://api.anthropic.com"
    let adaptive = body(AnthropicFormat.request(thinkingParts(.anthropic, address: claude, model: "claude-opus-4-6", thinks: true)))
    check("anthropic: adaptive, summed up to show",
          (adaptive["thinking"] as? [String: Any])?["type"] as? String == "adaptive"
          && (adaptive["thinking"] as? [String: Any])?["display"] as? String == "summarized")
    check("anthropic: no temperature while thinking, and room for the thoughts",
          adaptive["temperature"] == nil && adaptive["max_tokens"] as? Int == 500 + AIOptions.thinkingRoom)
    let budget = body(AnthropicFormat.request(thinkingParts(.anthropic, address: claude, model: "claude-sonnet-4-5", thinks: true)))
    let budgetThinking = budget["thinking"] as? [String: Any]
    check("anthropic: an older model gets a budget under its limit",
          budgetThinking?["type"] as? String == "enabled"
          && (budgetThinking?["budget_tokens"] as? Int ?? .max) < (budget["max_tokens"] as? Int ?? 0))
    let plain = body(AnthropicFormat.request(thinkingParts(.anthropic, address: claude, model: "claude-opus-4-6", thinks: false)))
    check("anthropic: without Think nothing changes",
          plain["thinking"] == nil && plain["temperature"] as? Double == 0.3 && plain["max_tokens"] as? Int == 500)
    let old = body(AnthropicFormat.request(thinkingParts(.anthropic, address: claude, model: "claude-3-5-haiku-latest", thinks: true)))
    check("anthropic: a model that cannot think is not asked to", old["thinking"] == nil && old["temperature"] != nil)

    let google = "https://generativelanguage.googleapis.com/v1beta"
    let gemini = body(GeminiFormat.request(thinkingParts(.gemini, address: google, model: "gemini-2.5-flash", thinks: true)))
    let geminiConfig = gemini["generationConfig"] as? [String: Any]
    let geminiThinking = geminiConfig?["thinkingConfig"] as? [String: Any]
    check("gemini: thoughts included, as long as it likes",
          geminiThinking?["includeThoughts"] as? Bool == true && geminiThinking?["thinkingBudget"] as? Int == -1
          && geminiConfig?["maxOutputTokens"] as? Int == 500 + AIOptions.thinkingRoom)
    let geminiPlain = body(GeminiFormat.request(thinkingParts(.gemini, address: google, model: "gemini-2.5-flash", thinks: false)))
    check("gemini: without Think it does not think",
          ((geminiPlain["generationConfig"] as? [String: Any])?["thinkingConfig"] as? [String: Any])?["thinkingBudget"] as? Int == 0)

    let routed = body(OpenAIFormat.request(thinkingParts(.openAICompatible, address: "https://openrouter.ai/api/v1",
                                                         model: "deepseek/deepseek-r1", thinks: true)))
    check("openrouter: asked to reason", (routed["reasoning"] as? [String: Any])?["effort"] as? String == "medium")
    let openAI = body(OpenAIFormat.request(thinkingParts(.openAICompatible, address: "https://api.openai.com/v1",
                                                         model: "gpt-5", thinks: true)))
    check("openai itself: nothing it does not know", openAI["reasoning"] == nil)

    section("Thoughts read from the stream")

    for chunk in [4096, 1] {
        let state = try readStream(anthropicThinking, .anthropic, chunk: chunk)
        check("anthropic: thoughts apart from the answer, a paragraph each (pieces of \(chunk))",
              state.thought == "The learner asks about water.\n\nSearch it." && state.text == "Let me look."
              && state.calls.first?.arguments == ["keyword": "water"] && state.isFinished)
        let blocks = state.orderedBlocks(keeping: state.calls)
        check("anthropic: every block in its place, signatures whole (pieces of \(chunk))",
              blocks == [.thinking(text: "The learner asks about water.", signature: "sig-one"), .text("Let me look."),
                         .redactedThinking("secret"), .thinking(text: "Search it.", signature: "sig-two"),
                         .toolUse(state.calls[0])])
        check("anthropic: a call left out takes its block with it",
              !state.orderedBlocks(keeping: []).contains { if case .toolUse = $0 { true } else { false } })
    }

    let geminiStream = sse([
        ["candidates": [["content": ["parts": [["text": "**Weighing** the tenses", "thought": true]]]]]],
        ["candidates": [["content": ["parts": [["text": "Have been."]]], "finishReason": "STOP"]]],
    ])
    let geminiState = try readStream(geminiStream, .gemini, chunk: 7)
    check("gemini: a thought part is a thought, not the answer",
          geminiState.thought == "**Weighing** the tenses" && geminiState.text == "Have been.")

    let deepSeekStream = sse([
        ["choices": [["delta": ["reasoning_content": "Hmm, "]]]],
        ["choices": [["delta": ["reasoning": "tenses.", "content": NSNull()]]]],
        ["choices": [["delta": ["content": "Have been."], "finish_reason": "stop"]]],
    ])
    let deepSeekState = try readStream(deepSeekStream, .openAICompatible, chunk: 5)
    check("openai's words: reasoning_content and reasoning are thoughts",
          deepSeekState.thought == "Hmm, tenses." && deepSeekState.text == "Have been.")

    section("Anthropic's thinking goes back unchanged")

    let state = try readStream(anthropicThinking, .anthropic, chunk: 64)
    let replayed = AnthropicFormat.request(thinkingParts(
        .anthropic, address: claude, model: "claude-opus-4-6", thinks: true,
        history: [.user(text: "Water?", image: nil),
                  .assistant(text: state.text, calls: state.calls, blocks: state.orderedBlocks(keeping: state.calls)),
                  .toolResults([APIToolResult(callID: "toolu_1", name: "search_library", content: "Wasser")])]))
    let turn = ((body(replayed)["messages"] as? [[String: Any]]) ?? [])[1]
    let content = turn["content"] as? [[String: Any]] ?? []
    check("the turn goes back block by block, in order",
          content.map { $0["type"] as? String ?? "" } == ["thinking", "text", "redacted_thinking", "thinking", "tool_use"])
    check("with the thoughts and signatures as they came",
          content[0]["thinking"] as? String == "The learner asks about water." && content[0]["signature"] as? String == "sig-one"
          && content[2]["data"] as? String == "secret" && content[3]["signature"] as? String == "sig-two")
    let saved = AnthropicFormat.request(thinkingParts(
        .anthropic, address: claude, model: "claude-opus-4-6", thinks: false,
        history: [.user(text: "Water?", image: nil), .assistant(text: "Wasser.", calls: []), .user(text: "And?", image: nil)]))
    let savedTurn = ((body(saved)["messages"] as? [[String: Any]]) ?? [])[1]["content"] as? [[String: Any]] ?? []
    check("a turn from a saved chat has no blocks: its text alone", savedTurn.map { $0["type"] as? String ?? "" } == ["text"])
}

func checkThinkingSession() async {
    section("A session that thinks")

    let connection = APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "claude-opus-4-6")
    let keys = MemoryKeyStore()
    try? keys.setKey("sk-test", for: connection.keyAccount)
    let transport = RecordedTransport([.init(anthropicThinking, chunk: 9), .init(anthropicAnswer, chunk: 9)])
    let engine = APIEngine(connection: connection, keys: keys, transport: transport)
    let log = CallLog()
    let session = engine.makeSession(instructions: "Be brief.", tools: [searchTool(log)])
    var replies: [AIReply] = []
    do {
        for try await reply in session.replies(AIPrompt(text: "Water?"), options: AIOptions(temperature: 0.3, maximumTokens: 500, thinks: true)) {
            replies.append(reply)
        }
    } catch {}
    check("thoughts arrive before the answer, and grow",
          replies.contains { !$0.thought.isEmpty && $0.text.isEmpty }
          && zip(replies, replies.dropFirst()).allSatisfy { $1.thought.hasPrefix($0.thought) })
    check("the rounds join: thoughts with thoughts, words with words",
          replies.last == AIReply(text: "Let me look.\n\nWasser.",
                                  thought: "The learner asks about water.\n\nSearch it.\n\nFound it."))
    let second = body(transport.requests.last)
    let sentBack = ((second["messages"] as? [[String: Any]]) ?? []).compactMap { message -> [String]? in
        guard message["role"] as? String == "assistant" else { return nil }
        return (message["content"] as? [[String: Any]] ?? []).map { $0["type"] as? String ?? "" }
    }
    check("the tool's round goes back with its thinking", sentBack == [["thinking", "text", "redacted_thinking", "thinking", "tool_use"]])

    var texts: [String] = []
    let plain = engine.makeSession(instructions: "Be brief.", tools: [])
    do { for try await text in plain.stream(AIPrompt(text: "?"), options: AIOptions(temperature: 0.3, maximumTokens: 500)) { texts.append(text) } } catch {}
    check("the plain stream hears only the words", !texts.isEmpty && texts.allSatisfy { !$0.contains("Found it") })

    let nonThinking = APIEngine(connection: APIConnection(provider: .anthropic, address: "https://api.anthropic.com",
                                                          model: "claude-3-5-haiku-latest"), keys: keys, transport: transport)
    check("an engine whose model cannot think says so", !nonThinking.capabilities.contains(.thinks)
          && engine.capabilities.contains(.thinks))
}

func checkThoughtsInChat() throws {
    section("Thoughts kept in a chat")

    let start = Date(timeIntervalSince1970: 1_000)
    var conversation = AssistantConversation()
    let turn = conversation.begin("Been or gone?")!
    let asked = conversation.messages[1].date
    conversation.write(AIReply(text: "", thought: "Weighing"), turn: turn, at: asked.addingTimeInterval(2))
    check("while it thinks, it is thinking", conversation.messages[1].isThinking && conversation.messages[1].thoughtSeconds == nil)
    conversation.write(AIReply(text: "Been.", thought: "Weighing the tenses"), turn: turn, at: asked.addingTimeInterval(7))
    check("the first word ends the thinking, timed from the question",
          !conversation.messages[1].isThinking && abs((conversation.messages[1].thoughtSeconds ?? 0) - 7) < 0.01
          && conversation.messages[1].thought == "Weighing the tenses")
    conversation.write(AIReply(text: "Been. Always.", thought: "Weighing the tenses"), turn: turn, at: asked.addingTimeInterval(9))
    check("and the time does not move on with the answer", abs((conversation.messages[1].thoughtSeconds ?? 0) - 7) < 0.01)
    conversation.finish(turn: turn)

    var stopped = AssistantConversation()
    let second = stopped.begin("Why?")!
    stopped.write(AIReply(text: "", thought: "Hmm"), turn: second, at: start)
    stopped.cancel(turn: second, at: start.addingTimeInterval(3))
    check("stopped while thinking: the thoughts stay, timed", stopped.messages.count == 2
          && stopped.messages[1].thought == "Hmm" && stopped.messages[1].thoughtSeconds != nil)
    var silent = AssistantConversation()
    let third = silent.begin("Why?")!
    silent.cancel(turn: third)
    check("stopped before anything came: the empty answer goes", silent.messages.count == 1)

    let kept = conversation.messages.compactMap { ChatMessage($0, model: "claude-opus-4-6") }
    let data = try JSONEncoder().encode(kept)
    let read = try JSONDecoder().decode([ChatMessage].self, from: data)
    check("the thoughts and their time are saved with the chat",
          read[1].thought == "Weighing the tenses" && read[1].thoughtSeconds == kept[1].thoughtSeconds && read[0].thought == nil)
    check("and read back into a conversation", AssistantConversation(history: read).messages[1].thought == "Weighing the tenses")
    let older = try JSONDecoder().decode(ChatMessage.self, from: Data(
        #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","role":"wordy","text":"Hi","date":0}"#.utf8))
    check("a message saved before thoughts reads as before", older.thought == nil && older.thoughtSeconds == nil)

    let onlyThought = ChatMessage(AssistantConversation.Message(isLearner: false, text: "", thought: "Hmm", thoughtSeconds: 3), model: nil)
    check("an answer that is only thoughts is kept", onlyThought?.thought == "Hmm")
    let history = AIHistoryEntry.from([ChatMessage(role: .learner, text: "Why?"), onlyThought!,
                                       ChatMessage(role: .wordy, text: "Because.", thought: "secret")])
    check("thoughts never go to the model, nor an answer of thoughts only",
          history.map(\.text) == ["Why?", "Because."])
}

func checkTypingPace() {
    section("The answer typed out (F48)")

    func run(total: Int, seconds: Double, arriving: Bool, from head: Double = 0) -> Double {
        var head = head
        var time = 0.0
        while time < seconds {
            head = TypingPace.advance(head: head, total: total, seconds: 1.0 / 60, isArriving: arriving)
            time += 1.0 / 60
        }
        return head
    }
    check("caught up, a new letter comes at the steady pace and a little more",
          TypingPace.advance(head: 0, total: 1, seconds: 0.01, isArriving: true) < 0.01 * (TypingPace.steady + 60))
    let short = run(total: 40, seconds: 0.1, arriving: true)
    check("a few words take a moment", TypingPace.shown(head: short, total: 40) < 40)
    let burst = run(total: 600, seconds: 1, arriving: true)
    check("a paragraph at once is typed within a second", TypingPace.shown(head: burst, total: 600) == 600)
    let done = run(total: 3_000, seconds: 0.8, arriving: false, from: 1_000)
    check("the rest of a complete answer is shown quickly", done >= TypingPace.end(of: 3_000))
    check("never past the end, and back to it when the text grows shorter",
          TypingPace.advance(head: 50, total: 10, seconds: 0.1, isArriving: true) == TypingPace.end(of: 10)
          && run(total: 10, seconds: 3, arriving: true) == TypingPace.end(of: 10))
    check("the newest letter is faint, older ones settled",
          TypingPace.opacity(of: 99, head: 100) < 0.2 && TypingPace.opacity(of: 80, head: 100) == 1
          && TypingPace.opacity(of: 95, head: 100) > TypingPace.opacity(of: 99, head: 100))
    check("caught up, the last letters settle too", TypingPace.opacity(of: 9, head: TypingPace.end(of: 10)) == 1)
}
