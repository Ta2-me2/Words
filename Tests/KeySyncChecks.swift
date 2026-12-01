import Foundation

// The same API keys in Words and in Words EX (BRIDGE.md, «Ключи API»).

private let claude = APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "claude-x")
private let gemini = APIConnection(provider: .gemini, address: APIProvider.gemini.defaultAddress, model: "")
private let groq = APIConnection(provider: .openAICompatible, address: "https://api.groq.com/openai/v1", model: "llama")
private let openAI = APIConnection(provider: .openAICompatible, address: "https://api.openai.com/v1", model: "gpt")

private func item(_ connection: APIConnection, _ key: String?, at: Int64?) -> APIKeyItem {
    APIKeyItem(provider: connection.provider, address: connection.address,
               model: connection.model.isEmpty ? nil : connection.model, key: key, changedAt: at)
}

private func known(_ connection: APIConnection, at: Int64) -> APIKeyKnown {
    APIKeyKnown(provider: connection.provider, address: connection.address, changedAt: at)
}

@MainActor
private final class World {
    let suite = "words-checks-\(UUID().uuidString)"
    let defaults: UserDefaults
    let keys: MemoryKeyStore
    var now: Int64 = 1_000_000

    init(_ stored: [String: String] = [:], at date: Int64 = 500, sharing: Bool = true) {
        defaults = UserDefaults(suiteName: suite)!
        keys = MemoryKeyStore(stored, at: Date(timeIntervalSince1970: Double(date) / 1000))
        defaults.set(sharing, forKey: APIKeyLedger.sharingKey)
    }

    var sync: APIKeySync {
        APIKeySync(defaults: defaults, keys: keys, now: { [self] in Date(timeIntervalSince1970: Double(now) / 1000) })
    }

    var store: APIConnectionStore { APIConnectionStore(defaults: defaults, keys: keys) }
    func close() { defaults.removePersistentDomain(forName: suite) }
}

func checkKeySync() async {
    section("API keys: what comes from the browser")
    do {
        let world = World(sharing: false)
        defer { world.close() }
        let taken = world.sync.take([item(claude, "sk-1", at: 2000), item(groq, "gsk-1", at: 2000)], current: nil)
        check("a new key goes into the Keychain, one per service",
              taken.saved == 2 && world.keys.key(for: "anthropic@api.anthropic.com") == "sk-1" && world.keys.key(for: "openai@api.groq.com") == "gsk-1")
        check("no connection is made of it", world.store.load() == nil && world.defaults.string(forKey: "companion") == nil)
        check("the model is kept as a hint", world.sync.modelHint(for: groq) == "llama")
        check("an older key changes nothing",
              world.sync.take([item(claude, "sk-old", at: 1999)], current: nil) == .init() && world.keys.key(for: claude.keyAccount) == "sk-1")
        check("nor does one of the same moment", world.sync.take([item(claude, "sk-same", at: 2000)], current: nil).saved == 0)
        check("a newer one replaces it",
              world.sync.take([item(claude, "sk-2", at: 2001)], current: nil).accounts == [claude.keyAccount] && world.keys.key(for: claude.keyAccount) == "sk-2")
        check("a key typed nobody knows when replaces nothing",
              world.sync.take([item(claude, "sk-3", at: nil), item(claude, "sk-3", at: 0)], current: nil).saved == 0)
        check("but fills an empty place", world.sync.take([item(gemini, "g-1", at: nil)], current: nil).saved == 1)
        _ = world.sync.take([item(gemini, "g-2", at: 99_000_000)], current: nil)
        check("a time from the future is now", world.sync.ledger.records[gemini.keyAccount]?.changedAt == world.now)
        check("a removal is not taken while keys are not shared",
              world.sync.take([item(claude, nil, at: 3000)], current: nil).saved == 0 && world.keys.key(for: claude.keyAccount) == "sk-2")
        world.defaults.set(true, forKey: APIKeyLedger.sharingKey)
        check("and is while they are",
              world.sync.take([item(claude, nil, at: 3000)], current: nil).saved == 1 && world.keys.key(for: claude.keyAccount) == nil)
        check("a key older than its removal does not come back", world.sync.take([item(claude, "sk-2", at: 2500)], current: nil).saved == 0)
        check("nor one typed nobody knows when", world.sync.take([item(claude, "sk-2", at: nil)], current: nil).saved == 0)
        check("a newer one does", world.sync.take([item(claude, "sk-4", at: 3001)], current: nil).saved == 1)
        check("the ledger holds no key", !String(decoding: world.defaults.data(forKey: APIKeyLedger.defaultsKey) ?? Data(), as: UTF8.self).contains("sk-"))
    }

    section("API keys: what goes to the browser")
    do {
        let world = World(["anthropic@api.anthropic.com": "sk-old", "openai@api.groq.com": "gsk", "openai@unknown.example": "u"], at: 700)
        defer { world.close() }
        let first = world.sync.give(known: [], current: nil)
        check("keys from before the ledger go with the Keychain's date",
              Set(first.map(\.key)) == ["sk-old", "gsk"] && first.allSatisfy { $0.changedAt == 700 })
        check("a key whose address is not known is never read", !world.keys.reads.contains("openai@unknown.example"))
        let reads = world.keys.reads.count
        check("nothing new: nothing goes, and no key is read",
              world.sync.give(known: [known(claude, at: 700), known(groq, at: 700)], current: nil).isEmpty && world.keys.reads.count == reads)
        world.now = 5000
        try? world.store.save(openAI, key: "sk-oa")
        check("another service does not go where the browser's place is taken",
              world.sync.give(known: [known(claude, at: 700), known(groq, at: 700)], current: nil).isEmpty)
        let filled = world.sync.give(known: [known(claude, at: 700)], current: nil)
        check("an empty place gets the last one changed, with its model and address",
              filled.count == 1 && filled[0].key == "sk-oa" && filled[0].model == "gpt" && filled[0].address == "https://api.openai.com/v1")
        check("the browser's newer key is not overwritten", world.sync.give(known: [known(claude, at: 800), known(groq, at: 800)], current: nil).isEmpty)

        let before = world.sync.ledger.records[openAI.keyAccount]?.changedAt ?? 0
        var renamed = openAI
        renamed.model = "gpt-2"
        try? world.store.save(renamed, key: nil)
        check("another model is not a change of the key, but is the new hint",
              world.sync.ledger.records[openAI.keyAccount]?.changedAt == before && world.sync.modelHint(for: openAI) == "gpt-2")
        try? world.store.removeKey(for: claude)
        let gone = world.sync.give(known: [known(claude, at: 700), known(groq, at: 700)], current: nil)
        check("a removal goes to who has the key", gone.count == 1 && gone[0].provider == .anthropic && gone[0].key == nil)
        check("and to nobody else", !world.sync.give(known: [known(groq, at: 700)], current: nil).contains { $0.provider == .anthropic })
        let ledger = world.sync.ledger
        try? world.store.removeKey(for: claude)
        try? world.store.save(claude, key: "")
        check("removing what is not there is no news", world.sync.ledger.records[claude.keyAccount]?.changedAt == ledger.records[claude.keyAccount]?.changedAt)

        let local = World()
        defer { local.close() }
        try? local.store.save(APIConnection(provider: .openAICompatible, address: "http://localhost:1234/v1", model: "m"), key: "x")
        check("a server on this Mac does not fill the browser's place", local.sync.give(known: [], current: nil).isEmpty)

        let off = World(["anthropic@api.anthropic.com": "sk"], sharing: false)
        defer { off.close() }
        check("not shared: nothing goes and no key is read", off.sync.give(known: [], current: nil).isEmpty && off.keys.reads.isEmpty)
    }

    section("Bridge: keys.put and keys.get")
    do {
        let world = World(["anthropic@api.anthropic.com": "sk-KC"], sharing: false)
        defer { world.close() }
        var changes: [Set<String>] = []
        func answer(_ op: String, _ json: String) -> (value: [String: Any]?, code: String?, text: String) {
            let request = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
            switch world.sync.answer(op, request, current: nil, changed: { changes.append($0) }) {
            case .success(let value): return (value, nil, "")
            case .failure(let problem): return (nil, problem.code, problem.message)
            }
        }
        let good = #"{"provider":"openai","address":"https://api.groq.com/openai/v1","key":"gsk-SECRET","changedAt":2000}"#
        check("put says how many were saved", answer("keys.put", #"{"items":[\#(good)]}"#).value?["saved"] as? Int == 1)
        check("and whose key changed", changes == [["openai@api.groq.com"]])
        check("the same again: none, and nothing changed",
              answer("keys.put", #"{"items":[\#(good)]}"#).value?["saved"] as? Int == 0 && changes.count == 1)
        check("get is refused while keys are not shared", answer("keys.get", "{}").code == "keys-off")

        let bad = [
            #"{}"#, #"{"items":[]}"#, #"{"items":["x"]}"#,
            "{\"items\":[\(Array(repeating: good, count: 11).joined(separator: ","))]}",
            #"{"items":[{"provider":"cohere","address":"https://a.b","key":"SECRET"}]}"#,
            #"{"items":[{"provider":"openai","address":"http://api.groq.com","key":"SECRET"}]}"#,
            #"{"items":[{"provider":"openai","address":"ftp://localhost","key":"SECRET"}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","key":""}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","key":" SECRET"}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","key":"SEC\nRET"}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","key":"SECRET","changedAt":"1"}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","key":"SECRET","changedAt":-1}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","key":"SECRET","changedAt":true}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","removed":true}]}"#,
            #"{"items":[{"provider":"openai","address":"https://a.b","removed":true,"key":"SECRET","changedAt":1}]}"#,
            #"{"items":[\#(good),{"provider":"openai","address":"https://a.b"}]}"#,
        ]
        let accounts = world.keys.accounts().keys.sorted()
        let refused = bad.map { answer("keys.put", $0) }
        check("what is not to the letter is bad-request", refused.allSatisfy { $0.code == "bad-request" })
        check("nothing of it is saved", world.keys.accounts().keys.sorted() == accounts)
        check("and no key is quoted back", refused.allSatisfy { !$0.text.contains("SECRET") })
        check("http to this Mac is allowed",
              answer("keys.put", #"{"items":[{"provider":"openai","address":"http://localhost:1234/v1","key":"k","changedAt":1}]}"#).value?["saved"] as? Int == 1)

        world.defaults.set(true, forKey: APIKeyLedger.sharingKey)
        let got = answer("keys.get", #"{"known":[{"provider":"openai","address":"https://api.groq.com/openai/v1","changedAt":1}]}"#).value
        let items = got?["items"] as? [[String: Any]] ?? []
        check("get gives what is newer, with the time of the last change",
              Set(items.compactMap { $0["key"] as? String }) == ["sk-KC", "gsk-SECRET"] && got?["keysChangedAt"] as? Int64 == 2000)
        check("a broken known is bad-request", answer("keys.get", #"{"known":[{"provider":"x"}]}"#).code == "bad-request")

        // hello, as the broker says it
        let folder = FileManager.default.temporaryDirectory.appending(path: "bridge-keys-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(Library()).write(to: folder.appending(path: "Library.json"))
        func hello(_ sharing: Bool) -> (value: [String: Any], text: String) {
            nonisolated(unsafe) let settings: [String: Any] = [
                APIKeyLedger.sharingKey: sharing,
                APIKeyLedger.defaultsKey: world.defaults.data(forKey: APIKeyLedger.defaultsKey) ?? Data(),
            ]
            let data = BridgeHandler(folder: folder, wordsVersion: "1", readSetting: { settings[$0] })
                .respond(to: Data(#"{"v":1,"id":"h","op":"hello"}"#.utf8))
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            return (object?["value"] as? [String: Any] ?? [:], String(decoding: data, as: UTF8.self))
        }
        let shared = hello(true), alone = hello(false)
        check("hello says when a key last changed, while keys are shared",
              shared.value["keysChangedAt"] as? Int == 2000 && (shared.value["features"] as? [String])?.contains("keys-get") == true)
        check("and nothing of it otherwise",
              alone.value["keysChangedAt"] == nil && (alone.value["features"] as? [String])?.contains("keys-get") == false
                  && (alone.value["features"] as? [String])?.contains("keys") == true)
        check("no key is in it", !shared.text.contains("SECRET") && !shared.text.contains("sk-KC"))
    }

    section("Bridge: the broker wakes Words for keys")
    let path = "/tmp/wb-\(getpid())-keys.sock"
    do {
        let world = World()
        defer { world.close() }
        let engine = FakeAIEngine()
        let responder = BridgeAIResponder(engine: { engine }, chatInstructions: { _, _ in "" })
        var started = 0
        responder.onStart = { started += 1 }
        let server = BridgeSocketServer(path: path) { body, reply in
            Task { @MainActor in responder.handle(body, reply: reply) }
        }
        let log = KeyFrames()
        let launched = KeyFrames()
        let wake = BridgeWake(
            connect: { BridgeSocket.connect(to: $0) },
            launch: { launched.add(Data("{}".utf8)); try server.start() },
            pause: { Thread.sleep(forTimeInterval: $0) }, now: { Date() }, budget: 5, interval: 0.01)
        let relay = BridgeRelay(socketPath: path, wake: wake, handle: { _ in Data("{}".utf8) }, output: { log.add($0) })
        func send(_ json: String) { relay.receive(Data(json.utf8)) }

        send(#"{"v":1,"id":"k0","op":"keys.get"}"#)
        let unknown = await log.final("k0")
        check("a Words that knows nothing of keys says bad-request", unknown?["code"] as? String == "bad-request" && launched.count == 1)
        responder.onKeys = { op, request in world.sync.answer(op, request, current: nil, changed: { _ in }) }
        send(#"{"v":1,"id":"k1","op":"keys.put","items":[{"provider":"gemini","address":"https://generativelanguage.googleapis.com/v1beta","key":"g-1","changedAt":10}]}"#)
        let put = await log.final("k1")
        check("put goes through to the Keychain", (put?["value"] as? [String: Any])?["saved"] as? Int == 1 && world.keys.key(for: gemini.keyAccount) == "g-1")
        send(#"{"v":1,"id":"k2","op":"keys.get"}"#)
        let get = await log.final("k2")
        let items = (get?["value"] as? [String: Any])?["items"] as? [[String: Any]]
        check("get comes back with it", items?.first?["key"] as? String == "g-1" && items?.count == 1)
        check("and keeps a Words without a window from going to sleep", started == 2)
        relay.close()
        server.stop()
    }
}

private nonisolated final class KeyFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Data] = []
    var count: Int { lock.withLock { all.count } }
    func add(_ data: Data) { lock.withLock { all.append(data) } }

    private func find(_ id: String) -> [String: Any]? {
        lock.withLock { all }.lazy
            .compactMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            .first { $0["id"] as? String == id && $0["ok"] != nil }
    }

    @MainActor
    func final(_ id: String) async -> [String: Any]? {
        for _ in 0 ..< 500 {
            if let frame = find(id) { return frame }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
}
