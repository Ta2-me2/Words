import Foundation
import FoundationModels
import MLXFoundationModels
import SpikeCore

private func languageModel(for model: SpikeModel, capabilities: [LanguageModelCapabilities.Capability]) -> (any LanguageModel)? {
    if model.family == .apple {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        return SystemLanguageModel.default
    }
    return Store.languageModel(for: model, capabilities: capabilities)
}

/// Runs `body`, giving up (and cancelling it) after `seconds`.
private func withTimeout<T: Sendable>(_ seconds: Double, _ body: @escaping () async throws -> T) async throws -> T {
    let work = Task { try await body() }
    let timer = Task {
        try await Task.sleep(for: .seconds(seconds))
        work.cancel()
    }
    defer { timer.cancel() }
    do {
        return try await work.value
    } catch {
        if Task.isCancelled || work.isCancelled { throw SpikeError.timeout }
        throw error
    }
}

func actions(_ model: SpikeModel, runs: Int) async throws {
    guard let lm = languageModel(for: model, capabilities: [.toolCalling]) else {
        let note = "Apple Intelligence unavailable: \(SystemLanguageModel.default.availability)"
        try ResultStore.write(ActionsResult(model: model.id, runs: [], note: note), to: Paths.result(model, "actions"))
        print("  \(note)")
        return
    }
    var options = GenerationOptions()
    // The companion's temperature (CardAssistant).
    options.temperature = 0.3
    // A call that adds twenty words with their meanings is about 800 tokens
    // long; at 400 it is cut off in the middle (stage 15b). The app's
    // action session needs the same room.
    options.maximumResponseTokens = 1200

    let log = ToolLog()
    var all: [TaskRun] = []
    for task in ToolTasks.all {
        for n in 1...runs {
            _ = await log.drain()
            let session = LanguageModelSession(model: lm, tools: allTools(log: log), instructions: ToolTasks.instructions)
            var verdict: Verdict
            do {
                _ = try await withTimeout(120) { try await session.respond(to: task.prompt, options: options) }
                verdict = .correct
            } catch {
                verdict = .error(String(describing: error))
            }
            let calls = await log.drain()
            if case .error = verdict {} else { verdict = Scoring.judge(task, calls: calls) }
            all.append(TaskRun(taskID: task.id, verdict: verdict, calls: calls))
            print("  \(task.id) #\(n): \(verdict.label) \(verdict.detail) \(calls.map(\.name))")
        }
    }
    let result = ActionsResult(model: model.id, runs: all)
    try ResultStore.write(result, to: Paths.result(model, "actions"))
    print("  \(Int(result.share * 100)) % right, forbidden \(result.forbidden), errors \(result.errors) — can act: \(result.canAct)")
}

func samples(_ model: SpikeModel) async throws {
    guard let lm = languageModel(for: model, capabilities: []) else {
        let note = "Apple Intelligence unavailable: \(SystemLanguageModel.default.availability)"
        try ResultStore.write(SamplesResult(model: model.id, samples: [], note: note), to: Paths.result(model, "samples"))
        print("  \(note)")
        return
    }
    var options = GenerationOptions()
    options.temperature = 0.3
    options.maximumResponseTokens = 500
    var out: [SamplesResult.Sample] = []
    for question in SampleQuestions.questions {
        let session = LanguageModelSession(model: lm, instructions: PerfPrompt.system)
        let prompt = SampleQuestions.card + "\n\n" + question
        let answer: String
        do {
            answer = try await withTimeout(180) { try await session.respond(to: prompt, options: options).content }
        } catch {
            answer = "ERROR: \(error)"
        }
        out.append(.init(question: question, answer: answer))
        print("  Q: \(question)\n  A: \(answer.prefix(200))")
    }
    try ResultStore.write(SamplesResult(model: model.id, samples: out), to: Paths.result(model, "samples"))
}
