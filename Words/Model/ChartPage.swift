import Foundation

/// One bar of a chart over time: a day, or the week, month or year it stands
/// for when there are too many days to draw.
nonisolated struct ChartBar: Identifiable, Hashable, Sendable {
    /// The first day it counts, which for the first bar of a long chart may be
    /// in the middle of its week.
    var start: Date
    /// The last day it counts.
    var end: Date
    var count: Int
    var id: Date { start }
}

/// What a chart over time shows: one page of it, or all there is.
nonisolated struct ChartPage: Hashable, Sendable {

    nonisolated enum Span: Hashable, Sendable {
        case days(Int)
        case all
    }

    nonisolated enum Unit: Hashable, Sendable {
        case day, week, month, year

        var component: Calendar.Component {
            switch self {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            case .year: .year
            }
        }

        /// The finest unit that still leaves bars wide enough to see.
        static func fitting(days: Int) -> Unit {
            switch days {
            case ...100: .day
            case ...(2 * 366): .week
            case ...(10 * 366): .month
            default: .year
            }
        }
    }

    var bars: [ChartBar]
    var unit: Unit
    var first: Date
    var last: Date
    /// Pages further from today.
    var hasMore: Bool
    var page: Int

    var total: Int { bars.reduce(0) { $0 + $1.count } }

    /// The lines of the scale, from nought to at least the tallest bar: whole
    /// numbers, and round ones. A chart of nothing still has a scale.
    var scale: [Int] { Self.scale(upTo: bars.map(\.count).max() ?? 1) }

    static func scale(upTo tallest: Int) -> [Int] {
        let top = max(1, tallest)
        var step = 1
        // 1, 2, 5, 10, 20, 50 …: the first that needs no more than four.
        while step * 4 < top {
            step = String(step).hasPrefix("2") ? step / 2 * 5 : step * 2
        }
        return Array(stride(from: 0, through: (top + step - 1) / step * step, by: step))
    }

    /// Days up to today. `page` 0 ends today, and each further page ends where
    /// the one before it began.
    static func past(_ counts: [Date: Int], span: Span, page: Int, asOf now: Date, calendar: Calendar = .current) -> ChartPage {
        let today = calendar.startOfDay(for: now)
        let oldest = min(counts.keys.min() ?? today, today)
        let length = days(from: oldest, to: today, calendar) + 1
        switch span {
        case .days(let size):
            let page = min(max(0, page), (length - 1) / size)
            let last = shift(today, -page * size, calendar)
            return make(counts, from: shift(last, -(size - 1), calendar), to: last, page: page,
                        hasMore: (page + 1) * size < length, calendar)
        case .all:
            return make(counts, from: oldest, to: today, page: 0, hasMore: false, calendar)
        }
    }

    /// Days from today on.
    static func ahead(_ counts: [Date: Int], span: Span, page: Int, asOf now: Date, calendar: Calendar = .current) -> ChartPage {
        let today = calendar.startOfDay(for: now)
        let latest = max(counts.keys.max() ?? today, today)
        let length = days(from: today, to: latest, calendar) + 1
        switch span {
        case .days(let size):
            let page = min(max(0, page), (length - 1) / size)
            let first = shift(today, page * size, calendar)
            return make(counts, from: first, to: shift(first, size - 1, calendar), page: page,
                        hasMore: (page + 1) * size < length, calendar)
        case .all:
            return make(counts, from: today, to: latest, page: 0, hasMore: false, calendar)
        }
    }

    private static func make(
        _ counts: [Date: Int], from first: Date, to last: Date, page: Int, hasMore: Bool, _ calendar: Calendar
    ) -> ChartPage {
        let unit = Unit.fitting(days: days(from: first, to: last, calendar) + 1)
        var bars: [ChartBar] = []
        var day = first
        while day <= last {
            let next = calendar.dateInterval(of: unit.component, for: day)?.end ?? shift(day, 1, calendar)
            bars.append(ChartBar(start: day, end: min(shift(next, -1, calendar), last), count: 0))
            day = next
        }
        var chart = ChartPage(bars: bars, unit: unit, first: first, last: last, hasMore: hasMore, page: page)
        for (index, sum) in chart.sums(counts).enumerated() { chart.bars[index].count = sum }
        return chart
    }

    /// Other counts by the same bars: the parts of what the chart shows.
    func sums(_ counts: [Date: Int]) -> [Int] {
        var out = Array(repeating: 0, count: bars.count)
        // Each count into its bar, from the days that have one: there may be
        // far fewer of those than days.
        for (date, count) in counts where date >= first && date <= last && !bars.isEmpty {
            var low = 0
            var high = bars.count
            while high - low > 1 {
                let middle = (low + high) / 2
                if bars[middle].start <= date { low = middle } else { high = middle }
            }
            out[low] += count
        }
        return out
    }

    private static func shift(_ date: Date, _ days: Int, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    private static func days(from: Date, to: Date, _ calendar: Calendar) -> Int {
        max(0, calendar.dateComponents([.day], from: from, to: to).day ?? 0)
    }
}
