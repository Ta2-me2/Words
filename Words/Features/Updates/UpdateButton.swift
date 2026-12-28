import AppUpdates
import SwiftUI

/// At the foot of the sidebar while there is a newer Words than this one, and
/// nowhere otherwise (F54). It never interrupts a sitting: what is new, and the
/// question whether to install it, come up only when it is pressed.
struct UpdateButton: View {
    @Environment(AppUpdater.self) private var updates

    var body: some View {
        if let update = updates.available {
            VStack(alignment: .leading, spacing: Metrics.Space.s) {
                Button {
                    updates.checkForUpdates()
                } label: {
                    HStack(spacing: Metrics.Space.s) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(Palette.selection)
                        Text("Update")
                            .fontWeight(.medium)
                        Spacer(minLength: Metrics.Space.xs)
                        Text(update.version)
                            .foregroundStyle(Palette.secondaryText)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .disabled(!updates.canCheck)
                .help("Words \(update.version) is available")
                .accessibilityLabel("Update to Words \(update.version)")

                if updates.installFailed {
                    StatusLabel(.warning, text: Text("Words couldn’t update itself."))
                        .font(.callout)
                    Link("Download from GitHub", destination: updates.releasePage)
                        .font(.callout)
                }
            }
            .padding(.horizontal, Metrics.Space.m)
            .padding(.vertical, Metrics.Space.m)
        }
    }
}

/// Words ▸ Check for Updates…, where every Mac application has it.
struct CheckForUpdatesCommand: View {
    let updates: AppUpdater

    var body: some View {
        Button("Check for Updates…") { updates.checkForUpdates() }
            .disabled(!updates.canCheck)
    }
}

/// Settings ▸ General: which version this is, and whether to look for a newer
/// one without being asked.
struct UpdateSettings: View {
    @Environment(AppUpdater.self) private var updates

    var body: some View {
        @Bindable var updates = updates

        Section {
            LabeledContent("Version \(AppVersion.short)") {
                Button("Check for Updates…") { updates.checkForUpdates() }
                    .disabled(!updates.canCheck)
            }
            Toggle("Check for updates automatically", isOn: $updates.checksAutomatically)
        } header: {
            Text("Updates")
        } footer: {
            Text("Once a day Words asks GitHub whether there is a newer version. Nothing about you or your words is sent.")
        }
    }
}
