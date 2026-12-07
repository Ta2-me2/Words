import Foundation

/// Why a file could not be written, in the learner's terms.
///
/// The system's own text names the temporary file and the error as the
/// operating system sees them — "permission to save the file
/// 4A79….tmp in the folder run" — which tells a learner neither what happened
/// nor what to do. The kind is read from the error's code, here and in the
/// errors under it, and says both; the system's text is kept for whoever wants
/// it (DECISIONS п. 219).
nonisolated struct WriteProblem: Error, Equatable, Sendable {

    enum Kind: Equatable, Sendable {
        case noPermission
        case readOnly
        case diskFull
        case folderMissing
        case other
    }

    var kind: Kind
    /// The folder being written to, when known: where Show in Finder goes.
    var folder: URL?
    /// The system's own words, as they came.
    var detail: String

    init(kind: Kind, folder: URL?, detail: String) {
        self.kind = kind
        self.folder = folder
        self.detail = detail
    }

    /// Reads the kind from the error itself, then from the errors it wraps:
    /// a Cocoa "couldn't save" often carries the POSIX reason underneath. An
    /// error that says nothing specific, about a folder that is no longer on
    /// disk, is a folder that went away.
    init(_ error: any Error, folder: URL?) {
        if let problem = error as? WriteProblem {
            self = problem
            if self.folder == nil { self.folder = folder }
            return
        }
        if case LibraryError.unwritable(let problem) = error {
            self = problem
            if self.folder == nil { self.folder = folder }
            return
        }
        var kind = Self.kind(of: error)
        if kind == .other, let folder, !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
            kind = .folderMissing
        }
        self.init(kind: kind, folder: folder, detail: error.localizedDescription)
    }

    /// The first specific reason in the chain of errors, or `.other`.
    static func kind(of error: any Error) -> Kind {
        var current: NSError? = error as NSError
        var depth = 0
        while let nsError = current, depth < 8 {
            let kind = kind(domain: nsError.domain, code: nsError.code)
            if kind != .other { return kind }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return .other
    }

    private static func kind(domain: String, code: Int) -> Kind {
        switch domain {
        case NSCocoaErrorDomain:
            switch code {
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: .noPermission
            case NSFileWriteVolumeReadOnlyError: .readOnly
            case NSFileWriteOutOfSpaceError: .diskFull
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: .folderMissing
            default: .other
            }
        case NSPOSIXErrorDomain:
            switch Int32(code) {
            case EACCES, EPERM: .noPermission
            case EROFS: .readOnly
            case ENOSPC, EDQUOT: .diskFull
            case ENOENT, ENOTDIR: .folderMissing
            default: .other
            }
        default:
            .other
        }
    }

    /// What happened and what to do about it, in one or two sentences.
    var advice: String {
        switch kind {
        case .noPermission:
            String(localized: "Words isn’t allowed to write to its folder. Check its permissions in Finder.")
        case .readOnly:
            String(localized: "The disk with Words’ folder is read-only.")
        case .diskFull:
            String(localized: "The disk is full. Free up some space, then try again.")
        case .folderMissing:
            String(localized: "Words’ folder is gone. If it is on a disk that was disconnected, connect it again.")
        case .other:
            String(localized: "Something kept Words from writing to its folder.")
        }
    }

    /// The nearest folder that is still there: the folder itself, or, when it
    /// has gone, the first one above it that has not.
    var nearestExistingFolder: URL? {
        guard var url = folder else { return nil }
        let fileManager = FileManager.default
        while !fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
            let parent = url.deletingLastPathComponent()
            guard parent != url, parent.path(percentEncoded: false) != url.path(percentEncoded: false) else { return nil }
            url = parent
        }
        return url
    }
}

extension WriteProblem: LocalizedError {
    var errorDescription: String? { advice }
}
