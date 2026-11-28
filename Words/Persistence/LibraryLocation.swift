import Foundation

/// Where the library lives on disk.
///
/// One folder in Application Support, which is where a Mac application keeps
/// data the user does not open by hand. No document to lose track of, no
/// sandbox permission to ask for, and nothing to configure.
nonisolated enum LibraryLocation {

    static let folderName = "Words" // not UI: a folder name
    static let libraryFilename = "Library.json"

    /// Recordings and drawings: everything that belongs to a word but is too
    /// big to live inside a document meant to stay readable.
    static let mediaFolder = "Media" // not UI: a folder name

    /// Where a library made up for the occasion goes, when there is one.
    ///
    /// Set `WORDS_DATA_FOLDER` and the app reads and writes there instead.
    /// Nothing in the app sets it; it is for running a build against a
    /// throwaway library — a screen that only appears after months of reviews
    /// can be looked at today, and without going anywhere near the words
    /// somebody is actually learning.
    static let folderVariable = "WORDS_DATA_FOLDER"

    /// `~/Library/Application Support/Words`
    static var folder: URL {
        if let made = ProcessInfo.processInfo.environment[folderVariable]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !made.isEmpty {
            return URL(fileURLWithPath: (made as NSString).expandingTildeInPath, isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Application Support", directoryHint: .isDirectory) // not UI: a folder name
        return support.appending(path: folderName, directoryHint: .isDirectory)
    }

    static var libraryURL: URL {
        folder.appending(path: libraryFilename)
    }

    /// Packages from the browser, waiting to be read: the bridge puts them
    /// here, and the app is the only one that takes them out. See
    /// `PackageInbox`.
    static let inboxFolder = "Inbox" // not UI: a folder name

    /// The on-device models. Inside the data folder, so a throwaway library
    /// (`WORDS_DATA_FOLDER`) keeps its models apart too.
    static let modelsFolder = "Models" // not UI: a folder name

    static var modelsURL: URL {
        folder.appending(path: modelsFolder, directoryHint: .isDirectory)
    }

    /// Packages from the browser that could not be read, kept for looking at.
    /// One file per conversation with Wordy.
    static let chatsFolder = "Chats" // not UI: a folder name

    static let failedFolder = "Failed" // not UI: a folder name

    /// What Wordy remembers about the learner: `Wordy/Memory.json`.
    static let wordyFolder = "Wordy" // not UI: a folder name
    static let memoryFilename = "Memory.json"
    /// The learner's changes to Wordy's prompts: `Wordy/Prompts.json` (F41).
    static let promptsFilename = "Prompts.json"

    /// `~/Library/Application Support/Words/Inbox`
    static var inboxURL: URL {
        folder.appending(path: inboxFolder, directoryHint: .isDirectory)
    }
}
