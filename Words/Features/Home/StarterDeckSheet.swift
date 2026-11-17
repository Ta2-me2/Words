import SwiftUI

/// The first deck, written by Wordy: choose a level, read what it proposes,
/// Apply — and Undo while the sheet is still open (F32, С8').
///
/// The words go the way every change of Wordy's goes (`WordyChanges`), so a
/// word already in the library is never added twice and every field Wordy
/// wrote is marked as his.
struct StarterDeckSheet: View {
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(AIHub.self) private var ai
    @Environment(\.dismiss) private var dismiss

    @State private var level: LearnerLevel = .a1
    @State private var goal: String?
    @State private var phase: Phase = .asking
    @State private var writing: Task<Void, Never>?
    @State private var showsAll = false

    private enum Phase {
        case asking
        case writing
        case proposed(WordyProposal)
        case applied(WordyReceipt, count: Int)
        case undone
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "A First Deck from Wordy",
                subtitle: "\(StarterDeck.wordCount) \(profile.displayName) words for your level. Nothing is added until you say so."
            )

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(Metrics.cardPadding)

            Divider()

            SheetActions { actions }
        }
        .frame(width: 480, height: 460)
        .task {
            if let kept = StartProgress.live.answers(for: profile.id) {
                level = kept.level
                goal = kept.goal
            }
        }
        .onDisappear { writing?.cancel() }
    }

    // MARK: - What is shown

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .asking:
            asking(problem: nil)

        case .failed(let message):
            asking(problem: message)

        case .writing:
            VStack(spacing: 14) {
                WordyBadge(layer: .thinking, size: 72)
                Text("Wordy is choosing your words…")
                    .foregroundStyle(Palette.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .proposed(let proposal):
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(WordyCard.sections(for: proposal, in: store.library), id: \.title) { section in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(section.title)
                                .font(.callout.weight(.semibold))
                            let rows = showsAll ? section.rows : Array(section.rows.prefix(WordyCard.shortRows))
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                                Text(row)
                                    .font(.callout)
                                    .lineLimit(2)
                                    .padding(.leading, 8)
                            }
                            if !showsAll, section.rows.count > WordyCard.shortRows {
                                Button("Show all \(section.rows.count)") { showsAll = true }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                    .padding(.leading, 8)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .applied(_, let count):
            result(
                symbol: "checkmark.circle",
                text: "\(count) words added to “\(StarterDeck.deckName)”."
            )

        case .undone:
            result(symbol: "arrow.uturn.backward.circle", text: "Taken back. Nothing was added.")
        }
    }

    private func asking(problem: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Your level", selection: $level) {
                ForEach(LearnerLevel.allCases) { level in
                    Text(level.title).tag(level)
                }
            }
            .fixedSize()

            Text(goal.map { "Wordy will choose words useful for \($0)." }
                ?? "Wordy will choose the most common words of that level.")
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)

            Text("Written by \(ai.engine.name), \(ai.engine.place). Words you already have are left out.")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)

            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func result(symbol: String, text: LocalizedStringResource) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Palette.secondaryText)
            Text(text)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Buttons

    @ViewBuilder
    private var actions: some View {
        switch phase {
        case .asking, .failed:
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Ask Wordy") { write() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(ai.engine.readiness != .ready)

        case .writing:
            Button("Stop", role: .cancel) {
                writing?.cancel()
                phase = .asking
            }
            .keyboardShortcut(.cancelAction)

        case .proposed(let proposal):
            Button("Not now", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Try Again") { write() }
            Button("Apply") { apply(proposal) }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)

        case .applied(let receipt, _):
            Button("Undo") {
                store.undoWordy(receipt)
                phase = .undone
            }
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)

        case .undone:
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Doing it

    private func write() {
        writing?.cancel()
        showsAll = false
        phase = .writing
        let engine = ai.engine
        let level = level, goal = goal, profile = profile
        let existing = store.library.entries(in: profile.id)

        writing = Task {
            do {
                let session = engine.makeSession(instructions: StarterDeck.instructions(for: profile), tools: [])
                let answer = try await StarterDeck.write(
                    level: level, goal: goal, profile: profile, existing: existing, with: session)
                switch StarterDeck.proposal(from: answer, profile: profile, in: store.library) {
                case .success(let proposal): phase = .proposed(proposal)
                case .failure(let problem): phase = .failed(problem.message)
                }
            } catch is CancellationError {
                // Stop was pressed, or the sheet closed.
            } catch let failure as AIFailure {
                phase = .failed(AIText.chatProblem(
                    failure, engineName: engine.name, learning: LanguageCatalog.name(for: profile.learningCode)))
            } catch {
                phase = .failed(String(localized: "Wordy couldn’t write the list. Try again."))
            }
        }
    }

    private func apply(_ proposal: WordyProposal) {
        switch store.applyWordy(proposal) {
        case .success(let receipt): phase = .applied(receipt, count: proposal.newEntries.count)
        case .failure(let refusal): phase = .failed(refusal.explanation)
        }
    }
}
