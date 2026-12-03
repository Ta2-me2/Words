import Foundation

/// How an answer is typed out on screen as it arrives (F48): steadily, never
/// far behind what has come, the newest letters fading in.
///
/// `head` runs along the text a little past its end: the letters before it are
/// shown, the last `fadeLength` of them still fading in. Once the head is
/// `fadeLength` past the last letter, everything is shown in full and the
/// typing rests until more arrives.
nonisolated enum TypingPace {
    /// Letters a second when nothing is waiting: quick, still readable as
    /// typing.
    static let steady = 80.0
    /// On top of that, what is waiting is typed as if it had to be done in
    /// this many seconds: the further behind, the faster. A paragraph that
    /// arrives at once is typed in under a second.
    static let catchUp = 0.25
    /// The same once the whole answer is in: the rest goes quickly.
    static let finishing = 0.12
    /// How many of the newest letters are still fading in.
    static let fadeLength = 12

    /// Where the head is once everything up to `total` is shown in full.
    static func end(of total: Int) -> Double { Double(total + fadeLength) }

    /// The head `seconds` later. `isArriving`: more of the answer may come.
    static func advance(head: Double, total: Int, seconds: Double, isArriving: Bool) -> Double {
        let end = end(of: total)
        // The text grew shorter (a retry started over): no running ahead of it.
        guard head < end else { return end }
        let backlog = end - head
        let rate = steady + backlog / (isArriving ? catchUp : finishing)
        return min(end, head + rate * max(0, seconds))
    }

    /// How many letters are shown.
    static func shown(head: Double, total: Int) -> Int {
        min(total, max(0, Int(head.rounded(.down))))
    }

    /// How visible the letter at `index` is: 0 just typed, 1 settled.
    static func opacity(of index: Int, head: Double) -> Double {
        min(1, max(0, (head - Double(index)) / Double(fadeLength)))
    }
}
