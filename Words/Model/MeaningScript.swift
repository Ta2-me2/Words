import Foundation

/// The alphabet a language's meanings are written in, as far as letters can
/// tell: enough to see that "spoon" is not a Russian meaning (stage 25d2).
///
/// Asked in English, small models wrote English meanings into a library whose
/// meanings are Russian. Which language a Latin word is in cannot be told
/// cheaply, but whether a meaning is in the alphabet of the learner's own
/// language can — so the check is only made for a language that is not
/// written in Latin letters.
nonisolated enum MeaningScript: String, Sendable {
    case latin, cyrillic, greek, arabic, hebrew, han, kana, hangul, devanagari, thai, georgian, armenian

    /// The alphabet of the first letter of a text that has one.
    static func of(_ text: String) -> MeaningScript? {
        for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
            switch scalar.value {
            case 0x0400...0x052F: return .cyrillic
            case 0x0370...0x03FF: return .greek
            case 0x0600...0x06FF, 0x0750...0x077F: return .arabic
            case 0x0590...0x05FF: return .hebrew
            case 0x3040...0x30FF: return .kana
            case 0x4E00...0x9FFF, 0x3400...0x4DBF: return .han
            case 0xAC00...0xD7AF, 0x1100...0x11FF: return .hangul
            case 0x0900...0x097F: return .devanagari
            case 0x0E00...0x0E7F: return .thai
            case 0x10A0...0x10FF: return .georgian
            case 0x0530...0x058F: return .armenian
            default: return .latin
            }
        }
        return nil
    }

    /// The alphabets a language is written in, for the languages that do not
    /// use Latin letters; `nil` for the others.
    static func expected(forLanguage code: String) -> Set<MeaningScript>? {
        switch code.lowercased() {
        case "ru", "uk", "be", "bg", "sr", "mk", "kk", "ky", "mn", "tg": [.cyrillic]
        case "el": [.greek]
        case "ar", "fa", "ur": [.arabic]
        case "he", "yi": [.hebrew]
        case "zh": [.han]
        case "ja": [.han, .kana]
        case "ko": [.hangul, .han]
        case "hi", "mr", "ne": [.devanagari]
        case "th": [.thai]
        case "ka": [.georgian]
        case "hy": [.armenian]
        default: nil
        }
    }

    /// The alphabets the meanings of a language profile should be in, or
    /// `nil` when that cannot be said: a language in Latin letters, or a
    /// library whose own meanings are mostly in another alphabet (somebody
    /// who keeps English meanings in a Russian profile is not corrected).
    static func expected(for profile: LanguageProfile, in library: Library) -> Set<MeaningScript>? {
        guard let scripts = expected(forLanguage: profile.nativeCode) else { return nil }
        let seen = library.entries(in: profile.id).prefix(200).map(\.meaning).filter { of($0) != nil }
        if seen.count >= 5, seen.filter({ fits($0, scripts) }).count * 2 < seen.count { return nil }
        return scripts
    }

    /// Whether an example sentence is plainly not in the language learned: a
    /// language in Latin letters, a learner whose own language is not, and a
    /// sentence with letters only of the learner's own alphabet ("Завтра
    /// повторение." as the example of "Haus").
    /// Also a word: "терминал" on the left of a list for German.
    static func isInOwnLanguageOnly(example: String, profile: LanguageProfile) -> Bool {
        guard expected(forLanguage: profile.learningCode) == nil,
              let own = expected(forLanguage: profile.nativeCode) else { return false }
        var hasLetters = false
        for scalar in example.unicodeScalars where CharacterSet.letters.contains(scalar) {
            hasLetters = true
            guard let script = of(String(scalar)), own.contains(script) else { return false }
        }
        return hasLetters
    }

    /// Whether a meaning has letters of one of `scripts`: "Fahrrad
    /// (велосипед)" does. A meaning with no letters at all (a number, a
    /// symbol) is not judged.
    static func fits(_ meaning: String, _ scripts: Set<MeaningScript>) -> Bool {
        var hasLetters = false
        for scalar in meaning.unicodeScalars where CharacterSet.letters.contains(scalar) {
            hasLetters = true
            if let script = of(String(scalar)), scripts.contains(script) { return true }
        }
        return !hasLetters
    }
}
