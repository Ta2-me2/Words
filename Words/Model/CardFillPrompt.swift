import Foundation

/// What Wordy wrote for a card that is being put together: any of the word's
/// gender, the way it is said, and an example with its translation.
nonisolated struct CardFill: Equatable, Sendable {
    var gender: Gender?
    var transcription = ""
    var example = ""
    var exampleTranslation = ""

    var isEmpty: Bool {
        gender == nil && transcription.isEmpty && example.isEmpty && exampleTranslation.isEmpty
    }
}

/// What Wordy is told when asked to fill in the rest of a card in One Word,
/// and what counts as an answer (F33).
///
/// No tools: a few labelled lines, so every engine that is ready can answer.
/// Only what is still empty is asked for — `wanted` holds `.gender`,
/// `.transcription` and `.example`, the last standing for the sentence and its
/// translation together — and only what was asked for is read back. The
/// example is read by `SentencePrompt`, so a sentence means here exactly what
/// it means everywhere else.
nonisolated enum CardFillPrompt {

    /// Everything that can be asked for.
    static let fillable: Set<EntryField> = [.gender, .transcription, .example]

    /// Past this a "pronunciation" is a sentence about the pronunciation.
    static let transcriptionLimit = 60

    static func instructions(for profile: LanguageProfile, wanted: Set<EntryField>) -> String {
        let learning = LanguageCatalog.englishName(for: profile.learningCode)
        let native = LanguageCatalog.englishName(for: profile.nativeCode)
        let range = SentencePrompt.wordRange

        var lines: [String] = []
        lines.append("You fill in a flashcard for somebody learning \(learning). You are given one word and what it means; you write the missing parts of its card.")
        lines.append("")
        lines.append("Everything must be correct: a learner cannot tell a wrong answer from a right one, and will learn whatever you write. Leave a line out rather than guess.")
        lines.append("")
        lines.append("HOW TO ANSWER")
        lines.append("These lines, each beginning with its label, and nothing else at all — no greeting, no notes, no quotation marks:")
        if wanted.contains(.gender), let choices = genderChoices(for: profile.learningCode) {
            lines.append("Gender: <\(choices), or - if the word is not a noun>")
        }
        if wanted.contains(.transcription) {
            lines.append("Pronunciation: <\(pronunciation(for: profile.learningCode))>")
        }
        if wanted.contains(.example) {
            lines.append("Example: <one everyday \(learning) sentence that uses the word, \(range.lowerBound) to \(range.upperBound) words, grammatically perfect, ending in a full stop>")
            lines.append("Translation: <the same sentence in \(native), written naturally>")
        }
        return lines.joined(separator: "\n")
    }

    static func ask(word: String, meaning: String) -> String {
        SentencePrompt.ask(word: word, meaning: meaning)
    }

    /// "der, die or das" where the language says its gender with an article,
    /// "masculine, feminine or neuter" where it only shows it. `nil` for a
    /// language that marks none.
    static func genderChoices(for code: String) -> String? {
        let genders = LanguageGenders.genders(for: code)
        guard !genders.isEmpty else { return nil }
        let names = genders.map { LanguageGenders.article($0, language: code) ?? $0.promptName }
        guard names.count > 1 else { return names[0] }
        return names.dropLast().joined(separator: ", ") + " or " + names[names.count - 1]
    }

    private static func pronunciation(for code: String) -> String {
        if code == "zh" || code.hasPrefix("zh-") { return "the word in pinyin with tone marks" }
        if code == "ja" || code.hasPrefix("ja-") { return "the reading of the word in hiragana" }
        return "how the word is said, in IPA, with no brackets"
    }

    // MARK: - Reading

    private static let genderLabels = ["gender:", "article:"]
    private static let transcriptionLabels = ["pronunciation:", "ipa:", "transcription:", "reading:", "pinyin:"]

    /// Reads what came back, or `nil` if nothing in it can be used.
    ///
    /// Each part on its own: an answer with a good example and a gender the
    /// language does not have fills the example. A part that was not asked for
    /// is not read, whatever the model wrote.
    static func read(_ text: String, word: String, language code: String, wanted: Set<EntryField>) -> CardFill? {
        var fill = CardFill()
        var rest: [String] = []

        for line in text.components(separatedBy: .newlines) {
            let tidy = tidied(line)
            if let value = value(of: tidy, labels: genderLabels) {
                if wanted.contains(.gender), fill.gender == nil { fill.gender = gender(in: value, language: code) }
            } else if let value = value(of: tidy, labels: transcriptionLabels) {
                if wanted.contains(.transcription), fill.transcription.isEmpty {
                    fill.transcription = transcription(in: value, word: word)
                }
            } else {
                // Left for the sentence reader, which knows its own labels —
                // once the bold around them is off.
                rest.append(tidy)
            }
        }

        if wanted.contains(.example),
           let made = SentencePrompt.read(rest.joined(separator: "\n"), word: word) {
            fill.example = made.sentence
            fill.exampleTranslation = made.translation
        }

        return fill.isEmpty ? nil : fill
    }

    /// A line without the bullet or the bold a model put around it.
    private static func tidied(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        for bullet in ["- ", "* ", "• "] where text.hasPrefix(bullet) {
            text = String(text.dropFirst(bullet.count))
        }
        return text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
    }

    private static func value(of line: String, labels: [String]) -> String? {
        let lowered = line.lowercased()
        for label in labels where lowered.hasPrefix(label) {
            return String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// The first word of the value that names a gender this language has:
    /// "die", "die (feminine)" and "Feminine." all read; "-" and a gender from
    /// another language do not.
    private static func gender(in value: String, language code: String) -> Gender? {
        let separators = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "()[],;/"))
        for token in value.components(separatedBy: separators) {
            let token = token.trimmingCharacters(in: CharacterSet(charactersIn: ".\"'“”«»"))
            if let gender = Gender.parse(token, language: code) { return gender }
        }
        return nil
    }

    /// The pronunciation without what was put around it, or "" if it is not
    /// one: nothing, a dash, the word over again, or a sentence.
    private static func transcription(in value: String, word: String) -> String {
        var text = value
        let wrapping = CharacterSet(charactersIn: "\"'“”«»[]/").union(.whitespaces)
        text = text.trimmingCharacters(in: wrapping)
        guard !text.isEmpty, text.count <= transcriptionLimit else { return "" }
        guard text.contains(where: { $0.isLetter }) else { return "" }
        guard text.lowercased() != word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return "" }
        return text
    }
}

nonisolated private extension Gender {
    /// The gender's English name for a prompt. `title` is for the window and
    /// comes from the String Catalog; models are asked in English (DECISIONS 177).
    var promptName: String {
        switch self {
        case .feminine: "feminine"
        case .masculine: "masculine"
        case .neuter: "neuter"
        case .common: "common"
        }
    }
}
