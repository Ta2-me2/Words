import Foundation

/// The two fields a word may carry that it did not used to: what kind of thing
/// it is, and where it came from.
///
/// Both arrive in packages written by something else, so both have to survive a
/// round trip, and neither may make a package unreadable by being written in a
/// way this version has never seen.
func checkEntryFields() {
    section("A phrase is not a word")

    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(german)
    let heard = Deck(profileID: german.id, name: "S02E05 · by ear", dailyNewLimit: nil)
    library.upsert(heard)

    // Three ordinary words, because a game needs three to be playable at all.
    let haus = Entry(profileID: german.id, term: "Haus", meaning: "house", gender: .neuter)
    let brot = Entry(profileID: german.id, term: "Brot", meaning: "bread", gender: .neuter)
    let zug = Entry(profileID: german.id, term: "Zug", meaning: "train", gender: .masculine)
    let line = Entry(
        profileID: german.id, deckID: heard.id,
        term: "Könnten Sie das bitte wiederholen?", meaning: "Could you repeat that, please?",
        kind: .phrase
    )
    for entry in [haus, brot, zug, line] { library.upsert(entry) }

    let everything = GameVocabulary.collections(for: german, in: library).first
    check("the language still has a collection to play", everything != nil)
    check("the words are in it", everything?.words.count == 3)
    check("the phrase is not: its length would answer the question",
          !(everything?.words.contains { $0.id == line.id.uuidString } ?? true))

    // A deck of phrases alone cannot be played. That is the right answer for
    // the wrong-looking reason, and the screen says "needs 3 words".
    check("a deck holding only phrases is not offered",
          !GameVocabulary.collections(for: german, in: library).contains { $0.deckID == heard.id })
    check("and is listed as too small", GameVocabulary.tooSmall(for: german, in: library).contains { $0.id == heard.id })

    var ordinary = line
    ordinary.id = UUID()
    ordinary.kind = nil
    library.upsert(ordinary)
    check("the same entry without a kind is an ordinary word and plays",
          GameVocabulary.collections(for: german, in: library).first?.words.contains { $0.id == ordinary.id.uuidString } == true)

    let waiting = library.entriesWithoutExamples(in: german.id).map(\.term)
    check("a word with no example is something to write one for", waiting.contains("Haus"))
    check("a phrase is not: it is already a sentence",
          !library.entriesWithoutExamples(in: german.id).contains { $0.id == line.id })

    let settings = DictationSettings(sources: [.word], dailyNew: 50)
    let items = DictationMaterial.items(for: german, in: library, settings: settings, sentences: [])
    check("but dictation still asks it — being heard is the whole point of it",
          items.contains { $0.entryID == line.id })

    section("A kind this version has never seen")

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder.words

    let written = String(data: try! encoder.encode(haus), encoding: .utf8)!
    check("an ordinary word writes no kind at all", !written.contains("\"kind\""))
    let phraseWritten = String(data: try! encoder.encode(line), encoding: .utf8)!
    check("a phrase writes one", phraseWritten.contains("\"kind\":\"phrase\""))

    let back = try! decoder.decode(Entry.self, from: try! encoder.encode(line))
    check("and it survives being written and read", back.kind == .phrase)
    let plain = try! decoder.decode(Entry.self, from: try! encoder.encode(haus))
    check("a word with none reads as having none", plain.kind == nil)

    let future = """
    {
      "id": "\(UUID().uuidString)",
      "profileID": "\(german.id.uuidString)",
      "term": "Haus",
      "meaning": "house",
      "kind": "future"
    }
    """
    let read = try? decoder.decode(Entry.self, from: Data(future.utf8))
    check("a kind written by a later Words does not refuse the word", read != nil)
    check("it is simply read as an ordinary one", read?.kind == nil)
    check("and the rest of the word is there", read?.term == "Haus")

    section("Where a word came from")

    check("an ordinary address is one to offer",
          EntrySource(label: "a", url: "https://www.youtube.com/watch?v=abc&t=754s").link?.scheme == "https")
    check("so is http", EntrySource(label: "a", url: "http://example.com/x").link?.scheme == "http")
    check("a file on this disk is not — the label came from somebody else's package",
          EntrySource(label: "a", url: "file:///etc/passwd").link == nil)
    check("nor is a script", EntrySource(label: "a", url: "javascript:alert(1)").link == nil)
    check("nor the mail app", EntrySource(label: "a", url: "mailto:someone@example.com").link == nil)
    check("no address at all is a label and nothing more", EntrySource(label: "a").link == nil)
    check("an empty one too", EntrySource(label: "a", url: "").link == nil)
    check("and one that is not an address", EntrySource(label: "a", url: "not an address").link == nil)

    let crooked = """
    {
      "id": "\(UUID().uuidString)",
      "profileID": "\(german.id.uuidString)",
      "term": "Haus",
      "meaning": "house",
      "source": { "label": "Somewhere", "url": "javascript:alert(1)" }
    }
    """
    let readCrooked = try? decoder.decode(Entry.self, from: Data(crooked.utf8))
    check("a word carrying an address the app will not open still reads", readCrooked != nil)
    check("its label is kept", readCrooked?.source?.label == "Somewhere")
    check("and only the link is withheld", readCrooked?.source?.link == nil)

    let plainWord = try! decoder.decode(Entry.self, from: try! encoder.encode(haus))
    check("a word from nowhere writes no source", !written.contains("\"source\""))
    check("and reads as having none", plainWord.source == nil)

    section("A source through a package")

    var theirs = Library()
    let mine = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    theirs.upsert(mine)
    let watched = Entry(
        profileID: mine.id, term: "wiederholen", meaning: "to repeat",
        example: "Könnten Sie das wiederholen?", exampleTranslation: "Could you repeat that?",
        source: EntrySource(label: "Friends S02E05 · 12:34",
                            url: "https://www.youtube.com/watch?v=abc&t=754s")
    )
    theirs.upsert(watched)

    var selection = ExportSelection()
    selection.set(.unfiled(mine.id), to: true)
    let exported = ExportPlan.make(from: theirs, selection: selection)

    let folder = FileManager.default.temporaryDirectory
        .appending(path: "words-fields-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let packageURL = folder.appending(path: "Watched.wordspack")
    _ = try! WordsPackage.write(exported, to: packageURL, appVersion: "Words checks", mediaURL: { folder.appending(path: $0) })
    let reopened = try! WordsPackage(reading: packageURL)
    let packaged = reopened.manifest.entries.first
    check("the source goes into a package", packaged?.source?.label == "Friends S02E05 · 12:34")
    check("with the address it had", packaged?.source?.url?.contains("t=754s") == true)

    let landed = PackageImport.plan(
        reopened.manifest, into: Library(),
        destinations: [mine.id: .newLanguage],
        mediaInPackage: reopened.mediaFiles
    )
    check("and comes out the other side of an import",
          landed.entries.first?.source?.label == "Friends S02E05 · 12:34")
    check("still with a link worth offering", landed.entries.first?.source?.link != nil)

    check("a word is found by where it came from", watched.matches("Friends"))
    check("and by the episode", watched.matches("S02E05"))

    // Editing a word by hand has no field for the source, so it must come
    // through the edit untouched rather than quietly cleared.
    theirs.editEntry(
        id: watched.id, term: "wiederholen", meaning: "to say again", gender: nil,
        transcription: "", example: watched.example, exampleTranslation: watched.exampleTranslation,
        note: "irregular"
    )
    let edited = theirs.entry(id: watched.id)
    check("editing the word keeps where it came from", edited?.source?.label == "Friends S02E05 · 12:34")
    check("and the edit itself landed", edited?.meaning == "to say again")

    section("What the word windows do with the word that was typed")

    // Both windows hand the field to `LanguageGenders.split` before it is
    // stored, so what the field holds is what the word becomes.
    for (code, typed) in [("fr", "un peu"), ("de", "ein bisschen"), ("es", "un momento")] {
        let (bare, gender) = LanguageGenders.split(term: typed, language: code)
        check("“\(typed)” typed in a word window is stored as typed", bare == typed && gender == nil)
    }
    let (kept, article) = LanguageGenders.split(term: "die Mutter", language: "de")
    check("while “die Mutter” is still stored as Mutter, feminine", kept == "Mutter" && article == .feminine)
}
