import AppKit

/// One line of a menu opened from code.
struct MenuChoice {
    var title: String
    var isOn = false
    var isEnabled = true
    var action: () -> Void
}

/// A menu opened under a view, from a click or from the keyboard.
///
/// SwiftUI's `Menu` draws its own label and opens only when pressed. Where the
/// thing pressed must look like something else — a word's article on a card —
/// or must open from Space as well, the menu is AppKit's, shown under the view
/// a `ViewAnchor` stands behind.
enum PopUpMenu {

    static func show(_ choices: [MenuChoice], under anchor: ViewAnchor) {
        guard let view = anchor.view else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for choice in choices {
            // The menu item keeps its target alive: a target is held weakly.
            let target = Target(run: choice.action)
            let item = NSMenuItem(title: choice.title, action: #selector(Target.fire), keyEquivalent: "")
            item.target = target
            item.representedObject = target
            item.state = choice.isOn ? .on : .off
            item.isEnabled = choice.isEnabled
            menu.addItem(item)
        }
        let below = view.isFlipped ? view.bounds.maxY + 4 : view.bounds.minY - 4
        menu.popUp(positioning: nil, at: NSPoint(x: view.bounds.minX, y: below), in: view)
    }

    private final class Target: NSObject {
        let run: () -> Void

        init(run: @escaping () -> Void) {
            self.run = run
        }

        @objc func fire() { run() }
    }
}
