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
    let handler = BridgeHandler(folder: folder, wordsVersion: "9.9.9", newID: { fixed }, now: { written })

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
          value["bridge"] as? String == "2.0" && value["features"] as? [String] == ["ai"] && value["words"] as? String == "9.9.9"
              && value["libraryID"] as? String == library.libraryID.uuidString)
    check("changedAt is the time the file changed, to the second, in UTC",
          (value["changedAt"] as? String)?.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$"#, options: .regularExpression) != nil)

    // MARK: snapshot
    let snapshot = ask(#"{"v":1,"id":"s1","op":"snapshot"}"#)["value"] as? [String: Any] ?? [:]
    let profiles = snapshot["profiles"] as? [[String: Any]] ?? []
    let decks = snapshot["decks"] as? [[String: Any]] ?? []
    let entries = snapshot["entries"] as? [[String: Any]] ?? []
    check("snapshot keeps every profile that learns English",
          Set(profiles.compactMap { $0["id"] as? String })
              == [english.id.uuidString, englishInEnglish.id.uuidString, englishForGermans.id.uuidString]
              && profiles.allSatisfy { $0["learningCode"] as? String == "en" })
    check("with the language its meanings are in",
          Set(profiles.compactMap { $0["nativeCode"] as? String }) == ["ru", "en", "de"])
    check("and leaves German out",
          !profiles.contains { $0["id"] as? String == german.id.uuidString }
              && !entries.contains { $0["term"] as? String == "Brot" }
              && !decks.contains { $0["name"] as? String == "Haushalt" })
    check("the decks of those profiles", Set(decks.compactMap { $0["name"] as? String }) == ["Severance", "Heat"])
    check("each entry names its profile",
          entries.contains { $0["term"] as? String == "heist" && $0["profileID"] as? String == englishInEnglish.id.uuidString })
    check("and its entries, in the shape of KnownPack",
          entries.count == 4
              && entries.contains { $0["term"] as? String == "ajar" && $0["deckID"] as? String == series.id.uuidString && $0["kind"] == nil }
              && entries.contains { $0["term"] as? String == "Which one is it?" && $0["kind"] as? String == "phrase" && $0["deckID"] == nil })
    check("nothing but those keys leaves the library",
          Set(entries.flatMap(\.keys)).isSubset(of: ["profileID", "deckID", "term", "kind"]))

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
    check("a snapshot that would not fit in a megabyte says so instead of being cut off",
          code(ask(#"{"v":1,"id":"b","op":"snapshot"}"#)) == "too-big")
}
