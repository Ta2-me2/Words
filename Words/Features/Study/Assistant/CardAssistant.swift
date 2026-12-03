import Foundation
import NaturalLanguage
import Observation

/// A conversation about one card, with the engine the learner chose.
///
/// Which engine that is — Apple's model, a model installed in Settings, later
/// an API — is `AIHub`'s to say and not this class's to know: the
/// conversation, the prompts and every rule in them are the same whichever
/// answers, and what goes wrong comes back as a kind (`AIFailure`).
///
/// One conversation belongs to one card. The card is given with the first
/// question, its picture with it when the engine can see pictures, and what
/// changes on screen afterwards — the card being turned over — is said when
/// it happens.
@Observable
final class CardAssistant {

    typealias Message = AssistantConversation.Message

    /// Nil for a free chat, which is about no card.
    let entryID: UUID?
    private(set) var card: CardBrief?
    private(set) var conversation: AssistantConversation
    var messages: [Message] { conversation.messages }
    var isResponding: Bool { conversation.isResponding }
    /// An answer is coming, or the model is summarising the earlier part.
    var isBusy: Bool { isResponding || isCompacting }
    var hasQuestion: Bool { messages.contains(where: \.isLearner) }
    /// Whether the chat offers the Think button: the engine can think (F47).
    var canThink: Bool { engine.capabilities.contains(.thinks) }
    /// The Think button's setting, the same in every chat: off until the
    /// learner turns it on, then remembered.
    static let thinksKey = "chatThinks"

    /// What the model summarised of the earlier conversation, if it did.
    private(set) var compaction: ChatCompaction?
    private(set) var isCompacting = false
    /// Where the summarising line stands while it goes on, and where each
    /// earlier one stood: the chat marks the place for good.
    private(set) var compactingAfter: UUID?
    private(set) var compactionMarks: [CompactionMark]
    /// Why the last Compact the learner asked for failed.
    private(set) var compactionProblem: String?

    /// The last thing the learner asked, so that it can be asked again of
    /// another AI after an error.
    var lastQuestion: String? { messages.last(where: \.isLearner)?.text }

    let engine: any AIEngine

    /// The kind of the last failure, for Wordy's "error" state and for
    /// "answer with another AI". Cleared by a new question and by Start Over.
    private(set) var failure: AIFailure?

    /// The conversation as it is kept on disk; nil when nothing keeps it.
    /// A new one takes its place when the learner starts over.
    private(set) var chatRecord: Chat?
    @ObservationIgnored private let chats: ChatStore?
    @ObservationIgnored private let window: ContextWindow
    @ObservationIgnored private let baseInstructions: String
    @ObservationIgnored private let memory: MemoryStore?
    @ObservationIgnored private let profileID: UUID?
    @ObservationIgnored private let trends: LearnerTrends?
    /// The memory's `revision` the current session was made with.
    @ObservationIgnored private var toldRevision: Int?
    @ObservationIgnored private var memoryTask: Task<Void, Never>?
    /// The lines in the chat saying Wordy wrote a fact down.
    private(set) var memoryMarks: [MemoryMark]
    @ObservationIgnored private let searches: Bool
    /// What Wordy's tools read from; nil where the chat has none.
    @ObservationIgnored private let actions: WordyToolSource?
    @ObservationIgnored private let acts: Bool
    /// Whether this AI is given Wordy's tools (F29): it can call tools.
    var canAct: Bool { acts }
    /// Start buttons under Wordy's answers, by the answer's message id. Kept
    /// in memory only: a chat read back from its file has none.
    private(set) var starts: [UUID: WordyStart] = [:]
    private(set) var startedIDs: Set<UUID> = []
    /// The card of changes under an answer, by the answer's message id; in
    /// memory only (DECISIONS п. 154).
    private(set) var proposals: [UUID: WordyProposal] = [:]
    /// Applied cards, kept in the chat file.
    private(set) var changeMarks: [WordyChangeMark]
    /// Why Apply did nothing, by message id; in memory only.
    private(set) var applyProblems: [UUID: String] = [:]
    /// What the model hears with the next question about the cards.
    @ObservationIgnored private var outcomeNotes: [String] = []
    @ObservationIgnored private var answering: (turn: Int, messageID: UUID)?
    /// What the next new session's first prompt says about what was left out.
    @ObservationIgnored private var nextSummary: String?
    @ObservationIgnored private var nextLeftOut = 0
    @ObservationIgnored private var compactTask: Task<Void, Never>?
    @ObservationIgnored private var lastCompactionFailure: AIFailure?

    @ObservationIgnored private let learner: LearnerBrief
    /// The card's picture, only if the engine can look at it.
    @ObservationIgnored private let picture: Data?
    @ObservationIgnored private let library: [WordFact]
    @ObservationIgnored private var session: (any AISession)?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Whether the model has been shown the card, and which way up.
    @ObservationIgnored private var toldCard: CardBrief?
    /// For a chat with no card: whether the session has had its first prompt.
    @ObservationIgnored private var toldFree = false
    private var isFirstPrompt: Bool { card == nil ? !toldFree : toldCard == nil }
    /// The language the learner last wrote in, for a question too short to tell.
    @ObservationIgnored private var lastLanguage: String?

    /// The languages a question is most likely written in: the Mac's own, the
    /// one being learned, the one the meanings are in.
    @ObservationIgnored private let expectedLanguages: Set<String>

    init(
        entryID: UUID?,
        learner: LearnerBrief,
        card: CardBrief?,
        picture: Data?,
        library: [WordFact],
        languageCodes: [String] = [],
        engine: any AIEngine,
        chat: Chat? = nil,
        chats: ChatStore? = nil,
        contextWindow: ContextWindow? = nil,
        memory: MemoryStore? = nil,
        profileID: UUID? = nil,
        trends: LearnerTrends? = nil,
        actions: WordyToolSource? = nil
    ) {
        self.memory = memory
        self.profileID = profileID
        self.trends = trends
        self.memoryMarks = chat?.memoryMarks ?? []
        self.changeMarks = chat?.changeMarks ?? []
        self.chatRecord = chat
        self.conversation = AssistantConversation(history: chat?.messages ?? [])
        self.compaction = chat?.compaction
        self.compactionMarks = chat?.compactionMarks ?? []
        self.chats = chats
        self.window = contextWindow
            ?? ChatContext.window(for: engine.choice, memoryBytes: ProcessInfo.processInfo.physicalMemory)
        // Only an engine in the cloud that can call tools is given the
        // library: the model on the Mac did not call the search for Russian
        // questions and invented the library's contents, so the app states the
        // library's facts itself.
        let searches = engine.isCloud && engine.capabilities.contains(.toolCalling)
        self.searches = searches
        let acts = actions != nil && engine.canAct
        self.actions = actions
        self.acts = acts
        self.baseInstructions = WordyToolbox.chatInstructions(
            tutor: AssistantText.instructions(for: learner, canSearchLibrary: searches, hasCard: card != nil),
            acts: acts, offersActions: actions != nil)
        self.entryID = entryID
        let preferred = Locale.preferredLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
        self.expectedLanguages = Set(preferred + languageCodes + ["en"])
        self.learner = learner
        self.library = library
        self.engine = engine
        // An engine that cannot see works from the card's text and is not
        // told about a picture it will never get.
        let sees = engine.capabilities.contains(.seesPictures)
        self.picture = sees ? picture : nil
        var card = card
        let showsPicture = (card?.hasPicture ?? false) && sees && picture != nil
        card?.hasPicture = showsPicture
        self.card = card
    }

    var readiness: AIReadiness { engine.readiness }

    /// The instructions, with what Wordy remembers when memory is on
    /// (DECISIONS пп. 143–144).
    private var instructions: String {
        guard let memory, memory.memory.isOn,
              let block = MemoryText.block(
                facts: memory.facts(for: profileID), trends: trends,
                budgetTokens: MemoryText.budget(for: window))
        else { return baseInstructions }
        return baseInstructions + "\n\n" + block
    }

    /// What Wordy shows for this conversation.
    var wordyLayer: WordyLayer {
        let answer = messages.last.flatMap { $0.isLearner ? nil : $0.text } ?? ""
        return WordyLayer(readiness: readiness, isResponding: isBusy, answerSoFar: answer, failure: failure)
    }

    /// The name the panel gives the engine: "Gemma 3 4B", "Apple Intelligence".
    var modelName: String { engine.name }

    /// Where the answers are worked out.
    var sourceLabel: String { "\(engine.name) · \(engine.place)" }

    var suggestions: [String] {
        card.map(AssistantText.suggestions(for:)) ?? []
    }

    /// Keeps the conversation's picture of the card in step with the screen.
    func update(isRevealed: Bool) {
        card?.isRevealed = isRevealed
    }

    /// Starts loading the model before the first question, so the first answer
    /// does not also pay for that.
    func prewarm() {
        guard engine.readiness == .ready else { return }
        if session == nil {
            let request = request(question: "", history: finishedMessages)
            let slice = ChatContext.slice(request, window: window)
            nextSummary = slice.summary
            nextLeftOut = slice.leftOut
            session = makeSession(history: slice.history)
        }
        session?.prewarm()
    }

    // MARK: - The ring

    /// How full the context is: an estimate of the instructions, the card,
    /// the summary and everything said since it.
    var gauge: ContextGauge {
        let used = ChatContext.used(ContextRequest(
            instructions: instructions, card: card.map(AssistantText.card), summary: compaction?.summary,
            history: ChatContext.pending(messages: finishedMessages, compaction: compaction),
            question: "", hasPicture: picture != nil))
        return ChatContext.gauge(usedTokens: used, window: window)
    }

    /// More turns than compaction keeps, and nothing running.
    var canCompact: Bool {
        guard !isBusy else { return false }
        let pending = ChatContext.pending(messages: finishedMessages, compaction: compaction)
        return ChatContext.turns(pending).count > ChatContext.keptTurns
    }

    /// The learner asks for the earlier part to be summarised.
    func compact() {
        guard canCompact else { return }
        compactionProblem = nil
        isCompacting = true
        compactTask = Task { [weak self] in
            guard let self else { return }
            let ok = (try? await runCompaction(of: finishedMessages)) ?? false
            isCompacting = false
            if ok {
                // The next question starts a session from the summary.
                session = nil
                toldCard = nil
                toldFree = false
            } else if let kind = lastCompactionFailure {
                compactionProblem = AIText.chatProblem(kind, engineName: engine.name, learning: learner.learning)
            }
        }
    }

    func ask(_ question: String) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isCompacting,
              let turn = conversation.begin(text)
        else { return }

        failure = nil
        compactionProblem = nil
        memoryTask?.cancel()
        if let last = conversation.messages.last { answering = (turn, last.id) }
        // The question is on disk before the answer arrives.
        record()
        task = Task { [weak self] in
            await self?.answer(text, turn: turn, retrying: true)
            self?.conversation.finish(turn: turn)
            self?.record()
            self?.listen(to: text)
        }
    }

    func stop() {
        task?.cancel()
        compactTask?.cancel()
        memoryTask?.cancel()
    }

    /// Something the model should know with the next question, said by the
    /// app (the dictation's figures at the end of a sitting).
    func addNote(_ text: String) {
        outcomeNotes.append(text)
    }

    /// Forgets the conversation; the card stays.
    func startOver() {
        task?.cancel()
        compactTask?.cancel()
        memoryTask?.cancel()
        memoryMarks = []
        compaction = nil
        compactionMarks = []
        compactingAfter = nil
        compactionProblem = nil
        isCompacting = false
        nextSummary = nil
        nextLeftOut = 0
        conversation.startOver()
        starts = [:]
        startedIDs = []
        proposals = [:]
        changeMarks = []
        applyProblems = [:]
        outcomeNotes = []
        answering = nil
        session = nil
        toldCard = nil
        toldFree = false
        failure = nil
        // The conversation so far stays in its file; the next question opens
        // another.
        chatRecord = chatRecord?.restarted()
    }

    /// Writes the conversation down. A conversation with no question in it is
    /// not worth a file.
    private func record() {
        guard let chats, var chat = chatRecord else { return }
        let all = finishedMessages
        guard all.contains(where: { $0.role == .learner }) else { return }
        chat.messages = all
        chat.compaction = compaction
        chat.compactionMarks = compactionMarks
        chat.memoryMarks = memoryMarks
        chat.changeMarks = changeMarks
        chat.updatedAt = .now
        chat.model = ChatModel(choice: engine.choice.stored, name: engine.name)
        chatRecord = chat
        chats.save(chat)
    }

    /// Every message so far, as kept on disk. An answer that has not started is
    /// left out; one an earlier AI gave keeps that AI's name.
    private var finishedMessages: [ChatMessage] {
        conversation.messages.compactMap { ChatMessage($0, model: $0.isLearner ? nil : ($0.model ?? engine.name)) }
    }

    private func request(question: String, history: [ChatMessage]) -> ContextRequest {
        ContextRequest(
            instructions: instructions, card: card.map(AssistantText.card), summary: compaction?.summary,
            history: history, question: question, hasPicture: picture != nil && isFirstPrompt)
    }

    // MARK: - Memory

    private var writesMemory: Bool {
        // Apple's model is too weak to be trusted with what to remember
        // (DECISIONS п. 143): it reads the memory and never writes it.
        memory?.memory.isOn == true && engine.choice != .apple
    }

    /// After an answer, asks the model, apart from the conversation, whether
    /// the learner said something worth remembering.
    private func listen(to question: String) {
        guard writesMemory, let memory, failure == nil,
              let answer = finishedMessages.last, answer.role == .wordy,
              !answer.isProblem, !answer.text.isEmpty
        else { return }
        let worker = engine.makeSession(
            instructions: MemoryText.extractionInstructions(learning: learner.learning),
            tools: [], history: [])
        let request = MemoryText.extractionRequest(
            question: question, answer: answer.text,
            known: memory.facts(for: profileID).map(\.text))
        memoryTask = Task { [weak self] in
            guard let reply = try? await worker.respond(
                AIPrompt(text: request), options: AIOptions(temperature: 0, maximumTokens: 60))
            else { return }
            guard let self, !Task.isCancelled, let found = MemoryText.parse(reply) else { return }
            if !found.isGeneral && profileID == nil { return }
            guard let fact = memory.remember(
                found.text, profileID: found.isGeneral ? nil : profileID,
                source: .chat, chatID: chatRecord?.id)
            else { return }
            memoryMarks.append(MemoryMark(beforeMessageID: answer.id, factID: fact.id, date: .now))
            // The model has just heard it; the next question needs no new session.
            if toldRevision == memory.revision - 1 { toldRevision = memory.revision }
            record()
        }
    }

    func fact(for mark: MemoryMark) -> MemoryFact? {
        memory?.memory.facts.first { $0.id == mark.factID }
    }

    /// Takes the fact back.
    func forget(_ mark: MemoryMark) {
        memory?.forget(id: mark.factID)
        memoryMarks.removeAll { $0.factID == mark.factID }
        if toldRevision == (memory?.revision ?? 0) - 1 { toldRevision = memory?.revision }
        record()
    }

    /// The learner's own words for the fact; the model hears them with the
    /// next question.
    func edit(_ mark: MemoryMark, text: String) {
        memory?.edit(id: mark.factID, text: text)
    }

    // MARK: - Answering

    /// Makes sure the session the question goes to holds what fits: the
    /// earlier part summarised by the model when the request would not fit,
    /// cut without a model when that fails (DECISIONS п. 136).
    private func prepare(question: String, before: [ChatMessage], minimal: Bool) async throws {
        if minimal {
            session = makeSession(history: [])
            toldCard = nil
            toldFree = false
            nextSummary = nil
            nextLeftOut = 0
            return
        }
        var request = request(question: question, history: ChatContext.pending(messages: before, compaction: compaction))
        if ChatContext.needsCompaction(request, window: window) {
            if try await runCompaction(of: before) {
                request.summary = compaction?.summary
                request.history = ChatContext.pending(messages: before, compaction: compaction)
            }
            // The session that was there holds the overfull context.
            session = nil
            toldCard = nil
            toldFree = false
        }
        if session != nil, memory?.revision != toldRevision {
            // What Wordy remembers has changed: the session is made again,
            // from the same conversation, with the new instructions.
            session = nil
            toldCard = nil
            toldFree = false
        }
        if session == nil {
            let slice = ChatContext.slice(request, window: window)
            nextSummary = slice.summary
            nextLeftOut = slice.leftOut
            session = makeSession(history: slice.history)
        }
    }

    /// Asks the model to summarise what the plan says. False when there is
    /// nothing to summarise or the model could not; the conversation then
    /// goes on cut instead.
    private func runCompaction(of before: [ChatMessage]) async throws -> Bool {
        let pending = ChatContext.pending(messages: before, compaction: compaction)
        let compactionBefore = compaction?.summary
        let plan = ChatContext.compactionPlan(messages: pending, previousSummary: compactionBefore, window: window)
        guard !plan.summarize.isEmpty, let through = plan.throughMessageID else { return false }
        isCompacting = true
        compactingAfter = before.last?.id
        defer {
            isCompacting = false
            compactingAfter = nil
        }
        lastCompactionFailure = nil
        let worker = engine.makeSession(instructions: AssistantText.compactionInstructions, tools: [], history: [])
        do {
            let text = try await worker.respond(
                AIPrompt(text: AssistantText.compactionRequest(previousSummary: compaction?.summary, messages: plan.summarize)),
                options: AIOptions(temperature: 0.2, maximumTokens: ChatContext.summaryReserve))
            let summary = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !summary.isEmpty else { return false }
            compaction = ChatCompaction(summary: summary, throughMessageID: through, date: .now)
            if let anchor = before.last?.id {
                let covered = (plan.dropped + plan.summarize).reduce(ChatContext.estimate(compactionBefore ?? "")) {
                    $0 + ChatContext.estimate($1)
                }
                compactionMarks.append(CompactionMark(
                    afterMessageID: anchor,
                    savedTokens: max(0, covered - ChatContext.estimate(summary)),
                    date: .now))
            }
            record()
            return true
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            lastCompactionFailure = error as? AIFailure ?? .other(error.localizedDescription)
            return false
        }
    }

    private func answer(_ question: String, turn: Int, retrying: Bool) async {
        do {
            // The last message kept is this question: its answer has not begun.
            try await prepare(question: question, before: Array(finishedMessages.dropLast()), minimal: !retrying)
        } catch {
            conversation.cancel(turn: turn)
            return
        }
        guard conversation.isCurrent(turn), let session else { return }
        let prompt = AIPrompt(text: composePrompt(for: question), image: isFirstPrompt ? picture : nil)
        callMemory.forget()
        toldCard = card
        toldFree = true

        // Low, because an explanation of grammar is not the place for variety.
        let options = AIOptions(
            temperature: 0.3, maximumTokens: acts ? WordyToolbox.answerTokens : 500,
            thinks: canThink && UserDefaults.standard.bool(forKey: Self.thinksKey))

        do {
            for try await reply in session.replies(prompt, options: options) {
                try Task.checkCancellation()
                conversation.write(reply, turn: turn)
            }
            // A stream may end quietly when it is cancelled.
            if Task.isCancelled {
                if let id = answering?.messageID { starts[id] = nil; proposals[id] = nil }
                conversation.cancel(turn: turn)
                return
            }
            if conversation.answer(of: turn).isEmpty {
                if let id = answering?.messageID, let start = starts[id] {
                    // The model called the tool and said nothing: the app says what is ready.
                    conversation.write(start.readyLine, turn: turn)
                } else if let id = answering?.messageID, proposals[id] != nil {
                    conversation.write(WordyToolbox.proposedLine, turn: turn)
                } else {
                    conversation.write(String(localized: "No answer came back. Try asking another way."), isProblem: true, turn: turn)
                }
            }
        } catch is CancellationError {
            if let id = answering?.messageID { starts[id] = nil; proposals[id] = nil }
            conversation.cancel(turn: turn)
        } catch AIFailure.contextFull where retrying {
            guard conversation.isCurrent(turn) else { return }
            // The conversation outgrew what the model can hold. The card and
            // the question are what matter; the rest is let go.
            conversation.write("", turn: turn)
            await answer(question, turn: turn, retrying: false)
        } catch {
            let kind = error as? AIFailure ?? .other(error.localizedDescription)
            failure = kind
            conversation.write(
                AIText.chatProblem(kind, engineName: engine.name, learning: learner.learning),
                isProblem: true,
                turn: turn
            )
        }
    }

    private func composePrompt(for question: String) -> String {
        var parts: [String] = []
        if !isFirstPrompt {
            if let told = toldCard, let card, told.isRevealed != card.isRevealed { parts.append(AssistantText.revealState(card)) }
        } else {
            if let card { parts.append(AssistantText.card(card)) }
            if let nextSummary { parts.append(AssistantText.summary(nextSummary)) }
            if nextLeftOut > 0 { parts.append(AssistantText.leftOut(nextLeftOut)) }
            nextSummary = nil
            nextLeftOut = 0
        }
        if let card, let withheld = AssistantText.withheld(card) { parts.append(withheld) }
        if let facts = AssistantText.libraryFacts(AssistantText.mentionedWords(in: question, library: library)) {
            parts.append(facts)
        }
        parts += outcomeNotes
        outcomeNotes = []
        parts.append(AssistantText.question(question))
        parts.append(AssistantText.replyLanguage(language(of: question)))
        return parts.joined(separator: "\n\n")
    }

    /// The language a question is written in, by name. A question too short to
    /// tell — "baden?" — keeps the language of the last one, and the first
    /// one falls back to the language the Mac is set to.
    ///
    /// A short question leans towards the languages the learner uses: "Знаю
    /// ли я слово Wasser?" reads as Ukrainian to the recogniser, with Russian
    /// its second guess, and the answer came back in Ukrainian. A second guess
    /// that is one of the learner's languages wins over a first that is not;
    /// a question really written in another language keeps it.
    private func language(of question: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(question)
        let guesses = recognizer.languageHypotheses(withMaximum: 3).sorted { $0.value > $1.value }
        let expected = guesses.first { expectedLanguages.contains($0.key.rawValue) && $0.value >= 0.02 }
        if let (language, confidence) = expected ?? guesses.first,
           confidence >= 0.02,
           question.split(whereSeparator: \.isWhitespace).count >= 2 || lastLanguage == nil {
            let name = LanguageCatalog.englishName(for: language.rawValue)
            lastLanguage = name
            return name
        }
        if let lastLanguage { return lastLanguage }
        let system = Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier } ?? "en"
        return LanguageCatalog.englishName(for: system)
    }

    private func makeSession(history: [ChatMessage]) -> any AISession {
        toldRevision = memory?.revision
        let made = engine.makeSession(
            instructions: instructions,
            tools: (searches ? [Self.librarySearch(in: library, current: card?.word ?? "")] : [])
                + (acts ? actions.map { WordyToolbox.tools(
                    listWriting($0),
                    languages: (learner.learning, learner.meanings),
                    memory: callMemory,
                    started: { [weak self] in self?.attach($0) },
                    proposed: { [weak self] in self?.propose($0) ?? .nothingToDo }) } ?? [] : []),
            history: AIHistoryEntry.from(history)
        )
        session = made
        return made
    }

    /// The tools' source with a way to write a list of words: a session of
    /// the same AI, without tools, for a deck on a topic (`TopicDeck`).
    /// The calls of the answer being written, to catch one made again.
    private let callMemory = WordyCallMemory()

    private func listWriting(_ source: WordyToolSource) -> WordyToolSource {
        var source = source
        let engine = engine
        source.writeList = { instructions, request, tokens in
            let session = engine.makeSession(instructions: instructions, tools: [])
            return try await session.respond(
                AIPrompt(text: request),
                options: AIOptions(temperature: 0.6, maximumTokens: tokens))
        }
        return source
    }

    /// A tool said something is ready to start: the button goes under the
    /// answer being written.
    private func attach(_ start: WordyStart) {
        guard let answering, conversation.isCurrent(answering.turn) else { return }
        starts[answering.messageID] = start
    }

    /// A tool proposed changes: they join the card under the answer being
    /// written. Turned down, the earlier card stays as it was.
    private func propose(_ proposal: WordyProposal) -> WordyRefusal? {
        guard let answering, conversation.isCurrent(answering.turn) else { return .nothingToDo }
        if let old = proposals[answering.messageID] {
            switch WordyChanges.combine(old, proposal) {
            case .success(let merged): proposals[answering.messageID] = merged
            case .failure(let refusal): return refusal
            }
        } else {
            proposals[answering.messageID] = proposal
        }
        return nil
    }

    // MARK: - Cards of changes

    /// Apply: writes the card through the store and keeps the receipt.
    func apply(_ messageID: UUID) {
        guard let proposal = proposals[messageID], let actions else { return }
        proposals[messageID] = nil
        switch actions.apply(proposal) {
        case .success(let receipt):
            applyProblems[messageID] = nil
            changeMarks.append(WordyChangeMark(messageID: messageID, receipt: receipt))
            outcomeNotes.append(WordyToolbox.appliedNote)
            record()
        case .failure(let refusal):
            applyProblems[messageID] = refusal.message
        }
    }

    /// Not now: the card goes, nothing is written.
    func dismissProposal(_ messageID: UUID) {
        guard proposals[messageID] != nil else { return }
        proposals[messageID] = nil
        outcomeNotes.append(WordyToolbox.dismissedNote)
    }

    /// Undo of an applied card, from its receipt.
    func undo(_ messageID: UUID) {
        guard let index = changeMarks.firstIndex(where: { $0.messageID == messageID && $0.undoneAt == nil }),
              let actions else { return }
        let result = actions.undo(changeMarks[index].receipt)
        changeMarks[index].undoneAt = actions.now()
        changeMarks[index].kept = result.keptStudied + result.keptEdited
        outcomeNotes.append(WordyToolbox.undoneNote)
        record()
    }

    func changeMark(for messageID: UUID) -> WordyChangeMark? {
        changeMarks.first { $0.messageID == messageID }
    }

    func cardSections(for messageID: UUID) -> [WordyCardSection] {
        guard let proposal = proposals[messageID], let actions else { return [] }
        return WordyCard.sections(for: proposal, in: actions.library())
    }

    func appliedLine(for mark: WordyChangeMark) -> String {
        WordyCard.appliedLine(mark.receipt, in: actions?.library() ?? Library())
    }

    func undoneLine(for mark: WordyChangeMark) -> String {
        WordyCard.undoneLine(kept: mark.kept)
    }

    /// What the button under an answer opens, once.
    func start(_ messageID: UUID) -> WordyStart? {
        guard let start = starts[messageID], !startedIDs.contains(messageID) else { return nil }
        startedIDs.insert(messageID)
        return start
    }

    /// Lets the assistant look through the learner's own words.
    nonisolated static func librarySearch(in words: [WordFact], current: String) -> AITool {
        // Its texts come from the prompts (F41); these are the standard ones.
        WordyPrompts.current.described(AITool(
            name: AssistantText.searchToolName,
            description: "Looks up words the learner already has in their library. Call it whenever the learner asks what words they have or know. Pass one short English keyword for the topic or the word, such as water, food or house.", // not UI: a tool description for the model
            parameters: [.init(name: "keyword", description: "One short English keyword, such as water")], // not UI: a tool description for the model
            call: { arguments in
                let embedding = NLEmbedding.wordEmbedding(for: .english)
                return AssistantText.findWords(arguments["keyword"] ?? "", in: words, excluding: current) { word, keyword in
                    // Close enough that "water" finds "sea" and not "table".
                    guard let embedding else { return false }
                    return embedding.distance(between: word, and: keyword) < 0.9
                }
            }
        ))
    }
}
