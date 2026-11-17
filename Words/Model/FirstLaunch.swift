import Foundation

/// What the introduction settled on: the language to learn and the language
/// its meanings are written in. They may be the same (`en → en`).
nonisolated struct IntroResult: Equatable, Sendable {
    var learning: IntroChoice
    var meaningsCode: String
}

/// The rules of the first launch that do not need a window.
nonisolated enum FirstLaunch {

    /// The meanings language offered first: the Mac's own language when the
    /// catalogue has it, English otherwise. Never swapped away from the
    /// learning language — `en → en` is allowed (DECISIONS п. 92).
    static func defaultMeaningsCode(systemLanguage: String?) -> String {
        guard let systemLanguage, LanguageCatalog.codes.contains(systemLanguage) else { return "en" }
        return systemLanguage
    }

    /// Wordy's last line before the wordmark.
    static func farewell(aiReady: Bool) -> (title: String, detail: String) {
        aiReady
            ? (String(localized: "I’m ready when you are."), String(localized: "Ask me about any card while you study."))
            : (String(localized: "Let’s get you set up."), String(localized: "Home will show you the first steps."))
    }

    /// The one card the introduction shows. Never saved. `nil` for a language
    /// the learner invented: there is no text for it.
    static func sampleEntry(learning: String, meanings: String, profileID: UUID) -> Entry? {
        guard let word = FirstCardText.table[learning],
              let theirs = FirstCardText.table[meanings] else { return nil }
        let same = learning == meanings
        return Entry(
            profileID: profileID,
            term: word.term,
            meaning: same ? word.definition : theirs.term,
            gender: word.gender,
            transcription: word.transcription,
            example: word.example,
            exampleTranslation: same ? "" : theirs.example,
            note: theirs.note,
            source: EntrySource(label: "Words") // not UI: the source label of the sample card, data
        )
    }
}
