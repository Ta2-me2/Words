import AppKit
import SwiftUI

/// Said when a library file was moved aside and the app opened without it.
///
/// Without it the app would look new, the introduction would invite the
/// learner to begin again, and the old words — safe, in the next file — would
/// be one more reason to think they were gone.
struct SetAsideNotice: View {
    let file: SetAsideLibrary
    /// How many such files there are; the newest is the one named.
    let count: Int
    /// The library now open has no language in it. Only then is it called new.
    let isLibraryEmpty: Bool
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "archivebox")
                .foregroundStyle(Palette.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.isFromNewerVersion
                     ? "Your earlier library was saved by a newer version of Words"
                     : "Your earlier library couldn’t be opened")
                    .font(.callout.weight(.semibold))
                explanation
                    .font(.caption)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(QuietIconButtonStyle())
            .help("Dismiss")
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.warning.opacity(0.18))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var explanation: Text {
        let more = count > 1 ? " (and \(count - 1) more)" : ""
        return isLibraryEmpty
            ? Text("It wasn’t deleted: it’s in the Words folder as “\(file.url.lastPathComponent)”\(more). This is a new, empty library.")
            : Text("It wasn’t deleted: it’s in the Words folder as “\(file.url.lastPathComponent)”\(more).")
    }
}
