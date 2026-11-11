import SwiftUI

/// Wordy on his own, following what the conversation is doing.
struct WordyBadge: View {
    var layer: WordyLayer = .idle
    var size: CGFloat

    @State private var wordy = WordyDriver()

    var body: some View {
        WordyView(state: wordy.state, size: size)
            .onChange(of: layer, initial: true) { _, new in wordy.update(layer: new) }
    }
}
