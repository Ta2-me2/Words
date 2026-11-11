import Foundation

/// The mark Wordy leaves on a field it wrote (F30): that it is stored, read
/// forgivingly, moved by packages, and taken off by a human edit.
func checkAIMarks() async {
    section("The mark of Wordy: reading and writing")

    let decoder = JSONDecoder.words
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601

    func libraryFile(version: Int, entry: String) -> Data {
        let profile = UUID().uuidString
        return Data("""
        {
          "formatVersion": \(version),
          "libraryID": "\(UUID().uuidString)",
          "createdAt": "2026-01-01T00:00:00Z",
          "profiles": [{ "id": "\(profile)", "name": "German", "learningCode": "de", "nativeCode": "en" }],
          "entries": [{
            "id": "\(UUID().uuidString)", "profileID": "\(profile)",
            "term": "Haus", "meaning": "house" \(entry)
          }]
        }
        """.utf8)
    }

    let old = try? decoder.decode(Library.self, from: libraryFile(version: 4, entry: ""))
    check("a library of format 4 reads", old?.entries.count == 1)
    check("and comes out as the current format", old?.formatVersion == Library.currentFormatVersion)
    check("with no marks", old?.entries.first?.aiWritten.isEmpty == true)
    let rewritten = old.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    check("and writes no aiFields key", !rewritten.contains("aiFields"))
    check("but stamps the current format", rewritten.contains("\"formatVersion\":\(Library.currentFormatVersion)"))

    func entry(_ json: String) -> Entry? {
        (try? decoder.decode(Library.self, from: libraryFile(version: 5, entry: json)))?.entries.first
    }
    let full = #", "example": "Das Haus ist alt.", "exampleTranslation": "The house is old.""#
    check("both marked fields are read",
          entry(full + #", "aiFields": ["example", "exampleTranslation"]"#)?.aiWritten == [.example, .exampleTranslation])
    check("a value this version has never heard of is dropped, the word stays",
          entry(full + #", "aiFields": ["example", "mood"]"#)?.aiWritten == [.example])
    check("a mark that is not a list means no marks",
          entry(full + #", "aiFields": "example""#) != nil
            && entry(full + #", "aiFields": "example""#)?.aiWritten.isEmpty == true)
    check("a number in its place is no refusal either",
          entry(full + #", "aiFields": 42"#)?.aiWritten.isEmpty == true)
    check("an empty field is never marked", entry(#", "aiFields": ["note"]"#)?.aiWritten.isEmpty == true)
    check("a repeated value counts once",
          entry(full + #", "aiFields": ["example", "example"]"#)?.aiFields == [.example])

    let marked = Entry(profileID: UUID(), term: "Haus", meaning: "house",
                       example: "Das Haus ist alt.", exampleTranslation: "The house is old.",
                       aiWritten: [.exampleTranslation, .example])
    let json = (try? encoder.encode(marked)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    check("marks are written in a fixed order",
          json.contains(#""aiFields":["example","exampleTranslation"]"#))
    let plain = Entry(profileID: UUID(), term: "Haus", meaning: "house")
    check("an unmarked word writes no key",
          !((try? encoder.encode(plain)).flatMap { String(data: $0, encoding: .utf8) } ?? "").contains("aiFields"))
    check("a mark on an empty field is not kept at creation",
          Entry(profileID: UUID(), term: "a", meaning: "b", aiWritten: [.note]).aiWritten.isEmpty)

    section("The mark of Wordy: the rule")

    check("untouched text, spaces aside, stays marked",
          AIMark.kept(written: [.example: "Hallo."], saved: [.example: "  Hallo.\n"]) == [.example])
    check("changed text loses it", AIMark.kept(written: [.example: "Hallo."], saved: [.example: "Hallo!"]).isEmpty)
    check("empty text never has it", AIMark.kept(written: [.example: ""], saved: [.example: ""]).isEmpty)
    check("each field on its own",
          AIMark.kept(written: [.example: "A", .exampleTranslation: "B"],
                      saved: [.example: "changed", .exampleTranslation: "B"]) == [.exampleTranslation])
    check("the tooltip names the fields in order",
          AIMark.help(for: [.exampleTranslation, .example]).contains("example, translation"))
    check("and says nothing for none", AIMark.help(for: []).isEmpty)

    var library = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(profile)
    let word = Entry(profileID: profile.id, term: "Haus", meaning: "house",
                     example: "Das Haus ist alt.", exampleTranslation: "The house is old.",
                     aiWritten: [.example, .exampleTranslation])
    library.upsert(word)

    func edit(example: String? = nil, translation: String? = nil, meaning: String = "house") -> Entry? {
        var copy = library
        copy.editEntry(id: word.id, term: "Haus", meaning: meaning, gender: nil,
                       example: example ?? word.example,
                       exampleTranslation: translation ?? word.exampleTranslation, note: "")
        return copy.entry(id: word.id)
    }
    check("editing the meaning leaves both marks", edit(meaning: "home")?.aiWritten == [.example, .exampleTranslation])
    check("editing the example takes only its mark", edit(example: "Mein Haus.")?.aiWritten == [.exampleTranslation])
    check("erasing the translation takes its mark", edit(translation: "")?.aiWritten == [.example])
    check("saving it unchanged keeps both", edit()?.aiWritten == [.example, .exampleTranslation])

    section("The mark of Wordy: a run of examples")

    struct Refused: Error {}
    let maker = SentenceMaker()
    let entries = (0..<2).map { Entry(profileID: profile.id, term: "w\($0)", meaning: "m") }
    maker.prepare(entries)
    maker.run(writer: { word, _ in ("Satz \(word).", "Sentence \(word).") }, reason: { _, _ in "no" })
    var turns = 0
    while maker.isRunning, turns < 10_000 { await Task.yield(); turns += 1 }
    check("an answer left alone is marked on both fields",
          maker.lines.allSatisfy { $0.aiWritten == [.example, .exampleTranslation] })
    maker.edit(maker.lines[0].id, sentence: "Mein Satz.")
    check("a corrected sentence loses its mark and the translation keeps it",
          maker.lines[0].aiWritten == [.exampleTranslation])
    check("another line is not affected", maker.lines[1].aiWritten == [.example, .exampleTranslation])

    section("The mark of Wordy: in a package")

    let theirs = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "en")
    let sent = Entry(profileID: theirs.id, term: "Baum", meaning: "tree",
                     example: "Der Baum ist hoch.", exampleTranslation: "The tree is tall.",
                     aiWritten: [.example, .exampleTranslation])
    let manifest = PackageManifest(createdBy: "Words checks", includesProgress: false,
                                   profiles: [theirs], decks: [], entries: [sent])
    let encoded = try? WordsPackage.encoder.encode(manifest)
    let back = encoded.flatMap { try? WordsPackage.decoder.decode(PackageManifest.self, from: $0) }
    check("a package carries the marks", back?.entries.first?.aiWritten == [.example, .exampleTranslation])
    check("and stays format 1", back?.format == 1 && WordsPackage.currentFormat == 1)

    let landed = PackageImport.plan(manifest, into: library,
                                    destinations: [theirs.id: .existing(profile.id)], mediaInPackage: [])
    check("a new word from it arrives marked", landed.entries.first?.aiWritten == [.example, .exampleTranslation])

    /// The manifest with its one word's marks replaced by whatever JSON says.
    func manifestJSON(_ marks: Any) -> Data {
        var object = (try? JSONSerialization.jsonObject(with: encoded ?? Data())) as? [String: Any] ?? [:]
        var entries = object["entries"] as? [[String: Any]] ?? []
        entries[0]["aiFields"] = marks
        object["entries"] = entries
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }
    let future = try? WordsPackage.decoder.decode(PackageManifest.self,
        from: manifestJSON(["example", "future"]))
    check("a package with a mark it does not know still reads", future?.entries.first?.aiWritten == [.example])
    let odd = try? WordsPackage.decoder.decode(PackageManifest.self, from: manifestJSON(42))
    check("and one with nonsense in its place", odd?.entries.count == 1 && odd?.entries[0].aiWritten.isEmpty == true)
    var bare = manifest
    bare.entries = [Entry(profileID: theirs.id, term: "Baum", meaning: "tree")]
    let bareBack = (try? WordsPackage.encoder.encode(bare)).flatMap { try? WordsPackage.decoder.decode(PackageManifest.self, from: $0) }
    check("one without marks reads as before", bareBack?.entries.first?.aiWritten.isEmpty == true)

    var waiting = library
    let tree = Entry(profileID: profile.id, term: "Baum", meaning: "tree")
    waiting.upsert(tree)
    let filling = PackageImport.plan(manifest, into: waiting,
                                     destinations: [theirs.id: .existing(profile.id)], mediaInPackage: [])
    check("a word here without an example is filled in with its marks",
          filling.updates.first?.aiWritten == [.example, .exampleTranslation])
}

func checkAIMarksInStore() async {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-aimarks-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }

    section("The mark of Wordy: in the store")

    let fileURL = root.appending(path: "Library.json")
    let profileID = UUID()
    let old = """
    {
      "formatVersion": 4, "libraryID": "\(UUID().uuidString)", "createdAt": "2026-01-01T00:00:00Z",
      "profiles": [{ "id": "\(profileID)", "name": "German", "learningCode": "de", "nativeCode": "en" }],
      "entries": [{ "id": "\(UUID().uuidString)", "profileID": "\(profileID)", "term": "Haus", "meaning": "house" }]
    }
    """
    try! Data(old.utf8).write(to: fileURL)
    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await store.load()
    check("a file of format 4 opens", store.loadState == .ready && store.library.entries.count == 1)
    await store.saveNow()
    let saved = (try? JSONSerialization.jsonObject(with: Data(contentsOf: fileURL))) as? [String: Any]
    check("and is saved as the current format", saved?["formatVersion"] as? Int == Library.currentFormatVersion)
    check("with the word still in it", (saved?["entries"] as? [[String: Any]])?.count == 1)

    let id = store.library.entries[0].id
    store.setExample("Das Haus ist alt.", translation: "The house is old.", for: id,
                     aiWritten: [.example, .exampleTranslation])
    check("an accepted example is marked", store.library.entry(id: id)?.aiWritten == [.example, .exampleTranslation])
    await store.saveNow()

    let again = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await again.load()
    check("and the marks are on the disk", again.library.entry(id: id)?.aiWritten == [.example, .exampleTranslation])

    store.editEntry(id: id, term: "Haus", meaning: "house", gender: nil, transcription: "",
                    example: "Mein Haus.", exampleTranslation: "The house is old.", note: "")
    check("a hand edit takes the mark of what it changed", store.library.entry(id: id)?.aiWritten == [.exampleTranslation])

    store.setExample("Ein eigener Satz.", translation: "My own.", for: id)
    check("an example of one's own over a marked one leaves no marks",
          store.library.entry(id: id)?.aiWritten.isEmpty == true)

    let list = ImportedWord(line: 1, term: "Baum", meaning: "tree", example: "Der Baum.", aiWritten: [.example])
    store.addEntries([list], profileID: profileID, deckID: nil)
    check("a pasted word with Wordy's example is marked",
          store.library.entries.first { $0.term == "Baum" }?.aiWritten == [.example])

    // A package fills a word that has no example.
    let target = store.addEntry(profileID: profileID, term: "Brot", meaning: "bread")!
    var theirs = Library()
    let theirProfile = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "en")
    theirs.upsert(theirProfile)
    theirs.upsert(Entry(profileID: theirProfile.id, term: "Brot", meaning: "bread",
                        example: "Das Brot ist frisch.", exampleTranslation: "The bread is fresh.",
                        aiWritten: [.example, .exampleTranslation]))
    var selection = ExportSelection()
    selection.set(.unfiled(theirProfile.id), to: true)
    let packageURL = root.appending(path: "Marked.wordspack")
    _ = try! WordsPackage.write(ExportPlan.make(from: theirs, selection: selection), to: packageURL,
                                appVersion: "Words checks", mediaURL: { root.appending(path: $0) })
    let package = try! WordsPackage(reading: packageURL)
    let plan = PackageImport.plan(package.manifest, into: store.library,
                                  destinations: [theirProfile.id: .existing(profileID)],
                                  mediaInPackage: package.mediaFiles)
    await store.importPackage(package, applying: plan)
    check("a package that fills a word in brings the marks",
          store.library.entry(id: target.id)?.aiWritten == [.example, .exampleTranslation])
}
