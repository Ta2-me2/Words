import Foundation

/// Why somebody is learning the language.
nonisolated enum LearnerGoal: String, CaseIterable, Identifiable, Sendable {
    case travel, work, study, films, fun

    var id: String { rawValue }

    var title: String {
        switch self {
        case .travel: String(localized: "Travel")
        case .work: String(localized: "Work")
        case .study: String(localized: "Study")
        case .films: String(localized: "Films & series")
        case .fun: String(localized: "Just for fun")
        }
    }

    /// As it reads after "for": "for travel". English: Wordy remembers it and
    /// a model reads it (DECISIONS 177).
    var phrase: String {
        switch self {
        case .travel: "travel"
        case .work: "work"
        case .study: "their studies" // not UI: English for the model
        case .films: "films and series" // not UI: English for the model
        case .fun: "fun"
        }
    }
}

nonisolated enum LearnerLevel: String, CaseIterable, Identifiable, Sendable {
    case a1, a2, b1, b2, c1

    var id: String { rawValue }

    var cefr: String { rawValue.uppercased() }

    /// For the window, from the String Catalog.
    var name: String {
        switch self {
        case .a1: String(localized: "Beginner")
        case .a2: String(localized: "Elementary")
        case .b1: String(localized: "Intermediate")
        case .b2: String(localized: "Upper-intermediate")
        case .c1: String(localized: "Advanced")
        }
    }

    /// "Beginner (A1)".
    var title: String { "\(name) (\(cefr))" }

    /// The name in English, for prompts and for what Wordy remembers: models
    /// are asked in English whatever the interface language (DECISIONS 177).
    var promptName: String {
        switch self {
        case .a1: "Beginner" // not UI: English for the model
        case .a2: "Elementary" // not UI: English for the model
        case .b1: "Intermediate" // not UI: English for the model
        case .b2: "Upper-intermediate"
        case .c1: "Advanced" // not UI: English for the model
        }
    }

    /// "Beginner (A1)", in English.
    var promptTitle: String { "\(promptName) (\(cefr))" }
}

/// How long a day's sitting may be, and what that means for new words.
nonisolated enum DailyMinutes: Int, CaseIterable, Identifiable, Sendable {
    case five = 5, ten = 10, twenty = 20, thirty = 30

    var id: Int { rawValue }

    var title: String {
        self == .thirty ? String(localized: "30 minutes or more") : String(localized: "\(rawValue) minutes")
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
        facts.append("\(language) level: \(level.promptTitle).")
        facts.append("Has about \(minutes.rawValue) minutes a day for \(language).") // not UI: English for the model
        return facts
    }
}
