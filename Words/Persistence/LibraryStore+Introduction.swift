import Foundation

extension LibraryStore {

    /// What the "Introduce yourself" step decided, made real: the language's
    /// new-word limit, what Wordy remembers about the learner, and the mark
    /// that takes the card off Home.
    ///
    /// Answering again replaces what the introduction wrote last time, so two
    /// levels are never remembered at once; what the learner or a chat wrote
    /// is left alone. With memory switched off the limit is still set and
    /// nothing is remembered.
    @discardableResult
    func introduce(
        _ answers: IntroductionAnswers,
        profileID: UUID,
        memory: MemoryStore,
        progress: StartProgress
    ) -> Bool {
        guard let profile = library.profile(id: profileID) else { return false }
        save(answers.applied(to: profile))

        for fact in memory.memory.facts where fact.profileID == profileID && fact.source == .introduction {
            memory.forget(id: fact.id)
        }
        for text in answers.facts(languageCode: profile.learningCode) {
            memory.remember(text, profileID: profileID, source: .introduction, chatID: nil)
        }

        progress.keep(answers, for: profileID)
        progress.markIntroduced(library.libraryID)
        return true
    }
}
