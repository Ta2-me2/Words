import Foundation

/// What a model is told about a dictation sitting: always in English, whatever
/// the interface language (DECISIONS 177). The line shown when no model can be
/// asked is `DictationSummaryText.fallback`, from the String Catalog.
nonisolated extension DictationSummaryText {

    static func instructions(meanings: String, prompts: WordyPrompts = .current) -> String {
        prompts.render(.dictationSummary, ["meanings": meanings])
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

    /// Given to a chat opened at the end of a sitting, so that it knows what
    /// the learner is looking at.
    static func sittingNote(_ summary: DictationSummary) -> String {
        "The learner has just finished a dictation sitting: \(summary.phrases) \(summary.phrases == 1 ? "phrase" : "phrases"), "
            + "\(percent(summary.accuracy)) of the words right, \(summary.perfect) with every word right, "
            + "longest run without a mistake \(summary.bestRun), \(summary.missed) to come round again."
    }
}
