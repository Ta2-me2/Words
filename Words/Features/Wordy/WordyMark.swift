import SwiftUI

/// The small Wordy beside a field Wordy wrote (F30). Still, never animated:
/// a list may hold hundreds of them.
struct WordyMark: View {
    let fields: Set<EntryField>
    var size: CGFloat = 14

    var body: some View {
        WordyView(state: .rest, size: size, still: true, frozenAt: 0)
            .frame(width: size, height: size)
            .opacity(0.6)
            .help(AIMark.help(for: fields))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AIMark.help(for: fields))
    }
}
