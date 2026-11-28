import Foundation

/// The instructions a learner hands to an AI so that the list it writes can be
/// pasted straight into A List.
///
/// Only the rules of the format, never the request itself. What the learner
/// wants — a hundred A1 words, the vocabulary of a cooking show — is theirs to
/// write underneath. What is here is what the parser in `WordImport` will
/// accept, said in words a model follows well, and it is written from the
/// parser's own rules rather than from memory of them: the checks read lines
/// built the way this text says, and fail if the two ever disagree.
nonisolated enum ListPrompt {

    /// The prompt for a language, with its names written in English whatever
    /// language the Mac is set to: the instructions are in English, and "Deutsch"
    /// in the middle of an English sentence is a small thing a model can
    /// misread.
    static func standard(for profile: LanguageProfile) -> String {
        standard(learning: profile.learningCode, native: profile.nativeCode)
    }

    static func standard(learning: String, native: String) -> String {
        render(learning: learning, native: native, prompts: .standard)
    }

    /// The list prompt from a set of Wordy's prompts (`PromptKey.wordList`):
    /// the standard set for A List, the set in use when Wordy writes a list.
    static func render(learning: String, native: String, prompts: WordyPrompts) -> String {
        let word = LanguageCatalog.englishName(for: learning)
        let meaning = LanguageCatalog.englishName(for: native)
        let genders = LanguageGenders.genders(for: learning)
        let gendered = !genders.isEmpty
        // Whether the language's gender is a word in front of the noun or
        // only a note about it, which decides whether there is an article to
        // tell the model not to write.
        let hasArticles = genders.first.flatMap { LanguageGenders.mark($0, language: learning) }?.isSpoken == true

        var genderField: String?
        if gendered {
            // The genders this language has, each named by what it is called
            // and shown by what the language writes for it. A language with no
            // article still gets the second half — "m (муж.)" — because the
            // model is being told which letters are allowed in the column.
            let described = genders.map { gender -> String in
                guard let mark = LanguageGenders.mark(gender, language: learning) else {
                    return "\(gender.short) for \(gender.title.lowercased())"
                }
                return "\(gender.short) for \(gender.title.lowercased()) (\(mark.text))"
            }
            genderField = "- gender: for nouns only — \(described.joined(separator: ", ")). Leave it empty for every other kind of word."
        }
        return prompts.render(.wordList, [
            "learning": word,
            "meanings": meaning,
            "format": gendered
                ? "word;meaning;gender;[transcription];example;example translation;note"
                : "word;meaning;[transcription];example;example translation;note",
            "word_field": hasArticles
                ? "- word: the \(word) word, written the way a dictionary lists it. Write nouns without their article."
                : "- word: the \(word) word or phrase, written the way a dictionary lists it.",
            "gender_field": genderField,
            "empty_fields_rule": gendered
                ? "- When any other field is empty but a later one is not, keep its semicolons: a verb with an example is word;meaning;;example;example translation."
                : "- When any other field is empty but a later one is not, keep its semicolons: a word with only a note is word;meaning;;;note.",
        ])
    }

    /// What a learner's saved version is, or the standard one if they never
    /// changed it.
    static func current(for profile: LanguageProfile) -> String {
        profile.listPrompt ?? standard(for: profile)
    }

    /// What to store for a draft: nothing at all when it is the standard text,
    /// so a learner who never changed anything keeps getting the standard one
    /// as it improves.
    static func stored(_ draft: String, for profile: LanguageProfile) -> String? {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != standard(for: profile) else { return nil }
        return draft
    }
}
