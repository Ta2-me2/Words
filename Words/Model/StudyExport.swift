import Foundation

/// Everything the app knows about how one language is going, written for an
/// AI to read: every day there was anything, every word with its schedule and
/// its answers, the totals, the forecast, and a note on what each field means.
///
/// The figures follow the same rules as the screens (`StudyTally`,
/// `StudyTime`, `TrueRetention`); a model can work out anything else from the
/// days and the words. Texts here are for a model and stay English
/// (DECISIONS п. 177).
nonisolated struct StudyExport: Encodable, Sendable {

    static let currentFormat = 1
    static let forecastDays = 30

    var about = Self.aboutText
    var fields = Self.fieldNotes
    var format = Self.currentFormat
    var exportedAt: Date
    var app: String
    var timeZone: String
    var weekStartsOn: String
    var language: Language
    var now: Now
    var totals: [Totals]
    var remembering: [Remembering]
    var rememberingByWait: [WaitBand]
    var knownOnSight: KnownOnSight
    var answersByHour: [Int]
    var answersByWeekday: [String: Int]
    var days: [Day]
    var forecast: [Forecast]
    var decks: [DeckRow]
    var words: [Word]

    // MARK: - Shapes

    nonisolated struct Language: Encodable, Sendable {
        var name: String
        var learning: String
        var native: String
        var newWordsPerDay: Int
        var newWordsOnWeekdays: Int?
        var newWordsOnWeekends: Int?
        var reviewsPerDayLimit: Int?
        /// The share of due words the schedule aims to have remembered.
        var targetRemembered: Double
    }

    nonisolated struct Now: Encodable, Sendable {
        var words: Int
        var notStarted: Int
        var learning: Int
        var inReview: Int
        var knownWell: Int
        var dueToday: Int
        var newWaitingToday: Int
        var streakDays: Int
        var studiedToday: Bool
        var firstDay: String?
        var daysSinceFirstDay: Int?
    }

    nonisolated struct Seconds: Encodable, Hashable, Sendable {
        var total = 0
        var reviews = 0
        var practice = 0
        var dictation = 0
        var wordFall = 0
        var wordsEX = 0

        init() {}

        init(_ spent: StudyTime.Spent) {
            func of(_ source: StudySource) -> Int { Int((spent[source] ?? 0).rounded()) }
            reviews = of(.reviews)
            practice = of(.practice)
            dictation = of(.dictation)
            wordFall = of(.wordFall)
            wordsEX = of(.wordsEX)
            total = reviews + practice + dictation + wordFall + wordsEX
        }
    }

    nonisolated struct Grades: Encodable, Hashable, Sendable {
        var again = 0
        var hard = 0
        var good = 0
        var easy = 0

        mutating func add(_ grade: ReviewGrade) {
            switch grade {
            case .again: again += 1
            case .hard: hard += 1
            case .good: good += 1
            case .easy: easy += 1
            }
        }

        static func + (a: Grades, b: Grades) -> Grades {
            Grades(again: a.again + b.again, hard: a.hard + b.hard, good: a.good + b.good, easy: a.easy + b.easy)
        }
    }

    nonisolated struct Recall: Encodable, Hashable, Sendable {
        var remembered: Int
        var forgotten: Int
        var share: Double?

        init(_ count: RecallCount) {
            remembered = count.remembered
            forgotten = count.forgotten
            share = count.share.map(StudyExport.round)
        }
    }

    nonisolated struct Totals: Encodable, Sendable {
        var period: String
        var from: String?
        var to: String
        var days: Int
        var studiedDays: Int
        var seconds: Seconds
        var answers: Int
        var grades: Grades
        var practiceAnswers: Int
        var newWordsSeen: Int
        var learned: Int
        var recall: Recall
    }

    nonisolated struct Remembering: Encodable, Sendable {
        var period: String
        var all: Recall
        var young: Recall
        var mature: Recall
    }

    nonisolated struct WaitBand: Encodable, Sendable {
        var waited: String
        var recall: Recall
    }

    nonisolated struct KnownOnSight: Encodable, Sendable {
        var declared: Int
        var notBackYet: Int
        var cameBack: Recall
    }

    nonisolated struct Dictation: Encodable, Sendable {
        var newPhrases: Int
        var reviewedPhrases: Int
        var exercises: Int
        var wordsWanted: Int
        var wordsRight: Int
    }

    nonisolated struct Day: Encodable, Sendable {
        var date: String
        var weekday: String
        var studied: Bool
        var frozen: Bool
        var seconds: Seconds
        var answers: Int
        var grades: Grades
        var practiceAnswers: Int
        var newWordsSeen: Int
        var learned: Int
        var recall: Recall
        var dictation: Dictation?
    }

    nonisolated struct Forecast: Encodable, Sendable {
        var date: String
        var due: Int
    }

    nonisolated struct DeckRow: Encodable, Sendable {
        var name: String
        var parent: String?
        var words: Int
    }

    nonisolated struct Card: Encodable, Sendable {
        var direction: String
        var stage: String
        var intervalDays: Double
        var stability: Double
        var difficulty: Double
        var due: Date?
        var reviews: Int
        var lapses: Int
        var firstReviewedAt: Date?
        var lastReviewedAt: Date?
        var knownOnSightAt: Date?
    }

    nonisolated struct Word: Encodable, Sendable {
        var term: String
        var meaning: String
        var transcription: String?
        var kind: String?
        var example: String?
        var deck: String?
        var addedAt: Date
        var learnedOn: String?
        /// One letter an answer, oldest first: A again, H hard, G good, E easy.
        var history: String
        var practiceAnswers: Int
        var seconds: Int
        var cards: [Card]
    }

    // MARK: - Making it

    static func make(
        profile: LanguageProfile,
        library: Library,
        time: StudyTime,
        dictation: [String: DictationDay],
        asOf now: Date,
        app: String,
        calendar: Calendar = .current
    ) -> StudyExport {
        let tally = StudyTally(reviews: library.reviews, profileID: profile.id, calendar: calendar)
        let answers = ReviewTally(reviews: library.reviews, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let frozen = Set(library.streakFreezes.map { calendar.startOfDay(for: $0) })
        let entries = library.entries.filter { $0.profileID == profile.id }
        let weekdayNames = Self.englishWeekdays

        // One walk over the history: what the tallies above do not keep.
        struct DayCount { var grades = Grades(); var practice = 0; var seen = 0 }
        struct WordCount { var history = ""; var practice = 0; var seconds = 0.0 }
        var dayCounts: [Date: DayCount] = [:]
        var wordCounts: [UUID: WordCount] = [:]
        var byHour = Array(repeating: 0, count: 24)
        var byWeekday = Array(repeating: 0, count: 7)
        for record in library.reviews where record.profileID == profile.id {
            let day = calendar.startOfDay(for: record.reviewedAt)
            wordCounts[record.entryID, default: WordCount()].seconds += min(StudyTally.longestCard, max(0, record.seconds ?? 0))
            if record.isPractice {
                dayCounts[day, default: DayCount()].practice += 1
                wordCounts[record.entryID, default: WordCount()].practice += 1
                continue
            }
            dayCounts[day, default: DayCount()].grades.add(record.grade)
            if record.stageBefore == .new { dayCounts[day, default: DayCount()].seen += 1 }
            wordCounts[record.entryID, default: WordCount()].history.append(Self.letter(record.grade))
            byHour[calendar.component(.hour, from: record.reviewedAt)] += 1
            byWeekday[calendar.component(.weekday, from: record.reviewedAt) - 1] += 1
        }

        var learnedOn: [UUID: Date] = [:]
        for (day, ids) in tally.learnedWords { for id in ids { learnedOn[id] = day } }

        let dictationDays: [Date: DictationDay] = dictation.reduce(into: [:]) { result, item in
            if let date = StudyTime.date(of: item.key, calendar: calendar) { result[date] = item.value }
        }

        // Every day with anything in it, oldest first.
        let allDays = Set(time.days.keys).union(tally.days.keys).union(dayCounts.keys).union(dictationDays.keys)
            .union(frozen.filter { $0 <= today })
            .sorted()
        let days: [Day] = allDays.map { date in
            let figures = tally.days[date] ?? StudyFigures()
            let count = dayCounts[date] ?? DayCount()
            let spent = time.days[date] ?? [:]
            let studied = answers.studiedDays.contains(date) || spent.values.contains { $0 > 0 }
            return Day(
                date: key(date, calendar), weekday: weekdayNames[calendar.component(.weekday, from: date) - 1],
                studied: studied, frozen: frozen.contains(date) && !studied,
                seconds: Seconds(spent), answers: answers.days[profile.id]?[date]?.answers ?? 0,
                grades: count.grades, practiceAnswers: count.practice, newWordsSeen: count.seen,
                learned: figures.learned, recall: Recall(figures.recall),
                dictation: dictationDays[date].flatMap { day in
                    day.exercises == 0 && day.newDone == 0 && day.reviewsDone == 0 ? nil
                        : Dictation(newPhrases: day.newDone, reviewedPhrases: day.reviewsDone, exercises: day.exercises,
                                    wordsWanted: day.wordsWanted, wordsRight: day.wordsRight)
                }
            )
        }

        func totals(_ name: String, last count: Int?) -> Totals {
            let from = count.flatMap { calendar.date(byAdding: .day, value: -($0 - 1), to: today) }
            let within = days.filter { day in from.map { StudyTime.date(of: day.date, calendar: calendar)! >= $0 } ?? true }
            let spent = time.spent(from: from, to: today)
            var dayCount = count ?? 0
            if count == nil, let first = days.first.flatMap({ StudyTime.date(of: $0.date, calendar: calendar) }) {
                dayCount = (calendar.dateComponents([.day], from: first, to: today).day ?? 0) + 1
            }
            return Totals(
                period: name, from: from.map { key($0, calendar) } ?? days.first?.date, to: key(today, calendar),
                days: dayCount, studiedDays: within.count(where: \.studied),
                seconds: Seconds(spent),
                answers: within.reduce(0) { $0 + $1.answers },
                grades: within.reduce(Grades()) { $0 + $1.grades },
                practiceAnswers: within.reduce(0) { $0 + $1.practiceAnswers },
                newWordsSeen: within.reduce(0) { $0 + $1.newWordsSeen },
                learned: within.reduce(0) { $0 + $1.learned },
                recall: Recall(within.reduce(RecallCount()) {
                    RecallCount(remembered: $0.remembered + $1.recall.remembered, forgotten: $0.forgotten + $1.recall.forgotten)
                })
            )
        }

        let summary = Insights.summary(entries: library.entries, tally: answers, profileID: profile.id, asOf: now, calendar: calendar)
        let plan = Insights.today(profile: profile, entries: library.entries, asOf: now, calendar: calendar)
        let streak = Streak.status(tally: answers, freezes: library.streakFreezes, asOf: now, calendar: calendar)
        let firstDay = days.first.flatMap { StudyTime.date(of: $0.date, calendar: calendar) }
        let declared = TrueRetention.declaredKnown(reviews: library.reviews, profileID: profile.id)
        let decks = library.decks.filter { $0.profileID == profile.id }

        return StudyExport(
            exportedAt: now,
            app: app,
            timeZone: calendar.timeZone.identifier,
            weekStartsOn: weekdayNames[calendar.firstWeekday - 1],
            language: Language(
                name: profile.name, learning: profile.learningCode, native: profile.nativeCode,
                newWordsPerDay: profile.dailyNewLimit, newWordsOnWeekdays: profile.weekdayNewLimit,
                newWordsOnWeekends: profile.weekendNewLimit, reviewsPerDayLimit: profile.dailyReviewLimit,
                targetRemembered: profile.desiredRetention
            ),
            now: Now(
                words: summary.words, notStarted: summary.newWords, learning: summary.learning,
                inReview: max(0, summary.known - summary.mature), knownWell: summary.mature,
                dueToday: plan.reviews, newWaitingToday: plan.newWords,
                streakDays: streak.length, studiedToday: streak.studiedToday,
                firstDay: firstDay.map { key($0, calendar) },
                daysSinceFirstDay: firstDay.flatMap { calendar.dateComponents([.day], from: $0, to: today).day }
            ),
            totals: [
                totals("last 7 days", last: 7), totals("last 30 days", last: 30),
                totals("last 365 days", last: 365), totals("all time", last: nil),
            ],
            remembering: TrueRetention.periods(reviews: library.reviews, profileID: profile.id, asOf: now, calendar: calendar).map {
                Remembering(period: Self.spanName($0.span), all: Recall($0.all), young: Recall($0.young), mature: Recall($0.mature))
            },
            rememberingByWait: TrueRetention.bands(reviews: library.reviews, profileID: profile.id).map {
                WaitBand(waited: $0.wait.title, recall: Recall($0.count))
            },
            knownOnSight: KnownOnSight(declared: declared.declared, notBackYet: declared.waiting, cameBack: Recall(declared.count)),
            answersByHour: byHour,
            answersByWeekday: Dictionary(uniqueKeysWithValues: zip(weekdayNames, byWeekday)),
            days: days,
            forecast: Insights.forecast(entries: library.entries, profileID: profile.id, days: forecastDays, asOf: now, calendar: calendar)
                .filter { $0.count > 0 }
                .map { Forecast(date: key($0.date, calendar), due: $0.count) },
            decks: decks.map { deck in
                DeckRow(name: deck.displayName, parent: library.deck(id: deck.parentID)?.displayName,
                        words: entries.count { $0.deckID == deck.id })
            },
            words: entries.sorted { $0.createdAt < $1.createdAt }.map { entry in
                let count = wordCounts[entry.id] ?? WordCount()
                return Word(
                    term: entry.displayTerm(in: profile), meaning: entry.meaning,
                    transcription: entry.transcription.nilIfBlank, kind: entry.kind?.rawValue,
                    example: entry.example.nilIfBlank, deck: library.deck(id: entry.deckID)?.displayName,
                    addedAt: entry.createdAt, learnedOn: learnedOn[entry.id].map { key($0, calendar) },
                    history: count.history, practiceAnswers: count.practice, seconds: Int(count.seconds.rounded()),
                    cards: entry.cards.map { card in
                        let s = card.scheduling
                        return Card(
                            direction: card.direction.rawValue, stage: s.stage.rawValue,
                            intervalDays: round(s.intervalDays), stability: round(s.stability), difficulty: round(s.difficulty),
                            due: s.dueDate, reviews: s.reviewCount, lapses: s.lapses,
                            firstReviewedAt: s.firstReviewedAt, lastReviewedAt: s.lastReviewedAt, knownOnSightAt: s.declaredKnownAt
                        )
                    }
                )
            }
        )
    }

    /// Readable, and the same bytes for the same history: keys in order,
    /// "about" first.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    // MARK: - Pieces

    static func round(_ value: Double) -> Double { (value * 100).rounded() / 100 }

    static func key(_ date: Date, _ calendar: Calendar) -> String { DictationProgress.day(date, calendar: calendar) }

    static func letter(_ grade: ReviewGrade) -> Character {
        switch grade {
        case .again: "A"
        case .hard: "H"
        case .good: "G"
        case .easy: "E"
        }
    }

    /// Not the screen's titles: a model reads these, in English (п. 177).
    static func spanName(_ span: RetentionSpan) -> String {
        switch span {
        case .today: "today"
        case .yesterday: "yesterday"
        case .week: "last 7 days"
        case .month: "last 30 days"
        case .year: "last 365 days"
        case .all: "all time"
        }
    }

    static let englishWeekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static let aboutText = """
        Vocabulary study statistics of one learner in one language, exported from Words, a macOS flashcard app \
        with spaced repetition (FSRS). Everything is counted from the learner's own answer history. Days are the \
        learner's local days (see timeZone). Use it to see how much and how regularly they study, how well words \
        are remembered, which words are hard, and what is coming up.
        """

    static let fieldNotes: [String: String] = [
        "now": "Where the vocabulary stands at exportedAt. inReview and knownWell are cards out of learning; knownWell have an interval of 21 days or more. streakDays counts days in a row with any answer in any language, frozen days kept but not counted.",
        "seconds": "Study time in seconds by activity: reviews (scheduled flashcards), practice (cards gone over again without changing the schedule), dictation (a listening and typing game), wordFall (a word game), wordsEX (practice in the Words EX browser extension). One card counts for 60 seconds at most.",
        "answers": "Flashcard answers that were not practice; grades splits them into again (forgotten), hard, good, easy.",
        "newWordsSeen": "Words shown for the first time.",
        "learned": "Words that left learning for the first time: learned. Words marked as already known on first sight are not counted.",
        "recall": "Answers to words that were due for review after an interval: remembered (anything but again), forgotten (again), share remembered. Learning steps and practice are left out. This is the honest measure of memory; the scheduler aims at language.targetRemembered.",
        "remembering": "recall over periods ending today; young are words with an interval under 21 days, mature 21 days or more.",
        "rememberingByWait": "recall by how long the word waited since its last answer.",
        "knownOnSight": "Words the learner said they already knew the first time they saw them, and how those did when they came back.",
        "days": "Every day with any activity, oldest first. frozen: a streak freeze kept a day with no study. dictation: phrases new and reviewed, exercises, words asked and written right.",
        "forecast": "Cards falling due on each of the next 30 days; overdue cards are counted today.",
        "words.history": "Every answer to the word, oldest first: A again, H hard, G good, E easy. Practice is not in it.",
        "words.cards": "Scheduler state: stage (new, learning, review, relearning), intervalDays, stability (days until recall falls to 90%), difficulty (1 to 10), due, reviews, lapses (times forgotten after being learned).",
    ]
}

private extension String {
    nonisolated var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
