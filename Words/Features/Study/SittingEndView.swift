import SwiftUI

/// The end of a sitting (F52, stage 25i5, DECISIONS 218): Wordy pleased, how
/// much was remembered, the streak, one Done and a quiet way to go on.
///
/// The most frequent end in the app, so it is a moment of its own rather than
/// the system's "nothing here" view. Wordy's face is happy whenever something
/// was answered; words come only on an occasion (`SittingCheer`).
struct SittingEndView: View {
    let session: StudySession
    let profile: LanguageProfile
    let deck: Deck?
    let showsWordy: Bool
    let done: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(AppClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(AppSettings.self) private var settings

    /// Worked out once, as the end appears: the line is remembered as said,
    /// and must not be said again by the screen being drawn twice.
    @State private var summary: SittingSummary?
    @State private var line: String?
    @State private var wordy = WordyDriver()

    private var mode: StudyMode { session.mode }

    var body: some View {
        VStack(spacing: 0) {
            content
                .padding(.horizontal, Metrics.Space.xl)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            finishBar
        }
        .task { prepare() }
    }

    private func prepare() {
        guard summary == nil else { return }
        let now = Date.now
        let made = session.summary(asOf: now)
        let cheers = CheerMemoryStore.live
        let libraryID = store.library.libraryID
        if let said = SittingCheer.line(for: made, memory: cheers.memory(for: libraryID), asOf: now) {
            line = said.line
            cheers.save(said.memory, for: libraryID)
        }
        summary = made
        if made.answered > 0 { wordy.react(.happy) }
    }

    // MARK: - What it came to

    @ViewBuilder
    private var content: some View {
        if let summary {
            VStack(spacing: Metrics.Space.m) {
                if showsWordy {
                    WordyView(state: wordy.state, size: 76)
                        .accessibilityHidden(true)
                        .contextMenu {
                            Button("Hide Wordy") {
                                withAnimation(.smooth(duration: 0.45)) { settings.showsWordyInSittings = false }
                            }
                        }
                }

                VStack(spacing: Metrics.Space.s) {
                    Text(title(summary))
                        .font(.title2.weight(.semibold))

                    if let line {
                        cheer(line)
                    }
                }

                if summary.answered > 0 {
                    HStack(alignment: .top, spacing: 28) {
                        if summary.reviewed > 0 {
                            figure(
                                String(localized: "\(summary.remembered) of \(summary.reviewed)"),
                                label: String(localized: "Remembered")
                            )
                        }
                        if summary.newWords > 0 {
                            figure("\(summary.newWords)", label: String(localized: "New words"))
                        }
                        if summary.streak > 0 {
                            figure(
                                String(localized: "\(summary.streak) days"),
                                label: summary.opensDay ? String(localized: "Streak · +1 today") : String(localized: "Streak")
                            )
                        }
                    }
                    .padding(.top, Metrics.Space.xs)
                }

                Text(nextLine(summary))
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
            // Wordy hidden or not, the whole block sits a little above the
            // middle: the bar below takes the rest.
            .padding(.bottom, Metrics.Space.l)
        }
    }

    private func title(_ summary: SittingSummary) -> String {
        if summary.answered == 0 {
            return mode.isPractice ? String(localized: "Nothing to Practice") : String(localized: "Nothing Was Due")
        }
        return mode.isPractice ? String(localized: "Practice Finished") : String(localized: "Session Complete")
    }

    private func nextLine(_ summary: SittingSummary) -> String {
        if mode.isPractice {
            return summary.answered == 0 && mode == .practiceToday
                ? String(localized: "Nothing has been reviewed today yet.")
                : String(localized: "Nothing was rescheduled.")
        }
        return DueText.sentence(
            nextDue: store.library.nextDueDate(for: profile.id, deckID: deck?.id, after: .now),
            now: .now
        )
    }

    /// Wordy's words, in a small bubble under the title — or a plain line
    /// when Wordy is hidden.
    @ViewBuilder
    private func cheer(_ line: String) -> some View {
        if showsWordy {
            Text(line)
                .font(.callout)
                .padding(.horizontal, Metrics.Space.m)
                .padding(.vertical, 5)
                .background(Palette.subtleFill, in: .rect(cornerRadius: Metrics.Radius.l))
        } else {
            Text(line)
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
        }
    }

    private func figure(_ value: String, label: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(label), \(value)"))
    }

    // MARK: - Done, or more

    /// Where the answer buttons were: the hand and the eye are already there.
    private var finishBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: Metrics.Space.s) {
                // The same ways on as Home's "Practice" once the day is done.
                // Grey beside the blue Done: one blue button on the sheet.
                Menu("Practice More") {
                    StudyMenuContent(profile: profile, deck: deck, store: store, router: router, clock: clock, offersDecks: false)
                }
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .fixedSize()

                Button("Done", action: done)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }

            Text("Return to finish")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
        .padding(.horizontal, Metrics.cardPadding)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        // Esc closes the sheet too, as it did from the header's button.
        .background {
            Button("Done", action: done)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}
