import Foundation

/// A disk that can be told to fail, to be slow, and to say what was done to it
/// and in what order.
actor StubPersistence: LibraryPersistence {
    struct Refused: LocalizedError {
        var errorDescription: String? { "The disk said no." }
    }

    var loadError: Error?
    var saveError: Error?
    var saveDelay: Duration = .zero
    var library = Library()

    /// Every call that changed something, in order: "save", "remove <path>".
    private(set) var events: [String] = []
    private(set) var saves: [Library] = []
    private(set) var files: Set<String> = []

    func failLoading(_ error: Error?) { loadError = error }
    func failSaving(_ error: Error?) { saveError = error }
    func slowSaving(_ delay: Duration) { saveDelay = delay }
    func put(_ path: String) { files.insert(path) }

    func load() async throws -> Library {
        if let loadError { throw loadError }
        return library
    }

    func save(_ library: Library) async throws {
        if saveDelay > .zero { try? await Task.sleep(for: saveDelay) }
        if let saveError { throw saveError }
        saves.append(library)
        events.append("save")
    }

    nonisolated func mediaURL(for relativePath: String) -> URL {
        URL(fileURLWithPath: "/nonexistent").appending(path: relativePath)
    }
    func importMedia(from source: URL, as name: String) async throws -> String {
        files.insert("Media/\(name)")
        return "Media/\(name)"
    }
    func writeMedia(_ data: Data, as name: String) async throws -> String {
        files.insert("Media/\(name)")
        return "Media/\(name)"
    }
    func readMedia(at relativePath: String) async -> Data? { files.contains(relativePath) ? Data() : nil }
    func removeMedia(at relativePath: String) async {
        files.remove(relativePath)
        events.append("remove \(relativePath)")
    }
}

func checkSaving() async {
    section("A library that could not be read is never written over")

    let disk = StubPersistence()
    await disk.failLoading(LibraryError.unreadable("busy"))
    let store = LibraryStore(persistence: disk)
    await store.load()
    check("the read fails", { if case .failed = store.loadState { true } else { false } }())

    await store.saveNow()
    check("saving by hand writes nothing", await disk.saves.isEmpty)

    store.update { $0.upsert(LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")) }
    try? await Task.sleep(for: .milliseconds(1_300))
    check("nor does the autosave", await disk.saves.isEmpty)
    check("and no save is shown as waiting", store.saveState == .saved)

    await disk.failLoading(nil)
    await disk.setLibrary(Library())
    await store.load()
    check("a read that works opens the library", store.loadState == .ready)
    store.update { $0.upsert(LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")) }
    await store.saveNow()
    check("and saving works again", await disk.saves.count == 1)
}

func checkSaveFailure() async {
    section("A save that fails is seen, and tried again")

    let disk = StubPersistence()
    let store = LibraryStore(persistence: disk)
    await store.load()
    store.update { $0.upsert(LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")) }
    await store.saveNow()
    check("a working disk leaves the library saved", store.saveState == .saved)
    check("and says when", store.lastSavedAt != nil)

    await disk.failSaving(StubPersistence.Refused())
    store.update { $0.upsert(LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")) }
    await store.saveNow()
    var message = ""
    if case .failed(let text) = store.saveState { message = text }
    check("a disk that refuses puts the store in the failed state", !message.isEmpty)
    check("with the reason, for the bar to show", message.contains("The disk said no."))
    check("nothing new reached the disk", await disk.saves.count == 1)

    let leftWithoutSaving = await store.saveForQuit()
    check("quitting is told that the work is not on disk", !leftWithoutSaving)

    await disk.failSaving(nil)
    store.update { $0.upsert(LanguageProfile(name: "Spanish", learningCode: "es", nativeCode: "en")) }
    await store.saveNow()
    check("the next change tries again, and the failure goes", store.saveState == .saved)
    check("with everything that was waiting", await disk.saves.last?.profiles.count == 3)

    await disk.failSaving(StubPersistence.Refused())
    store.update { $0.upsert(LanguageProfile(name: "Italian", learningCode: "it", nativeCode: "en")) }
    _ = await store.saveForQuit()
    await disk.failSaving(nil)
    check("a second try at quitting, once the disk is back, succeeds", await store.saveForQuit())
    check("and writes what the first could not", await disk.saves.last?.profiles.count == 4)
}

extension StubPersistence {
    func setLibrary(_ library: Library) { self.library = library }
}
