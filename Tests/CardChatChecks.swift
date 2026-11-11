import CoreGraphics
import Foundation

/// The chat beside the card: where it sits and which keys the card keeps —
/// without a window.

func checkChatWindowPlacement() {
    section("Chat beside the card: where its window stands")

    typealias P = ChatWindowPlacement
    // A 1728 × 1080 screen (a MacBook's, in points), the sheet in its middle.
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let middle = CGRect(x: 554, y: 300, width: 620, height: 540)
    let atRightEdge = CGRect(x: 1728 - 640, y: 300, width: 620, height: 540)
    let atBothEdges = CGRect(x: 0, y: 300, width: 620, height: 540)
    let narrowScreen = CGRect(x: 0, y: 0, width: 700, height: 1080)

    let right = P(sheet: middle, screen: screen)
    check("with room on the right, the chat stands to the right", right.side == .right)
    check("Wordy lands level with the sheet's top edge", right.wordy.maxY == middle.maxY)
    check("Wordy lands outside the sheet, a gap away", right.wordy.minX == middle.maxX + P.gap)
    check("Wordy keeps its size on the way out: the button's box is its picture plus padding",
          P.wordySize == P.wordyIconSize * 1.25 + 6)
    check("the chat starts under Wordy", right.chatTop == right.wordy.minY - P.wordyToChat)
    check("the chat grows no lower than the sheet's bottom edge",
          right.chat(height: 10_000).minY == middle.minY && right.chat(height: 10_000).height == right.maxChatHeight)
    check("a short chat hangs from its top", right.chat(height: 80).maxY == right.chatTop && right.chat(height: 80).height == 80)
    check("a negative height is no height", right.chat(height: -5).height == 0)

    let left = P(sheet: atRightEdge, screen: screen)
    check("at the screen's right edge, the chat stands to the left", left.side == .left)
    check("mirrored: Wordy next to the sheet, level with its top",
          left.wordy.maxX == atRightEdge.minX - P.gap && left.wordy.maxY == atRightEdge.maxY)
    check("mirrored: the chat ends a gap before the sheet",
          left.chat(height: 200).maxX == atRightEdge.minX - P.gap)

    // Nothing ever covers the sheet: not Wordy, not the chat, not the window
    // round them once Wordy has landed.
    var clear = true
    var onScreen = true
    for (sheet, screen) in [(middle, screen), (atRightEdge, screen)] {
        let placement = P(sheet: sheet, screen: screen)
        for height in [CGFloat(0), 80, 200, 10_000] {
            if placement.window(chatHeight: height).intersects(sheet) { clear = false }
            if placement.chat(height: height).intersects(sheet) { clear = false }
            if !screen.contains(placement.window(chatHeight: height)) { onScreen = false }
        }
        if placement.wordy.intersects(sheet) { clear = false }
    }
    check("the chat window never lies over the sheet", clear)
    check("and stays on the screen", onScreen)

    // A screen with no room on either side: to the right, beyond the screen,
    // rather than over the card.
    let cramped = P(sheet: atBothEdges, screen: narrowScreen)
    check("no room either side: still beside the card, not over it",
          cramped.side == .right && !cramped.window(chatHeight: 200).intersects(atBothEdges))

    // The flight starts at the card's corner, inside the sheet.
    let start = CGRect(x: middle.maxX - 40, y: middle.maxY - 100, width: 30, height: 30)
    let flight = right.flightWindow(from: start, chatHeight: 0)
    check("the window in flight covers where Wordy starts and where it lands",
          flight.contains(start) && flight.contains(right.wordy) && flight.contains(right.window(chatHeight: 0)))
}

func checkStudyKeys() {
    section("Chat beside the card: keys")

    for revealed in [false, true] {
        check("typing in the chat, answer \(revealed ? "shown" : "hidden"): the card has no key",
              StudyKeys.active(isTypingInChat: true, isRevealed: revealed).isEmpty)
    }

    let shown = StudyKeys.active(isTypingInChat: false, isRevealed: true)
    check("answer shown: all four grades", ReviewGrade.allCases.allSatisfy { shown.contains(.grade($0)) })
    check("answer shown: no reveal", !shown.contains(.reveal))
    check("answer shown: stop and both listen keys",
          shown.contains(.stop) && shown.contains(.hearWord) && shown.contains(.hearExample))

    let hidden = StudyKeys.active(isTypingInChat: false, isRevealed: false)
    check("answer hidden: reveal", hidden.contains(.reveal))
    check("answer hidden: no grade", !ReviewGrade.allCases.contains { hidden.contains(.grade($0)) })
    check("answer hidden: stop", hidden.contains(.stop))

    // The function takes no "chat is open": an open chat the learner is not
    // typing in leaves the keyboard to the card.
    check("an open chat without the cursor in it still grades from the keyboard", shown.contains(.grade(.good)))
}
