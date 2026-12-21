import Foundation

/// A model the learner can install on this Mac, as the catalogue lists it.
///
/// Lives in `Model`, not in the package that runs the weights, so that the
/// recommendation and what each model can do are checked without MLX
/// (DECISIONS п. 105). Numbers come from the measurements of stage 4
/// (`Spikes/ModelSpike/results`, in the history up to commit 1383803).
nonisolated struct LocalModel: Identifiable, Hashable, Sendable {

    nonisolated enum Tier: String, CaseIterable, Sendable {
        case fast, medium, heavy
    }

    let id: String
    let name: String
    let maker: String
    /// The Hugging Face repository the weights come from.
    let repository: String
    /// The full commit the measurements were taken on; downloads are pinned to it.
    let revision: String
    let tier: Tier
    /// Bytes on disk once installed.
    let downloadBytes: Int64
    /// Peak memory with a request of about 3.4 thousand tokens.
    let peakBytes: Int64
    let capabilities: AICapabilities
    /// Tokens that end an answer, which the weights folder does not say.
    let stopTokens: [String]
    let licenseName: String
    let licenseURL: URL

    static let all: [LocalModel] = [
        LocalModel(
            id: "qwen35-2b", name: "Qwen3.5-2B", maker: "Qwen", // not UI: the maker's name
            repository: "mlx-community/Qwen3.5-2B-4bit",
            revision: "674aaa7240b91e8012fcad5d791b7dfe5ba90207",
            tier: .fast, downloadBytes: 1_749_102_592, peakBytes: 3_399_960_904,
            capabilities: [.seesPictures], stopTokens: ["<|im_end|>"],
            licenseName: "Apache-2.0",
            licenseURL: URL(string: "https://huggingface.co/Qwen/Qwen3.5-2B/blob/main/LICENSE")!
        ),
        LocalModel(
            id: "gemma4-e4b", name: "Gemma 4 E4B", maker: "Google", // not UI: the maker's name
            repository: "mlx-community/gemma-4-e4b-it-4bit",
            revision: "475b9088d29754a3379866cf5aeb6b41acd313c2",
            tier: .medium, downloadBytes: 5_179_256_832, peakBytes: 6_453_711_552,
            capabilities: [.seesPictures], stopTokens: ["<turn|>"],
            licenseName: "Apache-2.0",
            licenseURL: URL(string: "https://ai.google.dev/gemma/docs/gemma_4_license")!
        ),
        LocalModel(
            id: "qwen35-4b", name: "Qwen3.5-4B", maker: "Qwen", // not UI: the maker's name
            repository: "mlx-community/Qwen3.5-4B-4bit",
            revision: "0e7ffd5c629ef7719d4cbc04069232580bfa9d9c",
            tier: .medium, downloadBytes: 3_061_153_792, peakBytes: 5_565_959_504,
            capabilities: [.seesPictures, .toolCalling], stopTokens: ["<|im_end|>"],
            licenseName: "Apache-2.0",
            licenseURL: URL(string: "https://huggingface.co/Qwen/Qwen3.5-4B/blob/main/LICENSE")!
        ),
        LocalModel(
            id: "qwen35-9b", name: "Qwen3.5-9B", maker: "Qwen", // not UI: the maker's name
            repository: "mlx-community/Qwen3.5-9B-4bit",
            revision: "8b2b98c00a6b4d291155e4890773ca8f769aee53",
            tier: .heavy, downloadBytes: 5_977_100_288, peakBytes: 8_287_720_800,
            capabilities: [.seesPictures, .toolCalling], stopTokens: ["<|im_end|>"],
            licenseName: "Apache-2.0",
            licenseURL: URL(string: "https://huggingface.co/Qwen/Qwen3.5-9B/blob/main/LICENSE")!
        ),
    ]

    /// The models of one class of power, in catalogue order.
    static func models(in tier: Tier) -> [LocalModel] {
        all.filter { $0.tier == tier }
    }

    static func named(_ id: String) -> LocalModel? {
        all.first { $0.id == id }
    }

    /// Gemma 3 4B from 1.0.0 and 1.1.0. Not in the catalogue, but it may still
    /// be on the disk, and a choice made in 1.x may still name it.
    static let legacyID = "gemma-3-4b"
    static let legacyName = "Gemma 3 4B"
    static let legacyRepository = "mlx-community/gemma-3-4b-it-qat-4bit"

    /// The name for any stored id: a catalogue model, the old Gemma 3, or the id itself.
    static func displayName(for id: String) -> String {
        if let model = named(id) { return model.name }
        if id == legacyID { return legacyName }
        return id
    }

    /// What the engine says it can do: what the catalogue lists, if this Mac can run it at all.
    func engineCapabilities(canRun: Bool) -> AICapabilities {
        canRun ? capabilities : []
    }

    /// Whether the choice `.local(id)` can answer, and if not, why.
    static func readiness(
        for id: String,
        canRun: Bool,
        isInstalled: (LocalModel) -> Bool
    ) -> AIReadiness {
        if id == legacyID { return .retired(legacyName) }
        guard let model = named(id) else { return .notInstalled(id) }
        guard canRun else { return .unsupported }
        return isInstalled(model) ? .ready : .notInstalled(model.name)
    }
}
