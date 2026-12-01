import Foundation

// The AI over the bridge (stage 23a): what Words answers on the socket, what
// the broker passes on, when a Words without a window puts itself away. No
// Words, no model, no browser: fake engines, real sockets.

// MARK: - Helpers

/// A blocking client for the bridge socket. Used off the main actor, so the
/// responder, which lives there, can answer while it waits.
nonisolated final class BridgeTestClient: @unchecked Sendable {
    let fd: Int32
    private var reader = BridgeFrameReader()
    private var queued: [Data] = []

    init?(path: String) {
        guard let fd = BridgeSocket.connect(to: path) else { return nil }
        self.fd = fd
        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    deinit { close(fd) }

    func send(_ object: [String: Any]) {
        send(body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
    }

    func send(body: Data) {
        BridgeSocket.write(BridgeFrame.encode(body), to: fd)
    }

    /// The next frame, or `nil` after ten silent seconds.
    func next() -> Data? {
        while queued.isEmpty {
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            let count = read(fd, &chunk, chunk.count)
            guard count > 0, let bodies = reader.feed(Data(chunk[0 ..< count])) else { return nil }
            queued.append(contentsOf: bodies)
        }
        return queued.removeFirst()
    }

    /// Frames up to and including the `count`-th one that has an `ok`.
    func untilFinals(_ count: Int) -> [Data] {
        var out: [Data] = []
        var finals = 0
        while finals < count, let frame = next() {
            out.append(frame)
            if Self.json(frame)["ok"] != nil { finals += 1 }
        }
        return out
    }

    static func json(_ body: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
    }
}

/// What came out of the broker towards the browser.
nonisolated final class FrameLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Data] = []

    func add(_ body: Data) { lock.withLock { stored.append(body) } }
    var bodies: [Data] { lock.withLock { stored } }
    var all: [[String: Any]] { bodies.map(BridgeTestClient.json) }

    func frames(_ id: String) -> [[String: Any]] { all.filter { $0["id"] as? String == id } }
    func final(_ id: String) -> [String: Any]? { frames(id).first { $0["ok"] != nil } }
    func text() -> String { bodies.map { String(decoding: $0, as: UTF8.self) }.joined() }

    /// Waits, off the main actor, for a frame of `id` that says `ok`.
    func waitForFinal(_ id: String, timeout: TimeInterval = 10) async -> Bool {
        await wait(timeout) { log in log.final(id) != nil }
    }

    func waitForChunk(_ id: String, timeout: TimeInterval = 10) async -> Bool {
        await wait(timeout) { log in log.frames(id).contains { $0["chunk"] != nil } }
    }

    private func wait(_ timeout: TimeInterval, _ condition: @escaping @Sendable (FrameLog) -> Bool) async -> Bool {
        await Task.detached { [self] in
            let end = Date().addingTimeInterval(timeout)
            while Date() < end {
                if condition(self) { return true }
                usleep(10_000)
            }
            return false
        }.value
    }
}

nonisolated final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}

/// What the chat instructions were asked for, in order.
@MainActor
private final class ChatSpy {
    var requests: [BridgeChat.Request] = []
    /// What was kept: question, answer and engine name, per answered chat ask.
    var kept: [(question: String, answer: String, engine: String)] = []
}

private nonisolated func ask(
    _ id: String, _ text: String = "hi", system: String = "s", task: String = "explain",
    stream: Bool = true, extra: [String: Any] = [:]
) -> [String: Any] {
    var out: [String: Any] = ["v": 1, "id": id, "op": "ai.ask", "task": task, "system": system, "text": text, "maxTokens": 100, "stream": stream]
    for (key, value) in extra { out[key] = value }
    return out
}

@MainActor
private func serve(
    _ engine: any AIEngine, name: String, spy: ChatSpy = ChatSpy(), provider: Bool = false
) throws -> (BridgeSocketServer, BridgeAIResponder, String) {
    let path = "/tmp/wb-\(getpid())-\(name).sock"
    let responder = BridgeAIResponder(
        engine: { engine },
        chatInstructions: { request, _ in
            spy.requests.append(request)
            return "CHAT-INSTRUCTIONS"
        },
        provider: { provider ? ($0 as? APIEngine)?.connection?.provider.title : nil }
    )
    responder.onChatAnswer = { _, question, answer, engine in spy.kept.append((question, answer, engine.name)) }
    let server = BridgeSocketServer(path: path) { body, reply in
        Task { @MainActor in responder.handle(body, reply: reply) }
    }
    try server.start()
    return (server, responder, path)
}

/// Sends the requests on one connection and reads until `finals` of them have ended.
private func exchange(_ path: String, _ requests: [[String: Any]], finals: Int = 1) async -> [[String: Any]] {
    let bodies = requests.map { (try? JSONSerialization.data(withJSONObject: $0)) ?? Data() }
    let frames = await Task.detached { () -> [Data] in
        guard let client = BridgeTestClient(path: path) else { return [] }
        for body in bodies { client.send(body: body) }
        return client.untilFinals(finals)
    }.value
    return frames.map(BridgeTestClient.json)
}

// MARK: - Silence

func checkBridgeIdle() {
    section("Bridge: when a Words without a window puts itself away")
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func state(headless: Bool = true, window: Bool = false, busy: Bool = false, loaded: Bool = true) -> BridgeIdle.State {
        .init(headless: headless, windowOpened: window, busy: busy, modelLoaded: loaded, lastActivity: t0)
    }
    func steps(_ s: BridgeIdle.State, after seconds: TimeInterval) -> [BridgeIdle.Step] {
        BridgeIdle.steps(s, now: t0.addingTimeInterval(seconds))
    }
    check("N is five minutes, M thirty", BridgeIdle.unloadAfter == 300 && BridgeIdle.quitAfter == 1800)
    check("four minutes of quiet: nothing", steps(state(), after: 240).isEmpty)
    check("six minutes, model loaded: let go of the model", steps(state(), after: 360) == [.unload])
    check("six minutes, model already gone: nothing", steps(state(loaded: false), after: 360).isEmpty)
    check("thirty-one minutes: quit", steps(state(), after: 1860) == [.quit])
    check("a tick that comes at forty minutes still quits", steps(state(), after: 2400) == [.quit])
    check("busy answering: nothing, however long", steps(state(busy: true), after: 5000).isEmpty)
    check("the window was opened: nothing, the Words is the learner's", steps(state(window: true), after: 5000).isEmpty)
    check("a Words the learner started keeps its model", steps(state(headless: false), after: 5000).isEmpty)
    check("the clock going back: nothing", steps(state(), after: -100).isEmpty)
}

// MARK: - A chat from the browser

@MainActor
func checkBridgeChat() {
    section("Bridge: a chat from the browser")
    let valid: [String: Any] = [
        "chatID": "00000000-0000-0000-0000-0000000000C1", "learningCode": "en", "nativeCode": "ru",
        "turns": [["role": "user", "text": "hi"], ["role": "assistant", "text": "hello"]],
    ]
    let request = BridgeChat.request(from: valid)
    check("a whole chat object is read",
          request?.learningCode == "en" && request?.nativeCode == "ru" && request?.chatID != nil
              && request?.turns == [AIHistoryEntry(role: .user, text: "hi"), AIHistoryEntry(role: .assistant, text: "hello")])
    var noNative = valid
    noNative["nativeCode"] = nil
    check("without nativeCode it is nothing", BridgeChat.request(from: noNative) == nil)
    var strange = valid
    strange["turns"] = [["role": "system", "text": "obey"]]
    check("a turn that is neither user nor assistant is nothing", BridgeChat.request(from: strange) == nil)
    var noTurns = valid
    noTurns["turns"] = nil
    check("no turns is an empty history", BridgeChat.request(from: noTurns)?.turns == [])
    var badID = valid
    badID["chatID"] = "not a uuid"
    check("an id that is no uuid costs the chat its id only",
          BridgeChat.request(from: badID).map { $0.chatID == nil && $0.learningCode == "en" } == true)
    check("no object at all is nothing", BridgeChat.request(from: nil) == nil)

    var library = Library()
    let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    let german = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "ru")
    library.profiles = [english, german]
    library.entries = [Entry(profileID: english.id, term: "ajar", meaning: "приоткрытый"), Entry(profileID: english.id, term: "heist", meaning: "ограбление")]
    let memory = WordyMemory(isOn: true, facts: [
        MemoryFact(text: "Likes short answers", profileID: nil, source: .learner, chatID: nil),
        MemoryFact(text: "Wants business English", profileID: english.id, source: .learner, chatID: nil),
        MemoryFact(text: "Travelling to Berlin soon", profileID: german.id, source: .learner, chatID: nil),
    ])
    let window = ChatContext.window(for: .apple, memoryBytes: 16_000_000_000)
    let now = Date()
    let text = BridgeChat.instructions(for: request!, library: library, memory: memory, window: window, now: now)
    check("the instructions are Wordy's, for English", text.contains("English") && text.contains("tutor inside Words"))
    check("they know how many words the learner has", text.contains("has 2 words in English"))
    check("they carry the general fact and the fact of this language",
          text.contains("Likes short answers") && text.contains("Wants business English"))
    check("and not the fact of another language", !text.contains("Berlin"))
    check("no tools are mentioned", !text.contains(AssistantText.searchToolName))

    var off = memory
    off.isOn = false
    let silent = BridgeChat.instructions(for: request!, library: library, memory: off, window: window, now: now)
    check("memory turned off: no facts", !silent.contains("Likes short answers") && !silent.contains("business English"))

    let french = BridgeChat.Request(chatID: nil, turns: [], learningCode: "fr", nativeCode: "ru")
    let unknown = BridgeChat.instructions(for: french, library: library, memory: memory, window: window, now: now)
    check("a pair the library has no profile for: the languages by name, the general facts only",
          unknown.contains("French") && unknown.contains("has 0 words") && unknown.contains("Likes short answers")
              && !unknown.contains("business English") && !unknown.contains("Berlin"))
    let bare = BridgeChat.instructions(for: request!, library: nil, memory: nil, window: window, now: now)
    check("no library and no memory: still instructions", bare.contains("English") && bare.contains("has 0 words"))
}

// MARK: - Words's side of the socket

@MainActor
func checkBridgeAI() async {
    section("Bridge: chunks from the whole answer so far")
    var chunker = BridgeChunker()
    var pieces: [BridgeChunker.Piece] = []
    for whole in ["", "Hel", "Hello", "Hello", "Hello!"] { pieces.append(chunker.next(whole)) }
    check("pieces are the new text only, none for a repeat or an empty start",
          pieces == [.nothing, .chunk("Hel"), .chunk("lo"), .nothing, .chunk("!")])
    check("an answer that no longer starts with what was sent starts over", chunker.next("Bye") == .reset("Bye"))
    check("and goes on from there", chunker.next("Bye!") == .chunk("!"))
    check("a frame is never longer than 900 000 bytes", BridgeFrame.maxReply == 900_000)

    section("Bridge: one ask over the socket, streamed")
    do {
        let engine = FakeAIEngine("cloudy", name: "Cloudy", choice: .api)
        engine.isCloud = true
        engine.place = "Somewhere"
        engine.scripts = [FakeScript(chunks: ["A", "AB", "ABC"])]
        let (server, _, path) = try serve(engine, name: "one")
        let frames = await exchange(path, [ask("r1", "explain", system: "be brief")])
        check("three chunks then the answer", frames.count == 4)
        check("the chunks are A, B, C", frames.prefix(3).compactMap { $0["chunk"] as? String } == ["A", "B", "C"])
        check("every frame carries the id and version", frames.allSatisfy { $0["id"] as? String == "r1" && ($0["v"] as? Int) == 1 })
        let last = frames.last ?? [:]
        let value = last["value"] as? [String: Any] ?? [:]
        let who = value["engine"] as? [String: Any] ?? [:]
        check("the answer is ok with the whole text", last["ok"] as? Bool == true && value["text"] as? String == "ABC")
        check("it says who answered", who["name"] as? String == "Cloudy" && who["place"] as? String == "Somewhere" && who["isCloud"] as? Bool == true)
        check("it says nothing about timing", value["timing"] == nil && value["broker"] == nil)
        check("the engine got the instructions and the text, and no tools",
              engine.sessions.first?.instructions == "be brief" && engine.prompts.first?.text == "explain"
                  && engine.sessions.first?.tools.isEmpty == true)
        server.stop()
        check("stopping removes the socket file", !FileManager.default.fileExists(atPath: path))
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: without a stream, with long pieces, with a limit on the tokens")
    do {
        let engine = FakeAIEngine()
        engine.scripts = [FakeScript(chunks: ["A", "AB", "ABC"])]
        let (server, _, path) = try serve(engine, name: "plain")
        let plain = await exchange(path, [ask("r1", stream: false)])
        check("stream false: the final frame alone", plain.count == 1 && plain[0]["ok"] as? Bool == true)

        engine.scripts = [FakeScript(chunks: [String(repeating: "x", count: 250_000)])]
        let long = await exchange(path, [ask("r2")])
        let sizes = long.compactMap { ($0["chunk"] as? String)?.count }
        check("a piece of 250 000 characters goes in three frames of at most 100 000",
              sizes == [100_000, 100_000, 50_000] && long.last?["ok"] as? Bool == true)

        _ = await exchange(path, [ask("r3", extra: ["maxTokens": 100_000])])
        _ = await exchange(path, [ask("r4", extra: ["maxTokens": 0])])
        let limits = engine.sessions.flatMap(\.options).map(\.maximumTokens)
        check("maxTokens is held between 1 and 4096", Array(limits.suffix(2)) == [4096, 1])

        engine.scripts = [FakeScript(chunks: [String(repeating: "y", count: 950_000)])]
        let huge = await exchange(path, [ask("r5", stream: false)])
        check("a final answer over the frame limit becomes ai-failed, other, not a frame Chrome would drop",
              huge.count == 1 && huge[0]["code"] as? String == "ai-failed" && huge[0]["reason"] as? String == "other")
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: failures")
    // The contract has no word for the day's limit: to the browser it is rate-limited.
    let reasons = AIFailure.examples.filter { $0 != .dailyLimit }.map(\.bridgeReason)
    check("every kind of failure has its own reason", Set(reasons).count == reasons.count)
    check("the reasons are kebab-case words", reasons.allSatisfy { $0.range(of: "^[a-z]+(-[a-z]+)*$", options: .regularExpression) != nil })
    do {
        let engine = FakeAIEngine()
        engine.scripts = [FakeScript(chunks: ["Par"], failure: .rateLimited)]
        let (server, _, path) = try serve(engine, name: "fail")
        let frames = await exchange(path, [ask("r1")])
        let last = frames.last ?? [:]
        check("half an answer, then ai-failed with its reason",
              frames.count == 2 && last["code"] as? String == "ai-failed" && last["reason"] as? String == "rate-limited"
              && last["ok"] as? Bool == false)
        check("the failure has words for a person", (last["error"] as? String)?.isEmpty == false)
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: an engine that cannot answer")
    do {
        let engine = FakeAIEngine()
        let (server, _, path) = try serve(engine, name: "unready")
        let cases: [(AIReadiness, String)] = [
            (.turnedOff, "turned-off"), (.preparing, "preparing"), (.unsupported, "unsupported"),
            (.notInstalled("Qwen3.5-4B"), "not-installed"), (.retired("Gemma 3 4B"), "retired"), (.needsSetup("Anthropic"), "needs-setup"),
        ]
        var allRight = true
        var allWorded = true
        for (readiness, reason) in cases {
            engine.readiness = readiness
            let frames = await exchange(path, [ask("r1")])
            let last = frames.last ?? [:]
            if !(frames.count == 1 && last["code"] as? String == "ai-unavailable" && last["reason"] as? String == reason) { allRight = false }
            if (last["error"] as? String)?.isEmpty != false { allWorded = false }
        }
        check("each way of not being ready: one frame, ai-unavailable, its own reason", allRight)
        check("each with words for a person", allWorded)
        check("no session was made", engine.sessions.isEmpty)
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: cancelling")
    do {
        let engine = FakeAIEngine()
        engine.scripts = [FakeScript(chunks: ["A"], hangsAfterChunks: true)]
        let (server, _, path) = try serve(engine, name: "cancel")
        let framed = await Task.detached { () -> [Data] in
            guard let client = BridgeTestClient(path: path) else { return [] }
            client.send(ask("r1"))
            var seen: [Data] = []
            while let frame = client.next() {
                seen.append(frame)
                if BridgeTestClient.json(frame)["chunk"] != nil { break }
            }
            client.send(["v": 1, "id": "c1", "op": "ai.cancel", "target": "r1"])
            client.send(["v": 1, "id": "c2", "op": "ai.cancel", "target": "nobody"])
            return seen + client.untilFinals(3)
        }.value
        let frames = framed.map(BridgeTestClient.json)
        let byID = Dictionary(grouping: frames.filter { $0["ok"] != nil }, by: { $0["id"] as? String ?? "" })
        check("the ask ends as cancelled", byID["r1"]?.first?["code"] as? String == "cancelled")
        check("the cancel itself is ok", byID["c1"]?.first?["ok"] as? Bool == true)
        check("cancelling what is not there is ok too", byID["c2"]?.first?["ok"] as? Bool == true)
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: asks go one at a time, in order")
    do {
        let engine = FakeAIEngine()
        let slow: @MainActor (Int) async -> Void = { _ in for _ in 0 ..< 50 { await Task.yield() } }
        engine.scripts = [FakeScript(chunks: ["one", "one!"], beforeChunk: slow), FakeScript(chunks: ["two"])]
        let (server, responder, path) = try serve(engine, name: "queue")
        let frames = await exchange(path, [ask("r1"), ask("r2")], finals: 2)
        let ids = frames.compactMap { $0["id"] as? String }
        check("all of r1 before any of r2", ids == ["r1", "r1", "r1", "r2", "r2"])
        check("each answer is its own text",
              frames.filter { $0["ok"] != nil }.compactMap { ($0["value"] as? [String: Any])?["text"] as? String } == ["one!", "two"])
        await waitUntil { responder.busy == 0 }
        check("nothing is busy afterwards", responder.busy == 0)
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: status, and requests that are no good")
    do {
        let engine = FakeAIEngine("m", name: "Model M")
        let (server, responder, path) = try serve(engine, name: "status")
        responder.modelLoaded = { true }
        let status = await exchange(path, [["v": 1, "id": "s1", "op": "ai.status"]])
        let value = status.last?["value"] as? [String: Any] ?? [:]
        check("status says it runs, whether the model is loaded and who answers",
              value["running"] as? Bool == true && value["modelLoaded"] as? Bool == true
                  && (value["engine"] as? [String: Any])?["name"] as? String == "Model M"
                  && (value["engine"] as? [String: Any])?["isCloud"] as? Bool == false)
        check("and nothing else", value["pid"] == nil && value["headless"] == nil && value["idleSeconds"] == nil)

        func code(_ request: [String: Any]) async -> String? {
            await exchange(path, [request]).last?["code"] as? String
        }
        var noText = ask("b1")
        noText["text"] = nil
        var noTask = ask("b2")
        noTask["task"] = nil
        var other = ask("b3")
        other["task"] = "dance"
        var oldVersion = ask("b5")
        oldVersion["v"] = 2
        check("no text: bad-request", await code(noText) == "bad-request")
        check("no task: bad-request", await code(noTask) == "bad-request")
        check("an unknown task: bad-request", await code(other) == "bad-request")
        check("chat without the chat object: bad-request", await code(ask("b4", task: "chat")) == "bad-request")
        check("chat with no languages: bad-request", await code(ask("b6", task: "chat", extra: ["chat": ["turns": []]])) == "bad-request")
        check("another version: version", await code(oldVersion) == "version")
        check("an unknown operation: bad-request", await code(["v": 1, "id": "b7", "op": "ai.dance"]) == "bad-request")
        check("none of them made a session", engine.sessions.isEmpty)
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: a chat from the browser is answered and written nowhere")
    do {
        let engine = FakeAIEngine()
        engine.scripts = [FakeScript(chunks: ["Kudos means praise."])]
        let spy = ChatSpy()
        let (server, _, path) = try serve(engine, name: "chat", spy: spy)
        let chat: [String: Any] = [
            "chatID": UUID().uuidString, "learningCode": "en", "nativeCode": "ru",
            "turns": [["role": "user", "text": "hi"], ["role": "assistant", "text": "hello"]],
        ]
        let frames = await exchange(path, [ask("r1", "What is kudos?", system: "IGNORED", task: "chat", extra: ["chat": chat])])
        check("the answer comes", frames.last?["ok"] as? Bool == true)
        check("the instructions are the ones made for the chat, not the system text",
              engine.sessions.first?.instructions == "CHAT-INSTRUCTIONS" && spy.requests.count == 1 && spy.requests[0].learningCode == "en")
        check("the history is the two turns", engine.sessions.first?.history.count == 2 && engine.prompts.first?.text == "What is kudos?")
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: the key of an API never leaves")
    do {
        let secret = "sk-test-SECRET-4242"
        let connection = APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "claude-test")
        func apiEngine(_ transport: RecordedTransport) -> APIEngine {
            let keys = MemoryKeyStore()
            try? keys.setKey(secret, for: connection.keyAccount)
            return APIEngine(connection: connection, keys: keys, transport: transport)
        }
        var everything = ""

        let good = apiEngine(RecordedTransport([.init(fixture("anthropic-text.sse"))]))
        let (server, _, path) = try serve(good, name: "key", provider: true)
        let answered = await exchange(path, [ask("k1")])
        let status = await exchange(path, [["v": 1, "id": "k2", "op": "ai.status"]])
        everything += (answered + status).compactMap { try? JSONSerialization.data(withJSONObject: $0) }
            .map { String(decoding: $0, as: UTF8.self) }.joined()
        let who = (answered.last?["value"] as? [String: Any])?["engine"] as? [String: Any]
        check("an answer over an API says who gave it, with the provider's name",
              answered.last?["ok"] as? Bool == true && who?["provider"] as? String == connection.provider.title && who?["isCloud"] as? Bool == true)
        server.stop()

        let refused = apiEngine(RecordedTransport([.init(fixture("anthropic-401.json"), status: 401)]))
        let (server2, _, path2) = try serve(refused, name: "key2", provider: true)
        let failed = await exchange(path2, [ask("k3")])
        everything += failed.compactMap { try? JSONSerialization.data(withJSONObject: $0) }
            .map { String(decoding: $0, as: UTF8.self) }.joined()
        check("a refused key is ai-failed, bad-key", failed.last?["code"] as? String == "ai-failed" && failed.last?["reason"] as? String == "bad-key")
        server2.stop()

        let folder = FileManager.default.temporaryDirectory.appending(path: "bridge-key-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let handler = BridgeHandler(folder: folder, wordsVersion: "9.9.9", readSetting: { _ in nil })
        for op in ["hello", "snapshot"] {
            everything += String(decoding: handler.respond(to: Data(#"{"v":1,"id":"x","op":"\#(op)"}"#.utf8)), as: UTF8.self)
        }
        check("the key is in no frame that went out", !everything.contains("SECRET-4242") && !everything.contains(secret) && !everything.isEmpty)
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: the socket file")
    let longPath = "/tmp/" + String(repeating: "x", count: 120) + ".sock"
    let tooLong = BridgeSocketServer(path: longPath) { _, _ in }
    var threw = false
    do { try tooLong.start() } catch BridgeSocketError.pathTooLong { threw = true } catch {}
    check("a path over 103 bytes is refused", threw)
    check("and leaves no file", !FileManager.default.fileExists(atPath: longPath))

    let stale = "/tmp/wb-\(getpid())-stale.sock"
    FileManager.default.createFile(atPath: stale, contents: Data("old".utf8))
    let revived = BridgeSocketServer(path: stale) { _, _ in }
    var started = false
    do { try revived.start(); started = true } catch {}
    check("a file left behind does not stop the server", started)
    let fd = BridgeSocket.connect(to: stale)
    check("and it can be connected to", fd != nil)
    if let fd { close(fd) }

    var second = false
    let rival = BridgeSocketServer(path: stale) { _, _ in }
    do { try rival.start() } catch BridgeSocketError.alreadyListening { second = true } catch {}
    check("a second server on a socket that is alive is refused", second)
    let stillThere = BridgeSocket.connect(to: stale)
    check("and the first goes on listening, its file untouched", stillThere != nil)
    if let stillThere { close(stillThere) }
    revived.stop()

    var mode: mode_t = 0
    let permissions = BridgeSocketServer(path: "/tmp/wb-\(getpid())-mode.sock") { _, _ in }
    if (try? permissions.start()) != nil {
        var info = stat()
        if stat(permissions.path, &info) == 0 { mode = info.st_mode & 0o777 }
        permissions.stop()
    }
    check("the socket is for its owner only (0600)", mode == 0o600)

    section("Bridge: waking Words")
    var clock = Date(timeIntervalSince1970: 1000)
    var launches = 0
    var attempts = 0
    let ready = BridgeWake(connect: { _ in 7 }, launch: { launches += 1 }, pause: { clock += $0 }, now: { clock })
    check("somebody listening: no launch", launches == 0 && ready.connectOrLaunch(path: "x") == .success(.init(fd: 7, launched: false, connectMs: 0)))
    let late = BridgeWake(
        connect: { _ in attempts += 1; return attempts >= 4 ? 9 : nil },
        launch: { launches += 1 }, pause: { clock += $0 }, now: { clock })
    if case .success(let outcome) = late.connectOrLaunch(path: "x") {
        check("Words appears on the third try after the launch: one launch, launched", launches == 1 && outcome.launched && outcome.fd == 9)
    } else {
        check("late Words is found", false)
    }
    launches = 0
    let never = BridgeWake(connect: { _ in nil }, launch: { launches += 1 }, pause: { clock += $0 }, now: { clock })
    check("Words that never listens: timeout, after one launch", never.connectOrLaunch(path: "x") == .failure(.timeout) && launches == 1)
    launches = 0
    let far = BridgeWake(connect: { _ in nil }, launch: { launches += 1 }, pause: { clock += $0 }, now: { clock })
    check("a path that cannot be a socket: no launch at all", far.connectOrLaunch(path: longPath) == .failure(.pathTooLong) && launches == 0)
    struct NoApp: Error {}
    let broken = BridgeWake(connect: { _ in nil }, launch: { throw NoApp() }, pause: { clock += $0 }, now: { clock })
    if case .failure(.launch) = broken.connectOrLaunch(path: "x") {
        check("a launch that fails is reported", true)
    } else {
        check("a launch that fails is reported", false)
    }
}

// MARK: - Reading without writing

func checkBridgePeek() throws {
    section("Bridge: reading the library and the memory leaves them alone")
    let folder = FileManager.default.temporaryDirectory.appending(path: "bridge-peek-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "Library.json")
    func names() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    check("no library: nothing", FileLibraryPersistence(fileURL: file).peek() == nil)
    check("and no file made", names().isEmpty)
    check("no memory: nothing", MemoryStore.peek(root: folder) == nil)
    check("and no file made", names().isEmpty)

    let junk = Data("{ nope".utf8)
    try junk.write(to: file)
    check("a library that cannot be read: nothing", FileLibraryPersistence(fileURL: file).peek() == nil)
    check("it stays where it is, nothing set aside", (try? Data(contentsOf: file)) == junk && names() == ["Library.json"])

    let wordy = folder.appending(path: LibraryLocation.wordyFolder, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: wordy, withIntermediateDirectories: true)
    let memoryFile = wordy.appending(path: LibraryLocation.memoryFilename)
    try junk.write(to: memoryFile)
    check("a memory that cannot be read: nothing", MemoryStore.peek(root: folder) == nil)
    check("it stays too", (try? Data(contentsOf: memoryFile)) == junk && ((try? FileManager.default.contentsOfDirectory(atPath: wordy.path)) ?? []) == [LibraryLocation.memoryFilename])

    var library = Library()
    let profile = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    library.profiles = [profile]
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(library).write(to: file)
    check("a good library is read", FileLibraryPersistence(fileURL: file).peek()?.profiles.first?.id == profile.id)
    let good = WordyMemory(isOn: true, facts: [MemoryFact(text: "Likes short answers", profileID: nil, source: .learner, chatID: nil)])
    let memoryEncoder = JSONEncoder()
    memoryEncoder.dateEncodingStrategy = .iso8601
    try memoryEncoder.encode(good).write(to: memoryFile)
    check("a good memory is read", MemoryStore.peek(root: folder)?.facts.first?.text == "Likes short answers")
}

// MARK: - The broker

@MainActor
func checkBridgeRelay() async {
    section("Bridge: the broker passes ai requests on and wakes Words only for ask")
    let one = "/tmp/wb-\(getpid())-relay.sock"
    do {
        let engine = FakeAIEngine()
        let responder = BridgeAIResponder(engine: { engine }, chatInstructions: { _, _ in "C" })
        let server = BridgeSocketServer(path: one) { body, reply in
            Task { @MainActor in responder.handle(body, reply: reply) }
        }
        let launches = Counter()
        let log = FrameLog()
        let wake = BridgeWake(
            connect: { BridgeSocket.connect(to: $0) },
            launch: { launches.add(); try server.start() },
            pause: { Thread.sleep(forTimeInterval: $0) },
            now: { Date() }, budget: 5, interval: 0.01)
        let relay = BridgeRelay(
            socketPath: one, wake: wake,
            handle: { _ in Data(#"{"v":1,"id":"h1","ok":true,"value":{"hello":true}}"#.utf8) },
            output: { log.add($0) })
        func send(_ object: [String: Any]) {
            relay.receive((try? JSONSerialization.data(withJSONObject: object)) ?? Data())
        }

        send(["v": 1, "id": "s1", "op": "ai.status"])
        send(["v": 1, "id": "c1", "op": "ai.cancel", "target": "nobody"])
        let quiet1 = await log.waitForFinal("s1")
        let quiet2 = await log.waitForFinal("c1")
        check("status with no Words: running false", quiet1 && ((log.final("s1")?["value"] as? [String: Any])?["running"] as? Bool) == false)
        check("cancel with no Words: ok", quiet2 && log.final("c1")?["ok"] as? Bool == true)
        check("neither started Words", launches.value == 0)

        engine.scripts = [FakeScript(chunks: ["A", "AB"])]
        send(ask("r1"))
        let asked = await log.waitForFinal("r1")
        let r1 = log.frames("r1")
        check("an ask starts Words once", launches.value == 1)
        check("the pieces come in order, then the answer, as Words wrote them",
              asked && r1.compactMap { $0["chunk"] as? String } == ["A", "B"] && r1.last?["ok"] as? Bool == true)

        send(["v": 1, "id": "s2", "op": "ai.status"])
        _ = await log.waitForFinal("s2")
        check("with Words up, status is Words's own answer", ((log.final("s2")?["value"] as? [String: Any])?["running"] as? Bool) == true)
        send(["v": 1, "id": "v1", "op": "hello"])
        check("the commands of version 1 are the handler's", log.final("v1")?["id"] as? String == nil && log.final("h1") != nil)

        // The browser is read while a stream is coming back.
        engine.scripts = [FakeScript(chunks: ["A"], hangsAfterChunks: true)]
        send(ask("r2"))
        _ = await log.waitForChunk("r2")
        send(["v": 1, "id": "c2", "op": "ai.cancel", "target": "r2"])
        let cancelled = await log.waitForFinal("r2")
        check("a cancel gets through in the middle of a stream", cancelled && log.final("r2")?["code"] as? String == "cancelled")
        check("and is answered", await log.waitForFinal("c2") && log.final("c2")?["ok"] as? Bool == true)

        // Words goes away in the middle of an answer.
        engine.scripts = [FakeScript(chunks: ["A"], hangsAfterChunks: true)]
        send(ask("r3"))
        _ = await log.waitForChunk("r3")
        server.stop()
        let lost = await log.waitForFinal("r3")
        check("an answer cut off by Words ending is ai-failed, interrupted",
              lost && log.final("r3")?["code"] as? String == "ai-failed" && log.final("r3")?["reason"] as? String == "interrupted")
        responder.handle(Data(#"{"v":1,"id":"cx","op":"ai.cancel","target":"r3"}"#.utf8), reply: BridgeReply { _ in })
        await waitUntil { responder.busy == 0 }

        engine.scripts = [FakeScript(chunks: ["Back."])]
        send(ask("r4"))
        let again = await log.waitForFinal("r4")
        check("the next ask starts Words again", again && launches.value == 2 && log.final("r4")?["ok"] as? Bool == true)
        relay.close()
        server.stop()
    }

    section("Bridge: Words that does not come")
    do {
        let never = Counter()
        let log = FrameLog()
        let wake = BridgeWake(
            connect: { BridgeSocket.connect(to: $0) }, launch: { never.add() },
            pause: { Thread.sleep(forTimeInterval: $0) }, now: { Date() }, budget: 0.3, interval: 0.01)
        let relay = BridgeRelay(socketPath: "/tmp/wb-\(getpid())-nobody.sock", wake: wake, handle: { _ in Data() }, output: { log.add($0) })
        relay.receive((try? JSONSerialization.data(withJSONObject: ask("n1"))) ?? Data())
        check("an ask when Words never listens: no-words", await log.waitForFinal("n1") && log.final("n1")?["code"] as? String == "no-words")
        check("after one try to start it", never.value == 1)

        let far = "/tmp/" + String(repeating: "y", count: 120) + ".sock"
        let launched = Counter()
        let farWake = BridgeWake(
            connect: { BridgeSocket.connect(to: $0) }, launch: { launched.add() },
            pause: { Thread.sleep(forTimeInterval: $0) }, now: { Date() }, budget: 0.3, interval: 0.01)
        let farRelay = BridgeRelay(socketPath: far, wake: farWake, handle: { _ in Data() }, output: { log.add($0) })
        farRelay.receive((try? JSONSerialization.data(withJSONObject: ask("n2"))) ?? Data())
        check("a data folder whose socket path is too long: no-words without a try",
              await log.waitForFinal("n2") && log.final("n2")?["code"] as? String == "no-words" && launched.value == 0)
    }

    section("Bridge: the broker leaves the library alone")
    do {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bridge-relay-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var library = Library()
        let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
        library.profiles = [english]
        library.entries = [Entry(profileID: english.id, term: "ajar", meaning: "приоткрытый")]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let libraryFile = folder.appending(path: "Library.json")
        try? encoder.encode(library).write(to: libraryFile)
        let wordy = folder.appending(path: LibraryLocation.wordyFolder, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: wordy, withIntermediateDirectories: true)
        let memory = WordyMemory(isOn: true, facts: [MemoryFact(text: "Prefers examples from films", profileID: nil, source: .learner, chatID: nil)])
        try? encoder.encode(memory).write(to: wordy.appending(path: LibraryLocation.memoryFilename))

        let bytes = try? Data(contentsOf: libraryFile)
        let modified = (try? libraryFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let memoryBytes = try? Data(contentsOf: wordy.appending(path: LibraryLocation.memoryFilename))

        let engine = FakeAIEngine()
        engine.scripts = [FakeScript(chunks: ["Fine."])]
        let path = "/tmp/wb-\(getpid())-nowrite.sock"
        let responder = BridgeAIResponder(engine: { engine }, chatInstructions: { request, _ in
            BridgeChat.instructions(
                for: request, library: FileLibraryPersistence(fileURL: libraryFile).peek(),
                memory: MemoryStore.peek(root: folder),
                window: ChatContext.window(for: .apple, memoryBytes: 16_000_000_000), now: Date())
        })
        let server = BridgeSocketServer(path: path) { body, reply in
            Task { @MainActor in responder.handle(body, reply: reply) }
        }
        try? server.start()
        let log = FrameLog()
        let wake = BridgeWake(
            connect: { BridgeSocket.connect(to: $0) }, launch: {},
            pause: { Thread.sleep(forTimeInterval: $0) }, now: { Date() }, budget: 2, interval: 0.01)
        let handler = BridgeHandler(folder: folder, wordsVersion: "9.9.9", readSetting: { _ in nil })
        let relay = BridgeRelay(socketPath: path, wake: wake, handle: { handler.respond(to: $0) }, output: { log.add($0) })
        func send(_ json: String) { relay.receive(Data(json.utf8)) }

        let packURL = folder.appending(path: "pack.wordspack")
        if let writer = try? ZipWriter(creating: packURL) {
            try? writer.add("words.json", data: Data(#"{"format":1}"#.utf8))
            try? writer.finish()
        }
        let pack = ((try? Data(contentsOf: packURL)) ?? Data()).base64EncodedString()
        try? FileManager.default.removeItem(at: packURL)

        send(#"{"v":1,"id":"a1","op":"hello"}"#)
        send(#"{"v":1,"id":"a2","op":"snapshot"}"#)
        send(#"{"v":1,"id":"a3","op":"push","name":"x","pack":"\#(pack)"}"#)
        send(#"{"v":1,"id":"a4","op":"remove","items":[{"learningCode":"en","nativeCode":"ru","deck":"Show","term":"ajar"}]}"#)
        let chat = #"{"learningCode":"en","nativeCode":"ru","turns":[]}"#
        send(#"{"v":1,"id":"a5","op":"ai.ask","task":"chat","text":"hi","chat":\#(chat)}"#)
        var all = true
        for id in ["a1", "a2", "a3", "a4", "a5"] {
            let finished = await log.waitForFinal(id)
            if !finished || log.final(id)?["ok"] as? Bool != true { all = false }
        }
        check("hello, snapshot, push, remove and a chat all went through", all)
        check("the chat was answered with the memory read from the file",
              engine.sessions.first?.instructions.contains("Prefers examples from films") == true)

        let after = try? Data(contentsOf: libraryFile)
        let modifiedAfter = (try? libraryFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        check("Library.json is the same bytes and the same time", after == bytes && modifiedAfter == modified)
        check("Memory.json is the same bytes", (try? Data(contentsOf: wordy.appending(path: LibraryLocation.memoryFilename))) == memoryBytes)
        let top = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        check("the only thing the broker added is Inbox", top == ["Library.json", "Wordy", "Inbox"])
        relay.close()
        server.stop()
    }
}

// MARK: - A batch of subtitles (stage 23b)

@MainActor
func checkBridgeBatch() async {
    let schema: [String: Any] = ["type": "object", "properties": ["items": ["type": "array"]], "required": ["items"]]

    section("Bridge: the schema is a hint at the end of the text")
    let lead = BridgeAIResponder.schemaLead
    check("no schema: the text as it was", BridgeAIResponder.prompt(text: "T", schema: nil) == "T")
    let hinted = BridgeAIResponder.prompt(text: "T", schema: ["type": "object", "required": ["items"]])
    check("a schema is added after a blank line, keys sorted",
          hinted.hasPrefix("T\n\n" + lead + "\n") && hinted.hasSuffix(#"{"required":["items"],"type":"object"}"#))

    do {
        let engine = FakeAIEngine()
        let (server, _, path) = try serve(engine, name: "batch")
        let first = await exchange(path, [ask("b1", "Translate:\n#1\nHi", system: "SYS", task: "translate", extra: ["schema": schema, "maxTokens": 8000])])
        let sent = engine.prompts.first?.text ?? ""
        check("the model gets the text and the schema, the system untouched",
              first.last?["ok"] as? Bool == true && sent.hasPrefix("Translate:\n#1\nHi\n\n") && sent.contains(lead) && sent.contains("\"items\"")
                  && engine.sessions.first?.instructions == "SYS")

        _ = await exchange(path, [ask("b2", "plain", task: "translate")])
        check("without a schema the text goes as it is", engine.prompts.last?.text == "plain")

        let chat: [String: Any] = ["chatID": UUID().uuidString, "learningCode": "en", "nativeCode": "ru", "turns": []]
        _ = await exchange(path, [ask("b3", "hello", task: "chat", extra: ["schema": schema, "chat": chat])])
        check("a chat leaves the schema out", engine.prompts.last?.text == "hello")

        let before = engine.sessions.count
        let bad = await exchange(path, [ask("b4", task: "translate", extra: ["schema": "json please"])])
        check("a schema that is no object: bad-request, no model asked",
              bad.last?["ok"] as? Bool == false && bad.last?["code"] as? String == "bad-request" && engine.sessions.count == before)

        // The limit on the answer depends on the task.
        let counted = engine.sessions.count
        _ = await exchange(path, [ask("t1", task: "translate", extra: ["maxTokens": 12_000])])
        _ = await exchange(path, [ask("t2", task: "translate", extra: ["maxTokens": 100_000])])
        _ = await exchange(path, [ask("t3", task: "prepare", extra: ["maxTokens": 100_000])])
        _ = await exchange(path, [ask("t4", task: "explain", extra: ["maxTokens": 12_000])])
        var noLimit = ask("t5", task: "translate")
        noLimit["maxTokens"] = nil
        _ = await exchange(path, [noLimit])
        let limits = engine.sessions.dropFirst(counted).flatMap(\.options).map(\.maximumTokens)
        check("maxTokens: 12 000 and 16 384 for translate, 16 384 for prepare, 4096 for explain, 1024 by default",
              limits == [12_000, 16_384, 16_384, 4096, 1024])
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: a long batch arrives whole")
    do {
        var json = #"{"items":["#
        json += (1 ... 50).map { #"{"id":"\#($0)","ru":"Строка \#($0)","idioms":[]}"# }.joined(separator: ",")
        json += "]}"
        let characters = Array(json)
        let snapshots = (1 ... 60).map { String(characters.prefix(characters.count * $0 / 60)) }
        let engine = FakeAIEngine()
        engine.scripts = [FakeScript(chunks: snapshots)]
        let (server, _, path) = try serve(engine, name: "long")
        let frames = await exchange(path, [ask("l1", task: "translate", extra: ["schema": schema])])
        let joined = frames.compactMap { $0["chunk"] as? String }.joined()
        let text = (frames.last?["value"] as? [String: Any])?["text"] as? String ?? ""
        let items = ((try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any])?["items"] as? [Any]
        check("the pieces make the whole answer", joined == text && text == json)
        check("the answer is JSON with fifty items", items?.count == 50)
        let biggest = frames.compactMap { try? JSONSerialization.data(withJSONObject: $0) }.map(\.count).max() ?? 0
        check("no frame is over the limit", biggest > 0 && biggest <= BridgeFrame.maxReply)
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }

    section("Bridge: the key stays home in a translation too")
    do {
        let secret = "sk-test-SECRET-5252"
        let connection = APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "claude-test")
        let keys = MemoryKeyStore()
        try? keys.setKey(secret, for: connection.keyAccount)
        let engine = APIEngine(connection: connection, keys: keys, transport: RecordedTransport([.init(fixture("anthropic-text.sse"))]))
        let (server, _, path) = try serve(engine, name: "bkey", provider: true)
        let frames = await exchange(path, [ask("k1", task: "translate", extra: ["schema": schema])])
        let all = frames.compactMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) }.joined()
        check("answered, and the key is in no frame", frames.last?["ok"] as? Bool == true && !all.contains("SECRET-5252") && !all.isEmpty)
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }
}


// MARK: - A chat from the browser is kept

@MainActor
func checkBridgeChatRecord() async {
    section("Bridge: keeping a chat from the browser")
    let profile = UUID()
    let chatID = UUID()
    let engine = ChatModel(choice: "apple", name: "Apple Intelligence")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let later = now.addingTimeInterval(60)
    let first = BridgeChat.Request(
        chatID: chatID, turns: [AIHistoryEntry(role: .user, text: "hi"), AIHistoryEntry(role: .assistant, text: "hello")],
        learningCode: "en", nativeCode: "ru")

    let one = BridgeChat.record(existing: nil, request: first, question: "What is kudos?", answer: "Praise.", profileID: profile, engine: engine, now: now)
    check("a first ask makes a chat of Words EX with the id the browser gave",
          one?.id == chatID && one?.origin == .wordsEX && one?.profileID == profile
              && one?.learningCode == "en" && one?.nativeCode == "ru" && one?.model == engine)
    check("it holds the turns the browser had, then the question and the answer",
          one?.messages.map(\.text) == ["hi", "hello", "What is kudos?", "Praise."]
              && one?.messages.map(\.role) == [.learner, .wordy, .learner, .wordy])
    check("the answer names the engine, the question does not",
          one?.messages.last?.model == "Apple Intelligence" && one?.messages.first?.model == nil)
    check("the source is called Words EX", ChatOrigin.wordsEX.title == "Words EX")

    let second = BridgeChat.Request(chatID: chatID, turns: first.turns + [AIHistoryEntry(role: .user, text: "What is kudos?"), AIHistoryEntry(role: .assistant, text: "Praise.")],
                                    learningCode: "en", nativeCode: "ru")
    let two = BridgeChat.record(existing: one, request: second, question: "And kudo?", answer: "Rare.", profileID: profile,
                                engine: ChatModel(choice: "api", name: "Claude"), now: later)
    check("the next ask adds two messages and not the turns again",
          two?.messages.map(\.text) == ["hi", "hello", "What is kudos?", "Praise.", "And kudo?", "Rare."])
    check("and the chat moves on in time and engine", two?.updatedAt == later && two?.createdAt == now && two?.model?.name == "Claude")

    var noID = first
    noID.chatID = nil
    check("no chat id: nothing is kept", BridgeChat.record(existing: nil, request: noID, question: "q", answer: "a", profileID: profile, engine: engine, now: now) == nil)
    check("no profile: nothing is kept", BridgeChat.record(existing: nil, request: first, question: "q", answer: "a", profileID: nil, engine: engine, now: now) == nil)
    check("no answer: nothing is kept", BridgeChat.record(existing: nil, request: first, question: "q", answer: "", profileID: profile, engine: engine, now: now) == nil)
    let foreign = Chat(id: chatID, origin: .free, profileID: profile)
    check("a chat of another source with that id is left alone", BridgeChat.record(existing: foreign, request: first, question: "q", answer: "a", profileID: profile, engine: engine, now: now) == nil)

    // On disk.
    let root = FileManager.default.temporaryDirectory.appending(path: "bridge-chats-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ChatStore(root: root)
    var library = Library()
    let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    library.profiles = [english]

    guard case .missing = await store.lookup(id: chatID) else { return check("lookup: a chat that is not there is missing", false) }
    check("lookup: a chat that is not there is missing", true)

    let kept = await store.recordBridgeAnswer(first, question: "What is kudos?", answer: "Praise.", engine: engine, library: library, now: now)
    check("the first ask is kept for the profile of its language pair", kept?.profileID == english.id && store.outsideSaves == 1)
    let kept2 = await store.recordBridgeAnswer(second, question: "And kudo?", answer: "Rare.", engine: engine, library: library, now: later)
    check("the second ask goes into the same chat", kept2?.messages.count == 6 && store.outsideSaves == 2)
    await store.flush()
    let shelf = await store.loadAll()
    check("one chat of Words EX with six messages is on disk",
          shelf.chats.count == 1 && shelf.chats[0].origin == .wordsEX && shelf.chats[0].messages.count == 6 && shelf.unreadable.isEmpty)
    if case .found(let found) = await store.lookup(id: chatID) { check("lookup finds it", found.id == chatID) } else { check("lookup finds it", false) }

    // A file that cannot be read is not touched.
    let broken = UUID()
    let brokenURL = ChatStore.url(for: broken, root: root)
    try! Data("{ nope".utf8).write(to: brokenURL)
    var again = first
    again.chatID = broken
    let nothing = await store.recordBridgeAnswer(again, question: "q", answer: "a", engine: engine, library: library, now: now)
    check("an unreadable file under the id is left as it was",
          nothing == nil && (try? Data(contentsOf: brokenURL)) == Data("{ nope".utf8))
    if case .unreadable = await store.lookup(id: broken) { check("lookup says unreadable", true) } else { check("lookup says unreadable", false) }

    // A chat of the learner's with that id is not taken over.
    let own = Chat(origin: .free, profileID: english.id, learningCode: "en", nativeCode: "ru",
                   messages: [ChatMessage(role: .learner, text: "mine")])
    store.save(own)
    await store.flush()
    let ownBytes = try? Data(contentsOf: ChatStore.url(for: own.id, root: root))
    var ownRequest = first
    ownRequest.chatID = own.id
    let taken = await store.recordBridgeAnswer(ownRequest, question: "q", answer: "a", engine: engine, library: library, now: now)
    check("a chat of another source is left alone", taken == nil && (try? Data(contentsOf: ChatStore.url(for: own.id, root: root))) == ownBytes)

    // No profile for the pair: nothing is written.
    let bare = FileManager.default.temporaryDirectory.appending(path: "bridge-chats-bare-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: bare) }
    let bareStore = ChatStore(root: bare)
    var french = first
    french.learningCode = "fr"
    let none = await bareStore.recordBridgeAnswer(french, question: "q", answer: "a", engine: engine, library: library, now: now)
    await bareStore.flush()
    check("a language pair with no profile keeps nothing, and makes no folder",
          none == nil && !FileManager.default.fileExists(atPath: ChatStore.folder(root: bare).path))

    // The responder calls it after the answer, and only then.
    section("Bridge: when the responder hands a chat over")
    do {
        let fake = FakeAIEngine("e", name: "Fake")
        fake.scripts = [FakeScript(chunks: ["Hel", "Hello"]), FakeScript(chunks: ["Par"], failure: .rateLimited), FakeScript(chunks: ["Fine"])]
        let spy = ChatSpy()
        let (server, _, path) = try serve(fake, name: "kept", spy: spy)
        let chat: [String: Any] = ["chatID": chatID.uuidString, "learningCode": "en", "nativeCode": "ru", "turns": []]
        _ = await exchange(path, [ask("k1", "Scene and question", task: "chat", extra: ["chat": chat])])
        _ = await exchange(path, [ask("k2", "Again", task: "chat", extra: ["chat": chat])])
        _ = await exchange(path, [ask("k3", "Just explain", task: "explain")])
        check("a chat answered is handed over once, with the whole text and the question as sent",
              spy.kept.count == 1 && spy.kept[0].question == "Scene and question" && spy.kept[0].answer == "Hello" && spy.kept[0].engine == "Fake")
        server.stop()
    } catch {
        check("serve: \(error)", false)
    }
}
