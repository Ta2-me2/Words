import Combine
import Foundation
import WortfallCore
import WortfallKit

/// Everything the app keeps for WordFall: one progress model per language, and
/// the deck each language last played.
///
/// A single owner rather than one per screen, for two reasons the game's own
/// documentation insists on. A progress model must be loaded once and kept, or
/// two copies would race each other to the same file. And before a language's
/// file is deleted, its queued writes have to be allowed to land — otherwise a
/// save that was already on its way would put the file straight back.
@MainActor
final class WortfallHost {

    static let shared = WortfallHost()

    /// The folder under `Games/`.
    ///
    /// Still the game's old name. The rename to WordFall was a change of
    /// display name only — the developer kept the modules and the progress
    /// format as they were — and this folder already holds learners' progress.
    /// Renaming it would mean moving that progress for the sake of a name
    /// nobody sees.
    static let storageName = "Wortfall" // not UI: a folder name on disk

    private var models: [UUID: WortfallProgress] = [:]

    /// Languages whose progress has been thrown away. Nothing is written for
    /// them again, whatever a screen that is still closing asks for.
    private var discarded: Set<UUID> = []

    /// The collection each language was last playing, so reopening the game
    /// opens it where the learner left it.
    var selectedDeck: [UUID: String] = [:]

    /// How much each language had answered, and the watch on its answers:
    /// the game keeps no days, so the app writes the difference down to today.
    private var answered: [UUID: (seconds: Double, count: Int)] = [:]
    private var watches: [UUID: AnyCancellable] = [:]

    private init() {}

    /// The language's progress, read from disk the first time it is asked for.
    ///
    /// A file the game cannot read is reported, not replaced: the game refuses
    /// to overwrite progress it does not understand, and so does the app.
    func progress(for profileID: UUID) async throws -> WortfallProgress {
        if let model = models[profileID] { return model }

        let storage = JSONProgressStorage(url: GameStorage.progressURL(game: Self.storageName, profileID: profileID))
        let model = try await WortfallProgress.open(storage: storage)

        // Another screen may have asked while this one was reading.
        if let existing = models[profileID] { return existing }
        models[profileID] = model
        discarded.remove(profileID)
        await StudyTimeStore.shared.load()
        watch(model, profileID: profileID)
        return model
    }

    private func watch(_ model: WortfallProgress, profileID: UUID) {
        guard watches[profileID] == nil else { return }
        answered[profileID] = Self.answers(model.snapshot)
        watches[profileID] = model.$snapshot.dropFirst().sink { [weak self] snapshot in
            guard let self else { return }
            let now = Self.answers(snapshot)
            let before = answered[profileID] ?? now
            answered[profileID] = now
            // A question left on screen is not study, as on a card.
            let most = Double(max(0, now.count - before.count)) * StudyTally.longestCard
            StudyTimeStore.shared.addWordFall(min(most, now.seconds - before.seconds), profileID: profileID)
        }
    }

    private static func answers(_ snapshot: ProgressSnapshot) -> (seconds: Double, count: Int) {
        snapshot.words.values.reduce(into: (seconds: 0, count: 0)) { total, word in
            for direction in word.directions.values {
                total.seconds += direction.responseSeconds
                total.count += direction.attempts
            }
        }
    }

    /// Writes whatever the game has not written yet. Failures are left on the
    /// model, where the game's own menu shows them and offers a retry.
    func flush(_ profileID: UUID) async {
        guard !discarded.contains(profileID), let model = models[profileID] else { return }
        try? await model.flush()
    }

    /// Every language at once: the app is quitting. Returns why a write
    /// failed, one line per language; empty when everything is on disk.
    func flushAll() async -> [String] {
        var problems: [String] = []
        for (id, model) in models where !discarded.contains(id) {
            do {
                try await model.flush()
            } catch {
                problems.append(error.localizedDescription)
            }
        }
        return problems
    }

    /// Throws a language's progress away, because the language is gone.
    func discard(_ profileID: UUID) async {
        discarded.insert(profileID)
        selectedDeck[profileID] = nil
        watches[profileID] = nil
        answered[profileID] = nil

        // Let anything already queued land first; then the file can go without
        // a late write bringing it back.
        if let model = models.removeValue(forKey: profileID) {
            try? await model.flush()
        }
        StudyTimeStore.shared.forget(profileID: profileID)
        GameStorage.removeProgress(game: Self.storageName, profileID: profileID)
    }

}
