import Foundation

/// A sentence the learner wrote into the game rather than into the library.
///
/// Sentences the companion makes are not kept here: those are written onto the
/// word they were made for, as its example, where they also do their work on
/// the card during an ordinary sitting. These are the ones that belong to
/// nobody — a line from a song, something heard at work — and the game is the
/// only place for them.
nonisolated struct DictationSentence: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var text: String
    var meaning: String
    var createdAt: Date
    /// Written by Wordy (F30). Optional in the file.
    var aiWritten = false

    init(id: UUID = UUID(), text: String, meaning: String = "", createdAt: Date = .now, aiWritten: Bool = false) {
        self.id = id
        self.text = text
        self.meaning = meaning
        self.createdAt = createdAt
        self.aiWritten = aiWritten
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decode(String.self, forKey: .text)
        meaning = try container.decodeIfPresent(String.self, forKey: .meaning) ?? ""
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        aiWritten = try container.decodeIfPresent(Bool.self, forKey: .aiWritten) ?? false
    }
}

/// What the game plays, and how much of it in a day.
nonisolated struct DictationSettings: Codable, Hashable, Sendable {

    /// Which kinds of thing go in. Empty would be a game with nothing to play,
    /// so it is never allowed to be.
    var sources: Set<DictationSource>

    /// The deck the words are drawn from, or `nil` for the whole language.
    var deckID: UUID?

    /// How many phrases never heard before to start in a day.
    var dailyNew: Int

    var hint: DictationHint

    init(
        sources: Set<DictationSource> = [.word, .example, .written],
        deckID: UUID? = nil,
        dailyNew: Int = 10,
        hint: DictationHint = .firstLetter
    ) {
        self.sources = sources.isEmpty ? [.word] : sources
        self.deckID = deckID
        self.dailyNew = max(1, dailyNew)
        self.hint = hint
    }

    /// Every part is optional, and a kind of source or hint this version does
    /// not know is stepped over rather than refusing the file: progress that
    /// cannot be read closes the game, and a newer version will add kinds.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let names = try container.decodeIfPresent([String].self, forKey: .sources)
        let known = names.map { Set($0.compactMap(DictationSource.init(rawValue:))) }
        sources = known.map { $0.isEmpty ? [.word] : $0 } ?? [.word, .example, .written]
        deckID = try container.decodeIfPresent(UUID.self, forKey: .deckID)
        dailyNew = max(1, try container.decodeIfPresent(Int.self, forKey: .dailyNew) ?? 10)
        hint = container.decodeKnown(DictationHint.self, forKey: .hint) ?? .firstLetter
    }
}

/// What the game remembers about one exercise.
///
/// The schedule is the app's own `SchedulingState`, moved by the same FSRS the
/// rest of the app uses — but kept here, in the game's own file. A game is
/// practice: however well a phrase is typed, no card's due date moves.
nonisolated struct DictationRecord: Codable, Hashable, Sendable {
    var scheduling = SchedulingState()
    var attempts = 0
    /// Answers with nothing wrong in them at all.
    var perfect = 0
    var wordsWanted = 0
    var wordsRight = 0
    var lastSeenAt: Date?

    /// Of every word ever asked of this phrase, how many came back.
    var accuracy: Double {
        wordsWanted == 0 ? 0 : Double(wordsRight) / Double(wordsWanted)
    }

    init(scheduling: SchedulingState = SchedulingState(), attempts: Int = 0, perfect: Int = 0,
         wordsWanted: Int = 0, wordsRight: Int = 0, lastSeenAt: Date? = nil) {
        self.scheduling = scheduling
        self.attempts = attempts
        self.perfect = perfect
        self.wordsWanted = wordsWanted
        self.wordsRight = wordsRight
        self.lastSeenAt = lastSeenAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scheduling = try container.decodeIfPresent(SchedulingState.self, forKey: .scheduling) ?? SchedulingState()
        attempts = try container.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
        perfect = try container.decodeIfPresent(Int.self, forKey: .perfect) ?? 0
        wordsWanted = try container.decodeIfPresent(Int.self, forKey: .wordsWanted) ?? 0
        wordsRight = try container.decodeIfPresent(Int.self, forKey: .wordsRight) ?? 0
        lastSeenAt = try container.decodeIfPresent(Date.self, forKey: .lastSeenAt)
    }
}

/// One day's work, for the goal and for the statistics.
nonisolated struct DictationDay: Codable, Hashable, Sendable {
    var newDone = 0
    var reviewsDone = 0
    var exercises = 0
    var wordsWanted = 0
    var wordsRight = 0
    var seconds: Double = 0
    /// Phrases gone over again after the day's plan was done: no part of the
    /// day's figures, but time all the same.
    var practiceSeconds: Double = 0

    var accuracy: Double {
        wordsWanted == 0 ? 0 : Double(wordsRight) / Double(wordsWanted)
    }

    init(newDone: Int = 0, reviewsDone: Int = 0, exercises: Int = 0,
         wordsWanted: Int = 0, wordsRight: Int = 0, seconds: Double = 0, practiceSeconds: Double = 0) {
        self.newDone = newDone
        self.reviewsDone = reviewsDone
        self.exercises = exercises
        self.wordsWanted = wordsWanted
        self.wordsRight = wordsRight
        self.seconds = seconds
        self.practiceSeconds = practiceSeconds
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        newDone = try container.decodeIfPresent(Int.self, forKey: .newDone) ?? 0
        reviewsDone = try container.decodeIfPresent(Int.self, forKey: .reviewsDone) ?? 0
        exercises = try container.decodeIfPresent(Int.self, forKey: .exercises) ?? 0
        wordsWanted = try container.decodeIfPresent(Int.self, forKey: .wordsWanted) ?? 0
        wordsRight = try container.decodeIfPresent(Int.self, forKey: .wordsRight) ?? 0
        seconds = try container.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
        practiceSeconds = try container.decodeIfPresent(Double.self, forKey: .practiceSeconds) ?? 0
    }
}

/// Everything the game keeps for one language.
nonisolated struct DictationProgress: Codable, Sendable {

    static let currentVersion = 1

    var formatVersion = currentVersion
    var settings = DictationSettings()
    var sentences: [DictationSentence] = []
    /// By `DictationItem.key`.
    var records: [String: DictationRecord] = [:]
    /// By day, as `yyyy-MM-dd`, so a file can be read by a person.
    var days: [String: DictationDay] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decodeIfPresent(Int.self, forKey: .formatVersion) ?? Self.currentVersion
        settings = try container.decodeIfPresent(DictationSettings.self, forKey: .settings) ?? DictationSettings()
        sentences = try container.decodeIfPresent([DictationSentence].self, forKey: .sentences) ?? []
        records = try container.decodeIfPresent([String: DictationRecord].self, forKey: .records) ?? [:]
        days = try container.decodeIfPresent([String: DictationDay].self, forKey: .days) ?? [:]
    }

    // MARK: - Days

    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func day(on date: Date, calendar: Calendar = .current) -> DictationDay {
        days[Self.day(date, calendar: calendar)] ?? DictationDay()
    }

    /// Days in a row up to today with at least one exercise in them. Today not
    /// having started yet does not break it — the day is not over.
    func streak(on date: Date, calendar: Calendar = .current) -> Int {
        var count = 0
        var back = 0
        while back < 400 {
            guard let when = calendar.date(byAdding: .day, value: -back, to: date) else { break }
            let worked = (days[Self.day(when, calendar: calendar)]?.exercises ?? 0) > 0
            if worked {
                count += 1
            } else if back > 0 {
                break
            }
            back += 1
        }
        return count
    }

    /// A year of days, in the shape the activity calendar draws.
    ///
    /// Counted in phrases rather than in answers, which is what the rest of
    /// the game counts: the busiest day sets the darkest square, so a learner
    /// is measured against themselves.
    func activity(days count: Int, asOf date: Date, calendar: Calendar = .current) -> [ActivityDay] {
        let today = calendar.startOfDay(for: date)
        guard count > 0, let first = calendar.date(byAdding: .day, value: -(count - 1), to: today) else { return [] }

        let busiest = days.values.map(\.exercises).max() ?? 0
        return (0 ..< count).compactMap { offset in
            guard let when = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            let done = days[Self.day(when, calendar: calendar)]?.exercises ?? 0
            return ActivityDay(date: when, count: done, level: Insights.level(done, busiest: busiest))
        }
    }

    // MARK: - Totals

    /// The records worth counting, given the words the library still has. A
    /// phrase of a word that has been deleted keeps its record (the word may
    /// come back from a backup) but is not part of the totals. Written
    /// sentences have their record removed with them, and a key that is not a
    /// word's is always counted.
    private func records(existing entryIDs: Set<UUID>) -> [DictationRecord] {
        records.compactMap { key, record in
            for source in [DictationSource.word, .example] {
                let prefix = source.rawValue + ":"
                if key.hasPrefix(prefix), let id = UUID(uuidString: String(key.dropFirst(prefix.count))) {
                    return entryIDs.contains(id) ? record : nil
                }
            }
            return record
        }
    }

    /// Phrases that have been answered at least once.
    func started(existing entryIDs: Set<UUID>) -> Int {
        records(existing: entryIDs).count { $0.attempts > 0 }
    }

    /// Phrases whose interval has passed three weeks — the same line the rest
    /// of the app draws between "in review" and "known well".
    func known(existing entryIDs: Set<UUID>) -> Int {
        records(existing: entryIDs).count { $0.scheduling.isMature }
    }

    var lifetimeAccuracy: Double {
        let wanted = records.values.reduce(0) { $0 + $1.wordsWanted }
        let right = records.values.reduce(0) { $0 + $1.wordsRight }
        return wanted == 0 ? 0 : Double(right) / Double(wanted)
    }
}
