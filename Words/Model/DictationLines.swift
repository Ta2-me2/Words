import Foundation

/// What Wordy says in the dictation, without asking a model.
///
/// After each phrase, a short line from the app: instant, the same on every
/// engine, and never wrong about what was typed. Only the sum of a whole
/// sitting is worth a model's time (`DictationSummaryText`).
nonisolated enum DictationLines {

    private static let clean = [
        String(localized: "Every word. Nicely heard."),
        String(localized: "Not a letter missed."),
        String(localized: "That was clean."),
    ]

    /// - Parameters:
    ///   - run: phrases in a row without a mistake, this one included.
    ///   - variant: any number that changes between phrases, so that the same
    ///     line does not come twice running.
    static func reaction(to result: DictationResult, revealed: Bool, run: Int, variant: Int) -> String {
        if revealed { return String(localized: "Now you know it. It will come round again.") }
        if result.isPerfect {
            return run >= 3 ? String(localized: "\(run) in a row. Keep going.") : clean[abs(variant) % clean.count]
        }
        if result.isRight { return String(localized: "Right. Only the spelling is off.") }

        let faulty = result.words.filter(\.isFaulty)
        switch faulty.count {
        case 0: return String(localized: "Nothing more was said. Listen for where it ends.")
        case 1: return String(localized: "“\(faulty[0].expected)” is the one to catch.")
        default: return String(localized: "\(result.mistakes) words to catch. They will come round again.")
        }
    }
}

/// The line Wordy closes a sitting with: asked of the model from the figures
/// of the sitting, and written by the app when no model can be asked. What
/// the model is told is in DictationSummaryPrompt.swift, in English.
nonisolated enum DictationSummaryText {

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

    static func fallback(_ summary: DictationSummary) -> String {
        guard summary.phrases > 0 else { return String(localized: "Nothing was answered this time.") }
        let share = percent(summary.accuracy)
        if summary.missed == 0 {
            return summary.accuracy >= 0.9
                ? String(localized: "\(summary.phrases) phrases at \(share). A clean sitting.")
                : String(localized: "\(summary.phrases) phrases at \(share).")
        }
        return String(localized: "\(summary.phrases) phrases at \(share). \(summary.missed) will come round again soon.")
    }

    static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }
}
