import Foundation

/// Where a word was picked up: the film, the episode, the minute.
///
/// A field of its own rather than a line at the end of the note, because the
/// note is shown on the back of the card as plain text, and an address
/// sitting in it is a long string nobody can follow. Here the card can show the
/// label and make it the thing you click.
nonisolated struct EntrySource: Codable, Hashable, Sendable {

    /// What to show: "Friends S02E05 · 12:34", "Heat · 1:02:03". Short, because
    /// it goes under a card among everything else the answer brings.
    var label: String

    /// Where to go back to, if there is anywhere. Kept as the string it
    /// arrived as: a package is somebody else's file, and an address that will
    /// not parse must cost nothing more than a label with no link on it.
    var url: String?

    init(label: String, url: String? = nil) {
        self.label = label
        self.url = url
    }

    /// The address worth offering, or `nil`.
    ///
    /// Only http and https. The package this came from was written by another
    /// program, and `file:///` or `javascript:` behind a friendly label is the
    /// oldest trick there is; the app opens what it is handed, so what it is
    /// handed is checked here.
    var link: URL? {
        guard let url, let made = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        guard let scheme = made.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return made
    }
}
