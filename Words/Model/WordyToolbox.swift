import Foundation

/// Where Wordy's tools read from: the language, and the library as it is when
/// a tool is called.
nonisolated struct WordyToolSource: Sendable {
    let profileID: UUID
    let library: @MainActor @Sendable () -> Library
    let now: @MainActor @Sendable () -> Date
}

/// The tools a chat gives a model that can act (F29, stage 16a): the two that
/// only read or start something. The tools that write come with Apply, in 16b.
nonisolated enum WordyToolbox {

    /// In the order they are offered.
    static let offered: [String] = [WordyTools.startSession, WordyTools.getStatistics]

    /// The longest answer of a session with tools (DECISIONS п. 152): a call
    /// with a long list does not fit in 500.
    static let answerTokens = 1200

    /// What a call answers, and what it would start. Writes nothing.
    static func reply(
        to call: WordyToolCall,
        profileID: UUID,
        in library: Library,
        asOf date: Date,
        calendar: Calendar = .current
    ) -> (text: String, start: WordyStart?) {
        let name = call.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch name {
        case WordyTools.startSession:
            let launch: WordyLaunch
            switch WordyTools.launch(from: call, profileID: profileID, in: library, asOf: date, calendar: calendar) {
            case .success(let found): launch = found
            case .failure(let refusal): return (refusal.explanation, nil)
            }
            switch WordyStart.make(from: launch, profileID: profileID, in: library, asOf: date, calendar: calendar) {
            case .failure(let refusal):
                return (refusal.explanation, nil)
            case .success(let start):
                var text = start.toolReply
                if launch.kind == .review, launch.filter == .difficult {
                    text = start.readyLine
                        + " Reviews follow the schedule, so this is a practice of these words."
                        + " The learner starts it with the Start button under your answer; nothing has started yet. Tell them in one short sentence."
                }
                return (text, start)
            }
        case WordyTools.getStatistics:
            switch WordyTools.statisticsQuestion(from: call) {
            case .failure(let refusal):
                return (refusal.explanation, nil)
            case .success(let question):
                guard let profile = library.profile(id: profileID) else { return (WordyRefusal.unknownLanguage.explanation, nil) }
                return (WordyStatistics.answer(question, library: library, profile: profile, asOf: date, calendar: calendar), nil)
            }
        default:
            return (WordyRefusal.unknownTool(call.name).explanation, nil)
        }
    }

    /// The tools for a session. `started` hears what a call would start.
    static func tools(
        _ source: WordyToolSource,
        started: @escaping @MainActor @Sendable (WordyStart) -> Void
    ) -> [AITool] {
        offered.compactMap { name -> AITool? in
            guard let spec = WordyTools.spec(named: name) else { return nil }
            return AITool(name: spec.name, description: spec.description, parameters: spec.parameters) { arguments in
                let library = await source.library()
                let now = await source.now()
                let result = reply(
                    to: WordyToolCall(name: spec.name, arguments: arguments),
                    profileID: source.profileID, in: library, asOf: now)
                if let start = result.start { await started(start) }
                return result.text
            }
        }
    }

    // MARK: - What the model is told

    static let byHand = "Words are added in Add Words and changed in Library. Daily limits and the direction of the cards are in the language's settings (Edit <language>… in the language menu of the sidebar). Reviews and practice start from the Review button and the Practice menu beside it. Games are in Games, statistics in Statistics."

    static let actingInstructions = "You can do two things for the learner with tools. Call start_session when they ask to review, practise or play with some of their words (the difficult ones, the new ones, a deck): nothing starts by itself. Never say that something is ready, started or can be started, and never mention a Start button, unless you called start_session in this turn and it said so: without the call, nothing is ready. Call get_statistics when they ask about their own progress, study time, forgotten words or what is due; you know nothing about their history without it, so never state a fact or a number about it from memory, and answer only from what it returns. If a tool says it can't, pass that on in your own words. You cannot add, change or delete words or decks, change settings, or change when cards come back or the history of answers: if asked, say so and tell them how to do it by hand. " + byHand

    static let cannotActInstructions = "With the AI chosen now you cannot do anything in the app: you cannot add or change words, decks or settings, start a review, practice or game, or look up the learner's statistics. If the learner asks for any of that, say plainly that you can't do it with this AI, then tell them how to do it by hand. " + byHand + " A model that can act can be chosen in Settings → AI Companion."
}
