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
    /// How many of the learner's own words the model is told to leave out.
    /// The rule of duplicates does not depend on it: this only saves asking
    /// for words that would be dropped.
    static let namedExisting = 150

    nonisolated enum Problem: Error, Equatable, Sendable {
        /// Nothing in the answer read as a word with a meaning.
        case unreadable
        /// Every word in the answer is already in the library.
        case nothingNew
        case refused(WordyRefusal)

        var message: String {
            switch self {
            case .unreadable: String(localized: "What came back wasn’t a list of words. Try again, or try another model.")
            case .nothingNew: String(localized: "You already have every word Wordy thought of. Try again for others.")
            case .refused(let refusal): refusal.message
            }
        }
    }

    static func instructions(for profile: LanguageProfile) -> String {
        ListPrompt.standard(for: profile)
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
        lines.append("The most common and useful words first. One word per line, each with a short example sentence. No headings, no numbering, no comments.") // not UI: English for the model
        let have = existing.prefix(namedExisting).map(\.term)
        if !have.isEmpty {
            lines.append("Do not include these words, the learner already has them: \(have.joined(separator: ", ")).") // not UI: English for the model
        }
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
        // Read without the library: which words are already here is for
        // `propose` to say, by the one rule every way in follows.
        let read = WordImport.plan(text: answer, language: profile.learningCode).importable
        guard !read.isEmpty else { return .failure(.unreadable) }

        let have = Set(library.entries(in: profile.id).map { Sameness.wordKey($0.term) })
        let fresh = read.filter { !have.contains(Sameness.wordKey($0.term)) }
        guard !fresh.isEmpty else { return .failure(.nothingNew) }

        let words = fresh.prefix(wordCount).map { word in
            WordyNewWord(
                term: word.term,
                meaning: word.meaning,
                gender: word.gender,
                example: word.example,
                exampleTranslation: word.exampleTranslation,
                transcription: word.transcription,
                note: word.note
            )
        }
        let action = WordyAction.addWords(profileID: profile.id, deckName: deckName, words: Array(words))
        switch WordyChanges.propose(action, in: library, newID: newID) {
        case .success(let proposal): return .success(proposal)
        case .failure(let refusal): return .failure(.refused(refusal))
        }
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
