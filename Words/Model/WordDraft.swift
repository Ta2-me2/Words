import Foundation

/// A word that is being put together in One Word and is not in the library
/// yet (F4, F33).
///
/// Everything the screen knows about the card it is making, apart from the
/// picture: what was typed, what Wordy wrote, and the rules between the two.
/// Kept here rather than in the view so that the rules can be checked without
/// a window — an article typed with the word is its gender, Wordy fills only
/// what is empty, and a field carries Wordy's mark only while it still says
/// what Wordy wrote (F30).
nonisolated struct WordDraft: Equatable, Sendable {
    var term = ""
    var meaning = ""
    /// The gender chosen on the card. An article typed with the word is not
    /// here; `resolvedGender` knows about both.
    var gender: Gender?
    var transcription = ""
    var example = ""
    var exampleTranslation = ""
    var note = ""

    /// What Wordy wrote, by field; a gender as its raw value.
    private(set) var wordyWrote: [EntryField: String] = [:]

    // MARK: - The word and its article

    /// The word without the article typed in front of it, and what the
    /// article said.
    func split(language code: String) -> (term: String, gender: Gender?) {
        LanguageGenders.split(term: term, language: code)
    }

    func bareTerm(language code: String) -> String {
        split(language: code).term
    }

    /// The gender the word will be saved with.
    ///
    /// The one chosen by hand, or else the one the typed article says. A
    /// gender Wordy wrote gives way to an article: the learner typed that.
    func resolvedGender(language code: String) -> Gender? {
        let typed = split(language: code).gender
        if let typed, isWordys(gender) { return typed }
        return gender ?? typed
    }

    private func isWordys(_ gender: Gender?) -> Bool {
        guard let gender else { return false }
        return wordyWrote[.gender] == gender.rawValue
    }

    var isComplete: Bool {
        !Self.trimmed(term).isEmpty && !Self.trimmed(meaning).isEmpty
    }

    // MARK: - Wordy

    /// What Wordy can still be asked for: the empty ones among gender,
    /// pronunciation and example. A gender only where the language marks one.
    func wanted(language code: String) -> Set<EntryField> {
        var wanted: Set<EntryField> = []
        if LanguageGenders.marksGender(code), resolvedGender(language: code) == nil { wanted.insert(.gender) }
        if Self.trimmed(transcription).isEmpty { wanted.insert(.transcription) }
        if Self.trimmed(example).isEmpty { wanted.insert(.example) }
        return wanted
    }

    /// Takes what Wordy wrote into the fields that are still empty, and says
    /// which were filled. Nothing a person wrote is replaced.
    @discardableResult
    mutating func take(_ fill: CardFill, language code: String) -> Set<EntryField> {
        let wanted = wanted(language: code)
        var filled: Set<EntryField> = []

        if wanted.contains(.gender), let offered = fill.gender,
           LanguageGenders.genders(for: code).contains(offered) {
            gender = offered
            wordyWrote[.gender] = offered.rawValue
            filled.insert(.gender)
        }
        if wanted.contains(.transcription), !Self.trimmed(fill.transcription).isEmpty {
            transcription = fill.transcription
            wordyWrote[.transcription] = fill.transcription
            filled.insert(.transcription)
        }
        if wanted.contains(.example), !Self.trimmed(fill.example).isEmpty {
            example = fill.example
            wordyWrote[.example] = fill.example
            filled.insert(.example)
            // A translation already there is of some other sentence, but it
            // is the learner's, and theirs to change.
            if Self.trimmed(exampleTranslation).isEmpty, !Self.trimmed(fill.exampleTranslation).isEmpty {
                exampleTranslation = fill.exampleTranslation
                wordyWrote[.exampleTranslation] = fill.exampleTranslation
                filled.insert(.exampleTranslation)
            }
        }
        return filled
    }

    /// An example asked for on its own, which replaces the one in the card:
    /// asking again is how another sentence is had.
    mutating func takeExample(_ sentence: String, translation: String) {
        example = sentence
        exampleTranslation = translation
        wordyWrote[.example] = sentence
        wordyWrote[.exampleTranslation] = translation
    }

    /// The fields that still say exactly what Wordy wrote — the marks the word
    /// is saved with, and the ones shown while it is being made.
    func aiWritten(language code: String) -> Set<EntryField> {
        // An article typed with the word is the learner's answer, whatever
        // Wordy said before it.
        let typed = split(language: code).gender
        let saved: [EntryField: String] = [
            .gender: typed == nil ? (gender?.rawValue ?? "") : "",
            .transcription: transcription,
            .example: example,
            .exampleTranslation: exampleTranslation,
        ]
        return AIMark.kept(written: wordyWrote, saved: saved)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
