import Foundation

/// Why somebody is learning the language.
nonisolated enum LearnerGoal: String, CaseIterable, Identifiable, Sendable {
    case travel, work, study, films, fun

    var id: String { rawValue }

    var title: String {
        switch self {
        case .travel: "Travel"
        case .work: "Work"
        case .study: "Study"
        case .films: "Films & series"
        case .fun: "Just for fun"
        }
    }

    /// As it reads after "for": "for travel".
    var phrase: String {
        switch self {
        case .travel: "travel"
        case .work: "work"
        case .study: "their studies"
        case .films: "films and series"
        case .fun: "fun"
        }
    }
}

nonisolated enum LearnerLevel: String, CaseIterable, Identifiable, Sendable {
    case a1, a2, b1, b2, c1

    var id: String { rawValue }

    var cefr: String { rawValue.uppercased() }

    var name: String {
        switch self {
        case .a1: "Beginner"
        case .a2: "Elementary"
        case .b1: "Intermediate"
        case .b2: "Upper-intermediate"
        case .c1: "Advanced"
        }
    }

    /// "Beginner (A1)".
    var title: String { "\(name) (\(cefr))" }
}

/// How long a day's sitting may be, and what that means for new words.
nonisolated enum DailyMinutes: Int, CaseIterable, Identifiable, Sendable {
    case five = 5, ten = 10, twenty = 20, thirty = 30

    var id: Int { rawValue }

    var title: String {
        self == .thirty ? "30 minutes or more" : "\(rawValue) minutes"
    }

    /// New words a day. Reviews are left without a limit: their number
    /// follows the new words on its own, and a limit only piles up a debt
    /// (DECISIONS п. 158).
    var newLimit: Int { rawValue }
}

/// What the "Introduce yourself" step of Getting Started asks (F32, F28).
nonisolated struct IntroductionAnswers: Equatable, Sendable {
    /// `nil` when the learner wrote a goal of their own, or none.
    var goal: LearnerGoal? = .fun
    /// The learner's own words; used when it is not blank.
    var ownGoal = ""
    var level: LearnerLevel = .a1
    var minutes: DailyMinutes = .ten

    /// The goal as it reads after "for", or `nil` when there is none.
    var goalPhrase: String? {
        let own = WordyMemory.tidy(ownGoal)
        if !own.isEmpty { return own }
        return goal?.phrase
    }

    /// The profile with the answers in it: the new-word limit for every day.
    /// The weekday and weekend overrides go, or the answer would not be what
    /// happens on those days.
    func applied(to profile: LanguageProfile) -> LanguageProfile {
        var profile = profile
        profile.dailyNewLimit = minutes.newLimit
        profile.weekdayNewLimit = nil
        profile.weekendNewLimit = nil
        return profile
    }

    /// What Wordy is to remember, one fact a line, in English: they are read
    /// by a model.
    func facts(languageCode: String) -> [String] {
        let language = LanguageCatalog.englishName(for: languageCode)
        var facts: [String] = []
        if let goalPhrase {
            facts.append("Learning \(language) for \(goalPhrase).")
        }
        facts.append("\(language) level: \(level.title).")
        facts.append("Has about \(minutes.rawValue) minutes a day for \(language).")
        return facts
    }
}
