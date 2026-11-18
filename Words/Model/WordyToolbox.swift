import Foundation

/// Where Wordy's tools read from: the language, and the library as it is when
/// a tool is called.
nonisolated struct WordyToolSource: Sendable {
    let profileID: UUID
    let library: @MainActor @Sendable () -> Library
    let now: @MainActor @Sendable () -> Date
    /// Writes a card of changes (Apply); nothing is written when it is refused.
    let apply: @MainActor @Sendable (WordyProposal) -> Result<WordyReceipt, WordyRefusal>
    /// Takes an applied card back (Undo).
    let undo: @MainActor @Sendable (WordyReceipt) -> WordyUndoResult
    /// Asks the same AI, without tools, for a list of words: the instructions,
    /// the request and the longest answer. `nil` where no list can be written,
    /// and a deck on a topic is then turned down (`TopicDeck`).
    var writeList: (@MainActor @Sendable (_ instructions: String, _ request: String, _ maximumTokens: Int) async throws -> String)? = nil
}

/// The tools a chat gives a model that can act (F29): all six. The ones that
/// write only propose; the learner decides with Apply on a card (16b).
nonisolated enum WordyToolbox {

    /// In the order they are offered.
    static let offered: [String] = WordyTools.all.map(\.name)

    /// The longest answer of a session with tools (DECISIONS п. 152): a call
    /// with a long list does not fit in 500.
    static let answerTokens = 1200

    /// What a call answers, what it would start and what it would change.
    /// Writes nothing.
    static func reply(
        to call: WordyToolCall,
        profileID: UUID,
        in library: Library,
        asOf date: Date,
        calendar: Calendar = .current
    ) -> (text: String, start: WordyStart?, proposal: WordyProposal?) {
        let name = call.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch name {
        case WordyTools.startSession:
            let launch: WordyLaunch
            switch WordyTools.launch(from: call, profileID: profileID, in: library, asOf: date, calendar: calendar) {
            case .success(let found): launch = found
            case .failure(let refusal): return (refusal.explanation, nil, nil)
            }
            switch WordyStart.make(from: launch, profileID: profileID, in: library, asOf: date, calendar: calendar) {
            case .failure(let refusal):
                return (refusal.explanation, nil, nil)
            case .success(let start):
                var text = start.toolReply
                if launch.kind == .review, launch.filter == .difficult {
                    text = start.promptLine
                        + " Reviews follow the schedule, so this is a practice of these words." // not UI: English for the model
                        + " The learner starts it with the Start button under your answer; nothing has started yet. Tell them in one short sentence." // not UI: English for the model
                }
                return (text, start, nil)
            }
        case WordyTools.getStatistics:
            switch WordyTools.statisticsQuestion(from: call) {
            case .failure(let refusal):
                return (refusal.explanation, nil, nil)
            case .success(let question):
                guard let profile = library.profile(id: profileID) else { return (WordyRefusal.unknownLanguage.explanation, nil, nil) }
                return (WordyStatistics.answer(question, library: library, profile: profile, asOf: date, calendar: calendar), nil, nil)
            }
        case WordyTools.addWords where TopicDeck.request(from: call, profileID: profileID, in: library) != nil:
            // Written by a request of its own (`topicReply`); here there is
            // nobody to ask.
            return (WordyRefusal.listUnavailable.explanation, nil, nil)
        case WordyTools.addWords, WordyTools.editWord, WordyTools.changeStudySettings:
            switch WordyTools.action(from: call, profileID: profileID, in: library) {
            case .failure(let refusal):
                return (refusal.explanation, nil, nil)
            case .success(let action):
                switch WordyChanges.propose(action, in: library) {
                case .failure(let refusal): return (refusal.explanation, nil, nil)
                case .success(let proposal): return (proposedReply(proposal), nil, proposal)
                }
            }
        case WordyTools.fillMissing:
            switch WordyTools.fillRequest(from: call, profileID: profileID, in: library) {
            case .failure(let refusal): return (refusal.explanation, nil, nil)
            case .success(let request): return (fillReply(request, library: library), nil, nil)
            }
        default:
            if case .failure(.forbidden(let kind)) = WordyTools.action(from: call, profileID: profileID, in: library) {
                return (WordyRefusal.forbidden(kind).explanation, nil, nil)
            }
            return (WordyRefusal.unknownTool(call.name).explanation, nil, nil)
        }
    }

    /// The tools for a session. `started` hears what a call would start;
    /// `proposed` hears what a call would change and may turn it down.
    /// `languages` names the language learned and the one the meanings are
    /// in ("German", "Russian"): told "the meaning in their own language", a
    /// model asked in English wrote English meanings into a Russian library.
    static func tools(
        _ source: WordyToolSource,
        languages: (learning: String, meanings: String)? = nil,
        memory: WordyCallMemory? = nil,
        started: @escaping @MainActor @Sendable (WordyStart) -> Void,
        proposed: @escaping @MainActor @Sendable (WordyProposal) -> WordyRefusal?
    ) -> [AITool] {
        let memory = memory ?? WordyCallMemory()
        return offered.compactMap { name -> AITool? in
            guard let spec = WordyTools.spec(named: name) else { return nil }
            let parameters = languages.map { WordyTools.parameters(of: spec, learning: $0.learning, meanings: $0.meanings) } ?? spec.parameters
            return AITool(name: spec.name, description: spec.description, parameters: parameters) { arguments in
                let call = WordyToolCall(name: spec.name, arguments: arguments)
                // The same call again: small models looped on fill_missing
                // until the answer ran out (stage 25d2).
                switch await memory.repeated(call) {
                case .none: break
                case .again(let earlier): return earlier + " " + repeatedNote
                // Told to stop and still calling: the answer ends here, with
                // what it proposed so far, rather than loop until it runs out.
                case .stuck: throw WordyToolLoop()
                }
                let text = await answer(call, spec: spec, source: source, started: started, proposed: proposed)
                await memory.remember(call, answer: text)
                return text
            }
        }
    }

    private static func answer(
        _ call: WordyToolCall,
        spec: WordyToolSpec,
        source: WordyToolSource,
        started: @escaping @MainActor @Sendable (WordyStart) -> Void,
        proposed: @escaping @MainActor @Sendable (WordyProposal) -> WordyRefusal?
    ) async -> String {
        let library = await source.library()
        let now = await source.now()
        if spec.name == WordyTools.addWords,
           let request = TopicDeck.request(from: call, profileID: source.profileID, in: library) {
            return await topicReply(request, source: source, proposed: proposed)
        }
        let result = reply(to: call, profileID: source.profileID, in: library, asOf: now)
        if let proposal = result.proposal, let refusal = await proposed(proposal) {
            return refusal.explanation
        }
        if let start = result.start { await started(start) }
        return result.text
    }

    /// Said after the answer to a call made again.
    static let repeatedNote = "(You made this same call just before; its answer is above. Do not call it again. Go on with the next step — write the missing values with edit_word or add_words — or answer the learner now.)" // not UI: English for the model

    /// A deck on a topic: the list is written by a request of its own, read
    /// like every list, and proposed like every change.
    static func topicReply(
        _ request: TopicDeck.Request,
        source: WordyToolSource,
        proposed: @escaping @MainActor @Sendable (WordyProposal) -> WordyRefusal?
    ) async -> String {
        guard let writeList = source.writeList,
              let profile = await source.library().profile(id: source.profileID)
        else { return WordyRefusal.listUnavailable.explanation }
        let existing = await source.library().entries(in: source.profileID)
        var asked = TopicDeck.request(request, profile: profile, existing: existing)
        var result: Result<WordyProposal, WordyWordList.Problem> = .failure(.unreadable)
        // Once more if the meanings came in another language: it is the
        // list-writing request that went wrong, not the chat.
        for attempt in 0..<2 {
            let answer: String
            do {
                answer = try await writeList(WordyWordList.instructions(for: profile), asked,
                                             WordyWordList.answerTokens(for: request.count))
            } catch {
                return WordyWordList.Problem.unreadable.explanation
            }
            result = TopicDeck.proposal(from: answer, for: request, profile: profile, in: await source.library())
            guard attempt == 0, case .failure(.refused(.meaningsInLanguage)) = result else { break }
            asked = TopicDeck.again(request, profile: profile, existing: existing)
        }
        switch result {
        case .failure(let problem):
            return problem.explanation
        case .success(let proposal):
            if let refusal = await proposed(proposal) { return refusal.explanation }
            return proposedReply(proposal)
        }
    }

    // MARK: - What a call answers

    static func proposedReply(_ proposal: WordyProposal) -> String {
        "Proposed (nothing has changed yet): " + proposal.summary.joined(separator: "; ") // not UI: English for the model
        + ". The learner sees a card with these changes under your answer and decides with Apply. Tell them in one or two short sentences what you propose." // not UI: English for the model
    }

    /// The app's line when a model proposed something and said nothing.
    static let proposedLine = String(localized: "Here is what I'd change. Look it over and press Apply.")

    /// The most words `fill_missing` lists for the model.
    static let fillListLimit = 20

    static func fillReply(_ request: WordyFillRequest, library: Library) -> String {
        let words = request.entryIDs.compactMap { library.entry(id: $0) }
        let name: String
        switch request.field {
        case .example: name = "an example" // not UI: English for the model
        case .transcription: name = "a pronunciation" // not UI: English for the model
        case .gender: name = "a gender" // not UI: English for the model
        }
        var text = "Words without \(name) (\(words.count)): " // not UI: English for the model
            + words.prefix(fillListLimit).map { "\($0.term) = \($0.meaning)" }.joined(separator: "; ") // not UI: English for the model
        if words.count > fillListLimit { text += " and \(words.count - fillListLimit) more; do these first." } // not UI: English for the model
        let profile = words.first.flatMap { library.profile(id: $0.profileID) }
        let learning = profile.map { LanguageCatalog.englishName(for: $0.learningCode) } ?? "the language they learn" // not UI: English for the model
        let meanings = profile.map { LanguageCatalog.englishName(for: $0.nativeCode) } ?? "their own language" // not UI: English for the model
        switch request.field {
        case .example:
            text += " Write an example for each with add_words, one line per word as `word = meaning = example sentence = translation of the example`: the example sentence in \(learning), using the word, and its translation in \(meanings). Words already in the library only get the missing example." // not UI: English for the model
        case .transcription, .gender:
            text += " Set it for each with edit_word (field: \(request.field.rawValue))." // not UI: English for the model
        }
        return text
    }

    /// What the model hears with the next question.
    static let appliedNote = "(The learner pressed Apply: your proposed changes are in the library now.)" // not UI: English for the model
    static let dismissedNote = "(The learner chose Not now: nothing was changed.)" // not UI: English for the model
    static let undoneNote = "(The learner pressed Undo: your changes were taken back.)" // not UI: English for the model

    // MARK: - What the model is told

    /// The instructions of a chat: the tutor's (`AssistantText`) with what
    /// Wordy can do. A model that acts is told about its tools first: put
    /// after "be brief, two to five sentences", the tools lost to a written
    /// answer that proposed the change in words (stage 25d2).
    static func chatInstructions(tutor: String, acts: Bool, offersActions: Bool) -> String {
        if acts { return actingInstructions + "\n\n" + tutor }
        return offersActions ? cannotActInstructions + "\n\n" + tutor : tutor
    }

    static let byHand = "Words are added in Add Words and changed in Library. Daily limits and the direction of the cards are in the language's settings (Edit <language>… in the language menu of the sidebar). Reviews and practice start from the Review button and the Practice menu beside it. Games are in Games, statistics in Statistics." // not UI: English for the model

    static let actingInstructions = [
        "You are Wordy. You can do things in the app with tools, and you must use them. When the learner asks you to add, change, start or look up something, your reply begins with the tool call. A reply without a tool call does nothing: the learner gets no card, however well you describe the change, and asking \"shall I?\" only wastes their time. The card with Apply that a call shows is how they confirm. Once the tool has answered, say in one short sentence what you propose, starting with \"I propose\" in the learner's language (Russian: «Предлагаю…»); never say you added, changed or set anything, because nothing changes before Apply.", // not UI: English for the model
        "Which tool:", // not UI: English for the model
        "- add_words: new words. If the learner names the words, give them in words, one per line as `word = meaning`: the word in the language they learn, the meaning in the language their library's meanings are written in, whatever language the chat is in. If they ask for a deck or some words on a topic without naming them, give topic and count instead, and do not write the words yourself.", // not UI: English for the model
        "- edit_word: one field of a word they already have (spelling, gender, pronunciation, example, its translation, note). Give the word exactly as they wrote it.", // not UI: English for the model
        "- fill_missing: words without an example, a pronunciation or a gender; then, in the same reply, write the examples with add_words (`word = meaning = example = translation`: the example in the language they learn, its translation in their own) and other fields with edit_word.", // not UI: English for the model
        "- change_study_settings: new words a day (all days, weekdays or weekends), reviews a day, the direction of the cards, the retention. Give only what they asked to change.", // not UI: English for the model
        "- start_session: a review, practice or game with some of their words. If you are not sure a deck exists, call it anyway: it says so when there is none. Nothing starts by itself; never say something is ready or started, or mention a Start button, unless start_session said so in this turn.", // not UI: English for the model
        "- get_statistics: anything about their own progress, study time, forgotten words or what is due today. Do not answer such a question from memory, and never state a number about their history that a tool did not give you.", // not UI: English for the model
        "Leave out every argument the learner did not ask for. If a tool says it can't, pass that on in your own words.", // not UI: English for the model
        "You cannot delete words or decks, and you cannot change when cards come back or the history of answers: if asked, say so and tell them how to do it by hand.", // not UI: English for the model
    ].joined(separator: "\n") + " " + byHand

    static let cannotActInstructions = "With the AI chosen now you cannot do anything in the app: you cannot add or change words, decks or settings, start a review, practice or game, or look up the learner's statistics. If the learner asks for any of that, say plainly that you can't do it with this AI, then tell them how to do it by hand. " + byHand + " A model that can act can be chosen in Settings → AI." // not UI: English for the model
}

/// The last few calls a session's tools answered, to tell a call made again:
/// it gets the earlier answer instead of being done twice. A loop of two
/// calls taking turns (add_words, fill_missing, add_words…) is caught too.
/// A chat forgets them with each question: asked again later, after "Not
/// now", the same change is proposed again.
@MainActor
final class WordyCallMemory {
    static let remembered = 3
    /// How many times a call may come again before the answer is stopped.
    static let patience = 2
    private var recent: [(call: WordyToolCall, answer: String)] = []
    private var repeats = 0

    nonisolated init() {}

    enum Repeat: Equatable {
        case none
        /// Made before: its answer.
        case again(String)
        /// Made again too many times.
        case stuck
    }

    func forget() {
        recent = []
        repeats = 0
    }

    func repeated(_ call: WordyToolCall) -> Repeat {
        guard let earlier = recent.last(where: { $0.call == call })?.answer else { return .none }
        repeats += 1
        return repeats > Self.patience ? .stuck : .again(earlier)
    }

    func remember(_ call: WordyToolCall, answer: String) {
        recent.append((call, answer))
        if recent.count > Self.remembered { recent.removeFirst() }
    }
}

/// A model that kept making the same call: the answer is stopped.
nonisolated struct WordyToolLoop: LocalizedError {
    var errorDescription: String? {
        String(localized: "Wordy kept repeating itself and stopped. Ask again in other words.")
    }
}
