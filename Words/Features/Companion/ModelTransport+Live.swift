import Foundation
import WordsCompanion

extension ModelTransport {
    /// The real one: Hugging Face for the files, MLX for memory.
    static let live = ModelTransport(
        download: { model, folder, progress in
            try await CompanionStore.download(model.weights, into: folder, progress: progress)
        },
        unload: {
            await CompanionStore.unload()
        },
        facts: { folder in
            MacFacts(
                memoryBytes: ProcessInfo.processInfo.physicalMemory,
                freeDiskBytes: ModelFolder.freeBytes(at: folder)
            )
        }
    )
}
