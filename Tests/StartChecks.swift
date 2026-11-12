import Foundation

/// The "Getting Started" block on Home (F32, stage 18a): what is kept per
/// library, when each card counts as done, and when the block is gone.
func checkStart() async {
    let root = FileManager.default.temporaryDirectory
        .appending(path: "words-start-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let suite = "words-start-checks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    // Two data folders: two libraries of their own.
    let first = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "First.json")))
    await first.load()
    let profile = first.startFirstLanguage(IntroResult(learning: .known("de"), meaningsCode: "ru"))
    let second = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Second.json")))
    await second.load()
    second.startFirstLanguage(IntroResult(learning: .known("en"), meaningsCode: "en"))
    let firstID = first.library.libraryID
    let secondID = second.library.libraryID

    section("Start — kept per library")

    let progress = StartProgress(defaults: defaults)
    check("two data folders are two libraries", firstID != secondID)
    check("nothing is hidden to begin with", progress.hidden(for: firstID).isEmpty)

    progress.hide(.ai, for: firstID)
    check("a hidden card is remembered", progress.hidden(for: firstID) == [.ai])
    check("another library begins from the beginning", progress.hidden(for: secondID).isEmpty)
    check("the key carries the library's id",
          defaults.stringArray(forKey: "start.hidden.\(firstID.uuidString)") == ["ai"])

    progress.hide(.ai, for: firstID)
    check("hiding twice keeps one mark", defaults.stringArray(forKey: StartProgress.key(for: firstID)) == ["ai"])

    progress.hide(.browser, for: secondID)
    check("each library keeps its own", progress.hidden(for: firstID) == [.ai] && progress.hidden(for: secondID) == [.browser])

    check("it survives a restart", StartProgress(defaults: UserDefaults(suiteName: suite)!).hidden(for: firstID) == [.ai])

    await first.saveNow()
    let reopened = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "First.json")))
    await reopened.load()
    check("the same file is the same library after a restart",
          progress.hidden(for: reopened.library.libraryID) == [.ai])

    defaults.set(["introduction", "ai", "nonsense"], forKey: StartProgress.key(for: firstID))
    check("a card this version does not know is skipped", progress.hidden(for: firstID) == [.ai])
    progress.hide(.words, for: firstID)
    check("and is kept when another card is hidden",
          defaults.stringArray(forKey: StartProgress.key(for: firstID)) == ["introduction", "ai", "nonsense", "words"])

    section("Start — first words")

    func facts(_ store: LibraryStore, readiness: AIReadiness = .needsSetup("API"), browser: Bool = false) -> StartFacts {
        StartFacts(library: store.library, readiness: readiness, browserConnected: browser)
    }

    check("a library straight from the introduction has no words", !facts(first).hasWords)
    check("so the words card is not done", !StartBlock.isDone(.words, facts: facts(first)))
    check("a blank word is not a word",
          first.addEntry(profileID: profile.id, term: "  ", meaning: "") == nil && !facts(first).hasWords)
    first.addEntry(profileID: profile.id, term: "das Haus", meaning: "дом")
    check("one word makes it done", StartBlock.isDone(.words, facts: facts(first)))
    check("the other library still has none", !StartBlock.isDone(.words, facts: facts(second)))

    section("Start — AI")

    check("a ready engine makes it done", StartBlock.isDone(.ai, facts: facts(second, readiness: .ready)))
    let notReady: [AIReadiness] = [
        .turnedOff, .preparing, .unsupported, .notInstalled("Qwen"), .retired("Old"), .needsSetup("API"),
    ]
    for readiness in notReady {
        check("\(readiness) is not done", !StartBlock.isDone(.ai, facts: facts(second, readiness: readiness)))
    }

    section("Start — Words EX")

    let support = root.appending(path: "Application Support")
    func makeBridge(_ name: String) -> URL {
        let folder = root.appending(path: name).appending(path: "Words.app/Contents/MacOS")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tool = folder.appending(path: "words-bridge")
        try! Data("#!/bin/sh\n".utf8).write(to: tool)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return tool
    }
    let bridge = makeBridge("here")
    let dia = BrowserConnection.known[1]
    func browser(_ bridge: URL) -> StartFacts {
        facts(second, browser: BrowserConnection.isAnyConnected(bridge: bridge, in: support))
    }

    check("no browser connected: not done", !StartBlock.isDone(.browser, facts: browser(bridge)))
    _ = try? BrowserConnection.connect([dia], bridge: bridge, in: support)
    check("one connected browser makes it done", StartBlock.isDone(.browser, facts: browser(bridge)))
    check("a file that points at another copy of Words is not done",
          !StartBlock.isDone(.browser, facts: browser(makeBridge("moved"))))
    BrowserConnection.disconnect(BrowserConnection.known, in: support)
    check("disconnected: not done again", !StartBlock.isDone(.browser, facts: browser(bridge)))

    section("Start — the block goes away")

    let nothing = StartFacts(hasWords: false, aiReady: false, browserConnected: false)
    let everything = StartFacts(hasWords: true, aiReady: true, browserConnected: true)

    check("a new library on a bare Mac shows three cards, words first",
          StartBlock.remaining(hidden: [], facts: nothing) == [.words, .ai, .browser])
    check("all done: gone", StartBlock.remaining(hidden: [], facts: everything).isEmpty)
    check("all hidden: gone", StartBlock.remaining(hidden: Set(StartStep.allCases), facts: nothing).isEmpty)
    check("some done, the rest hidden: gone",
          StartBlock.remaining(hidden: [.ai, .browser], facts: StartFacts(hasWords: true, aiReady: false, browserConnected: false)).isEmpty)
    check("a done card leaves without being hidden",
          StartBlock.remaining(hidden: [], facts: StartFacts(hasWords: true, aiReady: false, browserConnected: false)) == [.ai, .browser])
    check("a hidden card stays away when it is not done",
          StartBlock.remaining(hidden: [.words], facts: nothing) == [.ai, .browser])
    check("a library from before 2.0 is offered what it lacks",
          StartBlock.remaining(hidden: [], facts: StartFacts(hasWords: true, aiReady: true, browserConnected: false)) == [.browser])
    check("a card comes back when it is undone and was never hidden",
          StartBlock.remaining(hidden: [], facts: StartFacts(hasWords: true, aiReady: false, browserConnected: true)) == [.ai])

    // The whole way, with the real pieces.
    let whole = StartFacts(library: first.library, readiness: .ready,
                           browserConnected: BrowserConnection.isAnyConnected(bridge: bridge, in: support))
    check("words added, AI ready, browser hidden: the block is gone",
          StartBlock.remaining(hidden: StartProgress(defaults: defaults).hidden(for: firstID).union([.browser]), facts: whole).isEmpty)
}
