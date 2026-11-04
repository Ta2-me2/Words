import Foundation

/// A package the way Words EX sends one through the bridge: an English → Russian
/// language, a show with one episode inside it, and the words of that episode.
/// Every call is a different library, as every push is a fresh export.
private func inboxPackage(_ words: [(String, String)], episode: String, at url: URL) {
    var theirs = Library()
    let profile = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    theirs.upsert(profile)
    let show = Deck(profileID: profile.id, name: "Severance")
    let part = Deck(profileID: profile.id, name: episode, parentID: show.id)
    theirs.upsert(show)
    theirs.upsert(part)
    for (term, meaning) in words {
        theirs.upsert(Entry(profileID: profile.id, deckID: part.id, term: term, meaning: meaning))
    }
    var selection = ExportSelection()
    selection.set([.deck(show.id), .deck(part.id)], to: true)
    let plan = ExportPlan.make(from: theirs, selection: selection)
    _ = try! WordsPackage.write(plan, to: url, appVersion: "Words checks", mediaURL: { URL(fileURLWithPath: $0) })
}

/// The way the bridge finishes a package: written under `.tmp`, then renamed.
private func deliver(_ package: URL, to inbox: URL, as name: String) {
    let temporary = inbox.appending(path: "\(name).tmp")
    try! FileManager.default.copyItem(at: package, to: temporary)
    try! FileManager.default.moveItem(at: temporary, to: inbox.appending(path: name))
}

/// A disk that takes its time, so that something can arrive while it writes.
private actor SlowPersistence: LibraryPersistence {
    let inner: FileLibraryPersistence
    let delay: Duration
    private(set) var saves = 0
    private(set) var writingNow = 0
    private(set) var mostAtOnce = 0

    init(fileURL: URL, delay: Duration) {
        inner = FileLibraryPersistence(fileURL: fileURL)
        self.delay = delay
    }

    func load() async throws -> Library { try await inner.load() }

    func save(_ library: Library) async throws {
        writingNow += 1
        mostAtOnce = max(mostAtOnce, writingNow)
        try? await Task.sleep(for: delay)
        try await inner.save(library)
        saves += 1
        writingNow -= 1
    }

    nonisolated func mediaURL(for relativePath: String) -> URL { inner.mediaURL(for: relativePath) }
    func importMedia(from source: URL, as name: String) async throws -> String { try await inner.importMedia(from: source, as: name) }
    func writeMedia(_ data: Data, as name: String) async throws -> String { try await inner.writeMedia(data, as: name) }
    func readMedia(at relativePath: String) async -> Data? { await inner.readMedia(at: relativePath) }
    func removeMedia(at relativePath: String) async { await inner.removeMedia(at: relativePath) }
}

func checkInbox() async {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-inbox-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }

    let made = root.appending(path: "made", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: made, withIntermediateDirectories: true)
    let first = made.appending(path: "first.wordspack")
    let second = made.appending(path: "second.wordspack")
    inboxPackage([("apple", "яблоко"), ("run", "бежать")], episode: "S01E03", at: first)
    inboxPackage([("run", "бегать"), ("door", "дверь")], episode: "S01E04", at: second)

    section("Inbox: where it is")

    check("the inbox sits next to the library",
          LibraryLocation.inboxURL.deletingLastPathComponent() == LibraryLocation.libraryURL.deletingLastPathComponent())
    check("and is called Inbox", LibraryLocation.inboxURL.lastPathComponent == "Inbox")

    section("Inbox: order is the order of names, not of dates")

    // Written in the wrong order and dated the wrong way round: the name says
    // which was asked for first.
    let ordered = root.appending(path: "Ordered", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: ordered, withIntermediateDirectories: true)
    let late = ordered.appending(path: "1793793600500-\(UUID().uuidString.lowercased()).wordspack")
    let early = ordered.appending(path: "1793793600100-\(UUID().uuidString.lowercased()).wordspack")
    try! Data("late".utf8).write(to: late)
    try! Data("early".utf8).write(to: early)
    try! fileManager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: late.path)
    try! fileManager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2_000)], ofItemAtPath: early.path)
    check("the file with the smaller time in its name comes first, whatever its date",
          PackageInbox.pending(in: ordered).map(\.lastPathComponent) == [early.lastPathComponent, late.lastPathComponent])

    section("Inbox: two packages in a row")

    let libraryURL = root.appending(path: "Library.json")
    let inbox = root.appending(path: "Inbox", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)

    // Named so that the second sorts after the first, the way the contract
    // orders them; and one the bridge is still writing.
    deliver(second, to: inbox, as: "B-\(UUID().uuidString).wordspack")
    deliver(first, to: inbox, as: "A-\(UUID().uuidString).wordspack")
    let unfinished = inbox.appending(path: "C-\(UUID().uuidString).wordspack.tmp")
    let half = Data("PK half a package".utf8)
    try! half.write(to: unfinished)
    check("the inbox lists finished packages only, by name",
          PackageInbox.pending(in: inbox).map { String($0.lastPathComponent.prefix(1)) } == ["A", "B"])

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await store.load()
    await store.watchInbox(inbox)

    let english = store.library.profiles.filter { $0.learningCode == "en" && $0.nativeCode == "ru" }
    check("one English → Russian language is made for both", english.count == 1)
    check("both packages are in, the first one first",
          store.library.entries.map(\.term) == ["apple", "run", "door"])
    check("a word in both is there once, and keeps the first meaning",
          store.library.entries.filter { $0.term == "run" }.map(\.meaning) == ["бежать"])
    let show = store.library.decks.filter { $0.name == "Severance" && $0.parentID == nil }
    check("the show is one deck", show.count == 1)
    check("with both episodes inside it",
          Set(store.library.decks.filter { $0.parentID == show.first?.id }.map(\.name)) == ["S01E03", "S01E04"])
    check("the door went into its episode",
          store.library.entries.first { $0.term == "door" }.flatMap { store.library.deck(id: $0.deckID ?? UUID())?.name } == "S01E04")
    check("both files are gone from the inbox", PackageInbox.pending(in: inbox).isEmpty)
    check("the one still being written is left alone",
          (try? Data(contentsOf: unfinished)) == half)
    check("nothing went wrong", store.inboxFailure == nil)

    let reopened = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await reopened.load()
    check("the words are on the disk, not only in memory",
          reopened.library.entries.map(\.term) == ["apple", "run", "door"])

    section("Inbox: the same package twice")

    let before = store.library.entries.count
    let deckCount = store.library.decks.count
    deliver(first, to: inbox, as: "D-\(UUID().uuidString).wordspack")
    await store.collectInbox()
    check("the second time adds no word", store.library.entries.count == before)
    check("and no deck", store.library.decks.count == deckCount)
    check("and no language", store.library.profiles.count == english.count)
    check("its file is gone all the same", PackageInbox.pending(in: inbox).isEmpty)
    check("and it is not called a failure", store.inboxFailure == nil)

    section("Inbox: a package that does not open")

    // Looked at by a store of its own first, with nothing else in its inbox,
    // so that the file on the disk can be compared with nothing saved since.
    let saved = try! Data(contentsOf: libraryURL)
    let broken = "E-\(UUID().uuidString).wordspack"
    let entriesBefore = store.library.entries.map(\.term)
    let onlyBroken = LibraryStore(persistence: FileLibraryPersistence(fileURL: libraryURL))
    await onlyBroken.load()
    let brokenInbox = root.appending(path: "BrokenInbox", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: brokenInbox, withIntermediateDirectories: true)
    try! Data("this is not a zip".utf8).write(to: brokenInbox.appending(path: broken))
    await onlyBroken.watchInbox(brokenInbox)
    check("the library file is untouched by a broken package", (try? Data(contentsOf: libraryURL)) == saved)
    check("and so is the library in memory", onlyBroken.library.entries.map(\.term) == entriesBefore)
    check("the broken one is moved into Failed",
          fileManager.fileExists(atPath: brokenInbox.appending(path: "Failed/\(broken)").path)
          && PackageInbox.pending(in: brokenInbox).isEmpty)

    // Then in the real inbox, with a good package queued behind it.
    try! Data("this is not a zip".utf8).write(to: inbox.appending(path: broken))
    let afterBroken = made.appending(path: "after.wordspack")
    inboxPackage([("window", "окно")], episode: "S01E05", at: afterBroken)
    deliver(afterBroken, to: inbox, as: "F-\(UUID().uuidString).wordspack")

    await store.collectInbox()
    check("the broken one is in Failed",
          fileManager.fileExists(atPath: inbox.appending(path: "Failed/\(broken)").path))
    check("and not in the inbox any more", PackageInbox.pending(in: inbox).isEmpty)
    check("Home is told why", store.inboxFailure?.reason.isEmpty == false)
    check("and where the file went", store.inboxFailure?.file?.lastPathComponent == broken
          && store.inboxFailure?.file?.deletingLastPathComponent().lastPathComponent == "Failed")
    check("the package behind it still came in",
          store.library.entries.map(\.term) == entriesBefore + ["window"])

    try! Data("broken again".utf8).write(to: inbox.appending(path: broken))
    await store.collectInbox()
    check("a second broken file of the same name does not overwrite the first",
          (try? fileManager.contentsOfDirectory(atPath: inbox.appending(path: "Failed").path))?.count == 2)

    section("Inbox: a package that arrives while the library is being written")

    let slowRoot = root.appending(path: "slow", directoryHint: .isDirectory)
    let slowInbox = slowRoot.appending(path: "Inbox", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: slowRoot, withIntermediateDirectories: true)
    let slowDisk = SlowPersistence(fileURL: slowRoot.appending(path: "Library.json"), delay: .milliseconds(300))
    let slow = LibraryStore(persistence: slowDisk)
    await slow.load()
    await slow.watchInbox(slowInbox)

    slow.addProfile(name: "German", learningCode: "de", nativeCode: "en")
    let writing = Task { await slow.saveNow() }
    var waited = 0
    while slow.saveState != .saving && waited < 200 {
        await Task.yield()
        waited += 1
    }
    check("the library is being written", slow.saveState == .saving)

    deliver(first, to: slowInbox, as: "G-\(UUID().uuidString).wordspack")
    let collected = Task { await slow.collectInbox() }

    // And another while that one is going in.
    try? await Task.sleep(for: .milliseconds(50))
    deliver(second, to: slowInbox, as: "H-\(UUID().uuidString).wordspack")
    await slow.collectInbox()
    await collected.value
    await writing.value

    check("the package that came during the write is in",
          slow.library.entries.map(\.term).starts(with: ["apple", "run"]))
    check("and the one that came while it was going in",
          slow.library.entries.map(\.term) == ["apple", "run", "door"])
    check("the language written in the meantime is kept",
          slow.library.profiles.contains { $0.learningCode == "de" })
    check("no file is left behind", PackageInbox.pending(in: slowInbox).isEmpty)
    check("two writes never overlapped", await slowDisk.mostAtOnce == 1)

    let slowReopened = LibraryStore(persistence: FileLibraryPersistence(fileURL: slowRoot.appending(path: "Library.json")))
    await slowReopened.load()
    check("and all of it is on the disk",
          slowReopened.library.entries.map(\.term) == ["apple", "run", "door"]
          && slowReopened.library.profiles.contains { $0.learningCode == "de" })

    section("Inbox: watched while the app is open")

    let watched = made.appending(path: "watched.wordspack")
    inboxPackage([("chair", "стул")], episode: "S01E06", at: watched)
    deliver(watched, to: inbox, as: "W-\(UUID().uuidString).wordspack")
    var polls = 0
    while !store.library.entries.contains(where: { $0.term == "chair" }) && polls < 60 {
        try? await Task.sleep(for: .milliseconds(50))
        polls += 1
    }
    check("a package dropped into the folder comes in by itself",
          store.library.entries.contains { $0.term == "chair" })
    polls = 0
    while !PackageInbox.pending(in: inbox).isEmpty && polls < 60 {
        try? await Task.sleep(for: .milliseconds(50))
        polls += 1
    }
    check("and its file goes", PackageInbox.pending(in: inbox).isEmpty)

    section("Inbox: a library that did not open")

    let badRoot = root.appending(path: "bad", directoryHint: .isDirectory)
    let badInbox = badRoot.appending(path: "Inbox", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: badInbox, withIntermediateDirectories: true)
    try! Data("{ not json".utf8).write(to: badRoot.appending(path: "Library.json"))
    deliver(first, to: badInbox, as: "I-\(UUID().uuidString).wordspack")
    let bad = LibraryStore(persistence: FileLibraryPersistence(fileURL: badRoot.appending(path: "Library.json")))
    await bad.load()
    await bad.watchInbox(badInbox)
    check("packages wait until the library can be read",
          PackageInbox.pending(in: badInbox).count == 1 && bad.library.entries.isEmpty)
    check("and no empty library is written in its place",
          !fileManager.fileExists(atPath: badRoot.appending(path: "Library.json").path))
}
