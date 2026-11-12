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

    static let introducedPrefix = "start.introduced."

    /// Whether the learner has answered the introduction for this library.
    func isIntroduced(_ libraryID: UUID) -> Bool {
        defaults.bool(forKey: Self.introducedPrefix + libraryID.uuidString)
    }

    func markIntroduced(_ libraryID: UUID) {
        defaults.set(true, forKey: Self.introducedPrefix + libraryID.uuidString)
    }

    static let answersPrefix = "start.answers."

    /// The level and the goal last given for a language, for the starter deck
    /// to begin from. A profile's id is its own, so no library is named.
    func answers(for profileID: UUID) -> (level: LearnerLevel, goal: String?)? {
        guard let stored = defaults.dictionary(forKey: Self.answersPrefix + profileID.uuidString),
              let level = (stored["level"] as? String).flatMap(LearnerLevel.init(rawValue:)) else { return nil }
        return (level, stored["goal"] as? String)
    }

    func keep(_ answers: IntroductionAnswers, for profileID: UUID) {
        var stored: [String: String] = ["level": answers.level.rawValue]
        stored["goal"] = answers.goalPhrase
        defaults.set(stored, forKey: Self.answersPrefix + profileID.uuidString)
    }

    /// Keeps what is already there, known or not.
    func hide(_ step: StartStep, for libraryID: UUID) {
        let key = Self.key(for: libraryID)
        let stored = defaults.stringArray(forKey: key) ?? []
        guard !stored.contains(step.rawValue) else { return }
        defaults.set(stored + [step.rawValue], forKey: key)
    }
}
