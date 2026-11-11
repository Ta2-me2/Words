import SwiftUI

/// An icon button that sits quietly — in the secondary colour — and comes up
/// to full strength while it is pressed. The sitting's header uses it for
/// every small icon, so that the card's menu and the chat button behave alike.
struct QuietIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Palette.primaryText : Palette.secondaryText)
            .contentShape(.rect)
    }
}
