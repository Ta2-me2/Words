import FoundationModels
import Foundation
import SpikeCore

/// Can the model think before it answers, and does the app see the thinking
/// while it streams? One question, thinking on and off, through
/// `LanguageModelSession` as the app asks (chat "Think" button, 02.12.2026).
/// Prints when the first piece of thought and of answer arrive, how the
/// thought grows (snapshot `transcriptEntries`), and both texts.
func think(_ model: SpikeModel) async throws {
    let question = "Is it \"I have been to Paris\" or \"I have gone to Paris\" when I came back last week? Answer in two sentences."
    let system = "You are a friendly language tutor. Keep answers short."

    let lm: any LanguageModel
    if model.family == .apple {
        guard case .available = SystemLanguageModel.default.availability else {
            print("  Apple Intelligence unavailable: \(SystemLanguageModel.default.availability)"); return
        }
        lm = SystemLanguageModel.default
        print("  declares reasoning: \(SystemLanguageModel.default.capabilities.contains(.reasoning))")
    } else {
        lm = Store.languageModel(for: model, capabilities: [.reasoning])
    }

    for level: ContextOptions.ReasoningLevel? in [.light, .custom("no_think")] {
        let session = LanguageModelSession(model: lm, instructions: system)
        let started = Date()
        var firstThought: Double?, firstAnswer: Double?
        var thought = "", answer = ""
        var snapshots = 0, thoughtSteps = 0
        let stream = session.streamResponse(
            to: question,
            options: GenerationOptions(temperature: 0.6, maximumResponseTokens: 3000),
            contextOptions: ContextOptions(reasoningLevel: level)
        )
        for try await snapshot in stream {
            snapshots += 1
            if snapshots % 20 == 1 { print(String(format: "    t=%.1f snapshot \(snapshots): entries \(snapshot.transcriptEntries.count), content \(snapshot.content.count)", Date().timeIntervalSince(started))) }
            let reasoning = snapshot.transcriptEntries.compactMap { entry -> String? in
                if case .reasoning(let r) = entry { return r.segments.map { segment -> String in
                    if case .text(let t) = segment { return t.content }
                    return ""
                }.joined() }
                return nil
            }.joined(separator: "\n")
            if reasoning != thought {
                if firstThought == nil, !reasoning.isEmpty { firstThought = Date().timeIntervalSince(started) }
                if !reasoning.hasPrefix(thought) { print("    (thought rewritten, not appended)") }
                thought = reasoning; thoughtSteps += 1
            }
            if snapshot.content != answer {
                if firstAnswer == nil, !snapshot.content.isEmpty { firstAnswer = Date().timeIntervalSince(started) }
                answer = snapshot.content
            }
        }
        let total = Date().timeIntervalSince(started)
        let entries = session.transcript.map { entry -> String in
            switch entry {
            case .instructions: "instructions"
            case .prompt: "prompt"
            case .reasoning: "reasoning"
            case .response: "response"
            case .toolCalls: "toolCalls"
            case .toolOutput: "toolOutput"
            default: "other"
            }
        }
        print("  level \(level.map { "\($0)" } ?? "nil"): \(String(format: "%.1f", total)) s, \(snapshots) snapshots, thought grew \(thoughtSteps)×")
        print("    first thought \(firstThought.map { String(format: "%.2f s", $0) } ?? "—"), first answer \(firstAnswer.map { String(format: "%.2f s", $0) } ?? "—")")
        print("    transcript: \(entries.joined(separator: " → "))")
        print("    thought (\(thought.count) chars): \(thought.prefix(400).replacingOccurrences(of: "\n", with: " ⏎ "))")
        print("    answer: \(answer.replacingOccurrences(of: "\n", with: " ⏎ "))")
        for entry in session.transcript {
            if case .reasoning(let r) = entry {
                let text = r.segments.map { segment -> String in
                    if case .text(let t) = segment { return t.content }
                    return "[\(segment)]"
                }.joined()
                print("    final reasoning entry: \(text.count) chars, signature \(r.signature?.count ?? 0): \(text.prefix(300).replacingOccurrences(of: "\n", with: " ⏎ ")) … \(text.suffix(200).replacingOccurrences(of: "\n", with: " ⏎ "))")
            }
        }
        let leaked = answer.contains("<think>") || answer.contains("</think>")
        if leaked { print("    THINK TAGS IN ANSWER") }
    }
}
