import SwiftUI

/// Said when a file could not be taken into the library: a recording, a
/// photograph, a drawing. The library itself was not affected, so this is not
/// the red save-failure bar; it goes when it is dismissed.
struct MediaFailureNotice: View {
    let message: String
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Palette.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("A file couldn’t be added")
                    .font(.callout.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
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
}
