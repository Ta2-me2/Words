import AppKit
import SwiftUI

/// A SwiftUI view as AppKit sees it — its window and where it is on screen.
///
/// Put `ViewAnchor.Reader` behind the view; the anchor then holds the AppKit
/// view that stands in its place. Used where something outside the window has
/// to start from a view inside it, such as Wordy's flight to the chat.
@MainActor
final class ViewAnchor {
    weak var view: NSView?

    struct Reader: NSViewRepresentable {
        let anchor: ViewAnchor

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            anchor.view = view
            return view
        }

        func updateNSView(_ nsView: NSView, context: Context) {
            anchor.view = nsView
        }
    }
}
