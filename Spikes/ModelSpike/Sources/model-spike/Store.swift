import Foundation
import FoundationModels
import HuggingFace
import MLXFoundationModels
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import MLXVLM
import SpikeCore
import Tokenizers

/// Where the spike keeps models and results.
nonisolated enum Paths {
    /// `SPIKE_MODELS`, or `~/Library/Caches/WordsModelSpike/Models`. Never the
    /// app's own `Models` folder: that holds the learner's data.
    static var models: URL {
        if let custom = ProcessInfo.processInfo.environment["SPIKE_MODELS"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Caches/WordsModelSpike/Models", directoryHint: .isDirectory)
    }

    /// `results/` in the folder the spike is run from (Spikes/ModelSpike).
    static var results: URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "results", directoryHint: .isDirectory)
    }

    static func result(_ model: SpikeModel, _ command: String) -> URL {
        results.appending(path: "\(model.id)-\(command).json")
    }
}

nonisolated enum SpikeError: Error, CustomStringConvertible {
    case notInstalled(String)
    case badRepository(String)
    case timeout

    var description: String {
        switch self {
        case .notInstalled(let n): "\(n) is not downloaded. Run: model-spike download <id>"
        case .badRepository(let r): "bad repository \(r)"
        case .timeout: "timed out"
        }
    }
}

nonisolated enum Store {
    static var cache: HubCache { HubCache(cacheDirectory: Paths.models) }

    /// The downloaded snapshot at the pinned revision, if a whole one is on disk.
    static func location(of model: SpikeModel) -> URL? {
        guard let repo = Repo.ID(rawValue: model.repository),
              let snapshot = try? cache.snapshotPath(repo: repo, kind: .model, commitHash: model.revision)
        else { return nil }
        let manager = FileManager.default
        guard manager.fileExists(atPath: snapshot.appending(path: "config.json").path),
              let names = try? manager.contentsOfDirectory(atPath: snapshot.path),
              names.contains(where: { $0.hasSuffix(".safetensors") })
        else { return nil }
        return snapshot
    }

    static func sizeOnDisk(of model: SpikeModel) -> Int64 {
        guard let repo = Repo.ID(rawValue: model.repository) else { return 0 }
        let root = cache.repoDirectory(repo: repo, kind: .model).appending(path: "blobs")
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }

    /// The tokens that end an answer, which the weights folder does not say.
    static func extraEOSTokens(for model: SpikeModel) -> Set<String> {
        switch model.family {
        case .qwen35: ["<|im_end|>"]
        case .gemma4: ["<turn|>"]
        case .apple: []
        }
    }

    static func configuration(for model: SpikeModel, folder: URL) -> ModelConfiguration {
        ModelConfiguration(directory: folder, extraEOSTokens: extraEOSTokens(for: model))
    }

    static func downloader() -> HubClient {
        HubClient(host: HubClient.defaultHost, tokenProvider: .none, cache: cache)
    }

    /// The model in memory, ready for `generate` (the vision factory is tried first, as in the app).
    static func container(for model: SpikeModel) async throws -> ModelContainer {
        guard let folder = location(of: model) else { throw SpikeError.notInstalled(model.name) }
        return try await loadModelContainer(
            from: #hubDownloader(downloader()),
            using: #huggingFaceTokenizerLoader(),
            configuration: configuration(for: model, folder: folder)
        )
    }

    /// The same model as a Foundation Models `LanguageModel`, the way the app hands one to a session.
    static func languageModel(for model: SpikeModel, capabilities: [LanguageModelCapabilities.Capability]) -> MLXLanguageModel {
        let registered = ModelConfiguration(id: model.repository, extraEOSTokens: extraEOSTokens(for: model))
        return MLXLanguageModel(
            configuration: registered,
            capabilities: capabilities,
            weightsLocation: { _ in location(of: model) ?? Paths.models },
            load: { _, _ in
                guard let folder = location(of: model) else { throw SpikeError.notInstalled(model.name) }
                return try await loadModelContainer(
                    from: #hubDownloader(downloader()),
                    using: #huggingFaceTokenizerLoader(),
                    configuration: configuration(for: model, folder: folder)
                )
            }
        )
    }
}
