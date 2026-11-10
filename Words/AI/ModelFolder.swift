import Foundation

nonisolated enum ModelFolderError: Error, Equatable {
    /// The download ended without the files a model is made of.
    case incomplete
}

/// What is on disk for each model, in the layout of the Hugging Face cache:
/// `<folder>/models--<org>--<name>/{blobs, refs, snapshots/<revision>}`.
///
/// A model counts as installed only when the app has written its marker after
/// a download that finished (DECISIONS п. 106); anything less is partial —
/// it carries on when installed again, or is removed.
nonisolated enum ModelFolder {

    static let markerName = ".words-installed"

    nonisolated enum Status: Equatable, Sendable {
        case absent
        case partial(bytes: Int64)
        case installed(bytes: Int64)
    }

    static func repoFolder(_ repository: String, in folder: URL) -> URL {
        folder.appending(
            path: "models--" + repository.replacingOccurrences(of: "/", with: "--"),
            directoryHint: .isDirectory
        )
    }

    static func snapshot(of model: LocalModel, in folder: URL) -> URL {
        repoFolder(model.repository, in: folder)
            .appending(path: "snapshots", directoryHint: .isDirectory)
            .appending(path: model.revision, directoryHint: .isDirectory)
    }

    private static func markerURL(of model: LocalModel, in folder: URL) -> URL {
        repoFolder(model.repository, in: folder).appending(path: markerName)
    }

    /// Whether the snapshot holds a configuration and weights.
    private static func hasFiles(_ snapshot: URL) -> Bool {
        let manager = FileManager.default
        guard manager.fileExists(atPath: snapshot.appending(path: "config.json").path),
              let names = try? manager.contentsOfDirectory(atPath: snapshot.path)
        else { return false }
        return names.contains { $0.hasSuffix(".safetensors") }
    }

    static func installedSnapshot(of model: LocalModel, in folder: URL) -> URL? {
        guard let data = try? Data(contentsOf: markerURL(of: model, in: folder)),
              String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == model.revision
        else { return nil }
        let snapshot = snapshot(of: model, in: folder)
        return hasFiles(snapshot) ? snapshot : nil
    }

    static func isInstalled(_ model: LocalModel, in folder: URL) -> Bool {
        installedSnapshot(of: model, in: folder) != nil
    }

    /// Bytes in `blobs`, partial files included.
    static func bytes(ofRepository repository: String, in folder: URL) -> Int64 {
        let blobs = repoFolder(repository, in: folder).appending(path: "blobs", directoryHint: .isDirectory)
        guard let files = FileManager.default.enumerator(
            at: blobs, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }

    static func status(of model: LocalModel, in folder: URL) -> Status {
        let bytes = bytes(ofRepository: model.repository, in: folder)
        if isInstalled(model, in: folder) { return .installed(bytes: bytes) }
        if FileManager.default.fileExists(atPath: repoFolder(model.repository, in: folder).path) {
            return .partial(bytes: bytes)
        }
        return .absent
    }

    /// Writes the marker, once the files a model is made of are all there.
    static func markInstalled(_ model: LocalModel, in folder: URL) throws {
        guard hasFiles(snapshot(of: model, in: folder)) else { throw ModelFolderError.incomplete }
        try Data(model.revision.utf8).write(to: markerURL(of: model, in: folder), options: .atomic)
    }

    static func remove(repository: String, in folder: URL) throws {
        let url = repoFolder(repository, in: folder)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// The size of Gemma 3 from 1.x, or `nil` when it is not there.
    static func legacyBytes(in folder: URL) -> Int64? {
        guard FileManager.default.fileExists(atPath: repoFolder(LocalModel.legacyRepository, in: folder).path)
        else { return nil }
        return bytes(ofRepository: LocalModel.legacyRepository, in: folder)
    }

    /// Free on the volume the folder is (or will be) on.
    static func freeBytes(at folder: URL) -> Int64 {
        var url = folder
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" {
            url = url.deletingLastPathComponent()
        }
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }
}
