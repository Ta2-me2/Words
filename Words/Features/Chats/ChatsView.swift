import SwiftUI

/// Every conversation with Wordy in the language: the list on the left,
/// the open one on the right (F27, С10).
struct ChatsView: View {
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(ChatStore.self) private var chats
    @Environment(AIHub.self) private var ai

    @State private var shelf: [Chat] = []
    @State private var unreadable = 0
    @State private var query = ""
    @State private var selection: UUID?
    /// A new chat that has had no question yet, so that it is not on disk.
    @State private var draft: Chat?
    @State private var pendingDeletion: Chat?

    private var visible: [Chat] {
        ChatSearch.filter(shelf, query: query)
    }

    private var selected: Chat? {
        guard let selection else { return nil }
        return shelf.first { $0.id == selection } ?? (draft?.id == selection ? draft : nil)
    }

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: 290)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Chats")
        .searchable(text: $query, placement: .toolbar, prompt: "Search chats")
        .toolbar {
            ToolbarItem {
                Button("New Chat", systemImage: "square.and.pencil", action: newChat)
                    .help("Start a new conversation with Wordy")
            }
        }
        .task { await reload() }
        .alert(
            "Delete this chat?",
            isPresented: .init(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { chat in
            Button("Delete Chat", role: .destructive) { delete(chat) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The conversation is removed from this Mac and cannot be brought back. The word stays in your library.")
        }
    }

    // MARK: - The list

    private var list: some View {
        VStack(spacing: 0) {
            if visible.isEmpty {
                VStack {
                    Spacer()
                    Text(shelf.isEmpty ? "No conversations yet" : "Nothing found")
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(selection: $selection) {
                    ForEach(visible) { chat in
                        ChatRow(chat: chat, deleted: chat.cardStatus(in: store.library) == .deleted)
                            .tag(chat.id)
                            .contextMenu {
                                Button("Delete…", role: .destructive) { pendingDeletion = chat }
                            }
                    }
                }
                .listStyle(.sidebar)
            }
            if unreadable > 0 {
                Text("\(unreadable) \(unreadable == 1 ? "chat" : "chats") couldn’t be read and \(unreadable == 1 ? "was" : "were") left as \(unreadable == 1 ? "it was" : "they were").")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .padding(10)
            }
        }
    }

    // MARK: - The open chat

    @ViewBuilder
    private var detail: some View {
        if let chat = selected {
            ChatConversation(chat: chat, profile: profile) { await reload() }
                .id(chat.id)
        } else {
            VStack(spacing: 14) {
                WordyBadge(size: 150)
                Text(shelf.isEmpty ? "Ask Wordy anything" : "Pick a chat, or start a new one")
                    .font(.title3.weight(.medium))
                Text("Conversations from your reviews and practice end up here too.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                Button("New Chat", action: newChat)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
    }

    // MARK: - Doing

    private func newChat() {
        let chat = Chat(origin: .free, profileID: profile.id, learningCode: profile.learningCode, nativeCode: profile.nativeCode)
        draft = chat
        selection = chat.id
    }

    private func delete(_ chat: Chat) {
        Task {
            await chats.delete(id: chat.id)
            if selection == chat.id { selection = nil }
            if draft?.id == chat.id { draft = nil }
            await reload()
        }
    }

    private func reload() async {
        await chats.flush()
        let all = await chats.loadAll()
        shelf = all.chats.filter { $0.profileID == profile.id }
        unreadable = all.unreadable.count
        if let draft, shelf.contains(where: { $0.id == draft.id }) { self.draft = nil }
    }
}

private struct ChatRow: View {
    let chat: Chat
    let deleted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: chat.origin.symbol)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                Text(chat.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .strikethrough(deleted, color: Palette.secondaryText)
            }
            Text(chat.preview)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
                .lineLimit(2)
            Text("\(chat.origin.title) · \(chat.updatedAt.formatted(.relative(presentation: .named)))\(deleted ? " · word deleted" : "")")
                .font(.caption2)
                .foregroundStyle(Palette.secondaryText)
        }
        .padding(.vertical, 2)
    }
}

/// One conversation, open: the same chat window as beside a card, with the
/// card's context restored (С10).
private struct ChatConversation: View {
    let chat: Chat
    let profile: LanguageProfile
    let didWrite: () async -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(ChatStore.self) private var chats
    @Environment(AIHub.self) private var ai
    @Environment(AppClock.self) private var clock
    @Environment(CompanionInstaller.self) private var installer

    @State private var assistant: CardAssistant?

    var body: some View {
        VStack(spacing: 0) {
            if let assistant {
                header(assistant)
                GeometryReader { geometry in
                    AssistantPanel(
                        assistant: assistant,
                        readiness: ai.engine.readiness,
                        alternatives: AIAlternatives.live(besides: assistant.engine, installer: installer),
                        answerWith: { answer(again: assistant, with: $0) },
                        maxHeight: max(200, geometry.size.height - 8),
                        saveAnswer: saver
                    )
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .padding([.horizontal, .bottom], 16)
            }
        }
        .task { assistant = make(chat: chat) }
        .onChange(of: ai.choice) {
            guard let old = assistant else { return }
            assistant = make(chat: old.chatRecord ?? chat)
        }
        .onChange(of: assistant?.chatRecord?.updatedAt) { Task { await didWrite() } }
    }

    private func header(_ assistant: CardAssistant) -> some View {
        HStack(spacing: 10) {
            WordyBadge(layer: assistant.wordyLayer, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(chat.title).font(.headline).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(Palette.secondaryText)
            }
            Spacer()
            Button("New Conversation", systemImage: "arrow.counterclockwise") { assistant.startOver() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.secondaryText)
                .help("Start a new conversation about this card")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var subtitle: String {
        var parts = [chat.origin.title]
        if chat.cardStatus(in: store.library) == .deleted { parts.append("the word was deleted") }
        return parts.joined(separator: " · ")
    }

    /// Only for a chat about a word that is still in the library.
    private var saver: ((String, AnswerTarget) -> Bool)? {
        guard let card = chat.card, chat.cardStatus(in: store.library) == .present else { return nil }
        return { text, target in store.put(answer: text, as: target, on: card.entryID) }
    }

    private func make(chat: Chat) -> CardAssistant {
        let entry = chat.card.flatMap { store.library.entry(id: $0.entryID) }
        let brief = entry.map { CardBrief(entry: $0, profile: profile, library: store.library) }
            ?? chat.card.map(CardBrief.init(remembered:))
        return CardAssistant(
            entryID: chat.card?.entryID,
            learner: LearnerBrief(profile: profile, library: store.library, streakAsOf: clock.now, isPractice: false),
            card: brief,
            picture: nil,
            library: store.library.wordFacts(in: profile),
            languageCodes: [profile.learningCode, profile.nativeCode],
            engine: ai.engine,
            chat: chat,
            chats: chats
        )
    }

    /// Under an error: another AI takes over this very chat and is asked again.
    private func answer(again old: CardAssistant, with alternative: AIAlternative) {
        let question = old.lastQuestion
        ai.select(alternative.choice)
        if alternative.choice == .api { ai.refresh() }
        let fresh = make(chat: old.chatRecord ?? chat)
        assistant = fresh
        if let question, ai.engine.readiness == .ready { fresh.ask(question) }
    }
}
