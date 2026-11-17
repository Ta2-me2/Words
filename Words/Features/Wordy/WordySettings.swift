import SwiftUI

/// Settings › Wordy: what Wordy remembers about the learner, to read, correct
/// and take back (F28, DECISIONS п. 145).
struct WordySettings: View {
    @Environment(MemoryStore.self) private var memory
    @Environment(LibraryStore.self) private var store

    @State private var confirmingForgetAll = false
    @State private var newFact = ""

    private var isOn: Bool { memory.memory.isOn }

    /// The profiles that have a fact, in the library's order.
    private var profiles: [LanguageProfile] {
        store.library.profiles.filter { profile in
            memory.memory.facts.contains { $0.profileID == profile.id }
        }
    }

    /// Facts of a language that is no longer in the library.
    private var orphans: [MemoryFact] {
        let known = Set(store.library.profiles.map(\.id))
        return sorted(memory.memory.facts.filter { $0.profileID != nil && !known.contains($0.profileID!) })
    }

    private func sorted(_ facts: [MemoryFact]) -> [MemoryFact] {
        facts.sorted { $0.date > $1.date }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Let Wordy remember what you tell him", isOn: Binding(
                    get: { memory.memory.isOn },
                    set: { memory.setOn($0) }
                ))
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wordy notes things like how you like answers. Turned off, he neither writes nor reads them.")
                    if let name = memory.setAside {
                        Text("A memory file that could not be read was set aside as \(name).")
                    }
                }
            }

            Section("General") {
                let general = sorted(memory.memory.facts.filter { $0.profileID == nil })
                if general.isEmpty {
                    Text("Nothing yet.").foregroundStyle(.secondary)
                }
                ForEach(general) { FactRow(fact: $0) }
                TextField("Add a fact…", text: $newFact)
                    .onSubmit(addFact)
            }
            .disabled(!isOn)

            ForEach(profiles) { profile in
                Section(profile.displayName) {
                    ForEach(sorted(memory.memory.facts.filter { $0.profileID == profile.id })) { FactRow(fact: $0) }
                }
                .disabled(!isOn)
            }

            if !orphans.isEmpty {
                Section("Languages no longer in your library") {
                    ForEach(orphans) { FactRow(fact: $0) }
                }
                .disabled(!isOn)
            }

            Section {
                Button("Forget everything…", role: .destructive) {
                    confirmingForgetAll = true
                }
                .disabled(memory.memory.facts.isEmpty)
            } footer: {
                Text("Your words and chats are not affected.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 560)
        .confirmationDialog(
            "Forget everything Wordy remembers about you?",
            isPresented: $confirmingForgetAll,
            titleVisibility: .visible
        ) {
            Button("Forget Everything", role: .destructive) { memory.forgetAll() }
        } message: {
            Text("Wordy will forget everything he remembers about you. Your words and chats stay.")
        }
    }

    private func addFact() {
        memory.remember(newFact, profileID: nil, source: .learner, chatID: nil)
        newFact = ""
    }
}

/// One remembered fact: its text to correct where it stands, where it came
/// from, and the bin.
private struct FactRow: View {
    let fact: MemoryFact

    @Environment(MemoryStore.self) private var memory
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Fact", text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onSubmit(commit)
                Text(origin)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                memory.forget(id: fact.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Forget this")
            .accessibilityLabel("Forget this")
        }
        .onAppear { text = fact.text }
        .onChange(of: fact.text) { _, new in if !isFocused { text = new } }
        .onChange(of: isFocused) { _, focused in if !focused { commit() } }
    }

    /// An empty text puts the old one back; the fact is taken back with the bin.
    private func commit() {
        let tidy = WordyMemory.tidy(text)
        if tidy.isEmpty {
            text = fact.text
        } else if tidy != fact.text {
            memory.edit(id: fact.id, text: tidy)
            text = tidy
        }
    }

    private var origin: LocalizedStringResource {
        switch fact.source {
        case .chat: "From a chat · \(fact.date.formatted(.dateTime.day().month(.abbreviated)))"
        case .introduction: "From the introduction"
        case .learner: "Added by you"
        }
    }
}
