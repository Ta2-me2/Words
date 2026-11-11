import Foundation

/// What a word offered from outside — a package, Wordy — may add to the same
/// word already here (DECISIONS п. 9): an empty example, with its translation
/// and marks. Nothing else; the schedule is not in it.
///
/// One rule for both ways in, so that "a duplicate is completed, not replaced"
/// cannot come to mean two different things.
nonisolated enum DuplicateFill {

    nonisolated struct ExampleFill: Hashable, Sendable {
        var example: String
        var exampleTranslation: String
        /// Only `.example` and `.exampleTranslation`.
        var aiWritten: Set<EntryField>
    }

    /// The example to put on `mine`, or `nil` where it has one already or
    /// `offered` has none. Both halves move together or not at all.
    static func example(for mine: Entry, offered: Entry) -> ExampleFill? {
        let own = mine.example.trimmingCharacters(in: .whitespacesAndNewlines)
        let given = offered.example.trimmingCharacters(in: .whitespacesAndNewlines)
        guard own.isEmpty, !given.isEmpty else { return nil }
        return ExampleFill(
            example: offered.example,
            exampleTranslation: offered.exampleTranslation,
            aiWritten: offered.aiWritten.intersection([.example, .exampleTranslation])
        )
    }
}
