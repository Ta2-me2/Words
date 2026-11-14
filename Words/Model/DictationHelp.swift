import Foundation

/// What Wordy gives on request while a phrase is being typed, and what it
/// says about the mistakes after it is marked (stage 20b2).
///
/// Hints about the phrase are worked out by the app, not asked of a model:
/// one letter must be exactly one letter. Only the meaning of a phrase with
/// no translation, and the explanation of mistakes, go to a model.
nonisolated enum DictationHelp {

    /// A box to fill, and what to put in it.
    struct Fill: Equatable, Sendable {
        var index: Int
        var text: String
    }

    /// One more correct letter in the first word that is not right yet: what
    /// the box holds as far as it is correct, plus the next letter of the
    /// word. A box that is empty gets the first letter; one that already
    /// holds all of it but more is cut to the word. Nil when every word is
    /// right.
    static func letter(boxes: [String], phrase: String) -> Fill? {
        guard let (index, expected) = firstFault(boxes: boxes, phrase: phrase) else { return nil }
        let typed = Array(boxes[index].trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        let wanted = Array(expected.lowercased())
        var correct = 0
        while correct < typed.count, correct < wanted.count, typed[correct] == wanted[correct] { correct += 1 }
        return Fill(index: index, text: String(expected.prefix(correct + 1)))
    }

    /// The first word that is not right yet, whole.
    static func word(boxes: [String], phrase: String) -> Fill? {
        firstFault(boxes: boxes, phrase: phrase).map { Fill(index: $0.index, text: $0.expected) }
    }

    private static func firstFault(boxes: [String], phrase: String) -> (index: Int, expected: String)? {
        let marked = DictationCheck.mark(boxes: boxes, against: phrase)
        for (index, word) in marked.words.enumerated() where word.isFaulty && boxes.indices.contains(index) {
            return (index, word.expected)
        }
        return nil
    }

    // MARK: - Asked of a model

    static func meaningInstructions(meanings: String) -> String {
        "You are Wordy, the tutor inside Words, a vocabulary app. Say in one short sentence, in \(meanings), what the phrase means. Do not explain grammar, do not add anything else."
    }

    static func meaningRequest(phrase: String) -> String {
        "Phrase: \(phrase)\nWrite what it means."
    }

    static func explainInstructions(learning: String, meanings: String) -> String {
        """
        You are Wordy, the tutor inside Words, a vocabulary app. A learner of \(learning) heard a phrase and typed it back with mistakes. \
        Explain, in \(meanings) and in at most three short sentences, what went wrong in the words listed: \
        what to listen for or what the spelling rule is. Use only the words given. No emoji, no questions.
        """
    }

    static func explainRequest(_ result: DictationResult, phrase: String) -> String {
        var lines = ["Phrase: \(phrase)", "Compared word by word:"]
        for word in result.words where word.mark != .right {
            let typed = word.typed.isEmpty ? "nothing" : "“\(word.typed)”"
            switch word.mark {
            case .wrong: lines.append("- expected “\(word.expected)”, typed \(typed)")
            case .missing: lines.append("- expected “\(word.expected)”, typed nothing")
            case .almost: lines.append("- expected “\(word.expected)”, typed \(typed): only the spelling differs")
            case .right: break
            }
        }
        if !result.extra.isEmpty {
            lines.append("- words typed after the end: \(result.extra.joined(separator: " "))")
        }
        lines.append("Explain the mistakes.")
        return lines.joined(separator: "\n")
    }

    /// An answer, tidied: one paragraph, at most `sentences` sentences and
    /// `limit` characters. Nil when nothing usable came back.
    static func read(_ answer: String, sentences limit: Int = 3, characters: Int = 360) -> String? {
        let flat = answer
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”«» "))
        guard !flat.isEmpty else { return nil }

        var kept: [String] = []
        var current = ""
        for character in flat {
            current.append(character)
            if ".!?".contains(character) {
                kept.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                if kept.count == limit { break }
            }
        }
        if kept.isEmpty { kept = [current.trimmingCharacters(in: .whitespaces)] }

        var text = kept.joined(separator: " ")
        if text.count > characters { text = String(text.prefix(characters - 1)) + "…" }
        return text.isEmpty ? nil : text
    }
}
