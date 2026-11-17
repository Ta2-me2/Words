import Foundation

/// What a person reads when a package is not a zip archive Words can open.
/// Apart from ZipArchive.swift, which words-bridge compiles without a catalog.
nonisolated extension ZipArchive.Failure: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notAZip: String(localized: "This isn’t an Anki package.")
        case .unsupported(let what): String(localized: "The package uses \(what), which Words cannot read.")
        case .damaged(let what): String(localized: "The package is damaged: \(what).")
        }
    }
}
