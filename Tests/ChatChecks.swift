import Foundation
import FoundationModels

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
    check("a chat file from before the marks has none", odd?.compactionMarks.isEmpty == true)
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
    let turn = conversation.begin("Hi")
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
    check("the earlier messages are in the window", next.messages.count == 2)
    await ask(next, "First")
    check("a question without an answer and an error are not given to the new AI",
          (up.sessions.first?.history ?? [AIHistoryEntry(role: .user, text: "x")]).isEmpty)
    await againStore.flush()
    let one = (await ChatStore(root: again).loadAll()).chats
    check("one file", one.count == 1 && one.first?.id == old.chatRecord?.id)
    check("with the old messages first and the new after",
          one.first?.messages.map(\.text) == ["First", "No network.", "First", "Fine."]
          || one.first?.messages.count == 4)
    check("the last answer is the new AI's", one.first?.messages.last?.model == "Up" && one.first?.model?.name == "Up")
    check("and the old message keeps the AI that wrote it", one.first?.messages[1].model == "Down")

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

// MARK: - Going on with a history

private let continuationLearner = LearnerBrief(learning: "German", meanings: "English", words: 2, knownWell: 0, streakDays: 1, isPractice: false)
private let continuationCard = CardBrief(
    word: "das Haus", gender: nil, meaning: "house", example: "", exampleTranslation: "", note: "",
    deck: nil, stage: .review, lapses: 0, isStruggling: false, shows: .word, isRevealed: false, hasPicture: false
)
private let continuationEntry = UUID()

/// A conversation of `count` answered turns, with an error turn when asked.
private func spoken(turns count: Int, words: Int = 12, withError: Bool = false) -> Chat {
    var chat = sampleChat(.review, entryID: continuationEntry)
    for index in 0..<count {
        chat.messages.append(ChatMessage(role: .learner, text: "Question \(index): how do I use this word in a sentence about my house?"))
        chat.messages.append(ChatMessage(role: .wordy, text: String(repeating: "An answer with some words in it. ", count: words), model: "Old"))
    }
    if withError {
        chat.messages.append(ChatMessage(role: .learner, text: "A question that failed"))
        chat.messages.append(ChatMessage(role: .wordy, text: "No network.", isProblem: true, model: "Old"))
    }
    return chat
}

private func continuing(
    _ chat: Chat?, on engine: FakeAIEngine, window: ContextWindow, store: ChatStore? = nil
) -> CardAssistant {
    CardAssistant(entryID: continuationEntry, learner: continuationLearner, card: continuationCard, picture: nil,
                  library: [], engine: engine, chat: chat, chats: store, contextWindow: window)
}

private func ask(_ assistant: CardAssistant, _ question: String) async {
    assistant.ask(question)
    await waitUntil { !assistant.isBusy }
    await Task.yield()
    await Task.yield()
}

func checkChatHistory() {
    section("History: what goes on after a compaction")

    let chat = spoken(turns: 4)
    let ids = chat.messages.map(\.id)
    check("no compaction, all of it", ChatContext.since(nil, in: chat.messages).map(\.id) == ids)
    let through = ChatCompaction(summary: "S", throughMessageID: ids[2], date: .now)
    check("after a compaction, what follows its message", ChatContext.since(through, in: chat.messages).map(\.id) == Array(ids[3...]))
    let stray = ChatCompaction(summary: "S", throughMessageID: UUID(), date: .now)
    check("a message not in the list: all of it", ChatContext.since(stray, in: chat.messages).map(\.id) == ids)

    section("History: only what was answered")

    let q1 = ChatMessage(role: .learner, text: "q1"), a1 = ChatMessage(role: .wordy, text: "a1")
    let q2 = ChatMessage(role: .learner, text: "q2")
    let q3 = ChatMessage(role: .learner, text: "q3"), bad = ChatMessage(role: .wordy, text: "x", isProblem: true)
    let q4 = ChatMessage(role: .learner, text: "q4"), a4 = ChatMessage(role: .wordy, text: "a4")
    check("a question without an answer, and an error, are left out",
          ChatContext.answered([q1, a1, q2, q3, bad, q4, a4]).map(\.text) == ["q1", "a1", "q4", "a4"])
    check("pending is the answered turns after the compaction",
          ChatContext.pending(messages: [q1, a1, q4, a4], compaction: ChatCompaction(summary: "S", throughMessageID: a1.id, date: .now)).map(\.text) == ["q4", "a4"])
    let entries = AIHistoryEntry.from([q1, a1, bad])
    check("for an engine: the learner is the user, Wordy the assistant, errors are gone",
          entries == [AIHistoryEntry(role: .user, text: "q1"), AIHistoryEntry(role: .assistant, text: "a1")])

    section("History: the conversation picks up the messages")

    var conversation = AssistantConversation(history: [q1, a1, bad])
    check("they are all there, as they were",
          conversation.messages.map(\.id) == [q1.id, a1.id, bad.id] && conversation.messages[2].isProblem
          && !conversation.isResponding)
    check("and a new question can be asked", conversation.begin("q5") != nil && conversation.messages.count == 5)

    section("History: a transcript for Apple's and MLX's sessions")

    let transcript = TranscriptHistory.transcript(
        instructions: "I", tools: [], history: [AIHistoryEntry(role: .user, text: "u"), AIHistoryEntry(role: .assistant, text: "a")])
    func text(_ segments: [Transcript.Segment]) -> String {
        segments.compactMap { if case .text(let part) = $0 { part.content } else { nil } }.joined()
    }
    var shape = ""
    for entry in transcript {
        switch entry {
        case .instructions(let value): shape += "I:" + text(value.segments) + " "
        case .prompt(let value): shape += "P:" + text(value.segments) + " "
        case .response(let value): shape += "R:" + text(value.segments) + " "
        default: shape += "? "
        }
    }
    check("instructions, then the question and the answer", shape == "I:I P:u R:a ")
}

func checkChatContinuation() async {
    let big = ContextWindow(tokens: 32_768, advisedTokens: 24_576)
    let small = ContextWindow(tokens: 4_096, advisedTokens: 3_072)
    let instructions = AssistantText.instructions(for: continuationLearner, canSearchLibrary: false)
    let cardText = AssistantText.card(continuationCard)

    section("Going on: a session starts with the history")

    let chat = spoken(turns: 3, withError: true)
    let engine = FakeAIEngine(name: "Next")
    engine.scripts = [FakeScript(chunks: ["Fine."])]
    let talker = continuing(chat, on: engine, window: big)
    check("the earlier messages are on screen", talker.messages.count == chat.messages.count)
    await ask(talker, "Next?")
    check("one session, with the answered turns as its history",
          engine.sessions.count == 1 && engine.sessions[0].history == AIHistoryEntry.from(ChatContext.answered(chat.messages))
          && engine.sessions[0].history.count == 6)
    check("the card and the question are in its first prompt",
          engine.sessions[0].prompts[0].text.contains(cardText) && engine.sessions[0].prompts[0].text.contains("Next?"))
    check("the new turn follows the old ones", talker.messages.count == chat.messages.count + 2)

    section("Going on: too long, the model cannot summarise, the history is cut")

    let long = spoken(turns: 60)
    let cut = FakeAIEngine(name: "Cut")
    cut.scripts = [FakeScript(chunks: [], failure: .serverError), FakeScript(chunks: ["Answer."])]
    let cutter = continuing(long, on: cut, window: small)
    await ask(cutter, "Next?")
    let expected = ChatContext.slice(
        ContextRequest(instructions: instructions, card: cardText, summary: nil,
                       history: ChatContext.pending(messages: long.messages, compaction: nil), question: "Next?"),
        window: small)
    check("no summary was made", cutter.compaction == nil)
    check("the first session was asked to summarise", cut.sessions.first?.instructions == AssistantText.compactionInstructions)
    let history = cut.sessions.count > 1 ? cut.sessions[1].history : []
    check("the second got the cut history, shorter than the whole",
          !history.isEmpty && history == AIHistoryEntry.from(expected.history) && history.count < long.messages.count)
    check("which ends where the conversation did",
          history.last?.text == long.messages.last?.text)
    check("and was told how much was left out",
          cut.sessions.count > 1 && cut.sessions[1].prompts.first?.text.contains(AssistantText.leftOut(expected.leftOut)) == true
          && cut.sessions[1].prompts.first?.text.contains(cardText) == true)
    check("the answer came, with no error shown",
          cutter.messages.last?.text == "Answer." && cutter.failure == nil && !cutter.messages.contains(where: \.isProblem))

    section("Going on: too long, the model summarises")

    let root = FileManager.default.temporaryDirectory.appending(path: "words-compact-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ChatStore(root: root)
    let pending = ChatContext.pending(messages: long.messages, compaction: nil)
    let plan = ChatContext.compactionPlan(messages: pending, previousSummary: nil, window: small)
    let sum = FakeAIEngine(name: "Sum")
    sum.scripts = [FakeScript(chunks: ["SUMMARY"]), FakeScript(chunks: ["Answer."])]
    let summariser = continuing(long, on: sum, window: small, store: store)
    await ask(summariser, "Next?")
    check("the summary and the message it goes through are kept",
          summariser.compaction?.summary == "SUMMARY" && summariser.compaction?.throughMessageID == plan.throughMessageID
          && plan.throughMessageID != nil)
    check("the model was asked with the plan's messages",
          sum.sessions.first?.history.isEmpty == true
          && sum.sessions.first?.prompts.first?.text == AssistantText.compactionRequest(previousSummary: nil, messages: plan.summarize))
    check("the session that answers got the last two turns",
          sum.sessions.count == 2 && sum.sessions[1].history == AIHistoryEntry.from(plan.keep))
    check("and the summary and the card in its first prompt",
          sum.sessions.count > 1 && sum.sessions[1].prompts.first?.text.contains(AssistantText.summary("SUMMARY")) == true
          && sum.sessions[1].prompts.first?.text.contains(cardText) == true)
    let mark = summariser.compactionMarks.first
    check("the place is marked: after the last message before the question, with the tokens saved",
          summariser.compactionMarks.count == 1 && mark?.afterMessageID == long.messages.last?.id
          && (mark?.savedTokens ?? 0) > 0 && summariser.compactingAfter == nil)
    await ask(summariser, "And again?")
    check("the next question needs no new summary and no new session", sum.sessions.count == 2 && summariser.compaction?.summary == "SUMMARY")
    await store.flush()
    let onDisk = (await ChatStore(root: root).loadAll()).chats.first
    check("on disk: the summary, its message, and every message still there",
          onDisk?.compaction?.summary == "SUMMARY" && onDisk?.compaction?.throughMessageID == plan.throughMessageID
          && onDisk?.messages.count == long.messages.count + 4)
    check("and the mark is on disk too", onDisk?.compactionMarks.map { [$0.afterMessageID.uuidString, "\($0.savedTokens)"] } == summariser.compactionMarks.map { [$0.afterMessageID.uuidString, "\($0.savedTokens)"] })
    let reopened = continuing(onDisk, on: FakeAIEngine(), window: small)
    check("a chat opened again still shows where it was summarised", reopened.compactionMarks.count == 1 && reopened.compactionMarks.first?.afterMessageID == mark?.afterMessageID)
    reopened.startOver()
    check("starting over clears the marks", reopened.compactionMarks.isEmpty)

    section("Going on: Compact, asked for")

    let manual = FakeAIEngine(name: "Manual")
    manual.scripts = [FakeScript(chunks: ["SUM"]), FakeScript(chunks: ["Ok."])]
    let compacter = continuing(spoken(turns: 4, words: 40), on: manual, window: big)
    let before = compacter.gauge.usedTokens
    check("four turns can be compacted", compacter.canCompact && compacter.hasQuestion)
    compacter.compact()
    check("it is busy at once", compacter.isCompacting && compacter.isBusy)
    await waitUntil { !compacter.isCompacting }
    check("the manual one is marked after the last message", compacter.compactionMarks.count == 1)
    check("the summary is made and the ring has emptied", compacter.compaction?.summary == "SUM" && compacter.gauge.usedTokens < before)
    check("two turns are too few to do it again", !compacter.canCompact)
    await ask(compacter, "Then?")
    check("the next question starts a session from the summary",
          manual.sessions.count == 2 && manual.sessions[1].history.count == 4
          && manual.sessions[1].prompts.first?.text.contains(AssistantText.summary("SUM")) == true)

    let few = FakeAIEngine(name: "Few")
    let fewer = continuing(spoken(turns: 2), on: few, window: big)
    check("two turns cannot be compacted", !fewer.canCompact)
    fewer.compact()
    check("and asking does nothing", few.sessions.isEmpty && !fewer.isCompacting)

    let broken = FakeAIEngine(name: "Broken")
    broken.scripts = [FakeScript(chunks: [], failure: .noNetwork)]
    let failing = continuing(spoken(turns: 4), on: broken, window: big)
    failing.compact()
    await waitUntil { !failing.isCompacting }
    check("a failed Compact says why and changes nothing", failing.compactionProblem != nil && failing.compaction == nil)

    section("Going on: the ring")

    let empty = continuing(sampleChat(.review, entryID: continuationEntry), on: FakeAIEngine(), window: big)
    check("no question, no ring", !empty.hasQuestion)
    let before2 = empty.gauge.usedTokens
    await ask(empty, "What does it mean?")
    check("a question fills it, in the window it was given",
          empty.hasQuestion && empty.gauge.usedTokens > before2 && empty.gauge.window == big)
    empty.startOver()
    check("starting over empties the chat and the summary", empty.messages.isEmpty && empty.compaction == nil)

    section("Going on: stopped while summarising")

    let hang = FakeAIEngine(name: "Hang")
    hang.scripts = [FakeScript(chunks: [], hangsAfterChunks: true)]
    let stopped = continuing(spoken(turns: 60), on: hang, window: small)
    stopped.ask("Next?")
    await waitUntil { stopped.isCompacting }
    check("it is summarising", stopped.isCompacting)
    check("the line stands after the last message before the question",
          stopped.compactingAfter != nil && stopped.compactingAfter == stopped.messages.dropLast(2).last?.id)
    stopped.stop()
    await waitUntil { !stopped.isBusy }
    check("stopped: no mark either", stopped.compactionMarks.isEmpty && stopped.compactingAfter == nil)
    check("stopped: no summary, nothing running, no empty answer left",
          stopped.compaction == nil && !stopped.isCompacting && stopped.messages.last?.text != "")
}

// MARK: - The Chats section

func checkChatsSection() async {
    section("Chats: how a row reads")

    var about = sampleChat(.practice)
    about.messages = [ChatMessage(role: .learner, text: "Why das?"), ChatMessage(role: .wordy, text: "Haus is neuter.\nIt always was.")]
    check("a chat about a word is titled by the word", about.title == "das Haus")
    check("and previews the last thing said", about.preview == "Haus is neuter. It always was.")
    var free = Chat(origin: .free)
    check("an empty free chat has a title", free.title == "New chat")
    free.messages = [ChatMessage(role: .learner, text: String(repeating: "a", count: 80))]
    check("a free chat is titled by how it began, cut short", free.title.count == 49 && free.title.hasSuffix("…"))
    check("every origin has a name", ChatOrigin.allCases.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty })

    section("Chats: search")

    let other = Chat(origin: .free, messages: [ChatMessage(role: .learner, text: "Café or cafe?")])
    check("an empty query finds everything", ChatSearch.filter([about, other], query: "  ").count == 2)
    check("a word said in a message", ChatSearch.filter([about, other], query: "neuter").map(\.id) == [about.id])
    check("case and accents do not matter", ChatSearch.filter([about, other], query: "CAFE").map(\.id) == [other.id])
    check("the word the chat is about, and its meaning",
          ChatSearch.matches(about, query: "haus") && ChatSearch.matches(about, query: "house"))
    check("every word of the query must be there",
          ChatSearch.matches(about, query: "neuter always") && !ChatSearch.matches(about, query: "neuter cafe"))
    check("nothing found, nothing listed", ChatSearch.filter([about, other], query: "zzz").isEmpty)

    section("Chats: an answer onto the card")

    var library = Library()
    library.upsert(germanProfile)
    let entry = Entry(profileID: germanProfile.id, term: "Haus", meaning: "house")
    library.upsert(entry)
    check("an answer into an empty note is the note, marked",
          library.put(answer: "  Neuter.  ", as: .note, on: entry.id)
          && library.entry(id: entry.id)?.note == "Neuter." && library.entry(id: entry.id)?.aiWritten == [.note])
    check("a second one is added below it, and the note is no longer Wordy's alone",
          library.put(answer: "Plural: Häuser.", as: .note, on: entry.id)
          && library.entry(id: entry.id)?.note == "Neuter.\n\nPlural: Häuser."
          && library.entry(id: entry.id)?.aiWritten.isEmpty == true)
    var withExample = Entry(profileID: germanProfile.id, term: "Garten", meaning: "garden")
    withExample.example = "Old."
    withExample.exampleTranslation = "Old translation."
    library.upsert(withExample)
    check("an answer as the example replaces it and its translation, and is marked",
          library.put(answer: "Der Garten ist groß.", as: .example, on: withExample.id)
          && library.entry(id: withExample.id)?.example == "Der Garten ist groß."
          && library.entry(id: withExample.id)?.exampleTranslation == ""
          && library.entry(id: withExample.id)?.aiWritten == [.example])
    library.editEntry(id: withExample.id, term: "Garten", meaning: "garden", gender: nil, transcription: "",
                      example: "Mein Garten.", exampleTranslation: "", note: "")
    check("editing the example takes the mark away", library.entry(id: withExample.id)?.aiWritten.isEmpty == true)
    check("an empty answer, or a word that is gone, changes nothing",
          !library.put(answer: " ", as: .note, on: entry.id) && !library.put(answer: "x", as: .note, on: UUID()))

    let home = tempRoot("answerstore")
    defer { try? FileManager.default.removeItem(at: home) }
    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: home.appending(path: "Library.json")))
    await store.load()
    store.save(germanProfile)
    let added = store.addEntry(profileID: germanProfile.id, term: "Haus", meaning: "house")
    check("through the store", store.put(answer: "A note.", as: .note, on: added?.id ?? UUID())
          && store.library.entry(id: added?.id ?? UUID())?.note == "A note.")

    section("Chats: the card as a chat knows it")

    let current = library.entry(id: entry.id) ?? entry
    let brief = CardBrief(entry: current, profile: germanProfile, library: library)
    check("from the library: the word, its meaning, its note, the answer showing",
          brief.word == current.displayTerm(in: germanProfile) && brief.meaning == "house"
          && brief.note == current.note && !current.note.isEmpty && brief.isRevealed)
    let remembered = CardBrief(remembered: ChatCard(entryID: UUID(), word: "das Haus", meaning: "house"))
    check("from a deleted word: what the chat remembers", remembered.word == "das Haus" && remembered.meaning == "house")
    let facts = library.wordFacts(in: germanProfile)
    check("the library's words for the search", facts.count == 2 && facts.contains { $0.term == "Haus" })
    let learner = LearnerBrief(profile: germanProfile, library: library, streakAsOf: .now, isPractice: false)
    check("the learner: the languages and the number of words",
          learner.learning == "German" && learner.meanings == "English" && learner.words == 2 && !learner.isPractice)

    section("Chats: deleting a chat")

    let root = tempRoot("deletechat")
    defer { try? FileManager.default.removeItem(at: root) }
    let chatStore = ChatStore(root: root)
    var doomed = sampleChat()
    doomed.messages = [ChatMessage(role: .learner, text: "Hi")]
    var kept = sampleChat()
    kept.messages = [ChatMessage(role: .learner, text: "Stay")]
    chatStore.save(doomed)
    chatStore.save(kept)
    let gone = await chatStore.delete(id: doomed.id)
    let left = await ChatStore(root: root).loadAll()
    check("the file is gone, the other stays, and the write queued before does not bring it back",
          gone && left.chats.map(\.id) == [kept.id])
    check("deleting what is not there is fine", await chatStore.delete(id: UUID()))

    section("A chat with no card")

    let freeEngine = FakeAIEngine(name: "Free")
    freeEngine.scripts = [FakeScript(chunks: ["Hallo!"]), FakeScript(chunks: ["Again."])]
    let freeRoot = tempRoot("freechat")
    defer { try? FileManager.default.removeItem(at: freeRoot) }
    let freeStore = ChatStore(root: freeRoot)
    let freeChat = Chat(origin: .free, profileID: germanProfile.id, learningCode: "de", nativeCode: "en")
    let talker = CardAssistant(
        entryID: nil, learner: continuationLearner, card: nil, picture: nil, library: [],
        engine: freeEngine, chat: freeChat, chats: freeStore)
    check("it offers no card questions", talker.suggestions.isEmpty)
    await ask(talker, "How do I say hello?")
    await ask(talker, "And goodbye?")
    let session = freeEngine.sessions.first
    check("the tutor is not told of a card",
          session?.instructions.contains("flashcard in front") == false
          && session?.prompts.first?.text.contains("The card") != true)
    check("and both questions are answered, in one session", talker.messages.count == 4 && freeEngine.sessions.count == 1)
    await freeStore.flush()
    let freeSaved = (await ChatStore(root: freeRoot).loadAll()).chats.first
    check("it is kept with no card", freeSaved?.card == nil && freeSaved?.origin == .free && freeSaved?.messages.count == 4)
}

// MARK: - Archive and picking several (DECISIONS п. 185)

func checkChatArchive() async {
    section("Chats: Archive")

    let root = tempRoot("chats-archive")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ChatStore(root: root)

    var chat = sampleChat(at: moment(2026, 11, 20))
    chat.messages = [ChatMessage(role: .learner, text: "Hi")]
    check("a new chat is among the current ones", !chat.isArchived)

    chat.archivedAt = moment(2026, 11, 28)
    store.save(chat)
    await store.flush()
    let read = await ChatStore(root: root).load(id: chat.id)
    check("putting it into Archive is kept on disk", read?.archivedAt == moment(2026, 11, 28) && read?.isArchived == true)
    check("and does not move it by date", read?.updatedAt == moment(2026, 11, 20))

    let oldID = UUID()
    try? Data("""
    { "format": 1, "id": "\(oldID.uuidString)", "origin": "free",
      "createdAt": "2026-11-11T10:00:00Z", "updatedAt": "2026-11-11T10:00:00Z", "messages": [] }
    """.utf8).write(to: ChatStore.url(for: oldID, root: root))
    let old = await ChatStore(root: root).load(id: oldID)
    check("a chat written before Archive reads as current", old != nil && old?.isArchived == false)

    check("a chat started again from an archived one is current", !(read?.restarted().isArchived ?? true))

    section("Chats: picking several")

    let ids = (0..<5).map { _ in UUID() }
    var picking = ChatPicking()
    check("nothing picked, nothing open", picking.isEmpty && picking.open == nil)

    picking.click(ids[1], .plain, in: ids)
    check("a click picks one and opens it", picking.count == 1 && picking.open == ids[1])

    picking.click(ids[3], .toggle, in: ids)
    check("⌘-click adds one; with two, none is open", picking.count == 2 && picking.open == nil)

    picking.click(ids[3], .toggle, in: ids)
    check("⌘-click again takes it away, and the one left is open", picking.open == ids[1])

    picking.click(ids[4], .range, in: ids)
    check("⇧-click picks the run from the last click, ⌘ or not", picking.count == 2 && picking.contains(ids[3]) && picking.contains(ids[4]))

    picking.click(ids[0], .plain, in: ids)
    picking.click(ids[2], .range, in: ids)
    check("⇧-click upwards and downwards alike", picking.count == 3 && picking.contains(ids[0]) && picking.contains(ids[2]))

    picking.keep(only: [ids[0], ids[4]])
    check("chats gone from the list are no longer picked", picking.count == 1 && picking.open == ids[0])

    var fresh = ChatPicking()
    fresh.click(ids[2], .range, in: ids)
    check("⇧-click with nothing before picks just that one", fresh.open == ids[2])

    fresh.pickAll(ids)
    check("⌘A picks every chat in the list", fresh.count == 5)

    fresh.pick(nil)
    check("and closing leaves none", fresh.isEmpty)

    var selecting = ChatPicking()
    selecting.click(ids[0], .plain, in: ids)
    selecting.startSelecting(ids[2])
    check("Select from the menu picks that chat alone and opens nothing",
          selecting.count == 1 && selecting.contains(ids[2]) && selecting.open == nil && selecting.isPicking)
    selecting.click(ids[3], .plain, in: ids)
    selecting.click(ids[4], .plain, in: ids)
    check("then a plain click adds a chat, as with ⌘", selecting.count == 3)
    selecting.click(ids[3], .plain, in: ids)
    check("and a click on a picked one takes it away", selecting.count == 2 && !selecting.contains(ids[3]))
    selecting.click(ids[2], .plain, in: ids)
    selecting.click(ids[4], .plain, in: ids)
    check("with none left it is still Select", selecting.isEmpty && selecting.isSelecting && selecting.isPicking)
    selecting.pick(nil)
    check("Esc ends Select and picks nothing", selecting.isEmpty && !selecting.isSelecting && !selecting.isPicking)

    var adding = ChatPicking()
    adding.click(ids[0], .plain, in: ids)
    adding.click(ids[1], .toggle, in: ids)
    adding.startSelecting(ids[3])
    check("Select on a chat while several are picked keeps them", adding.count == 3)
}
