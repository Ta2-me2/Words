import Foundation

// A language explained in itself (`en → en`), and the browser sending words to
// a language the library does not have yet.

/// A package the way Words EX sends one, for the meanings language it names.
private func samePackage(_ terms: [String], native: String, at url: URL) {
    var theirs = Library()
    let profile = LanguageProfile(name: "English", learningCode: "en", nativeCode: native)
    theirs.upsert(profile)
    let show = Deck(profileID: profile.id, name: "Severance")
    let part = Deck(profileID: profile.id, name: "S01E03", parentID: show.id)
    theirs.upsert(show)
    theirs.upsert(part)
    for term in terms {
        theirs.upsert(Entry(profileID: profile.id, deckID: part.id, term: term, meaning: "meaning of \(term)"))
    }
    var selection = ExportSelection()
    selection.set([.deck(show.id), .deck(part.id)], to: true)
    let plan = ExportPlan.make(from: theirs, selection: selection)
    _ = try! WordsPackage.write(plan, to: url, appVersion: "Words checks", mediaURL: { URL(fileURLWithPath: $0) })
}

private func removeRequest(_ items: [[String: String]], ms: Int, in inbox: URL) {
    let body = try! JSONSerialization.data(withJSONObject: ["v": 1, "items": items] as [String: Any])
    let name = "\(String(format: "%013ld", ms))-\(UUID().uuidString.lowercased()).wordsremove"
    let temporary = inbox.appending(path: "\(name).tmp")
    try! body.write(to: temporary)
    try! FileManager.default.moveItem(at: temporary, to: inbox.appending(path: name))
}

private func removeItem(_ term: String, native: String) -> [String: String] {
    ["learningCode": "en", "nativeCode": native, "deck": "Severance › S01E03", "term": term]
}

func checkSameLanguagePair() async {
    section("A language explained in itself")

    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-same-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let libraryURL = root.appending(path: "Library.json")

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await store.load()
    let profile = store.addProfile(name: "English", learningCode: "en", nativeCode: "en", dailyNewLimit: 10)
    for (term, meaning) in [("ajar", "slightly open"), ("brisk", "quick"), ("dusk", "evening twilight")] {
        store.addEntry(profileID: profile.id, term: term, meaning: meaning)
    }
    await store.saveNow()
    check("an English → English language is made",
          store.library.profiles.count == 1
              && store.library.profiles[0].learningCode == "en" && store.library.profiles[0].nativeCode == "en")

    let reopened = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await reopened.load()
    check("and is saved and read back, with its words",
          reopened.library.profiles.count == 1
              && reopened.library.profiles[0].learningCode == "en" && reopened.library.profiles[0].nativeCode == "en"
              && reopened.library.entries(in: profile.id).count == 3)
    let name = LanguageCatalog.name(for: "en")
    check("its pair reads as the language twice", profile.languagePair == "\(name) → \(name)")

    let today = moment(2026, 5, 6, 9)
    let session = StudySession(profile: profile, mode: .scheduled, store: reopened, now: today)
    check("a review is planned on it", session.plannedCount == 3)
    session.answer(.good, at: today)
    check("and an answer is written down against it",
          reopened.library.reviews.count == 1 && reopened.library.reviews[0].profileID == profile.id)

    let prompt = ListPrompt.standard(learning: "en", native: "en")
    check("the prompt for an AI is written for it", !prompt.isEmpty && prompt.contains("in English"))
}

func checkSameLanguageFromBrowser() async {
    section("Inbox: a package for a language that is not here yet")

    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-same-inbox-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }
    let inbox = root.appending(path: "Inbox", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
    let made = root.appending(path: "made", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: made, withIntermediateDirectories: true)
    let libraryURL = root.appending(path: "Library.json")

    var library = Library()
    let russian = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    library.upsert(russian)
    let door = Entry(profileID: russian.id, term: "door", meaning: "дверь")
    library.upsert(door)

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await store.load()
    store.update { $0 = library }
    await store.saveNow()
    await store.watchInbox(inbox)

    func inEnglish() -> [LanguageProfile] {
        store.library.profiles.filter { $0.learningCode == "en" && $0.nativeCode == "en" }
    }
    func terms(in profile: LanguageProfile) -> Set<String> {
        Set(store.library.entries(in: profile.id).map(\.term))
    }

    let package = made.appending(path: "same.wordspack")
    samePackage(["ajar", "run"], native: "en", at: package)
    deliver(package, to: inbox, as: "A-\(UUID().uuidString).wordspack")
    await store.collectInbox()

    check("one English → English language is made, called English",
          inEnglish().count == 1 && inEnglish().first?.name == "English")
    check("the English → Russian one is still there with its one word",
          store.library.profiles.count == 2 && terms(in: russian) == ["door"])
    if let same = inEnglish().first {
        let episode = store.library.decks(in: same.id).first { $0.name == "S01E03" }
        check("the words went into it, into their episode",
              terms(in: same) == ["ajar", "run"]
                  && store.library.entries(in: same.id).allSatisfy { $0.deckID == episode?.id })
    } else {
        check("the words went into it, into their episode", false)
    }
    check("nothing failed and nothing is left waiting",
          store.inboxFailure == nil && PackageInbox.pending(in: inbox).isEmpty
              && ((try? fileManager.contentsOfDirectory(atPath: PackageInbox.failedFolder(in: inbox).path)) ?? []).isEmpty)

    deliver(package, to: inbox, as: "B-\(UUID().uuidString).wordspack")
    await store.collectInbox()
    check("the same package again makes no second language and adds no word",
          store.library.profiles.count == 2 && inEnglish().first.map { terms(in: $0).count } == 2)

    section("Opening a package by hand: where its language goes")

    let theirs = LanguageProfile(name: "English", learningCode: "en", nativeCode: "en")
    var onlyRussian = Library()
    onlyRussian.upsert(russian)
    check("with no such pair here it is a new language",
          PackageImport.suggestedDestination(for: theirs, in: onlyRussian) == .newLanguage)
    if let same = inEnglish().first {
        check("with the pair here it is that language",
              PackageImport.suggestedDestination(for: theirs, in: store.library) == .existing(same.id))
    } else {
        check("with the pair here it is that language", false)
    }

    section("Removal: English explained in English")

    removeRequest([removeItem("run", native: "en")], ms: 1_793_793_600_100, in: inbox)
    await store.collectInbox()
    check("a word is taken back from the English → English language",
          inEnglish().first.map { terms(in: $0) } == ["ajar"])

    // The same deck path and word in the other language: a request for one
    // pair must not reach into the other.
    var other = store.library
    let show = Deck(profileID: russian.id, name: "Severance")
    let part = Deck(profileID: russian.id, name: "S01E03", parentID: show.id)
    other.upsert(show)
    other.upsert(part)
    other.upsert(Entry(profileID: russian.id, deckID: part.id, term: "run", meaning: "бежать"))
    store.update { $0 = other }
    await store.saveNow()

    removeRequest([removeItem("ajar", native: "en"), removeItem("run", native: "en")],
                  ms: 1_793_793_600_200, in: inbox)
    await store.collectInbox()
    check("and does not reach the English → Russian one",
          terms(in: russian).contains("run"))
    check("the word asked for in its own language is gone",
          inEnglish().first.map { terms(in: $0).isEmpty } == true)
}
