import AppKit
import SwiftUI

/// "Getting Started" on Home (F32): the first steps as rows, each with the
/// button that takes you there and a way to say "not for me".
///
/// A row leaves on its own once its step is done — nothing has to be ticked —
/// and the block leaves with its last row. Which rows are left is
/// `StartBlock.remaining`; this view only finds out the facts and draws.
struct StartBlockView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(AIHub.self) private var ai
    @Environment(CompanionInstaller.self) private var installer
    @Environment(\.openSettings) private var openSettings

    /// What was last read about this library and the browsers. Owned by Home:
    /// while the block has no rows it draws no view at all, and a view that is
    /// not there cannot be the one that asks.
    @Binding var reading: Reading

    /// Which cards are hidden and whether a browser is connected: the two
    /// facts that live outside the library.
    struct Reading: Equatable {
        var hidden: Set<StartStep> = []
        var browserConnected = true
        var introduced = true

        static func current(for libraryID: UUID) -> Reading {
            Reading(
                hidden: StartProgress.live.hidden(for: libraryID),
                browserConnected: BrowserConnection.isAnyConnected(bridge: BrowserConnection.bridgeURL()),
                introduced: StartProgress.live.isIntroduced(libraryID)
            )
        }
    }

    private var libraryID: UUID { store.library.libraryID }

    private var remaining: [StartStep] {
        let facts = StartFacts(
            library: store.library,
            readiness: ai.engine.readiness,
            introduced: reading.introduced,
            browserConnected: reading.browserConnected
        )
        return StartBlock.remaining(hidden: reading.hidden, facts: facts)
    }

    var body: some View {
        let steps = remaining

        Group {
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
                    SectionHeader("Getting Started")

                    GroupedRows {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            GroupedRow(showsDivider: index < steps.count - 1) {
                                row(for: step, isFirst: index == 0)
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func hide(_ step: StartStep) {
        StartProgress.live.hide(step, for: libraryID)
        // One animation for the whole page, so the blocks below move up
        // together with the row that leaves.
        withAnimation(.easeOut(duration: 0.25)) { reading.hidden.insert(step) }
    }

    private func showSettings(_ tab: AppSettings.SettingsTab) {
        settings.settingsTab = tab
        openSettings()
    }

    // MARK: - A row

    private func row(for step: StartStep, isFirst: Bool) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol(for: step))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.selection)
                .frame(width: 34, height: 34)
                .background(Palette.selection.opacity(0.12), in: .rect(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(title(for: step))
                    .font(.body.weight(.medium))
                Text(detail(for: step))
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            actions(for: step, isFirst: isFirst)

            Button("Hide") { hide(step) }
                .buttonStyle(.link)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
                .help("Don’t show this step again")
        }
        .padding(.vertical, 2)
    }

    /// The step at the top is the one to do next, and its button says so.
    @ViewBuilder
    private func actions(for step: StartStep, isFirst: Bool) -> some View {
        switch step {
        case .words:
            HStack(spacing: 8) {
                lead(isFirst, "Add a Word") { router.newWord() }
                Button("Ask Wordy…") {
                    if let id = router.profileID { router.sheet = .starterDeck(profileID: id) }
                }
                .disabled(ai.engine.readiness != .ready)
                .help(ai.engine.readiness == .ready
                    ? "Wordy writes a first deck of \(StarterDeck.wordCount) words for your level"
                    : "Choose an AI first, and Wordy can write your first deck")
                Button("From Anki") { router.addWords(.anki) }
                Button("From Words") { router.addWords(.package) }
                    .help("A .wordspack file from another copy of Words")
            }
        case .ai:
            lead(isFirst, "Choose AI…") { showSettings(.ai) }
        case .introduction:
            lead(isFirst, "Introduce Yourself…") {
                if let id = router.profileID { router.sheet = .introduction(profileID: id) }
            }
        case .browser:
            lead(isFirst, "Connect Browser…") { showSettings(.general) }
        }
    }

    @ViewBuilder
    private func lead(_ isFirst: Bool, _ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        if isFirst {
            Button(action: action) { Text(title) }.buttonStyle(.borderedProminent)
        } else {
            Button(action: action) { Text(title) }
        }
    }

    // MARK: - Words

    private func symbol(for step: StartStep) -> String {
        switch step {
        case .words: "plus"
        case .ai: "sparkles"
        case .introduction: "person.crop.circle"
        case .browser: "macwindow.on.rectangle"
        }
    }

    private func title(for step: StartStep) -> LocalizedStringResource {
        switch step {
        case .words: "Add your first words"
        case .ai: "Choose an AI for Wordy"
        case .introduction: "Tell Wordy about yourself"
        case .browser: "Connect Words EX"
        }
    }

    private func detail(for step: StartStep) -> LocalizedStringResource {
        switch step {
        case .words:
            return "Type one, let Wordy write a first deck, or bring one from Anki or another copy of Words."
        case .ai:
            guard let model = installer.recommended else { return "Wordy answers questions about a card." }
            return "Wordy answers questions about a card. Recommended for this Mac: \(model.name)."
        case .introduction:
            return "Your goal, your level and how long you have a day. It sets how many new words a day."
        case .browser:
            return "Words from series in your browser arrive in Words on their own."
        }
    }
}
