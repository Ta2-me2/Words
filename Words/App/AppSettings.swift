import Observation
import SwiftUI

/// The app's own preferences, and where they are kept. Which model answers
/// is `AIHub`'s to say.
///
/// There is no theme of its own: Words looks the way the Mac is set to
/// (DECISIONS п. 209, Apple HIG Dark Mode).
@Observable
final class AppSettings {

    /// The tabs of the Settings window.
    enum SettingsTab: Hashable, Sendable {
        case general
        case wordy
        case ai
    }

    /// The tab the Settings window shows. Not kept between launches: it is
    /// here so that a button elsewhere — a "Getting Started" card — can open
    /// the window on the tab it is about.
    var settingsTab: SettingsTab = .general

    /// Whether Wordy stands beside the card in a sitting. Off, the chat is
    /// still a button away, in the sitting's header.
    private static let showsWordyKey = "showsWordyInSittings"
    var showsWordyInSittings: Bool {
        didSet {
            guard oldValue != showsWordyInSittings else { return }
            UserDefaults.standard.set(showsWordyInSittings, forKey: Self.showsWordyKey)
        }
    }

    /// Where the theme was kept when Words had one of its own. A Mac that
    /// still holds "light" or "dark" there is not to be kept from following
    /// the system, so the value is dropped rather than read.
    private static let formerAppearanceKey = "appearance"

    init() {
        UserDefaults.standard.removeObject(forKey: Self.formerAppearanceKey)
        showsWordyInSittings = UserDefaults.standard.object(forKey: Self.showsWordyKey) as? Bool ?? true
    }
}
