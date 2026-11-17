import Foundation

/// What a question before deleting words, or starting them over, says.
///
/// Neither can be taken back: deleting also removes a word's history and
/// files, and starting over throws away its intervals and due dates. So the
/// question names how many words it will touch. The count is of words that
/// exist in the library, not of ids handed in, so a selection that has gone
/// stale never promises more than will happen.
nonisolated struct WordActionPrompt: Equatable, Sendable {
    enum Kind: Sendable { case delete, startAgain }

    let kind: Kind
    let count: Int
    /// The word itself, when exactly one is concerned.
    let term: String?

    /// `nil` when none of the words exists any more: nothing to ask about.
    init?(_ kind: Kind, ids: Set<UUID>, in library: Library) {
        let found = library.entries.filter { ids.contains($0.id) }
        guard !found.isEmpty else { return nil }
        self.kind = kind
        self.count = found.count
        self.term = found.count == 1 ? found[0].term : nil
    }

    var title: String {
        switch (kind, term) {
        case (.delete, let term?): String(localized: "Delete “\(term)”?")
        case (.delete, nil): String(localized: "Delete \(count) words?")
        case (.startAgain, let term?): String(localized: "Start “\(term)” again?")
        case (.startAgain, nil): String(localized: "Start \(count) words again?")
        }
    }

    /// One named word, or several: the sentence changes, not only the noun.
    var message: String {
        switch kind {
        case .delete:
            term != nil
                ? String(localized: "Its history and files are deleted too. This cannot be undone.")
                : String(localized: "Their history and files are deleted too. This cannot be undone.")
        case .startAgain:
            term != nil
                ? String(localized: "Its intervals and due dates are lost; the history of answers is kept. This cannot be undone.")
                : String(localized: "Their intervals and due dates are lost; the history of answers is kept. This cannot be undone.")
        }
    }

    /// "Delete Word" and "Delete 3 Words" are the plural forms of one key;
    /// "Start Again" beside a named word is a button of its own (the Library
    /// menu says "Start This Word Again" with the same key).
    var buttonTitle: String {
        switch kind {
        case .delete: String(localized: "Delete \(count) Words")
        case .startAgain: term != nil ? String(localized: "Start Again") : String(localized: "Start \(count) Words Again")
        }
    }
}
