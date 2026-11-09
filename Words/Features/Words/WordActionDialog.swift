import SwiftUI

/// A question waiting for an answer before words are deleted or started over.
/// Nothing is done until "run" is chosen; Escape and Cancel leave the words as
/// they are.
struct WordActionRequest: Identifiable {
    let id = UUID()
    let prompt: WordActionPrompt
    let run: () -> Void

    /// `nil` when none of the words exists any more.
    init?(_ kind: WordActionPrompt.Kind, ids: Set<UUID>, store: LibraryStore, run: @escaping () -> Void) {
        guard let prompt = WordActionPrompt(kind, ids: ids, in: store.library) else { return nil }
        self.prompt = prompt
        self.run = run
    }
}

extension View {
    /// Shows the question for `request` as a dialog with a red button.
    func wordActionDialog(_ request: Binding<WordActionRequest?>) -> some View {
        confirmationDialog(
            request.wrappedValue?.prompt.title ?? "",
            isPresented: Binding(
                get: { request.wrappedValue != nil },
                set: { if !$0 { request.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: request.wrappedValue
        ) { pending in
            Button(pending.prompt.buttonTitle, role: .destructive) { pending.run() }
            Button("Cancel", role: .cancel) { }
        } message: { pending in
            Text(pending.prompt.message)
        }
    }
}
