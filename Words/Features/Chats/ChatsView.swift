import AppKit
import SwiftUI

/// Every conversation with Wordy in the language: the list on the left,
/// the open one on the right (F27, С10). The list shows the current chats or
/// Archive; ⌘- and ⇧-click pick several to archive or delete together
/// (DECISIONS п. 185).
struct ChatsView: View {
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(ChatStore.self) private var chats
    @Environment(AIHub.self) private var ai
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var shelf: [Chat] = []
    @State private var unreadable = 0
    @State private var query = ""
    @State private var picking = ChatPicking()
    @State private var showsArchive = false
    /// A new chat that has had no question yet, so that it is not on disk.
    @State private var draft: Chat?
    @State private var pendingDeletion: [Chat] = []
    /// What Wordy is doing in the open chat, for the one Wordy that moves
    /// between the middle of the page and the chat's header.
    @State private var wordyLayer: WordyLayer = .idle

    /// The open chat; nil while none or several are picked.
    private var selection: UUID? { picking.open }

    private var visible: [Chat] {
        ChatSearch.filter(shelf.filter { $0.isArchived == showsArchive }, query: query)
    }

    private var selected: Chat? {
        guard let selection else { return nil }
        return shelf.first { $0.id == selection } ?? (draft?.id == selection ? draft : nil)
    }

    /// The picked chats on the shelf, as the list shows them.
    private var picked: [Chat] {
        visible.filter { picking.contains($0.id) }
    }

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: 290)
            Divider()
            detailArea
        }
        .navigationTitle("Chats")
        .searchable(text: $query, placement: .toolbar, prompt: "Search chats")
        .toolbar {
            ToolbarItem {
                Button("New Chat", systemImage: "square.and.pencil", action: newChat)
                    .help("New Chat")
            }
        }
        .task(id: chats.outsideSaves) { await reload() }
        // File → New Chat (Д-031).
        .onChange(of: router.command, initial: true) {
            guard router.command == .newChat else { return }
            router.command = nil
            newChat()
        }
        .alert(
            "Delete \(pendingDeletion.count) chats?",
            isPresented: .init(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
        ) {
            Button("Delete", role: .destructive) {
                delete(pendingDeletion)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone. Your words stay in your library.")
        }
    }

    // MARK: - The list

    private var list: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $showsArchive) {
                Text("Chats").tag(false)
                Text("Archive").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .onChange(of: showsArchive) { picking.pick(nil) }

            if visible.isEmpty {
                VStack {
                    Spacer()
                    Text(emptyListText)
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(visible) { chat in
                            ChatRow(
                                chat: chat,
                                isSelected: picking.contains(chat.id),
                                deleted: chat.cardStatus(in: store.library) == .deleted
                            )
                            .onTapGesture { click(chat) }
                            .contextMenu { menu(for: chat) }
                        }
                    }
                    .padding(10)
                }
                // ⌘A picks every chat in the list; ⌫ asks to delete the picked.
                .focusable()
                .focusEffectDisabled()
                .onCommand(#selector(NSResponder.selectAll(_:))) { picking.pickAll(visible.map(\.id)) }
                .onDeleteCommand { if !picked.isEmpty { pendingDeletion = picked } }
            }
            if unreadable > 0 {
                Text("\(unreadable) chats couldn’t be read and were left as they were.")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .padding(10)
            }
        }
    }

    private var emptyListText: LocalizedStringResource {
        if !query.isEmpty { return "Nothing found" }
        return showsArchive ? "Nothing in Archive" : "No conversations yet"
    }

    /// A click picks one chat; ⌘ adds or takes away one, ⇧ a run of them.
    private func click(_ chat: Chat) {
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let kind: ChatPicking.Click = flags.contains(.command) ? .toggle : flags.contains(.shift) ? .range : .plain
        picking.click(chat.id, kind, in: visible.map(\.id))
    }

    /// On a picked chat, the menu acts on all the picked; on another, on it
    /// alone.
    @ViewBuilder
    private func menu(for chat: Chat) -> some View {
        let targets = picking.contains(chat.id) ? picked : [chat]
        if !picking.isSelecting || !picking.contains(chat.id) {
            Button("Select", systemImage: "checkmark.circle") { picking.startSelecting(chat.id) }
            Divider()
        }
        if showsArchive {
            Button("Move to Chats", systemImage: "tray.and.arrow.up") { archive(targets, false) }
        } else {
            Button("Archive", systemImage: "archivebox") { archive(targets, true) }
        }
        Divider()
        Button("Delete…", role: .destructive) {
            pendingDeletion = targets
        }
    }

    // MARK: - The open chat

    /// Wordy's size in the middle of the page, and the box the open chat's
    /// header keeps for him.
    private static let bigWordy: CGFloat = 150
    private static let smallBox: CGFloat = 50

    /// The page, and the one Wordy on it: in the middle while no chat is
    /// open, and in the header's corner once one is, scaled down on the way.
    /// With Reduce Motion it does not travel: it fades out of one place and
    /// into the other (Д-028).
    private var detailArea: some View {
        GeometryReader { geometry in
            let open = selected != nil
            let scale = Self.smallBox / (Self.bigWordy * 1.25)
            ZStack(alignment: .topLeading) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                WordyBadge(layer: open ? wordyLayer : .idle, size: Self.bigWordy)
                    .scaleEffect(open ? scale : 1)
                    .position(
                        x: open ? 16 + Self.smallBox / 2 : geometry.size.width / 2,
                        y: open ? 8 + Self.smallBox / 2 : geometry.size.height / 2 - 71
                    )
                    .allowsHitTesting(false)
                    // A new Wordy for each place, so the old one fades out
                    // where it is rather than moving.
                    .id(reduceMotion ? open : false)
                    .transition(.opacity)
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.25) : .smooth(duration: 0.55), value: open)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let chat = selected {
            ChatConversation(
                chat: chat, profile: profile, layer: $wordyLayer, close: { picking.pick(nil) }
            ) { await reload() }
                .id(chat.id)
        } else if picking.isPicking {
            VStack(spacing: 14) {
                Color.clear.frame(width: Self.bigWordy * 1.25, height: Self.bigWordy * 1.25)
                Text("\(picked.count) chats selected")
                    .font(.title3.weight(.medium))
                HStack(spacing: 10) {
                    if showsArchive {
                        Button("Move to Chats", systemImage: "tray.and.arrow.up") { archive(picked, false) }
                    } else {
                        Button("Archive", systemImage: "archivebox") { archive(picked, true) }
                    }
                    Button("Delete…", systemImage: "trash", role: .destructive) { pendingDeletion = picked }
                }
                .controlSize(.large)
                .disabled(picked.isEmpty)
                Text("Click chats to add or remove them. Esc to stop selecting.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
            }
            // Esc: nothing picked, back to the page where no chat is open.
            .background {
                Button("Stop Selecting") { picking.pick(nil) }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        } else {
            VStack(spacing: 14) {
                // Where Wordy stands, drawn above.
                Color.clear.frame(width: Self.bigWordy * 1.25, height: Self.bigWordy * 1.25)
                Text(shelf.isEmpty ? "Ask Wordy anything" : "Pick a chat, or start a new one")
                    .font(.title3.weight(.medium))
                Text("Chats from reviews show up here too.")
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
        showsArchive = false
        picking.pick(chat.id)
    }

    private func delete(_ doomed: [Chat]) {
        let ids = Set(doomed.map(\.id))
        picking.keep(only: Set(visible.map(\.id)).subtracting(ids))
        if let draft, ids.contains(draft.id) { self.draft = nil }
        Task {
            for id in ids { await chats.delete(id: id) }
            await reload()
        }
    }

    /// Into Archive or back. The chats keep their place by date: putting one
    /// away is not talking in it. The open chat closes first, so that it
    /// cannot write itself back without the change.
    private func archive(_ moving: [Chat], _ archived: Bool) {
        let ids = Set(moving.map(\.id))
        picking.pick(nil)
        let now = Date.now
        for index in shelf.indices where ids.contains(shelf[index].id) {
            shelf[index].archivedAt = archived ? now : nil
            chats.save(shelf[index])
        }
        Task { await reload() }
    }

    private func reload() async {
        await chats.flush()
        let all = await chats.loadAll()
        shelf = all.chats.filter { $0.profileID == profile.id }
        unreadable = all.unreadable.count
        if let draft, shelf.contains(where: { $0.id == draft.id }) { self.draft = nil }
        var known = Set(shelf.map(\.id))
        if let draft { known.insert(draft.id) }
        picking.keep(only: known)
    }
}

private struct ChatRow: View {
    let chat: Chat
    let isSelected: Bool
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
            let when = chat.updatedAt.formatted(.relative(presentation: .named))
            (deleted
                ? Text("\(chat.origin.title) · \(when) · word deleted")
                : Text("\(chat.origin.title) · \(when)"))
                .font(.caption2)
                .foregroundStyle(Palette.secondaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Each chat in a glass outline of its own, so that one can be told
        // from the next; the page behind is the same as the chat's.
        .background(.primary.opacity(isSelected ? 0.10 : 0.04), in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.primary.opacity(isSelected ? 0.55 : 0.30), .primary.opacity(isSelected ? 0.22 : 0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: isSelected ? 1.25 : 0.75
                )
        }
        .contentShape(.rect(cornerRadius: 14, style: .continuous))
        .animation(.easeOut(duration: 0.15), value: isSelected)
    }
}

/// One conversation, open: the same chat window as beside a card, with the
/// card's context restored (С10).
private struct ChatConversation: View {
    let chat: Chat
    let profile: LanguageProfile
    /// What Wordy is doing, told to the page that draws him.
    @Binding var layer: WordyLayer
    /// Esc: back to no chat chosen.
    let close: () -> Void
    let didWrite: () async -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(ChatStore.self) private var chats
    @Environment(MemoryStore.self) private var memory
    @Environment(AIHub.self) private var ai
    @Environment(AppClock.self) private var clock
    @Environment(CompanionInstaller.self) private var installer
    @Environment(Router.self) private var router

    @State private var assistant: CardAssistant?
    @State private var escapeMonitor = EscapeMonitor()

    var body: some View {
        VStack(spacing: 0) {
            if let assistant {
                header(assistant)
                AssistantPanel(
                    assistant: assistant,
                    readiness: ai.engine.readiness,
                    alternatives: AIAlternatives.live(besides: assistant.engine, installer: installer),
                    answerWith: { answer(again: assistant, with: $0) },
                    saveAnswer: saver,
                    start: { router.launch($0) },
                    fullPage: true
                )
            }
        }
        // Esc, wherever the keyboard is in the chat: back to the page where
        // no chat is chosen.
        .background {
            Button("Close Chat", action: close)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .onAppear { startWatchingEscape() }
        .onDisappear { stopWatchingEscape() }
        .onChange(of: assistant?.wordyLayer, initial: true) { layer = assistant?.wordyLayer ?? .idle }
        .task { assistant = make(chat: chat) }
        .onChange(of: ai.choice) {
            guard let old = assistant else { return }
            assistant = make(chat: old.chatRecord ?? chat)
        }
        .onChange(of: assistant?.chatRecord?.updatedAt) { Task { await didWrite() } }
    }

    private func header(_ assistant: CardAssistant) -> some View {
        HStack(spacing: 10) {
            // Wordy himself is drawn by the page and lands here.
            Color.clear.frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 1) {
                Text(chat.title).font(.headline).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(Palette.secondaryText)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var subtitle: String {
        var parts = [chat.origin.title]
        if chat.cardStatus(in: store.library) == .deleted { parts.append(String(localized: "the word was deleted")) }
        return parts.joined(separator: " · ")
    }

    /// Only for a chat about a word that is still in the library.
    private var saver: ((String, AnswerTarget) -> Bool)? {
        guard let card = chat.card, chat.cardStatus(in: store.library) == .present else { return nil }
        return { text, target in store.put(answer: text, as: target, on: card.entryID) }
    }

    /// Esc is taken before the field sees it: a field that is typing, or one
    /// that has just been used, would otherwise only let go of the cursor.
    /// Left alone while a popover or a sheet has the keyboard, and while a
    /// word is being composed.
    private func startWatchingEscape() {
        stopWatchingEscape()
        let close = close
        escapeMonitor.token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
                  let window = event.window, window.canBecomeMain, window.sheets.isEmpty,
                  (window.firstResponder as? NSTextView)?.hasMarkedText() != true
            else { return event }
            close()
            return nil
        }
    }

    private func stopWatchingEscape() {
        if let token = escapeMonitor.token { NSEvent.removeMonitor(token) }
        escapeMonitor.token = nil
    }

    private func make(chat: Chat) -> CardAssistant {
        let entry = chat.card.flatMap { store.library.entry(id: $0.entryID) }
        // A dictation chat is about the phrase, which the chat remembers; the
        // word it came from is not what was asked about.
        let brief: CardBrief? = chat.origin == .dictation
            ? chat.card.map { remembered in
                var phrase = CardBrief(remembered: remembered)
                phrase.isDictation = true
                return phrase
            }
            : (entry.map { CardBrief(entry: $0, profile: profile, library: store.library) }
                ?? chat.card.map(CardBrief.init(remembered:)))
        return CardAssistant(
            entryID: chat.card?.entryID,
            learner: LearnerBrief(profile: profile, library: store.library, streakAsOf: clock.now, isPractice: false),
            card: brief,
            picture: nil,
            library: store.library.wordFacts(in: profile),
            languageCodes: [profile.learningCode, profile.nativeCode],
            engine: ai.engine,
            chat: chat,
            chats: chats,
            memory: memory,
            profileID: profile.id,
            trends: LearnerTrends.make(library: store.library, profile: profile, asOf: clock.now),
            actions: WordyToolSource(profileID: profile.id, store: store, now: { [clock] in clock.now })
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

/// Holds the key monitor between redraws.
private final class EscapeMonitor {
    var token: Any?
}
