import Foundation

extension LibraryStore {

    /// Writes a card of Wordy's changes through the core of stage 15a; nothing
    /// is written when it is refused.
    func applyWordy(_ proposal: WordyProposal, at date: Date = .now) -> Result<WordyReceipt, WordyRefusal> {
        var copy = library
        let result = WordyChanges.apply(proposal, to: &copy, at: date)
        if case .success = result { update { $0 = copy } }
        return result
    }

    /// Takes an applied card back as far as the learner has not touched it
    /// since; the result names what stayed.
    @discardableResult
    func undoWordy(_ receipt: WordyReceipt, at date: Date = .now) -> WordyUndoResult {
        var copy = library
        let result = WordyChanges.undo(receipt, in: &copy, at: date)
        if result.restoredFields > 0 || !result.removedEntries.isEmpty || result.removedDeck || result.restoredSettings {
            update { $0 = copy }
            discard(result.removedEntries.flatMap(\.mediaFiles))
        }
        return result
    }
}

extension WordyToolSource {

    init(profileID: UUID, store: LibraryStore, now: @escaping @MainActor @Sendable () -> Date) {
        self.init(
            profileID: profileID,
            library: { [store] in store.library },
            now: now,
            apply: { [store, now] in store.applyWordy($0, at: now()) },
            undo: { [store, now] in store.undoWordy($0, at: now()) })
    }
}
