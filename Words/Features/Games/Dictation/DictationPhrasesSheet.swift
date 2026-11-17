import SwiftUI

/// Wordy writes new phrases for the dictation, from the learner's own words
/// and at their level. A card with the list: read it, Apply, and Undo while
/// the sheet is open. Nothing is added before Apply (stage 20b3).
struct DictationPhrasesSheet: View {
    let profile: LanguageProfile
    let store: DictationStore

    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @Environment(AIHub.self) private var ai
    @Environment(MemoryStore.self) private var memory

    private enum Stage: Equatable {
        case idle
        case writing
        case proposed([DictationSentence])
        case applied([UUID])
        case failed(String)
    }

    @State private var stage = Stage.idle
    @State private var level = LearnerLevel.a2
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "New Phrases from Wordy", subtitle: "\(profile.languagePair)")

            Form {
                Section {
                    Picker("Level", selection: $level) {
                        ForEach(LearnerLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .disabled(stage == .writing)
                } footer: {
                    Text("Wordy builds \(DictationPhrases.count) sentences on your own words. Nothing is added until you apply it.")
                }

                Section { content }
            }
            .formStyle(.grouped)

            Divider()
            footer
        }
        .frame(width: 520, height: 560)
        .onAppear {
            let facts = memory.facts(for: profile.id).map(\.text)
            if let known = DictationPhrases.level(in: facts) { level = known }
        }
        .onDisappear { task?.cancel() }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .idle:
            Text("Choose the level and ask.")
                .foregroundStyle(Palette.tertiaryText)
        case .writing:
            HStack(spacing: 10) {
                ThinkingDots()
                Text("Wordy is writing…").foregroundStyle(Palette.secondaryText)
            }
        case .proposed(let sentences):
            ForEach(sentences) { sentence in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(sentence.text)
                        WordyMark(fields: [.example])
                    }
                    if !sentence.meaning.isEmpty {
                        Text(sentence.meaning).font(.caption).foregroundStyle(Palette.secondaryText)
                    }
                }
            }
        case .applied(let ids):
            Label { Text("Added \(ids.count) sentences to the dictation") } icon: { Image(systemName: "checkmark.circle") }
                .foregroundStyle(Palette.secondaryText)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(Palette.secondaryText)
        }
    }

    private var footer: some View {
        HStack {
            switch stage {
            case .proposed(let sentences):
                Button("Not Now") { stage = .idle }
                Spacer()
                Button("Apply \(sentences.count)") { apply(sentences) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case .applied(let ids):
                Button("Undo") {
                    store.remove(sentences: Set(ids))
                    stage = .idle
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            case .writing:
                Button("Stop") {
                    task?.cancel()
                    stage = .idle
                }
                Spacer()
            case .idle, .failed:
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Ask Wordy") { ask() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(ai.engine.readiness != .ready)
                    .help(ai.engine.readiness == .ready ? "" : "Choose an AI in Settings first.")
            }
        }
        .padding(Metrics.cardPadding)
    }

    private func apply(_ sentences: [DictationSentence]) {
        stage = .applied(store.addSentences(sentences))
    }

    private func ask() {
        stage = .writing
        let engine = ai.engine
        let words = library.library.entries(in: profile.id)
            .sorted { $0.createdAt > $1.createdAt }
            .map(\.term)
        let level = level
        let profile = profile
        let existing = store.progress.sentences
        task = Task {
            do {
                let worker = engine.makeSession(instructions: DictationPhrases.instructions(for: profile), tools: [])
                let answer = try await worker.respond(
                    AIPrompt(text: DictationPhrases.request(level: level, words: words, profile: profile)),
                    options: AIOptions(temperature: 0.6, maximumTokens: 1200)
                )
                switch DictationPhrases.proposal(from: answer, existing: existing) {
                case .success(let sentences): stage = .proposed(sentences)
                case .failure(let problem): stage = .failed(problem.message)
                }
            } catch is CancellationError {
                return
            } catch {
                stage = .failed(String(localized: "Wordy couldn’t answer just now. Try again, or try another model."))
            }
        }
    }
}
