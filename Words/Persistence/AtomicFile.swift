import Foundation

/// Writing a file so that a power cut leaves the old one or the new one,
/// never half of either.
nonisolated enum AtomicFile {

    /// Writes beside the target and swaps it in.
    static func write(_ data: Data, to url: URL) throws {
        let fileManager = FileManager.default
        let temporary = url.deletingLastPathComponent().appending(path: "\(UUID().uuidString).tmp")
        try data.write(to: temporary, options: .atomic)
        if fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
            _ = try fileManager.replaceItemAt(url, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: url)
        }
    }
}
