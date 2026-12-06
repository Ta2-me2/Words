import SwiftUI

/// A line that says something went wrong, needs attention, or worked.
///
/// The colour of the state is on the symbol and the words are `primaryText`:
/// orange, green and red text on white is 2.2–3.6:1, and the line is the
/// refusal, the failure or the answer — what a learner most has to read. Every
/// inline warning in the app is this one view, so a warning always looks the
/// same (DECISIONS п. 214).
struct StatusLabel: View {
    enum Kind {
        case warning, critical, complete

        var colour: Color {
            switch self {
            case .warning: Palette.warning
            case .critical: Palette.critical
            case .complete: Palette.complete
            }
        }

        var symbol: String {
            switch self {
            case .warning: "exclamationmark.triangle.fill"
            case .critical: "xmark.octagon.fill"
            case .complete: "checkmark.circle.fill"
            }
        }
    }

    let kind: Kind
    let text: Text
    var systemImage: String?

    /// Text that is already made — a model's refusal, a system error. Words of
    /// the app's own go in as `text: Text("…")`, so the string catalog finds
    /// them: a literal passed here would be shown as it is, untranslated.
    init<S: StringProtocol>(_ kind: Kind, _ content: S, systemImage: String? = nil) {
        self.kind = kind
        self.text = Text(content)
        self.systemImage = systemImage
    }

    init(_ kind: Kind, text: Text, systemImage: String? = nil) {
        self.kind = kind
        self.text = text
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            text.foregroundStyle(Palette.primaryText)
        } icon: {
            Image(systemName: systemImage ?? kind.symbol)
                .foregroundStyle(kind.colour)
        }
    }
}
