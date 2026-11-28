import Foundation

// Wordy's tools in a chat (F29, stage 16a): what a call to start something or
// to answer about the history comes to, which models are given the tools,
// what the chat keeps for the Start button, and the practice that button opens.

private func launchCall(_ name: String, _ arguments: [String: String] = [:]) -> WordyToolCall {
    WordyToolCall(name: name, arguments: arguments)
}

private func libraryBytes(_ library: Library) -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(library)) ?? Data()
}

func checkWordyStartPlans() {
    section("Wordy: a call to a tool becomes something to start")

    let world = readWorld()
    let pid = world.profile.id
    let before = libraryBytes(world.library)
    func reply(_ name: String, _ arguments: [String: String]) -> (text: String, start: WordyStart?, proposal: WordyProposal?) {
        WordyToolbox.reply(to: launchCall(name, arguments), profileID: pid, in: world.library, asOf: world.now)
    }

    let due = reply("start_session", ["kind": "review", "filter": "due"])
    let queueCount = world.library.queue(for: pid, asOf: world.now).count
    if case .review(let id, let deck, let title, let cards)? = due.start {
        check("a review of what is due is the ordinary review", id == pid && deck == nil && title == "Due today" && cards == queueCount && cards > 0)
    } else {
        check("a review of what is due can be started", false)
    }
    check("the model is told nothing has started yet", due.text.contains("nothing has started yet"))

    if case .review(_, let deck, _, _)? = reply("start_session", ["kind": "review", "filter": "deck", "deck": "Travel"]).start {
        check("a review of a deck is that deck's", deck == world.travel.id)
    } else {
        check("a review of a deck can be started", false)
    }

    let hard = reply("start_session", ["kind": "review", "filter": "difficult"])
    if case .practice(_, let selection)? = hard.start {
        check("difficult words are practised, not reviewed", selection.entryIDs == [world.haus.id, world.tisch.id])
    } else {
        check("difficult words can be asked for as a review", false)
    }
    check("the model is told why", hard.text.contains("Reviews follow the schedule"))

    let practice = reply("start_session", ["kind": "practice", "filter": "difficult"])
    if case .practice(let id, let selection)? = practice.start {
        check("practice of the difficult words", id == pid && selection.title == "Difficult words"
              && selection.entryIDs == [world.haus.id, world.tisch.id])
    } else {
        check("practice of the difficult words can be started", false)
    }
    check("its reply begins with what is ready", practice.text.hasPrefix("Ready:"))
    check("and its button says what and how many",
          practice.start?.buttonTitle == "Start Practice · Difficult words (2)")

    let game = reply("start_session", ["kind": "game", "filter": "deck", "deck": "Travel"])
    if case .game(_, let selection)? = game.start {
        let collection = GameVocabulary.chosen(selection, profile: world.profile, in: world.library)
        check("a game over a deck is made of its words", collection?.words.count == 3
              && collection?.id == GameVocabulary.wordyCollectionID)
    } else {
        check("a game over a deck can be started", false)
    }

    // Two words and a phrase: three to choose from, only two to play with.
    var small = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
    small.upsert(profile)
    let mini = Deck(profileID: profile.id, name: "Mini")
    small.upsert(mini)
    small.upsert(Entry(profileID: profile.id, deckID: mini.id, term: "Haus", meaning: "дом"))
    small.upsert(Entry(profileID: profile.id, deckID: mini.id, term: "Tisch", meaning: "стол"))
    var phrase = Entry(profileID: profile.id, deckID: mini.id, term: "Wie geht es dir?", meaning: "Как дела?")
    phrase.kind = .phrase
    small.upsert(phrase)
    let tooFew = WordyToolbox.reply(
        to: launchCall("start_session", ["kind": "game", "filter": "deck", "deck": "Mini"]),
        profileID: profile.id, in: small, asOf: world.now)
    check("a game with too few playable words is turned down",
          tooFew.start == nil && tooFew.text == WordyRefusal.tooFewForGame(3).explanation)

    // A word answered well an hour ago and nothing else: nothing is waiting.
    var quiet = Library()
    quiet.upsert(profile)
    let rest = Deck(profileID: profile.id, name: "Rest")
    quiet.upsert(rest)
    let sleeper = Entry(profileID: profile.id, deckID: rest.id, term: "Haus", meaning: "дом")
    quiet.upsert(sleeper)
    quiet.recordReview(entryID: sleeper.id, cardID: sleeper.cards[0].id, grade: .easy,
                       at: world.now.addingTimeInterval(-3600), using: FSRSScheduler(), seconds: 5)
    let none = WordyToolbox.reply(
        to: launchCall("start_session", ["kind": "review", "filter": "deck", "deck": "Rest"]),
        profileID: profile.id, in: quiet, asOf: world.now)
    check("a review with nothing waiting is turned down",
          none.start == nil && none.text == WordyRefusal.nothingDue.explanation)

    let stats = reply("get_statistics", ["question": "mostForgotten"])
    check("statistics answer from the history, and start nothing",
          stats.start == nil
            && stats.text == WordyStatistics.answer(.mostForgotten, library: world.library, profile: world.profile, asOf: world.now))

    check("a tool of writing only proposes", reply("add_words", ["words": "Apfel = яблоко"]).start == nil
          && reply("add_words", ["words": "Apfel = яблоко"]).proposal != nil)
    check("a tool to delete is turned down for what it is", reply("delete_word", ["word": "Haus"]).text == WordyRefusal.forbidden(.deleteWord).explanation)
    check("the schedule is not to be named",
          reply("start_session", ["kind": "review", "filter": "due", "due": "today"]).text == WordyRefusal.forbidden(.schedule).explanation)
    check("an unknown deck is said so", reply("start_session", ["kind": "practice", "filter": "deck", "deck": "Nope"]).text
          == WordyRefusal.unknownDeck("Nope").explanation)

    check("reading and starting change nothing in the library", libraryBytes(world.library) == before)
}

private let actLearner = LearnerBrief(learning: "German", meanings: "English", words: 7, knownWell: 0, streakDays: 1, isPractice: false)

@MainActor
private func freeChat(_ engine: FakeAIEngine, source: WordyToolSource?) -> CardAssistant {
    CardAssistant(entryID: nil, learner: actLearner, card: nil, picture: nil, library: [], engine: engine, actions: source)
}

@MainActor
private func askAndWait(_ assistant: CardAssistant, _ question: String) async {
    assistant.ask(question)
    await waitUntil { !assistant.isResponding }
    await Task.yield()
    await Task.yield()
}

@MainActor
private func source(_ world: ReadWorld) -> WordyToolSource {
    let library = world.library
    let now = world.now
    return WordyToolSource(
        profileID: world.profile.id, library: { library }, now: { now },
        apply: { _ in .failure(.nothingToDo) }, undo: { _ in WordyUndoResult() })
}

func checkWordyToolsOnlyForActingModels() async {
    section("Wordy: only a model that can call tools is given them")

    let world = readWorld()
    let tools = source(world)

    let acting = FakeAIEngine("a", capabilities: [.toolCalling])
    let actor = freeChat(acting, source: tools)
    await askAndWait(actor, "Drill me.")
    let first = acting.sessions.first
    check("a model with tools gets all six tools",
          first?.tools.map(\.name) == WordyTools.all.map(\.name))
    check("and is told what it can do", first?.instructions.contains(WordyToolbox.actingInstructions()) == true)
    check("with room for a long answer", first?.options.first?.maximumTokens == 1200)
    check("the chat knows it acts", actor.canAct)

    for (label, capabilities) in [("without tools", AICapabilities()), ("that only sees pictures", [AICapabilities.seesPictures])] {
        let engine = FakeAIEngine("b", capabilities: capabilities)
        let chat = freeChat(engine, source: tools)
        await askAndWait(chat, "Drill me.")
        let session = engine.sessions.first
        check("a model \(label) gets no tools", session?.tools.isEmpty == true)
        check("and is told to say it cannot", session?.instructions.contains(WordyToolbox.cannotActInstructions()) == true
              && session?.instructions.contains(WordyToolbox.actingInstructions()) == false)
        check("its answer keeps the ordinary length", session?.options.first?.maximumTokens == 500)
        check("the chat knows it cannot act", !chat.canAct)
    }

    let searcher = FakeAIEngine("s", capabilities: [.toolCalling])
    searcher.actsOverride = false
    searcher.isCloud = true
    await askAndWait(freeChat(searcher, source: tools), "Drill me.")
    let searching = searcher.sessions.first
    check("a cloud model that calls tools but does not act: the search, none of Wordy's tools",
          searching?.tools.map(\.name) == [AssistantText.searchToolName])
    check("and it is told to say it cannot", searching?.instructions.contains(WordyToolbox.cannotActInstructions()) == true
          && searching?.options.first?.maximumTokens == 500)

    let cloud = FakeAIEngine("c", capabilities: [.toolCalling])
    cloud.isCloud = true
    await askAndWait(freeChat(cloud, source: tools), "Drill me.")
    check("a cloud model has the library search and all six tools",
          cloud.sessions.first?.tools.map(\.name) == [AssistantText.searchToolName] + WordyTools.all.map(\.name))

    let bare = FakeAIEngine("d", capabilities: [.toolCalling])
    await askAndWait(freeChat(bare, source: nil), "Hello.")
    let instructions = bare.sessions.first?.instructions ?? ""
    check("a chat with nowhere to read from offers nothing",
          bare.sessions.first?.tools.isEmpty == true
            && !instructions.contains(WordyToolbox.actingInstructions())
            && !instructions.contains(WordyToolbox.cannotActInstructions()))

    check("the catalogue: 4B and 9B call tools", ["qwen35-4b", "qwen35-9b"].allSatisfy {
        LocalModel.named($0)?.capabilities.contains(.toolCalling) == true })
    check("the catalogue: 2B and Gemma do not", ["qwen35-2b", "gemma4-e4b"].allSatisfy {
        LocalModel.named($0)?.capabilities.contains(.toolCalling) == false })
}

func checkWordyToolCallInChat() async {
    section("Wordy: a tool call in a chat leaves a Start button")

    let world = readWorld()
    let before = libraryBytes(world.library)

    let engine = FakeAIEngine("e", capabilities: [.toolCalling])
    engine.scripts = [FakeScript(chunks: ["Let's go!"], toolCalls: [
        launchCall("start_session", ["kind": "practice", "filter": "difficult"])])]
    let chat = freeChat(engine, source: source(world))
    await askAndWait(chat, "Drill me on the difficult ones.")
    let answerID = chat.messages.last!.id
    if case .practice(_, let selection)? = chat.starts[answerID] {
        check("the button is under the answer, with the difficult words", selection.entryIDs == [world.haus.id, world.tisch.id])
    } else {
        check("a Start button is kept for the answer", false)
    }
    check("the model was told what is ready", engine.sessions.first?.toolOutputs.first?.hasPrefix("Ready:") == true)

    let first = chat.start(answerID)
    let second = chat.start(answerID)
    check("the button opens once", first != nil && second == nil && chat.startedIDs.contains(answerID))

    chat.startOver()
    check("starting over takes the buttons away", chat.starts.isEmpty && chat.startedIDs.isEmpty)

    let facts = FakeAIEngine("f", capabilities: [.toolCalling])
    facts.scripts = [FakeScript(chunks: ["Haus."], toolCalls: [launchCall("get_statistics", ["question": "mostForgotten"])])]
    let askedFacts = freeChat(facts, source: source(world))
    await askAndWait(askedFacts, "What do I forget most?")
    check("a question about the history is answered from it, with no button",
          facts.sessions.first?.toolOutputs.first
            == WordyStatistics.answer(.mostForgotten, library: world.library, profile: world.profile, asOf: world.now)
            && askedFacts.starts.isEmpty)

    let silent = FakeAIEngine("g", capabilities: [.toolCalling])
    silent.scripts = [FakeScript(chunks: [""], toolCalls: [launchCall("start_session", ["kind": "game", "filter": "deck", "deck": "Travel"])])]
    let quiet = freeChat(silent, source: source(world))
    await askAndWait(quiet, "Let's play.")
    let line = quiet.messages.last
    check("a model that calls the tool and says nothing is answered by the app",
          line?.isProblem == false && line?.text == quiet.starts[line?.id ?? UUID()]?.readyLine && line?.text.hasPrefix("Ready:") == true)

    let wrong = FakeAIEngine("h", capabilities: [.toolCalling])
    wrong.scripts = [FakeScript(chunks: ["I can't."], toolCalls: [launchCall("delete_word", ["word": "Haus"])])]
    let refused = freeChat(wrong, source: source(world))
    await askAndWait(refused, "Delete Haus.")
    check("a call to a tool that does not exist is not found, and starts nothing",
          wrong.sessions.first?.toolOutputs.first == "no such tool: delete_word" && refused.starts.isEmpty)

    check("none of it changed the library", libraryBytes(world.library) == before)
}

func checkChosenPractice() async {
    section("Wordy: practice over the words it picked")

    let today = moment(2026, 5, 6, 9)
    let store = LibraryStore(persistence: MemoryPersistence())
    await store.load()
    let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 10)
    for word in ["Haus", "Berg", "Fluss", "Wiese", "Brot"] {
        store.addEntry(profileID: profile.id, term: word, meaning: word.lowercased())
    }
    let entries = store.library.entries(in: profile.id)
    let picked = Array(entries.prefix(2))
    let selection = StudySelection(title: "Difficult words", entryIDs: picked.map(\.id))
    let schedulesBefore = entries.map { $0.recognitionCard?.scheduling }

    let mode = StudyMode.chosen(selection)
    let session = StudySession(profile: profile, mode: mode, store: store, now: today)
    check("only the picked words are asked", Set(session.remaining.map(\.entryID)) == Set(picked.map(\.id)))
    check("the count is theirs", session.plannedCount == session.remaining.count && session.plannedCount >= 2)
    check("it is practice, and is not kept for later", mode.isPractice && !mode.isResumable && !mode.isEndless)
    check("it is named after what was picked", mode.title == "Practice · Difficult words")
    check("it promises no intervals", session.intervalText(for: .good) == nil)

    let asked = session.current!
    session.answer(.again, at: today)
    check("a word answered Again comes round at the end", session.remaining.last == asked && !session.isFinished)
    while !session.isFinished { session.answer(.good, at: today.addingTimeInterval(60)) }
    check("the sitting ends when each has been answered", session.isFinished)
    check("nothing was rescheduled", store.library.entries(in: profile.id).map { $0.recognitionCard?.scheduling } == schedulesBefore)
    check("the answers are written down as practice",
          !store.library.reviews.isEmpty && store.library.reviews.allSatisfy(\.isPractice))
    check("no half-finished sitting is left behind",
          store.library.snapshot(profileID: profile.id, deckID: nil, mode: mode, asOf: today) == nil)

    let data = try? JSONEncoder().encode(mode)
    check("the mode survives being written and read",
          data.flatMap { try? JSONDecoder().decode(StudyMode.self, from: $0) } == mode)
    let stranger = Data(#"{"kind":"mystery"}"#.utf8)
    check("a kind this version does not know is still refused",
          (try? JSONDecoder().decode(StudyMode.self, from: stranger)) == nil)
}
