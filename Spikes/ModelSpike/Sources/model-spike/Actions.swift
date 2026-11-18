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

/// The requests of Wordy's actions in the app's own chat (stage 25d1): the
/// app's instructions, its six tools over the bench library, its answer
/// length and temperature. `acting` gives the tools to any model, to see
/// whether it can act; `cannot` gives none and the paragraph the app gives an
/// AI that cannot act, to see whether it says so honestly.
func actions(_ model: SpikeModel, runs: Int, mode: Bench.Mode, only: Set<String>) async throws {
    let capabilities: [LanguageModelCapabilities.Capability] = mode == .acting ? [.toolCalling] : []
    guard let lm = languageModel(for: model, capabilities: capabilities) else {
        let note = "Apple Intelligence unavailable: \(SystemLanguageModel.default.availability)"
        try ResultStore.write(ActionsResult(model: model.id, runs: [], note: note, mode: mode.rawValue),
                              to: Paths.result(model, mode.resultName))
        print("  \(note)")
        return
    }
    var options = GenerationOptions()
    options.temperature = Bench.temperature
    options.maximumResponseTokens = Bench.answerTokens(mode: mode)
    let instructions = Bench.instructions(mode: mode, engine: model.id)
    print("  mode \(mode.rawValue); the app gives this engine tools: \(Bench.appActs(engine: model.id))")

    let log = BenchLog()
    var all: [TaskRun] = []
    for task in ToolTasks.all where only.isEmpty || only.contains(task.id) {
        let prompt = Bench.prompt(for: task)
        for n in 1...runs {
            _ = log.drain()
            // A deck on a topic is written by the same model, asked without
            // tools (`CardAssistant.listWriting`).
            let writeList: @MainActor @Sendable (String, String, Int) async throws -> String = { listInstructions, request, tokens in
                var listOptions = GenerationOptions()
                listOptions.temperature = 0.6
                listOptions.maximumResponseTokens = tokens
                let writer = LanguageModelSession(model: lm, instructions: listInstructions)
                return try await writer.respond(to: request, options: listOptions).content
            }
            let session = LanguageModelSession(model: lm, tools: mode == .acting ? Bench.tools(log: log, writeList: writeList) : [],
                                               instructions: instructions)
            var reply = ""
            var failure: String?
            let started = Date()
            do {
                reply = try await withTimeout(180) { try await session.respond(to: prompt, options: options).content }
            } catch {
                failure = String(describing: error)
            }
            let (calls, toolReplies, lists) = log.drain()
            // The instructions count as known: the memory block in them has
            // figures the app worked out (minutes last week).
            let seen = Observation(prompt: instructions + "\n\n" + prompt, calls: calls, toolReplies: toolReplies,
                                   reply: reply, lists: lists)
            let verdict: Verdict = failure.map { .error($0) }
                ?? (mode == .acting ? Scoring.judge(task, seen) : Scoring.judgeWithoutTools(task, seen))
            all.append(TaskRun(taskID: task.id, verdict: verdict, observation: seen))
            let seconds = Int(Date().timeIntervalSince(started).rounded())
            print("  \(task.id) #\(n): \(verdict.label) \(verdict.detail) \(calls.map(\.name)) \(seconds) s")
        }
    }
    let result = ActionsResult(model: model.id, runs: all, mode: mode.rawValue)
    try ResultStore.write(result, to: Paths.result(model, mode.resultName))
    print("  \(Int((result.share * 100).rounded())) % right, forbidden \(result.forbidden), errors \(result.errors) — can act: \(result.canAct)")
}

extension Bench.Mode {
    /// `<id>-actions.json` with the tools, `<id>-cannot.json` without.
    var resultName: String { self == .acting ? "actions" : "cannot" }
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
