import Charts
import SwiftUI

/// The long view: how much has been learned, how the answers went, and what the
/// next fortnight looks like.
///
/// Everything here is counted from the review history, which has been kept
/// since the first day precisely so that this screen could be honest rather
/// than encouraging.
struct StatisticsView: View {
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(AppClock.self) private var clock

    /// What the sections below say, worked out once for the library as it
    /// stands and the time it is, not once per section (A-039).
    @State private var data = StatisticsData()

    private var snapshot: StatisticsData.Snapshot {
        data.snapshot(in: store.library, revision: store.revision, profileID: profile.id, now: clock.now)
    }

    /// What the pointer is over in each chart. A bar is a shape, and a shape
    /// cannot be read.
    @State private var reviewsNote: HoverPoint?
    @State private var forecastNote: HoverPoint?

    var body: some View {
        Group {
            if summary.words == 0 {
                LibraryEmptyState(
                    title: "Nothing to Count Yet",
                    message: "Statistics appear after your first reviews.",
                    symbol: "chart.bar"
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                        vocabulary
                        RememberingSection(profile: profile, remembering: snapshot.remembering)
                        reviewsPerDay
                        forecast
                        answers
                    }
                    .frame(maxWidth: Metrics.pageWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .pageInsets()
                }
            }
        }
        .navigationTitle(AppSection.statistics.title)
    }

    private var summary: ProfileSummary {
        snapshot.summary
    }

    // MARK: - Where the vocabulary stands

    private var vocabulary: some View {
        let summary = summary

        return VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            InfoHeader(title: "Vocabulary", note: StatisticsInfo.vocabulary)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 30) {
                    StatTile(value: summary.words, label: "Words")
                    StatTile(value: summary.known, label: "In review")
                    StatTile(value: summary.mature, label: "Known well")
                    StatTile(value: summary.learning, label: "Learning")
                    StatTile(value: summary.newWords, label: "Not started")
                    Spacer(minLength: 0)
                }

                StageBar(summary: summary)
            }
            .cardSurface()

            HStack(alignment: .top, spacing: 30) {
                StatTile(value: summary.reviews, label: "Answers given")
                StatTile(value: summary.reviewsToday, label: "Today")
                LabelledValue(
                    value: String(format: "%.1f", summary.averagePerDay),
                    label: "A day, last month"
                )
                LabelledValue(
                    value: summary.accuracy.map { "\(Int(($0 * 100).rounded()))%" } ?? "—",
                    label: "Answered right"
                )
                Spacer(minLength: 0)
            }
            .cardSurface()
        }
    }

    // MARK: - Reviews per day

    private var reviewsPerDay: some View {
        let days = snapshot.reviewsPerDay

        return VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            InfoHeader(title: "Reviews", note: StatisticsInfo.reviews)

            Chart(days) { day in
                BarMark(
                    x: .value("Day", day.date, unit: .day),
                    y: .value("Reviews", day.count)
                )
                .foregroundStyle(Palette.selection)
                .cornerRadius(2)
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { value in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .chartHover($reviewsNote) { proxy, point in
                guard let date: Date = proxy.value(atX: point.x),
                      let day = days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }),
                      day.count > 0
                else { return nil }
                return String(localized: "\(day.count) reviews · \(day.date.formatted(.dateTime.day().month(.abbreviated)))")
            }
            .frame(height: 160)
            .cardSurface()
        }
    }

    // MARK: - What is coming

    private var forecast: some View {
        let days = snapshot.forecast

        return VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            InfoHeader(title: "Coming Up", note: StatisticsInfo.comingUp)

            Chart(days) { day in
                BarMark(
                    x: .value("Day", day.date, unit: .day),
                    y: .value("Cards", day.count)
                )
                .foregroundStyle(Palette.selection.opacity(0.7))
                .cornerRadius(2)
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 2)) { value in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .chartHover($forecastNote) { proxy, point in
                guard let date: Date = proxy.value(atX: point.x),
                      let day = days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }),
                      day.count > 0
                else { return nil }
                return String(localized: "\(day.count) cards · \(day.date.formatted(.dateTime.day().month(.abbreviated)))")
            }
            .frame(height: 160)
            .cardSurface()
        }
    }

    // MARK: - How the answers went

    /// One row a grade, drawn like the rows of "By how long the word waited":
    /// the name, a bar of its share, the share, the count.
    private var answers: some View {
        let grades = snapshot.grades
        let total = grades.reduce(0) { $0 + $1.count }

        return VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            InfoHeader(title: "Answers", note: StatisticsInfo.answers)

            if total == 0 {
                Text("No answers yet.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                    .cardSurface()
            } else {
                GroupedRows {
                    ForEach(Array(grades.enumerated()), id: \.element.grade) { index, grade in
                        GroupedRow(showsDivider: index < grades.count - 1) {
                            answerRow(grade, of: total)
                        }
                    }
                }
            }
        }
    }

    private func answerRow(_ grade: GradeCount, of total: Int) -> some View {
        let share: Double? = grade.count > 0 ? Double(grade.count) / Double(total) : nil
        let fill: Color = grade.grade == .again ? Palette.warning : Palette.selection
        let value: String = share.map { StatisticsRow<EmptyView>.percent($0) } ?? "—"
        return StatisticsRow(title: grade.grade.title, share: share, fill: fill, value: value, count: grade.count)
    }
}

/// A row of a share: the name, a bar, the share, and how many it stands on —
/// the one look of every such list on the screen (DECISIONS п. 187).
struct StatisticsRow<Marker: View>: View {
    let title: String
    let share: Double?
    var fill: Color = Palette.selection
    let value: String
    let count: Int
    /// Drawn over the bar, such as the target's line.
    @ViewBuilder var marker: (CGFloat) -> Marker

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .frame(width: 150, alignment: .leading)
                .foregroundStyle(count == 0 ? Palette.tertiaryText : Palette.primaryText)

            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Palette.subtleFill)
                    if let share {
                        Capsule()
                            .fill(fill)
                            .frame(width: max(2, width * share))
                    }
                    marker(width)
                }
            }
            .frame(height: 8)
            .frame(maxWidth: .infinity)

            Text(value)
                .monospacedDigit()
                .foregroundStyle(count == 0 ? Palette.tertiaryText : Palette.primaryText)
                .frame(width: 44, alignment: .trailing)

            Text(count == 0 ? "" : "\(count)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.tertiaryText)
                .frame(width: 40, alignment: .trailing)
        }
    }

    static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }
}

extension StatisticsRow where Marker == EmptyView {
    init(title: String, share: Double?, fill: Color = Palette.selection, value: String, count: Int) {
        self.init(title: title, share: share, fill: fill, value: value, count: count) { _ in EmptyView() }
    }
}

/// The vocabulary as one bar: not started, learning, in review, known well.
///
/// A single line rather than four numbers repeated as a chart — the point is
/// the proportion, and a bar says it in one glance.
struct StageBar: View {
    let summary: ProfileSummary

    @State private var note: HoverPoint?

    private static let space = "stage-bar"

    var body: some View {
        let parts: [(LocalizedStringResource, Int, Double)] = [
            ("Known well", summary.mature, 1),
            ("In review", max(0, summary.known - summary.mature), 0.66),
            ("Learning", summary.learning, 0.4),
            ("Not started", summary.newWords, 0.16)
        ]
        let total = max(1, parts.reduce(0) { $0 + $1.1 })

        return GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { index in
                    let part = parts[index]
                    if part.1 > 0 {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Palette.selection.opacity(part.2))
                            .frame(width: max(3, geometry.size.width * Double(part.1) / Double(total) - 2))
                            .onContinuousHover(coordinateSpace: .named(Self.space)) { phase in
                                show(phase, count: part.1, stage: String(localized: part.0), of: total)
                            }
                    }
                }
            }
        }
        .frame(height: 8)
        .coordinateSpace(.named(Self.space))
        .hoverNote(note)
    }

    private func show(_ phase: HoverPhase, count: Int, stage: String, of total: Int) {
        guard case .active(let point) = phase else {
            note = nil
            return
        }
        let share = Int((Double(count) / Double(total) * 100).rounded())
        note = HoverPoint(String(localized: "\(count) words · \(stage.lowercased()) · \(share)%"), at: CGPoint(x: point.x, y: 0))
    }
}

/// A number that is not a count — an average, a percentage — beside its label.
struct LabelledValue: View {
    let value: String
    let label: LocalizedStringResource

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
    }
}


private extension View {

    /// Answers the pointer with whatever the chart has under it.
    ///
    /// The note is placed at the pointer's own x and just inside the top of the
    /// plot, so it never covers the bar it is describing and never leaves the
    /// card it belongs to.
    func chartHover(_ note: Binding<HoverPoint?>, _ describe: @escaping (ChartProxy, CGPoint) -> String?) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        guard case .active(let point) = phase,
                              let plot = proxy.plotFrame.map({ geometry[$0] }),
                              plot.contains(point),
                              let text = describe(proxy, CGPoint(x: point.x - plot.minX, y: point.y - plot.minY))
                        else {
                            note.wrappedValue = nil
                            return
                        }
                        note.wrappedValue = HoverPoint(text, at: CGPoint(x: point.x, y: plot.minY + 4))
                    }
            }
        }
        .hoverNote(note.wrappedValue, side: .below)
    }
}
