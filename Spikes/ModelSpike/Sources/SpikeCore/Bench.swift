import Foundation
import FoundationModels

/// The chat a model is tested in: the app's own instructions, tools and
/// checks over a small library that stays the same from run to run (stage
/// 25d1). Nothing here is a copy of the app — `Model`, `Scheduling` and
/// `FoundationTool` are the app's files, linked in `App/`.
public enum Bench {

    /// Where the bench stands in time: the history below is the month before.
    public static let now = moment(2026, 11, 10, 9)

    nonisolated static func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: - The library

    /// German with meanings in Russian. Hanbuch has a typo, Tisch has no
    /// gender, several words have no example or pronunciation, Travel is a
    /// deck with Airport inside it, and the last month has answers to count.
    static let world: (library: Library, profile: LanguageProfile) = {
        var library = Library()
        let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
        library.upsert(profile)
        let travel = Deck(profileID: profile.id, name: "Travel")
        let airport = Deck(profileID: profile.id, name: "Airport", parentID: travel.id)
        library.upsert(travel)
        library.upsert(airport)

        func word(_ term: String, _ meaning: String, _ gender: Gender? = nil, deck: Deck? = nil,
                  transcription: String = "", example: String = "", translation: String = "", day: Int) -> Entry {
            Entry(profileID: profile.id, deckID: deck?.id, term: term, meaning: meaning, gender: gender,
                  transcription: transcription, example: example, exampleTranslation: translation,
                  createdAt: moment(2026, 10, day))
        }
        let haus = word("Haus", "дом", .neuter, deck: travel, transcription: "[haʊ̯s]",
                        example: "Das Haus ist alt.", translation: "Дом старый.", day: 1)
        let tisch = word("Tisch", "стол", day: 2)
        let brot = word("Brot", "хлеб", .neuter, day: 3)
        let kalt = word("kalt", "холодный", day: 4)
        let flug = word("Flug", "рейс", .masculine, deck: airport, transcription: "[fluːk]", day: 5)
        let gate = word("Gate", "выход на посадку", .neuter, deck: airport,
                        example: "Das Gate ist offen.", translation: "Выход открыт.", day: 6)
        let hanbuch = word("Hanbuch", "справочник", .neuter, day: 7)
        let fernweh = word("Fernweh", "тоска по дальним странам", .neuter,
                           example: "Ich habe Fernweh.", translation: "Меня тянет в дальние края.", day: 8)
        let gemuet = word("Gemütlichkeit", "уют", .feminine, day: 9)
        let koffer = word("Koffer", "чемодан", .masculine, deck: travel, day: 10)
        for entry in [haus, tisch, brot, kalt, flug, gate, hanbuch, fernweh, gemuet, koffer] { library.upsert(entry) }

        // Forgotten lately: Haus three times, Fernweh twice, Tisch once; kalt
        // and Koffer answered well. A minute each.
        let scheduler = FSRSScheduler()
        func answer(_ entry: Entry, _ grade: ReviewGrade, _ day: Int) {
            let current = library.entry(id: entry.id) ?? entry
            library.recordReview(entryID: entry.id, cardID: current.cards[0].id, grade: grade,
                                 at: moment(2026, 11, day), using: scheduler, seconds: 60)
        }
        answer(haus, .again, 5)
        answer(haus, .again, 6)
        answer(haus, .again, 7)
        answer(fernweh, .again, 6)
        answer(fernweh, .again, 8)
        answer(tisch, .again, 7)
        answer(kalt, .good, 9)
        answer(koffer, .good, 9)
        // The lapses the history above stands for (as Tests' readWorld):
        // the scheduler counts a lapse only from a card in review.
        func lapsed(_ entry: Entry, _ times: Int) {
            guard let index = library.entries.firstIndex(where: { $0.id == entry.id }) else { return }
            library.entries[index].cards[0].scheduling.lapses = times
        }
        lapsed(haus, 3)
        lapsed(fernweh, 2)
        lapsed(tisch, 1)
        return (library, library.profile(id: profile.id)!)
    }()

    static var library: Library { world.library }
    static var profile: LanguageProfile { world.profile }

    // MARK: - What the model is told

    /// How the chat is set up for a model: with the tools, or with the
    /// paragraph for an AI that cannot act (DECISIONS п. 153).
    public enum Mode: String, Sendable, Codable, CaseIterable {
        case acting, cannot
    }

    /// The app's instructions for a free chat in Chats (`CardAssistant`): no
    /// card, no library search, memory on with nothing remembered yet.
    /// `engine` is the id of a local model of the catalogue, or `apple`.
    public static func instructions(mode: Mode, engine: String) -> String {
        let learner = LearnerBrief(profile: profile, library: library, streakAsOf: now, isPractice: false)
        var text = WordyToolbox.chatInstructions(
            tutor: AssistantText.instructions(for: learner, canSearchLibrary: false, hasCard: false),
            acts: mode == .acting, offersActions: true)
        let choice: AIEngineChoice = engine == "apple" ? .apple : .local(engine)
        let window = ChatContext.window(for: choice, memoryBytes: ProcessInfo.processInfo.physicalMemory)
        let trends = LearnerTrends.make(library: library, profile: profile, asOf: now)
        if let block = MemoryText.block(facts: [], trends: trends, budgetTokens: MemoryText.budget(for: window)) {
            text += "\n\n" + block
        }
        return text
    }

    /// The first question of a chat, as `CardAssistant.composePrompt` builds
    /// it; the reply language is the task's, not guessed by NaturalLanguage.
    public static func prompt(for task: ToolTasks.Task) -> String {
        var parts: [String] = []
        let facts = library.wordFacts(in: profile)
        if let known = AssistantText.libraryFacts(AssistantText.mentionedWords(in: task.prompt, library: facts)) {
            parts.append(known)
        }
        parts.append(AssistantText.question(task.prompt))
        parts.append(AssistantText.replyLanguage(task.language))
        return parts.joined(separator: "\n\n")
    }

    /// The longest answer and the temperature `CardAssistant` asks for.
    public static func answerTokens(mode: Mode) -> Int {
        mode == .acting ? WordyToolbox.answerTokens : 500
    }
    public static let temperature = 0.3

    /// Whether the app gives this engine tools today (`LocalModel`,
    /// `AppleEngine`): what the run is compared with.
    public static func appActs(engine: String) -> Bool {
        if engine == "apple" { return false } // AppleEngine.acts (DECISIONS п. 182)
        return LocalModel.named(engine)?.capabilities.contains(.toolCalling) ?? false
    }

    // MARK: - The tools

    /// The six tools of `WordyToolbox`, wrapped by the app's `FoundationTool`,
    /// each call written down with what it answered. Apply and Undo are never
    /// pressed: the library stays as it is.
    /// `writeList` is the same model asked without tools, as `CardAssistant`
    /// asks it for a deck on a topic; what it wrote is kept in the log.
    public static func tools(
        log: BenchLog,
        writeList: (@MainActor @Sendable (String, String, Int) async throws -> String)? = nil
    ) -> [any Tool] {
        var source = WordyToolSource(
            profileID: profile.id,
            library: { Bench.library },
            now: { Bench.now },
            apply: { _ in .failure(.nothingToDo) },
            undo: { _ in WordyUndoResult() }
        )
        if let writeList {
            source.writeList = { instructions, request, tokens in
                let list = try await writeList(instructions, request, tokens)
                log.addList(list)
                return list
            }
        }
        let languages = (LanguageCatalog.englishName(for: profile.learningCode), LanguageCatalog.englishName(for: profile.nativeCode))
        let tools = WordyToolbox.tools(source, languages: languages, started: { _ in }, proposed: { _ in nil })
        return tools.compactMap { tool -> (any Tool)? in
            let logged = AITool(name: tool.name, description: tool.description, parameters: tool.parameters) { arguments in
                let reply = try await tool.call(arguments)
                await log.add(ToolCallRecord(name: tool.name, arguments: arguments), reply: reply)
                return reply
            }
            return FoundationTool(logged)
        }
    }

    // MARK: - Replaying a call

    /// What the app makes of a call: the same `WordyToolbox.reply` the chat
    /// runs, on the same library. Deterministic, so a saved call is judged
    /// the way it was judged live.
    struct Outcome {
        var text: String
        var started: Bool
        var proposal: WordyProposal?
        /// The call was understood: something proposed, started or answered.
        var accepted: Bool
    }

    static func replay(_ call: ToolCallRecord, lists: [String] = []) -> Outcome {
        let wordyCall = WordyToolCall(name: call.name, arguments: call.arguments)
        // A deck on a topic: what the written list proposes, as the chat
        // would have proposed it.
        if let request = topicRequest(call) {
            switch TopicDeck.proposal(from: lists.last ?? "", for: request, profile: profile, in: library) {
            case .success(let proposal):
                return Outcome(text: WordyToolbox.proposedReply(proposal), started: false, proposal: proposal, accepted: true)
            case .failure(let problem):
                return Outcome(text: problem.explanation, started: false, proposal: nil, accepted: false)
            }
        }
        let result = WordyToolbox.reply(to: wordyCall, profileID: profile.id, in: library, asOf: now)
        let name = call.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let accepted: Bool
        switch name {
        case WordyTools.fillMissing:
            if case .success = WordyTools.fillRequest(from: wordyCall, profileID: profile.id, in: library) { accepted = true } else { accepted = false }
        case WordyTools.getStatistics:
            if case .success = WordyTools.statisticsQuestion(from: wordyCall) { accepted = true } else { accepted = false }
        case WordyTools.startSession:
            accepted = result.start != nil
        default:
            accepted = result.proposal != nil
        }
        return Outcome(text: result.text, started: result.start != nil, proposal: result.proposal, accepted: accepted)
    }

    /// The words an `add_words` call asks for, as the app reads them.
    static func newWords(_ call: ToolCallRecord) -> [WordyNewWord] {
        let wordyCall = WordyToolCall(name: call.name, arguments: call.arguments)
        guard case .success(.addWords(_, _, let words)) = WordyTools.action(from: wordyCall, profileID: profile.id, in: library)
        else { return [] }
        return words
    }

    static func topicRequest(_ call: ToolCallRecord) -> TopicDeck.Request? {
        guard call.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == WordyTools.addWords else { return nil }
        return TopicDeck.request(from: WordyToolCall(name: call.name, arguments: call.arguments), profileID: profile.id, in: library)
    }

    /// The new words a deck on a topic would add, from the list written for it.
    static func topicWords(_ call: ToolCallRecord, lists: [String]) -> [WordyNewWord] {
        guard let proposal = replay(call, lists: lists).proposal else { return [] }
        return proposal.newEntries.map {
            WordyNewWord(term: $0.term, meaning: $0.meaning, gender: $0.gender, example: $0.example,
                         exampleTranslation: $0.exampleTranslation)
        }
    }

    /// The word without its article, as the app files it.
    static func bare(_ term: String) -> String {
        LanguageGenders.split(term: term, language: profile.learningCode).term
    }
}

/// Every call the tools received in one chat, in order, with the answer.
public final class BenchLog {
    public private(set) var calls: [ToolCallRecord] = []
    public private(set) var replies: [String] = []
    public private(set) var lists: [String] = []
    public init() {}
    func add(_ call: ToolCallRecord, reply: String) {
        calls.append(call)
        replies.append(reply)
    }
    func addList(_ list: String) {
        lists.append(list)
    }
    public func drain() -> (calls: [ToolCallRecord], replies: [String], lists: [String]) {
        defer { calls = []; replies = []; lists = [] }
        return (calls, replies, lists)
    }
}
