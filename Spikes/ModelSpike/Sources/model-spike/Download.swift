import Foundation
import HuggingFace
import SpikeCore

func download(_ model: SpikeModel) async throws {
    guard let repo = Repo.ID(rawValue: model.repository) else { throw SpikeError.badRepository(model.repository) }
    try FileManager.default.createDirectory(at: Paths.models, withIntermediateDirectories: true)
    let started = Date()
    var lastStep = -1
    _ = try await Store.downloader().downloadSnapshot(
        of: repo,
        revision: model.revision,
        matching: ["*.safetensors", "*.json", "*.jinja"],
        progressHandler: { progress in
            let step = Int(progress.fractionCompleted * 20)
            if step != lastStep {
                lastStep = step
                print("  \(model.id): \(step * 5) %")
            }
        }
    )
    guard Store.location(of: model) != nil else { throw SpikeError.notInstalled(model.name) }
    let result = DownloadResult(model: model.id, revision: model.revision,
                                bytesOnDisk: Store.sizeOnDisk(of: model), seconds: Date().timeIntervalSince(started))
    try ResultStore.write(result, to: Paths.result(model, "download"))
    print("  \(model.id): \(result.bytesOnDisk) bytes in \(Int(result.seconds)) s")
}
