import Charts
import SwiftUI

/// How long was spent on the language: today, this week and in all, day by
/// day, and on what.
struct StudyTimeSection: View {
    let time: StudyTime

    @Environment(AppClock.self) private var clock

    @State private var span: ChartPage.Span = .days(30)
    @State private var index = 0
    @State private var hovered: HoverPoint?

    private var calendar: Calendar { .current }

    var body: some View {
        let counts = time.counts()
        let shown = ChartPage.past(counts, span: span, page: index, asOf: clock.now)
        let sources = time.sources

        VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            PeriodHeader(
                title: "Study Time", note: StatisticsInfo.studyTime, spans: StatisticsData.reviewSpans,
                detail: "\(DaySpan.text(shown.first, shown.last)) · \(Self.duration(shown.total))",
                isPast: true, shown: shown, span: $span, index: $index
            )

            totals.cardSurface()

            chart(shown, sources: sources)
                .frame(height: 160)
                .cardSurface()

            if !sources.isEmpty { rows(shown, sources: sources) }
        }
        .onChange(of: span) { hovered = nil }
        .onChange(of: index) { hovered = nil }
    }

    static func duration(_ seconds: Int) -> String { WeekBlock.duration(Double(seconds)) }

    // MARK: - In all

    private var totals: some View {
        let today = calendar.startOfDay(for: clock.now)
        let week = calendar.dateInterval(of: .weekOfYear, for: clock.now)?.start ?? today
        let month = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        func sum(_ spent: StudyTime.Spent) -> Double { spent.values.reduce(0, +) }

        return HStack(alignment: .top, spacing: 30) {
            LabelledValue(value: WeekBlock.duration(sum(time.spent(from: today))), label: "Today")
            LabelledValue(value: WeekBlock.duration(sum(time.spent(from: week))), label: "This week")
            LabelledValue(value: WeekBlock.duration(sum(time.spent(from: month)) / 30), label: "A day, last month")
            LabelledValue(value: WeekBlock.duration(sum(time.spent())), label: "All time")
            Spacer(minLength: 0)
        }
    }

    // MARK: - Day by day

    private struct Piece: Identifiable {
        var bar: ChartBar
        var source: StudySource
        var low: Double
        var high: Double
        var id: String { "\(bar.start.timeIntervalSinceReferenceDate) \(source.rawValue)" }
    }

    /// The bars, cut into what the time went on, one over the other.
    private func pieces(_ shown: ChartPage, sources: [StudySource]) -> [Piece] {
        var tops = Array(repeating: 0.0, count: shown.bars.count)
        var out: [Piece] = []
        for source in sources {
            for (index, seconds) in shown.sums(time.counts(source)).enumerated() where seconds > 0 {
                let high = tops[index] + Double(seconds) / 60
                out.append(Piece(bar: shown.bars[index], source: source, low: tops[index], high: high))
                tops[index] = high
            }
        }
        return out
    }

    private func chart(_ shown: ChartPage, sources: [StudySource]) -> some View {
        let end = calendar.date(byAdding: .day, value: 1, to: shown.last) ?? shown.last
        let longest = shown.bars.map(\.count).max() ?? 0
        let scale = ChartPage.scale(upTo: Int((Double(longest) / 60).rounded(.up)))

        return Chart(pieces(shown, sources: sources)) { piece in
            RectangleMark(
                xStart: .value("From", piece.bar.start),
                xEnd: .value("To", piece.bar.drawnEnd),
                yStart: .value("Minutes", piece.low),
                yEnd: .value("Minutes", piece.high)
            )
            .foregroundStyle(Self.fill(piece.source))
        }
        .chartXScale(domain: shown.first...end)
        .chartYScale(domain: 0...(scale.last ?? 1))
        .chartYAxis {
            AxisMarks(position: .leading, values: scale) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let minutes = value.as(Int.self) { Text("\(minutes) min") }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 7)) { _ in
                AxisGridLine()
                AxisValueLabel(format: shown.axisFormat)
            }
        }
        .chartHover($hovered) { proxy, point in
            guard let date: Date = proxy.value(atX: point.x),
                  let bar = shown.bars.last(where: { $0.start <= date }), bar.count > 0
            else { return nil }
            return "\(Self.duration(bar.count)) · \(DaySpan.text(bar.start, bar.end))"
        }
    }

    /// Shades of one colour: the parts of one thing, not five things.
    private static func fill(_ source: StudySource) -> Color {
        switch source {
        case .reviews: Palette.selection
        case .practice: Palette.selection.opacity(0.75)
        case .dictation: Palette.selection.opacity(0.55)
        case .wordFall: Palette.selection.opacity(0.38)
        case .wordsEX: Palette.selection.opacity(0.22)
        }
    }

    // MARK: - On what

    private func rows(_ shown: ChartPage, sources: [StudySource]) -> some View {
        let spent = time.spent(from: shown.first, to: shown.last)
        let total = spent.values.reduce(0, +)

        return GroupedRows {
            ForEach(Array(sources.enumerated()), id: \.element) { index, source in
                let seconds = spent[source] ?? 0
                GroupedRow(showsDivider: index < sources.count - 1) {
                    row(source, seconds: seconds, share: total > 0 ? seconds / total : 0)
                }
            }
        }
    }

    private func row(_ source: StudySource, seconds: Double, share: Double) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Self.fill(source))
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text(source.title)
                    .lineLimit(1)
                    .foregroundStyle(seconds > 0 ? Palette.primaryText : Palette.tertiaryText)
            }
            .frame(width: 180, alignment: .leading)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.subtleFill)
                    if share > 0 {
                        Capsule()
                            .fill(Self.fill(source))
                            .frame(width: max(2, geometry.size.width * share))
                    }
                }
            }
            .frame(height: 8)
            .frame(maxWidth: .infinity)

            Text(seconds > 0 ? "\(Int((share * 100).rounded()))%" : "")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.secondaryText)
                .frame(width: 40, alignment: .trailing)

            Text(WeekBlock.duration(seconds))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(seconds > 0 ? Palette.primaryText : Palette.tertiaryText)
                .frame(width: 100, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
