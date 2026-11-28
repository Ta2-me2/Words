import Foundation

/// The words of Wordy's memory: the request that finds a fact, the reading of
/// its reply, and the block that tells the model what is remembered.
nonisolated enum MemoryText {

    struct Extracted: Equatable {
        var isGeneral: Bool
        var text: String
    }

    static func extractionInstructions(learning: String, prompts: WordyPrompts = .current) -> String {
        prompts.render(.memoryExtraction, ["learning": learning])
    }

    static func extractionRequest(question: String, answer: String, known: [String]) -> String {
        var text = ""
        if !known.isEmpty {
            text += "Already remembered:\n" + known.suffix(20).map { "- \($0)" }.joined(separator: "\n") + "\n\n"
        }
        text += "Learner: \(question)\nWordy: \(answer)\n\nIf the fact is already remembered, reply NONE."
        return text
    }

    private static let quotes = CharacterSet(charactersIn: "\"“”«»")

    private static func unquoted(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: quotes)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reads the model's reply: nil for "nothing to keep" and for anything
    /// that is not in the form asked for.
    static func parse(_ reply: String) -> Extracted? {
        guard let first = reply.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty }) else { return nil }
        var line = first.replacingOccurrences(of: "**", with: "")
        while let start = line.first, "-*• ".contains(start) { line.removeFirst() }
        line = unquoted(line)
        if line.range(of: "none", options: [.anchored, .caseInsensitive]) != nil { return nil }
        let isGeneral: Bool
        var rest: Substring
        if line.range(of: "GENERAL:", options: [.anchored]) != nil {
            isGeneral = true
            rest = line.dropFirst("GENERAL:".count)
        } else if line.range(of: "LANGUAGE:", options: [.anchored]) != nil {
            isGeneral = false
            rest = line.dropFirst("LANGUAGE:".count)
        } else {
            return nil
        }
        let text = unquoted(String(rest))
        guard text.count >= 3, text.count <= WordyMemory.maxTextLength else { return nil }
        if text.compare("none", options: .caseInsensitive) == .orderedSame { return nil }
        return Extracted(isGeneral: isGeneral, text: text)
    }

    /// The memory as the model is told it, within a budget of tokens: the
    /// newest facts first, then what the study history says.
    static func block(
        facts: [MemoryFact], trends: LearnerTrends?, budgetTokens: Int, prompts: WordyPrompts = .current
    ) -> String? {
        func fits(_ text: String) -> Bool { ChatContext.estimate(text) <= budgetTokens }
        // The facts that fit, newest first: one more line until the next one
        // would not.
        var remembered: String?
        var kept: [String] = []
        for fact in facts {
            let tried = prompts.render(.memoryFacts, ["facts": (kept + ["- \(fact.text)"]).joined(separator: "\n")])
            guard fits(tried) else { break }
            kept.append("- \(fact.text)")
            remembered = tried
        }
        var history: String?
        if let trends, !trends.isEmpty {
            let values: [String: String?] = [
                "hard_words": trends.hardWords.isEmpty ? nil : trends.hardWords.joined(separator: ", "),
                "minutes": trends.daysLastWeek > 0 ? "\(trends.minutesLastWeek)" : nil,
                "days": trends.daysLastWeek > 0 ? "\(trends.daysLastWeek)" : nil,
                "time_of_day": trends.usualTime?.rawValue,
            ]
            if values.values.contains(where: { $0 != nil }) {
                let text = prompts.render(.memoryHistory, values)
                if fits([remembered, text].compactMap { $0 }.joined(separator: "\n")) { history = text }
            }
        }
        let parts = [remembered, history].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    static func budget(for window: ContextWindow) -> Int {
        min(800, window.tokens / 8)
    }
}
