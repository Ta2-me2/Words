import Foundation

// Wordy's changes in a chat (F29, F30, stage 16b): several calls of one answer
// come to one card; Apply and Undo from the chat go through the core of
// stage 15a; the receipt lives in the chat file and survives a restart.

private func applyBytes(_ library: Library) -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(library)) ?? Data()
}

private func applyRoot(_ name: String) -> URL {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func applyCall(_ name: String, _ arguments: [String: String]) -> WordyToolCall {
    WordyToolCall(name: name, arguments: arguments)
}

/// A proposal made the way a tool call makes it.
private func proposed(_ call: WordyToolCall, in world: ReadWorld) -> WordyProposal? {
    WordyToolbox.reply(to: call, profileID: world.profile.id, in: world.library, asOf: world.now).proposal
}

// MARK: - Combining

func checkWordyCombine() {
    section("Wordy: the calls of one answer come to one card")

    let world = readWorld()
    let pid = world.profile.id
    let before = applyBytes(world.library)

    func edit(_ word: String, _ field: String, _ value: String) -> WordyProposal? {
        proposed(applyCall("edit_word", ["word": word, "field": field, "value": value]), in: world)
    }
    func add(_ words: String, deck: String? = nil) -> WordyProposal? {
        var arguments = ["words": words]
        if let deck { arguments["deck"] = deck }
        return proposed(applyCall("add_words", arguments), in: world)
    }
    func settings(_ arguments: [String: String]) -> WordyProposal? {
        proposed(applyCall("change_study_settings", arguments), in: world)
    }

    if let a = edit("Tisch", "note", "x"), let b = edit("Brot", "note", "y"),
       case .success(let both) = WordyChanges.combine(a, b) {
        check("edits of two words are on one card", both.edits.count == 2)
    } else {
        check("edits of two words can be combined", false)
    }

    if let a = edit("Tisch", "note", "x"), let b = edit("Tisch", "note", "y"),
       case .success(let one) = WordyChanges.combine(a, b) {
        check("the same field twice is one change, from the first before to the last after",
              one.edits.count == 1 && one.edits[0].before == "" && one.edits[0].after == "y")
    } else {
        check("the same field twice can be combined", false)
    }

    // The second call, worked out after the first was written, puts it back.
    if let a = edit("Haus", "example", "Neu.") {
        var back = a
        back.edits = a.edits.map { change in
            var put = change
            put.before = change.after
            put.after = change.before
            return put
        }
        if case .failure(let refusal) = WordyChanges.combine(a, back) {
            check("a change put back is no change", refusal == .nothingToDo)
        } else {
            check("a change put back is refused as nothing to do", false)
        }
    } else {
        check("a change can be proposed", false)
    }

    if let a = add("Flughafen = аэропорт", deck: "Airport2"),
       let b = add("Flughafen = х; Koffer = чемодан", deck: "airport2"),
       case .success(let merged) = WordyChanges.combine(a, b) {
        check("two lists for one new deck make one deck", merged.newDeck?.id == a.newDeck?.id)
        check("with each word once", merged.newEntries.map(\.term) == ["Flughafen", "Koffer"]
              && merged.skipped.contains { $0.reason == .repeated })
        check("all in the one deck", merged.newEntries.allSatisfy { $0.deckID == a.newDeck?.id })
    } else {
        check("two lists for one new deck can be combined", false)
    }

    if let a = add("Flughafen = аэропорт", deck: "North"), let b = add("Koffer = чемодан", deck: "South"),
       case .failure(let refusal) = WordyChanges.combine(a, b) {
        check("lists for two decks are turned down", refusal == .oneDeckPerCard)
    } else {
        check("lists for two decks are refused", false)
    }

    if let a = settings(["newPerDay": "5", "days": "weekdays"]), let b = settings(["retention": "85"]),
       case .success(let merged) = WordyChanges.combine(a, b) {
        check("two settings calls make one change of both",
              merged.settingsAfter?.weekdayNewLimit == 5 && merged.settingsAfter?.desiredRetention == 0.85
                && merged.settingsBefore?.weekdayNewLimit == nil)
    } else {
        check("two settings calls can be combined", false)
    }

    if let a = edit("Tisch", "note", "x") {
        var other = a
        other.profileID = UUID()
        if case .failure(let refusal) = WordyChanges.combine(a, other) {
            check("another language's changes are not joined", refusal == .unknownLanguage)
        } else {
            check("another language's changes are refused", false)
        }
    }

    check("combining writes nothing", applyBytes(world.library) == before)
    _ = pid
}

// MARK: - Words on the card

func checkWordyCardText() {
    section("Wordy: the words on the card")

    let world = readWorld()
    var library = world.library

    guard let add = proposed(applyCall("add_words", [
            "deck": "Gates",
            "words": "Koffer = чемодан; Zoll = таможня; Pass = паспорт; Tisch = стол = Der Tisch ist neu. = Стол новый.; Haus = дом = Das Haus. = Дом.",
        ]), in: world),
        let edit = proposed(applyCall("edit_word", ["word": "Brot", "field": "note", "value": "Essen"]), in: world),
        let tune = proposed(applyCall("change_study_settings", ["newPerDay": "5", "days": "weekdays"]), in: world),
        case .success(let first) = WordyChanges.combine(add, edit),
        case .success(let card) = WordyChanges.combine(first, tune)
    else {
        check("a card of three calls can be made", false)
        return
    }

    let sections = WordyCard.sections(for: card, in: library)
    check("sections in order, none empty", sections.map(\.title) == [
        "New deck “Gates”", "3 new words", "Examples for words you have",
        "Already in your library", "Changes", "Study settings",
    ])
    check("new words as word — meaning", sections[1].rows.first == "Koffer — чемодан" && sections[1].rows.count == 3)
    check("an example for a word that has none", sections[2].rows == ["Tisch — “Der Tisch ist neu.”"])
    check("a word that needs nothing is named", sections[3].rows == ["Haus"])
    check("a change says what it was and what it is",
          sections[4].rows.count == 1 && sections[4].rows[0].contains("Brot") && sections[4].rows[0].contains("“Essen”"))
    check("a setting says from what to what",
          sections[5].rows == ["New words a day on weekdays: as usual → 5"])

    check("a card of nothing has no sections", WordyCard.sections(for: WordyProposal(profileID: world.profile.id), in: library).isEmpty)

    if case .success(let receipt) = WordyChanges.apply(card, to: &library, at: world.now) {
        check("the applied line counts what was done",
              WordyCard.appliedLine(receipt, in: library) == "Applied · 3 new words in “Gates” · 1 example · 1 change · study settings")
    } else {
        check("the card can be applied", false)
    }

    check("an undo that left nothing says just that", WordyCard.undoneLine(kept: []) == "Undone")
    check("an undo that left something names it", WordyCard.undoneLine(kept: ["Koffer"]).contains("except: Koffer"))
}

// MARK: - What the model is told

func checkWordyWritingReplies() {
    section("Wordy: writing tools only propose")

    let world = readWorld()
    let before = applyBytes(world.library)
    func reply(_ name: String, _ arguments: [String: String]) -> (text: String, start: WordyStart?, proposal: WordyProposal?) {
        WordyToolbox.reply(to: applyCall(name, arguments), profileID: world.profile.id, in: world.library, asOf: world.now)
    }

    for (name, arguments) in [
        ("add_words", ["words": "Koffer = чемодан"]),
        ("edit_word", ["word": "Tisch", "field": "note", "value": "x"]),
        ("change_study_settings", ["newPerDay": "5"]),
    ] {
        let answer = reply(name, arguments)
        check("\(name) gives a proposal and says nothing has changed",
              answer.proposal != nil && answer.start == nil && answer.text.contains("nothing has changed yet"))
    }

    let fill = reply("fill_missing", ["field": "example"])
    check("fill_missing lists the words and says how to write them",
          fill.proposal == nil && fill.text.contains("Tisch = стол") && fill.text.contains("add_words"))
    let pronunciation = reply("fill_missing", ["field": "transcription"])
    check("a missing pronunciation is written with edit_word",
          pronunciation.text.contains("edit_word") && pronunciation.text.contains("a pronunciation"))

    check("a tool to delete is turned down for what it is",
          reply("delete_word", ["word": "Haus"]).text == WordyRefusal.forbidden(.deleteWord).explanation)
    check("the schedule is not to be named",
          reply("edit_word", ["word": "Haus", "field": "due", "value": "x"]).text == WordyRefusal.forbidden(.schedule).explanation)
    check("a proposal that changes nothing is said so",
          reply("edit_word", ["word": "Haus", "field": "example", "value": "Das Haus ist alt."]).text
            == WordyRefusal.nothingToDo.explanation)

    check("all six tools are described to a model", WordyToolbox.offered == WordyTools.all.map(\.name) && WordyToolbox.offered.count == 6)
    check("the instructions name the card", WordyToolbox.actingInstructions().contains("Apply")
          && WordyToolbox.actingInstructions().contains("add_words") && WordyToolbox.actingInstructions().contains("fill_missing"))

    check("none of it changed the library", applyBytes(world.library) == before)
}

// MARK: - The chat file

func checkChatChangeMarks() {
    section("The chat file keeps applied cards")

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let receipt = WordyReceipt(
        id: UUID(), profileID: UUID(), appliedAt: moment(2026, 11, 12),
        createdDeckID: UUID(), createdEntryIDs: [UUID()],
        fieldChanges: [WordyFieldChange(entryID: UUID(), term: "Haus", field: .note, before: "", after: "x", wasMarked: false)],
        settingsBefore: nil, settingsAfter: nil)
    let mark = WordyChangeMark(messageID: UUID(), receipt: receipt, undoneAt: moment(2026, 11, 13), kept: ["Haus"])
    var chat = Chat(origin: .free, createdAt: moment(2026, 11, 12), updatedAt: moment(2026, 11, 12))
    chat.changeMarks = [mark]

    let data = try! encoder.encode(chat)
    let back = try! decoder.decode(Chat.self, from: data)
    check("a card survives being written and read", back.changeMarks == [mark])
    check("the chat format stays 1", back.format == 1 && Chat.currentFormat == 1)

    var object = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    object["changeMarks"] = nil
    let older = try! decoder.decode(Chat.self, from: JSONSerialization.data(withJSONObject: object))
    check("a chat from before has no cards", older.changeMarks.isEmpty)

    var bare = try! JSONSerialization.jsonObject(with: encoder.encode(mark)) as! [String: Any]
    bare["kept"] = nil
    bare["undoneAt"] = nil
    let plain = try! decoder.decode(WordyChangeMark.self, from: JSONSerialization.data(withJSONObject: bare))
    check("a card without what was left or when it was undone reads", plain.kept.isEmpty && plain.undoneAt == nil)

    check("starting over takes the cards out of the new chat", chat.restarted().changeMarks.isEmpty)
}

// MARK: - Apply and Undo in a chat

private let applyLearner = LearnerBrief(learning: "German", meanings: "Russian", words: 3, knownWell: 0, streakDays: 1, isPractice: false)

@MainActor
private func askNow(_ assistant: CardAssistant, _ question: String) async {
    assistant.ask(question)
    await waitUntil { !assistant.isResponding }
    await Task.yield()
    await Task.yield()
}

func checkWordyApplyInChat() async {
    section("Wordy: Apply and Undo from a chat")

    var gregorian = Calendar(identifier: .gregorian)
    gregorian.locale = Locale(identifier: "en_US")
    let monday = gregorian.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 9))!
    let saturday = gregorian.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 9))!
    let now = moment(2026, 11, 10, 9)

    let store = LibraryStore(persistence: MemoryPersistence())
    await store.load()
    let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "ru", dailyNewLimit: 10)
    let travel = store.addDeck(profileID: profile.id, name: "Travel")
    store.addEntry(profileID: profile.id, deckID: travel?.id, term: "Haus", meaning: "дом",
                   example: "Das Haus ist alt.", exampleTranslation: "Дом старый.")
    store.addEntry(profileID: profile.id, term: "Tisch", meaning: "стол")
    store.addEntry(profileID: profile.id, term: "Brot", meaning: "хлеб")
    func entry(_ term: String) -> Entry? { store.library.entries(in: profile.id).first { $0.term == term } }

    let root = applyRoot("wordy-apply")
    defer { try? FileManager.default.removeItem(at: root) }
    let chats = ChatStore(root: root)
    let source = WordyToolSource(profileID: profile.id, store: store, now: { now })

    let engine = FakeAIEngine("apply", capabilities: [.toolCalling])
    let airport = "Flughafen = аэропорт = Der Flughafen ist groß. = Аэропорт большой.; Tisch = стол = Der Tisch ist neu. = Стол новый."
    engine.scripts = [
        // 1: one answer, three calls.
        FakeScript(chunks: ["Here is my plan."], toolCalls: [
            applyCall("add_words", ["deck": "Airport", "words": airport]),
            applyCall("edit_word", ["word": "Brot", "field": "note", "value": "Essen"]),
        ]),
        // 2: a card the learner turns down.
        FakeScript(chunks: ["Maybe this."], toolCalls: [applyCall("edit_word", ["word": "Haus", "field": "note", "value": "Wohnung"])]),
        // 3: settings.
        FakeScript(chunks: ["Fewer."], toolCalls: [applyCall("change_study_settings", ["newPerDay": "5", "days": "weekdays"])]),
        // 4: a word that is then studied.
        FakeScript(chunks: ["One more."], toolCalls: [applyCall("add_words", ["words": "Koffer = чемодан"])]),
        // 5: the learner edits first.
        FakeScript(chunks: ["A note."], toolCalls: [applyCall("edit_word", ["word": "Haus", "field": "note", "value": "Wohnung"])]),
        // 6: two decks in one answer.
        FakeScript(chunks: ["Two lists."], toolCalls: [
            applyCall("add_words", ["deck": "North", "words": "Wasser = вода"]),
            applyCall("add_words", ["deck": "South", "words": "Feuer = огонь"]),
        ]),
        // 7: a call and no words.
        FakeScript(chunks: [""], toolCalls: [applyCall("edit_word", ["word": "Brot", "field": "note", "value": "Brot!"])]),
    ]

    let chat = CardAssistant(
        entryID: nil, learner: applyLearner, card: nil, picture: nil, library: [],
        engine: engine, chat: Chat(origin: .free, profileID: profile.id), chats: chats, actions: source)

    // 1 — one card for one answer
    let libraryBefore = store.library
    await askNow(chat, "Make me an airport deck and a note for Brot.")
    let answerID = chat.messages.last!.id
    let proposal = chat.proposals[answerID]
    check("the calls of one answer are one card, with the deck, a new word, an example and a note",
          proposal?.newDeck?.name == "Airport" && proposal?.newEntries.count == 1
            && proposal?.fills.filter { $0.field == .example }.count == 1 && proposal?.edits.count == 1)
    check("nothing is written before Apply", wordySame(store.library, libraryBefore))

    // Apply is the core of 15a.
    var expected = libraryBefore
    if let proposal, case .success = WordyChanges.apply(proposal, to: &expected, at: now) {
        chat.apply(answerID)
        check("Apply writes what the core writes", wordySame(store.library, expected))
    } else {
        check("the card can be applied by the core", false)
    }
    let flughafen = entry("Flughafen")
    check("the new word is marked as Wordy's", flughafen?.aiWritten.contains(.example) == true
          && flughafen?.aiWritten.contains(.meaning) == true)
    check("the note on Brot is marked", entry("Brot")?.note == "Essen" && entry("Brot")?.aiWritten.contains(.note) == true)
    check("Tisch has its example, marked", entry("Tisch")?.example == "Der Tisch ist neu."
          && entry("Tisch")?.aiWritten.contains(.example) == true)
    check("the card is gone and the receipt is kept", chat.proposals[answerID] == nil && chat.changeMarks.count == 1
          && chat.changeMark(for: answerID)?.undoneAt == nil)

    // The receipt is in the chat file.
    let chatID = chat.chatRecord!.id
    _ = await chats.flush()
    let loaded = await ChatStore(root: root).load(id: chatID)
    check("the file holds the receipt", loaded?.changeMarks.first?.receipt == chat.changeMarks.first?.receipt)

    // After a restart: a new assistant over the chat read from disk.
    let fresh = CardAssistant(
        entryID: nil, learner: applyLearner, card: nil, picture: nil, library: [],
        engine: engine, chat: loaded, chats: chats, actions: source)
    check("the new assistant knows the card", fresh.changeMark(for: answerID) != nil)
    fresh.undo(answerID)
    check("Undo after a restart gives the library back", wordySame(store.library, libraryBefore))
    check("it is marked undone", fresh.changeMark(for: answerID)?.undoneAt != nil)
    let afterUndo = store.library
    fresh.undo(answerID)
    check("a second Undo changes nothing", wordySame(store.library, afterUndo))
    _ = await chats.flush()
    check("the file says it was undone", await ChatStore(root: root).load(id: chatID)?.changeMarks.first?.undoneAt != nil)

    // 2 — Not now
    await askNow(fresh, "Add a note to Haus.")
    check("the model heard that Undo was pressed", engine.prompts.last?.text.contains(WordyToolbox.undoneNote) == true)
    let noteID = fresh.messages.last!.id
    let beforeDismiss = store.library
    check("a card is shown", fresh.proposals[noteID] != nil)
    fresh.dismissProposal(noteID)
    check("Not now removes the card and writes nothing", fresh.proposals[noteID] == nil && wordySame(store.library, beforeDismiss))

    // 3 — settings
    await askNow(fresh, "Fewer new words on weekdays.")
    check("the model heard that nothing was changed", engine.prompts.last?.text.contains(WordyToolbox.dismissedNote) == true)
    let settingsID = fresh.messages.last!.id
    fresh.apply(settingsID)
    let tuned = store.library.profile(id: profile.id)!
    check("the weekday limit is 5 on a Monday and the usual on a Saturday",
          tuned.weekdayNewLimit == 5 && tuned.newLimit(on: monday, calendar: gregorian) == 5
            && tuned.newLimit(on: saturday, calendar: gregorian) == 10)
    fresh.undo(settingsID)
    check("Undo takes the limit away", store.library.profile(id: profile.id)?.weekdayNewLimit == nil)

    // 4 — a word that was studied since stays
    await askNow(fresh, "Add Koffer.")
    check("the model heard that Apply was pressed earlier", engine.prompts.last?.text.contains(WordyToolbox.undoneNote) == true)
    let kofferID = fresh.messages.last!.id
    fresh.apply(kofferID)
    if let koffer = entry("Koffer"), let card = koffer.recognitionCard {
        _ = store.answer(QueuedCard(entryID: koffer.id, cardID: card.id), grade: .good, at: now)
    }
    fresh.undo(kofferID)
    check("a word that was studied stays, and Undo says so",
          entry("Koffer") != nil && fresh.changeMark(for: kofferID)?.kept == ["Koffer"])

    // 5 — the learner edits first
    await askNow(fresh, "A note for Haus, please.")
    check("the model heard that Apply was pressed", engine.prompts.last?.text.contains(WordyToolbox.appliedNote) == true)
    let racedID = fresh.messages.last!.id
    let marksBefore = fresh.changeMarks.count
    store.editEntry(id: entry("Haus")!.id, term: "Haus", meaning: "дом", gender: nil, transcription: "",
                    example: "Das Haus ist alt.", exampleTranslation: "Дом старый.", note: "mine")
    fresh.apply(racedID)
    check("what the learner wrote first stays", entry("Haus")?.note == "mine")
    check("Apply with nothing left to do says so and keeps no receipt",
          fresh.applyProblems[racedID] == WordyRefusal.nothingToDo.explanation && fresh.changeMarks.count == marksBefore)

    // 6 — two decks in one answer
    await askNow(fresh, "Two lists.")
    let twoID = fresh.messages.last!.id
    let outputs = engine.sessions.last?.toolOutputs ?? []
    check("the second list is turned down", outputs.last == WordyRefusal.oneDeckPerCard.explanation)
    check("the card is the first list's", fresh.proposals[twoID]?.newDeck?.name == "North"
          && fresh.proposals[twoID]?.newEntries.map(\.term) == ["Wasser"])
    fresh.dismissProposal(twoID)

    // 7 — a call and no words
    await askNow(fresh, "Brot!")
    let silent = fresh.messages.last
    check("a model that proposes and says nothing is answered by the app",
          silent?.isProblem == false && silent?.text == WordyToolbox.proposedLine && fresh.proposals[silent?.id ?? UUID()] != nil)

    // Starting over
    let oldID = fresh.chatRecord!.id
    fresh.startOver()
    check("starting over takes the cards away", fresh.proposals.isEmpty && fresh.changeMarks.isEmpty)
    _ = await chats.flush()
    check("the old chat keeps its receipts in its file",
          (await ChatStore(root: root).load(id: oldID)?.changeMarks.isEmpty) == false)
}
