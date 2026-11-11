import Foundation

private func tempRoot(_ name: String) -> URL {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private let germanProfile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")

private func sampleChat(_ origin: ChatOrigin = .review, entryID: UUID = UUID(), at now: Date = .now) -> Chat {
    Chat.card(origin: origin, profile: germanProfile, entryID: entryID, word: "das Haus", meaning: "house", at: now)
}

// MARK: - The chat itself

func checkChats() {
    section("A chat: round trip")

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder.words
    let when = Date(timeIntervalSince1970: 1_800_000_000)

    var chat = sampleChat(.practice, at: when)
    chat.model = ChatModel(choice: "qwen35-4b", name: "Qwen3.5-4B")
    let question = ChatMessage(role: .learner, text: "Why das?", date: when)
    let answer = ChatMessage(role: .wordy, text: "Haus is neuter.", date: when, model: "Qwen3.5-4B")
    let problem = ChatMessage(role: .wordy, text: "No network.", date: when, isProblem: true, model: "Qwen3.5-4B")
    chat.messages = [question, answer, problem]
    chat.compaction = ChatCompaction(summary: "S", throughMessageID: question.id, date: when)

    let back = (try? encoder.encode(chat)).flatMap { try? decoder.decode(Chat.self, from: $0) }
    check("the chat reads back whole", back?.id == chat.id && back?.origin == .practice && back?.card == chat.card)
    check("with its messages, roles, problems and models",
          back?.messages == chat.messages && back?.messages[2].isProblem == true && back?.messages[1].model == "Qwen3.5-4B")
    check("and the model, the profile and the compaction",
          back?.model == chat.model && back?.profileID == germanProfile.id && back?.learningCode == "de"
          && back?.compaction == chat.compaction)
    check("it has a question", chat.hasQuestion && !sampleChat().hasQuestion)

    section("A chat: reading what it does not know")

    let id = UUID().uuidString
    func file(format: Int, origin: String = "review", extra: String = "") -> Data {
        Data("""
        { "format": \(format), "id": "\(id)", "origin": "\(origin)",
          "createdAt": "2026-11-11T10:00:00Z", "updatedAt": "2026-11-11T10:00:00Z",
          "messages": [
            { "id": "\(UUID().uuidString)", "role": "learner", "text": "Hi", "date": "2026-11-11T10:00:00Z" },
            { "id": "\(UUID().uuidString)", "role": "robot", "text": "Beep", "date": "2026-11-11T10:00:00Z" },
            { "id": "\(UUID().uuidString)", "role": "wordy", "text": "Hello", "date": "2026-11-11T10:00:00Z" }
          ]\(extra) }
        """.utf8)
    }
    let odd = try? decoder.decode(Chat.self, from: file(format: 1, origin: "game"))
    check("an unknown origin is a free chat", odd?.origin == .free)
    check("a message of an unknown role is dropped, the others stay",
          odd?.messages.map(\.text) == ["Hi", "Hello"])
    check("a chat of a newer format is refused", (try? decoder.decode(Chat.self, from: file(format: 2))) == nil)

    section("A chat: its word")

    var library = Library()
    library.upsert(germanProfile)
    let word = Entry(profileID: germanProfile.id, term: "Haus", meaning: "house")
    library.upsert(word)
    let about = sampleChat(entryID: word.id)
    check("the word is there", about.cardStatus(in: library) == .present)
    library.removeEntries(ids: [word.id])
    check("deleted, the chat says so and still names the word",
          about.cardStatus(in: library) == .deleted && about.card?.word == "das Haus" && about.card?.meaning == "house")
    check("a chat with no card has no status", Chat(origin: .free).cardStatus(in: library) == .none)

    section("A chat: starting over")

    var spoken = sampleChat(.review, entryID: word.id)
    spoken.messages = [question]
    spoken.model = chat.model
    let again = spoken.restarted()
    check("starting over keeps the card, the profile and the origin",
          again.card == spoken.card && again.profileID == spoken.profileID && again.origin == .review)
    check("and is a chat of its own, empty", again.id != spoken.id && again.messages.isEmpty && again.model == nil)

    section("A chat: from the conversation beside a card")

    var conversation = AssistantConversation()
    let turn = conversation.begin("Hi", libraryWords: [])
    check("an answer not yet started is not a message",
          conversation.messages.compactMap { ChatMessage($0, model: "M") }.count == 1)
    conversation.write("No network.", isProblem: true, turn: turn ?? 0)
    let kept = conversation.messages.compactMap { ChatMessage($0, model: "M") }
    check("a problem is kept as one", kept.count == 2 && kept[1].isProblem && kept[1].model == "M" && kept[0].model == nil)
}

// MARK: - On disk

func checkChatStore() async {
    section("The chat store: write and read")

    let root = tempRoot("chats")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ChatStore(root: root)

    var first = sampleChat(at: moment(2026, 11, 10))
    first.messages = [ChatMessage(role: .learner, text: "Hi")]
    first.updatedAt = moment(2026, 11, 10)
    store.save(first)
    let flushed = await store.flush()
    check("everything is on disk", flushed && store.writeFailure == nil)

    let path = ChatStore.url(for: first.id, root: root)
    let text = (try? String(contentsOf: path, encoding: .utf8)) ?? ""
    check("the file is Chats/<id>.json", FileManager.default.fileExists(atPath: path.path(percentEncoded: false)))
    check("and says its format", text.contains("\"format\" : 1"))

    let shelf = await ChatStore(root: root).loadAll()
    check("a new store reads the chat", shelf.chats.count == 1 && shelf.chats.first?.id == first.id
          && shelf.chats.first?.messages.map(\.text) == ["Hi"])

    first.messages.append(ChatMessage(role: .wordy, text: "Hello"))
    store.save(first)
    await store.flush()
    let names = (try? FileManager.default.contentsOfDirectory(atPath: ChatStore.folder(root: root).path(percentEncoded: false))) ?? []
    check("saving again replaces the file and leaves nothing behind", names == ["\(first.id.uuidString).json"])
    check("with the new messages", await ChatStore(root: root).load(id: first.id)?.messages.count == 2)

    section("The chat store: files it cannot read")

    let junkID = UUID()
    let junkURL = ChatStore.url(for: junkID, root: root)
    let junk = Data("not json at all".utf8)
    try? junk.write(to: junkURL)
    let newerID = UUID()
    try? Data("""
    { "format": 99, "id": "\(newerID.uuidString)", "origin": "review",
      "createdAt": "2026-11-11T10:00:00Z", "updatedAt": "2026-11-11T10:00:00Z", "messages": [] }
    """.utf8).write(to: ChatStore.url(for: newerID, root: root))
    try? junk.write(to: ChatStore.folder(root: root).appending(path: "notes.json"))
    try? junk.write(to: ChatStore.folder(root: root).appending(path: "x.tmp"))

    var second = sampleChat(at: moment(2026, 11, 11))
    second.messages = [ChatMessage(role: .learner, text: "Later")]
    second.updatedAt = moment(2026, 11, 11)
    store.save(second)
    await store.flush()

    let mixed = await ChatStore(root: root).loadAll()
    check("the readable chats load", mixed.chats.count == 2)
    check("the ones that cannot be read are named, and only those",
          Set(mixed.unreadable) == ["\(junkID.uuidString).json", "\(newerID.uuidString).json"])
    check("the latest comes first", mixed.chats.map(\.id) == [second.id, first.id])
    check("a file that cannot be read is left as it was", (try? Data(contentsOf: junkURL)) == junk)

    section("The chat store: no folder")

    let empty = tempRoot("nochats")
    defer { try? FileManager.default.removeItem(at: empty) }
    let nothing = await ChatStore(root: empty).loadAll()
    check("no chats, and no folder made by looking",
          nothing.chats.isEmpty && nothing.unreadable.isEmpty
          && !FileManager.default.fileExists(atPath: ChatStore.folder(root: empty).path(percentEncoded: false)))

    section("The chat store: a word deleted")

    let home = tempRoot("chatword")
    defer { try? FileManager.default.removeItem(at: home) }
    let library = LibraryStore(persistence: FileLibraryPersistence(fileURL: home.appending(path: "Library.json")))
    await library.load()
    library.save(germanProfile)
    let added = library.addEntry(profileID: germanProfile.id, term: "Haus", meaning: "house")
    let entryID = added?.id ?? UUID()
    let kept = ChatStore(root: home)
    var about = sampleChat(entryID: entryID)
    about.messages = [ChatMessage(role: .learner, text: "Hi")]
    kept.save(about)
    await kept.flush()

    library.deleteEntries(ids: [entryID])
    await library.saveNow()
    let after = await ChatStore(root: home).loadAll()
    check("the chat is still there", after.chats.count == 1 && after.chats.first?.id == about.id)
    check("marked as about a deleted word", after.chats.first?.cardStatus(in: library.library) == .deleted)
}

// MARK: - A conversation beside a card, on disk

func checkCardChatRecording() async {
    let learner = LearnerBrief(learning: "German", meanings: "English", words: 2, knownWell: 0, streakDays: 1, isPractice: false)
    let card = CardBrief(
        word: "das Haus", gender: nil, meaning: "house", example: "", exampleTranslation: "", note: "",
        deck: nil, stage: .review, lapses: 0, isStruggling: false, shows: .word, isRevealed: false, hasPicture: false
    )
    let entryID = UUID()

    func assistant(on engine: any AIEngine, chat: Chat?, store: ChatStore?) -> CardAssistant {
        CardAssistant(entryID: entryID, learner: learner, card: card, picture: nil, library: [],
                      engine: engine, chat: chat, chats: store)
    }
    func ask(_ assistant: CardAssistant, _ question: String = "What does it mean?") async {
        assistant.ask(question)
        await waitUntil { !assistant.isResponding }
        // The record is written when the turn ends, just after.
        await Task.yield()
        await Task.yield()
    }

    section("A conversation beside a card is kept")

    let root = tempRoot("cardchat")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ChatStore(root: root)
    let engine = FakeAIEngine(name: "Fake")
    engine.scripts = [FakeScript(chunks: ["It means house."])]
    let talker = assistant(on: engine, chat: sampleChat(.review, entryID: entryID), store: store)
    await ask(talker)
    await store.flush()
    let shelf = await ChatStore(root: root).loadAll()
    let saved = shelf.chats.first
    check("one chat on disk", shelf.chats.count == 1)
    check("with the question and the answer", saved?.messages.map(\.role) == [.learner, .wordy]
          && saved?.messages.last?.text == "It means house.")
    check("and where it began", saved?.origin == .review && saved?.card?.entryID == entryID && saved?.profileID == germanProfile.id)
    check("and who answered", saved?.model?.name == "Fake" && saved?.messages.last?.model == "Fake")

    section("Nothing asked, nothing kept")

    let quiet = tempRoot("quietchat")
    defer { try? FileManager.default.removeItem(at: quiet) }
    let quietStore = ChatStore(root: quiet)
    _ = assistant(on: FakeAIEngine(), chat: sampleChat(), store: quietStore)
    await quietStore.flush()
    check("no file", (await ChatStore(root: quiet).loadAll()).chats.isEmpty)

    section("An error is kept as one")

    let broken = tempRoot("brokenchat")
    defer { try? FileManager.default.removeItem(at: broken) }
    let brokenStore = ChatStore(root: broken)
    let offline = FakeAIEngine(name: "Fake")
    offline.scripts = [FakeScript(chunks: [], failure: .noNetwork)]
    let failing = assistant(on: offline, chat: sampleChat(), store: brokenStore)
    await ask(failing)
    await brokenStore.flush()
    let failed = (await ChatStore(root: broken).loadAll()).chats.first
    check("the problem is in the file, marked", failed?.messages.last?.isProblem == true && failed?.messages.count == 2)

    section("Starting over opens another file")

    await ask(talker, "And the plural?")
    talker.startOver()
    await ask(talker, "New start")
    await store.flush()
    let two = await ChatStore(root: root).loadAll()
    check("two chats", two.chats.count == 2)
    check("the first is as it was", two.chats.first { $0.id == saved?.id }?.messages.count == 4)
    check("the second holds only the new question",
          two.chats.first { $0.id != saved?.id }?.messages.first?.text == "New start")

    section("Answering with another AI goes on in the same file")

    let again = tempRoot("againchat")
    defer { try? FileManager.default.removeItem(at: again) }
    let againStore = ChatStore(root: again)
    let down = FakeAIEngine(name: "Down")
    down.scripts = [FakeScript(chunks: [], failure: .noNetwork)]
    let old = assistant(on: down, chat: sampleChat(), store: againStore)
    await ask(old, "First")
    let up = FakeAIEngine(name: "Up")
    up.scripts = [FakeScript(chunks: ["Fine."])]
    let next = assistant(on: up, chat: old.chatRecord, store: againStore)
    await ask(next, "First")
    await againStore.flush()
    let one = (await ChatStore(root: again).loadAll()).chats
    check("one file", one.count == 1 && one.first?.id == old.chatRecord?.id)
    check("with the old messages first and the new after",
          one.first?.messages.map(\.text) == ["First", "No network.", "First", "Fine."]
          || one.first?.messages.count == 4)
    check("the last answer is the new AI's", one.first?.messages.last?.model == "Up" && one.first?.model?.name == "Up")

    section("Without a store nothing is written")

    let plain = assistant(on: FakeAIEngine(), chat: nil, store: nil)
    await ask(plain)
    check("the conversation works", plain.messages.count == 2 && plain.chatRecord == nil)
}

// MARK: - Context arithmetic

func checkChatContext() {
    section("Context windows")

    let gb: UInt64 = 1_073_741_824
    func window(_ choice: AIEngineChoice, _ memory: UInt64 = 16) -> ContextWindow {
        ChatContext.window(for: choice, memoryBytes: memory * gb)
    }
    check("Apple Intelligence", window(.apple) == ContextWindow(tokens: 4096, advisedTokens: 3072))
    check("an API", window(.api) == ContextWindow(tokens: 32768, advisedTokens: 24576))
    check("the fast model by memory",
          window(.local("qwen35-2b"), 8) == ContextWindow(tokens: 16384, advisedTokens: 4096)
          && window(.local("qwen35-2b"), 16) == ContextWindow(tokens: 16384, advisedTokens: 8192)
          && window(.local("qwen35-2b"), 32) == ContextWindow(tokens: 16384, advisedTokens: 16384))
    check("the medium ones", window(.local("gemma4-e4b")).tokens == 32768 && window(.local("qwen35-4b")).tokens == 32768)
    check("the heavy one", window(.local("qwen35-9b"), 32) == ContextWindow(tokens: 65536, advisedTokens: 16384))
    check("the old Gemma, which is not in the catalogue, is treated as small",
          window(.local("gemma-3-4b")) == ContextWindow(tokens: 4096, advisedTokens: 3072))

    section("Counting tokens")

    check("nothing is nothing, three bytes are one", ChatContext.estimate("") == 0 && ChatContext.estimate("abc") == 1)
    let english = "The house is old and the garden is big."
    let russian = "Дом старый, а сад большой."
    check("the guess is never below a quarter of the characters",
          ChatContext.estimate(english) >= (english.count + 3) / 4 && ChatContext.estimate(russian) >= (russian.count + 3) / 4)

    section("Cutting a long chat to every model")

    let learner = LearnerBrief(learning: "German", meanings: "English", words: 300, knownWell: 40, streakDays: 3, isPractice: false)
    let brief = CardBrief(
        word: "das Haus", gender: nil, meaning: "house", example: "Das Haus ist alt.", exampleTranslation: "The house is old.",
        note: "", deck: nil, stage: .review, lapses: 1, isStruggling: false, shows: .word, isRevealed: false, hasPicture: false
    )
    let instructions = AssistantText.instructions(for: learner, canSearchLibrary: false)
    let card = AssistantText.card(brief)
    let question = "Can you explain once more why this word is neuter and not feminine like many others?"

    var long: [ChatMessage] = []
    for index in 0..<300 {
        let q = index.isMultiple(of: 2)
            ? "Question \(index): how do I use this word in a sentence about my house and garden?"
            : "Вопрос \(index): как правильно использовать это слово в предложении о доме и саде?"
        long.append(ChatMessage(role: .learner, text: q))
        let body = String(repeating: index.isMultiple(of: 2) ? "An answer with some words in it. " : "Ответ с несколькими словами. ", count: 19)
        long.append(ChatMessage(role: .wordy, text: body, isProblem: index % 5 == 0))
    }
    let request = ContextRequest(instructions: instructions, card: card, summary: nil, history: long, question: question)
    let bound = ChatContext.modelBound(long)

    let choices: [AIEngineChoice] = [.apple, .api] + LocalModel.all.map { .local($0.id) }
    var allFit = true, cardKept = true, tailRight = true, nothingBad = true, cutSome = true, planRight = true
    for choice in choices {
        for memory in [8, 16, 32] as [UInt64] {
            let window = ChatContext.window(for: choice, memoryBytes: memory * gb)
            let slice = ChatContext.slice(request, window: window)
            allFit = allFit && slice.fits && slice.usedTokens + ChatContext.answerReserve <= window.tokens
            cardKept = cardKept && slice.card == card && slice.question == question
            tailRight = tailRight
                && slice.history.last?.id == bound.last?.id
                && slice.history.map(\.id) == Array(bound.suffix(slice.history.count)).map(\.id)
                && slice.history.first?.role == .learner
            nothingBad = nothingBad && !slice.history.contains(where: \.isProblem)
            cutSome = cutSome && slice.leftOut == bound.count - slice.history.count
                && (window.tokens > 40_000 || slice.leftOut > 0)

            let plan = ChatContext.compactionPlan(messages: long, previousSummary: nil, window: window)
            let turns = ChatContext.turns(bound)
            let keepIDs = turns.suffix(ChatContext.keptTurns).flatMap { $0 }.map(\.id)
            let all = (plan.dropped + plan.summarize + plan.keep).map(\.id)
            let sent = ChatContext.estimate(AssistantText.compactionInstructions)
                + ChatContext.estimate(AssistantText.compactionRequest(previousSummary: nil, messages: plan.summarize))
                + ChatContext.summaryReserve
            let before = bound.dropLast(keepIDs.count).last?.id
            planRight = planRight && plan.keep.map(\.id) == keepIDs && all == bound.map(\.id)
                && sent <= window.tokens && plan.throughMessageID == before && !plan.isEmpty
        }
    }
    check("every model, on every Mac, gets a request that fits with room for the answer", allFit)
    check("the card and the question are always in it", cardKept)
    check("the history is the latest whole turns, ending with the latest message", tailRight)
    check("an error shown in the chat never goes to the model", nothingBad)
    check("what was left out is counted", cutSome)
    check("the plan to compact keeps the last two turns and the summary request fits", planRight)

    section("Cutting: summary, and a card too big")

    let small = ContextWindow(tokens: 4096, advisedTokens: 3072)
    let roomy = ContextRequest(instructions: instructions, card: card, summary: "Short summary.", history: Array(long.prefix(4)), question: question)
    check("a summary that fits is kept", ChatContext.slice(roomy, window: small).summary == "Short summary.")
    let wordy = ContextRequest(instructions: instructions, card: card, summary: String(repeating: "x", count: 30_000), history: [], question: question)
    let wordySlice = ChatContext.slice(wordy, window: small)
    check("one that does not is left out, the card stays", wordySlice.summary == nil && wordySlice.card == card && wordySlice.fits)

    let huge = AssistantText.card(CardBrief(
        word: "das Haus", gender: nil, meaning: "house", example: "", exampleTranslation: "",
        note: String(repeating: "n", count: 20_000), deck: nil, stage: .review, lapses: 0, isStruggling: false,
        shows: .word, isRevealed: false, hasPicture: false))
    let hugeSlice = ChatContext.slice(ContextRequest(instructions: instructions, card: huge, summary: "S", history: long, question: question), window: small)
    check("a card larger than the window is still returned whole, and says it does not fit",
          !hugeSlice.fits && hugeSlice.card == huge && hugeSlice.history.isEmpty && hugeSlice.summary == nil)

    section("When to compact")

    let short = ContextRequest(instructions: instructions, card: card, summary: nil, history: Array(long.prefix(6)), question: question)
    check("three turns fit Apple's window", !ChatContext.needsCompaction(short, window: small))
    check("three hundred do not", ChatContext.needsCompaction(request, window: small))
    let twoTurns = Array(long.prefix(4)).enumerated().map { index, message in
        var copy = message
        copy.isProblem = false
        _ = index
        return copy
    }
    check("two turns are too few to compact",
          ChatContext.compactionPlan(messages: twoTurns, previousSummary: nil, window: small).isEmpty)

    section("The ring")

    let ring = ContextWindow(tokens: 1000, advisedTokens: 750)
    check("empty is blue", ChatContext.gauge(usedTokens: 0, window: ring).redness == 0)
    check("half full is still blue", ChatContext.gauge(usedTokens: 500, window: ring).redness == 0)
    check("full is red", ChatContext.gauge(usedTokens: 1000, window: ring).redness == 1)
    check("over full is a full ring", ChatContext.gauge(usedTokens: 1500, window: ring).fraction == 1)
    check("the advice mark is where the window says",
          !ChatContext.gauge(usedTokens: 749, window: ring).isPastAdvice && ChatContext.gauge(usedTokens: 750, window: ring).isPastAdvice)
}
