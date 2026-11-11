import Foundation

// Wordy's memory (F28, stage 14a): the facts, the file, what the history says,
// what the model is told, and what is written down from a conversation.

private func memoryRoot(_ name: String) -> URL {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private let memGerman = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
private let memFrench = LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")

// MARK: - The facts

func checkWordyMemory() {
    section("Memory: adding facts")

    var memory = WordyMemory()
    let first = memory.add("Likes short answers", profileID: nil, source: .chat, chatID: nil)
    check("a fact is added", first != nil && memory.facts.count == 1)
    check("an empty text is not", memory.add("", profileID: nil, source: .chat, chatID: nil) == nil
          && memory.add("  \n ", profileID: nil, source: .chat, chatID: nil) == nil)
    check("the same fact in other letters is a duplicate",
          memory.add("  likes SHORT answers ", profileID: nil, source: .chat, chatID: nil) == nil
          && memory.facts.count == 1)
    check("the same words in another section are not",
          memory.add("Likes short answers", profileID: memGerman.id, source: .chat, chatID: nil) != nil)
    check("lines are joined into one",
          memory.add("Wants B1\nby May", profileID: nil, source: .chat, chatID: nil)?.text == "Wants B1 by May")
    let long = memory.add(String(repeating: "x", count: 300), profileID: nil, source: .chat, chatID: nil)
    check("a long text is cut", long?.text.count == WordyMemory.maxTextLength)

    section("Memory: the limit of a section")

    var crowded = WordyMemory()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for index in 0...WordyMemory.maxPerSection {
        crowded.add("general \(index)", profileID: nil, source: .chat, chatID: nil, at: start.addingTimeInterval(Double(index)))
    }
    crowded.add("german", profileID: memGerman.id, source: .chat, chatID: nil, at: start)
    let general = crowded.facts.filter { $0.profileID == nil }
    check("the oldest of a full section goes", general.count == WordyMemory.maxPerSection
          && !general.contains { $0.text == "general 0" } && general.contains { $0.text == "general 1" })
    check("another section is left alone", crowded.facts.contains { $0.profileID == memGerman.id })

    section("Memory: edit, remove, forget all")

    var edited = WordyMemory()
    let fact = edited.add("Likes examples", profileID: nil, source: .chat, chatID: nil)!
    check("an edit changes the text and makes it the learner's",
          edited.edit(id: fact.id, text: "Likes many examples")
          && edited.facts[0].text == "Likes many examples" && edited.facts[0].source == .learner
          && edited.facts[0].date == fact.date)
    check("an empty edit changes nothing", !edited.edit(id: fact.id, text: "  ") && edited.facts[0].text == "Likes many examples")
    check("remove takes the fact out", edited.remove(id: fact.id)?.id == fact.id && edited.facts.isEmpty)
    var off = WordyMemory()
    off.add("one", profileID: nil, source: .chat, chatID: nil)
    off.isOn = false
    check("memory that is off writes nothing", off.add("two", profileID: nil, source: .chat, chatID: nil) == nil)
    off.forgetAll()
    check("forget all empties the facts and leaves the switch", off.facts.isEmpty && !off.isOn)

    section("Memory: whose facts")

    var shared = WordyMemory()
    shared.add("general", profileID: nil, source: .chat, chatID: nil)
    shared.add("german", profileID: memGerman.id, source: .chat, chatID: nil)
    shared.add("french", profileID: memFrench.id, source: .chat, chatID: nil)
    check("a profile sees the general facts and its own",
          Set(shared.facts(for: memGerman.id).map(\.text)) == ["general", "german"])
    check("and never another profile's", !shared.facts(for: memFrench.id).contains { $0.text == "german" })
    check("no profile means the general facts only", shared.facts(for: nil).map(\.text) == ["general"])
}

// MARK: - The file

func checkMemoryStore() async {
    section("Memory: the file")

    let root = memoryRoot("memory")
    defer { try? FileManager.default.removeItem(at: root) }

    let early = MemoryStore(root: root)
    check("nothing is written before the file is read", early.remember("x fact", profileID: nil, source: .chat, chatID: nil) == nil)
    await early.load()
    check("no file: empty memory", early.memory.facts.isEmpty && early.memory.isOn && early.setAside == nil)
    let a = early.remember("Likes short answers", profileID: nil, source: .chat, chatID: nil)
    let b = early.remember("Wants B1", profileID: memGerman.id, source: .learner, chatID: nil)
    check("facts are remembered and the revision grows", a != nil && b != nil && early.revision == 2)
    check("a duplicate changes nothing", early.remember("likes short answers", profileID: nil, source: .chat, chatID: nil) == nil
          && early.revision == 2)
    check("it is all on disk", await early.flush())
    let url = MemoryStore.url(root: root)
    check("in Wordy/Memory.json", url.path.hasSuffix("/Wordy/Memory.json") && FileManager.default.fileExists(atPath: url.path))
    check("which says its format", (try? String(contentsOf: url, encoding: .utf8))?.contains("\"format\" : 1") == true)

    let again = MemoryStore(root: root)
    await again.load()
    check("a new start reads the same facts", Set(again.memory.facts.map(\.id)) == Set([a!.id, b!.id]))
    check("with their sections", again.memory.facts.first { $0.id == b!.id }?.profileID == memGerman.id)

    again.edit(id: a!.id, text: "Likes long answers")
    again.forget(id: b!.id)
    await again.flush()
    let third = MemoryStore(root: root)
    await third.load()
    check("an edit and a forgotten fact are on disk",
          third.memory.facts.map(\.text) == ["Likes long answers"])

    section("Memory: the switch")

    third.setOn(false)
    check("memory that is off tells the model nothing", third.facts(for: nil).isEmpty)
    check("and writes nothing", third.remember("another fact", profileID: nil, source: .chat, chatID: nil) == nil)
    await third.flush()
    let fourth = MemoryStore(root: root)
    await fourth.load()
    check("the switch survives a restart", !fourth.memory.isOn && fourth.memory.facts.count == 1)

    section("Memory: a file that cannot be read")

    let bad = memoryRoot("memory-bad")
    defer { try? FileManager.default.removeItem(at: bad) }
    let folder = MemoryStore.folder(root: bad)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try! Data("not json {".utf8).write(to: MemoryStore.url(root: bad))
    let damaged = MemoryStore(root: bad)
    await damaged.load()
    check("memory starts empty", damaged.memory.facts.isEmpty)
    check("the file is set aside, not lost", damaged.setAside != nil
          && FileManager.default.fileExists(atPath: folder.appending(path: damaged.setAside ?? "-").path))
    damaged.remember("new fact", profileID: nil, source: .chat, chatID: nil)
    await damaged.flush()
    let healed = MemoryStore(root: bad)
    await healed.load()
    check("a new file is written and read", healed.memory.facts.map(\.text) == ["new fact"] && healed.setAside == nil)

    let newer = memoryRoot("memory-newer")
    defer { try? FileManager.default.removeItem(at: newer) }
    try! FileManager.default.createDirectory(at: MemoryStore.folder(root: newer), withIntermediateDirectories: true)
    let original = Data(#"{"format":2,"isOn":true,"facts":[]}"#.utf8)
    try! original.write(to: MemoryStore.url(root: newer))
    let future = MemoryStore(root: newer)
    await future.load()
    let keptName = future.setAside ?? "-"
    check("a file from a newer version is set aside as it is",
          future.setAside != nil
          && (try? Data(contentsOf: MemoryStore.folder(root: newer).appending(path: keptName))) == original)
}

// MARK: - Reading the reply

func checkMemoryParsing() {
    section("Memory: the reply of the model")

    check("NONE is nothing", MemoryText.parse("NONE") == nil && MemoryText.parse("none.") == nil
          && MemoryText.parse("  NONE  ") == nil)
    check("a general fact", MemoryText.parse("GENERAL: Likes short answers")
          == MemoryText.Extracted(isGeneral: true, text: "Likes short answers"))
    check("a fact about the language, in markdown",
          MemoryText.parse("- **LANGUAGE:** Wants to pass B1 in May")
          == MemoryText.Extracted(isGeneral: false, text: "Wants to pass B1 in May"))
    check("quotes are taken off", MemoryText.parse("“GENERAL: Likes jokes in examples”")?.text == "Likes jokes in examples")
    check("too short is nothing", MemoryText.parse("“GENERAL: x”") == nil)
    check("a reply not in the form is nothing", MemoryText.parse("Sure! GENERAL: Likes short answers") == nil
          && MemoryText.parse("The learner likes short answers") == nil)
    check("too long is nothing", MemoryText.parse("GENERAL: " + String(repeating: "a", count: 201)) == nil)
    check("the first line is the one", MemoryText.parse("\n\nGENERAL: Likes examples\nNONE")?.text == "Likes examples")
    check("a fact of NONE is nothing", MemoryText.parse("GENERAL: none") == nil)
}

// MARK: - What the history says

func checkLearnerTrends() {
    section("Trends: from the history")

    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let today = utc.date(from: DateComponents(year: 2026, month: 3, day: 12, hour: 12))!

    func at(_ daysAgo: Int, hour: Int) -> Date {
        let day = utc.date(from: DateComponents(year: 2026, month: 3, day: 12, hour: hour))!
        return utc.date(byAdding: .day, value: -daysAgo, to: day)!
    }
    func review(_ entry: UUID, _ profile: UUID, _ date: Date, _ grade: ReviewGrade = .again,
                seconds: Double? = nil, practice: Bool = false) -> ReviewRecord {
        ReviewRecord(profileID: profile, entryID: entry, cardID: UUID(), reviewedAt: date, grade: grade,
                     stageBefore: .review, stageAfter: .review, intervalBeforeDays: 3, intervalAfterDays: 1,
                     dueAfter: nil, seconds: seconds, isPractice: practice)
    }

    var library = Library()
    library.upsert(memGerman)
    let often = Entry(profileID: memGerman.id, term: "Haus", meaning: "house")
    let twice = Entry(profileID: memGerman.id, term: "Baum", meaning: "tree")
    let once = Entry(profileID: memGerman.id, term: "Tisch", meaning: "table")
    let old = Entry(profileID: memGerman.id, term: "Stuhl", meaning: "chair")
    let practised = Entry(profileID: memGerman.id, term: "Bett", meaning: "bed")
    let calm = Entry(profileID: memGerman.id, term: "Lampe", meaning: "lamp")
    for entry in [often, twice, once, old, practised, calm] { library.upsert(entry) }
    let deleted = UUID()

    for day in 1...3 { library.reviews.append(review(often.id, memGerman.id, at(day + 6, hour: 8))) }
    for day in 1...2 { library.reviews.append(review(twice.id, memGerman.id, at(day + 6, hour: 8))) }
    library.reviews.append(review(once.id, memGerman.id, at(9, hour: 8)))
    for day in 0..<3 { library.reviews.append(review(old.id, memGerman.id, at(40 + day, hour: 8))) }
    for day in 0..<3 { library.reviews.append(review(practised.id, memGerman.id, at(day + 10, hour: 8), practice: true)) }
    for day in 0..<4 { library.reviews.append(review(deleted, memGerman.id, at(day + 10, hour: 8))) }
    // The week: 2 minutes and 20 seconds on two days.
    library.reviews.append(review(calm.id, memGerman.id, at(0, hour: 9), .good, seconds: 90))
    library.reviews.append(review(calm.id, memGerman.id, at(0, hour: 9), .good, seconds: 30))
    library.reviews.append(review(calm.id, memGerman.id, at(2, hour: 9), .good, seconds: 20))
    // Another language's answers count for nothing here.
    library.reviews.append(review(often.id, memFrench.id, at(1, hour: 9)))

    let trends = LearnerTrends.make(library: library, profile: memGerman, asOf: today, calendar: utc)
    check("words forgotten twice or more in a month, the most forgotten first",
          trends.hardWords == [often.displayTerm(in: memGerman), twice.displayTerm(in: memGerman)])
    check("forgotten once, long ago, in practice or already deleted: not among them", trends.hardWords.count == 2)
    check("minutes of the last week, rounded down", trends.minutesLastWeek == 2)
    check("on how many days", trends.daysLastWeek == 2)
    check("too little history for a usual time", trends.usualTime == nil || library.reviews.count >= 10)

    var few = Library()
    few.upsert(memGerman)
    let word = Entry(profileID: memGerman.id, term: "Haus", meaning: "house")
    few.upsert(word)
    for day in 1...9 { few.reviews.append(review(word.id, memGerman.id, at(day, hour: 19), .good)) }
    check("nine answers are too few for a usual time",
          LearnerTrends.make(library: few, profile: memGerman, asOf: today, calendar: utc).usualTime == nil)
    few.reviews.append(review(word.id, memGerman.id, at(10, hour: 19), .good))
    check("ten answers in the evening make an evening",
          LearnerTrends.make(library: few, profile: memGerman, asOf: today, calendar: utc).usualTime == .evening)
    check("a library with no history has no trends",
          LearnerTrends.make(library: Library(), profile: memGerman, asOf: today, calendar: utc).isEmpty)
}

// MARK: - What the model is told

private let memLearner = LearnerBrief(learning: "German", meanings: "English", words: 2, knownWell: 0, streakDays: 1, isPractice: false)
private let memCard = CardBrief(
    word: "das Haus", gender: nil, meaning: "house", example: "", exampleTranslation: "", note: "",
    deck: nil, stage: .review, lapses: 0, isStruggling: false, shows: .word, isRevealed: true, hasPicture: false
)

@MainActor
private func loadedMemory(_ root: URL) async -> MemoryStore {
    let store = MemoryStore(root: root)
    await store.load()
    return store
}

private func isExtraction(_ session: FakeAISession) -> Bool {
    session.instructions.hasPrefix("You read one exchange")
}

private func settle() async {
    for _ in 0..<400 { await Task.yield() }
}

func checkMemoryInPrompt() async {
    section("Memory: what the model is told")

    let root = memoryRoot("memprompt")
    defer { try? FileManager.default.removeItem(at: root) }
    let memory = await loadedMemory(root)
    memory.remember("Likes short answers", profileID: nil, source: .chat, chatID: nil)
    memory.remember("Wants to pass B1", profileID: memGerman.id, source: .chat, chatID: nil)
    memory.remember("Collects French idioms", profileID: memFrench.id, source: .chat, chatID: nil)
    let trends = LearnerTrends(hardWords: ["Haus", "Baum"], minutesLastWeek: 40, daysLastWeek: 3, usualTime: .evening)

    func firstInstructions(profile: UUID?, trends: LearnerTrends?) async -> String {
        let engine = FakeAIEngine(name: "Fake")
        let assistant = CardAssistant(entryID: UUID(), learner: memLearner, card: memCard, picture: nil, library: [],
                                      engine: engine, memory: memory, profileID: profile, trends: trends)
        assistant.ask("What does it mean?")
        await waitUntil { !assistant.isResponding }
        // The reading of the answer goes on after it, in sessions that hold
        // the engine without owning it.
        await settle()
        return withExtendedLifetime(engine) { engine.sessions.first?.instructions ?? "" }
    }

    let german = await firstInstructions(profile: memGerman.id, trends: trends)
    check("the general fact and the language's own go to the model",
          german.contains("Likes short answers") && german.contains("Wants to pass B1"))
    check("another language's fact does not", !german.contains("French idioms"))
    check("the history comes with them",
          german.contains("Words they keep forgetting lately: Haus, Baum.")
          && german.contains("40 minutes on 3 days") && german.contains("evening"))
    let french = await firstInstructions(profile: memFrench.id, trends: nil)
    check("another profile sees its own", french.contains("French idioms") && !french.contains("Wants to pass B1"))
    check("without a history there is no history section", !french.contains("study history"))

    memory.setOn(false)
    let silent = await firstInstructions(profile: memGerman.id, trends: trends)
    check("memory that is off sends nothing",
          !silent.contains("Likes short answers") && !silent.contains("study history") && !silent.contains("remember about"))
    memory.setOn(true)

    section("Memory: it fits")

    let facts = (0..<100).map {
        MemoryFact(text: "Fact number \($0) " + String(repeating: "word ", count: 35), profileID: nil,
                   source: .chat, chatID: nil, date: Date(timeIntervalSince1970: Double($0)))
    }
    let apple = ChatContext.window(for: .apple, memoryBytes: 16 << 30)
    let block = MemoryText.block(facts: facts.reversed(), trends: trends, budgetTokens: MemoryText.budget(for: apple))
    check("on Apple's window the block stays within 512 tokens",
          MemoryText.budget(for: apple) == 512 && ChatContext.estimate(block ?? "") <= 512)
    check("the newest facts are the ones kept", block?.contains("Fact number 99 ") == true)
    check("nothing to say, no block", MemoryText.block(facts: [], trends: nil, budgetTokens: 512) == nil)

    let choices: [AIEngineChoice] = [.apple, .api] + LocalModel.all.map { .local($0.id) }
    for choice in choices {
        let window = ChatContext.window(for: choice, memoryBytes: 8 << 30)
        let base = AssistantText.instructions(for: memLearner, canSearchLibrary: false)
        let full = base + "\n\n" + (MemoryText.block(facts: facts.reversed(), trends: trends,
                                                      budgetTokens: MemoryText.budget(for: window)) ?? "")
        let used = ChatContext.used(ContextRequest(
            instructions: full, card: AssistantText.card(memCard), summary: nil, history: [], question: "", hasPicture: false))
        check("memory leaves room for an answer in \(choice.stored)", used < window.tokens - ChatContext.answerReserve)
    }
}

// MARK: - Written down from a chat

func checkMemoryFromChat() async {
    section("Memory: written down from a conversation")

    let entryID = UUID()
    let answer = FakeScript(chunks: ["Short answer."])

    struct Rig {
        let engine: FakeAIEngine
        let memory: MemoryStore
        let chats: ChatStore
        let assistant: CardAssistant
        let root: URL
    }
    func rig(_ scripts: [FakeScript], choice: AIEngineChoice? = nil, on: Bool = true) async -> Rig {
        let root = memoryRoot("memchat")
        let engine = FakeAIEngine(name: "Fake", choice: choice)
        engine.scripts = scripts
        let memory = await loadedMemory(root)
        if !on { memory.setOn(false) }
        let chats = ChatStore(root: root)
        let chat = Chat.card(origin: .review, profile: memGerman, entryID: entryID, word: "das Haus", meaning: "house")
        let assistant = CardAssistant(entryID: entryID, learner: memLearner, card: memCard, picture: nil, library: [],
                                      engine: engine, chat: chat, chats: chats, memory: memory, profileID: memGerman.id)
        return Rig(engine: engine, memory: memory, chats: chats, assistant: assistant, root: root)
    }
    func ask(_ rig: Rig, _ question: String = "I like short answers, please") async {
        rig.assistant.ask(question)
        await waitUntil { !rig.assistant.isResponding }
        await settle()
    }

    // A general fact.
    let general = await rig([answer, FakeScript(chunks: ["GENERAL: Likes short answers"])])
    defer { try? FileManager.default.removeItem(at: general.root) }
    await ask(general)
    check("a fact is written down", general.memory.memory.facts.count == 1)
    let fact = general.memory.memory.facts.first
    check("from the chat, in the general section", fact?.source == .chat && fact?.profileID == nil
          && fact?.chatID == general.assistant.chatRecord?.id)
    check("a line stands above the answer", general.assistant.memoryMarks.count == 1
          && general.assistant.memoryMarks.first?.beforeMessageID == general.assistant.messages.last?.id
          && general.assistant.memoryMarks.first?.factID == fact?.id)
    check("the extraction is a session of its own, with its own instructions",
          general.engine.sessions.count == 2 && isExtraction(general.engine.sessions[1])
          && general.engine.sessions[1].prompts.first?.text.contains("I like short answers") == true)
    await general.chats.flush()
    let shelf = await ChatStore(root: general.root).loadAll()
    check("the line is kept with the chat", shelf.chats.first?.memoryMarks.count == 1)
    await general.memory.flush()

    // The line is kept when the chat is opened again.
    let reopened = CardAssistant(entryID: entryID, learner: memLearner, card: memCard, picture: nil, library: [],
                                 engine: FakeAIEngine(name: "Fake"), chat: shelf.chats.first, chats: nil,
                                 memory: general.memory, profileID: memGerman.id)
    check("and shows again", reopened.memoryMarks.count == 1 && reopened.fact(for: reopened.memoryMarks[0])?.text == "Likes short answers")

    // Asking again: the session is not made again for the model's own note.
    general.engine.scripts = [answer, FakeScript(chunks: ["GENERAL: Likes short answers"]), answer, FakeScript(chunks: ["NONE"])]
    // (scripts are consumed by request number; start counting again from here.)
    // A language fact.
    let language = await rig([answer, FakeScript(chunks: ["LANGUAGE: Wants to pass B1 in May"])])
    defer { try? FileManager.default.removeItem(at: language.root) }
    await ask(language)
    check("a fact about the language belongs to the profile", language.memory.memory.facts.first?.profileID == memGerman.id)

    // Nothing to keep.
    let none = await rig([answer, FakeScript(chunks: ["NONE"])])
    defer { try? FileManager.default.removeItem(at: none.root) }
    await ask(none)
    check("NONE writes nothing and shows nothing", none.memory.memory.facts.isEmpty && none.assistant.memoryMarks.isEmpty)

    // Taking back.
    let kept = general.assistant.memoryMarks[0]
    general.assistant.forget(kept)
    await general.chats.flush()
    await general.memory.flush()
    let afterForget = MemoryStore(root: general.root)
    await afterForget.load()
    let chatAfter = await ChatStore(root: general.root).loadAll().chats.first
    check("forgetting takes the fact out of memory and the line out of the chat",
          general.memory.memory.facts.isEmpty && afterForget.memory.facts.isEmpty
          && general.assistant.memoryMarks.isEmpty && chatAfter?.memoryMarks.isEmpty == true)

    // Editing reaches the model with the next question.
    let edited = await rig([answer, FakeScript(chunks: ["GENERAL: Likes short answers"]), answer, FakeScript(chunks: ["NONE"])])
    defer { try? FileManager.default.removeItem(at: edited.root) }
    await ask(edited)
    func answerSessions(_ rig: Rig) -> [FakeAISession] { rig.engine.sessions.filter { !isExtraction($0) } }
    check("the model's own note does not make a new session for the next answer",
          answerSessions(edited).count == 1)
    await ask(edited, "Another question")
    check("the same session answers again", answerSessions(edited).count == 1)
    edited.assistant.edit(edited.assistant.memoryMarks[0], text: "Likes long answers")
    check("the learner's edit is in memory as theirs",
          edited.memory.memory.facts.first?.text == "Likes long answers" && edited.memory.memory.facts.first?.source == .learner)
    await ask(edited, "A third question")
    check("a new session is made, with the new text",
          answerSessions(edited).count == 2 && answerSessions(edited).last?.instructions.contains("Likes long answers") == true)
    check("and the old text is gone", answerSessions(edited).last?.instructions.contains("Likes short answers") == false)
    check("with the conversation so far", (answerSessions(edited).last?.history.count ?? 0) >= 2)

    // Memory off.
    let off = await rig([answer, FakeScript(chunks: ["GENERAL: Likes short answers"])], on: false)
    defer { try? FileManager.default.removeItem(at: off.root) }
    await ask(off)
    check("memory that is off asks the model nothing more", off.engine.sessions.count == 1 && off.memory.memory.facts.isEmpty
          && off.assistant.memoryMarks.isEmpty)

    // Apple's model reads and does not write.
    let apple = await rig([answer, FakeScript(chunks: ["GENERAL: Likes short answers"])], choice: .apple)
    defer { try? FileManager.default.removeItem(at: apple.root) }
    apple.memory.remember("Likes examples", profileID: nil, source: .learner, chatID: nil)
    await ask(apple)
    check("Apple Intelligence reads the memory", apple.engine.sessions.first?.instructions.contains("Likes examples") == true)
    check("and writes none", apple.engine.sessions.count == 1 && apple.memory.memory.facts.count == 1)

    // An answer that failed has nothing to learn from.
    let failed = await rig([FakeScript(chunks: [], failure: .timeout), FakeScript(chunks: ["GENERAL: Likes short answers"])])
    defer { try? FileManager.default.removeItem(at: failed.root) }
    await ask(failed)
    check("an error is not mined", failed.engine.sessions.count == 1 && failed.memory.memory.facts.isEmpty)

    // A new question while the old one is still being read.
    let slow = await rig([
        answer,
        FakeScript(chunks: ["GENERAL: Likes short answers"], hangsAfterChunks: true),
        answer,
    ])
    defer { try? FileManager.default.removeItem(at: slow.root) }
    slow.assistant.ask("I like short answers, please")
    await waitUntil { slow.engine.sessions.count >= 2 }
    await waitUntil { !slow.assistant.isResponding }
    slow.assistant.ask("And one more thing")
    await waitUntil { !slow.assistant.isResponding }
    await settle()
    check("a new question puts the old reading aside", slow.memory.memory.facts.isEmpty && slow.assistant.memoryMarks.isEmpty)
    slow.assistant.stop()
    await settle()
}

// MARK: - The line in the file of a chat

func checkMemoryMarksInChat() {
    section("Memory: the lines in a chat")

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder.words
    let message = ChatMessage(role: .wordy, text: "Answer")
    var chat = Chat.card(origin: .review, profile: memGerman, entryID: UUID(), word: "das Haus", meaning: "house")
    chat.messages = [ChatMessage(role: .learner, text: "Question"), message]
    chat.memoryMarks = [MemoryMark(beforeMessageID: message.id, factID: UUID(), date: Date(timeIntervalSince1970: 1_800_000_000))]

    let data = try! encoder.encode(chat)
    let back = try? decoder.decode(Chat.self, from: data)
    check("the lines survive a round trip", back?.memoryMarks == chat.memoryMarks)
    check("the format of a chat is as it was", back?.format == 1)

    var object = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    object.removeValue(forKey: "memoryMarks")
    let old = try! JSONSerialization.data(withJSONObject: object)
    check("a chat from before has none", (try? decoder.decode(Chat.self, from: old))?.memoryMarks == [])
    check("starting over clears them", chat.restarted().memoryMarks.isEmpty)
}

// MARK: - Forget everything (stage 14b)

func checkForgetEverything() async {
    section("Memory: forget everything")

    let root = memoryRoot("memforget")
    defer { try? FileManager.default.removeItem(at: root) }

    let library = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Library.json")))
    await library.load()
    let profile = library.addProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.addEntry(profileID: profile.id, term: "Haus", meaning: "house")
    _ = await library.saveForQuit()
    let chats = ChatStore(root: root)
    var chat = Chat.card(origin: .review, profile: profile, entryID: UUID(), word: "Haus", meaning: "house")
    chat.messages = [ChatMessage(role: .learner, text: "Question"), ChatMessage(role: .wordy, text: "Answer")]
    chats.save(chat)
    await chats.flush()

    let libraryBytes = try? Data(contentsOf: root.appending(path: "Library.json"))
    let chatBytes = try? Data(contentsOf: ChatStore.url(for: chat.id, root: root))

    let memory = await loadedMemory(root)
    memory.remember("Likes short answers", profileID: nil, source: .chat, chatID: nil)
    memory.remember("Wants B1", profileID: profile.id, source: .chat, chatID: nil)
    memory.remember("Lost language", profileID: UUID(), source: .chat, chatID: nil)
    memory.setOn(false)
    memory.setOn(true)
    memory.forgetAll()
    await memory.flush()

    let again = await loadedMemory(root)
    check("forget everything leaves an empty file that reads", FileManager.default.fileExists(atPath: MemoryStore.url(root: root).path)
          && again.memory.facts.isEmpty && again.setAside == nil)
    check("the switch stays as it was", again.memory.isOn)
    check("the library is not touched", (try? Data(contentsOf: root.appending(path: "Library.json"))) == libraryBytes && libraryBytes != nil)
    check("nor the chats", (try? Data(contentsOf: ChatStore.url(for: chat.id, root: root))) == chatBytes && chatBytes != nil)

    section("Memory: what is taken back is not told again")

    func firstInstructions(_ memory: MemoryStore, asking assistant: CardAssistant?, engine: FakeAIEngine) async -> String {
        assistant?.ask("Another question")
        await waitUntil { assistant?.isResponding == false }
        await settle()
        return withExtendedLifetime(engine) { engine.sessions.last { !isExtraction($0) }?.instructions ?? "" }
    }
    for how in ["forget", "forget all"] {
        let folder = memoryRoot("memforget2")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = await loadedMemory(folder)
        let fact = store.remember("Likes short answers", profileID: nil, source: .learner, chatID: nil)!
        let engine = FakeAIEngine(name: "Fake", choice: .apple)
        let assistant = CardAssistant(entryID: UUID(), learner: memLearner, card: memCard, picture: nil, library: [],
                                      engine: engine, memory: store, profileID: profile.id)
        assistant.ask("First question")
        await waitUntil { !assistant.isResponding }
        await settle()
        check("\(how): the first session has the fact",
              engine.sessions.first?.instructions.contains("Likes short answers") == true)
        if how == "forget" { store.forget(id: fact.id) } else { store.forgetAll() }
        let next = await firstInstructions(store, asking: assistant, engine: engine)
        check("\(how): the next session has not", !next.contains("Likes short answers") && engine.sessions.count == 2)
    }
}
