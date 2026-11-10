import Foundation
import FoundationModels
import HuggingFace
import MLXFoundationModels
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import MLXVLM
import Tokenizers

/// What it takes to fetch and run one model. The catalogue itself — which
/// models there are, what each can do — lives in the app, where it can be
/// checked without MLX; this package only downloads and loads.
public struct ModelWeights: Hashable, Sendable {
    public let name: String
    /// The Hugging Face repository the weights come from.
    public let repository: String
    /// The commit to fetch, never a branch.
    public let revision: String
    /// Tokens that end an answer, which the weights folder does not say.
    public let stopTokens: Set<String>
    public let seesPictures: Bool
    public let callsTools: Bool

    public init(
        name: String,
        repository: String,
        revision: String,
        stopTokens: Set<String>,
        seesPictures: Bool,
        callsTools: Bool
    ) {
        self.name = name
        self.repository = repository
        self.revision = revision
        self.stopTokens = stopTokens
        self.seesPictures = seesPictures
        self.callsTools = callsTools
    }
}

public enum CompanionError: LocalizedError {
    case notInstalled(String)
    case badRepository(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled(let name): "\(name) isn’t installed. Install it in Settings."
        case .badRepository(let id): "“\(id)” is not a model this app knows how to fetch."
        }
    }
}

/// Downloading models and handing them to Foundation Models. Where they live
/// and whether they count as installed is the app's business (`ModelFolder`).
public enum CompanionStore {

    /// What a model is made of: its weights, its configuration and tokenizer,
    /// and its chat template. Nothing else in the repository is needed.
    static let files = ["*.safetensors", "*.json", "*.jinja"]

    static func cache(_ directory: URL) -> HubCache {
        HubCache(cacheDirectory: directory)
    }

    /// Downloads a model into `directory`. A download that was interrupted
    /// picks up where it stopped: finished files are kept and a half-written
    /// one is continued.
    public static func download(
        _ weights: ModelWeights,
        into directory: URL,
        progress: @escaping @MainActor @Sendable (Progress) -> Void
    ) async throws {
        guard let repo = Repo.ID(rawValue: weights.repository) else {
            throw CompanionError.badRepository(weights.repository)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let client = HubClient(host: HubClient.defaultHost, tokenProvider: .none, cache: cache(directory))
        _ = try await client.downloadSnapshot(
            of: repo,
            revision: weights.revision,
            matching: files,
            progressHandler: progress
        )
    }

    /// Lets go of every model in memory — gigabytes of it — until one is asked
    /// for again, which reads it back from disk in a few seconds.
    public static func unload() async {
        if #available(macOS 27, *) {
            await MLXLanguageModel.evictAll()
        }
    }

    /// The model, ready to hand to a Foundation Models session. It is read
    /// from disk only — asking a question never downloads anything.
    ///
    /// - Parameter folder: the installed snapshot, or `nil` when there is none.
    @available(macOS 27, *)
    public static func languageModel(
        _ weights: ModelWeights,
        cacheDirectory: URL,
        folder: @escaping @Sendable () -> URL?
    ) -> MLXLanguageModel {
        var capabilities: [LanguageModelCapabilities.Capability] = []
        if weights.seesPictures { capabilities.append(.vision) }
        if weights.callsTools { capabilities.append(.toolCalling) }
        return MLXLanguageModel(
            configuration: ModelConfiguration(id: weights.repository, extraEOSTokens: weights.stopTokens),
            capabilities: capabilities,
            weightsLocation: { _ in folder() ?? cacheDirectory },
            load: { _, _ in
                guard let directory = folder() else {
                    throw CompanionError.notInstalled(weights.name)
                }
                return try await loadModelContainer(
                    from: #hubDownloader(HubClient(host: HubClient.defaultHost, tokenProvider: .none, cache: cache(cacheDirectory))),
                    using: #huggingFaceTokenizerLoader(),
                    configuration: ModelConfiguration(directory: directory, extraEOSTokens: weights.stopTokens)
                )
            }
        )
    }
}
