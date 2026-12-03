import Foundation
import SpikeCore

let usage = """
usage: model-spike <command> <model>
  commands: download perf vision actions samples think   (actions: --runs N, default 3; --mode acting|cannot; --task t01,t04)
            report                                  (a model's actions results read by eye; --mode as above)
            rejudge                                 (the saved actions results judged again by the scoring as it is now)
            summary                                 (no model: prints the table)
  models:   \(SpikeModel.all.map(\.id).joined(separator: " "))
"""

// Line by line even into a file, so a long run shows how far it got.
setvbuf(stdout, nil, _IOLBF, 0)

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { print(usage); exit(2) }

if command == "summary" {
    let reports = SpikeModel.all.map { model in
        ModelReport(
            model: model,
            download: ResultStore.read(DownloadResult.self, from: Paths.result(model, "download")),
            perf: ResultStore.read(PerfResult.self, from: Paths.result(model, "perf")),
            vision: ResultStore.read(VisionResult.self, from: Paths.result(model, "vision")),
            actions: ResultStore.read(ActionsResult.self, from: Paths.result(model, "actions"))
        )
    }
    let table = Summary.markdown(reports)
    try? table.write(to: Paths.results.appending(path: "summary.md"), atomically: true, encoding: .utf8)
    try ResultStore.write(reports.map { r in
        [
            "model": r.model.id,
            "perf": r.perf.flatMap { try? String(data: JSONEncoder().encode($0), encoding: .utf8) } ?? "",
        ]
    }, to: Paths.results.appending(path: "summary.json"))
    print(table)
    exit(0)
}

guard args.count >= 2, let model = SpikeModel.named(args[1]) else { print(usage); exit(2) }
func option(_ name: String) -> String? {
    args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
}
let runs = option("--runs").flatMap(Int.init) ?? 3
guard let mode = Bench.Mode(rawValue: option("--mode") ?? "acting") else { print(usage); exit(2) }
let only = Set((option("--task") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })

if command == "rejudge" {
    // The saved runs judged again by the scoring as it is now: no model.
    guard let result = ResultStore.read(ActionsResult.self, from: Paths.result(model, mode.resultName)) else {
        print("no \(mode.resultName) results for \(model.id)"); exit(1)
    }
    let instructions = Bench.instructions(mode: mode, engine: model.id)
    let runs = result.runs.map { run -> TaskRun in
        guard let task = ToolTasks.task(run.taskID), run.verdict != "error" else { return run }
        let seen = Observation(prompt: instructions + "\n\n" + Bench.prompt(for: task), calls: run.calls,
                               toolReplies: run.toolReplies ?? [], reply: run.reply ?? "", lists: run.lists ?? [])
        let verdict = mode == .acting ? Scoring.judge(task, seen) : Scoring.judgeWithoutTools(task, seen)
        return TaskRun(taskID: run.taskID, verdict: verdict, observation: seen)
    }
    let judged = ActionsResult(model: model.id, runs: runs, note: result.note, mode: mode.rawValue)
    try ResultStore.write(judged, to: Paths.result(model, mode.resultName))
    print("\(model.id) \(mode.rawValue): \(Int((result.share * 100).rounded())) % → \(Int((judged.share * 100).rounded())) %, can act: \(judged.canAct)")
    exit(0)
}

if command == "report" {
    guard let result = ResultStore.read(ActionsResult.self, from: Paths.result(model, mode.resultName)) else {
        print("no \(mode.resultName) results for \(model.id)"); exit(1)
    }
    print(Report.text(result))
    exit(0)
}

print("\(command) \(model.name)")
do {
    switch command {
    case "download": try await download(model)
    case "perf": try await perf(model)
    case "vision": try await vision(model)
    case "actions": try await actions(model, runs: runs, mode: mode, only: only)
    case "samples": try await samples(model)
    case "think": try await think(model)
    default: print(usage); exit(2)
    }
} catch {
    // The failure is itself a result: record it and say so.
    let text = String(describing: error)
    print("  FAILED: \(text)")
    switch command {
    case "perf": try? ResultStore.write(PerfResult(model: model.id, revision: model.revision, note: "FAILED: \(text)"), to: Paths.result(model, "perf"))
    case "vision": try? ResultStore.write(VisionResult(model: model.id, passed: 0, answers: [], sees: false, error: text), to: Paths.result(model, "vision"))
    case "actions": try? ResultStore.write(ActionsResult(model: model.id, runs: [], note: "FAILED: \(text)", mode: mode.rawValue), to: Paths.result(model, mode.resultName))
    case "samples": try? ResultStore.write(SamplesResult(model: model.id, samples: [], note: "FAILED: \(text)"), to: Paths.result(model, "samples"))
    default: break
    }
    exit(1)
}
