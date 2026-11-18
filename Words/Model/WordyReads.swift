import Foundation

// What Wordy may look up or start (F29, stage 15b). Nothing here writes to the
// library: a call is read into a request, the request is answered from the
// library as it is, and the answer is a list of words or a piece of text.

/// A field that can be missing, and so asked for.
nonisolated enum WordyFillField: String, Codable, CaseIterable, Hashable, Sendable {
    case example, transcription, gender
}

/// The words that lack a field, in the order they should be filled in.
nonisolated struct WordyFillRequest: Hashable, Sendable {
    var field: WordyFillField
    var entryIDs: [UUID]
    var deckID: UUID?
}

nonisolated enum WordySessionKind: String, Codable, CaseIterable, Hashable, Sendable {
    case review, practice, game
}

nonisolated enum WordySessionFilter: String, Codable, CaseIterable, Hashable, Sendable {
    case due, difficult, new, deck
}

/// A sitting, a practice or a game over a chosen set of words. The app starts
/// it; this only says with what.
nonisolated struct WordyLaunch: Hashable, Sendable {
    var kind: WordySessionKind
    var filter: WordySessionFilter
    /// "Difficult words", "Due today", the name of the deck.
    var title: String
    var entryIDs: [UUID]
    var deckID: UUID?
}

nonisolated enum WordyStatisticsQuestion: String, Codable, CaseIterable, Hashable, Sendable {
    case mostForgotten, studyTime, progress, dueToday
}

nonisolated extension WordyTools {

    /// The most words a request for missing fields returns.
    static let maximumFillWords = 100

    /// The most words a session of difficult words holds.
    static let maximumDifficultWords = 20

    // MARK: - Reading a call

    private static func prelude(_ call: WordyToolCall, expecting name: String) -> WordyRefusal? {
        let given = call.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard given == name else { return .unknownTool(call.name) }
        return forbiddenArgument(in: call)
    }

    private static func text(_ call: WordyToolCall, _ key: String) -> String? {
        let value = call.arguments[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    /// The deck a call names, `nil` for none, or why there is no such deck.
    private static func deck(
        named name: String?,
        profileID: UUID,
        in library: Library
    ) -> Result<Deck?, WordyRefusal> {
        guard let name, !meansNoDeck(name, in: library, profileID: profileID) else { return .success(nil) }
        guard let deck = library.decks(in: profileID).first(where: { Sameness.isSameDeck($0.name, name) }) else {
            return .failure(.unknownDeck(name))
        }
        return .success(deck)
    }

    // MARK: - fill_missing

    static func fillRequest(
        from call: WordyToolCall,
        profileID: UUID,
        in library: Library
    ) -> Result<WordyFillRequest, WordyRefusal> {
        if let refusal = prelude(call, expecting: fillMissing) { return .failure(refusal) }
        guard let profile = library.profile(id: profileID) else { return .failure(.unknownLanguage) }

        let rawField = text(call, "field") ?? ""
        guard let field = WordyFillField(rawValue: rawField.lowercased()) ?? WordyFillField.allCases.first(where: { $0.rawValue.lowercased() == rawField.lowercased() }) else {
            return .failure(.invalidValue(field: "field", value: rawField))
        }
        if field == .gender, LanguageGenders.rule(for: profile.learningCode) == nil {
            return .failure(.invalidValue(field: "field", value: rawField))
        }

        let deck: Deck?
        switch Self.deck(named: text(call, "deck"), profileID: profileID, in: library) {
        case .success(let found): deck = found
        case .failure(let refusal): return .failure(refusal)
        }

        let words: [Entry]
        switch field {
        case .example:
            words = library.entriesWithoutExamples(in: profileID, deckID: deck?.id)
        case .transcription:
            words = library.entries(in: profileID, deckID: deck?.id).filter {
                $0.kind != .phrase && $0.transcription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        case .gender:
            words = library.entries(in: profileID, deckID: deck?.id).filter {
                $0.kind != .phrase && $0.gender == nil
            }
        }
        guard !words.isEmpty else { return .failure(.nothingToDo) }
        return .success(WordyFillRequest(
            field: field,
            entryIDs: words.prefix(maximumFillWords).map(\.id),
            deckID: deck?.id
        ))
    }

    // MARK: - start_session

    static func launch(
        from call: WordyToolCall,
        profileID: UUID,
        in library: Library,
        asOf date: Date = .now,
        calendar: Calendar = .current
    ) -> Result<WordyLaunch, WordyRefusal> {
        if let refusal = prelude(call, expecting: startSession) { return .failure(refusal) }
        guard library.profile(id: profileID) != nil else { return .failure(.unknownLanguage) }

        let rawKind = text(call, "kind") ?? ""
        guard let kind = WordySessionKind(rawValue: rawKind.lowercased()) else {
            return .failure(.invalidValue(field: "kind", value: rawKind))
        }
        let rawFilter = text(call, "filter") ?? ""
        guard let filter = WordySessionFilter(rawValue: rawFilter.lowercased()) else {
            return .failure(.invalidValue(field: "filter", value: rawFilter))
        }

        let deckName = text(call, "deck")
        if filter == .deck, deckName.map({ meansNoDeck($0, in: library, profileID: profileID) }) ?? true {
            return .failure(.invalidValue(field: "deck", value: deckName ?? ""))
        }
        let deck: Deck?
        switch Self.deck(named: deckName, profileID: profileID, in: library) {
        case .success(let found): deck = found
        case .failure(let refusal): return .failure(refusal)
        }

        let scoped = library.entries(in: profileID, deckID: deck?.id)
        var ids: [UUID] = []
        var title: String
        switch filter {
        case .due:
            title = "Due today"
            for card in library.queue(for: profileID, deckID: deck?.id, asOf: date, calendar: calendar)
            where !ids.contains(card.entryID) {
                ids.append(card.entryID)
            }
        case .difficult:
            title = "Difficult words"
            ids = Insights.difficult(entries: scoped, profileID: profileID, limit: maximumDifficultWords).map(\.entry.id)
        case .new:
            title = "New words"
            ids = scoped.filter { $0.cards.contains { $0.scheduling.stage == .new } }.map(\.id)
        case .deck:
            title = deck?.displayName ?? ""
            ids = scoped.map(\.id)
        }
        if filter != .deck, let deck { title += " · \(deck.displayName)" }

        guard !ids.isEmpty else { return .failure(.nothingToPractise) }
        if kind == .game, ids.count < GameVocabulary.minimumWords {
            return .failure(.tooFewForGame(GameVocabulary.minimumWords))
        }
        return .success(WordyLaunch(kind: kind, filter: filter, title: title, entryIDs: ids, deckID: deck?.id))
    }

    // MARK: - get_statistics

    static func statisticsQuestion(from call: WordyToolCall) -> Result<WordyStatisticsQuestion, WordyRefusal> {
        if let refusal = prelude(call, expecting: getStatistics) { return .failure(refusal) }
        let raw = text(call, "question") ?? ""
        guard let question = WordyStatisticsQuestion.allCases.first(where: { $0.rawValue.lowercased() == raw.lowercased() }) else {
            return .failure(.invalidValue(field: "question", value: raw))
        }
        return .success(question)
    }
}

/// The answers to a question about the learner's own history, as plain
/// sentences for the model to put in its own words. Worked out from the
/// library when asked; nothing is kept.
nonisolated enum WordyStatistics {

    /// The most words "forgotten most" names.
    static let forgottenLimit = 10

    static func answer(
        _ question: WordyStatisticsQuestion,
        library: Library,
        profile: LanguageProfile,
        asOf now: Date,
        calendar: Calendar = .current
    ) -> String {
        switch question {
        case .mostForgotten: mostForgotten(library, profile, now, calendar)
        case .studyTime: studyTime(library, profile, now, calendar)
        case .progress: progress(library, profile, now, calendar)
        case .dueToday: dueToday(library, profile, now, calendar)
        }
    }

    private static func mostForgotten(_ library: Library, _ profile: LanguageProfile, _ now: Date, _ calendar: Calendar) -> String {
        let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        var forgotten: [UUID: Int] = [:]
        for review in library.reviews
        where review.profileID == profile.id && !review.isPractice && review.grade == .again
            && review.reviewedAt > monthAgo && review.reviewedAt <= now {
            forgotten[review.entryID, default: 0] += 1
        }
        let words = forgotten
            .compactMap { id, count -> (Entry, Int)? in library.entry(id: id).map { ($0, count) } }
            .sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.term.localizedStandardCompare($1.0.term) == .orderedAscending
            }
            .prefix(forgottenLimit)
        guard !words.isEmpty else { return "The learner has not forgotten any word in the last 30 days." }
        let list = words.map { "\($0.0.displayTerm(in: profile)) (\($0.1) time\($0.1 == 1 ? "" : "s"))" }
        return "Words forgotten most in the last 30 days: " + list.joined(separator: ", ") + "."
    }

    private static func studyTime(_ library: Library, _ profile: LanguageProfile, _ now: Date, _ calendar: Calendar) -> String {
        let trends = LearnerTrends.make(library: library, profile: profile, asOf: now, calendar: calendar)
        guard trends.daysLastWeek > 0 else { return "The learner has not studied in the last 7 days." }
        return "In the last 7 days the learner studied about \(trends.minutesLastWeek) minute\(trends.minutesLastWeek == 1 ? "" : "s") on \(trends.daysLastWeek) day\(trends.daysLastWeek == 1 ? "" : "s")."
    }

    private static func progress(_ library: Library, _ profile: LanguageProfile, _ now: Date, _ calendar: Calendar) -> String {
        let summary = Insights.summary(entries: library.entries, reviews: library.reviews, profileID: profile.id, asOf: now, calendar: calendar)
        var text = "\(summary.words) word\(summary.words == 1 ? "" : "s") in \(profile.displayName): \(summary.newWords) new, \(summary.learning) being learned, \(summary.known) known, \(summary.mature) well known."
        if let accuracy = summary.accuracy {
            text += " \(summary.reviews) answer\(summary.reviews == 1 ? "" : "s") in all, \(Int((accuracy * 100).rounded()))% not forgotten; \(summary.reviewsToday) today."
        } else {
            text += " No answers yet."
        }
        return text
    }

    private static func dueToday(_ library: Library, _ profile: LanguageProfile, _ now: Date, _ calendar: Calendar) -> String {
        let counts = library.counts(for: profile.id, asOf: now, calendar: calendar)
        guard !counts.isEmpty else { return "Nothing is waiting today: no reviews and no new words." }
        return "Waiting today: \(counts.due) review\(counts.due == 1 ? "" : "s") and \(counts.new) new word\(counts.new == 1 ? "" : "s")."
    }
}
