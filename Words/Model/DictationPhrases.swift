import Foundation

/// New phrases for the dictation, written by Wordy from the learner's own
/// words at the level Wordy remembers (stage 20b3).
///
/// No tools: the model is asked for lines, and what comes back goes through
/// a card with Apply and Undo, like the first deck (DECISIONS п. 158). A
/// phrase already in the game is never added twice.
nonisolated enum DictationPhrases {

    static let count = 10
    /// How many of the learner's words the model is given to build on.
    static let namedWords = 12

    nonisolated enum Problem: Error, Equatable, Sendable {
        case unreadable
        case nothingNew

        var message: String {
            switch self {
            case .unreadable: "What came back wasn’t a list of sentences. Try again, or try another model."
            case .nothingNew: "You already have every sentence Wordy thought of. Try again for others."
            }
        }
    }

    /// The level Wordy remembers from the introduction ("Elementary (A2)"),
    /// if a fact says one.
    static func level(in facts: [String]) -> LearnerLevel? {
        for fact in facts where fact.lowercased().contains("level") {
            if let level = LearnerLevel.allCases.first(where: { fact.contains("(\($0.cefr))") }) { return level }
        }
        return nil
    }

    static func instructions(for profile: LanguageProfile) -> String {
        let learning = LanguageCatalog.englishName(for: profile.learningCode)
        let meanings = LanguageCatalog.englishName(for: profile.nativeCode)
        return """
        You write practice sentences for a dictation exercise in \(learning). Every line is one sentence, then a semicolon, \
        then its translation into \(meanings). The sentences are natural and correct, short (five to twelve words), \
        written to be heard and typed: no abbreviations, no digits. One per line. No numbering, no headings, no comments.
        """
    }

    static func request(level: LearnerLevel, words: [String], profile: LanguageProfile) -> String {
        let learning = LanguageCatalog.englishName(for: profile.learningCode)
        var lines = ["Write \(count) \(learning) sentences for a learner at level \(level.cefr) (\(level.promptName.lowercased()))."]
        let named = words.prefix(namedWords)
        if !named.isEmpty {
            lines.append("Build them on the learner's own words, a different one in each where it fits naturally: \(named.joined(separator: ", ")).")
        }
        lines.append("Each line: the sentence, a semicolon, the translation.")
        return lines.joined(separator: "\n")
    }

    /// The model's answer as sentences to add: at most `count`, none already
    /// in the game, each marked as written by Wordy.
    static func proposal(from answer: String, existing: [DictationSentence]) -> Result<[DictationSentence], Problem> {
        var seen = Set(existing.map { key($0.text) })
        var read: [DictationSentence] = []
        var fresh: [DictationSentence] = []

        for raw in answer.components(separatedBy: .newlines) {
            let line = stripped(raw)
            guard line.contains(where: \.isLetter) else { continue }
            let parts = line.split(separator: ";", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let text = parts.first, text.count >= 3 else { continue }
            let sentence = DictationSentence(text: text, meaning: parts.count > 1 ? parts[1] : "", aiWritten: true)
            read.append(sentence)
            if seen.insert(key(text)).inserted { fresh.append(sentence) }
        }

        guard !read.isEmpty else { return .failure(.unreadable) }
        guard !fresh.isEmpty else { return .failure(.nothingNew) }
        return .success(Array(fresh.prefix(count)))
    }

    /// A list marker the model put in front of a line: "1.", "-", "•".
    private static func stripped(_ raw: String) -> String {
        var line = raw.trimmingCharacters(in: .whitespaces)
        while let first = line.first, "-•*".contains(first) || first.isNumber || first == "." || first == ")" {
            line.removeFirst()
            line = line.trimmingCharacters(in: .whitespaces)
            if let next = line.first, next.isLetter { break }
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    private static func key(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace }
    }
}
