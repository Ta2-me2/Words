import SwiftUI

/// The exercise itself: hear a phrase, type it back, see what was missed.
///
/// A sheet, like a review, because a sitting is a task with a beginning and an
/// end. The phrase is never written out. What is on screen is a box per word
/// with its shape underneath — how long it is and, unless the learner asked
/// for less, what it begins with — and everything is heard first; the eyes
/// only ever confirm.
struct DictationPlayView: View {
    let profile: LanguageProfile
    @Bindable var session: DictationSession
    let hint: DictationHint
    /// Whether there is a voice to slow down. A language macOS cannot read has
    /// only its recordings, and a recording plays at the speed it was made.
    let canSlowDown: Bool
    let speak: (DictationItem, Bool) -> Void
    let answered: (DictationItem, DictationResult, ReviewGrade, Double, Bool) -> Void
    /// What tomorrow asks for, said in words, for the end screen.
    let tomorrow: () -> String
    let finish: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var store
    @Environment(AppClock.self) private var clock
    @Environment(AIHub.self) private var ai
    @Environment(ChatStore.self) private var chats
    @Environment(MemoryStore.self) private var memory
    @Environment(CompanionInstaller.self) private var installer
    @Environment(Router.self) private var router

    /// Wordy's face where there is no chat to open (no AI to ask), and at the
    /// end of the sitting.
    @State private var wordy = WordyDriver()
    @State private var reaction: WordyReaction?
    @State private var reactionCount = 0
    @State private var tomorrowLine = ""

    /// What Wordy says after the phrase just marked, and how many phrases
    /// have gone by (for choosing between lines).
    @State private var line: String?
    @State private var phraseCount = 0

    /// Help Wordy gave for this phrase: the meaning while typing, the
    /// explanation of the mistakes once marked. Both need an AI to ask.
    @State private var meaningHint: String?
    @State private var explanation: String?
    @State private var isAskingModel = false

    /// Wordy's closing remark on the sitting; the model writes it when there
    /// is one to ask.
    @State private var summaryLine: String?
    @State private var isWritingSummary = false

    // The chat beside the phrase works as it does beside a card in a review
    // (`StudySessionView`): its own window, and Wordy flies out to it.
    @State private var assistant: CardAssistant?
    @State private var isAsking = false
    @State private var assistantReadiness: AIReadiness?
    @State private var chatWindow = WordyChatWindow()
    @State private var isWordyOut = false
    @State private var isTypingInChat = false
    @State private var wordyAnchor = ViewAnchor()
    @State private var headerAnchor = ViewAnchor()
    @State private var isShowingWordyMenu = false
    @State private var hidesAfterClosing = false
    @Namespace private var wordyNamespace

    /// The row of boxes being typed into, and which of them has the keyboard.
    @State private var boxes = WordBoxes()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if session.isFinished {
                summaryView
            } else if let item = session.item {
                phrase(item)
            } else {
                Spacer()
            }
        }
        .frame(width: Metrics.sessionWidth, height: Metrics.sessionHeight)
        .onAppear { begin() }
        .onChange(of: session.item?.key) {
            // The conversation belongs to the phrase and goes when it does;
            // it is kept in Chats.
            isAsking = false
            assistant = nil
            line = nil
            meaningHint = nil
            explanation = nil
            begin()
        }
        .onChange(of: session.phase) { assistant?.update(isRevealed: isMarked) }
        .onChange(of: isAsking) {
            showChat(isAsking)
            // The chat is shut: the keyboard goes back to the boxes.
            if !isAsking, case .typing = session.phase { Task { await takeTheKeyboard() } }
        }
        .onChange(of: assistant.map(ObjectIdentifier.init)) { refreshChat() }
        .onChange(of: assistantReadiness) { refreshChat() }
        .onChange(of: session.isFinished) {
            guard session.isFinished else { return }
            // A chat about the sitting is a new one, not the last phrase's.
            isAsking = false
            assistant = nil
            tomorrowLine = tomorrow()
            if let state = DictationWordy.reaction(to: session.summary) { react(state) }
        }
        .task { assistantReadiness = ai.engine.readiness }
        .task(id: session.isFinished) { await writeSummary() }
        .onDisappear {
            chatWindow.close(animated: false)
            // An installed model holds gigabytes while it is loaded; the
            // sitting is over.
            let engine = ai.engine
            Task { await engine.unload() }
        }
    }

    private var isMarked: Bool {
        if case .marked = session.phase { return true }
        return false
    }

    /// Wordy's face answers; the button beside the phrase and the plain
    /// Wordy are the same Wordy, so both are told.
    private func react(_ state: WordyState) {
        reactionCount += 1
        reaction = WordyReaction(state: state, id: reactionCount)
        wordy.react(state)
    }

    /// What is heard and typed. Wordy sits in the corner of it, the size it
    /// is beside a card in a review. The buttons follow the phrase rather
    /// than sitting in a bar at the bottom edge of the window (Д-030).
    private func phrase(_ item: DictationItem) -> some View {
        ScrollView {
            VStack(spacing: 26) {
                listen
                switch session.phase {
                case .typing:
                    typing
                case .marked(let result, _):
                    marked(result, item: item)
                }
                controls
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .padding(.horizontal, Metrics.cardPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { wordyCorner }
    }

    /// Wordy, as small as beside a card (`ChatWindowPlacement.wordyIconSize`):
    /// the button that opens the chat when there is an AI to ask, a plain
    /// Wordy when there is not. Right click hides it.
    @ViewBuilder
    private var wordyCorner: some View {
        if settings.showsWordyInSittings {
            Group {
                if let readiness = assistantReadiness, readiness != .unsupported {
                    AssistantButton(
                        layer: assistant?.wordyLayer ?? WordyLayer(readiness: readiness),
                        subject: session.isFinished ? "sitting" : "phrase",
                        reaction: reaction,
                        hide: hideWordy
                    ) {
                        openAssistant()
                    }
                    .background(ViewAnchor.Reader(anchor: wordyAnchor))
                    .environment(\.wordyHovers, !isWordyOut)
                    .opacity(isWordyOut ? 0 : 1)
                    .allowsHitTesting(!isWordyOut)
                    .wordyMatch(wordyNamespace)
                } else {
                    WordyView(state: wordy.state, size: ChatWindowPlacement.wordyIconSize)
                        .contextMenu {
                            Button("Hide Wordy") { setWordyShown(false) }
                        }
                }
            }
            .padding(10)
            .wordyTransition(scale: 0.3)
        }
    }

    private func setWordyShown(_ shown: Bool) {
        withAnimation(.smooth(duration: 0.45)) {
            settings.showsWordyInSittings = shown
        }
    }

    // MARK: - The chat

    /// The chat is about the phrase on screen, or, once the sitting is over,
    /// about the sitting.
    private func openAssistant() {
        assistantReadiness = ai.engine.readiness
        if assistant == nil {
            assistant = makeAssistant(for: session.item)
        } else if assistant?.engine !== ai.engine {
            assistant = makeAssistant(for: session.item, chat: assistant?.chatRecord)
        }
        isAsking.toggle()
    }

    private func makeAssistant(for item: DictationItem?, chat: Chat? = nil) -> CardAssistant {
        var brief = item.map(CardBrief.init(dictating:))
        brief?.isRevealed = isMarked
        let made = CardAssistant(
            entryID: item?.entryID,
            // The game keeps its own schedule: nothing said here moves a card's.
            learner: LearnerBrief(profile: profile, library: store.library, streakAsOf: clock.now, isPractice: true),
            card: brief,
            picture: nil,
            library: store.library.wordFacts(in: profile),
            languageCodes: [profile.learningCode, profile.nativeCode],
            engine: ai.engine,
            chat: chat ?? item.map { Chat.dictation(profile: profile, item: $0) }
                ?? Chat(origin: .dictation, profileID: profile.id, learningCode: profile.learningCode, nativeCode: profile.nativeCode),
            chats: chats,
            memory: memory,
            profileID: profile.id,
            trends: LearnerTrends.make(library: store.library, profile: profile, asOf: clock.now),
            actions: WordyToolSource(profileID: profile.id, store: store, now: { [clock] in clock.now })
        )
        if item == nil, chat == nil { made.addNote(DictationSummaryText.sittingNote(session.summary)) }
        return made
    }

    /// Opens the chat's window, with Wordy flying out to it, or closes it.
    private func showChat(_ show: Bool) {
        guard show else {
            chatWindow.close(animated: true)
            return
        }
        let flies = settings.showsWordyInSittings
        guard !chatWindow.isOpen,
              let anchor = (flies ? wordyAnchor : headerAnchor).view,
              let content = chatContent()
        else { return }
        chatWindow.keyChanged = { isTypingInChat = $0 }
        chatWindow.departed = { if flies { isWordyOut = true } }
        chatWindow.closed = {
            isWordyOut = false
            isAsking = false
            if hidesAfterClosing {
                hidesAfterClosing = false
                setWordyShown(false)
            }
        }
        chatWindow.open(from: anchor, flies: flies, wordy: content.wordy, chat: content.chat)
    }

    private func refreshChat() {
        guard chatWindow.isOpen, let content = chatContent() else { return }
        chatWindow.update(wordy: content.wordy, chat: content.chat)
    }

    private func chatContent() -> (wordy: AnyView, chat: AnyView)? {
        guard let assistant, let readiness = assistantReadiness else { return nil }
        let window = chatWindow
        let wordy = ChatWordy(assistant: assistant, hide: settings.showsWordyInSittings ? { hideWordy() } : nil) { isAsking = false }
        let chat = AssistantPanel(
            assistant: assistant,
            readiness: readiness,
            alternatives: AIAlternatives.live(besides: assistant.engine, installer: installer),
            answerWith: { answer(again: assistant, with: $0) },
            maxHeight: Metrics.sessionHeight - ChatWindowPlacement.wordySize - ChatWindowPlacement.wordyToChat,
            returnKeys: { window.returnKeys() },
            start: { plan in
                isAsking = false
                router.launch(plan)
            }
        )
        return (AnyView(wordy), AnyView(chat))
    }

    /// Under an error: another AI takes over this conversation and is asked
    /// again.
    private func answer(again old: CardAssistant, with alternative: AIAlternative) {
        let question = old.lastQuestion
        ai.select(alternative.choice)
        if alternative.choice == .api { ai.refresh() }
        assistantReadiness = ai.engine.readiness
        let fresh = makeAssistant(for: session.item, chat: old.chatRecord)
        assistant = fresh
        if let question, assistantReadiness == .ready { fresh.ask(question) }
    }

    /// Right click → Hide Wordy. With the chat open, Wordy flies home first.
    private func hideWordy() {
        if chatWindow.isOpen {
            hidesAfterClosing = true
            isAsking = false
        } else {
            setWordyShown(false)
        }
    }

    // MARK: - Help

    /// Wordy can be asked: its functions are not shown without an AI that
    /// can answer.
    private var canAsk: Bool { assistantReadiness == .ready }

    private func giveLetter() {
        if let index = session.giveLetter() { boxes.focus(index, caretAtEnd: true) }
    }

    private func giveWord() {
        if let index = session.giveWord() { boxes.focus(index, caretAtEnd: true) }
    }

    /// The translation the phrase already has, or one the model writes.
    private func giveMeaning(of item: DictationItem) {
        session.gaveMeaning()
        guard item.meaning.isEmpty else {
            meaningHint = item.meaning
            return
        }
        ask(
            DictationHelp.meaningInstructions(meanings: LanguageCatalog.englishName(for: profile.nativeCode)),
            DictationHelp.meaningRequest(phrase: item.text),
            sentences: 1, for: item.key
        ) { meaningHint = $0 }
    }

    private func explain(_ result: DictationResult, item: DictationItem) {
        ask(
            DictationHelp.explainInstructions(
                learning: LanguageCatalog.englishName(for: profile.learningCode),
                meanings: LanguageCatalog.englishName(for: profile.nativeCode)
            ),
            DictationHelp.explainRequest(result, phrase: item.text),
            sentences: 3, for: item.key
        ) { explanation = $0 }
    }

    /// One question to the model apart from the chat. An answer that arrives
    /// after the phrase has gone is dropped; a failure is said in a line.
    private func ask(
        _ instructions: String, _ request: String, sentences: Int, for key: String,
        done: @escaping (String) -> Void
    ) {
        isAskingModel = true
        let engine = ai.engine
        Task {
            defer { isAskingModel = false }
            let text: String
            do {
                let worker = engine.makeSession(instructions: instructions, tools: [])
                let answer = try await worker.respond(
                    AIPrompt(text: request),
                    options: AIOptions(temperature: 0.3, maximumTokens: 220)
                )
                text = DictationHelp.read(answer, sentences: sentences) ?? String(localized: "Wordy couldn’t answer. Try again.")
            } catch {
                text = String(localized: "Wordy couldn’t answer. Try again.")
            }
            guard session.item?.key == key else { return }
            done(text)
        }
    }

    // MARK: - The closing remark

    /// The model's words on the sitting when there is one to ask; the app's
    /// own when there is not or it fails.
    private func writeSummary() async {
        guard session.isFinished else { return }
        let summary = session.summary
        let fallback = DictationSummaryText.fallback(summary)
        summaryLine = nil
        guard summary.phrases > 0, ai.engine.readiness == .ready else {
            summaryLine = fallback
            return
        }
        isWritingSummary = true
        defer { isWritingSummary = false }
        do {
            let worker = ai.engine.makeSession(
                instructions: DictationSummaryText.instructions(meanings: LanguageCatalog.englishName(for: profile.nativeCode)),
                tools: []
            )
            let answer = try await worker.respond(
                AIPrompt(text: DictationSummaryText.request(summary)),
                options: AIOptions(temperature: 0.5, maximumTokens: 120)
            )
            summaryLine = DictationSummaryText.read(answer) ?? fallback
        } catch is CancellationError {
            return
        } catch {
            summaryLine = fallback
        }
    }

    private func begin() {
        guard let item = session.item else { return }
        speak(item, false)
        Task { await takeTheKeyboard() }
    }

    /// The first box asks for the keyboard as soon as there is one to ask for.
    ///
    /// The boxes are made while the sheet is being laid out, and a field that
    /// is not in a window yet cannot be given the keyboard. So it is asked for
    /// until it is granted, which in practice is the first or second attempt.
    private func takeTheKeyboard() async {
        for _ in 0 ..< 20 {
            if boxes.focus(0) { return }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    // MARK: - Above

    private var header: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(GameKind.dictation.title)
                        .font(.headline)
                    (session.isFinished ? Text("Finished") : Text(progressText))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                }

                Spacer(minLength: 12)

                if !settings.showsWordyInSittings {
                    hiddenWordyButton
                }

                // None while the chat has the keyboard: Esc there goes back to
                // the boxes, it does not end the sitting.
                Button(session.isFinished ? "Done" : "Stop for Now", action: finish)
                    .keyboardShortcut(isTypingInChat ? nil : KeyboardShortcut.cancelAction)
            }

            if let progress = session.progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .animation(.easeInOut(duration: 0.2), value: progress)
            }
        }
        .padding(.horizontal, Metrics.cardPadding)
        .padding(.vertical, 12)
    }

    /// Wordy hidden: a chat button in the header, with a menu as in a review:
    /// ask about the phrase, or bring Wordy back. The first is there whenever
    /// a phrase is on screen; without an AI to ask it is greyed, with the way
    /// to get one in its tooltip.
    private var hiddenWordyButton: some View {
        let canAsk = assistantReadiness.map { $0 != .unsupported } ?? false
        return Button {
            isShowingWordyMenu.toggle()
        } label: {
            Image(systemName: "bubble.left.and.bubble.right")
        }
        .buttonStyle(QuietIconButtonStyle())
        .help("Wordy")
        .background(ViewAnchor.Reader(anchor: headerAnchor))
        .wordyMatch(wordyNamespace)
        .wordyTransition(scale: 2.4)
        .popover(isPresented: $isShowingWordyMenu, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                menuRow(session.isFinished ? "Ask About This Sitting" : "Ask About This Phrase", systemImage: "bubble.left") {
                    isShowingWordyMenu = false
                    openAssistant()
                }
                .disabled(!canAsk)
                .help(canAsk ? "" : "Choose an AI in Settings first.")
                menuRow("Show Wordy", systemImage: "eye") {
                    isShowingWordyMenu = false
                    isAsking = false
                    setWordyShown(true)
                }
            }
            .padding(6)
        }
    }

    private func menuRow(_ title: LocalizedStringResource, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: systemImage) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var progressText: String {
        var parts = [String(localized: "\(session.queue.done) of \(session.queue.total)")]
        if session.queue.dueCount > 0 { parts.append(String(localized: "\(session.queue.dueCount) to go over")) }
        if session.queue.newCount > 0 { parts.append(String(localized: "\(session.queue.newCount) new")) }
        if session.run > 1 { parts.append(String(localized: "\(session.run) in a row")) }
        return parts.joined(separator: " · ")
    }

    // MARK: - The sound

    private var listen: some View {
        VStack(spacing: 10) {
            Button { replay(slowly: false) } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Palette.selection)
                    .frame(width: 76, height: 76)
                    .background(Palette.selection.opacity(0.12), in: .circle)
            }
            .buttonStyle(.plain)
            .help("Hear it again (⌘J)")

            Text(caption)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
    }

    private var caption: LocalizedStringResource {
        if case .marked = session.phase { return "Hear it once more before you move on" }
        return session.replays == 0 ? "Listen, then type what you hear" : "Heard \(session.replays + 1) times"
    }

    // MARK: - Typing

    private var words: [String] {
        guard let item = session.item else { return [] }
        return DictationText.words(of: item.text)
    }

    private var typing: some View {
        VStack(spacing: 20) {
            WrapLayout(spacing: 12, lineSpacing: 18) {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    box(index: index, word: word)
                }
            }
            .frame(maxWidth: .infinity)

            if let meaningHint {
                Text(meaningHint)
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                    .multilineTextAlignment(.center)
            } else if isAskingModel {
                ThinkingDots()
            }
        }
    }

    /// One word of the phrase: a box to type it into, and underneath the shape
    /// it has to take.
    private func box(index: Int, word: String) -> some View {
        let isActive = boxes.active == index

        return VStack(spacing: 4) {
            WordBoxField(
                text: Binding(
                    get: { session.box(index) },
                    set: { session.setBox(index, to: $0) }
                ),
                index: index,
                count: words.count,
                boxes: boxes,
                spill: { words, from in session.fill(from: from, with: words) },
                submit: check
            )
            .frame(height: 25)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                isActive ? Palette.selection.opacity(0.12) : Palette.subtleFill.opacity(0.6),
                in: .rect(cornerRadius: Metrics.smallRadius, style: .continuous)
            )
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(isActive ? Palette.selection : Palette.separator)
                    .frame(height: isActive ? 2 : 1)
            }
            .contentShape(.rect)
            // A box is a target as well as a field: clicking anywhere in it,
            // including the padding around the text, starts typing there.
            .onTapGesture { boxes.focus(index, caretAtEnd: true) }

            Text(hint.drawn(for: word))
                .font(.caption.monospaced())
                .foregroundStyle(Palette.secondaryText)
                .tracking(1)
        }
        .frame(width: width(of: word))
        .animation(.easeOut(duration: 0.12), value: isActive)
    }

    /// Wide enough for the word that has to go in it, and never so narrow that
    /// a three-letter box looks like a mistake.
    private func width(of word: String) -> CGFloat {
        min(260, max(62, CGFloat(word.count) * 16 + 26))
    }

    // MARK: - Marked

    private func marked(_ result: DictationResult, item: DictationItem) -> some View {
        VStack(spacing: 20) {
            WrapLayout(spacing: 12, lineSpacing: 18) {
                ForEach(result.words) { word in
                    markedBox(word)
                }
            }
            .frame(maxWidth: .infinity)

            if !result.extra.isEmpty {
                StatusLabel(.critical, text: Text("Nothing was said after that: \(result.extra.joined(separator: " "))"))
                    .font(.callout)
            }

            if !item.meaning.isEmpty {
                Text(item.meaning)
                    .font(.title3)
                    .foregroundStyle(Palette.secondaryText)
                    .multilineTextAlignment(.center)
            }

            verdict(result)

            if canAsk, !result.isPerfect, !session.revealed {
                if let explanation {
                    Text(explanation)
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else if isAskingModel {
                    ThinkingDots()
                } else {
                    Button("Explain My Mistakes", systemImage: "questionmark.bubble") { explain(result, item: item) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }

    /// What was typed stays where it was typed, on the colour it earned; the
    /// word it should have been appears under it, with a green tick. Nothing
    /// moves, so the two are compared in place. The words themselves are
    /// `primaryText`: green, orange and red letters on white are 2.2–3.6:1, and
    /// the mark is told without colour anyway — a correction under the word.
    private func markedBox(_ word: DictationWord) -> some View {
        let widest = word.expected.count >= word.typed.count ? word.expected : word.typed

        return VStack(spacing: 4) {
            Text(word.typed.isEmpty ? "—" : word.typed)
                .font(.title2.weight(.medium))
                .foregroundStyle(word.typed.isEmpty ? Palette.tertiaryText : Palette.primaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(
                    colour(of: word.mark).opacity(0.10),
                    in: .rect(cornerRadius: Metrics.smallRadius, style: .continuous)
                )
                .overlay(alignment: .bottom) {
                    Rectangle().fill(colour(of: word.mark)).frame(height: 2)
                }

            // Only where they differ: a word already right does not need
            // telling twice.
            if word.mark == .right {
                Text(" ").font(.callout)
            } else {
                Label {
                    Text(word.expected)
                        .foregroundStyle(Palette.primaryText)
                } icon: {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Palette.complete)
                }
                .labelStyle(CorrectionLabelStyle())
                .font(.callout.weight(.semibold))
            }
        }
        .frame(width: width(of: widest))
    }

    private func colour(of mark: DictationMark) -> Color {
        switch mark {
        case .right: Palette.complete
        case .almost: Palette.warning
        case .wrong, .missing: Palette.critical
        }
    }

    /// One line on the phrase just marked: the mark's symbol and colour, and
    /// Wordy's line as its words — the line says the same thing, only more of
    /// it ("3 in a row", which word to catch), so it is not said twice (Д-019).
    @ViewBuilder
    private func verdict(_ result: DictationResult) -> some View {
        let said = line.map { Text($0) }
        Group {
            if session.revealed {
                Label { said ?? Text("Shown to you — it will come round again") } icon: { Image(systemName: "eye") }
                    .foregroundStyle(Palette.secondaryText)
            } else if result.isPerfect {
                StatusLabel(.complete, text: said ?? Text("Every word"), systemImage: "checkmark.circle.fill")
            } else if result.isRight {
                StatusLabel(.warning, text: said ?? Text("Right — mind the spelling"), systemImage: "checkmark.circle")
            } else {
                Label { said ?? Text("\(result.mistakes) words to catch next time") } icon: { Image(systemName: "arrow.counterclockwise") }
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .multilineTextAlignment(.center)
    }

    // MARK: - Below the phrase

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                // Not ⌘R, which is Start Review in the menu bar, and not ⌘H,
                // which hides the app everywhere on a Mac (Д-027). J and L sit
                // side by side: again, and slower.
                Button("Hear It Again", systemImage: "arrow.clockwise") { replay(slowly: false) }
                    .keyboardShortcut("j", modifiers: .command)
                    .help("Hear it again (⌘J)")

                Button("Slower", systemImage: "tortoise") { replay(slowly: true) }
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(!canSlowDown)
                    .help(canSlowDown
                          ? "Hear it read slowly (⌘L)"
                          : "macOS has no voice for \(LanguageCatalog.name(for: profile.learningCode)) to slow down.")

                if case .typing = session.phase {
                    if canAsk, let item = session.item {
                        Menu("Hint", systemImage: "lightbulb") {
                            Button("A Letter") { giveLetter() }
                            Button("A Word") { giveWord() }
                            Button("What It Means") { giveMeaning(of: item) }
                        }
                        .fixedSize()
                        .help("Wordy helps. Counts as hearing it once more.")
                    }
                    Button("Show Me", systemImage: "eye") { session.reveal() }
                        .keyboardShortcut("h", modifiers: [.command, .shift])
                        .help("Show the phrase (⇧⌘H)")
                }

                Spacer(minLength: 8)

                switch session.phase {
                case .typing:
                    Button("Check", action: check)
                        .buttonStyle(.borderedProminent)
                        .disabled(session.isEmpty)

                case .marked:
                    Button("Next", action: next)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }

            Text(keyHint)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    private var keyHint: LocalizedStringResource {
        switch session.phase {
        case .typing: "Space moves to the next word · Return checks · ⌘J hears it again"
        case .marked: "Return to carry on · ⌘J hears it again"
        }
    }

    // MARK: - The end

    private var summaryView: some View {
        let summary = session.summary

        return VStack(alignment: .leading, spacing: 18) {
                Text("Dictation Finished")
                    .font(.title2.weight(.semibold))

                HStack(alignment: .center, spacing: 26) {
                    StatTile(value: summary.phrases, label: "Phrases")
                    LabelledValue(
                        value: summary.phrases > 0 ? "\(Int((summary.accuracy * 100).rounded()))%" : "—",
                        label: "Accurate"
                    )
                    StatTile(value: summary.perfect, label: "Every word")
                    StatTile(value: summary.bestRun, label: "Best run")
                    StatTile(value: summary.missed, label: "Come back")
                }

                HStack(spacing: 6) {
                    Text("Tomorrow")
                        .foregroundStyle(Palette.secondaryText)
                    Text(tomorrowLine)
                        .monospacedDigit()
                }
                .font(.callout)

                if isWritingSummary {
                    ThinkingDots()
                } else if let summaryLine {
                    Text(summaryLine)
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                finishButton
                    .padding(.top, 6)
        }
        .padding(.top, 28)
        .padding(.horizontal, Metrics.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) { wordyCorner }
    }

    /// Under what was done, not in a bar at the bottom edge (Д-030).
    private var finishButton: some View {
        HStack(spacing: 10) {
            Button("Done", action: finish)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)

            Text("Return to finish")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
    }

    // MARK: - Doing

    private func replay(slowly: Bool) {
        guard let item = session.item else { return }
        if case .typing = session.phase { session.heardAgain() }
        speak(item, slowly)
    }

    private func check() {
        guard case .typing = session.phase else { return }
        // A stray Return is not an answer. Nothing typed and nothing shown
        // means the learner is still listening.
        guard session.revealed || !session.isEmpty else { return }
        session.check()
        boxes.release()
        if case .marked(let result, _) = session.phase {
            line = DictationLines.reaction(
                to: result, revealed: session.revealed, run: session.run, variant: phraseCount
            )
            if let state = DictationWordy.reaction(to: result, revealed: session.revealed) { react(state) }
        }
    }

    /// Written down here and nowhere else: an answer is recorded once, when
    /// the learner has seen it and moved on.
    private func next() {
        guard case .marked(let result, let grade) = session.phase, let item = session.item else { return }
        let seconds = session.lastSeconds
        let counted = session.advance()
        answered(item, result, grade, seconds, counted)
        phraseCount += 1
        // The same phrase can come straight back when it is the last one.
        line = nil
        meaningHint = nil
        explanation = nil
    }
}

/// The tick and the right word side by side, close, centred under the box.
private struct CorrectionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}
