import Foundation

/// The games the Games section offers.
///
/// Two today, each a cover on the shelf; there will be more.
enum GameKind: String, CaseIterable, Identifiable {
    case wordFall
    /// Hear a phrase, type it back. The app's own.
    case dictation

    var id: String { rawValue }

    /// The game's own name, as it appears on its title screen.
    var title: String {
        switch self {
        case .wordFall: "WordFall"
        case .dictation: String(localized: "Dictation")
        }
    }

    var summary: String {
        switch self {
        case .wordFall: String(localized: "A downhill race. Steer through the gate that holds the right answer.")
        case .dictation: String(localized: "Hear a phrase and type it back. Only its first letters are given.")
        }
    }

    /// How the game is recognised on the shelf.
    ///
    /// A game that arrives as a package brings its own artwork; one written
    /// here is drawn here, out of a symbol and the app's own tint, so that
    /// adding a game is not also commissioning a picture.
    var icon: GameIcon {
        switch self {
        case .wordFall: .artwork("WordFallIcon")
        case .dictation: .symbol("waveform")
        }
    }

    /// Letters set under the symbol on a cover drawn from one, standing in for
    /// the game's own look.
    var coverCaption: String? {
        switch self {
        case .wordFall: nil
        case .dictation: "D…  w…  s…"
        }
    }
}

/// A game's picture: its own, or one drawn from a symbol.
enum GameIcon {
    case artwork(String)
    case symbol(String)
}
