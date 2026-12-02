import Foundation

/// The folder the browser hands packages into, as files.
///
/// The bridge (`words-bridge`) cannot write the library — only the app can, or
/// its next save would wipe whatever was written — so it leaves each package
/// here as `<ms>-<uuid>.wordspack`, written to `….wordspack.tmp` first and
/// renamed; a request to take a word back is `<ms>-<uuid>.wordsremove`, the
/// same way, and the time its Practice took `<ms>-<uuid>.wordstime`. The app takes them out one at a time, in order of name — which is
/// the order they were asked for, the milliseconds being the time of writing
/// and not a date the file system keeps: at launch,
/// and whenever the folder changes while it is open. See `LibraryStore`'s
/// `collectInbox` and the contract in Words EX, `docs/BRIDGE.md`.
nonisolated enum PackageInbox {

    static let packageExtension = "wordspack"
    static let removalExtension = BrowserRemoval.fileExtension
    static let timeExtension = BrowserStudyTime.fileExtension

    /// The files waiting, packages and requests to remove words together,
    /// earliest name first.
    ///
    /// Only finished files: a `.tmp` is one the bridge is still writing, and
    /// `Failed/` is a folder, not a package.
    static func pending(in folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return names
            .filter { [packageExtension, removalExtension, timeExtension].contains(($0 as NSString).pathExtension) && !$0.hasPrefix(".") }
            .sorted()
            .map { folder.appending(path: $0) }
            .filter { url in
                var isFolder: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isFolder)
                    && !isFolder.boolValue
            }
    }

    static func failedFolder(in folder: URL) -> URL {
        folder.appending(path: LibraryLocation.failedFolder, directoryHint: .isDirectory)
    }

    /// Moves a package that would not open into `Failed/`, under a name that
    /// does not overwrite one already there, and says where it went.
    ///
    /// Moved rather than deleted: it may be the only copy of somebody's
    /// evening of subtitles, and it is the thing to look at to see what broke.
    @discardableResult
    static func setAside(_ file: URL, in folder: URL) -> URL? {
        let fileManager = FileManager.default
        let failed = failedFolder(in: folder)
        do {
            try fileManager.createDirectory(at: failed, withIntermediateDirectories: true)
            var destination = failed.appending(path: file.lastPathComponent)
            var copy = 2
            while fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                let stem = file.deletingPathExtension().lastPathComponent
                destination = failed.appending(path: "\(stem) \(copy).\(file.pathExtension)")
                copy += 1
            }
            try fileManager.moveItem(at: file, to: destination)
            return destination
        } catch {
            return nil
        }
    }
}

/// Calls back on the main thread whenever something is added to, renamed in
/// or removed from a folder.
///
/// A rename into the folder — which is how the bridge finishes a package — is
/// a change to the folder itself, so watching the folder is enough; nothing
/// polls.
final class FolderWatcher {

    private var source: (any DispatchSourceFileSystemObject)?

    /// Starts watching, or returns nil if the folder cannot be opened.
    init?(_ folder: URL, onChange: @escaping @MainActor () -> Void) {
        let descriptor = open(folder.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return nil }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete],
            queue: .main
        )
        source.setEventHandler { MainActor.assumeIsolated { onChange() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    deinit {
        source?.cancel()
    }
}
