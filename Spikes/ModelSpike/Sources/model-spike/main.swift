import Foundation
import SpikeCore

let usage = """
usage: model-spike <command> <model>
  commands: download perf vision actions samples   (actions takes --runs N, default 3)
            summary                                 (no model: prints the table)
  models:   \(SpikeModel.all.map(\.id).joined(separator: " "))
"""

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
let runs = args.firstIndex(of: "--runs").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 3

print("\(command) \(model.name)")
do {
    switch command {
    case "download": try await download(model)
    case "perf": try await perf(model)
    case "vision": try await vision(model)
    case "actions": try await actions(model, runs: runs)
    case "samples": try await samples(model)
    default: print(usage); exit(2)
    }
} catch {
    // The failure is itself a result: record it and say so.
    let text = String(describing: error)
    print("  FAILED: \(text)")
    switch command {
    case "perf": try? ResultStore.write(PerfResult(model: model.id, revision: model.revision, note: "FAILED: \(text)"), to: Paths.result(model, "perf"))
    case "vision": try? ResultStore.write(VisionResult(model: model.id, passed: 0, answers: [], sees: false, error: text), to: Paths.result(model, "vision"))
    case "actions": try? ResultStore.write(ActionsResult(model: model.id, runs: [], note: "FAILED: \(text)"), to: Paths.result(model, "actions"))
    case "samples": try? ResultStore.write(SamplesResult(model: model.id, samples: [], note: "FAILED: \(text)"), to: Paths.result(model, "samples"))
    default: break
    }
    exit(1)
}
