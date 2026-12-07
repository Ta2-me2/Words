import AppKit
import SwiftUI

/// The screen the app opens on: what today asks for, how the week is going,
/// how the last months went, and which words are not sticking.
///
/// A handful of blocks and no more. A home screen that has to be read is not a home
/// screen; this one is meant to be understood in the two seconds before the
/// first card.
struct HomeView: View {
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AppClock.self) private var clock
    @Environment(AIHub.self) private var ai

    /// What the blocks below say, worked out once for the library as it stands
    /// and the time it is, not once per block (A-038).
    @State private var data = HomeData()

    /// What "Getting Started" goes by besides the library. Read here, on a
    /// view that is always there: at launch, and whenever the window comes
    /// back to the front — a browser is connected in the Settings window.
    ///
    /// Empty until the first reading is kept; until then it is read on the
    /// spot, so the block is already in the first frame and comes in with the
    /// rest of the page instead of after it.
    @State private var keptStart: StartBlockView.Reading?
    /// Years back on the activity calendar.
    @State private var activityPage = 0

    private var start: Binding<StartBlockView.Reading> {
        Binding(
            get: { keptStart ?? .current(for: store.library.libraryID) },
            set: { keptStart = $0 }
        )
    }

    private func readStart() {
        keptStart = .current(for: store.library.libraryID)
    }

    private var snapshot: HomeData.Snapshot {
        data.snapshot(
            in: store.library, revision: store.revision, profile: profile, now: clock.now,
            counts: store.deckCounts(for: profile.id, asOf: clock.now).language
        )
    }

    /// The rows "Getting Started" has left: Home asks too, because while the
    /// words row offers "Add a Word", Today does not offer it a second time.
    private var steps: [StartStep] {
        StartBlockView.remaining(reading: start.wrappedValue, library: store.library, readiness: ai.engine.readiness)
    }

    /// Whether Today has work in it. While it does, "Start Review" is the one
    /// blue button on the page and the next step of "Getting Started" waits its
    /// turn in grey (Д-001).
    private var hasWork: Bool {
        counts.total > 0 || isUnfinished
    }

    var body: some View {
        let snapshot = snapshot
        let steps = steps

        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                if let failure = store.inboxFailure { inboxFailure(failure) }
                StartBlockView(reading: start, steps: steps, leads: !hasWork)
                today(offersWords: !steps.contains(.words))
                if snapshot.panels.week {
                    WeekBlock(
                        profile: profile, status: snapshot.streak,
                        study: data.study(in: store.library, revision: store.revision, profileID: profile.id),
                        tally: snapshot.tally
                    )
                }
                if snapshot.panels.activity { activity }
                if !snapshot.difficult.isEmpty { difficultWords }
                if !snapshot.totals.isEmpty { languages }
            }
            .frame(maxWidth: Metrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .pageInsets()
        }
        .task(id: store.library.libraryID) { readStart() }
        .onChange(of: profile.id) { activityPage = 0 }
        // The introduction is answered in a sheet.
        .onChange(of: router.sheet) { readStart() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in readStart() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in readStart() }
        .navigationTitle(AppSection.home.title)
    }

    // MARK: - A package from the browser that did not open

    /// One line, above everything else, until it is dismissed.
    ///
    /// The words that did come from the browser need no announcement — they
    /// are simply in their deck. Only a package that did not make it is worth
    /// saying, because nothing else would ever tell anybody it was lost.
    private func inboxFailure(_ failure: LibraryStore.InboxFailure) -> some View {
        GroupedRows {
            GroupedRow(showsDivider: false) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Palette.warning)
                    Text("A package from the browser didn’t open: \(failure.reason)")
                        .lineLimit(2)
                        .help(failure.reason)
                    Spacer(minLength: 8)
                    if let file = failure.file {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                        }
                        .buttonStyle(.link)
                    }
                    Button {
                        store.inboxFailure = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(QuietIconButtonStyle())
                    .help("Dismiss")
                }
            }
        }
    }

    // MARK: - Today

    private var counts: StudyCounts {
        snapshot.counts
    }

    /// Whether today's sitting was stopped part-way. A day with work left in
    /// it must never be reported as a day that is done.
    private var isUnfinished: Bool {
        store.library.snapshot(profileID: profile.id, asOf: clock.now) != nil
    }

    /// - Parameter offersWords: whether an empty language gets its own "Add
    ///   Words" here; not while "Getting Started" is offering the same thing.
    private func today(offersWords: Bool) -> some View {
        let counts = counts
        let tomorrow = snapshot.tomorrow

        return VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            SectionHeader("Today")

            GroupedRows {
                GroupedRow {
                    HStack(alignment: .center, spacing: 26) {
                        StatTile(value: counts.due, label: "Reviews")
                        StatTile(value: counts.new, label: "New words")

                        Spacer(minLength: 12)

                        if counts.words > 0 {
                            // Beside the button it changes, because it is a
                            // way of studying chosen at the moment of starting.
                            DirectionPicker(profile: profile, store: store)
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .controlSize(.large)
                                .fixedSize()
                                .help("Which way round the cards are asked")
                        }

                        if hasWork {
                            // The ordinary thing, blue, and every other way to
                            // study behind the arrow beside it. Two buttons,
                            // not a `Menu` with a primary action: SwiftUI draws
                            // that grey whatever its style (Д-001).
                            HStack(spacing: 4) {
                                Button {
                                    router.startStudy()
                                } label: {
                                    Text(isUnfinished ? "Continue Review" : "Start Review")
                                }
                                .buttonStyle(.borderedProminent)
                                .keyboardShortcut(.defaultAction)

                                Menu {
                                    StudyMenuContent(profile: profile, deck: nil, store: store, router: router, clock: clock)
                                } label: {
                                    // Text, not a bare image: an image alone
                                    // makes the button smaller than its
                                    // neighbour at the large size.
                                    Text(Image(systemName: "chevron.down"))
                                }
                                .menuStyle(.button)
                                .menuIndicator(.hidden)
                                .help("Other ways to study")
                                .accessibilityLabel(Text("Other Ways to Study"))
                            }
                            .controlSize(.large)
                            .fixedSize()
                        } else if counts.words > 0 {
                            HStack(spacing: 12) {
                                Label("Up to date", systemImage: "checkmark.circle")
                                    .font(.callout)
                                    .foregroundStyle(Palette.secondaryText)

                                // Finishing the day's cards should not mean
                                // there is nothing left to do in the app.
                                Menu("Practice") {
                                    StudyMenuContent(profile: profile, deck: nil, store: store, router: router, clock: clock)
                                }
                                .menuStyle(.button)
                                .controlSize(.large)
                                .fixedSize()
                            }
                        } else if offersWords {
                            Button("Add Words") { router.newWord() }
                                .controlSize(.large)
                        }
                    }
                    .padding(.vertical, 2)
                }

                GroupedRow(showsDivider: false) {
                    HStack(spacing: 6) {
                        Text("Tomorrow")
                            .foregroundStyle(Palette.secondaryText)
                        Text(sentence(for: tomorrow))
                            .monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .font(.callout)
                }
            }
        }
    }

    private func sentence(for plan: DailyPlan) -> String {
        guard !plan.isEmpty else { return String(localized: "Nothing scheduled") }
        var parts: [String] = []
        if plan.reviews > 0 {
            parts.append(String(localized: "\(plan.reviews) reviews"))
        }
        if plan.newWords > 0 {
            parts.append(String(localized: "\(plan.newWords) new words"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Activity

    private var activity: some View {
        let tally = snapshot.tally
        func page(_ index: Int) -> [ActivityDay]? {
            HomeData.activity(page: index, tally: tally, profileID: profile.id, asOf: clock.now)
        }
        let earlier = activityPage > 0 ? page(activityPage) : nil
        let days = earlier ?? snapshot.activity
        let index = earlier == nil ? 0 : activityPage
        let hasEarlier = page(index + 1) != nil
        let total = days.reduce(0) { $0 + $1.count }

        return VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            SectionHeader(title: "Activity") {
                HStack(spacing: 10) {
                    Text(total > 0 ? "\(total) reviews" : "")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                    // Only once there is a year before this one.
                    if hasEarlier || index > 0 {
                        PageArrows(earlier: "Previous Year", later: "Next Year", hasEarlier: hasEarlier, hasLater: index > 0) { step in
                            activityPage = max(0, index - step)
                        }
                    }
                }
            }

            ActivityCalendar(days: days)
                .cardSurface()
        }
    }

    // MARK: - Difficult words

    private var difficult: [DifficultWord] {
        snapshot.difficult
    }

    private var difficultWords: some View {
        VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            SectionHeader(title: "Hard to Remember") {
                Button("See All") { router.showHardWords() }
                    .buttonStyle(.link)
                    .font(.caption)
            }

            GroupedRows {
                ForEach(Array(difficult.enumerated()), id: \.element.id) { index, word in
                    GroupedRow(showsDivider: index < difficult.count - 1) {
                        HoverRow {
                            router.editWord(word.entry.id)
                        } content: {
                            HStack(spacing: 12) {
                                Text(word.entry.term)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text(word.entry.meaning)
                                    .foregroundStyle(Palette.secondaryText)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                // Past a certain number of lapses the schedule
                                // is not the thing at fault. No algorithm
                                // rescues a card that asks the wrong question;
                                // the row already opens the editor.
                                if word.needsAttention {
                                    Text("needs a better card")
                                        .font(.caption)
                                        .foregroundStyle(Palette.secondaryText)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Palette.subtleFill, in: .capsule)
                                }

                                Text("forgotten \(word.lapses)×")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.secondaryText)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Across languages

    private var languages: some View {
        let totals = snapshot.totals

        return VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            SectionHeader("All Languages")

            GroupedRows {
                ForEach(Array(totals.enumerated()), id: \.element.id) { index, total in
                    GroupedRow(showsDivider: index < totals.count - 1) {
                        HoverRow {
                            router.profileID = total.profile.id
                        } content: {
                            HStack(spacing: 10) {
                                Text(total.profile.flag)
                                Text(total.profile.displayName)
                                    .font(.body.weight(total.profile.id == profile.id ? .medium : .regular))
                                    .lineLimit(1)

                                Text("\(total.words) words · \(total.known) known")
                                    .font(.callout)
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.secondaryText)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                if total.due > 0 {
                                    Text("\(total.due) due")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(Palette.secondaryText)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A row that can be clicked, and says so by lifting a little under the pointer.
///
/// Hover is a whisper: the row brightens by a fill nobody would notice on its
/// own, which is the difference between an interface that is alive and one that
/// is shouting.
struct HoverRow<Content: View>: View {
    var action: () -> Void
    @ViewBuilder var content: Content

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background {
            RoundedRectangle(cornerRadius: Metrics.smallRadius, style: .continuous)
                .fill(Palette.selection.opacity(isHovering ? 0.06 : 0))
                .padding(.horizontal, -6)
                .padding(.vertical, -4)
        }
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .onHover { isHovering = $0 }
    }
}

/// Six small flakes flying out of the streak's icon and melting away, as
/// `progress` goes from 0 to 1.
struct FrostBurst: View, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack {
            ForEach(0..<6, id: \.self) { index in
                let angle = Angle.degrees(Double(index) * 60 - 90)
                Image(systemName: "snowflake")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Palette.frozen)
                    .rotationEffect(.degrees(Double(progress) * 120))
                    .scaleEffect(0.6 + 0.6 * progress)
                    .offset(x: cos(angle.radians) * 30 * progress, y: sin(angle.radians) * 30 * progress)
                    .opacity(progress < 1 ? Double(1 - progress) : 0)
            }
        }
        .allowsHitTesting(false)
    }
}

