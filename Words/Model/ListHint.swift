import Foundation

/// The grey text in an empty box where a learner pastes words or sentences.
///
/// Written for the pair of languages of the profile, so that a learner of
/// English is not shown German. Examples exist for six languages; any other
/// language is shown the shape of the format alone, which is true for every
/// language and wrong for none. The checks read these lines with the real
/// parser (`WordImport.plan`), the way they read `ListPrompt`, so the hint
/// cannot drift away from what the import accepts.
nonisolated enum ListHint {

    private struct Sample {
        /// A noun, as a dictionary lists it.
        let house: String
        /// A noun with a gender where the language has one.
        let mother: String
        /// "f", or empty where the language marks none.
        let motherGender: String
        /// IPA, without the brackets.
        let motherSound: String
        /// A verb, as a word to learn.
        let go: String
        /// The same verb, as a meaning.
        let goMeaning: String
        /// "My mother is cooking."
        let cooking: String
        /// "I am going home."
        let home: String
        /// A note, in English like the rest of the interface.
        let goNote: String
    }

    private static let samples: [String: Sample] = [
        "en": Sample(house: "house", mother: "mother", motherGender: "", motherSound: "ˈmʌðər", // not UI: sample words and sentences in their own language, not interface text
                     go: "go", goMeaning: "to go", // not UI: sample words and sentences in their own language, not interface text
                     cooking: "My mother is cooking.", home: "I am going home.", // not UI: sample words and sentences in their own language, not interface text
                     goNote: "irregular: went, gone"), // not UI: sample words and sentences in their own language, not interface text
        "de": Sample(house: "Haus", mother: "Mutter", motherGender: "f", motherSound: "ˈmʊtɐ", // not UI: sample words and sentences in their own language, not interface text
                     go: "gehen", goMeaning: "gehen", // not UI: sample words and sentences in their own language, not interface text
                     cooking: "Meine Mutter kocht.", home: "Ich gehe nach Hause.", // not UI: sample words and sentences in their own language, not interface text
                     goNote: "irregular: ging, gegangen"), // not UI: sample words and sentences in their own language, not interface text
        "fr": Sample(house: "maison", mother: "mère", motherGender: "f", motherSound: "mɛʁ", // not UI: sample words and sentences in their own language, not interface text
                     go: "aller", goMeaning: "aller", // not UI: sample words and sentences in their own language, not interface text
                     cooking: "Ma mère cuisine.", home: "Je vais à la maison.", // not UI: sample words and sentences in their own language, not interface text
                     goNote: "irregular: je vais, allé"), // not UI: sample words and sentences in their own language, not interface text
        "es": Sample(house: "casa", mother: "madre", motherGender: "f", motherSound: "ˈmaðɾe", // not UI: sample words and sentences in their own language, not interface text
                     go: "ir", goMeaning: "ir", // not UI: sample words and sentences in their own language, not interface text
                     cooking: "Mi madre cocina.", home: "Voy a casa.", // not UI: sample words and sentences in their own language, not interface text
                     goNote: "irregular: voy, fui, ido"), // not UI: sample words and sentences in their own language, not interface text
        "it": Sample(house: "casa", mother: "madre", motherGender: "f", motherSound: "ˈmadre", // not UI: sample words and sentences in their own language, not interface text
                     go: "andare", goMeaning: "andare", // not UI: sample words and sentences in their own language, not interface text
                     cooking: "Mia madre cucina.", home: "Vado a casa.", // not UI: sample words and sentences in their own language, not interface text
                     goNote: "irregular: vado, andato"), // not UI: sample words and sentences in their own language, not interface text
        "ru": Sample(house: "дом", mother: "мама", motherGender: "f", motherSound: "ˈmamə", // not UI: sample words and sentences in their own language, not interface text
                     go: "идти", goMeaning: "идти", // not UI: sample words and sentences in their own language, not interface text
                     cooking: "Моя мама готовит.", home: "Я иду домой.", // not UI: sample words and sentences in their own language, not interface text
                     goNote: "irregular: шёл, шла"), // not UI: sample words and sentences in their own language, not interface text
    ]

    private static let englishHouse = "a building people live in" // not UI: sample words and sentences in their own language, not interface text
    private static let englishMother = "a female parent" // not UI: sample words and sentences in their own language, not interface text
    private static let englishGo = "to move from one place to another" // not UI: sample words and sentences in their own language, not interface text

    /// The hint for A List: three example lines when the languages allow,
    /// then the format.
    static func words(learning: String, native: String) -> String {
        let genders = LanguageGenders.genders(for: learning).map(\.short)
        let format = genders.isEmpty
            ? "word;meaning;[transcription];example;translation;note"
            : "word;meaning;gender (\(genders.joined(separator: ", ")));[transcription];example;translation;note"
        let footer = String(localized: "Everything after the meaning is optional. A transcription is found by its brackets, so it never needs an empty column.")

        guard let l = samples[learning] else { return [format, footer].joined(separator: "\n") }

        let house: String
        let mother: String
        let goMeaning: String
        var translation: String?

        if learning != native, let n = samples[native] {
            (house, mother, goMeaning, translation) = (n.house, n.mother, n.goMeaning, n.cooking)
        } else if learning == "en" {
            (house, mother, goMeaning) = (englishHouse, englishMother, englishGo)
        } else if learning != native, let n = samples["en"] {
            (house, mother, goMeaning, translation) = (n.house, n.mother, n.goMeaning, n.cooking)
        } else {
            return [format, footer].joined(separator: "\n")
        }

        let gendered = !l.motherGender.isEmpty && LanguageGenders.marksGender(learning)
        var second = gendered
            ? "\(l.mother);\(mother);\(l.motherGender);[\(l.motherSound)];\(l.cooking)"
            : "\(l.mother);\(mother);[\(l.motherSound)];\(l.cooking)"
        if let translation { second += ";\(translation)" }
        let third = gendered
            ? "\(l.go);\(goMeaning);;\(l.home);;\(l.goNote)"
            : "\(l.go);\(goMeaning);\(l.home);;\(l.goNote)"

        return ["\(l.house);\(house)", second, third, "", format, footer].joined(separator: "\n")
    }

    /// The hint for Your Sentences: a sentence, optionally `;` and what it
    /// means.
    static func sentences(learning: String, native: String) -> String {
        guard let l = samples[learning] else { return String(localized: "A sentence.;What it means.\nAnother sentence.") }

        var translation: String?
        if learning != native, let n = samples[native] {
            translation = n.home
        } else if learning != native, learning != "en" {
            translation = samples["en"]?.home
        }
        let first = translation.map { "\(l.home);\($0)" } ?? l.home
        return "\(first)\n\(l.cooking)"
    }
}
