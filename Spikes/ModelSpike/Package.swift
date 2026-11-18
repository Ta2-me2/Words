// swift-tools-version: 6.2
import PackageDescription

// Stage 4 spike: measures local models outside the app. Same dependency
// versions as Packages/WordsCompanion, so what is measured here is what the
// app would run.
let package = Package(
    name: "ModelSpike",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", revision: "c6446cf7bfb7cea76408013b614d4b2c530eaa03"),
        .package(url: "https://github.com/huggingface/swift-huggingface", from: "0.10.2"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.4"),
    ],
    targets: [
        // The scoring, and the app's own Model, Scheduling and FoundationTool
        // through symbolic links in Sources/SpikeCore/App (stage 25d1): the
        // models are asked what the app asks and their calls go through the
        // app's own checks. Built the way Tests/run.sh builds them.
        .target(
            name: "SpikeCore",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .executableTarget(
            name: "model-spike",
            dependencies: [
                "SpikeCore",
                .product(name: "MLXFoundationModels", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXVLM", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
