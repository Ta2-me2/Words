import Foundation

/// A chosen set of words to practise or play with, as Wordy picked it.
nonisolated struct StudySelection: Hashable, Codable, Sendable {
    /// "Difficult words", "Travel", "New words · Travel".
    var title: String
    var entryIDs: [UUID]
}

/// What the Start button under one of Wordy's answers opens (F29, stage 16a).
/// Nothing starts by itself: the model only says what is ready.
nonisolated enum WordyStart: Hashable, Sendable {
    case review(profileID: UUID, deckID: UUID?, title: String, cards: Int)
    case practice(profileID: UUID, selection: StudySelection)
    case game(profileID: UUID, selection: StudySelection)

    var profileID: UUID {
        switch self {
        case .review(let id, _, _, _), .practice(let id, _), .game(let id, _): id
        }
    }

    /// "Start Review · Due today (14)", "Start Practice · Difficult words (12)",
    /// "Play WordFall · Difficult words (12)".
    var buttonTitle: String {
        switch self {
        case .review(_, _, let title, let cards): String(localized: "Start Review · \(title) (\(cards))")
        case .practice(_, let selection): String(localized: "Start Practice · \(selection.title) (\(selection.entryIDs.count))")
        case .game(_, let selection): String(localized: "Play WordFall · \(selection.title) (\(selection.entryIDs.count))")
        }
    }

    /// One line for the chat when the model said nothing.
    var readyLine: String {
        switch self {
        case .review(_, _, let title, let cards):
            String(localized: "Ready: today's review of \(title.lowercased()) — \(cards) cards.")
        case .practice(_, let selection):
            String(localized: "Ready: practice with \(Self.shownWords(selection)) — it changes no review dates.")
        case .game(_, let selection):
            String(localized: "Ready: WordFall with \(Self.shownWords(selection)).")
        }
    }

    /// `readyLine` in English, for the model (DECISIONS 177).
    var promptLine: String {
        switch self {
        case .review(_, _, let title, let cards):
            "Ready: today's review of \(title.lowercased()) — \(cards) card\(cards == 1 ? "" : "s")." // not UI: English for the model
        case .practice(_, let selection):
            "Ready: practice with \(Self.words(selection)) — it changes no review dates." // not UI: English for the model
        case .game(_, let selection):
            "Ready: WordFall with \(Self.words(selection))." // not UI: English for the model
        }
    }

    /// What the tool returns to the model.
    var toolReply: String {
        promptLine + " The learner starts it with the Start button under your answer; nothing has started yet. Tell them in one short sentence." // not UI: English for the model
    }

    private static func words(_ selection: StudySelection) -> String {
        let n = selection.entryIDs.count
        return "\(n) \(selection.title.lowercased())" + (selection.title.lowercased().contains("word") ? "" : " word\(n == 1 ? "" : "s")") // not UI: English for the model
    }

    private static func shownWords(_ selection: StudySelection) -> String {
        let n = selection.entryIDs.count
        let title = selection.title.lowercased()
        return title.contains("word") ? "\(n) \(title)" : String(localized: "\(n) \(title) words")
    }

    /// Reads a launch into what the app can open, or says why it cannot.
    /// Writes nothing.
    static func make(
        from launch: WordyLaunch,
        profileID: UUID,
        in library: Library,
        asOf date: Date,
        calendar: Calendar = .current
    ) -> Result<WordyStart, WordyRefusal> {
        guard let profile = library.profile(id: profileID) else { return .failure(.unknownLanguage) }
        let selection = StudySelection(title: launch.title, entryIDs: launch.entryIDs)
        switch launch.kind {
        case .review:
            // A review follows the schedule, and the difficult words are not a
            // part of it: they can only be practised.
            if launch.filter == .difficult { return .success(.practice(profileID: profileID, selection: selection)) }
            let queue = library.queue(for: profileID, deckID: launch.deckID, asOf: date, calendar: calendar)
            guard !queue.isEmpty else { return .failure(.nothingDue) }
            return .success(.review(profileID: profileID, deckID: launch.deckID, title: launch.title, cards: queue.count))
        case .practice:
            return .success(.practice(profileID: profileID, selection: selection))
        case .game:
            guard GameVocabulary.chosen(selection, profile: profile, in: library) != nil else {
                return .failure(.tooFewForGame(GameVocabulary.minimumWords))
            }
            return .success(.game(profileID: profileID, selection: selection))
        }
    }
}
