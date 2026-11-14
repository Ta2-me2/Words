import Foundation

/// What Wordy says in the dictation, without asking a model.
///
/// After each phrase, a short line from the app: instant, the same on every
/// engine, and never wrong about what was typed. Only the sum of a whole
/// sitting is worth a model's time (`DictationSummaryText`).
nonisolated enum DictationLines {

    private static let clean = [
        "Every word. Nicely heard.",
        "Not a letter missed.",
        "That was clean.",
    ]

    /// - Parameters:
    ///   - run: phrases in a row without a mistake, this one included.
    ///   - variant: any number that changes between phrases, so that the same
    ///     line does not come twice running.
    static func reaction(to result: DictationResult, revealed: Bool, run: Int, variant: Int) -> String {
        if revealed { return "Now you know it. It will come round again." }
        if result.isPerfect {
            return run >= 3 ? "\(run) in a row. Keep going." : clean[abs(variant) % clean.count]
        }
        if result.isRight { return "Right. Only the spelling is off." }

        let faulty = result.words.filter(\.isFaulty)
        switch faulty.count {
        case 0: return "Nothing more was said. Listen for where it ends."
        case 1: return "“\(faulty[0].expected)” is the one to catch."
        default: return "\(result.mistakes) words to catch. They will come round again."
        }
    }
}

/// The line Wordy closes a sitting with: asked of the model from the figures
/// of the sitting, and written by the app when no model can be asked.
nonisolated enum DictationSummaryText {

    static func instructions(meanings: String) -> String {
        """
        You are Wordy, the friendly tutor inside Words, a vocabulary app. A learner has just finished a dictation sitting. \
        Say how it went in one or two short sentences, in \(meanings). Use only the numbers you are given. \
        Do not repeat the list of numbers, do not invent words or phrases, no emoji, no questions.
        """
    }

    static func request(_ summary: DictationSummary, level: String? = nil) -> String {
        var lines = [
            "Dictation sitting:",
            "- phrases answered: \(summary.phrases)",
            "- words right: \(percent(summary.accuracy))",
            "- phrases with every word right: \(summary.perfect)",
            "- longest run without a mistake: \(summary.bestRun)",
            "- phrases that will come round again: \(summary.missed)",
        ]
        if let level { lines.append("- the learner's level: \(level)") }
        lines.append("Write the closing remark.")
        return lines.joined(separator: "\n")
    }

    /// The model's answer, tidied: one paragraph, at most two sentences and
    /// 240 characters. Nil when nothing usable came back.
    static func read(_ answer: String) -> String? {
        let flat = answer
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”«» "))
        guard !flat.isEmpty else { return nil }

        var sentences: [String] = []
        var current = ""
        for character in flat {
            current.append(character)
            if ".!?".contains(character) {
                sentences.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                if sentences.count == 2 { break }
            }
        }
        if sentences.isEmpty { sentences = [current.trimmingCharacters(in: .whitespaces)] }

        var text = sentences.joined(separator: " ")
        if text.count > 240 { text = String(text.prefix(239)) + "…" }
        return text.isEmpty ? nil : text
    }

    /// Given to a chat opened at the end of a sitting, so that it knows what
    /// the learner is looking at.
    static func sittingNote(_ summary: DictationSummary) -> String {
        "The learner has just finished a dictation sitting: \(summary.phrases) \(summary.phrases == 1 ? "phrase" : "phrases"), "
            + "\(percent(summary.accuracy)) of the words right, \(summary.perfect) with every word right, "
            + "longest run without a mistake \(summary.bestRun), \(summary.missed) to come round again."
    }

    static func fallback(_ summary: DictationSummary) -> String {
        guard summary.phrases > 0 else { return "Nothing was answered this time." }
        let share = percent(summary.accuracy)
        if summary.missed == 0 {
            return summary.accuracy >= 0.9
                ? "\(summary.phrases) \(summary.phrases == 1 ? "phrase" : "phrases") at \(share). A clean sitting."
                : "\(summary.phrases) \(summary.phrases == 1 ? "phrase" : "phrases") at \(share)."
        }
        return "\(summary.phrases) \(summary.phrases == 1 ? "phrase" : "phrases") at \(share). "
            + "\(summary.missed) will come round again soon."
    }

    private static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }
}
