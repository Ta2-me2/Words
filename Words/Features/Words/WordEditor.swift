import SwiftUI

/// Changing a word that is already in the library.
///
/// Adding happens on its own screen; this is the sheet that opens on a
/// double click, from the hard-to-remember list, or from the row that was just
/// added. It edits the word and leaves its schedule alone — a spelling
/// correction is not a reason to start learning something again.
struct WordEditor: View {
    let entry: Entry
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var term: String
    @State private var meaning: String
    @State private var gender: Gender?
    @State private var transcription: String
    @State private var example: String
    @State private var exampleTranslation: String
    @State private var note: String
    @State private var deckID: UUID?
    @State private var asking: WordActionRequest?

    @FocusState private var isFocused: Bool

    init(entry: Entry, profile: LanguageProfile) {
        self.entry = entry
        self.profile = profile
        _term = State(initialValue: entry.term)
        _meaning = State(initialValue: entry.meaning)
        _gender = State(initialValue: entry.gender)
        _transcription = State(initialValue: entry.transcription)
        _example = State(initialValue: entry.example)
        _exampleTranslation = State(initialValue: entry.exampleTranslation)
        _note = State(initialValue: entry.note)
        _deckID = State(initialValue: entry.deckID)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Word", subtitle: "\(profile.languagePair)")

            Form {
                Section {
                    HStack {
                        TextField(LanguageCatalog.name(for: profile.learningCode), text: $term, prompt: Text("Word"))
                            .focused($isFocused)
                            .reads(profile.learningCode)
                        if showsMark(.term) { WordyMark(fields: [.term]) }
                    }

                    HStack {
                        TextField(LanguageCatalog.name(for: profile.nativeCode), text: $meaning, prompt: Text("Meaning"))
                        if showsMark(.meaning) { WordyMark(fields: [.meaning]) }
                    }

                    HStack {
                        TextField("Said", text: $transcription, prompt: Text("Optional"))
                        if showsMark(.transcription) { WordyMark(fields: [.transcription]) }
                    }

                    if LanguageGenders.marksGender(profile.learningCode) {
                        HStack {
                            Picker("Gender", selection: $gender) {
                                ForEach(genderChoices, id: \.self) { choice in
                                    Text(choice.map {
                                        LanguageGenders.mark($0, language: profile.learningCode)?.text ?? $0.short
                                    } ?? "—").tag(choice)
                                }
                            }
                            .pickerStyle(.segmented)
                            if showsMark(.gender) { WordyMark(fields: [.gender]) }
                        }
                    }

                    if !decks.isEmpty {
                        Picker("Deck", selection: $deckID) {
                            Text("None").tag(UUID?.none)
                            Divider()
                            ForEach(decks) { deck in
                                Text(store.library.path(of: deck)).tag(Optional(deck.id))
                            }
                        }
                    }
                }

                Section("Audio") {
                    AudioEditor(entry: entry, profile: profile)
                        .padding(.vertical, 2)
                }

                Section("Drawing") {
                    AssociationEditor(
                        term: term,
                        meaning: meaning,
                        load: {
                            if let picture = entry.picture,
                               let data = try? Data(contentsOf: store.mediaURL(for: picture.file)) {
                                return .photo(data, fileExtension: (picture.file as NSString).pathExtension)
                            }
                            if let association = entry.association, let data = store.associationData(for: association) {
                                return .drawing(data, strokes: association.strokeCount)
                            }
                            return .none
                        },
                        save: { content in
                            let id = entry.id
                            switch content {
                            case .none:
                                store.removePicture(from: id)
                                store.removeAssociation(from: id)
                            case .drawing(let data, let strokes):
                                store.removePicture(from: id)
                                Task { await store.attachAssociation(data, strokeCount: strokes, to: id) }
                            case .photo(let data, let fileExtension):
                                Task { await store.attachPicture(data, fileExtension: fileExtension, to: id) }
                            }
                        }
                    )
                    .padding(.vertical, 2)
                }

                Section {
                    HStack {
                        TextField("Example", text: $example, prompt: Text("Optional"), axis: .vertical)
                            .lineLimit(1...3)
                        if showsMark(.example) { WordyMark(fields: [.example]) }
                    }

                    HStack {
                        TextField("Translation", text: $exampleTranslation, prompt: Text("Optional"), axis: .vertical)
                            .lineLimit(1...3)
                        if showsMark(.exampleTranslation) { WordyMark(fields: [.exampleTranslation]) }
                    }

                    HStack {
                        TextField("Note", text: $note, prompt: Text("Optional"), axis: .vertical)
                            .lineLimit(1...3)
                        if showsMark(.note) { WordyMark(fields: [.note]) }
                    }
                } footer: {
                    Text(scheduleLine)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack(spacing: 10) {
                Button("Delete", role: .destructive) {
                    asking = WordActionRequest(.delete, ids: [entry.id], store: store) {
                        store.deleteEntries(ids: [entry.id])
                        dismiss()
                    }
                }

                Spacer(minLength: 0)

                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!isComplete)
            }
            .padding(Metrics.cardPadding)
        }
        .sheetFrame(width: 480, height: 560)
        .wordActionDialog($asking)
        .task { isFocused = true }
    }

    /// The choices in the order they should be read: nothing chosen, then the
    /// genders the language has, reversed where the language is read right to
    /// left. See the same property on `WordCardEditor` for why.
    private var genderChoices: [Gender?] {
        let choices: [Gender?] = [nil] + LanguageGenders.genders(for: profile.learningCode).map { $0 }
        return LanguageCatalog.isRightToLeft(profile.learningCode) ? choices.reversed() : choices
    }

    /// Whether the field still says what Wordy wrote in it: the mark goes the
    /// moment the learner starts changing it.
    private func showsMark(_ field: EntryField) -> Bool {
        entry.isAIWritten(field)
            && current(field).trimmingCharacters(in: .whitespacesAndNewlines) == entry.text(of: field)
    }

    private func current(_ field: EntryField) -> String {
        switch field {
        case .term: term
        case .meaning: meaning
        case .gender: gender?.rawValue ?? ""
        case .transcription: transcription
        case .example: example
        case .exampleTranslation: exampleTranslation
        case .note: note
        }
    }

    private var decks: [Deck] {
        store.library.decks(in: profile.id)
    }

    /// Where the word stands, said in the sheet rather than left to the table:
    /// somebody editing a word they keep forgetting deserves to see why it
    /// keeps coming back.
    private var scheduleLine: String {
        guard let state = entry.recognitionCard?.scheduling else { return "" }
        switch state.stage {
        case .new:
            return String(localized: "Not started yet.")
        case .learning, .relearning:
            return String(localized: "Being learned · next \(DueText.describe(state.dueDate, now: .now).lowercased())")
        case .review:
            let interval = IntervalText.days(state.intervalDays)
            let next = DueText.describe(state.dueDate, now: .now).lowercased()
            return state.lapses > 0
                ? String(localized: "Interval \(interval) · next \(next) · forgotten \(state.lapses)×")
                : String(localized: "Interval \(interval) · next \(next)")
        }
    }

    private var isComplete: Bool {
        !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        // The article may have been typed into the word field here too.
        let (bare, typed) = LanguageGenders.split(term: term, language: profile.learningCode)
        store.editEntry(
            id: entry.id,
            term: bare,
            meaning: meaning,
            gender: gender ?? typed,
            transcription: transcription,
            example: example,
            exampleTranslation: exampleTranslation,
            note: note
        )
        if deckID != entry.deckID {
            store.move(entries: [entry.id], toDeck: deckID)
        }
        dismiss()
    }
}
