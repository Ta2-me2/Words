import Foundation

/// The API engine over recorded answers: the conversation, the failures, the
/// check of a connection, and where the key lives.

private let opts = AIOptions(temperature: 0.3, maximumTokens: 100)
private let answer = "Das Haus ist groß. Привет ✓"

private struct Service {
    let name: String
    let connection: APIConnection
    var key: String { "sk-\(name)" }
}

private let services = [
    Service(name: "openai", connection: APIConnection(provider: .openAICompatible, address: "https://api.openai.com/v1", model: "gpt-4o")),
    Service(name: "anthropic", connection: APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "claude-sonnet-4-5")),
    Service(name: "gemini", connection: APIConnection(provider: .gemini, address: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-2.5-flash")),
]

private func session(
    _ connection: APIConnection?, _ transport: RecordedTransport,
    tools: [AITool] = [], key: String? = "sk-test"
) -> APISession {
    let keys = MemoryKeyStore()
    if let connection, let key { try? keys.setKey(key, for: connection.keyAccount) }
    let engine = APIEngine(connection: connection, keys: keys, transport: transport)
    return engine.makeSession(instructions: "Be brief.", tools: tools) as! APISession
}

private func failure(of session: APISession, _ prompt: AIPrompt = AIPrompt(text: "?")) async -> AIFailure? {
    do { _ = try await session.respond(prompt, options: opts); return nil } catch { return error as? AIFailure }
}

func checkAPISession() async {
    section("An answer over the API")

    for service in services {
        for chunk in [64, 1] {
            let transport = RecordedTransport([.init(fixture("\(service.name)-text.sse"), chunk: chunk)])
            let s = session(service.connection, transport, key: service.key)
            var seen: [String] = []
            do { for try await text in s.stream(AIPrompt(text: "Haus?"), options: opts) { seen.append(text) } } catch {}
            check("\(service.name): grows to the whole answer, in pieces of \(chunk)",
                  seen.last == answer && seen.count > 1
                  && zip(seen, seen.dropFirst()).allSatisfy { $1.hasPrefix($0) })
        }

        let log = CallLog()
        let transport = RecordedTransport([.init(fixture("\(service.name)-tools.sse")), .init(fixture("\(service.name)-text.sse"))])
        let s = session(service.connection, transport, tools: [searchTool(log)], key: service.key)
        let text = try? await s.respond(AIPrompt(text: "Water?"), options: opts)
        check("\(service.name): the tool is called once, with its arguments", log.calls == [["keyword": "water"]])
        check("\(service.name): two requests, the second carries the result",
              transport.requests.count == 2 && String(decoding: transport.requests[1].httpBody ?? Data(), as: UTF8.self).contains("Wasser, Meer"))
        check("\(service.name): the history is question, call, result, answer", s.history.count == 4)
        let expected = service.name == "anthropic" ? "Let me look.\n\n\(answer)" : answer
        check("\(service.name): the answer after the tool", text == expected)
        if service.name == "gemini" {
            check("gemini: the signature goes back", String(decoding: transport.requests[1].httpBody ?? Data(), as: UTF8.self).contains("c2lnLTE="))
        }
    }

    let log = CallLog()
    let endless = RecordedTransport([.init(fixture("openai-tools.sse"))])
    let looping = session(services[0].connection, endless, tools: [searchTool(log)])
    var loopFailure: (any Error)?
    do { _ = try await looping.respond(AIPrompt(text: "?"), options: opts) } catch { loopFailure = error }
    check("a model that never stops asking is stopped after the limit",
          endless.requests.count == APISession.maximumRounds && loopFailure == nil)
    if case .assistant(_, let calls)? = looping.history.last(where: { if case .assistant = $0 { true } else { false } }) {
        check("…and the history does not end in an unanswered call", calls.isEmpty)
    } else {
        check("…and the history does not end in an unanswered call", false)
    }

    let bare = RecordedTransport([.init(fixture("openai-tools.sse"))])
    let noTools = session(services[0].connection, bare)
    _ = try? await noTools.respond(AIPrompt(text: "?"), options: opts)
    check("with no tools given, none is called and nothing more is asked", bare.requests.count == 1)
}

func checkAPIFailuresReachCaller() async {
    section("Every failure reaches the caller by kind")

    func kind(_ reply: RecordedTransport.Reply, _ service: Service = services[0]) async -> (AIFailure?, Int) {
        let s = session(service.connection, RecordedTransport([reply]), key: service.key)
        let result = await failure(of: s)
        return (result, s.history.count)
    }

    let cases: [(String, RecordedTransport.Reply, AIFailure)] = [
        ("401", .init(fixture("openai-401.json"), status: 401), .badKey),
        ("429", .init(fixture("openai-429.json"), status: 429), .rateLimited),
        ("502", .init(fixture("openai-502.html"), status: 502), .serverError),
        ("a broken connection", .init(fixture("openai-text.sse"), chunk: 8, failAfter: 2), .noNetwork),
        ("no connection at all", .init(Data(), sendError: URLError(.notConnectedToInternet)), .noNetwork),
        ("a time-out", .init(Data(), sendError: URLError(.timedOut)), .timeout),
    ]
    for (label, reply, expected) in cases {
        let (got, historyCount) = await kind(reply)
        check("\(label) is \(expected), and the question is not kept", got == expected && historyCount == 0)
    }
    for service in services {
        let (got, historyCount) = await kind(.init(fixture("\(service.name)-cut.sse")), service)
        check("\(service.name): a stream cut short is interrupted", got == .interrupted && historyCount == 0)
    }
    let (gemini503, _) = await kind(.init(fixture("gemini-503.json"), status: 503), services[2])
    check("gemini: 503 is the service's trouble", gemini503 == .serverError)

    section("Stopping reaches the network")

    let transport = RecordedTransport([.init(fixture("openai-cut.sse"), hangs: true)])
    let s = session(services[0].connection, transport)
    var firstText = ""
    let reading = Task { @MainActor in
        do { for try await text in s.stream(AIPrompt(text: "?"), options: opts) { firstText = text } } catch {}
    }
    await waitUntil { !firstText.isEmpty }
    reading.cancel()
    await waitUntil { transport.wasCancelled }
    check("cancelling the reader cancels the request", transport.wasCancelled && !firstText.isEmpty)
    await waitUntil { s.history.isEmpty }
    check("and the question is not kept", s.history.isEmpty)
}

func checkAPIEngine() async {
    section("The API engine")

    let keys = MemoryKeyStore(["anthropic@api.anthropic.com": "sk-ant"])
    func engine(_ connection: APIConnection?) -> APIEngine {
        APIEngine(connection: connection, keys: keys, transport: RecordedTransport([.init(Data())]))
    }
    let anthropic = APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "claude-sonnet-4-5")
    var noModel = anthropic
    noModel.model = ""
    let ollama = APIConnection(provider: .openAICompatible, address: "http://localhost:11434/v1", model: "llama3.2")
    let groq = APIConnection(provider: .openAICompatible, address: "https://api.groq.com/openai/v1", model: "llama")

    check("no connection is not set up", engine(nil).readiness == .needsSetup("API"))
    check("no model is not set up", engine(noModel).readiness == .needsSetup("Anthropic"))
    check("no key is not set up", engine(groq).readiness == .needsSetup("OpenAI-compatible"))
    check("a key makes it ready", engine(anthropic).readiness == .ready)
    check("a server on this Mac needs no key", engine(ollama).readiness == .ready)

    check("Ollama is on this Mac", !engine(ollama).isCloud && engine(ollama).place == "on this Mac")
    check("Groq is named by its host", engine(groq).isCloud && engine(groq).place == "api.groq.com")
    check("Anthropic is named", engine(anthropic).place == "Anthropic" && engine(anthropic).name == "claude-sonnet-4-5")
    check("with nothing set up the cloud is assumed", engine(nil).isCloud)

    section("A picture goes only to a model that can see")

    let png = APIProbe.pixel
    func hasPicture(_ connection: APIConnection) async -> Bool {
        let transport = RecordedTransport([.init(fixture("openai-text.sse"))])
        let keys = MemoryKeyStore()
        try? keys.setKey("k", for: connection.keyAccount)
        let s = APIEngine(connection: connection, keys: keys, transport: transport).makeSession(instructions: "", tools: [])
        _ = try? await s.respond(AIPrompt(text: "?", image: png), options: opts)
        return String(decoding: transport.requests.first?.httpBody ?? Data(), as: UTF8.self).contains("image_url")
    }
    check("one that is not known to see is sent none", await !hasPicture(ollama))
    check("one that sees is sent it", await hasPicture(services[0].connection))

    section("The choice stays after a failure")

    var chosen: [AIEngineChoice] = []
    let failing = RecordedTransport([.init(fixture("openai-401.json"), status: 401)])
    let hub = AIHub(
        choice: .api,
        make: { _ in APIEngine(connection: groq, keys: MemoryKeyStore(["openai@api.groq.com": "bad"]), transport: failing) },
        remember: { chosen.append($0) }
    )
    let got = await failure(of: hub.engine.makeSession(instructions: "", tools: []) as! APISession)
    check("a bad key stays a bad key, on the same engine", got == .badKey && hub.choice == .api && chosen.isEmpty)
}

func checkAPIProbe() async {
    section("Checking a connection")

    let ollama = APIConnection(provider: .openAICompatible, address: "http://localhost:11434/v1", model: "llama3.2")

    let all = RecordedTransport([.init(fixture("openai-text.sse")), .init(fixture("openai-tools.sse")), .init(fixture("openai-text.sse"))])
    let found = await APIProbe.run(connection: ollama, key: nil, transport: all)
    check("a model that calls tools and sees pictures is found so",
          (try? found.get()) == [.toolCalling, .seesPictures])
    check("the third request carries the picture",
          all.requests.count == 3 && String(decoding: all.requests[2].httpBody ?? Data(), as: UTF8.self).contains("image_url"))

    let plain = RecordedTransport([.init(fixture("openai-text.sse")), .init(fixture("openai-text.sse")),
                                   .init(fixture("openai-400-context.json"), status: 400)])
    let textOnly = await APIProbe.run(connection: ollama, key: nil, transport: plain)
    check("a model that does neither is text only", (try? textOnly.get()) == [])

    let refused = RecordedTransport([.init(fixture("openai-401.json"), status: 401)])
    let bad = await APIProbe.run(connection: ollama, key: "x", transport: refused)
    var kind: AIFailure?
    if case .failure(let failure) = bad { kind = failure }
    check("a bad key stops at the first request", kind == .badKey && refused.requests.count == 1)
}

func checkAPIKeyStaysOut() async {
    section("The key is in the key store and nowhere else")

    let secret = "sk-ant-secret-123"
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-checks-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }

    let persistence = FileLibraryPersistence(fileURL: root.appending(path: "Library.json"))
    var library = (try? await persistence.load()) ?? Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(profile)
    library.upsert(Entry(profileID: profile.id, term: "Haus", meaning: "house"))
    try? await persistence.save(library)

    let suite = "words-checks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let keys = MemoryKeyStore()
    let store = APIConnectionStore(defaults: defaults, keys: keys)
    let connection = APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "claude-sonnet-4-5")
    try? store.save(connection, key: secret)

    let transport = RecordedTransport([.init(fixture("anthropic-text.sse"))])
    let engine = APIEngine(connection: store.load(), keys: keys, transport: transport)
    let text = try? await engine.makeSession(instructions: "", tools: []).respond(AIPrompt(text: "?"), options: opts)
    check("the engine answers with the stored connection and key", text == answer && engine.readiness == .ready)

    let inFiles = filesHold(Data(secret.utf8), under: root)
    check("the key is in no file of the data folder", !inFiles)
    check("nor in the settings", !String(describing: defaults.persistentDomain(forName: suite) ?? [:]).contains(secret))
    check("it is in the key store, under provider and host", keys.key(for: "anthropic@api.anthropic.com") == secret)
    let request = transport.requests.first
    check("it travels in a header, not in the address",
          request?.value(forHTTPHeaderField: "x-api-key") == secret
          && request?.url?.absoluteString.contains(secret) == false)

    try? store.save(connection, key: "")
    check("saving an empty key removes it", keys.key(for: "anthropic@api.anthropic.com") == nil)
    defaults.set(Data("not json".utf8), forKey: APIConnectionStore.defaultsKey)
    check("settings that cannot be read are no connection", store.load() == nil)
}

/// Whether any file under `folder` contains `needle`. Synchronous: a directory
/// enumerator cannot be walked from async code.
private func filesHold(_ needle: Data, under folder: URL) -> Bool {
    guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return false }
    for case let url as URL in walker {
        if let data = try? Data(contentsOf: url), data.range(of: needle) != nil { return true }
    }
    return false
}
