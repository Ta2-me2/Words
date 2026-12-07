import SwiftUI

/// The window "Wordy's Prompts" (F41, DECISIONS п. 190): everything the app
/// tells a model, to read, change and restore.
///
/// It opens on a warning — these are the standard prompts, tuned by trial and
/// error — until the learner says not to ask again. A change is kept as it is
/// typed (`PromptStore`): the next question to Wordy already goes by it.
struct PromptEditor: View {
    static let windowID = "wordy-prompts"

    @Environment(PromptStore.self) private var store
    @AppStorage("wordyPrompts.skipWarning") private var skipWarning = false
    @State private var accepted = false
    @State private var selection: PromptKey? = .tutor

    var body: some View {
        Group {
            if accepted || skipWarning {
                editor
            } else {
                PromptWarning(skipWarning: $skipWarning) { accepted = true }
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .onAppear { store.load() }
        // Asked again the next time the window opens.
        .onDisappear { accepted = false }
    }

    private var editor: some View {
        NavigationSplitView {
            PromptList(selection: $selection)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            if let selection {
                PromptDetail(key: selection, text: store.prompts.template(selection))
                    .id(selection)
            } else {
                Text("Choose a prompt.")
                    .foregroundStyle(Palette.secondaryText)
            }
        }
    }
}

// MARK: - The warning

private struct PromptWarning: View {
    @Binding var skipWarning: Bool
    let accept: () -> Void

    @Environment(\.dismissWindow) private var dismissWindow
    @State private var dontAsk = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30))
                .foregroundStyle(Palette.warning)
                .accessibilityHidden(true)
            Text("Change Wordy’s prompts?")
                .font(.title3.weight(.semibold))
            Text("These are the standard prompts, tuned by trial and error on every AI Words supports. A change can make Wordy answer worse, or stop features that read his answers. You can restore the standard prompts at any time.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Don’t ask again", isOn: $dontAsk)
                .toggleStyle(.checkbox)
            HStack(spacing: 12) {
                Button("Cancel") { dismissWindow(id: PromptEditor.windowID) }
                    .keyboardShortcut(.cancelAction)
                Button("Show Prompts") {
                    if dontAsk { skipWarning = true }
                    accept()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: 420)
        .padding(Metrics.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - The list

private struct PromptList: View {
    @Binding var selection: PromptKey?

    @Environment(PromptStore.self) private var store
    @State private var confirmingRestoreAll = false

    var body: some View {
        List(selection: $selection) {
            ForEach(PromptGroup.allCases, id: \.self) { group in
                Section {
                    ForEach(PromptKey.allCases.filter { $0.group == group }, id: \.self) { key in
                        PromptRow(key: key).tag(key)
                    }
                } header: {
                    Text(group.title)
                }
            }
        }
        // A bar of its own, with a line above it: the list ends there and
        // does not scroll on under the button (Д-010).
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                HStack {
                    Button("Restore All…") { confirmingRestoreAll = true }
                        .disabled(store.prompts.overrides.isEmpty)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Metrics.Space.m)
                .padding(.vertical, Metrics.Space.s)
            }
            .background(.bar)
        }
        .confirmationDialog(
            "Restore all prompts to the standard ones?",
            isPresented: $confirmingRestoreAll,
            titleVisibility: .visible
        ) {
            Button("Restore All", role: .destructive) { store.restoreAll() }
        } message: {
            Text("Every change you made to Wordy’s prompts will be lost.")
        }
    }
}

private struct PromptRow: View {
    let key: PromptKey

    @Environment(PromptStore.self) private var store

    var body: some View {
        HStack(spacing: 6) {
            Text(key.title)
                .lineLimit(1)
            Spacer(minLength: 0)
            if store.outdated.contains(key) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(Palette.warning)
                    .help("The standard text has changed since you edited this prompt")
            } else if !WordyPrompts.report(store.prompts.template(key), for: key).isClean {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(Palette.warning)
                    .help("Something in this prompt may not work")
            } else if store.prompts.isChanged(key) {
                Circle()
                    .fill(Palette.selection)
                    .frame(width: 6, height: 6)
                    .help("Changed")
                    .accessibilityLabel("Changed")
            }
        }
    }
}

// MARK: - One prompt

private struct PromptDetail: View {
    let key: PromptKey

    @Environment(PromptStore.self) private var store
    @State private var draft: String
    @State private var cursor: TextSelection?
    @State private var showsStandard = false
    @State private var saving: Task<Void, Never>?

    init(key: PromptKey, text: String) {
        self.key = key
        _draft = State(initialValue: text)
    }

    private var isChanged: Bool { store.prompts.isChanged(key) }
    private var report: PromptReport { WordyPrompts.report(draft, for: key) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                notices
                TextEditor(text: $draft, selection: $cursor)
                    .font(.callout.monospaced())
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 260)
                    .background(Palette.card, in: .rect(cornerRadius: Metrics.smallRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Metrics.smallRadius, style: .continuous)
                            .strokeBorder(Palette.separator)
                    }
                    .accessibilityLabel(Text(key.title))
                placeholders
                problems
                if showsStandard { standard }
            }
            .padding(Metrics.gutter)
        }
        .onChange(of: draft) { save(after: .milliseconds(400)) }
        .onDisappear { save(after: nil) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(key.title)
                    .font(.title3.weight(.semibold))
                Spacer(minLength: 12)
                Text(isChanged ? "Changed" : "Standard")
                    .foregroundStyle(Palette.secondaryText)
                Button("Restore Standard") {
                    draft = key.standard
                    save(after: nil)
                }
                .disabled(draft == key.standard)
            }
            Text(key.usage)
                .foregroundStyle(Palette.secondaryText)
        }
    }

    @ViewBuilder private var notices: some View {
        if store.outdated.contains(key) {
            Notice(systemImage: "exclamationmark.triangle") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("The standard text of this prompt has changed in this version of Words since you edited it.")
                    HStack(spacing: 10) {
                        Button(showsStandard ? "Hide Standard" : "Show Standard") { showsStandard.toggle() }
                        Button("Keep Mine") { store.keepMine(key) }
                    }
                }
            }
        }
        if key.answerIsRead {
            Notice(systemImage: "text.badge.checkmark") {
                Text("Words reads the answer to this prompt. If the lines that describe the answer change, this feature can stop working.")
            }
        }
        if key.group == .tools {
            Notice(systemImage: "wrench.and.screwdriver") {
                Text("Words finds each parameter by the line that begins with its name. The names, which parameters are required and their values stay as they are.")
            }
        }
        if key.keepsAnswerHidden {
            Notice(systemImage: "eye.slash") {
                Text("This keeps the answer of a face-down card out of Wordy’s replies. Changed, a hint can give the answer away.")
            }
        }
    }

    @ViewBuilder private var placeholders: some View {
        if !key.placeholders.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Filled in by Words. Click to insert:")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                WrapLayout(spacing: 6) {
                    ForEach(key.placeholders, id: \.self) { placeholder in
                        Button(placeholder.token) { insert(placeholder.token) } // not UI: a placeholder, as typed in a prompt
                            .font(.callout.monospaced())
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(Text(key.about(placeholder.name)))
                    }
                }
            }
        }
    }

    @ViewBuilder private var problems: some View {
        let report = report
        if !report.isClean {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(report.unknown, id: \.self) { name in
                    StatusLabel(.warning, text: Text("Unknown placeholder {\(name)}: it goes to the model as it is."), systemImage: "exclamationmark.circle")
                }
                ForEach(report.missingFormat, id: \.self) { part in
                    StatusLabel(.warning, text: Text("Missing, and Words relies on it: \(part.trimmingCharacters(in: .whitespaces))"), systemImage: "exclamationmark.triangle")
                }
            }
            .font(.callout)
        }
    }

    private var standard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Standard text")
                .font(.callout.weight(.semibold))
            Text(key.standard)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Palette.subtleFill, in: .rect(cornerRadius: Metrics.smallRadius, style: .continuous))
        }
    }

    /// Puts a placeholder where the cursor is, or at the end.
    private func insert(_ token: String) {
        if case .selection(let range) = cursor?.indices, range.lowerBound >= draft.startIndex, range.upperBound <= draft.endIndex {
            draft.replaceSubrange(range, with: token)
        } else {
            draft += token
        }
    }

    /// Keeps the draft a moment after the last key, or at once.
    private func save(after delay: Duration?) {
        saving?.cancel()
        guard let delay else {
            store.set(key, to: draft)
            return
        }
        let text = draft
        saving = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            store.set(key, to: text)
        }
    }
}

/// A line of warning above the text.
private struct Notice<Content: View>: View {
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(Palette.warning)
                .accessibilityHidden(true)
            content
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(10)
        .background(Palette.subtleFill, in: .rect(cornerRadius: Metrics.smallRadius, style: .continuous))
    }
}

/// Settings › Wordy: how many prompts are changed, and the way to the editor.
struct WordyPromptsSection: View {
    @Environment(PromptStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section {
            LabeledContent("Wordy’s prompts") {
                HStack(spacing: 10) {
                    let changed = store.prompts.overrides.count
                    Text(changed == 0 ? "Standard" : "\(changed) changed")
                        .foregroundStyle(Palette.secondaryText)
                    Button("Edit Prompts…") { openWindow(id: PromptEditor.windowID) }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Everything Wordy is told before an AI answers. It applies to every AI and to chats from Words EX.")
                if let name = store.setAside {
                    Text("A prompts file that could not be read was set aside as \(name).")
                }
            }
        }
        .onAppear { store.load() }
    }
}
