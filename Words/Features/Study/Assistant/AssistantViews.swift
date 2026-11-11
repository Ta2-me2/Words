import AppKit
import SwiftUI

/// The button beside the card that opens the assistant.
///
/// Wordy itself, small. What it shows comes from the conversation when there
/// is one, and from the engine alone before it (`WordyLayer(readiness:)`).
struct AssistantButton: View {
    var layer: WordyLayer = .idle
    let action: () -> Void

    @State private var isHovering = false
    @State private var wordy = WordyDriver()

    var body: some View {
        Button(action: action) {
            WordyView(state: wordy.state, size: 24)
                .padding(3)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovering ? 1.1 : 1)
        .animation(.spring(duration: 0.3, bounce: 0.4), value: isHovering)
        .onHover { isHovering = $0 }
        .onChange(of: layer, initial: true) { _, new in wordy.update(layer: new) }
        .help("Ask about this card")
        .accessibilityLabel("Ask about this card")
    }
}

/// The small window the assistant talks in.
struct AssistantPanel: View {
    let assistant: CardAssistant
    let readiness: AIReadiness
    /// Other AIs that could answer, offered under an error. The learner picks
    /// one; the panel never switches by itself (С16).
    var alternatives: [AIAlternative] = []
    var answerWith: (AIAlternative) -> Void = { _ in }

    @State private var draft = ""
    @State private var wordy = WordyDriver()
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            switch readiness {
            case .ready:
                conversation
                if assistant.failure != nil, !assistant.isResponding, !alternatives.isEmpty {
                    Divider()
                    otherAIs
                }
                Divider()
                composer
            case .turnedOff:
                unavailable(
                    title: "Apple Intelligence is turned off",
                    message: "Turn it on in System Settings to ask about your cards.",
                    opensSettings: true
                )
            case .preparing:
                unavailable(
                    title: "Apple Intelligence is getting ready",
                    message: "Its model is still being prepared on this Mac. Try again in a few minutes.",
                    opensSettings: false
                )
            case .unsupported:
                unavailable(
                    title: "Not available on this Mac",
                    message: "This Mac can’t run the companion.",
                    opensSettings: false
                )
            case .retired(let name):
                unavailable(
                    title: "\(name) is no longer supported",
                    message: "Choose a new model in Settings, or Apple Intelligence there.",
                    opensSettings: false,
                    opensAppSettings: true
                )
            case .notInstalled(let name):
                unavailable(
                    title: "\(name) isn’t installed",
                    message: "Install it in Settings, or choose Apple Intelligence there.",
                    opensSettings: false,
                    opensAppSettings: true
                )
            case .needsSetup(let name):
                unavailable(
                    title: "\(name) isn’t set up",
                    message: "Add its address, key and model in Settings, or choose another AI there.",
                    opensSettings: false,
                    opensAppSettings: true
                )
            }
        }
        .frame(width: 380, height: 470)
        .onChange(of: assistant.wordyLayer, initial: true) { _, new in wordy.update(layer: new) }
        .onAppear {
            assistant.prewarm()
            isTyping = true
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            WordyView(state: wordy.state, size: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text("Ask about this card")
                    .font(.headline)
                Text(assistant.sourceLabel)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
            }

            Spacer(minLength: 8)

            if !assistant.messages.isEmpty {
                Button("Start Over", systemImage: "arrow.counterclockwise") {
                    assistant.startOver()
                    isTyping = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.secondaryText)
                .help("Start a new conversation about this card")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - The conversation

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if assistant.messages.isEmpty {
                        introduction
                    }

                    ForEach(assistant.messages) { message in
                        bubble(message)
                            .id(message.id)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: assistant.messages.last?.text) {
                guard let last = assistant.messages.last else { return }
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Anything about this card — the word, the sentence, the grammar. Ask in any language.")
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(assistant.suggestions, id: \.self) { question in
                    Button {
                        assistant.ask(question)
                    } label: {
                        Text(question)
                            .font(.callout)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Palette.subtleFill, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func bubble(_ message: CardAssistant.Message) -> some View {
        if message.isLearner {
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    Spacer(minLength: 40)
                    Text(message.text)
                        .font(.callout)
                        .textSelection(.enabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Palette.selection.opacity(0.18), in: .rect(cornerRadius: 12, style: .continuous))
                }

                // Said by the app, from the library itself, whatever the
                // answer below it says.
                ForEach(message.libraryWords, id: \.self) { word in
                    Label {
                        Text("In your library: **\(word.word)** — \(word.meaning) · \(AssistantText.status(of: word))")
                    } icon: {
                        Image(systemName: "books.vertical")
                    }
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(2)
                }
            }
        } else if message.text.isEmpty {
            HStack(spacing: 6) {
                avatar(.forAnswerRow(text: message.text, isProblem: false))
                Text("Thinking…")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
            }
        } else if message.isProblem {
            HStack(alignment: .top, spacing: 6) {
                avatar(.forAnswerRow(text: message.text, isProblem: true))
                Text(message.text)
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            HStack(alignment: .top, spacing: 6) {
                avatar(.forAnswerRow(text: message.text, isProblem: false))
                Text(Self.formatted(message.text))
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Wordy beside a row it wrote. Drawn still: a chat has many rows, and the
    /// one that moves is in the header.
    private func avatar(_ state: WordyState) -> some View {
        WordyView(state: state, size: 18, still: true)
    }

    /// The model writes Markdown — bold words, italic sentences, lists. The
    /// inline part is drawn; line breaks are kept as they came.
    private static func formatted(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    /// Under an error: the AIs that could answer instead, asked about the
    /// same question.
    private var otherAIs: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(alternatives, id: \.choice) { alternative in
                Button(AIText.answerWith(alternative.title), systemImage: "arrow.triangle.2.circlepath") {
                    answerWith(alternative)
                }
                .buttonStyle(.link)
                .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - Asking

    private var composer: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask anything, in any language", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .lineLimit(1...4)
                    .focused($isTyping)
                    .onSubmit(send)

                if assistant.isResponding {
                    Button("Stop", systemImage: "stop.circle.fill") { assistant.stop() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .font(.title2)
                        .foregroundStyle(Palette.secondaryText)
                        .help("Stop the answer")
                } else {
                    Button("Ask", systemImage: "arrow.up.circle.fill", action: send)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .font(.title2)
                        .foregroundStyle(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Palette.tertiaryText : Palette.selection)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Ask")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Palette.card, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Palette.separator)
            }

            Text("Written by \(assistant.modelName), which can make mistakes.")
                .font(.caption2)
                .foregroundStyle(Palette.tertiaryText)
        }
        .padding(10)
    }

    private func send() {
        let question = draft
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !assistant.isResponding else { return }
        draft = ""
        assistant.ask(question)
    }

    // MARK: - Not available

    private func unavailable(
        title: String,
        message: String,
        opensSettings: Bool,
        opensAppSettings: Bool = false
    ) -> some View {
        VStack(spacing: 10) {
            Spacer()
            WordyView(state: .noModel, size: 48)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
                .multilineTextAlignment(.center)
            if opensSettings, let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") {
                Button("Open System Settings") { NSWorkspace.shared.open(url) }
                    .padding(.top, 4)
            }
            if opensAppSettings {
                SettingsLink { Text("Open Settings") }
                    .padding(.top, 4)
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}
