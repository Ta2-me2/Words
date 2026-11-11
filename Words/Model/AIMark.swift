import Foundation

/// A text field of an entry, named, so that a mark can say which one Wordy wrote.
nonisolated enum EntryField: String, Codable, CaseIterable, Hashable, Sendable {
    case term, meaning, gender, transcription, example, exampleTranslation, note

    /// For the tooltip.
    var title: String {
        switch self {
        case .term: "word"
        case .meaning: "meaning"
        case .gender: "gender"
        case .transcription: "pronunciation"
        case .example: "example"
        case .exampleTranslation: "translation"
        case .note: "note"
        }
    }
}

/// The rules of the mark Wordy leaves on a field it wrote (F30).
nonisolated enum AIMark {

    /// The fields whose saved text is still exactly what Wordy wrote.
    /// Compared after trimming whitespace and newlines; an empty saved value is
    /// never marked.
    static func kept(written: [EntryField: String], saved: [EntryField: String]) -> Set<EntryField> {
        var kept: Set<EntryField> = []
        for (field, text) in written {
            let wrote = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let now = (saved[field] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !now.isEmpty, now == wrote { kept.insert(field) }
        }
        return kept
    }

    /// "Written by Wordy: example, translation. Edit it to make it yours."
    /// Fields in `EntryField.allCases` order; nothing marked says nothing.
    static func help(for fields: Set<EntryField>) -> String {
        let named = EntryField.allCases.filter { fields.contains($0) }.map(\.title)
        guard !named.isEmpty else { return "" }
        return "Written by Wordy: \(named.joined(separator: ", ")). Edit it to make it yours."
    }
}
