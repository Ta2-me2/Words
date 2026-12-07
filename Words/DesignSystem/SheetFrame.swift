import SwiftUI

extension EnvironmentValues {
    /// The height of the window's content under its toolbar — where a sheet
    /// comes down. Nil outside the main window: a sheet there keeps its own
    /// ceiling.
    @Entry var sheetRoom: CGFloat?
}

extension View {
    /// A sheet's size: the width it was drawn for, the height its content asks
    /// for, and never taller than `upTo` or than the window it comes down
    /// over (DECISIONS п. 219; design review Д-011, Д-018).
    ///
    /// A height given as a number was either too much — empty space between the
    /// fields and the buttons — or too little for a small window, where the
    /// buttons went past its bottom edge. Here the middle of the sheet (a form,
    /// a list) scrolls when there is not room for all of it, and the header and
    /// the buttons stay in sight.
    func sheetFrame(width: CGFloat, upTo ceiling: CGFloat) -> some View {
        modifier(SheetFrame(width: width, ceiling: ceiling, fills: false))
    }

    /// The same for a sheet whose middle is meant to fill a set height — an
    /// editor, a list to work through — whatever its content asks for: that
    /// height, unless the window is shorter.
    func sheetFrame(width: CGFloat, height: CGFloat) -> some View {
        modifier(SheetFrame(width: width, ceiling: height, fills: true))
    }

    /// Measures the window for `sheetFrame` and hands the height to everything
    /// it presents. Once, at the root of the window.
    func measuresSheetRoom() -> some View {
        modifier(SheetRoomReader())
    }
}

private struct SheetFrame: ViewModifier {
    let width: CGFloat
    let ceiling: CGFloat
    let fills: Bool

    @Environment(\.sheetRoom) private var room

    /// Below the sheet, the window still shows: the sheet reads as lying over
    /// it, not as a second window that fills it.
    private static let bottomGap = Metrics.Space.xl

    /// Shorter than this, a sheet is no longer a form but a slot; the window's
    /// own minimum keeps that from happening, and this keeps a mismeasure from
    /// doing it.
    private static let floor: CGFloat = 240

    private var height: CGFloat {
        guard let room else { return ceiling }
        return max(Self.floor, min(ceiling, room - Self.bottomGap))
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if fills {
            content.frame(width: width, height: height)
        } else {
            content
                .frame(width: width)
                // The content's own height, up to the ceiling: a sheet is
                // sized to what it asks for, and a flexible frame passes that
                // on, clamped.
                .frame(maxHeight: height)
        }
    }
}

private struct SheetRoomReader: ViewModifier {
    @State private var room: CGFloat?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
            .environment(\.sheetRoom, room)
    }
}
