import Foundation

/// A model the spike measures. Revisions are pinned so a run can be repeated.
nonisolated public struct SpikeModel: Sendable, Codable, Hashable {
    public enum Family: String, Sendable, Codable {
        case qwen35, gemma4, apple
    }

    public let id: String
    public let name: String
    public let repository: String
    /// Full commit hash on Hugging Face; empty for Apple Intelligence.
    public let revision: String
    public let expectedDownloadBytes: Int64
    public let family: Family

    public init(id: String, name: String, repository: String, revision: String, expectedDownloadBytes: Int64, family: Family) {
        self.id = id
        self.name = name
        self.repository = repository
        self.revision = revision
        self.expectedDownloadBytes = expectedDownloadBytes
        self.family = family
    }

    public static let all: [SpikeModel] = [
        SpikeModel(id: "qwen35-2b", name: "Qwen3.5-2B", repository: "mlx-community/Qwen3.5-2B-4bit",
                   revision: "674aaa7240b91e8012fcad5d791b7dfe5ba90207", expectedDownloadBytes: 1_750_000_000, family: .qwen35),
        SpikeModel(id: "gemma4-e4b", name: "Gemma 4 E4B", repository: "mlx-community/gemma-4-e4b-it-4bit",
                   revision: "475b9088d29754a3379866cf5aeb6b41acd313c2", expectedDownloadBytes: 5_180_000_000, family: .gemma4),
        SpikeModel(id: "qwen35-4b", name: "Qwen3.5-4B", repository: "mlx-community/Qwen3.5-4B-4bit",
                   revision: "0e7ffd5c629ef7719d4cbc04069232580bfa9d9c", expectedDownloadBytes: 3_060_000_000, family: .qwen35),
        SpikeModel(id: "qwen35-9b", name: "Qwen3.5-9B", repository: "mlx-community/Qwen3.5-9B-4bit",
                   revision: "8b2b98c00a6b4d291155e4890773ca8f769aee53", expectedDownloadBytes: 5_980_000_000, family: .qwen35),
        SpikeModel(id: "apple", name: "Apple Intelligence", repository: "", revision: "",
                   expectedDownloadBytes: 0, family: .apple),
    ]

    public static func named(_ id: String) -> SpikeModel? {
        all.first { $0.id == id }
    }
}
