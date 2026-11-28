import Foundation

/// A list of new words Wordy writes without tools, in the format A List reads
/// (`ListPrompt`), and what it becomes: a card of changes through
/// `WordyChanges.propose`, like every change of Wordy's.
///
/// Shared by the first deck (`StarterDeck`, F32) and a deck on a topic asked
/// for in the chat (`TopicDeck`, F29): a model writes a list well when it is
/// asked for nothing else, and badly inside a tool call (stage 25d).
nonisolated enum WordyWordList {

    nonisolated enum Problem: Error, Equatable, Sendable {
        /// Nothing in the answer read as a word with a meaning.
        case unreadable
        /// Every word in the answer is already in the library.
        case nothingNew
        case refused(WordyRefusal)

        var message: String {
            switch self {
            case .unreadable: String(localized: "Wordy couldn’t write the list. Try again.")
            case .nothingNew: String(localized: "You already have every word Wordy thought of. Try again for others.")
            case .refused(let refusal): refusal.message
            }
        }

        /// The same, for the model that asked for the list.
        var explanation: String {
            switch self {
            case .unreadable: "The list came back unreadable; nothing was proposed. Tell the learner, and offer to try again." // not UI: English for the model
            case .nothingNew: "The learner already has every word of the list; nothing was proposed." // not UI: English for the model
            case .refused(let refusal): refusal.explanation
            }
        }
    }

    /// The instructions of the session that writes the list.
    ///
    /// The learner's own prompts for Wordy (`PromptKey.wordList`), not the
    /// version of A List's "AI Prompt…" they keep for another AI's chat.
    static func instructions(for profile: LanguageProfile, prompts: WordyPrompts = .current) -> String {
        ListPrompt.render(learning: profile.learningCode, native: profile.nativeCode, prompts: prompts)
    }

    /// How many of the learner's own words the model is told to leave out.
    /// The rule of duplicates does not depend on it: this only saves asking
    /// for words that would be dropped.
    static let namedExisting = 150

    /// The end of every request: the shape of the lines, and what the learner
    /// already has.
    static func requestTail(existing: [Entry]) -> [String] {
        var lines = ["One word per line, each with a short example sentence. No headings, no numbering, no comments."] // not UI: English for the model
        let have = existing.prefix(namedExisting).map(\.term)
        if !have.isEmpty {
            lines.append("Do not include these words, the learner already has them: \(have.joined(separator: ", ")).") // not UI: English for the model
        }
        return lines
    }

    /// The longest answer for a list of `count` words: a line with an example
    /// is under a hundred tokens; the rest is room for a model that does not
    /// stop at once.
    static func answerTokens(for count: Int) -> Int {
        min(4096, 400 + 100 * count)
    }

    /// The model's answer as a card of changes: at most `limit` new words in
    /// `deckName`. Words already here are not among them.
    static func proposal(
        from answer: String,
        limit: Int,
        deckName: String?,
        profile: LanguageProfile,
        in library: Library,
        newID: () -> UUID = UUID.init
    ) -> Result<WordyProposal, Problem> {
        // Read without the library: which words are already here is for
        // `propose` to say, by the one rule every way in follows.
        let read = WordImport.plan(text: answer, language: profile.learningCode).importable
        guard !read.isEmpty else { return .failure(.unreadable) }

        let have = Set(library.entries(in: profile.id).map { Sameness.wordKey($0.term) })
        guard read.contains(where: { !have.contains(Sameness.wordKey($0.term)) }) else { return .failure(.nothingNew) }
        // A line whose meaning is the word again would be skipped by
        // `propose`; it does not take the place of a word that has one.
        // So does one whose meaning is not in the library's language.
        let scripts = MeaningScript.expected(for: profile, in: library)
        let fresh = read.filter { word in
            let key = Sameness.wordKey(word.term)
            let meaning = LanguageGenders.split(term: word.meaning, language: profile.learningCode).term
            return !have.contains(key) && Sameness.wordKey(meaning) != key
                && !MeaningScript.isInOwnLanguageOnly(example: word.term, profile: profile)
                && (scripts.map { MeaningScript.fits(word.meaning, $0) } ?? true)
        }
        // New words there were, but none in the right languages.
        guard !fresh.isEmpty else {
            return .failure(.refused(.meaningsInLanguage(LanguageCatalog.englishName(for: profile.nativeCode))))
        }

        let words = fresh.prefix(limit).map { word in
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
}
