import CoreGraphics
import Foundation

/// Where the chat about a card stands on screen: a window of its own beside the
/// sitting's sheet, Wordy at its top level with the sheet's top edge and the
/// chat under Wordy, never lower than the sheet's bottom edge.
///
/// To the right of the sheet when the screen has room there — even beyond the
/// app's own window — and mirrored to the left when it does not. Worked out in
/// screen coordinates (origin at the bottom left, as AppKit has them) and kept
/// out of the window code so it can be checked without one.
nonisolated struct ChatWindowPlacement: Equatable {

    nonisolated enum Side: Equatable {
        case right
        case left
    }

    /// Between the sheet and the chat.
    static let gap: CGFloat = 16
    /// Wordy's size, the same beside the card and beside the chat: it rolls out
    /// without growing or shrinking.
    static let wordyIconSize: CGFloat = 40
    /// Its button: the picture's frame (1.25 × the size) and 3 pt of padding
    /// all round.
    static let wordySize: CGFloat = wordyIconSize * 1.25 + 6
    static let chatWidth: CGFloat = 320
    /// Between Wordy and the glass under it.
    static let wordyToChat: CGFloat = 8
    /// Transparent room around the glass inside the window, for its shadow.
    static let shadowRoom: CGFloat = 12

    let side: Side

    /// Wordy's box where it lands.
    let wordy: CGRect

    /// The chat's left edge.
    let chatX: CGFloat

    /// The chat's top edge.
    let chatTop: CGFloat

    /// The tallest the chat may grow: down to the sheet's bottom edge.
    let maxChatHeight: CGFloat

    let sheet: CGRect

    init(sheet: CGRect, screen: CGRect) {
        self.sheet = sheet
        let outer = Self.gap + Self.chatWidth + Self.shadowRoom

        if sheet.maxX + outer <= screen.maxX || sheet.minX - outer < screen.minX {
            side = .right
            chatX = sheet.maxX + Self.gap
            wordy = CGRect(x: chatX, y: sheet.maxY - Self.wordySize, width: Self.wordySize, height: Self.wordySize)
        } else {
            side = .left
            chatX = sheet.minX - Self.gap - Self.chatWidth
            wordy = CGRect(
                x: chatX + Self.chatWidth - Self.wordySize,
                y: sheet.maxY - Self.wordySize,
                width: Self.wordySize,
                height: Self.wordySize
            )
        }
        chatTop = wordy.minY - Self.wordyToChat
        maxChatHeight = max(0, chatTop - sheet.minY)
    }

    /// The chat at a height, held to what fits above the sheet's bottom edge.
    func chat(height: CGFloat) -> CGRect {
        let height = min(max(height, 0), maxChatHeight)
        return CGRect(x: chatX, y: chatTop - height, width: Self.chatWidth, height: height)
    }

    /// The window while it stands still: Wordy and the chat at that height,
    /// with room for the shadow all round.
    func window(chatHeight: CGFloat) -> CGRect {
        chat(height: chatHeight).union(wordy).insetBy(dx: -Self.shadowRoom, dy: -Self.shadowRoom)
    }

    /// The window while Wordy flies: it must also cover the corner of the card
    /// Wordy leaves from, or the flight would be cut off at the sheet's edge.
    func flightWindow(from start: CGRect, chatHeight: CGFloat) -> CGRect {
        window(chatHeight: chatHeight).union(start.insetBy(dx: -Self.shadowRoom, dy: -Self.shadowRoom))
    }
}
