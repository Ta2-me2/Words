import Foundation

/// A write that failed is told in the learner's terms (stage 25i7, Д-013): the
/// kind is read from the error's code, or from the error under it.
func checkWriteProblems() async {
    section("A failed write says what happened, not the system's words")

    func cocoa(_ code: Int, under: NSError? = nil) -> NSError {
        NSError(domain: NSCocoaErrorDomain, code: code, userInfo: under.map { [NSUnderlyingErrorKey: $0] } ?? [:])
    }
    func posix(_ code: Int32) -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }

    check("no permission (Cocoa)", WriteProblem.kind(of: cocoa(NSFileWriteNoPermissionError)) == .noPermission)
    check("no permission (POSIX)", WriteProblem.kind(of: posix(EACCES)) == .noPermission)
    check("read-only disk", WriteProblem.kind(of: cocoa(NSFileWriteVolumeReadOnlyError)) == .readOnly)
    check("read-only, from POSIX", WriteProblem.kind(of: posix(EROFS)) == .readOnly)
    check("full disk", WriteProblem.kind(of: cocoa(NSFileWriteOutOfSpaceError)) == .diskFull)
    check("full disk, from POSIX", WriteProblem.kind(of: posix(ENOSPC)) == .diskFull)
    check("a folder that is gone", WriteProblem.kind(of: posix(ENOENT)) == .folderMissing)
    check("a general error with the reason under it",
          WriteProblem.kind(of: cocoa(NSFileWriteUnknownError, under: posix(ENOSPC))) == .diskFull)
    check("anything else is other", WriteProblem.kind(of: posix(EIO)) == .other)

    let gone = FileManager.default.temporaryDirectory.appending(path: "words-gone-\(UUID().uuidString)/Words")
    let vague = WriteProblem(posix(EIO), folder: gone)
    check("a vague error about a folder no longer there is the folder gone", vague.kind == .folderMissing)
    check("Show in Finder goes to the nearest folder still there",
          vague.nearestExistingFolder?.standardizedFileURL.path == FileManager.default.temporaryDirectory.standardizedFileURL.path)
    check("the system's words are kept", !vague.detail.isEmpty)
    check("the app's own words do not name a temporary file", !vague.advice.contains(".tmp"))

    let wrapped = WriteProblem(LibraryError.unwritable(WriteProblem(kind: .diskFull, folder: gone, detail: "x")), folder: nil)
    check("a library error passes its problem through", wrapped.kind == .diskFull && wrapped.folder == gone)

    // The real thing: a library folder that cannot be written to.
    let fileManager = FileManager.default
    let folder = fileManager.temporaryDirectory.appending(path: "words-readonly-\(UUID().uuidString)")
    try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
        try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try? fileManager.removeItem(at: folder)
    }
    let disk = FileLibraryPersistence(fileURL: folder.appending(path: "Library.json"))
    let store = LibraryStore(persistence: disk)
    await store.load()
    try? fileManager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    store.update { $0.upsert(LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")) }
    await store.saveNow()
    var problem: WriteProblem?
    if case .failed(let found) = store.saveState { problem = found }
    check("a library folder without permission is told as such", problem?.kind == .noPermission)
    check("with the folder, for Show in Finder",
          problem?.folder?.standardizedFileURL.path == folder.standardizedFileURL.path)
}
