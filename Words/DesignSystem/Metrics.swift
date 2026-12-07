import SwiftUI

/// Every spacing and radius in the app, in one place.
///
/// Screens never invent their own numbers: consistent geometry is what makes a
/// window read as one piece of software rather than as a stack of screens that
/// were each drawn on a different day.
enum Metrics {

    /// The spacing scale (DESIGNER.md §5.4; design review Д-029). New screens
    /// and every screen that is being changed anyway take their gaps and
    /// paddings from here; older numbers move over only when their screen is
    /// touched for another reason.
    enum Space {
        /// Inside a control: an icon and its label, a line and its note.
        static let xs: CGFloat = 4
        /// Between related items in a row or a stack.
        static let s: CGFloat = 8
        /// Between a header and its content; inside a grouped row.
        static let m: CGFloat = 12
        /// Inside a card.
        static let l: CGFloat = 16
        /// Between sections of a page.
        static let xl: CGFloat = 24
    }

    /// The corner radius scale, always with `.continuous` corners.
    enum Radius {
        /// Small controls, chips, a field inside a card.
        static let s: CGFloat = 6
        /// Cards and grouped rows.
        static let m: CGFloat = 10
        /// Sheets' inner panels, pictures on a card.
        static let l: CGFloat = 14
        /// Large floating surfaces: the chat's glass.
        static let xl: CGFloat = 22
    }

    /// The least a small icon button answers to, square (DESIGNER.md §6.1:
    /// at least 20 on macOS; Д-026). The symbol is drawn at its own size; only
    /// the area a press lands on grows — see `iconTarget()`.
    static let iconTarget: CGFloat = 24

    /// Horizontal padding from the window edge to page content.
    static let gutter: CGFloat = 20

    /// Vertical padding above page content.
    static let pageTop: CGFloat = 16

    /// Between major sections of a page.
    static let sectionSpacing: CGFloat = Space.xl

    /// Between a section header and its content.
    static let headerSpacing: CGFloat = Space.m

    /// Between sibling rows and cards.
    static let rowSpacing: CGFloat = 10

    /// Inside a card.
    static let cardPadding: CGFloat = Space.l

    static let cardRadius: CGFloat = Radius.m
    static let smallRadius: CGFloat = Radius.s

    /// Reading measure. A meaning stretched across a wide window is unreadable,
    /// so text is held to a column and centred in whatever space it is given.
    static let readableWidth: CGFloat = 560

    /// The column a page of cards is laid out in, centred in a wide window.
    static let pageWidth: CGFloat = 720

    /// The gap between two days in the activity calendar.
    static let activityGap: CGFloat = 3

    static let sidebarMin: CGFloat = 220
    static let sidebarIdeal: CGFloat = 240
    static let sidebarMax: CGFloat = 300

    static let windowMinWidth: CGFloat = 860
    static let windowMinHeight: CGFloat = 560

    /// The study sheet. Fixed, because a card being learned should be the same
    /// size every time it appears — a review is a rhythm, not a layout.
    static let sessionWidth: CGFloat = 620
    /// Tall enough for a card that carries a photo, a meaning, an example and
    /// its translation all at once; the photo gives way before anything else.
    static let sessionHeight: CGFloat = 540
}
