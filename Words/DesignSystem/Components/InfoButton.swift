import SwiftUI

/// What a block of a screen is and how to read it, behind an ⓘ beside its
/// title, instead of small print under it (DECISIONS п. 187).
///
/// Lines may carry Markdown (`**bold**`); the example, if any, is set apart
/// at the end, so that the reader sees the idea on real numbers.
struct InfoNote {
    var title: LocalizedStringResource
    var lines: [LocalizedStringResource]
    var example: LocalizedStringResource?
}

struct InfoButton: View {
    let note: InfoNote

    @State private var isShown = false

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: "info.circle")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Palette.secondaryText)
        .help("What this means")
        .accessibilityLabel(Text("About \(String(localized: note.title))"))
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(note.title)
                    .font(.headline)

                ForEach(note.lines.indices, id: \.self) { index in
                    Text(AttributedString(localized: note.lines[index]))
                }

                if let example = note.example {
                    Text(AttributedString(localized: example))
                        .foregroundStyle(Palette.secondaryText)
                        .padding(.top, 2)
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 320, alignment: .leading)
            .padding(14)
        }
    }
}

/// A block's title with its ⓘ, as `SectionHeader` draws titles.
struct InfoHeader: View {
    let title: LocalizedStringResource
    let note: InfoNote
    /// A smaller title, for a part inside a block.
    var isPart = false

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            Text(title)
                .font(isPart ? .caption : .subheadline.weight(.semibold))
                .foregroundStyle(Palette.secondaryText)
            InfoButton(note: note)
                .controlSize(isPart ? .mini : .small)
                .font(isPart ? .caption : .subheadline)
            Spacer(minLength: 0)
        }
    }
}
