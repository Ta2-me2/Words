import Foundation

/// One computed value, kept for as long as the question stays the same.
///
/// A view's `body` runs for reasons that have nothing to do with the numbers in
/// it — a click on a row, a letter typed in a search field, the half-minute
/// tick of the clock. What a body shows from a large library is worked out
/// here, once per question: the key names everything the answer depends on
/// (the library's revision, the day, the filter), and the same key gets the
/// same value back without a pass over the words.
///
/// Holds a single answer. A screen asks one question at a time, and an old
/// answer is of no use once the key has moved on.
final class Memo<Key: Equatable, Value> {

    private var kept: (key: Key, value: Value)?

    /// How many times the value was worked out rather than handed back. The
    /// checks use it to show that asking again does not compute again.
    private(set) var computations = 0

    init() { }

    func value(for key: Key, compute: () -> Value) -> Value {
        if let kept, kept.key == key { return kept.value }
        let value = compute()
        computations += 1
        kept = (key, value)
        return value
    }

    /// Forgets the answer, for a caller that knows the key has not caught up.
    func reset() {
        kept = nil
    }
}
