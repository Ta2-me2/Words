import SwiftUI

/// The review itself: one word at a time, its meaning on request, and four
/// answers.
///
/// A sheet, because a sitting is a task with a beginning and an end.
/// Everything on screen is either the word or the way to answer it.
struct StudySessionView: View {
    let profile: LanguageProfile
    let deck: Deck?
    let mode: StudyMode

    @Environment(LibraryStore.self) private var store
    @Environment(AppClock.self) private var clock
    @Environment(AIHub.self) private var ai
    @Environment(ChatStore.self) private var chats
    @Environment(MemoryStore.self) private var memory
    @Environment(CompanionInstaller.self) private var installer
    @Environment(AppSettings.self) private var settings
    @Environment(Router.self) private var router
    private let speaker = Speaker.shared
    @Environment(\.dismiss) private var dismiss

    @State private var session: StudySession?

    /// Whether the word on screen is one the learner keeps losing. Worked out
    /// when the card changes rather than on every pass through the body: it
    /// reads the whole review history, and the answer cannot change while one
    /// card is being looked at.
    @State private var isStruggling = false

    @State private var isEditingWord = false
    @State private var isDrawing = false
    @State private var isShowingHint = false

    /// The conversation about the card on screen, once the learner has asked
    /// for one. It belongs to that card and goes when the card does.
    @State private var assistant: CardAssistant?
    @State private var isAsking = false
    @State private var assistantReadiness: AIReadiness?

    /// The chat's own window beside the sheet, and Wordy's flight to it.
    @State private var chatWindow = WordyChatWindow()

    /// Wordy has left the card's corner for the chat's window; the button
    /// there is hidden until it is back.
    @State private var isWordyOut = false

    /// The chat's window has the keyboard: the card has no keys (`StudyKeys`).
    @State private var isTypingInChat = false

    /// The button at the card's corner, as AppKit sees it: where Wordy's
    /// flight starts.
    @State private var wordyAnchor = ViewAnchor()

    /// The chat button in the header, shown while Wordy is hidden; the chat
    /// then opens from it.
    @State private var headerAnchor = ViewAnchor()
    @State private var isShowingWordyMenu = false
    @State private var isShowingCardMenu = false

    /// Hiding Wordy while the chat is open: it flies back first, then turns
    /// into the header's button.
    @State private var hidesAfterClosing = false

    /// Wordy and the header's chat button are one thing in two places: it
    /// shrinks into the button when hidden, and grows out of it when shown.
    @Namespace private var wordyNamespace

    private var showsWordy: Bool { settings.showsWordyInSittings }

    private func keys(_ session: StudySession) -> Set<StudyKey> {
        StudyKeys.active(isTypingInChat: isTypingInChat, isRevealed: session.isRevealed)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let session {
                header(session)
                Divider()

                if session.isFinished {
                    summary(session)
                } else {
                    card(session)
                }
            }
        }
        .frame(width: Metrics.sessionWidth, height: Metrics.sessionHeight)
        // Selecting a word to copy it must not cost the sitting its keys.
        .background(KeyboardReclaimer())
        .onChange(of: isAsking) { showChat(isAsking) }
        .onChange(of: assistant.map(ObjectIdentifier.init)) { refreshChat() }
        .onChange(of: assistantReadiness) { refreshChat() }
        .task {
            if session == nil {
                session = StudySession(profile: profile, deck: deck, mode: mode, store: store)
            }
        }
        .onDisappear {
            // The counts behind the sheet are about to be looked at, and the
            // library has just changed.
            speaker.stop()
            clock.refresh()
            chatWindow.close(animated: false)
            // An installed model holds gigabytes while it is loaded; the
            // sitting is over, so it can be let go of until the next question.
            let engine = ai.engine
            Task {
                await store.saveNow()
                await engine.unload()
            }
        }
        // Both of these are opened from the card itself rather than routed
        // through the window: a sitting is a place you are in, and being sent
        // somewhere else to fix a typo would end it.
        .sheet(isPresented: $isEditingWord) {
            if let entry = session?.currentEntry {
                WordEditor(entry: entry, profile: profile)
            }
        }
        .sheet(isPresented: $isDrawing) {
            if let entry = session?.currentEntry {
                AssociationSheet(
                    term: entry.displayTerm(in: profile),
                    meaning: entry.meaning,
                    existing: entry.association.flatMap { store.associationData(for: $0) }
                ) { data, strokes in
                    let id = entry.id
                    if strokes == 0 {
                        store.removeAssociation(from: id)
                    } else {
                        Task { await store.attachAssociation(data, strokeCount: strokes, to: id) }
                    }
                }
            }
        }
    }

    // MARK: - The chat

    /// Opens the chat's window — Wordy flies out to it — or closes it.
    private func showChat(_ show: Bool) {
        guard show else {
            chatWindow.close(animated: true)
            return
        }
        let flies = showsWordy
        guard !chatWindow.isOpen,
              let anchor = (flies ? wordyAnchor : headerAnchor).view,
              let content = chatContent()
        else { return }
        chatWindow.keyChanged = { isTypingInChat = $0 }
        chatWindow.departed = { if flies { isWordyOut = true } }
        chatWindow.closed = {
            isWordyOut = false
            // Closed from the window's side: the conversation may stay, the
            // chat is shut.
            isAsking = false
            if hidesAfterClosing {
                hidesAfterClosing = false
                setWordyShown(false)
            }
        }
        chatWindow.open(from: anchor, flies: flies, wordy: content.wordy, chat: content.chat)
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

    private func setWordyShown(_ shown: Bool) {
        withAnimation(.smooth(duration: 0.45)) {
            settings.showsWordyInSittings = shown
        }
    }

    /// Another AI took over, or the engine got ready: the window shows the
    /// conversation that is now the card's.
    private func refreshChat() {
        guard chatWindow.isOpen, let content = chatContent() else { return }
        chatWindow.update(wordy: content.wordy, chat: content.chat)
    }

    private func chatContent() -> (wordy: AnyView, chat: AnyView)? {
        guard let session, let entry = session.currentEntry,
              let assistant, let readiness = assistantReadiness
        else { return nil }
        let window = chatWindow
        let wordy = ChatWordy(assistant: assistant, hide: showsWordy ? { hideWordy() } : nil) { isAsking = false }
        let chat = AssistantPanel(
            assistant: assistant,
            readiness: readiness,
            alternatives: alternatives(besides: assistant.engine),
            answerWith: { answer(again: assistant, with: $0, for: entry, in: session) },
            // Down to the sheet's bottom edge: the sheet's height less Wordy
            // and the gap under it (`ChatWindowPlacement.maxChatHeight`).
            maxHeight: Metrics.sessionHeight - ChatWindowPlacement.wordySize - ChatWindowPlacement.wordyToChat,
            returnKeys: { window.returnKeys() },
            start: { plan in
                isAsking = false
                router.launch(plan)
            }
        )
        return (AnyView(wordy), AnyView(chat))
    }

    // MARK: - Header

    /// The name of the words Wordy picked, when the sitting is over them.
    private var chosenTitle: String? {
        if case .chosen(let selection) = mode { return selection.title }
        return nil
    }

    private func header(_ session: StudySession) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(chosenTitle ?? deck.map { store.library.path(of: $0) } ?? profile.displayName)
                            .font(.headline)

                        if mode.isPractice {
                            // Said plainly, because the difference between this
                            // and a review is the whole point of it.
                            chip(String(localized: "Practice"))
                        }

                        // Only when it is not the usual way round: a card that
                        // shows a meaning where a word was expected needs a
                        // reason on screen.
                        if session.direction != .wordToMeaning {
                            chip(session.direction.title)
                        }
                    }

                    // "Resumed" is worth a word of its own: without it, a
                    // sitting picked up where it was left looks exactly like a
                    // sitting starting again.
                    (session.isFinished ? Text("Finished") : Text(session.progressText))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                }

                Spacer(minLength: 12)

                // Everything about the card on screen, without leaving the
                // sitting: a word that turns out to have a typo, or one that
                // wants a picture before the app has thought to offer one.
                if let entry = session.currentEntry {
                    // A popover like the chat button's, so that both open the
                    // same way.
                    Button {
                        isShowingCardMenu.toggle()
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .buttonStyle(QuietIconButtonStyle())
                    .help("This card")
                    .popover(isPresented: $isShowingCardMenu, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            menuRow("Edit Word…", systemImage: "pencil") {
                                isShowingCardMenu = false
                                isEditingWord = true
                            }
                            if entry.picture == nil {
                                menuRow(
                                    entry.hasAssociation ? "Edit Association…" : "Draw an Association…",
                                    systemImage: "scribble"
                                ) {
                                    isShowingCardMenu = false
                                    isDrawing = true
                                }
                            }
                        }
                        .padding(6)
                    }
                }

                // Wordy, hidden: the chat is a button away.
                if !showsWordy, let entry = session.currentEntry,
                   let readiness = assistantReadiness, readiness != .unsupported {
                    hiddenWordyButton(for: entry, in: session)
                }

                // "Stop for Now" rather than "End Session", because that is
                // what it does: a sitting with a plan is written down as it
                // goes and opens again where it was left.
                Button(session.isFinished ? "Done" : (mode.isResumable ? "Stop for Now" : "End Session")) {
                    dismiss()
                }
                .keyboardShortcut(keys(session).contains(.stop) ? KeyboardShortcut.cancelAction : nil)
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

    /// The header's chat button while Wordy is hidden — Wordy shrunk into it.
    /// It opens a small menu: ask about the card, or bring Wordy back.
    private func hiddenWordyButton(for entry: Entry, in session: StudySession) -> some View {
        Button {
            isShowingWordyMenu.toggle()
        } label: {
            Image(systemName: "bubble.left.and.bubble.right")
        }
        .buttonStyle(QuietIconButtonStyle())
        .help("Wordy")
        .background(ViewAnchor.Reader(anchor: headerAnchor))
        .matchedGeometryEffect(id: "wordy", in: wordyNamespace, properties: .position)
        .transition(.scale(scale: 2.4).combined(with: .opacity))
        .popover(isPresented: $isShowingWordyMenu, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                menuRow("Ask About This Card", systemImage: "bubble.left") {
                    isShowingWordyMenu = false
                    openAssistant(for: entry, in: session)
                }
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

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Palette.subtleFill, in: .capsule)
    }

    // MARK: - The card

    @ViewBuilder
    private func card(_ session: StudySession) -> some View {
        if let entry = session.currentEntry {
            VStack(spacing: 0) {
                CardFace(
                    entry: entry,
                    profile: profile,
                    isRevealed: session.isRevealed,
                    prompt: session.currentPrompt,
                    picture: PictureCache.image(for: entry.picture, store: store),
                    isSpeaking: speaker.speakingEntryID == entry.id,
                    canHearWord: entry.audio != nil || Speaker.voice(for: profile) != nil,
                    canHearExample: entry.exampleAudio != nil || Speaker.voice(for: profile) != nil,
                    listen: { speaker.speak(entry, in: profile, store: store) },
                    listenExample: { speaker.speakExample(entry, in: profile, store: store) },
                    listensToKeys: keys(session).contains(.hearWord)
                ) {
                    // Before the answer, and only for a word that is being
                    // lost: the picture the learner drew for it, on request.
                    // This is the only place it appears on its own. Once the
                    // meaning is on screen the drawing has nothing left to do,
                    // and once the word is known the offer stops being made —
                    // though the card's own menu still opens it.
                    if isStruggling, entry.hasAssociation {
                        hintButton(for: entry)
                    }
                } afterAnswer: {
                    // Offered only to a word with no picture of either kind
                    // yet. A word that has one does not want it shown here: the
                    // learner is already looking at the answer.
                    if !entry.hasAssociation, entry.picture == nil, isStruggling {
                        offerButton()
                    }
                }
                .animation(.easeOut(duration: 0.15), value: session.isRevealed)
                .onChange(of: session.isRevealed) {
                    guard session.isRevealed else { return }
                    // Two switches, because hearing a word and hearing it used
                    // are two different exercises.
                    if profile.speaksOnReveal {
                        speaker.speak(entry, in: profile, store: store, thenExample: profile.speaksExampleOnReveal)
                    } else if profile.speaksExampleOnReveal {
                        speaker.speakExample(entry, in: profile, store: store)
                    }
                }
                .onChange(of: entry.id) {
                    speaker.stop()
                    isAsking = false
                    assistant = nil
                }
                .onChange(of: session.isRevealed) {
                    isShowingHint = false
                    assistant?.update(isRevealed: session.isRevealed)
                }
                // Recomputed when the card changes and after every answer: the
                // third bad answer in a row is exactly the moment the offer
                // becomes worth making, and a sitting with one card in it never
                // changes card.
                .onChange(of: entry.id, initial: true) { judge(session) }
                .onChange(of: session.answerCount) { judge(session) }
                // Always beside the card, before the answer and after it: a
                // word or a sentence nobody can make sense of is exactly what
                // the assistant is for.
                .overlay(alignment: .topTrailing) {
                    if showsWordy, let readiness = assistantReadiness, readiness != .unsupported {
                        AssistantButton(
                            layer: assistant?.wordyLayer ?? WordyLayer(readiness: readiness),
                            hide: hideWordy
                        ) {
                            openAssistant(for: entry, in: session)
                        }
                        .background(ViewAnchor.Reader(anchor: wordyAnchor))
                        // In the chat's window while the chat is open; the
                        // flight starts and ends exactly here.
                        // It does not grow under the pointer while hidden, so
                        // that it is the size Wordy lands at; it then grows
                        // smoothly once it is back.
                        .environment(\.wordyHovers, !isWordyOut)
                        .opacity(isWordyOut ? 0 : 1)
                        .allowsHitTesting(!isWordyOut)
                        // Hidden, it shrinks away into the header's button.
                        .matchedGeometryEffect(id: "wordy", in: wordyNamespace, properties: .position)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                        .padding(10)
                    }
                }
                .task { assistantReadiness = ai.engine.readiness }

                answers(session)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            LibraryEmptyState(
                title: "Nothing to Review",
                message: "Everything in this language is up to date.",
                symbol: "checkmark.circle"
            )
        }
    }

    /// None while the learner types in the chat: a "3" in a question must
    /// never be an answer to the card.
    private func gradeShortcut(_ grade: ReviewGrade, session: StudySession) -> KeyboardShortcut? {
        keys(session).contains(.grade(grade))
            ? KeyboardShortcut(KeyEquivalent(grade.shortcut), modifiers: [])
            : nil
    }

    private func openAssistant(for entry: Entry, in session: StudySession) {
        assistantReadiness = ai.engine.readiness
        // Another card starts a conversation of its own. Another AI chosen in
        // Settings goes on with the same one: the new engine is given what
        // was said (DECISIONS п. 138).
        if assistant?.entryID != entry.id {
            assistant = makeAssistant(for: entry, in: session)
        } else if assistant?.engine !== ai.engine {
            assistant = makeAssistant(for: entry, in: session, chat: assistant?.chatRecord)
            assistant?.update(isRevealed: session.isRevealed)
        }
        isAsking.toggle()
    }

    private func makeAssistant(for entry: Entry, in session: StudySession, chat: Chat? = nil) -> CardAssistant {
        let picture = entry.picture.flatMap { try? Data(contentsOf: store.mediaURL(for: $0.file)) }
        return CardAssistant(
            entryID: entry.id,
            learner: learnerBrief(),
            card: cardBrief(entry, in: session, hasPicture: picture != nil),
            picture: picture,
            library: libraryFacts(),
            languageCodes: [profile.learningCode, profile.nativeCode],
            engine: ai.engine,
            chat: chat ?? Chat.card(
                origin: mode.isPractice ? .practice : .review,
                profile: profile,
                entryID: entry.id,
                word: entry.displayTerm(in: profile),
                meaning: entry.meaning
            ),
            chats: chats,
            memory: memory,
            profileID: profile.id,
            trends: LearnerTrends.make(library: store.library, profile: profile, asOf: clock.now),
            actions: WordyToolSource(profileID: profile.id, store: store, now: { [clock] in clock.now })
        )
    }

    /// The AIs, other than the one that failed, that could answer now. The
    /// API is among them only after its warning was agreed to: choosing it
    /// here sends words away just as choosing it in Settings does.
    private func alternatives(besides engine: any AIEngine) -> [AIAlternative] {
        AIAlternatives.live(besides: engine, installer: installer)
    }

    /// The learner chose another AI under an error: it takes over the
    /// conversation and is asked the question again.
    private func answer(again old: CardAssistant, with alternative: AIAlternative, for entry: Entry, in session: StudySession) {
        let question = old.lastQuestion
        ai.select(alternative.choice)
        if alternative.choice == .api { ai.refresh() }
        assistantReadiness = ai.engine.readiness
        let fresh = makeAssistant(for: entry, in: session, chat: old.chatRecord)
        fresh.update(isRevealed: session.isRevealed)
        assistant = fresh
        if let question, assistantReadiness == .ready { fresh.ask(question) }
    }

    private func learnerBrief() -> LearnerBrief {
        let entries = store.library.entries(in: profile.id)
        let knownWell = entries.count {
            guard let state = $0.recognitionCard?.scheduling else { return false }
            return state.stage == .review && state.isMature
        }
        return LearnerBrief(
            learning: LanguageCatalog.englishName(for: profile.learningCode),
            meanings: LanguageCatalog.englishName(for: profile.nativeCode),
            words: entries.count,
            knownWell: knownWell,
            streakDays: store.library.streak(asOf: clock.now).length,
            isPractice: mode.isPractice
        )
    }

    private func cardBrief(_ entry: Entry, in session: StudySession, hasPicture: Bool) -> CardBrief {
        let state = session.current.flatMap { entry.card(id: $0.cardID)?.scheduling }
            ?? entry.recognitionCard?.scheduling
            ?? SchedulingState()
        return CardBrief(
            word: entry.displayTerm(in: profile),
            // Where the language has an article, the word already says it.
            gender: entry.articlePrefix(in: profile) == nil ? entry.gender?.title.lowercased() : nil,
            meaning: entry.meaning,
            example: entry.example,
            exampleTranslation: entry.exampleTranslation,
            note: entry.note,
            deck: store.library.deck(id: entry.deckID).map { store.library.path(of: $0) },
            stage: state.stage,
            lapses: state.lapses,
            isStruggling: isStruggling,
            shows: session.currentPrompt,
            isRevealed: session.isRevealed,
            hasPicture: hasPicture
        )
    }

    private func libraryFacts() -> [WordFact] {
        store.library.entries(in: profile.id).map { entry in
            let state = entry.recognitionCard?.scheduling ?? SchedulingState()
            return WordFact(
                term: entry.term,
                word: entry.displayTerm(in: profile),
                meaning: String(entry.meaning.prefix(80)),
                stage: state.stage,
                intervalDays: state.intervalDays
            )
        }
    }

    private func judge(_ session: StudySession) {
        guard let card = session.current else { return }
        isStruggling = AssociationPrompt.isStruggling(cardID: card.cardID, reviews: store.library.reviews)
    }

    /// The drawing, offered before the answer for a word that keeps going.
    private func hintButton(for entry: Entry) -> some View {
        Button {
            isShowingHint = true
        } label: {
            Label("Your association", systemImage: "lightbulb")
                .font(.callout)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Palette.secondaryText)
        .popover(isPresented: $isShowingHint, arrowEdge: .bottom) {
            if let association = entry.association {
                AssociationRenderer.view(for: association, store: store)
                    .frame(width: 360, height: 232)
                    .padding(10)
            }
        }
    }

    /// The offer to draw one, made after the answer and nowhere earlier: a
    /// learner who cannot remember the word has nothing to draw a picture of.
    private func offerButton() -> some View {
        Button {
            isDrawing = true
        } label: {
            Label("Draw an association", systemImage: "lightbulb")
                .font(.callout)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Palette.secondaryText)
        .help("This one keeps going. A picture might hold it.")
        .padding(.top, 4)
    }

    private func answers(_ session: StudySession) -> some View {
        VStack(spacing: 8) {
            if session.isRevealed {
                HStack(spacing: 8) {
                    ForEach(ReviewGrade.allCases) { grade in
                        gradeButton(grade, session: session)
                    }
                }
            } else {
                Button(session.currentPrompt == .meaning ? "Show Word" : "Show Meaning") { session.reveal() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(keys(session).contains(.reveal) ? KeyboardShortcut(.space, modifiers: []) : nil)
            }

            Text(hint(session))
                .font(.caption)
                .foregroundStyle(Palette.tertiaryText)
        }
        .padding(.horizontal, Metrics.cardPadding)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func hint(_ session: StudySession) -> String {
        if isTypingInChat { return String(localized: "Esc to answer with the keyboard") }
        guard session.isRevealed else {
            return session.currentPrompt == .meaning
                ? String(localized: "Space to show the word")
                : String(localized: "Space to show the meaning")
        }
        let answers = mode.isPractice
            ? String(localized: "1 – 4 to answer · nothing is rescheduled")
            : String(localized: "1 – 4 to answer")
        guard let entry = session.currentEntry,
              entry.audio != nil || Speaker.voice(for: profile) != nil
        else { return answers }
        guard !entry.example.isEmpty, entry.exampleAudio != nil || Speaker.voice(for: profile) != nil else {
            return String(localized: "\(answers) · P to hear it")
        }
        return String(localized: "\(answers) · P for the word, ⇧P for the example")
    }

    @ViewBuilder
    private func gradeButton(_ grade: ReviewGrade, session: StudySession) -> some View {
        let title = session.title(for: grade)
        let label = VStack(spacing: 1) {
            Text(title)
                .lineLimit(1)
            if let interval = session.intervalText(for: grade) {
                Text(interval)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([title, session.intervalText(for: grade)].compactMap { $0 }.joined(separator: ", "))

        // Good is the answer most reviews end with, so it is the one the eye
        // lands on. The rest are ordinary buttons: four coloured blocks would
        // turn a quiet screen into a control panel.
        if grade == .good {
            Button { session.answer(grade) } label: { label }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(gradeShortcut(grade, session: session))
        } else {
            Button { session.answer(grade) } label: { label }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .keyboardShortcut(gradeShortcut(grade, session: session))
                .help(grade == .easy && session.isFirstSight
                      ? "You knew this word before you added it. It is counted as known, and comes back in about a month."
                      : "")
        }
    }

    // MARK: - The end

    private func summary(_ session: StudySession) -> some View {
        ContentUnavailableView {
            Label(mode.isPractice ? "Practice Finished" : "Session Complete", systemImage: "checkmark.circle")
        } description: {
            Text(summaryText(session))
        } actions: {
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func summaryText(_ session: StudySession) -> String {
        let cards = session.finishedCount
        guard cards > 0 else {
            return mode == .practiceToday
                ? String(localized: "Nothing has been reviewed today yet.")
                : String(localized: "Nothing was due.")
        }

        guard mode == .scheduled else {
            return String(localized: "\(cards) cards practised. Nothing was rescheduled.")
        }

        let next = DueText.sentence(
            nextDue: store.library.nextDueDate(for: profile.id, deckID: deck?.id, after: .now),
            now: .now
        )
        return String(localized: "\(cards) cards reviewed. \(next)")
    }
}
