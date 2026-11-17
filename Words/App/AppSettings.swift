import AppKit
import Observation
import SwiftUI

/// The app's own preferences — how it looks — and where they are kept. Which
/// model answers is `AIHub`'s to say.
///
/// Applied to AppKit rather than to SwiftUI: `preferredColorScheme` reaches the
/// views it is attached to and nothing else — not an alert, not a sheet opened
/// from the menu bar. `NSApplication.appearance` reaches everything the process
/// draws.
@Observable
final class AppSettings {

    enum Appearance: String, CaseIterable, Identifiable, Sendable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var title: LocalizedStringResource {
            switch self {
            case .system: "System"
            case .light: "Light"
            case .dark: "Dark"
            }
        }

        /// `nil` means "whatever the Mac is set to", which is what AppKit wants
        /// to hear in order to follow it.
        var nsAppearance: NSAppearance? {
            switch self {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
        }
    }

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

    private static let appearanceKey = "appearance"
    var appearance: Appearance {
        didSet {
            guard oldValue != appearance else { return }
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            apply()
        }
    }

    /// Whether Wordy stands beside the card in a sitting. Off, the chat is
    /// still a button away, in the sitting's header.
    private static let showsWordyKey = "showsWordyInSittings"
    var showsWordyInSittings: Bool {
        didSet {
            guard oldValue != showsWordyInSittings else { return }
            UserDefaults.standard.set(showsWordyInSittings, forKey: Self.showsWordyKey)
        }
    }

    init() {
        appearance = UserDefaults.standard.string(forKey: Self.appearanceKey)
            .flatMap(Appearance.init(rawValue:)) ?? .system
        showsWordyInSittings = UserDefaults.standard.object(forKey: Self.showsWordyKey) as? Bool ?? true
    }

    func apply() {
        NSApplication.shared.appearance = appearance.nsAppearance
    }
}
