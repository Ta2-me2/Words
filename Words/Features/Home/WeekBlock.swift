import SwiftUI

/// The streak and the week: how many days in a row, what each day of a week
/// took, and what came of it beside the week before.
///
/// One block, because they answer one question — how it is going. Everything
/// longer than a week is on Statistics.
struct WeekBlock: View {
    let profile: LanguageProfile
    let status: StreakStatus
    let study: StudyTally
    let tally: ReviewTally

    @Environment(LibraryStore.self) private var store
    @Environment(AppClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Weeks back from this one.
    @State private var offset = 0
    @State private var dictation: [String: DictationDay] = [:]
    @State private var data = StudyTimeData()
    /// 0…1 while the frost flies out of the flame after Freeze Today.
    @State private var frost: CGFloat = 1

    private let times = StudyTimeStore.shared

    var body: some View {
        let time = data.time(
            of: profile, in: store.library, revision: store.revision,
            dictation: dictation, log: times.log, logRevision: times.revision, tally: { study }
        )
        let oldest = StudyWeek.oldest(tally: study, time: time, asOf: clock.now)
        let week = StudyWeek.make(
            offset: min(offset, oldest), tally: study, streak: tally,
            freezes: store.library.streakFreezes, time: time, asOf: clock.now
        )

        VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            header(week, oldest: oldest)

            GroupedRows {
                GroupedRow {
                    HStack(alignment: .center, spacing: 14) {
                        streak
                        Spacer(minLength: 12)
                        WeekDays(days: week.days)
                    }
                    .padding(.vertical, 2)
                }

                GroupedRow(showsDivider: false) {
                    HStack(alignment: .top, spacing: 12) {
                        figure(Self.duration(week.seconds), "Study time", week.timeChange, unit: .minutes)
                        figure(Self.count(week.figures.learned), "Words learned", week.learnedChange)
                        figure(Self.count(week.figures.recall.total), "Words reviewed", week.reviewedChange)
                        figure(week.figures.recall.share.map { Self.percent($0) } ?? "—", "Remembered", week.rememberedChange)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        // Each time Home comes back: Dictation may have been played since.
        .task(id: profile.id) {
            offset = 0
            dictation = await DictationStore.peekDays(for: profile.id)
        }
    }

    // MARK: - The title

    private func header(_ week: StudyWeek, oldest: Int) -> some View {
        HStack(alignment: .center, spacing: 8) {
            InfoHeader(title: Self.title(week.offset), note: StatisticsInfo.week)
                .fixedSize()
            if let first = week.days.first?.date, let last = week.days.last?.date {
                Text(DaySpan.text(first, last))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 12)
            if oldest > 0 {
                PageArrows(
                    earlier: "Previous Week", later: "Next Week",
                    hasEarlier: week.offset < oldest, hasLater: week.offset > 0
                ) { step in
                    withAnimation(.snappy(duration: 0.2)) { offset = min(max(0, week.offset - step), oldest) }
                }
            }
        }
    }

    private static func title(_ offset: Int) -> LocalizedStringResource {
        switch offset {
        case 0: "This Week"
        case 1: "Last Week"
        default: "Earlier Week"
        }
    }

    // MARK: - The streak

    /// The button under the sentence where there is no room beside it.
    private var streak: some View {
        BesideOrUnder {
            days
            freezeButton
        }
    }

    private var days: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: status.frozenToday ? "snowflake" : "flame.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(flameStyle)
                .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                .symbolEffect(.bounce, value: status.frozenToday)
                .frame(width: 34)
                .overlay { FrostBurst(progress: frost) }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(status.length) days")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()

                Label { Text(freezeSentence) } icon: { Image(systemName: "snowflake") }
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private var freezeButton: some View {
        if status.frozenToday {
            Button("Unfreeze Today") {
                withAnimation(.smooth) { store.unfreezeStreak(at: clock.now) }
            }
            .controlSize(.small)
        } else if status.length > 0, !status.studiedToday {
            Button("Freeze Today", action: freezeToday)
                .controlSize(.small)
                .disabled(!status.canFreezeToday)
                .help("Keep the streak through a day without studying. Two a week.")
        }
    }

    /// The flame turns into a snowflake, a few flakes fly off it, and today's
    /// circle in the week fills with ice.
    private func freezeToday() {
        withAnimation(.smooth) { store.freezeStreak(at: clock.now) }
        guard !reduceMotion else { return }
        frost = 0
        withAnimation(.easeOut(duration: 0.8)) { frost = 1 }
    }

    /// Lit once today counts, grey while it still could.
    private var flameStyle: Color {
        if status.frozenToday { return Palette.frozen }
        return status.studiedToday ? Palette.streak : Palette.tertiaryText
    }

    private var freezeSentence: LocalizedStringResource {
        status.freezesLeft == 0
            ? "No freezes left this week"
            : "\(status.freezesLeft) freezes left this week"
    }

    // MARK: - The figures

    private enum ChangeUnit { case count, minutes }

    private func figure(_ value: String, _ label: LocalizedStringResource, _ change: StudyChange?, unit: ChangeUnit = .count) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(value == "—" ? Palette.tertiaryText : Palette.primaryText)
                .contentTransition(.numericText())
            Text(label)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
            // Kept when empty, so the row stays as tall from week to week.
            // Grey, not green or orange: the arrow says which way, coloured
            // arrows on white would be 2.2:1, and a fall is not always bad news.
            Text(change.map { Self.text($0, unit: unit) } ?? " ")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.secondaryText)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private static func text(_ change: StudyChange, unit: ChangeUnit) -> String {
        let arrow = change.sign < 0 ? "▼" : "▲"
        switch change {
        case .percent(let value):
            return "\(arrow) \(abs(value))%"
        case .amount(let value):
            return unit == .minutes ? "\(arrow) \(duration(Double(value) * 60))" : "\(arrow) \(value)"
        case .points(let value):
            return "\(arrow) \(String(localized: "\(abs(value)) points"))"
        case .same:
            return String(localized: "The same")
        }
    }

    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes >= 60 { return String(localized: "\(minutes / 60) h \(minutes % 60) min") }
        if minutes > 0 { return String(localized: "\(minutes) min") }
        return seconds > 0 ? String(localized: "under a minute") : "—"
    }

    private static func count(_ value: Int) -> String { value > 0 ? "\(value)" : "—" }

    private static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }
}

/// A view with another beside it, or under it where there is no room.
///
/// A layout and not a `ViewThatFits`: as Home slides in, the room the block is
/// given changes, and `ViewThatFits` answered by swapping in its other copy of
/// the streak, already in its place, while the rest of the page was still
/// sliding. Here the two views stay the same views and only move.
private struct BesideOrUnder: Layout {
    var spacing: CGFloat = 14
    var lineSpacing: CGFloat = 8
    /// How far in the second one starts when it is under the first: past the
    /// flame, level with the sentence.
    var indent: CGFloat = 48

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(proposal, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrangement(proposal, subviews).frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// Each view at its own size, as `fixedSize()` would have it.
    private func arrangement(_ proposal: ProposedViewSize, _ subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard let first = sizes.first else { return (.zero, []) }
        // No button today: the sentence alone.
        guard sizes.count > 1 else { return (first, [CGRect(origin: .zero, size: first)]) }
        let second = sizes[1]

        let besideWidth = first.width + spacing + second.width
        if proposal.width.map({ $0 >= besideWidth }) ?? true {
            let height = max(first.height, second.height)
            return (CGSize(width: besideWidth, height: height), [
                CGRect(origin: CGPoint(x: 0, y: (height - first.height) / 2), size: first),
                CGRect(origin: CGPoint(x: first.width + spacing, y: (height - second.height) / 2), size: second),
            ])
        }
        return (CGSize(width: max(first.width, indent + second.width), height: first.height + lineSpacing + second.height), [
            CGRect(origin: .zero, size: first),
            CGRect(origin: CGPoint(x: indent, y: first.height + lineSpacing), size: second),
        ])
    }
}

/// The seven days of a week: how long each took, as a bar over the ring that
/// says whether it counts for the streak.
struct WeekDays: View {
    let days: [StudyWeek.Day]

    private static let tallest: CGFloat = 34

    var body: some View {
        let longest = max(60, days.map(\.seconds).max() ?? 0)

        HStack(alignment: .bottom, spacing: 10) {
            ForEach(days) { day in
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(day.seconds > 0 ? Palette.selection : Palette.subtleFill)
                        .frame(width: 14, height: day.seconds > 0 ? max(4, Self.tallest * day.seconds / longest) : 2)
                        .frame(height: Self.tallest, alignment: .bottom)

                    StreakMark(state: day.state)
                        .frame(width: 20, height: 20)

                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2.weight(day.state == .today ? .bold : .regular))
                        .foregroundStyle(day.state == .today ? Palette.primaryText : Palette.secondaryText)
                }
                .contentShape(.rect)
                .help(Text(verbatim: hint(day)))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: spoken(day)))
            }
        }
    }

    private func hint(_ day: StudyWeek.Day) -> String {
        let date = day.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        return day.seconds > 0 ? "\(date) · \(WeekBlock.duration(day.seconds))" : date
    }

    private func spoken(_ day: StudyWeek.Day) -> String {
        "\(hint(day)), \(StreakMark.description(of: day.state))"
    }
}

/// A day's ring: studied, frozen, missed, today, or still to come.
struct StreakMark: View {
    let state: StreakDay.State

    var body: some View {
        switch state {
        case .studied:
            Circle()
                .fill(Palette.streak)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.onBrightFill)
                }
        case .frozen:
            Circle()
                .fill(Palette.frozen)
                .overlay {
                    Image(systemName: "snowflake")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.onBrightFill)
                }
        case .today:
            Circle()
                .strokeBorder(Palette.secondaryText, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        case .missed:
            Circle()
                .strokeBorder(Palette.secondaryText, lineWidth: 1.5)
        case .ahead:
            Circle()
                .strokeBorder(Palette.separator.opacity(0.5), lineWidth: 1)
        }
    }

    static func description(of state: StreakDay.State) -> String {
        switch state {
        case .studied: String(localized: "studied")
        case .frozen: String(localized: "frozen")
        case .today: String(localized: "Today, not studied yet")
        case .missed: String(localized: "missed")
        case .ahead: String(localized: "still to come")
        }
    }
}

