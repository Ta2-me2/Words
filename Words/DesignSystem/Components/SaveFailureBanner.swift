import SwiftUI

/// The bar across the top of the window while changes are not reaching the
/// disk. It stays until a save works: a learner who keeps answering cards on a
/// full disk has to know that none of it is kept.
struct SaveFailureBanner: View {
    let message: String
    var retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
            VStack(alignment: .leading, spacing: 2) {
                Text("Your changes aren’t being saved")
                    .font(.callout.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Button("Try Again", action: retry)
        }
        // Dark on the red: white on system red is 3.4–3.6:1 (DECISIONS п. 214).
        .foregroundStyle(Palette.onBrightFill)
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.critical)
    }
}
