import SwiftUI

/// Whether the schedule is telling the truth.
///
/// The app aims for a share of words to still be there when they come round —
/// nine in ten unless the learner says otherwise — and every other screen is
/// built on the assumption that it manages it. This is the one that checks.
/// Anki shows the same figure and calls it true retention; it is here under
/// the name of the thing it measures.
///
/// Three questions, in the order worth asking them: how is it going, does it
/// hold as the waits get longer, and has it always been like this.
struct RememberingSection: View {
    let profile: LanguageProfile

    /// Worked out with the rest of the screen, not here (A-039).
    let remembering: StatisticsData.Remembering

    private var target: Double { profile.desiredRetention }

    var body: some View {
        let periods = remembering.periods

        VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            InfoHeader(title: "Remembering", note: StatisticsInfo.remembering)

            if let headline = TrueRetention.headline(periods), let share = headline.all.share {
                summary(headline, share: share)
                waits
                overTime(periods)
                declaredKnown
            } else {
                Text("No reviews yet. Learned words show up here once they’re due.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface()
            }
        }
    }

    // MARK: - How it is going

    private func summary(_ headline: RetentionPeriod, share: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 30) {
                LabelledValue(
                    value: Self.percent(share),
                    label: "Remembered, \(headline.span.title.lowercased())"
                )
                LabelledValue(value: Self.percent(target), label: "Aimed for")
                StatTile(value: headline.all.total, label: "Reviews counted")
                Spacer(minLength: 0)
            }

            Text(verdict(share: share, total: headline.all.total))
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    /// What the number means, said plainly, and what to do about it.
    ///
    /// The gap has to be worth mentioning before anything is said about it:
    /// the figure wobbles by several points on a few dozen answers, and an app
    /// that cries wolf at every wobble teaches the learner to ignore it.
    private func verdict(share: Double, total: Int) -> LocalizedStringResource {
        guard total >= TrueRetention.enoughToJudge else {
            return "Only \(total) reviews so far; the figure will settle."
        }
        if share < target - 0.07 {
            return "Below target. Raising retention in settings shortens intervals."
        }
        if share > target + 0.07 {
            return "Above target. Lowering retention saves reviews."
        }
        return "On target."
    }

    // MARK: - By how long the word waited

    private var waits: some View {
        let bands = remembering.bands

        return VStack(alignment: .leading, spacing: 6) {
            InfoHeader(title: "By how long the word waited", note: StatisticsInfo.waits, isPart: true)

            GroupedRows {
                ForEach(Array(bands.enumerated()), id: \.element.id) { index, band in
                    GroupedRow(showsDivider: index < bands.count - 1) {
                        StatisticsRow(
                            title: band.wait.title,
                            share: band.count.share,
                            fill: (band.count.share ?? 0) + 0.02 >= target ? Palette.complete : Palette.warning,
                            value: band.count.share.map(Self.percent) ?? "—",
                            count: band.count.total
                        ) { width in
                            // The target, as a line across the bar.
                            Rectangle()
                                .fill(Palette.primaryText.opacity(0.55))
                                .frame(width: 1.5)
                                .offset(x: width * target)
                        }
                        // A band standing on a handful of answers is dimmed
                        // rather than hidden: it is there, it just cannot be
                        // read as a verdict yet.
                        .opacity(band.count.total > 0 && band.count.total < 10 ? 0.5 : 1)
                        .help(Text(Self.detail(band.count)))
                    }
                }
            }
        }
    }

    // MARK: - Has it always been like this

    private func overTime(_ periods: [RetentionPeriod]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            InfoHeader(title: "Over time", note: StatisticsInfo.overTime, isPart: true)

            GroupedRows {
                GroupedRow {
                    HStack(spacing: 0) {
                        Text("")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        heading("Young")
                        heading("Known")
                        heading("All")
                    }
                }

                ForEach(Array(periods.enumerated()), id: \.element.id) { index, period in
                    GroupedRow(showsDivider: index < periods.count - 1) {
                        HStack(spacing: 0) {
                            Text(period.span.title)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            cell(period.young)
                            cell(period.mature)
                            cell(period.all, strong: true)
                        }
                    }
                }
            }
        }
    }

    private func heading(_ title: LocalizedStringResource) -> some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
            .frame(width: 86, alignment: .trailing)
    }

    private func cell(_ count: RecallCount, strong: Bool = false) -> some View {
        Text(count.share.map(Self.percent) ?? "—")
            .monospacedDigit()
            .fontWeight(strong ? .medium : .regular)
            .foregroundStyle(count.total == 0 ? Palette.tertiaryText : Palette.primaryText)
            .frame(width: 86, alignment: .trailing)
            .help(Text(Self.detail(count)))
    }

    // MARK: - The words that were already known

    @ViewBuilder
    private var declaredKnown: some View {
        let known = remembering.declaredKnown

        if known.declared > 0 {
            VStack(alignment: .leading, spacing: 6) {
                InfoHeader(title: "Words you already knew", note: StatisticsInfo.declaredKnown, isPart: true)

                HStack(alignment: .top, spacing: 30) {
                    StatTile(value: known.declared, label: "Set aside on sight")
                    StatTile(value: known.waiting, label: "Not back yet")
                    LabelledValue(
                        value: known.count.share.map(Self.percent) ?? "—",
                        label: "Kept, of those that returned"
                    )
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
        }
    }

    // MARK: -

    private static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }

    private static func detail(_ count: RecallCount) -> LocalizedStringResource {
        guard count.total > 0 else { return "Nothing has come round in this band yet." }
        return "\(count.remembered) remembered, \(count.forgotten) forgotten, out of \(count.total)"
    }
}
