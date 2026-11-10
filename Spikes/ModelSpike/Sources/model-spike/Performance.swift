import FoundationModels
import Foundation
import MLXLMCommon
import SpikeCore

struct Run {
    var firstToken: Double
    var info: GenerateCompletionInfo?
    var text: String
}

private func median(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    return values.sorted()[values.count / 2]
}

/// One generation straight through MLX, so tokens and times are visible.
private func generateOnce(_ container: ModelContainer, model: SpikeModel, prompt: String) async throws -> Run {
    let started = Date()
    // Qwen3.5 thinks unless told not to; Wordy's answers should not.
    let context: [String: any Sendable]? = model.family == .qwen35 ? ["enable_thinking": false] : nil
    let input = UserInput(chat: [.system(PerfPrompt.system), .user(prompt)], additionalContext: context)
    let prepared = try await container.prepare(input: input)
    let stream = try await container.generate(
        input: prepared,
        parameters: GenerateParameters(maxTokens: 256, temperature: 0)
    )
    var first: Double?
    var text = ""
    var info: GenerateCompletionInfo?
    for await item in stream {
        switch item {
        case .chunk(let piece):
            if first == nil { first = Date().timeIntervalSince(started) }
            text += piece
        case .info(let i):
            info = i
        default:
            break
        }
    }
    return Run(firstToken: first ?? Date().timeIntervalSince(started), info: info, text: text)
}

func perf(_ model: SpikeModel) async throws {
    if model.family == .apple {
        try await perfApple(model)
        return
    }
    let loadStarted = Date()
    let container = try await Store.container(for: model)
    let loadSeconds = Date().timeIntervalSince(loadStarted)
    print("  loaded in \(String(format: "%.1f", loadSeconds)) s")

    let cold = try await generateOnce(container, model: model, prompt: PerfPrompt.text)
    var warm: [Run] = []
    for _ in 0..<3 {
        warm.append(try await generateOnce(container, model: model, prompt: PerfPrompt.text))
    }
    let peak = Memory.peakBytes()

    let long = try await generateOnce(container, model: model, prompt: PerfPrompt.long)
    let peakLong = Memory.peakBytes()

    let speeds = warm.compactMap { run -> Double? in
        guard let i = run.info, i.generateTime > 0 else { return nil }
        return Double(i.generationTokenCount) / i.generateTime
    }
    let prefill = warm.compactMap { run -> Double? in
        guard let i = run.info, i.promptTime > 0 else { return nil }
        return Double(i.promptTokenCount) / i.promptTime
    }
    let leaked = ([cold] + warm + [long]).contains { $0.text.contains("<think>") || $0.text.contains("</think>") }

    let result = PerfResult(
        model: model.id, revision: model.revision,
        loadSeconds: loadSeconds,
        promptTokens: cold.info?.promptTokenCount,
        coldFirstTokenSeconds: cold.firstToken,
        warmFirstTokenSeconds: median(warm.map(\.firstToken)),
        tokensPerSecond: median(speeds),
        prefillPerSecond: median(prefill),
        peakBytes: peak, peakBytesLong: peakLong,
        thinkingLeaked: leaked,
        note: "long prompt: \(long.info?.promptTokenCount ?? 0) tokens; sample: \(String(warm[0].text.prefix(160)))"
    )
    try ResultStore.write(result, to: Paths.result(model, "perf"))
    print("  \(String(format: "%.1f", result.tokensPerSecond ?? 0)) tok/s, first token \(String(format: "%.2f", result.coldFirstTokenSeconds ?? 0)) s cold, peak \(peak / 1_000_000) MB (4k: \(peakLong / 1_000_000) MB), thinking leaked: \(leaked)")
}

/// Apple Intelligence: only the time to the first piece and the pace of the text.
private func perfApple(_ model: SpikeModel) async throws {
    guard case .available = SystemLanguageModel.default.availability else {
        let note = "Apple Intelligence unavailable: \(SystemLanguageModel.default.availability)"
        try ResultStore.write(PerfResult(model: model.id, revision: "", note: note), to: Paths.result(model, "perf"))
        print("  \(note)")
        return
    }
    var firsts: [Double] = []
    var rates: [Double] = []
    var sample = ""
    for _ in 0..<4 {
        let session = LanguageModelSession(instructions: PerfPrompt.system)
        let started = Date()
        var first: Double?
        var chars = 0
        var text = ""
        for try await snapshot in session.streamResponse(to: PerfPrompt.text) {
            if first == nil { first = Date().timeIntervalSince(started) }
            chars = snapshot.content.count
            text = snapshot.content
        }
        let total = Date().timeIntervalSince(started)
        firsts.append(first ?? total)
        if let first, total > first { rates.append(Double(chars) / (total - first)) }
        sample = text
    }
    let result = PerfResult(
        model: model.id, revision: "",
        coldFirstTokenSeconds: firsts.first, warmFirstTokenSeconds: median(Array(firsts.dropFirst())),
        peakBytes: Memory.peakBytes(),
        note: "characters/s (not tokens): \(median(rates).map { String(format: "%.0f", $0) } ?? "—"); sample: \(String(sample.prefix(160)))"
    )
    try ResultStore.write(result, to: Paths.result(model, "perf"))
    print("  first piece \(String(format: "%.2f", firsts.first ?? 0)) s; \(result.note ?? "")")
}
