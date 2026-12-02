import Charts
import SwiftUI

/// A chart over time that can be turned page by page, or shown whole.
struct PeriodChart: View {
    let title: LocalizedStringResource
    let note: InfoNote
    let spans: [ChartPage.Span]
    let fill: Color
    /// Which way the pages go: to the past, or to what is coming.
    let isPast: Bool
    let page: (ChartPage.Span, Int) -> ChartPage
    /// "12 reviews", for the pointer and the total.
    let count: (Int) -> String

    @State private var span: ChartPage.Span
    @State private var index = 0
    @State private var hovered: HoverPoint?

    init(
        title: LocalizedStringResource, note: InfoNote, spans: [ChartPage.Span], fill: Color, isPast: Bool,
        page: @escaping (ChartPage.Span, Int) -> ChartPage, count: @escaping (Int) -> String
    ) {
        self.title = title
        self.note = note
        self.spans = spans
        self.fill = fill
        self.isPast = isPast
        self.page = page
        self.count = count
        _span = State(initialValue: spans.first ?? .all)
    }

    var body: some View {
        let shown = page(span, index)

        VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            PeriodHeader(
                title: title, note: note, spans: spans,
                detail: "\(DaySpan.text(shown.first, shown.last)) · \(count(shown.total))",
                isPast: isPast, shown: shown, span: $span, index: $index
            )

            chart(shown)
                .frame(height: 160)
                .cardSurface()
        }
        .onChange(of: span) { hovered = nil }
        .onChange(of: index) { hovered = nil }
    }

    // MARK: - The chart

    private func chart(_ shown: ChartPage) -> some View {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: shown.last) ?? shown.last
        let scale = shown.scale

        return Chart(shown.bars) { bar in
            // A rectangle: a bar between two dates is drawn as a line at its
            // height, not from the ground up.
            RectangleMark(
                xStart: .value("From", bar.start),
                xEnd: .value("To", bar.drawnEnd),
                yStart: .value("Count", 0),
                yEnd: .value("Count", bar.count)
            )
            .foregroundStyle(fill)
            .cornerRadius(2)
        }
        .chartXScale(domain: shown.first...end)
        .chartYScale(domain: 0...(scale.last ?? 1))
        .chartYAxis { AxisMarks(position: .leading, values: scale) }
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
            return "\(count(bar.count)) · \(DaySpan.text(bar.start, bar.end))"
        }
    }
}

/// A chart's title, what it shows, and how to turn its pages.
struct PeriodHeader: View {
    let title: LocalizedStringResource
    let note: InfoNote
    let spans: [ChartPage.Span]
    let detail: String
    /// Which way the pages go: to the past, or to what is coming.
    let isPast: Bool
    let shown: ChartPage
    @Binding var span: ChartPage.Span
    @Binding var index: Int

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            InfoHeader(title: title, note: note)
                .fixedSize()
            Text(verbatim: detail)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 8)

            Picker("Period", selection: spanBinding) {
                ForEach(spans, id: \.self) { span in
                    Text(Self.name(span)).tag(span)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()

            // Kept in place when there is nothing to turn, so the picker does
            // not jump.
            PageArrows(
                earlier: "Earlier", later: "Later",
                hasEarlier: isPast ? shown.hasMore : shown.page > 0,
                hasLater: isPast ? shown.page > 0 : shown.hasMore
            ) { step in
                index = max(0, shown.page + (isPast ? -step : step))
            }
        }
    }

    private var spanBinding: Binding<ChartPage.Span> {
        Binding(
            get: { span },
            set: {
                span = $0
                index = 0
            }
        )
    }

    static func name(_ span: ChartPage.Span) -> String {
        switch span {
        case .days(let days): String(localized: "\(days) Days")
        case .all: String(localized: "All")
        }
    }
}

extension ChartBar {
    /// A bar stops a little before the next one begins.
    var drawnEnd: Date {
        let next = Calendar.current.date(byAdding: .day, value: 1, to: end) ?? end
        return start.addingTimeInterval(next.timeIntervalSince(start) * 0.85)
    }
}

extension ChartPage {
    var axisFormat: Date.FormatStyle {
        switch unit {
        case .day: .dateTime.day().month(.abbreviated)
        case .week, .month: .dateTime.month(.abbreviated).year(.twoDigits)
        case .year: .dateTime.year()
        }
    }
}
