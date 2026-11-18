import Foundation

/// A number on a game's cover and what it counts.
nonisolated struct ShelfFigure: Hashable, Sendable {
    var value: String
    var label: String
}

/// What the Games shelf says about each game, worked out without a window.
nonisolated enum GameShelf {

    /// WordFall's three numbers. Before the first answer: three dashes.
    static func wordFallFigures(points: Int, levelsCleared: Int, answers: Int, correctRate: Double) -> [ShelfFigure] {
        guard answers > 0 else {
            return [
                ShelfFigure(value: dash, label: String(localized: "Points")),
                ShelfFigure(value: dash, label: String(localized: "Levels Cleared")),
                ShelfFigure(value: dash, label: String(localized: "Accurate")),
            ]
        }
        return [
            ShelfFigure(value: "\(points)", label: String(localized: "Points")),
            ShelfFigure(value: "\(levelsCleared)", label: String(localized: "Levels Cleared")),
            ShelfFigure(value: percent(correctRate), label: String(localized: "Accurate")),
        ]
    }

    /// Dictation's three numbers, counted exactly as its own screen counts
    /// them: what is left of today's queue, what is done, the streak.
    static func dictationFigures(
        profile: LanguageProfile,
        library: Library,
        progress: DictationProgress,
        now: Date,
        items known: [DictationItem]? = nil
    ) -> [ShelfFigure] {
        // The material is the costly part (every word put into words of its
        // own); a shelf that kept it from the last time hands it in.
        let items = known ?? DictationMaterial.items(
            for: profile,
            in: library,
            settings: progress.settings,
            sentences: progress.sentences
        )
        let day = progress.day(on: now)
        let allowance = DictationMaterial.allowance(progress.settings, done: day)
        let queue = DictationQueue(items: items, records: progress.records, allowance: allowance, now: now)

        return [
            ShelfFigure(value: count(queue.total), label: String(localized: "Left Today")),
            ShelfFigure(value: count(day.exercises), label: String(localized: "Done Today")),
            ShelfFigure(value: count(progress.streak(on: now)), label: String(localized: "Day Streak")),
        ]
    }

    /// Three dashes: a game whose progress could not be read says nothing
    /// rather than something false.
    static func dictationUnknown() -> [ShelfFigure] {
        [
            ShelfFigure(value: dash, label: String(localized: "Left Today")),
            ShelfFigure(value: dash, label: String(localized: "Done Today")),
            ShelfFigure(value: dash, label: String(localized: "Day Streak")),
        ]
    }

    /// The collection WordFall opens on: the remembered one while it is still
    /// offered, otherwise the first offered; nil when nothing can be played.
    static func wordFallDeck(remembered: String?, available: [String]) -> String? {
        if let remembered, available.contains(remembered) { return remembered }
        return available.first
    }

    /// "86%"
    static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }

    static let dash = "—"

    /// Zero is a dash, as on the tiles of Home: a row of noughts reads as a
    /// broken screen.
    private static func count(_ value: Int) -> String {
        value > 0 ? "\(value)" : dash
    }
}
