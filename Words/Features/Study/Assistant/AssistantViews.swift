import AppKit
import SwiftUI

/// Wordy, the button that opens the chat about the card and — once it is
/// open — closes it again.
///
/// The same size beside the card and at the top of the chat, where it rolls
/// out to. What it shows comes from the conversation when there is one, and
/// from the engine alone before it (`WordyLayer(readiness:)`).
struct AssistantButton: View {
    var layer: WordyLayer = .idle
    var size: CGFloat = ChatWindowPlacement.wordyIconSize
    /// The model's name, for the tooltip: the chat itself carries no caption.
    var modelName: String?
    /// What the chat is about, for the tooltip: "card", "phrase".
    var subject = "card"
    /// A reaction the screen asks of Wordy (the dictation's cheer).
    var reaction: WordyReaction?
    /// Set once there is a conversation to throw away; offered on right click
    /// so the chat needs no button for it.
    var startOver: (() -> Void)?
    /// Hides Wordy in the sitting; offered on right click.
    var hide: (() -> Void)?
    let action: () -> Void

    @State private var isHovering = false
    @State private var wordy = WordyDriver()
    @Environment(\.wordyHovers) private var hovers

    var body: some View {
        Button(action: action) {
            WordyView(state: wordy.state, size: size)
                .padding(3)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovering && hovers ? 1.1 : 1)
        .animation(.spring(duration: 0.3, bounce: 0.4), value: isHovering && hovers)
        .onHover { isHovering = $0 }
        .onChange(of: layer, initial: true) { _, new in wordy.update(layer: new) }
        .onChange(of: reaction) { _, new in
            if let new { wordy.react(new.state) }
        }
        .contextMenu {
            if let startOver {
                Button("Start a New Conversation", action: startOver)
            }
            if let hide {
                Button("Hide Wordy", action: hide)
            }
        }
        .help(modelName.map { "Ask about this \(subject) · \($0), which can make mistakes" } ?? "Ask about this \(subject)")
        .accessibilityLabel("Ask about this \(subject)")
    }
}

/// Wordy above the chat, following the conversation as it goes: thinking while
/// an answer is awaited, talking while it arrives, an error when it failed.
/// Pressing it closes the chat; its context menu starts the conversation over.
struct ChatWordy: View {
    let assistant: CardAssistant
    var hide: (() -> Void)?
    let action: () -> Void

    var body: some View {
        AssistantButton(
            layer: assistant.wordyLayer,
            size: ChatWordy.size,
            modelName: assistant.modelName,
            startOver: { assistant.startOver() },
            hide: hide,
            action: action
        )
    }

    /// The same as the button beside the card: Wordy does not change size on
    /// its way out.
    static let size: CGFloat = ChatWindowPlacement.wordyIconSize
}

/// The chat under Wordy, in its own window beside the sheet: one pane of glass
/// with the conversation and one line to type in. Nothing else — no title, no
/// captions, no buttons beyond the one that sends and the one that stops.
///
/// It is as tall as what it holds, up to `maxHeight`; past that the
/// conversation scrolls.
struct AssistantPanel: View {
    let assistant: CardAssistant
    let readiness: AIReadiness
    /// Other AIs that could answer, offered under an error. The learner picks
    /// one; the panel never switches by itself (С16).
    var alternatives: [AIAlternative] = []
    var answerWith: (AIAlternative) -> Void = { _ in }
    /// The tallest the glass may be.
    var maxHeight: CGFloat = 480
    /// Esc in the field: the keyboard goes back to the card, the chat stays.
    var returnKeys: () -> Void = {}
    /// Offered under each answer of Wordy's, in the Chats section: puts the
    /// answer on the card the chat is about; false when it could not.
    var saveAnswer: ((String, AnswerTarget) -> Bool)?
    /// Opens what a Start button under an answer promises (Wordy's tools).
    var start: ((WordyStart) -> Void)?
    /// The chat as a page of its own, the whole height of what holds it: no
    /// glass, the conversation fills it from the top and keeps scrolling to
    /// the newest line, the field at the bottom (Chats section).
    var fullPage = false

    /// On a page of its own (Chats), the conversation is one column at the
    /// reading measure — the text inside the 24-point margins is
    /// `Metrics.readableWidth` — with the field under it as wide (Д-021).
    static let pageColumn = Metrics.readableWidth + 48

    /// Where each answer has been put, so that the button says so.
    @State private var saved: [UUID: AnswerTarget] = [:]

    @State private var draft = ""
    /// The Think button (F47), shared by every chat.
    @AppStorage(CardAssistant.thinksKey) private var thinks = false
    /// Where the caret is in the field, so that ⇧Return breaks the line there.
    @State private var draftSelection: TextSelection?
    @FocusState private var isTyping: Bool
    /// The conversation's own height and everything under it, measured, so the
    /// scroll view is exactly as tall as its content until it has to scroll.
    @State private var conversationHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 44
    @State private var isAtBottom = true
    /// Whether new lines pull the view down: not once the learner has
    /// scrolled up to read.
    @State private var follows = true

    var body: some View {
        VStack(spacing: 0) {
            switch readiness {
            case .ready:
                conversation
                VStack(spacing: 0) {
                    if assistant.failure != nil, !assistant.isBusy, !alternatives.isEmpty {
                        otherAIs
                    }
                    composer
                }
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { footerHeight = $0 }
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
                    message: "This Mac can’t run this model.",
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
        .frame(maxWidth: .infinity, maxHeight: fullPage ? .infinity : nil)
        .modifier(PanelSurface(fullPage: fullPage))
        .animation(.smooth(duration: 0.3), value: conversationHeight)
        .onAppear { assistant.prewarm() }
        // The field is where the keyboard goes as the panel opens, and again
        // once a model that was still getting ready is (Chats: a new chat or
        // another one picked).
        .task(id: readiness == .ready) {
            guard readiness == .ready else { return }
            await takeKeyboard()
        }
    }

    /// A moment after the field is there, not as the panel appears: the
    /// click that opened the chat hands the keyboard to the chat list after
    /// that, and a field only just put in the window cannot take it yet.
    private func takeKeyboard() async {
        guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
        isTyping = true
    }

    // MARK: - The conversation

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: fullPage ? 18 : 12) {
                    if assistant.messages.isEmpty {
                        introduction
                    }

                    ForEach(assistant.messages) { message in
                        // What Wordy wrote down about the learner while
                        // answering, above the answer.
                        ForEach(assistant.memoryMarks.filter { $0.beforeMessageID == message.id }, id: \.factID) { mark in
                            if let fact = assistant.fact(for: mark) {
                                RememberedRow(assistant: assistant, mark: mark, fact: fact)
                            }
                        }
                        bubble(message)
                            .id(message.id)
                        // The place where the context was summarised, for good.
                        if assistant.isCompacting, message.id == assistant.compactingAfter {
                            compactingRow
                        }
                        ForEach(assistant.compactionMarks.filter { $0.afterMessageID == message.id }, id: \.date) { mark in
                            compactedRow(mark)
                        }
                    }

                    Color.clear.frame(height: 1).id(Self.endID)
                }
                .padding(.horizontal, fullPage ? 24 : 14)
                .padding(.top, fullPage ? 20 : 14)
                .padding(.bottom, fullPage ? 12 : 0)
                .frame(maxWidth: fullPage ? Self.pageColumn : .infinity, alignment: .leading)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { conversationHeight = $0 }
            }
            .frame(height: fullPage ? nil : min(conversationHeight, scrollLimit))
            .frame(maxHeight: fullPage ? .infinity : nil)
            // While everything fits, the glass grows downward and the top
            // stays put: new rows appear at the bottom as it lengthens.
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(fullPage ? .bottom : .top, for: .initialOffset)
            .scrollBounceBehavior(.basedOnSize)
            // Follows the newest line, until the learner scrolls away from the
            // bottom; reaching the bottom again, or asking, follows again.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 40
            } action: { _, atBottom in
                isAtBottom = atBottom
            }
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .interacting: follows = false
                case .idle: follows = isAtBottom
                default: break
                }
            }
            .onChange(of: assistant.messages.last?.text) { scrollToEnd(proxy) }
            .onChange(of: assistant.messages.count) {
                follows = true
                scrollToEnd(proxy)
            }
            .onChange(of: assistant.isCompacting) { scrollToEnd(proxy) }
            // The answer is typed out after it arrives: the view follows the
            // typing, not only the arrival.
            .onChange(of: conversationHeight) { scrollToEnd(proxy) }
            .task {
                // A chat opens at its end.
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(Self.endID, anchor: .bottom)
            }
        }
    }

    private static let endID = "end-of-conversation"

    /// Follows the newest line once the conversation no longer fits. Beside a
    /// card, only then: scrolling while the glass was still growing towards a
    /// new row pushed everything up for a moment, then back down.
    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        guard follows, fullPage || conversationHeight > scrollLimit else { return }
        proxy.scrollTo(Self.endID, anchor: .bottom)
    }

    /// While the model summarises the earlier part, as a line of the chat;
    /// it turns into `compactedRow` where it stands.
    private var compactingRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Summarising context…")
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
        }
    }

    private func compactedRow(_ mark: CompactionMark) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(Palette.subtleFill).frame(height: 1)
            Label(
                mark.savedTokens > 0
                    ? "Context summarised · saved ~\(ContextRing.short(mark.savedTokens)) tokens"
                    : "Context summarised",
                systemImage: "checkmark.circle"
            )
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize()
            Rectangle().fill(Palette.subtleFill).frame(height: 1)
        }
    }

    /// The tallest the conversation may be before it scrolls.
    private var scrollLimit: CGFloat { max(0, maxHeight - footerHeight) }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(assistant.suggestions, id: \.self) { question in
                Button {
                    assistant.ask(question)
                } label: {
                    Text(Self.title(ofSuggestion: question))
                        .font(.callout)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Palette.subtleFill, in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// A suggested question is asked in English, as the model always is
    /// (DECISIONS 177); its button says it from the String Catalog.
    private static func title(ofSuggestion question: String) -> String {
        switch question {
        case "Explain this phrase": String(localized: "Explain this phrase") // not UI: matches the English question
        case "Break down the grammar": String(localized: "Break down the grammar") // not UI: matches the English question
        case "Give me another example": String(localized: "Give me another example") // not UI: matches the English question
        case "Give me a hint": String(localized: "Give me a hint") // not UI: matches the English question
        case "What kind of word is it?": String(localized: "What kind of word is it?") // not UI: matches the English question
        case "Explain this word": String(localized: "Explain this word") // not UI: matches the English question
        case "Use it in a sentence": String(localized: "Use it in a sentence") // not UI: matches the English question
        case "Break down the example": String(localized: "Break down the example") // not UI: matches the English question
        case "Help me remember it": String(localized: "Help me remember it") // not UI: matches the English question
        default: question
        }
    }

    @ViewBuilder
    private func bubble(_ message: CardAssistant.Message) -> some View {
        if message.isLearner {
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .font(.callout)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Palette.selection.opacity(0.18), in: .rect(cornerRadius: 12, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if !message.thought.isEmpty {
                    ThoughtView(thought: message.thought, seconds: message.thoughtSeconds, isArriving: isArriving(message))
                }
                answer(message)
            }
        }
    }

    /// Whether `message` is the answer still coming.
    private func isArriving(_ message: CardAssistant.Message) -> Bool {
        assistant.isResponding && message.id == assistant.messages.last?.id
    }

    @ViewBuilder
    private func answer(_ message: CardAssistant.Message) -> some View {
        if message.text.isEmpty {
            // Wordy itself, above the glass, is the one that shows it thinking;
            // a model that shows its thoughts shows them instead.
            if !assistant.isCompacting, message.thought.isEmpty {
                Text("Thinking…")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
            }
        } else if message.isProblem {
            Text(message.text)
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                TypedText(text: message.text, isArriving: isArriving(message))
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if start != nil, let plan = assistant.starts[message.id],
                   !(assistant.isResponding && message.id == assistant.messages.last?.id) {
                    startButton(plan, for: message)
                }
                if WordyChangeCard.hasContent(assistant, message.id),
                   !(assistant.isResponding && message.id == assistant.messages.last?.id) {
                    WordyChangeCard(assistant: assistant, messageID: message.id)
                }
                if saveAnswer != nil, !(assistant.isResponding && message.id == assistant.messages.last?.id) {
                    saveButtons(for: message)
                }
            }
        }
    }

    @ViewBuilder
    private func startButton(_ plan: WordyStart, for message: CardAssistant.Message) -> some View {
        if assistant.startedIDs.contains(message.id) {
            Label("Started", systemImage: "checkmark")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        } else {
            Button(plan.buttonTitle, systemImage: "play.fill") {
                if let plan = assistant.start(message.id) { start?(plan) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    private func saveButtons(for message: CardAssistant.Message) -> some View {
        HStack(spacing: 12) {
            if let target = saved[message.id] {
                Label(target == .note ? "Added to the note" : "Set as the example", systemImage: "checkmark")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
            } else {
                Button("To Note", systemImage: "note.text") { save(message, as: .note) }
                    .help("Add this answer to the card’s note")
                Button("To Example", systemImage: "text.quote") { save(message, as: .example) }
                    .help("Make this answer the card’s example")
            }
        }
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
        .font(.caption)
        .foregroundStyle(Palette.secondaryText)
    }

    private func save(_ message: CardAssistant.Message, as target: AnswerTarget) {
        if saveAnswer?(message.text, target) == true { saved[message.id] = target }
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
        HStack(alignment: .center, spacing: 8) {
            TextField("Ask anything", text: $draft, selection: $draftSelection, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.callout)
                .lineLimit(1...4)
                .focused($isTyping)
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.contains(.shift) else { return .ignored }
                    breakLine()
                    return .handled
                }
                .onSubmit(send)
                .onExitCommand(perform: returnKeys)

            if assistant.canThink {
                thinkButton
            }

            if assistant.hasQuestion {
                ContextRing(
                    gauge: assistant.gauge,
                    canCompact: assistant.canCompact,
                    isCompacting: assistant.isCompacting,
                    problem: assistant.compactionProblem
                ) { assistant.compact() }
            }

            // Always there, so the field never changes: grey while there is
            // nothing to send, blue once there is; Stop while an answer comes.
            if assistant.isBusy {
                Button("Stop", systemImage: "stop.circle.fill") { assistant.stop() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(.title3)
                    .foregroundStyle(Palette.secondaryText)
                    .help("Stop the answer")
            } else {
                let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button("Ask", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(.title3)
                    .foregroundStyle(canSend ? Palette.selection : Palette.secondaryText.opacity(0.5))
                    .disabled(!canSend)
                    .animation(.easeOut(duration: 0.15), value: canSend)
                    .help("Ask")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
        // A field of its own on the glass — a faint fill and a thin rim, lit
        // from above as glass is — so what is being typed never reads as part
        // of the answer above it.
        .background(.white.opacity(0.05), in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.38), .white.opacity(0.10)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.black.opacity(0.06), lineWidth: 0.5)
                .padding(-0.5)
        }
        // Concentric with the glass round it: 22 − 8 = 14.
        .padding(8)
        .frame(maxWidth: fullPage ? Self.pageColumn + 24 : .infinity)
        .frame(maxWidth: .infinity)
        .padding(.bottom, fullPage ? 8 : 0)
    }

    /// Lets the model think before it answers (F47): only for a model that
    /// can, off until the learner turns it on, then remembered.
    private var thinkButton: some View {
        Button {
            thinks.toggle()
        } label: {
            Label("Think", systemImage: "brain")
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(thinks ? Palette.selection.opacity(0.18) : .clear, in: .capsule)
                .overlay { Capsule().strokeBorder(thinks ? Palette.selection.opacity(0.5) : Palette.separator, lineWidth: 0.75) }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(thinks ? Palette.selection : Palette.secondaryText)
        .animation(.easeOut(duration: 0.15), value: thinks)
        .help(thinks
              ? "The AI thinks before it answers: answers take longer and cost more. Click to turn off."
              : "Let the AI think before it answers")
        .accessibilityValue(thinks ? Text("On") : Text("Off"))
    }

    /// ⇧Return: a new line in the question instead of sending it, where the
    /// caret is (over the selection, if there is one).
    private func breakLine() {
        var range = draft.endIndex..<draft.endIndex
        if case .selection(let selected) = draftSelection?.indices { range = selected }
        let offset = draft.distance(from: draft.startIndex, to: range.lowerBound)
        draft.replaceSubrange(range, with: "\n")
        draftSelection = TextSelection(insertionPoint: draft.index(draft.startIndex, offsetBy: offset + 1))
    }

    private func send() {
        let question = draft
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !assistant.isBusy else { return }
        draft = ""
        assistant.ask(question)
    }

    // MARK: - Not available

    private func unavailable(
        title: LocalizedStringResource,
        message: LocalizedStringResource,
        opensSettings: Bool,
        opensAppSettings: Bool = false
    ) -> some View {
        VStack(spacing: 8) {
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
        }
        .padding(20)
        .frame(maxWidth: .infinity)
    }
}

extension EnvironmentValues {
    /// Whether Wordy's button grows under the pointer. Off while it flies.
    @Entry var wordyHovers = true
}

/// The glass beside a card; nothing at all when the chat is a page.
///
/// The window stands where the sketches put it (DECISIONS п. 127), often half
/// over the app's light window and half over a dark desktop. Bare glass let
/// that edge run through the answers and the field; a layer of the window's own
/// colour under them keeps the glass's rim, light and shadow and drops the
/// contrast behind the text (п. 211, В-004). Solid under Reduce Transparency.
private struct PanelSurface: ViewModifier {
    let fullPage: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// How much of the window's colour lies under the conversation.
    static let backing = 0.72

    func body(content: Content) -> some View {
        if fullPage {
            content
        } else {
            let shape = RoundedRectangle(cornerRadius: Metrics.Radius.xl, style: .continuous)
            content
                .background(
                    Color(nsColor: .windowBackgroundColor).opacity(reduceTransparency ? 1 : Self.backing),
                    in: shape
                )
                .glassEffect(.regular, in: shape)
        }
    }
}


/// "Wordy remembered something about you": a quiet line above the answer; a
/// click shows the fact and lets the learner correct or take it back.
private struct RememberedRow: View {
    let assistant: CardAssistant
    let mark: MemoryMark
    let fact: MemoryFact

    @State private var isOpen = false
    @State private var text = ""

    var body: some View {
        Button {
            text = fact.text
            isOpen = true
        } label: {
            HStack(spacing: 8) {
                Rectangle().fill(Palette.subtleFill).frame(height: 1)
                Label("Wordy remembered something about you", systemImage: "brain.head.profile")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize()
                Rectangle().fill(Palette.subtleFill).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Wordy remembered")
                    .font(.headline)
                TextField("Fact", text: $text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...5)
                    .frame(width: 280)
                HStack {
                    Button("Forget", role: .destructive) {
                        isOpen = false
                        assistant.forget(mark)
                    }
                    Spacer()
                    Button("Save") {
                        isOpen = false
                        assistant.edit(mark, text: text)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(WordyMemory.tidy(text).isEmpty || WordyMemory.tidy(text) == fact.text)
                }
            }
            .padding(14)
        }
    }
}
