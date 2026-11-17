import SwiftUI

/// The whole list, for when the typed word was not understood or the learner
/// would rather point than type.
struct LanguageChoice: View {

    var title: LocalizedStringResource = "Which language?"
    var subtitle: LocalizedStringResource = "The one you want to learn."
    var onPick: (String) -> Void
    /// `nil` where a made-up language makes no sense (the meanings' language
    /// needs a text for it; a made-up one has none).
    var onInvent: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: title,
                subtitle: subtitle
            )

            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(LanguageCatalog.sortedCodes, id: \.self) { code in
                        Button { onPick(code) } label: {
                            HStack(spacing: 10) {
                                Text(LanguageCatalog.defaultFlag(for: code))
                                    .font(.title3)
                                Text(LanguageCatalog.name(for: code))
                                    .font(.body)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(.quaternary.opacity(0.35))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Metrics.cardPadding)
            }

            SheetActions {
                if let onInvent {
                    Button("Mine isn’t here…", action: onInvent)
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.secondaryText)
                }

                Spacer(minLength: 0)

                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(Metrics.cardPadding)
        }
        .frame(width: 520, height: 520)
    }
}

/// A language the app has never heard of, named by the person learning it.
struct InventLanguage: View {

    var onMake: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var flag = ""

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Your Language",
                subtitle: "Name it and give it a flag. Everything else works the same."
            )

            Form {
                Section {
                    HStack(spacing: 10) {
                        FlagField(flag: $flag)
                        TextField("Name", text: $name, prompt: Text("Language name"))
                            .labelsHidden()
                            .onSubmit(make)
                    }
                } footer: {
                    Text("Press ⌃⌘Space for the emoji picker.")
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .formStyle(.grouped)

            SheetActions {
                Spacer(minLength: 0)

                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("Start", action: make)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(Metrics.cardPadding)
        }
        .frame(width: 440, height: 290)
    }

    private func make() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onMake(trimmed, flag.isEmpty ? "🏳️" : flag)
    }
}
