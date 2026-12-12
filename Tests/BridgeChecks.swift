import Foundation

// The broker Words EX talks to: framing, hello, snapshot, push. The same code
// `words-bridge` runs, pointed at a folder of its own.

func checkBridge() {
    section("The browser bridge")

    // MARK: Framing
    let body = Data(#"{"v":1,"id":"a","op":"hello"}"#.utf8)
    let framed = BridgeFrame.encode(body)
    check("a frame is four bytes of length, then the JSON",
          framed.count == 4 + body.count
              && framed.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } == UInt32(body.count)
              && framed.dropFirst(4) == body)

    var reader = BridgeFrameReader()
    let two = framed + BridgeFrame.encode(Data("{}".utf8))
    var got: [Data] = []
    for byte in two { got += reader.feed(Data([byte])) ?? [] }
    check("two frames arriving a byte at a time come out whole, in order",
          got.count == 2 && got[0] == body && got[1] == Data("{}".utf8))

    var lost = BridgeFrameReader()
    check("a length nobody could mean ends the stream",
          lost.feed(Data([0xFF, 0xFF, 0xFF, 0xFF])) == nil)

    var reader2 = BridgeFrameReader()
    let multi = BridgeFrame.encode(Data("é".utf8))
    check("UTF-8 survives", reader2.feed(multi)?.first.flatMap { String(data: $0, encoding: .utf8) } == "é")

    // MARK: A library on disk
    let folder = FileManager.default.temporaryDirectory.appending(path: "bridge-checks-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let fixed = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
    let written = Date(timeIntervalSince1970: 1_793_793_600.1239)
    let handler = BridgeHandler(folder: folder, wordsVersion: "9.9.9", newID: { fixed }, now: { written }, readSetting: { _ in nil })

    func ask(_ json: String, _ handler: BridgeHandler = handler) -> [String: Any] {
        let reply = handler.respond(to: Data(json.utf8))
        return (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any] ?? [:]
    }
    func code(_ reply: [String: Any]) -> String? { reply["code"] as? String }

    check("no Library.json: hello says no-library", code(ask(#"{"v":1,"id":"1","op":"hello"}"#)) == "no-library")
    check("no Library.json: snapshot says no-library", code(ask(#"{"v":1,"id":"1","op":"snapshot"}"#)) == "no-library")

    var library = Library()
    let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    let german = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "ru")
    let englishForGermans = LanguageProfile(name: "English (de)", learningCode: "en", nativeCode: "de")
    let englishInEnglish = LanguageProfile(name: "English", learningCode: "en", nativeCode: "en")
    library.profiles = [english, german, englishForGermans, englishInEnglish]
    let series = Deck(profileID: english.id, name: "Severance")
    let other = Deck(profileID: german.id, name: "Haushalt")
    let heat = Deck(profileID: englishInEnglish.id, name: "Heat")
    library.decks = [series, other, heat]
    var heist = Entry(profileID: englishInEnglish.id, term: "heist", meaning: "a robbery")
    heist.deckID = heat.id
    var word = Entry(profileID: english.id, term: "ajar", meaning: "приоткрытый")
    word.deckID = series.id
    // A library of the current format may carry marks of Wordy; the broker reads past them.
    word.example = "The door was ajar."
    word.aiWritten = [.example]
    var phrase = Entry(profileID: english.id, term: "Which one is it?", meaning: "Какой именно?")
    phrase.kind = .phrase
    library.entries = [
        word, phrase, heist,
        Entry(profileID: german.id, term: "Brot", meaning: "хлеб"),
        Entry(profileID: englishForGermans.id, term: "bread", meaning: "Brot"),
    ]
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try! encoder.encode(library).write(to: folder.appending(path: "Library.json"))
    check("the bridge is checked on a library of the current format", library.formatVersion == Library.currentFormatVersion)
    check("which carries aiFields",
          (try? String(contentsOf: folder.appending(path: "Library.json"), encoding: .utf8))?.contains("aiFields") == true)

    // MARK: hello
    let hello = ask(#"{"v":1,"id":"h1","op":"hello"}"#)
    let value = hello["value"] as? [String: Any] ?? [:]
    check("hello answers under the same id", hello["id"] as? String == "h1" && hello["ok"] as? Bool == true)
    check("hello names the bridge, the app and the library",
          value["bridge"] as? String == "2.0" && value["features"] as? [String] == ["ai", "settings", "memory", "stages", "keys", "time"] && value["keysChangedAt"] == nil && value["words"] as? String == "9.9.9"
              && value["libraryID"] as? String == library.libraryID.uuidString)
    check("changedAt is the time the file changed, to the second, in UTC",
          (value["changedAt"] as? String)?.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$"#, options: .regularExpression) != nil)

    // MARK: snapshot
    let snapshot = ask(#"{"v":1,"id":"s1","op":"snapshot"}"#)["value"] as? [String: Any] ?? [:]
    let profiles = snapshot["profiles"] as? [[String: Any]] ?? []
    let decks = snapshot["decks"] as? [[String: Any]] ?? []
    let entries = snapshot["entries"] as? [[String: Any]] ?? []
    check("snapshot keeps every profile, whatever pair it learns",
          Set(profiles.compactMap { $0["id"] as? String })
              == [english.id.uuidString, german.id.uuidString, englishInEnglish.id.uuidString, englishForGermans.id.uuidString])
    check("with the language it learns and the language its meanings are in",
          Set(profiles.compactMap { p in (p["learningCode"] as? String).flatMap { l in (p["nativeCode"] as? String).map { "\(l) → \($0)" } } })
              == ["en → ru", "de → ru", "en → en", "en → de"])
    check("so de → ru comes next to en → ru, with its decks and words",
          profiles.contains { $0["id"] as? String == german.id.uuidString && $0["learningCode"] as? String == "de" && $0["nativeCode"] as? String == "ru" }
              && entries.contains { $0["term"] as? String == "Brot" && $0["profileID"] as? String == german.id.uuidString }
              && decks.contains { $0["name"] as? String == "Haushalt" && $0["id"] as? String == other.id.uuidString })
    check("the decks of those profiles", Set(decks.compactMap { $0["name"] as? String }) == ["Severance", "Haushalt", "Heat"])
    check("each entry names its profile",
          entries.contains { $0["term"] as? String == "heist" && $0["profileID"] as? String == englishInEnglish.id.uuidString })
    check("and its entries, in the shape of KnownPack",
          entries.count == 5
              && entries.contains { $0["term"] as? String == "ajar" && $0["deckID"] as? String == series.id.uuidString && $0["kind"] == nil }
              && entries.contains { $0["term"] as? String == "Which one is it?" && $0["kind"] as? String == "phrase" && $0["deckID"] == nil })
    check("nothing but those keys leaves the library",
          Set(entries.flatMap(\.keys)).isSubset(of: ["profileID", "deckID", "term", "kind", "stage"]))

    // MARK: Bad requests
    check("a version nobody knows is refused as such", code(ask(#"{"v":2,"id":"x","op":"hello"}"#)) == "version")
    check("a missing version too", code(ask(#"{"id":"x","op":"hello"}"#)) == "version")
    check("an unknown operation is a bad request", code(ask(#"{"v":1,"id":"x","op":"launch"}"#)) == "bad-request")
    check("so is something that is not JSON", code(ask("not json")) == "bad-request")
    check("so is a request with no id", code(ask(#"{"v":1,"op":"hello"}"#)) == "bad-request")

    try! Data("{ nope".utf8).write(to: folder.appending(path: "Library.json"))
    check("a Library.json that cannot be read is io, not a crash", code(ask(#"{"v":1,"id":"x","op":"hello"}"#)) == "io")
    try! encoder.encode(library).write(to: folder.appending(path: "Library.json"))

    // MARK: push
    let packURL = folder.appending(path: "pack.wordspack")
    let writer = try! ZipWriter(creating: packURL)
    try! writer.add("words.json", data: Data(#"{"format":1}"#.utf8))
    try! writer.finish()
    let pack = try! Data(contentsOf: packURL).base64EncodedString()

    let inbox = folder.appending(path: "Inbox")
    let pushed = ask(#"{"v":1,"id":"p1","op":"push","name":"S01E03","pack":"\#(pack)"}"#)
    let queued = (pushed["value"] as? [String: Any])?["queued"] as? String
    check("push answers with the name it queued: milliseconds, a dash, the uuid",
          queued == "1793793600123-\(fixed.uuidString.lowercased()).wordspack")
    check("the milliseconds are thirteen digits even for a date near 1970",
          BridgeHandler.inboxName(at: Date(timeIntervalSince1970: 5), id: fixed, extension: "wordspack")
              == "0000000005000-\(fixed.uuidString.lowercased()).wordspack")
    check("and a later time sorts after an earlier one, as names",
          BridgeHandler.inboxName(at: Date(timeIntervalSince1970: 1_793_793_600.5), id: UUID(), extension: "wordsremove")
              > BridgeHandler.inboxName(at: Date(timeIntervalSince1970: 999_999_999.9), id: UUID(), extension: "wordspack"))
    check("and the package is in Inbox, byte for byte",
          queued.flatMap { try? Data(contentsOf: inbox.appending(path: $0)) } == (try! Data(contentsOf: packURL)))
    check("with no .tmp left behind",
          ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).allSatisfy { !$0.hasSuffix(".tmp") })

    let before = (try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []
    let plainZip = folder.appending(path: "other.zip")
    let other2 = try! ZipWriter(creating: plainZip)
    try! other2.add("notes.txt", data: Data("hi".utf8))
    try! other2.finish()
    let notPack = ask(#"{"v":1,"id":"p2","op":"push","name":"x","pack":"\#(try! Data(contentsOf: plainZip).base64EncodedString())"}"#)
    check("a zip without words.json is refused", code(notPack) == "bad-request")
    check("so is a file that is not a zip at all",
          code(ask(#"{"v":1,"id":"p3","op":"push","name":"x","pack":"\#(Data("hello".utf8).base64EncodedString())"}"#)) == "bad-request")
    check("and so is text that is not base64", code(ask(#"{"v":1,"id":"p4","op":"push","name":"x","pack":"***"}"#)) == "bad-request")
    check("and a push with no pack", code(ask(#"{"v":1,"id":"p5","op":"push","name":"x"}"#)) == "bad-request")
    let huge = String(repeating: "A", count: (BridgeHandler.maxPack / 3 + 1) * 4)
    check("more than 60 MB is too-big", code(ask(#"{"v":1,"id":"p6","op":"push","name":"x","pack":"\#(huge)"}"#)) == "too-big")
    check("and none of those left anything in Inbox",
          ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).sorted() == before.sorted())

    // MARK: remove
    let libraryBytes = try? Data(contentsOf: folder.appending(path: "Library.json"))
    let item = #"{"learningCode":"en","nativeCode":"ru","deck":"Severance › S01E03","term":"run"}"#
    let removed = ask(#"{"v":1,"id":"r1","op":"remove","items":[\#(item)]}"#)
    let removedName = (removed["value"] as? [String: Any])?["queued"] as? String
    check("remove answers with the name it queued, ending in .wordsremove",
          removedName == "1793793600123-\(fixed.uuidString.lowercased()).wordsremove")
    let removedBody = removedName.flatMap { try? Data(contentsOf: inbox.appending(path: $0)) }
        .flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    check("and the file says v 1 and the items, as they came",
          removedBody?["v"] as? Int == 1
              && (removedBody?["items"] as? [[String: String]]) == [["learningCode": "en", "nativeCode": "ru", "deck": "Severance › S01E03", "term": "run"]])
    check("with no .tmp left behind",
          ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).allSatisfy { !$0.hasSuffix(".tmp") })
    check("remove does not touch the library",
          libraryBytes != nil && (try? Data(contentsOf: folder.appending(path: "Library.json"))) == libraryBytes)

    let afterRemove = ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).sorted()
    func refused(_ items: String) -> Bool {
        code(ask(#"{"v":1,"id":"r","op":"remove"\#(items)}"#)) == "bad-request"
    }
    check("remove without items is bad-request", refused(""))
    check("so is items that is not a list", refused(#","items":"run""#))
    check("so is an empty list", refused(#","items":[]"#))
    check("so is a list of things that are not objects", refused(#","items":["run"]"#))
    for field in ["learningCode", "nativeCode", "deck", "term"] {
        var fields = ["learningCode": "en", "nativeCode": "ru", "deck": "Severance › S01E03", "term": "run"]
        fields[field] = nil
        let missing = String(data: try! JSONSerialization.data(withJSONObject: fields), encoding: .utf8)!
        check("an item with no \(field) is bad-request", refused(#","items":[\#(missing)]"#))
        fields[field] = ""
        let empty = String(data: try! JSONSerialization.data(withJSONObject: fields), encoding: .utf8)!
        check("an item with an empty \(field) is bad-request", refused(#","items":[\#(empty)]"#))
    }
    check("so is an item whose field is not a string",
          refused(#","items":[{"learningCode":"en","nativeCode":"ru","deck":"A","term":5}]"#))
    let many = Array(repeating: item, count: 200).joined(separator: ",")
    // Another uuid, so that its file does not take the name of the first one.
    let another = BridgeHandler(folder: folder, wordsVersion: "9.9.9",
                                newID: { UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")! }, now: { written })
    check("two hundred items are fine", ask(#"{"v":1,"id":"r2","op":"remove","items":[\#(many)]}"#, another)["ok"] as? Bool == true)
    check("two hundred and one are not", refused(#","items":[\#(many),\#(item)]"#))
    check("remove with another v is version",
          code(ask(#"{"v":2,"id":"r3","op":"remove","items":[\#(item)]}"#)) == "version")
    let afterAll = ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).sorted()
    check("the refused ones left nothing in Inbox (only the 200 that were fine)", afterAll.count == afterRemove.count + 1 && Set(afterRemove).isSubset(of: Set(afterAll)))

    // MARK: Size
    var big = library
    for i in 0 ..< 20_000 { big.entries.append(Entry(profileID: english.id, term: "word number \(i) of many", meaning: "")) }
    try! encoder.encode(big).write(to: folder.appending(path: "Library.json"))
    let firstPage = ask(#"{"v":1,"id":"b","op":"snapshot"}"#)["value"] as? [String: Any] ?? [:]
    check("a snapshot that would not fit in a frame is cut into pages, not refused",
          firstPage["next"] is String && (firstPage["entries"] as? [Any])?.isEmpty == false)
}


// MARK: - Stages, pages, settings and memory

private func stageCard(_ stage: LearningStage, days: Double, direction: CardDirection = .recognition) -> Card {
    var scheduling = SchedulingState()
    scheduling.stage = stage
    scheduling.intervalDays = days
    return Card(direction: direction, scheduling: scheduling)
}

func checkBridgeStages() {
    section("Bridge: the stage of a word")
    check("a word is known from the line the app draws", BridgeStage.knownDays == SchedulingState.matureDays)
    func stage(_ json: String) -> String {
        let cards = (try? JSONDecoder().decode([BridgeStage.Card].self, from: Data(json.utf8))) ?? []
        return BridgeStage.stage(of: cards)
    }
    check("a stage nobody knows, three weeks on, is known",
          stage(#"[{"direction":"recognition","scheduling":{"stage":"later","intervalDays":30}}]"#) == "known")
    check("a stage nobody knows, a few days on, is learning",
          stage(#"[{"direction":"recognition","scheduling":{"stage":"later","intervalDays":3}}]"#) == "learning")
    check("a card without scheduling is new", stage(#"[{"direction":"recognition"}]"#) == "new")
    check("no cards is new", stage("[]") == "new")

    let folder = FileManager.default.temporaryDirectory.appending(path: "bridge-stages-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    func write(_ library: Library) { try! encoder.encode(library).write(to: folder.appending(path: "Library.json")) }
    func ask(_ handler: BridgeHandler, _ json: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: handler.respond(to: Data(json.utf8)))) as? [String: Any] ?? [:]
    }
    func raw(_ handler: BridgeHandler, _ json: String) -> Data { handler.respond(to: Data(json.utf8)) }

    // MARK: A sample
    let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    var library = Library()
    library.profiles = [english]
    func word(_ term: String, _ cards: [Card]) -> Entry {
        Entry(profileID: english.id, term: term, meaning: "m", cards: cards)
    }
    library.entries = [
        word("noCards", []),
        word("fresh", [Card()]),
        word("learning", [stageCard(.learning, days: 0)]),
        word("relearning", [stageCard(.relearning, days: 30)]),
        word("young", [stageCard(.review, days: 5)]),
        word("edge", [stageCard(.review, days: 21)]),
        word("old", [stageCard(.review, days: 40)]),
        word("onlyProduction", [stageCard(.review, days: 30, direction: .production)]),
        word("mixed", [Card(), stageCard(.review, days: 30, direction: .production)]),
    ]
    write(library)
    let plain = BridgeHandler(folder: folder, wordsVersion: "1", readSetting: { _ in nil })
    let sample = ask(plain, #"{"v":1,"id":"s","op":"snapshot"}"#)["value"] as? [String: Any] ?? [:]
    var stages: [String: String] = [:]
    for entry in sample["entries"] as? [[String: Any]] ?? [] {
        stages[entry["term"] as? String ?? ""] = entry["stage"] as? String
    }
    check("a word with no cards, a new one and one in learning", stages["noCards"] == "new" && stages["fresh"] == "new" && stages["learning"] == "learning")
    check("relearning and a young review are learning", stages["relearning"] == "learning" && stages["young"] == "learning")
    check("21 days and more are known", stages["edge"] == "known" && stages["old"] == "known")
    check("a word with only a production card goes by that card", stages["onlyProduction"] == "known")
    check("the recognition card decides when there is one", stages["mixed"] == "new")
    check("a short snapshot has no next", sample["next"] == nil)

    // MARK: 5 000 words in one page
    var big = Library()
    big.profiles = [english]
    let deck = Deck(profileID: english.id, name: "Series")
    big.decks = [deck]
    big.entries = (0 ..< 5000).map { i in
        var entry = Entry(profileID: english.id, deckID: deck.id, term: i % 2 == 0 ? "word\(i)" : "\(i) a longer phrase", meaning: "m",
                          cards: [stageCard(.review, days: 30)])
        entry.deckID = deck.id
        return entry
    }
    write(big)
    let bigBody = raw(plain, #"{"v":1,"id":"b","op":"snapshot"}"#)
    let bigValue = ((try? JSONSerialization.jsonObject(with: bigBody)) as? [String: Any])?["value"] as? [String: Any] ?? [:]
    check("5 000 words come in one page under 900 000 bytes",
          bigBody.count < 900_000 && (bigValue["entries"] as? [Any])?.count == 5000 && bigValue["next"] == nil)

    // MARK: 20 000 words in pages
    big.entries = (0 ..< 20_000).map { i in
        Entry(profileID: english.id, deckID: deck.id, term: "term-\(i)-with-some-length", meaning: "m", cards: [stageCard(.review, days: 30)])
    }
    write(big)
    var cursor: String?
    var pages = 0
    var terms: [String] = []
    var changed = Set<String>()
    var wholeEach = true
    var small = true
    var last: [String: Any] = [:]
    repeat {
        let request = cursor.map { #"{"v":1,"id":"p","op":"snapshot","cursor":"\#($0)"}"# } ?? #"{"v":1,"id":"p","op":"snapshot"}"#
        let body = raw(plain, request)
        small = small && body.count <= BridgeFrame.maxReply
        let value = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["value"] as? [String: Any] ?? [:]
        terms += (value["entries"] as? [[String: Any]] ?? []).compactMap { $0["term"] as? String }
        changed.insert(value["changedAt"] as? String ?? "")
        wholeEach = wholeEach && (value["profiles"] as? [Any])?.count == 1 && (value["decks"] as? [Any])?.count == 1
        cursor = value["next"] as? String
        last = value
        pages += 1
    } while cursor != nil && pages < 100
    check("20 000 words come in several pages, each within the frame limit", pages >= 2 && small)
    check("every page carries the profiles and decks and one changedAt", wholeEach && changed.count == 1)
    check("the pages hold every word once", terms.count == 20_000 && Set(terms).count == 20_000)
    check("the last page has no next", last["next"] == nil)
    for bad in ["abc", "-1", "20001", "", "1.5"] {
        check("cursor \"\(bad)\" is a bad request", ask(plain, #"{"v":1,"id":"c","op":"snapshot","cursor":"\#(bad)"}"#)["code"] as? String == "bad-request")
    }
    check("a cursor that is not text is a bad request", ask(plain, #"{"v":1,"id":"c","op":"snapshot","cursor":5}"#)["code"] as? String == "bad-request")
    let end = ask(plain, #"{"v":1,"id":"c","op":"snapshot","cursor":"20000"}"#)["value"] as? [String: Any] ?? [:]
    check("a cursor at the end gives no entries and no next", (end["entries"] as? [Any])?.isEmpty == true && end["next"] == nil)

    // MARK: settings.get
    section("Bridge: settings.get")
    let secret = "sk-test-SECRET"
    func settingsHandler(_ values: [String: Any]) -> BridgeHandler {
        var all = values
        all["apiKey"] = secret
        all["other"] = secret
        nonisolated(unsafe) let frozen = all
        return BridgeHandler(folder: folder, wordsVersion: "1", readSetting: { frozen[$0] })
    }
    func connection(_ provider: APIProvider, _ address: String, _ model: String) -> Data {
        try! JSONEncoder().encode(APIConnection(provider: provider, address: address, model: model))
    }
    func engine(_ values: [String: Any]) -> [String: Any] {
        let value = ask(settingsHandler(values), #"{"v":1,"id":"g","op":"settings.get"}"#)["value"] as? [String: Any] ?? [:]
        return value["engine"] as? [String: Any] ?? [:]
    }
    let apple = engine([:])
    check("no choice stored is Apple Intelligence, on this Mac",
          apple["choice"] as? String == "apple" && apple["name"] as? String == "Apple Intelligence" && apple["isCloud"] as? Bool == false)
    let local = engine(["companion": "qwen35-4b"])
    check("a local model is named from the catalogue",
          local["choice"] as? String == "local" && local["name"] as? String == "Qwen3.5-4B" && local["isCloud"] as? Bool == false)
    check("the old Gemma 3 keeps its name", engine(["companion": "gemma-3-4b"])["name"] as? String == "Gemma 3 4B")
    check("a model nobody knows is named by its id", engine(["companion": "mystery"])["name"] as? String == "mystery")
    let anthropic = connection(.anthropic, "https://api.anthropic.com", "claude-x")
    let cloud = engine(["companion": "api", "apiConnection": anthropic])
    check("an API in the cloud",
          cloud["choice"] as? String == "api" && cloud["name"] as? String == "claude-x"
              && cloud["isCloud"] as? Bool == true && cloud["provider"] as? String == "Anthropic")
    let ollamaData = connection(.openAICompatible, "http://localhost:11434/v1", "llama")
    let ollama = engine(["companion": "api", "apiConnection": ollamaData])
    check("an API on this Mac is not cloud", ollama["isCloud"] as? Bool == false && ollama["name"] as? String == "llama")
    let unset = engine(["companion": "api"])
    check("an API with no connection is named API and has no provider", unset["name"] as? String == "API" && unset["provider"] == nil)
    for (data, label) in [(anthropic, "cloud"), (ollamaData, "this Mac")] {
        let api = APIEngine(connection: try? JSONDecoder().decode(APIConnection.self, from: data),
                            keys: MemoryKeyStore(), transport: RecordedTransport([]))
        let said = engine(["companion": "api", "apiConnection": data])
        check("the engine of settings.get is the one the app builds (\(label))",
              said["name"] as? String == api.name && said["isCloud"] as? Bool == api.isCloud)
    }
    check("the catalogue names are the app's",
          BridgeSettings.localNames == Dictionary(uniqueKeysWithValues: LocalModel.all.map { ($0.id, $0.name) } + [(LocalModel.legacyID, LocalModel.legacyName)]))
    check("the keys are the ones the app stores under",
          BridgeSettings.choiceKey == "companion" && BridgeSettings.connectionKey == APIConnectionStore.defaultsKey)

    var several = Library()
    let germanForRussians = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "ru")
    let inGerman = LanguageProfile(name: "English (de)", learningCode: "en", nativeCode: "de")
    let inEnglish = LanguageProfile(name: "English (en)", learningCode: "en", nativeCode: "en")
    several.profiles = [english, germanForRussians, inGerman, inEnglish]
    write(several)
    let withProfiles = ask(settingsHandler(["companion": "api", "apiConnection": anthropic]), #"{"v":1,"id":"g","op":"settings.get"}"#)
    let listed = (withProfiles["value"] as? [String: Any])?["profiles"] as? [[String: Any]] ?? []
    check("every profile, whatever pair it learns: de → ru next to en → ru",
          Set(listed.compactMap { p in (p["learningCode"] as? String).flatMap { l in (p["nativeCode"] as? String).map { "\(l) → \($0)" } } })
              == ["en → ru", "de → ru", "en → de", "en → en"]
              && listed.contains { $0["id"] as? String == germanForRussians.id.uuidString })
    let engineKeys = Set(((withProfiles["value"] as? [String: Any])?["engine"] as? [String: Any] ?? [:]).keys)
    check("the engine says choice, name, isCloud and provider only", engineKeys.isSubset(of: ["choice", "name", "isCloud", "provider"]))

    // MARK: memory.read, and the key nowhere
    section("Bridge: memory.read")
    let wordyFolder = folder.appending(path: LibraryLocation.wordyFolder)
    try? FileManager.default.removeItem(at: wordyFolder)
    let reading = settingsHandler([:])
    let none = ask(reading, #"{"v":1,"id":"m","op":"memory.read"}"#)["value"] as? [String: Any] ?? [:]
    check("no memory file: on, no facts", none["isOn"] as? Bool == true && (none["facts"] as? [Any])?.isEmpty == true)
    check("and none is made", !FileManager.default.fileExists(atPath: wordyFolder.path))

    let memoryURL = wordyFolder.appending(path: LibraryLocation.memoryFilename)
    try! FileManager.default.createDirectory(at: wordyFolder, withIntermediateDirectories: true)
    var memory = WordyMemory(isOn: true, facts: [
        MemoryFact(text: "Likes short answers", profileID: nil, source: .learner, chatID: UUID()),
        MemoryFact(text: "Wants business English", profileID: english.id, source: .chat, chatID: UUID()),
        MemoryFact(text: "Reisen nach Berlin", profileID: germanForRussians.id, source: .learner, chatID: nil),
        MemoryFact(text: "Of a profile long gone", profileID: UUID(), source: .learner, chatID: nil),
    ])
    func writeMemory() { try! encoder.encode(memory).write(to: memoryURL) }
    writeMemory()
    let before = (try! Data(contentsOf: memoryURL), try! Data(contentsOf: folder.appending(path: "Library.json")))
    let datesBefore = [memoryURL, folder.appending(path: "Library.json")].map {
        (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
    let read = ask(reading, #"{"v":1,"id":"m","op":"memory.read"}"#)["value"] as? [String: Any] ?? [:]
    let facts = read["facts"] as? [[String: Any]] ?? []
    check("the general fact, the English one and the German one are given; one of a profile not in the library is not",
          Set(facts.compactMap { $0["text"] as? String }) == ["Likes short answers", "Wants business English", "Reisen nach Berlin"])
    check("the German fact is the de → ru profile's",
          facts.first { $0["text"] as? String == "Reisen nach Berlin" }.map {
              $0["scope"] as? String == "profile" && $0["profileID"] as? String == germanForRussians.id.uuidString } == true)
    check("with a scope, and a profile for the profile's",
          facts.first { $0["text"] as? String == "Likes short answers" }?["scope"] as? String == "general"
              && facts.first { $0["text"] as? String == "Wants business English" }.map {
                  $0["scope"] as? String == "profile" && $0["profileID"] as? String == english.id.uuidString } == true)
    check("and nothing else of a fact", facts.allSatisfy { Set($0.keys).isSubset(of: ["text", "scope", "profileID"]) })

    memory.isOn = false
    writeMemory()
    let off = ask(reading, #"{"v":1,"id":"m","op":"memory.read"}"#)["value"] as? [String: Any] ?? [:]
    check("memory turned off: no facts", off["isOn"] as? Bool == false && (off["facts"] as? [Any])?.isEmpty == true)

    try! Data("{ nope".utf8).write(to: memoryURL)
    check("a memory file that cannot be read is io", ask(reading, #"{"v":1,"id":"m","op":"memory.read"}"#)["code"] as? String == "io")

    // Reading changed nothing.
    memory.isOn = true
    writeMemory()
    let datesNow = [memoryURL, folder.appending(path: "Library.json")].map {
        (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
    _ = before; _ = datesBefore; _ = datesNow
    let beforeReads = (try! Data(contentsOf: memoryURL), try! Data(contentsOf: folder.appending(path: "Library.json")))
    let stamp = [memoryURL, folder.appending(path: "Library.json")].map {
        (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
    var texts = ""
    for op in ["hello", "snapshot", "settings.get", "memory.read"] {
        texts += String(decoding: raw(reading, #"{"v":1,"id":"k","op":"\#(op)"}"#), as: UTF8.self)
    }
    let afterReads = (try! Data(contentsOf: memoryURL), try! Data(contentsOf: folder.appending(path: "Library.json")))
    let stampAfter = [memoryURL, folder.appending(path: "Library.json")].map {
        (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
    check("the memory and the library are as they were after every read",
          beforeReads.0 == afterReads.0 && beforeReads.1 == afterReads.1 && stamp == stampAfter)
    check("no key of the API is in any answer", !texts.contains(secret) && !texts.contains("apiKey"))
}
