import Foundation

/// Which "Getting Started" cards the learner has hidden, kept per library.
///
/// In the app's preferences rather than in `Library.json`: it is about the
/// app's first steps, not about the words. Keyed by `libraryID`, because the
/// preferences are shared by every data folder (`WORDS_DATA_FOLDER`) and
/// another library has to begin from the beginning.
///
/// Only "hidden" is kept. "Done" is worked out from the library and the Mac
/// every time (`StartFacts`).
struct StartProgress {

    static let keyPrefix = "start.hidden."

    let defaults: UserDefaults

    static var live: StartProgress { StartProgress(defaults: .standard) }

    static func key(for libraryID: UUID) -> String {
        keyPrefix + libraryID.uuidString
    }

    /// Values this version does not know — a card a later version added — are
    /// skipped, not an error.
    func hidden(for libraryID: UUID) -> Set<StartStep> {
        Set((defaults.stringArray(forKey: Self.key(for: libraryID)) ?? []).compactMap(StartStep.init(rawValue:)))
    }

    /// Keeps what is already there, known or not.
    func hide(_ step: StartStep, for libraryID: UUID) {
        let key = Self.key(for: libraryID)
        let stored = defaults.stringArray(forKey: key) ?? []
        guard !stored.contains(step.rawValue) else { return }
        defaults.set(stored + [step.rawValue], forKey: key)
    }
}
