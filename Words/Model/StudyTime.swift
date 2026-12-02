import Foundation

/// What time was spent on. Watching a film is not among them: nobody can tell
/// watching from studying.
nonisolated enum StudySource: String, CaseIterable, Identifiable, Sendable {
    case reviews, practice, dictation, wordFall, wordsEX

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reviews: String(localized: "Reviews")
        case .practice: String(localized: "Practice")
        case .dictation: String(localized: "Dictation")
        case .wordFall: "WordFall" // not UI: product name
        case .wordsEX: String(localized: "Practice in Words EX")
        }
    }
}

/// The time spent on one language, by day and by what it was spent on: the
/// one count Home and Statistics both show.
nonisolated struct StudyTime: Hashable, Sendable {

    typealias Spent = [StudySource: Double]

    /// Only days with any time in them.
    private(set) var days: [Date: Spent] = [:]

    init() {}

    init(tally: StudyTally, dictation: [String: DictationDay] = [:], log: StudyTimeLog.Days = .init()) {
        for (day, figures) in tally.days {
            add(figures.seconds, .reviews, on: day)
            add(figures.practiceSeconds, .practice, on: day)
        }
        func merge(_ counts: [String: Double], _ source: StudySource) {
            for (key, seconds) in counts {
                guard let day = Self.date(of: key, calendar: tally.calendar) else { continue }
                self.add(seconds, source, on: day)
            }
        }
        merge(dictation.mapValues { $0.seconds + $0.practiceSeconds }, .dictation)
        merge(log.wordFall, .wordFall)
        merge(log.wordsEX, .wordsEX)
    }

    private mutating func add(_ seconds: Double, _ source: StudySource, on day: Date) {
        guard seconds > 0 else { return }
        days[day, default: [:]][source, default: 0] += seconds
    }

    var first: Date? { days.keys.min() }

    func seconds(on day: Date) -> Double {
        days[day]?.values.reduce(0, +) ?? 0
    }

    /// The seconds of each day, of one source or of all, for a chart's bars.
    func counts(_ source: StudySource? = nil) -> [Date: Int] {
        days.compactMapValues { spent in
            let seconds = source.map { spent[$0] ?? 0 } ?? spent.values.reduce(0, +)
            return seconds > 0 ? Int(seconds.rounded()) : nil
        }
    }

    /// From a day to a day, both counted; `nil` for as far as there is.
    func spent(from first: Date? = nil, to last: Date? = nil) -> Spent {
        days.reduce(into: [:]) { total, entry in
            guard first.map({ entry.key >= $0 }) ?? true, last.map({ entry.key <= $0 }) ?? true else { return }
            total.merge(entry.value, uniquingKeysWith: +)
        }
    }

    /// The sources there has ever been any time in, in their own order.
    var sources: [StudySource] {
        let met = Set(days.values.flatMap(\.keys))
        return StudySource.allCases.filter(met.contains)
    }

    /// The day a `yyyy-MM-dd` key stands for. Noon first: a day whose midnight
    /// the clocks skip still has a noon.
    static func date(of key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2],
              (1 ... 12).contains(month), (1 ... 31).contains(day),
              let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              calendar.component(.day, from: noon) == day
        else { return nil }
        return calendar.startOfDay(for: noon)
    }
}
