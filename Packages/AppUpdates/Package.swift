// swift-tools-version: 6.2
import PackageDescription

// Updating an app that is distributed on GitHub Releases, outside the App Store.
// Sparkle downloads, verifies and installs; this package decides what the app's
// own window shows. It knows nothing about the app it is in, so another app
// takes the folder as it is. README.md says how.
let package = Package(
    name: "AppUpdates",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AppUpdates", targets: ["AppUpdates"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.1"),
    ],
    targets: [
        .target(
            name: "AppUpdates",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")]
        ),
        .testTarget(name: "AppUpdatesTests", dependencies: ["AppUpdates"]),
    ]
)
