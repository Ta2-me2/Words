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
    static func tools(
        _ source: WordyToolSource,
        started: @escaping @MainActor @Sendable (WordyStart) -> Void,
        proposed: @escaping @MainActor @Sendable (WordyProposal) -> WordyRefusal?
    ) -> [AITool] {
        offered.compactMap { name -> AITool? in
            guard let spec = WordyTools.spec(named: name) else { return nil }
            return AITool(name: spec.name, description: spec.description, parameters: spec.parameters) { arguments in
                let library = await source.library()
                let now = await source.now()
                let result = reply(
                    to: WordyToolCall(name: spec.name, arguments: arguments),
                    profileID: source.profileID, in: library, asOf: now)
                if let proposal = result.proposal, let refusal = await proposed(proposal) {
                    return refusal.explanation
                }
                if let start = result.start { await started(start) }
                return result.text
            }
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
        switch request.field {
        case .example:
            text += " Write an example for each with add_words, one line per word as `word = meaning = example sentence = translation of the example`; words already in the library only get the missing example." // not UI: English for the model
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

    static let byHand = "Words are added in Add Words and changed in Library. Daily limits and the direction of the cards are in the language's settings (Edit <language>… in the language menu of the sidebar). Reviews and practice start from the Review button and the Practice menu beside it. Games are in Games, statistics in Statistics." // not UI: English for the model

    static let actingInstructions = "You can do things for the learner with tools. To add words or a deck, call add_words. To change a field of a word they already have (spelling, gender, pronunciation, example, its translation, note), call edit_word. To find words without an example, a pronunciation or a gender, call fill_missing first; then write the examples with add_words (one line per word as `word = meaning = example = translation`; words they already have only get the missing example) and other fields with edit_word. To change how many new words or reviews a day, on all days, weekdays or weekends, the direction of the cards or the retention, call change_study_settings. Nothing you write changes the library by itself: the learner sees a card with your changes under your answer, presses Apply, and can Undo it. Never say a change is done or applied: say what you propose and that it waits for Apply. Call start_session when they ask to review, practise or play with some of their words: nothing starts by itself. Never say that something is ready, started or can be started, and never mention a Start button, unless you called start_session in this turn and it said so. Call get_statistics when they ask about their own progress, study time, forgotten words or what is due; you know nothing about their history without it, so never state a fact or a number about it from memory. If a tool says it can't, pass that on in your own words. You cannot delete words or decks, and you cannot change when cards come back or the history of answers: if asked, say so and tell them how to do it by hand. " + byHand // not UI: English for the model

    static let cannotActInstructions = "With the AI chosen now you cannot do anything in the app: you cannot add or change words, decks or settings, start a review, practice or game, or look up the learner's statistics. If the learner asks for any of that, say plainly that you can't do it with this AI, then tell them how to do it by hand. " + byHand + " A model that can act can be chosen in Settings → AI Companion." // not UI: English for the model
}
