import SwiftUI

/// One capsule in two parts: the ordinary action in the accent colour, and an
/// arrow in grey that opens every other way. Drawn by hand: a `Menu` with a
/// primary action comes out grey whatever its style (design review Д-001),
/// and two native buttons side by side read as two controls, not one.
struct SplitButton<Label: View, MenuItems: View>: View {
    let action: () -> Void
    var menuHelp: LocalizedStringKey
    var menuAccessibilityLabel: LocalizedStringKey
    @ViewBuilder var label: Label
    @ViewBuilder var menuItems: MenuItems

    /// The height of a large control beside it, so the row lines up.
    static var height: CGFloat { 28 }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                label
                    .padding(.leading, 14)
                    .padding(.trailing, 12)
                    .frame(height: Self.height)
                    .contentShape(.rect)
            }
            .buttonStyle(Segment(fill: Palette.selection, text: .white))
            // Return starts the ordinary thing, never the menu.
            .keyboardShortcut(.defaultAction)

            Menu {
                menuItems
            } label: {
                Image(systemName: "chevron.down")
                    .font(.callout.weight(.semibold))
                    .padding(.leading, 9)
                    .padding(.trailing, 11)
                    .frame(height: Self.height)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(Segment(fill: Palette.subtleFill, text: Palette.primaryText))
            .help(menuHelp)
            .accessibilityLabel(Text(menuAccessibilityLabel))
        }
        .font(.body)
        .clipShape(.capsule)
        .fixedSize()
    }

    /// A flat part of the capsule; darker while pressed.
    private struct Segment: ButtonStyle {
        let fill: Color
        let text: Color

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(text)
                .background(fill)
                .overlay(Color.black.opacity(configuration.isPressed ? 0.15 : 0))
        }
    }
}
