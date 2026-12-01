import Foundation

// Gemini's free tier: requests kept inside their minute, and what is said when
// the day's are used up.

private func quota(_ id: String, retry: String? = nil) -> Data {
    var details: [[String: Any]] = [["@type": "type.googleapis.com/google.rpc.QuotaFailure", "violations": [["quotaId": id]]]]
    if let retry { details.append(["@type": "type.googleapis.com/google.rpc.RetryInfo", "retryDelay": retry]) }
    return try! JSONSerialization.data(withJSONObject: ["error": [
        "code": 429, "message": "You exceeded your current quota.", "status": "RESOURCE_EXHAUSTED", "details": details,
    ] as [String: Any]])
}

private let perMinute = "GenerateRequestsPerMinutePerProjectPerModel-FreeTier"
private let perDay = "GenerateRequestsPerDayPerProjectPerModel-FreeTier"

/// A clock that only moves when somebody waits.
@MainActor
private final class Clock {
    var now = Date(timeIntervalSince1970: 1000)
    var pauses: [TimeInterval] = []
    var failsNext = false
    lazy var pace = APIPace(now: { [unowned self] in now }, pause: { [unowned self] in
        if failsNext {
            failsNext = false
            throw CancellationError()
        }
        pauses.append($0)
        now += $0
    })
}

func checkGeminiTier() async {
    section("Gemini's free tier")

    var gemini = APIConnection(provider: .gemini, address: APIProvider.gemini.defaultAddress, model: GeminiModel.standard)
    check("a key is of the free tier until the learner says otherwise", gemini.usesFreeTier)
    check("only Gemini has one", !APIConnection(provider: .anthropic, address: "https://api.anthropic.com", model: "m").usesFreeTier
        && !APIConnection(provider: .openAICompatible, address: "https://api.openai.com/v1", model: "m").usesFreeTier)
    let old = #"{"provider":"gemini","address":"https://a.b","model":"m"}"#
    check("a connection saved before is read, and is free", (try? JSONDecoder().decode(APIConnection.self, from: Data(old.utf8)))?.usesFreeTier == true)
    var paid = gemini
    paid.isFreeTier = false
    let stored = try? JSONDecoder().decode(APIConnection.self, from: JSONEncoder().encode(paid))
    check("the answer is kept", stored?.usesFreeTier == false)
    check("the models offered are known to see and to act",
          GeminiModel.all.allSatisfy { APIModels.known(.gemini, model: $0.id) == [.seesPictures, .toolCalling] })
    let sent = APIFormat.request(APIRequestParts(
        connection: gemini, key: "k", instructions: "", history: [.user(text: "?", image: nil)], tools: [],
        options: AIOptions(temperature: 0.3, maximumTokens: 10)))
    let thinking = (body(sent!)["generationConfig"] as? [String: Any])?["thinkingConfig"] as? [String: Any]
    check("the standard model thinks as little as it can", thinking?["thinkingLevel"] as? String == "minimal")
    check("the warning says what Google does with it, on the free tier only",
          AIText.cloudWarning(service: "Google Gemini", freeTier: true).hasSuffix(AIText.freeTierNote)
              && !AIText.cloudWarning(service: "Google Gemini").contains(AIText.freeTierNote))

    section("Requests inside their minute")
    var window = RequestWindow(limit: 2)
    let start = Date(timeIntervalSince1970: 0)
    let waits = [0, 10, 20, 20, 20].map { window.take(now: start.addingTimeInterval($0)) }
    check("two go at once, the rest wait for a place each, in order", waits == [0, 0, 40, 50, 100])
    check("a minute later the place is free", { var w = RequestWindow(limit: 1); _ = w.take(now: start); return w.take(now: start.addingTimeInterval(60)) == 0 }())

    let reply = RecordedTransport.Reply(fixture("gemini-text.sse"))
    func engine(_ connection: APIConnection, _ replies: [RecordedTransport.Reply], _ clock: Clock) -> (APIEngine, RecordedTransport) {
        let transport = RecordedTransport(replies)
        return (APIEngine(connection: connection, keys: MemoryKeyStore([connection.keyAccount: "k"]), transport: transport, pace: clock.pace), transport)
    }
    func ask(_ engine: APIEngine) async -> AIFailure? {
        do {
            _ = try await engine.makeSession(instructions: "", tools: [], history: []).respond(AIPrompt(text: "?"), options: AIOptions(temperature: 0.3, maximumTokens: 10))
            return nil
        } catch { return error as? AIFailure }
    }
    do {
        let clock = Clock()
        let (free, _) = engine(gemini, [reply], clock)
        for _ in 0 ..< GeminiModel.freeRequestsPerMinute { _ = await ask(free) }
        check("a minute's worth goes without waiting", clock.pauses.isEmpty)
        _ = await ask(free)
        check("the next one waits, in another conversation too", clock.pauses == [60])
        gemini.model = "gemini-2.5-flash-lite"
        let (other, _) = engine(gemini, [reply], clock)
        _ = await ask(other)
        check("another model has a minute of its own", clock.pauses == [60])
        gemini.model = GeminiModel.standard
    }
    do {
        let clock = Clock()
        let (full, transport) = engine(paid, [reply], clock)
        for _ in 0 ..< 20 { _ = await ask(full) }
        check("a paid key is not held back", clock.pauses.isEmpty && transport.requests.count == 20)
    }
    do {
        let clock = Clock()
        let (free, transport) = engine(gemini, [reply], clock)
        for _ in 0 ..< GeminiModel.freeRequestsPerMinute { _ = await ask(free) }
        clock.failsNext = true
        _ = await ask(free)
        check("stopped while waiting: no request", transport.requests.count == GeminiModel.freeRequestsPerMinute)
        _ = await ask(free)
        check("and its place goes to the next", clock.pauses == [60])
    }

    section("Too many requests")
    func refuse(_ body: Data, _ connection: APIConnection) async -> (AIFailure?, Clock, Int) {
        let clock = Clock()
        let (engine, transport) = engine(connection, [.init(body, status: 429), reply], clock)
        return (await ask(engine), clock, transport.requests.count)
    }
    let short = await refuse(quota(perMinute, retry: "7.5s"), gemini)
    check("a short wait is waited out, and the answer comes", short.0 == nil && short.1.pauses == [7.5] && short.2 == 2)
    let long = await refuse(quota(perMinute, retry: "43s"), gemini)
    check("a long one is said at once", long.0 == .rateLimited && long.1.pauses.isEmpty && long.2 == 1)
    let none = await refuse(quota(perMinute), gemini)
    check("so is one of unknown length", none.0 == .rateLimited && none.2 == 1)
    let day = await refuse(quota(perDay, retry: "7s"), gemini)
    check("the day's limit is another thing, and is not waited out", day.0 == .dailyLimit && day.1.pauses.isEmpty && day.2 == 1)
    let full = await refuse(quota(perMinute, retry: "7s"), paid)
    check("a paid key is told at once", full.0 == .rateLimited && full.2 == 1)
    let clock = Clock()
    let (twice, transport) = engine(gemini, [.init(quota(perMinute, retry: "7s"), status: 429)], clock)
    let last = await ask(twice)
    check("asked again only once", last == .rateLimited && transport.requests.count == 2)
    check("to the browser both are rate-limited", AIFailure.dailyLimit.bridgeReason == "rate-limited")
}
