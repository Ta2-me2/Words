import Foundation

/// The first deck, written by Wordy for a level and a goal (F32, С8').
///
/// No tools: the model is asked for a list in the format A List reads
/// (`ListPrompt`), so every engine that is ready can write one, not only
/// those that call tools. What comes back then goes the way all of Wordy's
/// changes go — `WordyChanges.propose`, a card, Apply, Undo — so a word
/// already in the library is never added twice (DECISIONS пп. 148, 158).
nonisolated enum StarterDeck {

    static let wordCount = 20
    static let deckName = String(localized: "First Words")
    typealias Problem = WordyWordList.Problem

    static func instructions(for profile: LanguageProfile, prompts: WordyPrompts = .current) -> String {
        WordyWordList.instructions(for: profile, prompts: prompts)
    }

    static func request(
        level: LearnerLevel,
        goal: String?,
        profile: LanguageProfile,
        existing: [Entry]
    ) -> String {
        let language = LanguageCatalog.englishName(for: profile.learningCode)
        var lines = [
            "Write \(wordCount) \(language) words for a learner at level \(level.cefr) (\(level.promptName.lowercased())).", // not UI: English for the model
        ]
        if let goal, !goal.isEmpty {
            lines.append("They are learning \(language) for \(goal): choose words that are useful for that.") // not UI: English for the model
        }
        var tail = WordyWordList.requestTail(existing: existing)
        tail[0] = "The most common and useful words first. " + tail[0] // not UI: English for the model
        lines += tail
        return lines.joined(separator: "\n")
    }

    /// The model's answer as a card of changes: at most `wordCount` new words
    /// in a deck of their own. Words already here are not among them.
    static func proposal(
        from answer: String,
        profile: LanguageProfile,
        in library: Library,
        newID: () -> UUID = UUID.init
    ) -> Result<WordyProposal, Problem> {
        WordyWordList.proposal(from: answer, limit: wordCount, deckName: deckName, profile: profile, in: library, newID: newID)
    }

    /// Asks the model and returns its answer. Throws `AIFailure` or
    /// `CancellationError`, as every session does.
    @MainActor static func write(
        level: LearnerLevel,
        goal: String?,
        profile: LanguageProfile,
        existing: [Entry],
        with session: any AISession
    ) async throws -> String {
        // Twenty lines with examples are a few hundred tokens; the ceiling is
        // for a model that does not stop.
        try await session.respond(
            AIPrompt(text: request(level: level, goal: goal, profile: profile, existing: existing)),
            options: AIOptions(temperature: 0.6, maximumTokens: 2400)
        )
    }
}
