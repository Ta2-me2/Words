import Foundation

// A word taken back in the browser: the `.wordsremove` files in the inbox, and
// what the app may and may not remove for them.

/// Writes a request the way the bridge does: `.tmp`, then renamed.
private func request(_ items: [[String: String]], ms: Int, in inbox: URL) {
    let body = try! JSONSerialization.data(withJSONObject: ["v": 1, "items": items] as [String: Any])
    let name = "\(String(format: "%013ld", ms))-\(UUID().uuidString.lowercased()).wordsremove"
    let temporary = inbox.appending(path: "\(name).tmp")
    try! body.write(to: temporary)
    try! FileManager.default.moveItem(at: temporary, to: inbox.appending(path: name))
}

private func item(_ term: String, deck: String = "Severance › S01E03", learning: String = "en", native: String = "ru") -> [String: String] {
    ["learningCode": learning, "nativeCode": native, "deck": deck, "term": term]
}

func checkRemoval() async {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-removal-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }
    let inbox = root.appending(path: "Inbox", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
    let libraryURL = root.appending(path: "Library.json")

    // A language with a show in it, and a deck of the learner's own.
    var library = Library()
    let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    library.upsert(english)
    let show = Deck(profileID: english.id, name: "Severance")
    let episode = Deck(profileID: english.id, name: "S01E03", parentID: show.id)
    let mine = Deck(profileID: english.id, name: "My words")
    for deck in [show, episode, mine] { library.upsert(deck) }

    func word(_ term: String, in deck: Deck) -> Entry {
        Entry(profileID: english.id, deckID: deck.id, term: term, meaning: "значение")
    }
    let run = word("run", in: episode)
    let bird = word("bird", in: episode)
    let cafe = word("café", in: episode)
    let ownRun = word("run", in: mine)
    let studied = word("studied", in: episode)
    var learned = word("learned", in: episode)
    learned.cards[0].scheduling.stage = .review
    var phrase = word("Which one is it?", in: episode)
    phrase.kind = .phrase
    var untouchedPhrase = phrase
    untouchedPhrase.id = UUID()
    untouchedPhrase.term = "Not asked about"
    for entry in [run, bird, cafe, ownRun, studied, learned, phrase, untouchedPhrase] { library.upsert(entry) }
    library.reviews.append(ReviewRecord(
        profileID: english.id, entryID: studied.id, cardID: studied.cards[0].id,
        reviewedAt: Date(), grade: .good, stageBefore: .new, stageAfter: .learning,
        intervalBeforeDays: 0, intervalAfterDays: 0, dueAfter: nil
    ))

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await store.load()
    store.update { $0 = library }
    await store.saveNow()
    await store.watchInbox(inbox)

    func terms(in deck: Deck) -> [String] {
        store.library.entries.filter { $0.deckID == deck.id }.map(\.term).sorted()
    }

    section("Removal: a word the browser added and nobody studied")

    request([item("run"), item("BIRD"), item("cafe")], ms: 1_000, in: inbox)
    await store.collectInbox()
    check("the words are gone from the episode, whatever the case and the accents",
          !terms(in: episode).contains("run") && !terms(in: episode).contains("bird") && !terms(in: episode).contains("café"))
    check("and the request is gone from the inbox", PackageInbox.pending(in: inbox).isEmpty)
    check("nothing is called a failure", store.inboxFailure == nil)
    check("the same spelling in another deck is the learner's own and stays", terms(in: mine) == ["run"])
    let reopened = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await reopened.load()
    check("it is on the disk, not only in memory", !reopened.library.entries.contains { $0.term == "bird" })

    section("Removal: what stays")

    request([item("studied"), item("learned"), item("Which one is it?"), item("Not asked about")], ms: 2_000, in: inbox)
    request([item("run", deck: "Severance"), item("run", deck: "My words › S01E03"), item("run", deck: "S01E03")], ms: 2_500, in: inbox)
    await store.collectInbox()
    check("a word that has been answered stays", terms(in: episode).contains("studied"))
    check("so does one whose card has left New, answers recorded or not", terms(in: episode).contains("learned"))
    check("a phrase stays, asked for by name or not",
          terms(in: episode).contains("Which one is it?") && terms(in: episode).contains("Not asked about"))
    check("a word asked for under a path that is not its deck's stays", terms(in: mine) == ["run"])
    check("the empty-looking decks are still decks",
          store.library.deck(id: episode.id) != nil && store.library.deck(id: show.id) != nil)
    check("those requests are done with all the same", PackageInbox.pending(in: inbox).isEmpty && store.inboxFailure == nil)

    section("Removal: nothing to find")

    let saved = try! Data(contentsOf: libraryURL)
    request([item("run", learning: "de"), item("run", native: "en"), item("run", deck: "Nowhere"), item("ghost")],
            ms: 3_000, in: inbox)
    await store.collectInbox()
    check("no such language, deck or word: the library file is not rewritten", (try? Data(contentsOf: libraryURL)) == saved)
    check("and it is not a failure, and the request is gone", store.inboxFailure == nil && PackageInbox.pending(in: inbox).isEmpty)

    section("Removal: the same request twice")

    let beforeTwice = store.library.entries.map(\.term).sorted()
    request([item("window")], ms: 3_500, in: inbox)
    request([item("window")], ms: 3_600, in: inbox)
    await store.collectInbox()
    check("a request for a word that is not there twice changes nothing", store.library.entries.map(\.term).sorted() == beforeTwice)

    section("Removal: in step with packages")

    let made = root.appending(path: "made", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: made, withIntermediateDirectories: true)
    let pack = made.appending(path: "pack.wordspack")
    inboxPackage([("window", "окно")], episode: "S01E05", at: pack)
    let nameOf = { (ms: Int, ext: String) in "\(String(format: "%013ld", ms))-\(UUID().uuidString.lowercased()).\(ext)" }

    // Added, then taken back: the request arrives after the package by name,
    // and is put into the folder first.
    request([item("window", deck: "Severance › S01E05")], ms: 5_000, in: inbox)
    deliver(pack, to: inbox, as: nameOf(4_000, "wordspack"))
    check("the package and the request wait together, the package first",
          PackageInbox.pending(in: inbox).map(\.pathExtension) == ["wordspack", "wordsremove"])
    await store.collectInbox()
    let s05 = store.library.decks.first { $0.name == "S01E05" }
    check("added and then taken back leaves the episode deck empty",
          s05 != nil && !store.library.entries.contains { $0.deckID == s05?.id })
    check("and the deck is kept", s05 != nil)

    // Taken back, then added: the word was not there to take back.
    request([item("door", deck: "Severance › S01E06")], ms: 6_000, in: inbox)
    let door = made.appending(path: "door.wordspack")
    inboxPackage([("door", "дверь")], episode: "S01E06", at: door)
    deliver(door, to: inbox, as: nameOf(7_000, "wordspack"))
    await store.collectInbox()
    check("taken back first and added after, the word stays",
          store.library.entries.contains { $0.term == "door" })

    // And the names decide, not the order the files were made in.
    request([item("lamp", deck: "Severance › S01E07")], ms: 9_000, in: inbox)
    let lamp = made.appending(path: "lamp.wordspack")
    inboxPackage([("lamp", "лампа")], episode: "S01E07", at: lamp)
    deliver(lamp, to: inbox, as: nameOf(8_000, "wordspack"))
    await store.collectInbox()
    check("the order is the order of names, wherever the files came from",
          !store.library.entries.contains { $0.term == "lamp" })

    section("Removal: a request that cannot be read")

    let afterAll = try! Data(contentsOf: libraryURL)
    let wordsBefore = store.library.entries.map(\.term)
    let broken = ["a-not-json", "b-version", "c-empty", "d-shape"]
    try! Data("{ nope".utf8).write(to: inbox.appending(path: "\(broken[0]).wordsremove"))
    try! Data(#"{"v":2,"items":[{"learningCode":"en","nativeCode":"ru","deck":"A","term":"x"}]}"#.utf8)
        .write(to: inbox.appending(path: "\(broken[1]).wordsremove"))
    try! Data(#"{"v":1,"items":[]}"#.utf8).write(to: inbox.appending(path: "\(broken[2]).wordsremove"))
    try! Data(#"{"v":1,"items":[{"learningCode":"en","term":"x"}]}"#.utf8).write(to: inbox.appending(path: "\(broken[3]).wordsremove"))
    await store.collectInbox()
    check("every one of them is moved into Failed",
          broken.allSatisfy { fileManager.fileExists(atPath: inbox.appending(path: "Failed/\($0).wordsremove").path) }
              && PackageInbox.pending(in: inbox).isEmpty)
    check("the library is as it was, in memory and on the disk",
          store.library.entries.map(\.term) == wordsBefore && (try? Data(contentsOf: libraryURL)) == afterAll)
    check("and the home screen is told", store.inboxFailure?.file?.deletingLastPathComponent().lastPathComponent == "Failed")
}

func checkRemovalFiles() async {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-removal-files-\(UUID().uuidString)", directoryHint: .isDirectory)
    let inbox = root.appending(path: "Inbox", directoryHint: .isDirectory)
    let media = root.appending(path: "Media", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
    try! fileManager.createDirectory(at: media, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }

    var library = Library()
    let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    library.upsert(english)
    let show = Deck(profileID: english.id, name: "Severance")
    let episode = Deck(profileID: english.id, name: "S01E03", parentID: show.id)
    let mine = Deck(profileID: english.id, name: "My words")
    for deck in [show, episode, mine] { library.upsert(deck) }

    func word(_ term: String, in deck: Deck, file: String) -> Entry {
        try! Data("sound".utf8).write(to: root.appending(path: file))
        var entry = Entry(profileID: english.id, deckID: deck.id, term: term, meaning: "значение")
        entry.audio = AudioClip(file: file, source: .imported, seconds: nil)
        return entry
    }
    let echo = word("echo", in: episode, file: "Media/echo.m4a")
    let shared = word("shared", in: episode, file: "Media/shared.m4a")
    var ownShared = Entry(profileID: english.id, deckID: mine.id, term: "other", meaning: "значение")
    ownShared.audio = AudioClip(file: "Media/shared.m4a", source: .imported, seconds: nil)
    for entry in [echo, shared, ownShared] { library.upsert(entry) }

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Library.json")))
    await store.load()
    store.update { $0 = library }
    await store.saveNow()
    await store.watchInbox(inbox)

    section("Removal: the files of the words that went")

    request([item("echo"), item("shared")], ms: 1_000, in: inbox)
    await store.collectInbox()
    check("the words are gone", !store.library.entries.contains { $0.term == "echo" || $0.term == "shared" })
    check("their recording is gone from Media",
          !fileManager.fileExists(atPath: root.appending(path: "Media/echo.m4a").path(percentEncoded: false)))
    check("a recording another word still uses stays",
          fileManager.fileExists(atPath: root.appending(path: "Media/shared.m4a").path(percentEncoded: false)))
}
