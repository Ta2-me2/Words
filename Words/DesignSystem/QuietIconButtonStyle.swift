import SwiftUI

/// An icon button that sits quietly — in the secondary colour — and comes up
/// to full strength while it is pressed. Every small icon button in the app
/// uses it: the sitting's header, ⓘ, the arrows beside a block's title, the
/// sound buttons on a card, the crosses that dismiss a notice. So they all
/// answer the same way, and all to a press at least `Metrics.iconTarget`
/// square, however small the symbol (design review Д-026).
struct QuietIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietIcon(configuration: configuration)
    }

    private struct QuietIcon: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(
                    !isEnabled ? Palette.tertiaryText
                        : configuration.isPressed ? Palette.primaryText
                        : Palette.secondaryText
                )
                .iconTarget()
        }
    }
}

extension View {
    /// Grows the area a press lands on to at least `Metrics.iconTarget` square,
    /// centred on the view, without moving anything: the view keeps its own
    /// size in the layout, and the larger area reaches over its surroundings.
    /// For a small icon in a header row, where a 24-point frame would make the
    /// row taller (DECISIONS п. 217).
    func iconTarget() -> some View {
        contentShape(.rect)
            .overlay {
                Color.clear
                    .frame(width: Metrics.iconTarget, height: Metrics.iconTarget)
                    .contentShape(.rect)
            }
    }
}
