import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Statistics out of the app, for one language: a PDF a teacher reads, and a
/// JSON file an AI reads.
enum StatisticsExport {

    enum Kind {
        case teacher, ai

        var type: UTType { self == .teacher ? .pdf : .json }
    }

    /// "Study Report – English – 2026-12-02.pdf"
    static func fileName(_ kind: Kind, profile: LanguageProfile, asOf now: Date) -> String {
        let day = DictationProgress.day(now)
        let name = profile.name.replacingOccurrences(of: "/", with: "-")
        let base = kind == .teacher
            ? String(localized: "Study Report – \(name) – \(day)")
            : String(localized: "Words Statistics – \(name) – \(day)")
        return "\(base).\(kind.type.preferredFilenameExtension ?? "")"
    }

    /// The time of a language from everywhere it is kept, as Statistics
    /// counts it: the history, Dictation's file and `StudyTime.json`.
    static func time(of profile: LanguageProfile, in library: Library) async -> (StudyTime, [String: DictationDay]) {
        let dictation = await DictationStore.peekDays(for: profile.id)
        let log = StudyTimeStore.shared.log.days(for: profile, among: library.profiles)
        let tally = StudyTally(reviews: library.reviews, profileID: profile.id)
        return (StudyTime(tally: tally, dictation: dictation, log: log), dictation)
    }

    /// Asks where, then writes. The file is made only after the panel is
    /// answered, as of that moment; `done` hears the name written, or nil.
    static func run(
        _ kind: Kind, profile: LanguageProfile, library: @escaping () -> Library,
        now: @escaping () -> Date, done: @escaping (Result<String, any Error>?) -> Void
    ) {
        let panel = NSSavePanel()
        panel.title = kind == .teacher ? String(localized: "Report for a Teacher") : String(localized: "Statistics for AI")
        panel.nameFieldStringValue = fileName(kind, profile: profile, asOf: now())
        panel.allowedContentTypes = [kind.type]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        let write: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return done(nil) }
            let moment = now()
            let library = library()
            Task {
                do {
                    let (time, dictation) = await Self.time(of: profile, in: library)
                    let data: Data
                    switch kind {
                    case .teacher:
                        let report = StudyReport.make(profile: profile, library: library, time: time, asOf: moment)
                        guard let pdf = StudyReportPDF.data(report) else { throw CocoaError(.fileWriteUnknown) }
                        data = pdf
                    case .ai:
                        let app = AppVersion.described
                        data = try await Task.detached(priority: .userInitiated) {
                            try StudyExport.make(profile: profile, library: library, time: time, dictation: dictation,
                                                 asOf: moment, app: app).encoded()
                        }.value
                    }
                    try data.write(to: url, options: .atomic)
                    done(.success(url.lastPathComponent))
                } catch {
                    done(.failure(error))
                }
            }
        }
        // A sheet rather than `runModal`, which would stop the window answering.
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: write)
        } else {
            panel.begin(completionHandler: write)
        }
    }
}

/// The Statistics part of Export: which language, and the two files.
struct StatisticsExportSection: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AppClock.self) private var clock

    @State private var profileID: UUID?
    @State private var outcome: Outcome?

    private enum Outcome: Equatable {
        case writing
        case written(String)
        case failed(String)
    }

    /// The language the files are made for: the one picked here, or the one
    /// being studied.
    private var profile: LanguageProfile? {
        let profiles = store.library.profiles
        return profiles.first { $0.id == (profileID ?? router.profileID) } ?? profiles.first
    }

    var body: some View {
        let profiles = store.library.profiles
        let profile = self.profile

        Section {
            if profiles.count > 1 {
                Picker("Language", selection: Binding(
                    get: { profile?.id },
                    set: { profileID = $0 }
                )) {
                    ForEach(profiles) { item in
                        Text(verbatim: "\(item.flag)  \(item.name)").tag(Optional(item.id))
                    }
                }
            }

            row(
                "Report for a Teacher", detail: "PDF: the last 7 days day by day, the last 30 days, the words learned.",
                symbol: "doc.richtext", button: "Save PDF…", kind: .teacher, profile: profile
            )
            row(
                "Statistics for AI", detail: "JSON: every day, every word and its answers, the totals and the forecast.",
                symbol: "curlybraces", button: "Save JSON…", kind: .ai, profile: profile
            )

            if let outcome { status(outcome) }
        } header: {
            Text("Statistics")
        } footer: {
            Text("Made for one language, as of the moment you save.")
        }
        .onChange(of: profile?.id) { outcome = nil }
        // File → Save PDF… and Save JSON… (Д-031): the same buttons, pressed
        // from the menu.
        .onChange(of: router.command, initial: true) {
            guard case .saveStatistics(let report) = router.command else { return }
            router.command = nil
            if canSave(profile) { save(report == .teacher ? .teacher : .ai, profile: profile) }
        }
    }

    private func canSave(_ profile: LanguageProfile?) -> Bool {
        profile != nil && outcome != .writing && hasHistory(profile)
    }

    private func save(_ kind: StatisticsExport.Kind, profile: LanguageProfile?) {
        guard let profile else { return }
        outcome = .writing
        StatisticsExport.run(kind, profile: profile, library: { store.library }, now: { clock.now }) { result in
            switch result {
            case nil: outcome = nil
            case .success(let name): outcome = .written(name)
            case .failure(let error): outcome = .failed(error.localizedDescription)
            }
        }
    }

    private func row(
        _ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String,
        button: LocalizedStringKey, kind: StatisticsExport.Kind, profile: LanguageProfile?
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(Palette.secondaryText)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(button) { save(kind, profile: profile) }
                .disabled(!canSave(profile))
        }
    }

    @ViewBuilder
    private func status(_ outcome: Outcome) -> some View {
        switch outcome {
        case .writing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Writing…").foregroundStyle(Palette.secondaryText)
            }
        case .written(let name):
            Label("Saved \(name)", systemImage: "checkmark.circle")
                .foregroundStyle(Palette.secondaryText)
        case .failed(let message):
            StatusLabel(.warning, message, systemImage: "exclamationmark.triangle")
        }
    }

    /// A language with no words has nothing to report.
    private func hasHistory(_ profile: LanguageProfile?) -> Bool {
        guard let profile else { return false }
        return store.library.entries.contains { $0.profileID == profile.id }
    }
}
