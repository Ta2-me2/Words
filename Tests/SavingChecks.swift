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
    var problem: WriteProblem?
    if case .failed(let found) = store.saveState { problem = found }
    check("a disk that refuses puts the store in the failed state", problem != nil)
    check("with the system's reason kept, for the bar's tooltip", problem?.detail.contains("The disk said no.") == true)
    check("and words of the app's own to show", problem?.advice.isEmpty == false)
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

func checkFilesGoAfterTheLibrary() async {
    section("A word's files are deleted only after the library without it is written")

    let disk = StubPersistence()
    let store = LibraryStore(persistence: disk)
    await store.load()
    let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "en")
    let word = store.addEntry(profileID: profile.id, term: "Haus", meaning: "house")!
    let other = store.addEntry(profileID: profile.id, term: "Baum", meaning: "tree")!
    await disk.put("Media/haus.m4a")
    await disk.put("Media/baum.m4a")
    store.update { library in
        for (id, file) in [(word.id, "Media/haus.m4a"), (other.id, "Media/baum.m4a")] {
            let index = library.entries.firstIndex { $0.id == id }!
            library.entries[index].audio = AudioClip(file: file, source: .imported, seconds: nil)
        }
    }
    await store.saveNow()

    await disk.slowSaving(.milliseconds(400))
    store.deleteEntries(ids: [word.id])
    try? await Task.sleep(for: .milliseconds(100))
    check("right after the delete the file is still there", await disk.files.contains("Media/haus.m4a"))
    let saving = Task { await store.saveNow() }
    try? await Task.sleep(for: .milliseconds(100))
    check("and while the library is being written", await disk.files.contains("Media/haus.m4a"))
    await saving.value
    check("once it is written the file goes", !(await disk.files.contains("Media/haus.m4a")))
    let events = await disk.events
    check("after the save, not before it",
          events.lastIndex(of: "save")! < events.firstIndex(of: "remove Media/haus.m4a")!)
    check("another word's file is left alone", await disk.files.contains("Media/baum.m4a"))

    await disk.slowSaving(.zero)
    await disk.failSaving(StubPersistence.Refused())
    store.deleteEntries(ids: [other.id])
    await store.saveNow()
    check("when the write fails the file stays", await disk.files.contains("Media/baum.m4a"))
    await disk.failSaving(nil)
    await store.saveNow()
    check("and goes with the write that works", !(await disk.files.contains("Media/baum.m4a")))
}

extension StubPersistence {
    func setLibrary(_ library: Library) { self.library = library }
}
