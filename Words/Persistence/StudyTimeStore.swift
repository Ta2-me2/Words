import Foundation
import Observation

/// `StudyTime.json`, and the only thing that writes it.
///
/// A file that cannot be read is left exactly as it is, and nothing is written
/// until the app is opened again: time is worth less than the file it would be
/// written over.
@Observable
@MainActor
final class StudyTimeStore {

    static let shared = StudyTimeStore()
    nonisolated static let filename = "StudyTime.json"

    private(set) var log = StudyTimeLog()
    private(set) var isLoaded = false
    /// Grows with every change.
    private(set) var revision = 0
    private(set) var writeFailure: String?

    @ObservationIgnored private let url: URL
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Bool, Never>?

    init(root: URL = LibraryLocation.folder) {
        url = root.appending(path: Self.filename)
    }

    func load() async {
        if let loading { return await loading.value }
        let url = url
        let task = Task {
            let read = await Task.detached(priority: .userInitiated) { () -> StudyTimeLog? in
                guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return StudyTimeLog() }
                guard let data = try? Data(contentsOf: url),
                      let log = try? JSONDecoder().decode(StudyTimeLog.self, from: data),
                      log.formatVersion <= StudyTimeLog.currentVersion
                else { return nil }
                return log
            }.value
            guard let read else { return }
            self.log = read
            self.isLoaded = true
            self.revision += 1
        }
        loading = task
        await task.value
    }

    /// Time in WordFall, as it is played.
    func addWordFall(_ seconds: Double, profileID: UUID, at now: Date = .now) {
        guard isLoaded, seconds > 0 else { return }
        log.addWordFall(seconds, profileID: profileID, day: DictationProgress.day(now))
        save()
    }

    func forget(profileID: UUID) {
        guard isLoaded, log.wordFall[profileID.uuidString] != nil else { return }
        log.forget(profileID: profileID)
        save()
    }

    /// What a browser sent. True once it is on disk — or was there already —
    /// and the file it came in may go.
    func take(_ time: BrowserStudyTime) async -> Bool {
        await load()
        guard isLoaded else { return false }
        if log.take(time) { save() } else if writeFailure != nil { save() }
        return await flush()
    }

    private func save() {
        revision += 1
        let log = log
        let url = url
        let previous = writing
        writing = Task {
            _ = await previous?.value
            let problem = await Task.detached(priority: .utility) { () -> String? in
                do {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try AtomicFile.write(encoder.encode(log), to: url)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            self.writeFailure = problem
            return problem == nil
        }
    }

    /// Whether everything is on disk.
    @discardableResult
    func flush() async -> Bool {
        await writing?.value ?? true
    }
}
