import SwiftUI

/// "Introduce yourself" from Getting Started: three answers that become the
/// language's new-word limit and what Wordy remembers (F32, F28).
///
/// Lists rather than a conversation, so it works before any AI is chosen and
/// the answers mean the same thing every time.
struct IntroductionSheet: View {
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(MemoryStore.self) private var memory
    @Environment(\.dismiss) private var dismiss

    @State private var answers = IntroductionAnswers()
    /// The goal picker's own value: one of the list, or the learner's words.
    @State private var goalChoice: GoalChoice = .listed(.fun)

    private enum GoalChoice: Hashable {
        case listed(LearnerGoal)
        case own
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Tell Wordy About Yourself",
                subtitle: "For \(profile.displayName). You can change all of it later."
            )

            Form {
                Section {
                    Picker("Why are you learning it?", selection: $goalChoice) {
                        ForEach(LearnerGoal.allCases) { goal in
                            Text(goal.title).tag(GoalChoice.listed(goal))
                        }
                        Divider()
                        Text("Something else").tag(GoalChoice.own)
                    }
                    if goalChoice == .own {
                        TextField("Your goal", text: $answers.ownGoal, prompt: Text("moving to Berlin"))
                    }

                    Picker("Your level", selection: $answers.level) {
                        ForEach(LearnerLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }

                    Picker("Time a day", selection: $answers.minutes) {
                        ForEach(DailyMinutes.allCases) { minutes in
                            Text(minutes.title).tag(minutes)
                        }
                    }
                } footer: {
                    Text(footer)
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)

            Divider()

            SheetActions {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("Save") { commit() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(width: 460, height: goalChoice == .own ? 380 : 340)
    }

    private var footer: String {
        let limit = answers.minutes.newLimit
        return memory.memory.isOn
            ? String(localized: "\(limit) new words a day. Wordy will remember your goal, level and time.")
            : String(localized: "\(limit) new words a day. Wordy’s memory is off, so nothing is remembered.")
    }

    private func commit() {
        var answers = answers
        switch goalChoice {
        case .listed(let goal):
            answers.goal = goal
            answers.ownGoal = ""
        case .own:
            answers.goal = nil
        }
        store.introduce(answers, profileID: profile.id, memory: memory, progress: .live)
        dismiss()
    }
}
