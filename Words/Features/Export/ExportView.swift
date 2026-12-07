import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Export — handing decks to somebody else, or keeping a copy of one's own.
///
/// Two paths, chosen at the top (Д-006, DECISIONS п. 215). Share Decks shows
/// the whole library at once, every language and every deck, each with a
/// tick — not only the language being studied, because the one thing a
/// learner wants to hand over is often the deck they are not currently in —
/// and leaves the schedule behind unless asked. Back Up Library asks nothing:
/// all of it, with the schedule and every answer, which is what a move to
/// another Mac needs.
///
/// The path is read by the views below, never by this body: the toolbar is
/// made from it, and a body that changed with the path would hand AppKit a
/// new toolbar on every click of the control in it (see `AddWordsView`).
struct ExportView: View {
    @State private var model = ExportModel()

    var body: some View {
        ExportContent(model: model)
            .toolbar {
                ToolbarItem(id: "export.path", placement: .principal) {
                    ExportPathPicker()
                }
                ToolbarItem(id: "export.save", placement: .primaryAction) {
                    ExportButton(model: model)
                }
            }
    }
}

// MARK: - The toolbar

private struct ExportPathPicker: View {
    @AppStorage(ExportModel.Path.storageKey) private var path = ExportModel.Path.share

    var body: some View {
        Picker("Export", selection: $path) {
            Text("Share Decks").tag(ExportModel.Path.share)
            Text("Back Up Library").tag(ExportModel.Path.backUp)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 280)
    }
}

/// The screen's one action, at the top of the window rather than in a bar
/// along its bottom edge (Д-030).
private struct ExportButton: View {
    let model: ExportModel

    @Environment(LibraryStore.self) private var store
    @Environment(AppClock.self) private var clock
    @Environment(Router.self) private var router
    @AppStorage(ExportModel.Path.storageKey) private var path = ExportModel.Path.share

    var body: some View {
        let plan = model.plan(path, for: store.library, revision: store.revision, mediaURL: { store.mediaURL(for: $0) })

        HStack(spacing: Metrics.Space.s) {
            if model.state == .writing {
                ProgressView().controlSize(.small)
            }
            Button(action: { save(plan) }) {
                Text(path == .backUp ? "Back Up…" : "Export…")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(plan.isEmpty || model.state == .writing)
            .help(path == .backUp
                  ? "Save the whole library, with your progress, to a file"
                  : "Save the ticked decks to a file")
        }
        // File → Export… (Д-031): the same button, pressed from the menu.
        .onChange(of: router.command, initial: true) {
            guard router.command == .export else { return }
            router.command = nil
            if model.state != .writing { save(plan) }
        }
    }

    private func save(_ plan: ExportPlan) {
        guard !plan.isEmpty else { return }

        let name = path == .backUp
            ? ExportModel.backupName(on: clock.now)
            : model.suggestedName(for: plan, in: store.library)

        let panel = NSSavePanel()
        panel.title = path == .backUp ? String(localized: "Back Up Library") : String(localized: "Export")
        panel.nameFieldStringValue = "\(name).\(WordsPackage.fileExtension)"
        panel.canCreateDirectories = true
        if let type = UTType(filenameExtension: WordsPackage.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        panel.isExtensionHidden = false

        // As a sheet on the window rather than a modal of its own:
        // `runModal` stops the main thread, which stops the window answering
        // anything at all while the panel is up.
        let write: (NSApplication.ModalResponse) -> Void = { [model, store] response in
            guard response == .OK, let url = panel.url else { return }
            Task { await model.write(plan, to: url, using: store, appVersion: AppVersion.described) }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: write)
        } else {
            panel.begin(completionHandler: write)
        }
    }
}

// MARK: - The page

private struct ExportContent: View {
    @Bindable var model: ExportModel

    @Environment(LibraryStore.self) private var store
    @AppStorage(ExportModel.Path.storageKey) private var path = ExportModel.Path.share

    var body: some View {
        let plan = model.plan(path, for: store.library, revision: store.revision, mediaURL: { store.mediaURL(for: $0) })

        Form {
            outcome

            switch path {
            case .share:
                tree
                progress
                files(plan)
            case .backUp:
                backUp(plan)
            }

            StatisticsExportSection()
        }
        .formStyle(.grouped)
        .navigationTitle(AppSection.export.title)
        .navigationSubtitle(subtitle(plan))
        .onChange(of: model.selection) { model.reset() }
        .onChange(of: path) { model.reset() }
    }

    // MARK: How the last write went

    /// At the top, where the eye is after clicking the button above it.
    @ViewBuilder
    private var outcome: some View {
        switch model.state {
        case .choosing, .writing:
            EmptyView()

        case .written(let name, let words, let missing):
            Section {
                HStack(spacing: 12) {
                    if missing == 0 {
                        StatusLabel(.complete, text: Text("Wrote \(words) words to \(name)"))
                    } else {
                        StatusLabel(.warning, text: Text("Wrote \(name). \(missing) files were missing from the library and left out."))
                    }
                    Spacer(minLength: 8)
                    if let url = model.writtenURL {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.link)
                    }
                }
                .lineLimit(2)
            }

        case .failed(let message):
            Section {
                StatusLabel(.warning, message, systemImage: "exclamationmark.triangle")
                    .lineLimit(3)
            }
        }
    }

    // MARK: Share Decks

    private var tree: some View {
        Section {
            ForEach(store.library.profiles) { profile in
                language(profile)
            }
        } header: {
            Text("What to take")
        } footer: {
            Text("Ticking a deck ticks its subdecks.")
        }
    }

    /// Right under the tree, on the first screen: the one switch that decides
    /// whether the words arrive learned or new.
    private var progress: some View {
        Section {
            Toggle(isOn: $model.selection.includesProgress) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("My progress")
                    Text("Schedule and answer history. Leave off to share a deck to start from scratch.")
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func files(_ plan: ExportPlan) -> some View {
        let counts = counts(plan)
        return Section {
            kind("Photographs", symbol: "photo", isOn: $model.selection.includesPhotos, count: counts.photos)
            kind("Recordings", symbol: "waveform", isOn: $model.selection.includesRecordings, count: counts.sounds)
            kind("Drawings", symbol: "scribble", isOn: $model.selection.includesDrawings, count: counts.drawings)
        } header: {
            Text("Files")
        } footer: {
            // True whichever way the switches are set (Д-015).
            Text("Turn a kind off to leave its files out.")
        }
    }

    @ViewBuilder
    private func language(_ profile: LanguageProfile) -> some View {
        let nodes = ExportModel.nodes(for: profile.id, in: store.library)
        let overview = model.overview(of: store.library, revision: store.revision)
        let words = overview.words[profile.id] ?? 0

        TickRow(
            tick: model.tick(of: nodes),
            indent: 0,
            title: "\(profile.flag)  \(profile.name)",
            detail: profile.languagePair,
            count: words,
            isEnabled: !nodes.isEmpty
        ) {
            let wanted = model.tick(of: nodes) != .all
            for node in nodes { model.selection.set(node, to: wanted) }
        }

        ForEach(store.library.topLevelDecks(in: profile.id)) { deck in
            deckRow(deck, indent: 1)
            ForEach(store.library.subdecks(of: deck.id)) { subdeck in
                deckRow(subdeck, indent: 2)
            }
        }

        if nodes.contains(.unfiled(profile.id)) {
            let loose = overview.unfiled[profile.id] ?? 0
            TickRow(
                tick: model.selection.contains(.unfiled(profile.id)) ? .all : .none,
                indent: 1,
                title: String(localized: "Words in no deck"),
                detail: nil,
                count: loose,
                isEnabled: true
            ) {
                model.selection.set(.unfiled(profile.id), to: !model.selection.contains(.unfiled(profile.id)))
            }
        }
    }

    private func deckRow(_ deck: Deck, indent: Int) -> some View {
        let own = model.overview(of: store.library, revision: store.revision).inDeck[deck.id] ?? 0
        return TickRow(
            tick: model.selection.contains(.deck(deck.id)) ? .all : .none,
            indent: indent,
            title: deck.displayName,
            detail: nil,
            icon: deck.displayIcon,
            count: own,
            isEnabled: true
        ) {
            model.set(.deck(deck.id), to: !model.selection.contains(.deck(deck.id)), in: store.library)
        }
    }

    private func kind(_ title: LocalizedStringResource, symbol: String, isOn: Binding<Bool>, count: Int) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(Palette.secondaryText)
                    .frame(width: 18)
                Text(title)
                Spacer(minLength: 8)
                Text(isOn.wrappedValue ? "\(count)" : "—")
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
            }
        }
    }

    // MARK: Back Up Library

    private func backUp(_ plan: ExportPlan) -> some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 32) {
                figure(plan.profiles.count, "Languages")
                figure(plan.wordCount, "Words")
                figure(plan.mediaFiles.count, "Files")
                figure(plan.reviews.count, "Answers")
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        } header: {
            Text("Everything in the library")
        } footer: {
            Text("Every language and deck, with photographs, recordings and drawings, the schedule and every answer. Open the file in Words on another Mac to carry on where you left off.")
        }
    }

    private func figure(_ value: Int, _ label: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value, format: .number)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: What it comes to

    private func counts(_ plan: ExportPlan) -> (photos: Int, sounds: Int, drawings: Int) {
        var photos = 0, sounds = 0, drawings = 0
        for entry in plan.entries {
            if entry.picture != nil { photos += 1 }
            if entry.audio != nil { sounds += 1 }
            if entry.exampleAudio != nil { sounds += 1 }
            if entry.association != nil { drawings += 1 }
        }
        return (photos, sounds, drawings)
    }

    /// Words, files and size beside the title: the button they describe is
    /// in the same toolbar.
    private func subtitle(_ plan: ExportPlan) -> String {
        guard !plan.isEmpty else { return String(localized: "Nothing chosen") }
        var parts = [String(localized: "\(plan.wordCount) words")]
        if !plan.mediaFiles.isEmpty {
            parts.append(String(localized: "\(plan.mediaFiles.count) files"))
        }
        if plan.mediaBytes > 0 {
            parts.append(String(localized: "about \(plan.mediaBytes.formatted(.byteCount(style: .file)))"))
        }
        return parts.joined(separator: " · ")
    }
}

/// One row of the export tree: a tick, a name, and what ticking it takes.
private struct TickRow: View {
    let tick: ExportModel.Tick
    let indent: Int
    let title: String
    var detail: String?
    var icon: DeckIcon?
    let count: Int
    let isEnabled: Bool
    let toggle: () -> Void

    var body: some View {
        // A real button rather than a row with a tap gesture on it: a gesture
        // is invisible to the keyboard and to VoiceOver, which would leave the
        // whole screen unusable without a mouse.
        Button(action: toggle) {
            row
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel("\(title), \(count) words")
        .accessibilityAddTraits(tick == .all ? .isSelected : [])
    }

    private var row: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: CGFloat(indent) * 20, height: 1)

            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(tick == .none ? Palette.secondaryText : Palette.selection)

            if let icon {
                switch icon {
                case .symbol(let name):
                    Image(systemName: name).foregroundStyle(Palette.secondaryText).frame(width: 18)
                case .emoji(let emoji):
                    Text(emoji).frame(width: 18)
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                }
            }

            Spacer(minLength: 8)

            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(Palette.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .opacity(isEnabled ? 1 : 0.5)
    }

    private var symbol: String {
        switch tick {
        case .none: "square"
        case .some: "minus.square.fill"
        case .all: "checkmark.square.fill"
        }
    }
}
