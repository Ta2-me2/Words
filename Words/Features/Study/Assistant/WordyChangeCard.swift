import SwiftUI

/// What Wordy proposes to change, under its answer: the list, Apply and Not
/// now; once applied, one line with Undo (DECISIONS п. 154).
struct WordyChangeCard: View {
    let assistant: CardAssistant
    let messageID: UUID

    @State private var expanded: Set<String> = []

    /// Whether there is anything to show under this answer.
    static func hasContent(_ assistant: CardAssistant, _ messageID: UUID) -> Bool {
        assistant.proposals[messageID] != nil
            || assistant.changeMark(for: messageID) != nil
            || assistant.applyProblems[messageID] != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if assistant.proposals[messageID] != nil {
                proposal
            }
            if let problem = assistant.applyProblems[messageID] {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let mark = assistant.changeMark(for: messageID) {
                applied(mark)
            }
        }
    }

    private var proposal: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Wordy proposes")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)

            ForEach(assistant.cardSections(for: messageID), id: \.title) { section in
                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title)
                        .font(.callout.weight(.semibold))
                    let all = expanded.contains(section.title) || section.rows.count <= WordyCard.shortRows
                    ForEach(Array((all ? section.rows : Array(section.rows.prefix(WordyCard.shortRows))).enumerated()), id: \.offset) { _, row in
                        Text(row)
                            .font(.callout)
                            .lineLimit(2)
                            .padding(.leading, 8)
                    }
                    if !all {
                        Button("Show all \(section.rows.count)") { expanded.insert(section.title) }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .padding(.leading, 8)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Not now") { assistant.dismissProposal(messageID) }
                    .buttonStyle(.bordered)
                Button("Apply") { assistant.apply(messageID) }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.subtleFill, in: .rect(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func applied(_ mark: WordyChangeMark) -> some View {
        if mark.undoneAt == nil {
            HStack {
                Label(assistant.appliedLine(for: mark), systemImage: "checkmark.circle")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Undo", systemImage: "arrow.uturn.backward") { assistant.undo(messageID) }
                    .buttonStyle(.borderless)
            }
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
        } else {
            Label(assistant.undoneLine(for: mark), systemImage: "arrow.uturn.backward.circle")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
