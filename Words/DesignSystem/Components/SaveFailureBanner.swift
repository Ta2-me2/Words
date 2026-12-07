import AppKit
import SwiftUI

/// The bar across the top of the window while changes are not reaching the
/// disk. It stays until a save works: a learner who keeps answering cards on a
/// full disk has to know that none of it is kept.
///
/// It says what happened in the app's own words, and where: the folder's path,
/// and a button that opens it. The system's text — the temporary file's name,
/// the error as the operating system put it — is under the pointer, for
/// whoever wants it (DECISIONS п. 219).
struct SaveFailureBanner: View {
    let problem: WriteProblem
    var retry: () -> Void

    var body: some View {
        HStack(spacing: Metrics.Space.s) {
            Image(systemName: "exclamationmark.triangle.fill")
            VStack(alignment: .leading, spacing: 2) {
                Text("Your changes aren’t being saved")
                    .font(.callout.weight(.semibold))
                // Two lines at most, and no fixed size: a text that insists on
                // its own height is measured at no width at all when the
                // window works out how small it may be, and grew tall enough
                // to push the whole window off its top edge.
                Text(problem.advice)
                    .font(.caption)
                    .lineLimit(2)
                    .help(problem.detail)
                if let folder = problem.folder {
                    Text(Self.shown(folder))
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(problem.detail)
                }
            }
            Spacer(minLength: Metrics.Space.xs)
            if let folder = problem.nearestExistingFolder {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
            }
            Button("Try Again", action: retry)
        }
        // Dark on the red: white on system red is 3.4–3.6:1 (DECISIONS п. 214).
        .foregroundStyle(Palette.onBrightFill)
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.critical)
    }

    /// The path as Finder people know it: the home folder as a tilde.
    private static func shown(_ folder: URL) -> String {
        (folder.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }
}
