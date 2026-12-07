import Foundation
import Observation

/// What the dictation game remembers, and the only thing that writes it.
///
/// One file per language, beside the library, like every other game's. The
/// schedule inside it is moved by the app's own FSRS — the same arithmetic the
/// cards get — but it is the game's schedule and nothing else: however well a
/// phrase is typed here, no card's due date moves. A game is practice.
@Observable
@MainActor
final class DictationStore {

    nonisolated static let gameName = "dictation"

    private(set) var progress = DictationProgress()
    private(set) var isLoaded = false
    private(set) var failure: String?
    /// Why the last write failed, until one works. Progress that is not on disk
    /// is progress the learner is about to lose.
    private(set) var writeFailure: WriteProblem?

    private var profileID: UUID?
    private var pendingSave: Task<Void, Never>?
    private var writing: Task<Void, Never>?
    private var isDirty = false
    private let scheduler: any ReviewScheduler
    private let root: URL

    init(scheduler: any ReviewScheduler = FSRSScheduler(), root: URL = LibraryLocation.folder) {
        self.scheduler = scheduler
        self.root = root
    }

    // MARK: - Every open store

    private struct Weak { weak var store: DictationStore? }
    private static var open: [Weak] = []

    /// Writes every open store's waiting progress: the app is quitting, and a
    /// game screen is not told that. Returns why a write failed, one line per
    /// store; empty when everything is on disk.
    static func flushAll() async -> [String] {
        open.removeAll { $0.store == nil }
        var problems: [String] = []
        for store in open.compactMap(\.store) where await !store.flush() {
            problems.append(store.writeFailure.map { String(localized: "Dictation progress could not be saved. \($0.advice)") }
                ?? String(localized: "Dictation progress could not be saved."))
        }
        return problems
    }

    // MARK: - The file

    func load(for profileID: UUID) async {
        guard self.profileID != profileID else { return }
        await flush()
        self.profileID = profileID
        if !Self.open.contains(where: { $0.store === self }) { Self.open.append(Weak(store: self)) }
        isLoaded = false
        failure = nil

        let url = Self.url(for: profileID, root: root)
        let loaded: Result<DictationProgress, Error> = await Task.detached(priority: .userInitiated) {
            // No file is a language that has not played yet. A file that is
            // there and cannot be read is somebody's progress, out of reach
            // for now: it must not turn into an empty one that the next
            // change writes over it.
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
                return .success(DictationProgress())
            }
            do {
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                return .success(try decoder.decode(DictationProgress.self, from: data))
            } catch {
                return .failure(error)
            }
        }.value

        switch loaded {
        case .success(let progress):
            self.progress = progress
            isLoaded = true
        case .failure(let error):
            // Kept exactly as it is. Progress that cannot be read is not
            // progress to overwrite with an empty file.
            failure = error.localizedDescription
            isLoaded = false
        }
    }

    /// The days of a language's progress, read and nothing else: for a screen
    /// that only counts them. Nothing for a file that cannot be read.
    nonisolated static func peekDays(for profileID: UUID, root: URL = LibraryLocation.folder) async -> [String: DictationDay] {
        let url = GameStorage.progressURL(game: gameName, profileID: profileID, root: root)
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { return [:] }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode(DictationProgress.self, from: data))?.days ?? [:]
        }.value
    }

    private func scheduleSave() {
        guard isLoaded, profileID != nil else { return }
        isDirty = true
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self.writeNow()
        }
    }

    /// Writes anything still waiting, and returns whether the file is current.
    /// Called when the game is left and when the app quits.
    @discardableResult
    func flush() async -> Bool {
        pendingSave?.cancel()
        pendingSave = nil
        await writeNow()
        return writeFailure == nil
    }

    /// Writes one after another: a write asked for while another is under way
    /// waits for it, then writes the progress as it is by then, so an older
    /// state can never land on top of a newer one.
    private func writeNow() async {
        guard isLoaded, let profileID, isDirty || writeFailure != nil else { return }
        let url = Self.url(for: profileID, root: root)
        let previous = writing
        let task = Task { [root] in
            await previous?.value
            self.isDirty = false
            let outcome = await Self.write(self.progress, to: url, root: root)
            if let outcome {
                self.isDirty = true
                self.writeFailure = outcome
            } else {
                self.writeFailure = nil
            }
        }
        writing = task
        await task.value
    }

    /// The reason the write failed, or nil when it worked.
    private static func write(_ progress: DictationProgress, to url: URL, root: URL) async -> WriteProblem? {
        await Task.detached(priority: .utility) { () -> WriteProblem? in
            let folder = GameStorage.folder(game: gameName, root: root)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                encoder.dateEncodingStrategy = .iso8601
                try encoder.encode(progress).write(to: url, options: .atomic)
                return nil
            } catch {
                return WriteProblem(error, folder: folder)
            }
        }.value
    }

    private static func url(for profileID: UUID, root: URL) -> URL {
        GameStorage.progressURL(game: gameName, profileID: profileID, root: root)
    }

    // MARK: - Settings and sentences

    func update(_ change: (inout DictationSettings) -> Void) {
        change(&progress.settings)
        scheduleSave()
    }

    /// Adds sentences, leaving out the ones already there word for word.
    @discardableResult
    func add(_ sentences: [DictationSentence]) -> Int {
        addSentences(sentences).count
    }

    /// The same, saying which were added, so that they can be taken back.
    @discardableResult
    func addSentences(_ sentences: [DictationSentence]) -> [UUID] {
        var here = Set(progress.sentences.map { Self.key($0.text) })
        var added: [UUID] = []
        for sentence in sentences {
            let text = sentence.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, here.insert(Self.key(text)).inserted else { continue }
            let kept = DictationSentence(
                text: text,
                meaning: sentence.meaning.trimmingCharacters(in: .whitespacesAndNewlines),
                aiWritten: sentence.aiWritten
            )
            progress.sentences.append(kept)
            added.append(kept.id)
        }
        if !added.isEmpty { scheduleSave() }
        return added
    }

    func remove(sentences ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        progress.sentences.removeAll { ids.contains($0.id) }
        for id in ids { progress.records[DictationItem.key(.written, id)] = nil }
        scheduleSave()
    }

    private static func key(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace }
    }

    // MARK: - Answering

    /// Writes down one answer: what it did to the phrase's schedule, and what
    /// it added to the day.
    func record(
        _ item: DictationItem,
        result: DictationResult,
        grade: ReviewGrade,
        seconds: Double,
        countsTowardsTheDay: Bool,
        retention: Double,
        at now: Date = .now
    ) {
        var record = progress.records[item.key] ?? DictationRecord()
        let wasNew = record.attempts == 0

        record.scheduling = scheduler.nextState(for: record.scheduling, grade: grade, at: now, retention: retention)
        record.attempts += 1
        if result.isPerfect { record.perfect += 1 }
        record.wordsWanted += result.words.count
        record.wordsRight += result.words.count { !$0.isFaulty }
        record.lastSeenAt = now
        progress.records[item.key] = record

        if countsTowardsTheDay {
            let key = DictationProgress.day(now)
            var day = progress.days[key] ?? DictationDay()
            day.exercises += 1
            if wasNew { day.newDone += 1 } else { day.reviewsDone += 1 }
            day.wordsWanted += result.words.count
            day.wordsRight += result.words.count { !$0.isFaulty }
            day.seconds += seconds
            progress.days[key] = day
        } else {
            progress.days[DictationProgress.day(now), default: DictationDay()].practiceSeconds += seconds
        }

        scheduleSave()
    }

    /// Forgets a phrase's schedule, leaving the phrase itself alone.
    func forget(_ key: String) {
        progress.records[key] = nil
        scheduleSave()
    }
}
