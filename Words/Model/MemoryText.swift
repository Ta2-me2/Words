import Foundation

/// The words of Wordy's memory: the request that finds a fact, the reading of
/// its reply, and the block that tells the model what is remembered.
nonisolated enum MemoryText {

    struct Extracted: Equatable {
        var isGeneral: Bool
        var text: String
    }

    static func extractionInstructions(learning: String) -> String {
        "You read one exchange between a learner of \(learning) and their tutor Wordy and pick out at most one lasting fact the learner said about themselves. Facts worth keeping: how they like answers (short, with examples, in which language), their interests, their goal, their level, topics they find hard. Not worth keeping: questions about words, anything about the tutor, anything said only for this card. Reply with exactly NONE, or one line: GENERAL: <fact> (about them or how they like answers) or LANGUAGE: <fact> (about learning \(learning)). Write the fact in the third person, at most 15 words, in the language the learner writes in."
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
    static func block(facts: [MemoryFact], trends: LearnerTrends?, budgetTokens: Int) -> String? {
        var lines: [String] = []
        func fits(_ extra: String) -> Bool {
            ChatContext.estimate((lines + [extra]).joined(separator: "\n")) <= budgetTokens
        }
        if !facts.isEmpty {
            let header = "What you remember about the learner (they told you in earlier conversations; follow what they asked for):"
            if fits(header) {
                lines.append(header)
                for fact in facts {
                    let line = "- \(fact.text)"
                    guard fits(line) else { break }
                    lines.append(line)
                }
                if lines.count == 1 { lines = [] }
            }
        }
        if let trends, !trends.isEmpty {
            var stats: [String] = []
            if !trends.hardWords.isEmpty {
                stats.append("- Words they keep forgetting lately: \(trends.hardWords.joined(separator: ", ")).")
            }
            if trends.daysLastWeek > 0 {
                stats.append("- Studied \(trends.minutesLastWeek) minutes on \(trends.daysLastWeek) days in the last week.")
            }
            if let part = trends.usualTime {
                stats.append("- Usually studies in the \(part.rawValue).")
            }
            let header = "From their study history (worked out by the app):"
            if !stats.isEmpty, fits(([header] + stats).joined(separator: "\n")) {
                if !lines.isEmpty { lines.append("") }
                lines.append(header)
                lines += stats
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func budget(for window: ContextWindow) -> Int {
        min(800, window.tokens / 8)
    }
}
