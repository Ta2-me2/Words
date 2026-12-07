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

    defaults.set(["later", "ai", "nonsense"], forKey: StartProgress.key(for: firstID))
    check("a card this version does not know is skipped", progress.hidden(for: firstID) == [.ai])
    progress.hide(.words, for: firstID)
    check("and is kept when another card is hidden",
          defaults.stringArray(forKey: StartProgress.key(for: firstID)) == ["later", "ai", "nonsense", "words"])

    section("Start — first words")

    func facts(_ store: LibraryStore, readiness: AIReadiness = .needsSetup("API"), browser: Bool = false) -> StartFacts {
        StartFacts(library: store.library, readiness: readiness, introduced: false, browserConnected: browser)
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

    let nothing = StartFacts(hasWords: false, aiReady: false, introduced: false, browserConnected: false)
    let everything = StartFacts(hasWords: true, aiReady: true, introduced: true, browserConnected: true)

    check("a new library on a bare Mac shows four cards, words first",
          StartBlock.remaining(hidden: [], facts: nothing) == [.words, .ai, .introduction, .browser])
    check("all done: gone", StartBlock.remaining(hidden: [], facts: everything).isEmpty)
    check("all hidden: gone", StartBlock.remaining(hidden: Set(StartStep.allCases), facts: nothing).isEmpty)
    check("some done, the rest hidden: gone",
          StartBlock.remaining(hidden: [.ai, .introduction, .browser], facts: StartFacts(hasWords: true, aiReady: false, introduced: false, browserConnected: false)).isEmpty)
    check("a done card leaves without being hidden",
          StartBlock.remaining(hidden: [], facts: StartFacts(hasWords: true, aiReady: false, introduced: false, browserConnected: false)) == [.ai, .introduction, .browser])
    check("a hidden card stays away when it is not done",
          StartBlock.remaining(hidden: [.words], facts: nothing) == [.ai, .introduction, .browser])
    check("a library from before 2.0 is offered what it lacks",
          StartBlock.remaining(hidden: [], facts: StartFacts(hasWords: true, aiReady: true, introduced: true, browserConnected: false)) == [.browser])
    check("a card comes back when it is undone and was never hidden",
          StartBlock.remaining(hidden: [], facts: StartFacts(hasWords: true, aiReady: false, introduced: true, browserConnected: true)) == [.ai])

    // The whole way, with the real pieces.
    let whole = StartFacts(library: first.library, readiness: .ready, introduced: true,
                           browserConnected: BrowserConnection.isAnyConnected(bridge: bridge, in: support))
    check("words added, AI ready, browser hidden: the block is gone",
          StartBlock.remaining(hidden: StartProgress(defaults: defaults).hidden(for: firstID).union([.browser]), facts: whole).isEmpty)
}

/// Stage 18b: the introduction's answers become limits and facts, and the
/// starter deck never repeats a word that is already here.
func checkStartIntroduction() async {
    let root = FileManager.default.temporaryDirectory
        .appending(path: "words-introduction-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let suite = "words-introduction-checks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let progress = StartProgress(defaults: defaults)

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Library.json")))
    await store.load()
    let german = store.startFirstLanguage(IntroResult(learning: .known("de"), meaningsCode: "en"))
    let memory = MemoryStore(root: root)
    await memory.load()
    let libraryID = store.library.libraryID

    section("Introduction — minutes become the new-word limit")

    check("5, 10, 20 and 30 minutes are 5, 10, 20 and 30 new words",
          DailyMinutes.allCases.map(\.newLimit) == [5, 10, 20, 30])
    var weekly = german
    weekly.weekdayNewLimit = 3
    weekly.weekendNewLimit = 40
    weekly.dailyReviewLimit = 77
    let fitted = IntroductionAnswers(minutes: .five).applied(to: weekly)
    check("the limit is for every day", fitted.dailyNewLimit == 5 && fitted.weekdayNewLimit == nil && fitted.weekendNewLimit == nil)
    let monday = Date(timeIntervalSince1970: 1_793_620_800), saturday = monday.addingTimeInterval(5 * 86_400)
    check("on a weekday and at the weekend alike",
          fitted.newLimit(on: monday, calendar: .current) == 5 && fitted.newLimit(on: saturday, calendar: .current) == 5)
    check("the review limit is left as it was", fitted.dailyReviewLimit == 77)
    check("nothing else about the language changes",
          fitted.name == weekly.name && fitted.desiredRetention == weekly.desiredRetention && fitted.studyDirection == weekly.studyDirection)

    section("Introduction — the facts Wordy remembers")

    let travel = IntroductionAnswers(goal: .travel, level: .a2, minutes: .twenty)
    check("goal, level and minutes, in English, about the language",
          travel.facts(languageCode: "de") == [
              "Learning German for travel.",
              "German level: Elementary (A2).",
              "Has about 20 minutes a day for German.",
          ])
    let own = IntroductionAnswers(goal: .work, ownGoal: "  reading Kafka\nin the original ", level: .c1, minutes: .thirty)
    check("the learner's own goal wins, on one line", own.facts(languageCode: "de").first == "Learning German for reading Kafka in the original.")
    let aimless = IntroductionAnswers(goal: nil, level: .b1, minutes: .ten)
    check("no goal: no fact about it", aimless.facts(languageCode: "de").count == 2)
    check("every fact fits in memory",
          IntroductionAnswers(goal: nil, ownGoal: String(repeating: "x", count: 500)).facts(languageCode: "de")
              .allSatisfy { WordyMemory.tidy($0).count <= WordyMemory.maxTextLength })

    section("Introduction — written into the library and the memory")

    check("not introduced to begin with", !progress.isIntroduced(libraryID))
    check("an unknown language is refused",
          !store.introduce(travel, profileID: UUID(), memory: memory, progress: progress) && !progress.isIntroduced(libraryID))
    check("the answers are taken", store.introduce(travel, profileID: german.id, memory: memory, progress: progress))
    check("the profile has the limit", store.library.profile(id: german.id)?.dailyNewLimit == 20)
    let remembered = memory.memory.facts
    check("three facts, in the language's section, from the introduction",
          remembered.count == 3 && remembered.allSatisfy { $0.profileID == german.id && $0.source == .introduction && $0.chatID == nil })
    check("the model is told them", Set(memory.facts(for: german.id).map(\.text)) == Set(travel.facts(languageCode: "de")))
    check("the card is done", progress.isIntroduced(libraryID)
          && StartBlock.isDone(.introduction, facts: StartFacts(library: store.library, readiness: .preparing, introduced: progress.isIntroduced(libraryID), browserConnected: false)))
    check("another library is not introduced", !progress.isIntroduced(UUID()))
    check("the level and the goal are kept for the starter deck",
          progress.answers(for: german.id)?.level == .a2 && progress.answers(for: german.id)?.goal == "travel"
              && progress.answers(for: UUID()) == nil)

    let mine = memory.remember("Prefers British spelling", profileID: german.id, source: .learner, chatID: nil)
    store.introduce(IntroductionAnswers(goal: .work, level: .b1, minutes: .five), profileID: german.id, memory: memory, progress: progress)
    let after = memory.memory.facts
    check("answering again replaces the introduction's facts",
          Set(after.filter { $0.source == .introduction }.map(\.text)) == [
              "Learning German for work.", "German level: Intermediate (B1).", "Has about 5 minutes a day for German.",
          ])
    check("and leaves the learner's own", after.contains { $0.id == mine?.id })
    check("the limit follows", store.library.profile(id: german.id)?.dailyNewLimit == 5)

    memory.setOn(false)
    memory.forgetAll()
    store.introduce(travel, profileID: german.id, memory: memory, progress: progress)
    check("memory off: the limit is set and nothing is remembered",
          store.library.profile(id: german.id)?.dailyNewLimit == 20 && memory.memory.facts.isEmpty)

    section("Starter deck — the request")

    let profile = store.library.profile(id: german.id)!
    store.addEntry(profileID: german.id, term: "Haus", meaning: "house", gender: .neuter)
    store.addEntry(profileID: german.id, term: "Wasser", meaning: "water", gender: .neuter, example: "Ich trinke Wasser.")
    let ask = StarterDeck.request(level: .a2, goal: "travel", profile: profile, existing: store.library.entries(in: german.id))
    check("it asks for twenty words of the level", ask.contains("Write 20 German words") && ask.contains("A2"))
    check("for the goal", ask.contains("for travel"))
    check("and names the words already here", ask.contains("Haus") && ask.contains("Wasser"))
    check("no goal and no words: neither is mentioned",
          !StarterDeck.request(level: .a1, goal: nil, profile: profile, existing: []).contains("already has"))
    check("the format is the one A List reads", StarterDeck.instructions(for: profile) == ListPrompt.standard(for: profile))

    section("Starter deck — no word twice")

    let answer = """
    Here are your words:

    Haus;house;n;Das Haus ist groß.;The house is big.
    der Bahnhof;station;Wo ist der Bahnhof?;Where is the station?
    wasser;water;n;Wasser ist kalt.;Water is cold.
    Zug;train;m;Der Zug kommt.;The train is coming.
    Bahnhof;railway station
    Fahrkarte;ticket;f;[ˈfaːɐ̯ˌkaʁtə];Ich brauche eine Fahrkarte.;I need a ticket.
    """
    let before = store.library
    guard case .success(let proposal) = StarterDeck.proposal(from: answer, profile: profile, in: store.library) else {
        check("the answer becomes a card", false)
        return
    }
    check("only the words that are not here are new", proposal.newEntries.map(\.term) == ["Bahnhof", "Zug", "Fahrkarte"])
    check("a word of the library is not among them, whatever its case",
          !proposal.newEntries.contains { ["haus", "wasser"].contains($0.term.lowercased()) })
    check("a word listed twice is added once", proposal.newEntries.filter { $0.term == "Bahnhof" }.count == 1)
    check("gender comes from the article or from its column",
          proposal.newEntries.map(\.gender) == [.masculine, .masculine, .feminine])
    check("the transcription and the example are read",
          proposal.newEntries.last?.transcription == "ˈfaːɐ̯ˌkaʁtə" && proposal.newEntries.last?.example == "Ich brauche eine Fahrkarte.")
    check("they go into a deck of their own", proposal.newDeck?.name == StarterDeck.deckName
          && proposal.newEntries.allSatisfy { $0.deckID == proposal.newDeck?.id })
    check("the words already here are not touched by the card", proposal.fills.isEmpty && proposal.edits.isEmpty)
    check("proposing writes nothing", store.library.entries == before.entries && store.library.decks == before.decks)

    guard case .success(let receipt) = store.applyWordy(proposal) else {
        check("Apply writes the card", false)
        return
    }
    let terms = store.library.entries(in: german.id).map { Sameness.wordKey($0.term) }
    check("after Apply every word is there once", terms.count == 5 && Set(terms).count == 5)
    check("the old words are as they were",
          store.library.entries(in: german.id).first { $0.term == "Haus" } == before.entries.first { $0.term == "Haus" }
              && store.library.entries(in: german.id).first { $0.term == "Wasser" }?.example == "Ich trinke Wasser.")
    check("the new words are marked as Wordy's (F30)",
          store.library.entries(in: german.id).filter { $0.deckID == proposal.newDeck?.id }.allSatisfy { $0.aiWritten.contains(.term) && $0.aiWritten.contains(.meaning) })
    check("the same answer again has nothing new",
          StarterDeck.proposal(from: answer, profile: profile, in: store.library) == .failure(.nothingNew))
    store.undoWordy(receipt)
    check("Undo takes the deck and its words away", store.library.entries(in: german.id).count == 2 && store.library.decks(in: german.id).isEmpty)

    check("an answer that is not a list is said to be unreadable",
          StarterDeck.proposal(from: "Sure! I would be happy to help.", profile: profile, in: store.library) == .failure(.unreadable))
    let many = (1...40).map { "Wort\($0);word \($0)" }.joined(separator: "\n")
    if case .success(let big) = StarterDeck.proposal(from: many, profile: profile, in: store.library) {
        check("never more than twenty", big.newEntries.count == StarterDeck.wordCount)
    } else {
        check("never more than twenty", false)
    }

    section("Starter deck — asked of the engine")

    let engine = FakeAIEngine()
    engine.scripts = [FakeScript(chunks: ["Zug;tr", "Zug;train;m"])]
    let session = engine.makeSession(instructions: StarterDeck.instructions(for: profile), tools: [])
    let written = try? await StarterDeck.write(level: .a1, goal: nil, profile: profile, existing: [], with: session)
    check("the whole answer comes back", written == "Zug;train;m")
    check("with no tools, so any ready engine can write it", engine.sessions.first?.tools.isEmpty == true)
    check("the prompt is the request", engine.prompts.first?.text == StarterDeck.request(level: .a1, goal: nil, profile: profile, existing: []))
    engine.scripts = [FakeScript(chunks: [], failure: .noNetwork)]
    var failure: AIFailure?
    do { _ = try await StarterDeck.write(level: .a1, goal: nil, profile: profile, existing: [], with: engine.makeSession(instructions: "", tools: [])) }
    catch { failure = error as? AIFailure }
    check("a failure is the engine's own", failure == .noNetwork)
}

/// Home and Statistics before there is anything to count (stage 25i3,
/// DECISIONS 216): This Week from the first answer in the library, Activity
/// from the first in the language, and an empty Statistics that offers the
/// next step.
func checkFirstAnswers() {
    let day = moment(2026, 3, 12, 9)
    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    let french = LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")
    library.upsert(german)
    library.upsert(french)
    let haus = Entry(profileID: german.id, term: "Haus", meaning: "house")
    library.upsert(haus)

    func answer(_ profile: LanguageProfile, _ entry: Entry, practice: Bool = false) -> ReviewRecord {
        ReviewRecord(
            profileID: profile.id, entryID: entry.id, cardID: entry.cards[0].id,
            reviewedAt: day, grade: .good, stageBefore: .new, stageAfter: .learning,
            intervalBeforeDays: 0, intervalAfterDays: 0, dueAfter: nil, isPractice: practice
        )
    }
    func panels(_ profile: LanguageProfile) -> HomeData.Panels {
        HomeData.snapshot(in: library, profile: profile, now: day).panels
    }
    func blank(_ profile: LanguageProfile) -> StatisticsData.Blank? {
        StatisticsData.Blank(
            summary: StatisticsData.snapshot(in: library, profileID: profile.id, now: day).summary,
            counts: library.counts(for: profile.id, asOf: day)
        )
    }

    section("Home before the first answer")

    check("no week before any answer", !panels(german).week)
    check("and no activity", !panels(german).activity)

    section("Statistics with nothing to count")

    check("a language without words offers Add Words", blank(french) == .addWords)
    check("words without answers offer Start Review", blank(german) == .startReview)

    var waiting = library
    var profile = german
    profile.dailyNewLimit = 0
    waiting.upsert(profile)
    check("words, no answers and nothing for today: no button",
          StatisticsData.Blank(
              summary: StatisticsData.snapshot(in: waiting, profileID: german.id, now: day).summary,
              counts: waiting.counts(for: german.id, asOf: day)
          ) == .waiting)

    section("Home after the first answer")

    library.reviews.append(answer(german, haus, practice: true))
    check("practice starts the week: the streak counts it", panels(german).week)
    check("but not the activity, which does not count practice", !panels(german).activity)
    check("and Statistics still has nothing to count", blank(german) == .startReview)

    library.reviews.append(answer(german, haus))
    check("a review shows the activity", panels(german).activity)
    check("and Statistics is the statistics", blank(german) == nil)

    check("a second language has the week from the first", panels(french).week)
    check("but its own empty activity is not shown", !panels(french).activity)
}
