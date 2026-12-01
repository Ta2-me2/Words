import AppKit
import SwiftUI

/// Words › Settings… — the app's own preferences.
///
/// Most of what a learner sets belongs to a language and lives with it. What
/// is here is the app's: how it looks, and which model answers questions about
/// a card.
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        TabView(selection: $settings.settingsTab) {
            Tab("General", systemImage: "gearshape", value: AppSettings.SettingsTab.general) {
                GeneralSettings()
            }
            Tab("Wordy", systemImage: "brain.head.profile", value: AppSettings.SettingsTab.wordy) {
                WordySettings()
            }
            Tab("AI", systemImage: "sparkles", value: AppSettings.SettingsTab.ai) {
                CompanionSettings()
            }
        }
        // One size for every tab, so the window does not jump between them;
        // a longer tab scrolls inside it (DECISIONS п. 189).
        .frame(width: 560, height: 600)
    }
}

private struct GeneralSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        Form {
            Picker("Appearance", selection: $settings.appearance) {
                ForEach(AppSettings.Appearance.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.segmented)

            BrowserSettings()
        }
        .formStyle(.grouped)
    }
}

/// Words EX, the browser extension, and the browsers on this Mac it can reach
/// Words from (DECISIONS п. 188). Words EX reads the words you know and puts
/// the ones from an episode into a deck, through a small tool inside this app;
/// a browser starts it only once it has been told where it is ("Connect").
private struct BrowserSettings: View {
    @State private var states: [BrowserConnection.Browser: BrowserConnection.State] = [:]
    /// Where each browser's app is, found by its bundle id.
    @State private var apps: [String: URL] = [:]
    @State private var problem: String?
    @AppStorage(APIKeyLedger.sharingKey) private var sharesKeys = false

    private var bridge: URL { BrowserConnection.bridgeURL() }
    private var support: URL { BrowserConnection.applicationSupport }

    /// The Chromium browsers installed on this Mac, and any that was
    /// connected before. By the app, not by its data folder: other tools make
    /// empty folders for browsers that were never installed.
    private var supported: [BrowserConnection.Browser] {
        BrowserConnection.known.filter {
            apps[$0.bundleID] != nil || (states[$0] ?? .notConnected) != .notConnected
        }
    }

    private var others: [BrowserConnection.OtherBrowser] {
        BrowserConnection.unsupported.filter { apps[$0.bundleID] != nil }
    }

    var body: some View {
        Section {
            extensionRow
        } footer: {
            Text("Words EX sees your words and adds new ones from series. Words doesn’t need to be open.")
        }

        Section {
            Toggle("Share API keys with Words EX", isOn: $sharesKeys)
        } footer: {
            Text("A key changed or removed in one changes in the other. Words EX keeps its keys in the browser, outside Keychain.")
        }

        Section {
            if supported.isEmpty {
                Text("No supported browser found. Words EX runs in Chrome and other browsers built on Chromium.")
                    .foregroundStyle(Palette.secondaryText)
            }
            ForEach(supported) { browser in
                browserRow(browser)
            }
            ForEach(others) { other in
                HStack(spacing: 10) {
                    icon(of: other.bundleID)
                    Text(other.name)
                    Spacer()
                    Text("Not supported yet")
                        .foregroundStyle(Palette.secondaryText)
                }
                .opacity(0.5)
            }
        } header: {
            Text("Browsers")
        } footer: {
            if let problem {
                Text(problem).foregroundStyle(.red)
            } else {
                Text("Connect the browser where you use Words EX.")
            }
        }
        .onAppear { reload() }
    }

    private var extensionRow: some View {
        HStack(spacing: 12) {
            Image("WordsEXLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Words EX")
                    .font(.headline)
                Text("Browser extension: words from the series you watch.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
            }
            Spacer()
            if let store = BrowserConnection.storeURL {
                Button("Install") { NSWorkspace.shared.open(store) }
            } else {
                Button("Install") {}
                    .disabled(true)
                    .help("Coming soon to the Chrome Web Store")
            }
        }
    }

    private func browserRow(_ browser: BrowserConnection.Browser) -> some View {
        HStack(spacing: 10) {
            icon(of: browser.bundleID)
            Text(browser.name)
            Spacer()
            switch states[browser] ?? .notConnected {
            case .connected:
                Label("Connected", systemImage: "checkmark.circle")
                    .foregroundStyle(Palette.secondaryText)
                Button("Disconnect") { disconnect(browser) }
            case .outOfDate:
                Text("Needs reconnecting")
                    .foregroundStyle(Palette.secondaryText)
                Button("Reconnect") { connect(browser) }
            case .notConnected:
                Button("Connect") { connect(browser) }
            }
        }
    }

    @ViewBuilder
    private func icon(of bundleID: String) -> some View {
        if let url = apps[bundleID] {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "globe")
                .frame(width: 22, height: 22)
                .foregroundStyle(Palette.secondaryText)
                .accessibilityHidden(true)
        }
    }

    private func reload() {
        let ids = BrowserConnection.known.map(\.bundleID) + BrowserConnection.unsupported.map(\.bundleID)
        apps = Dictionary(uniqueKeysWithValues: ids.compactMap { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { (id, $0) }
        })
        states = Dictionary(uniqueKeysWithValues: BrowserConnection.known.map {
            ($0, BrowserConnection.state(of: $0, bridge: bridge, in: support))
        })
    }

    private func connect(_ browser: BrowserConnection.Browser) {
        do {
            try BrowserConnection.connect([browser], bridge: bridge)
            problem = nil
        } catch BrowserConnection.Failure.noBridge {
            problem = String(localized: "This copy of Words has no browser tool in it. Build or install the app again.")
        } catch BrowserConnection.Failure.write(let name, let reason) {
            problem = String(localized: "Could not connect \(name): \(reason)")
        } catch {
            problem = error.localizedDescription
        }
        reload()
    }

    private func disconnect(_ browser: BrowserConnection.Browser) {
        BrowserConnection.disconnect([browser])
        problem = nil
        reload()
    }
}


/// Which model answers beside the cards, and installing the ones that run on
/// this Mac: Apple Intelligence, then the local models by class of power.
struct CompanionSettings: View {
    @Environment(AIHub.self) private var ai
    @Environment(CompanionInstaller.self) private var installer

    /// The model waiting for the learner to agree to its licence.
    @State private var confirming: LocalModel?
    @State private var removing: LocalModel?
    @State private var removingLegacy = false

    var body: some View {
        Form {
            Section {
                appleRow
            }

            Section {
                ForEach(LocalModel.Tier.allCases, id: \.self) { tier in
                    tierLabel(tier)
                    ForEach(LocalModel.models(in: tier)) { model in
                        localRow(model)
                    }
                }
            }

            APISettings()

            if let size = installer.legacyBytes {
                Section {
                    legacyRow(size)
                } header: {
                    Text("From an earlier version")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.primaryText)
                }
            }

            Section {
                LabeledContent("Stored in") {
                    Button("Show in Finder") { showFolder() }
                        .buttonStyle(.link)
                }
            } footer: {
                Text("Models you install run entirely on this Mac. Nothing you ask them leaves it.")
            }
        }
        .formStyle(.grouped)
        .onAppear { installer.refresh() }
        .alert(
            "Install \(confirming?.name ?? "")?",
            isPresented: .init(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            presenting: confirming
        ) { model in
            Button("Install") { begin(model) }
            Button("Read the \(model.licenseName)") { NSWorkspace.shared.open(model.licenseURL) }
            Button("Cancel", role: .cancel) { }
        } message: { model in
            Text("\(bytes(model.downloadBytes)) is downloaded from Hugging Face. \(model.name) is made by \(model.maker) and provided under the \(model.licenseName); by installing it you agree to them.")
        }
        .alert(
            "Remove \(removing?.name ?? "")?",
            isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { model in
            Button("Remove", role: .destructive) {
                if ai.choice == .local(model.id) { ai.select(.apple) }
                Task { await installer.remove(model) }
            }
            Button("Cancel", role: .cancel) { }
        } message: { model in
            Text("It frees \(bytes(sizeOf(model))). You can install it again at any time.")
        }
        .alert("Remove \(LocalModel.legacyName)?", isPresented: $removingLegacy) {
            Button("Remove", role: .destructive) {
                Task { await installer.removeLegacy() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("It frees \(bytes(installer.legacyBytes ?? 0)). It is no longer offered, so it can’t be installed again here.")
        }
    }

    // MARK: - Apple Intelligence

    private var appleRow: some View {
        CompanionRow(
            isSelected: ai.choice == .apple,
            isSelectable: true,
            isDimmed: false,
            isLocked: false,
            title: "Apple Intelligence" // not UI: a product name, never translated
        ) {
            ai.select(.apple)
        } icon: {
            Image(systemName: "apple.intelligence")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Palette.primaryText)
                .padding(2)
        } badges: {
            abilityMarks(AppleEngine().capabilities, acts: AppleEngine().canAct)
        } detail: {
            Text("Built into macOS. Nothing to download.")
        } status: {
            switch AppleEngine.currentReadiness {
            case .ready:
                Label("Ready", systemImage: "checkmark.circle")
                    .foregroundStyle(Palette.secondaryText)
            case .turnedOff:
                Button("Turn On…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            case .preparing:
                Text("Getting ready…")
                    .foregroundStyle(Palette.secondaryText)
            case .unsupported, .notInstalled, .retired, .needsSetup:
                Text("Not available on this Mac")
                    .foregroundStyle(Palette.secondaryText)
            }
        }
    }

    // MARK: - Models on this Mac

    /// A quiet line inside the block that says which class of power the
    /// models under it are.
    private func tierLabel(_ tier: LocalModel.Tier) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(AIText.tierTitle(tier))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.primaryText)
            Text(AIText.tierNote(tier))
                .font(.caption2)
                .foregroundStyle(Palette.secondaryText)
        }
        .padding(.top, 2)
        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
    }

    @ViewBuilder
    private func localRow(_ model: LocalModel) -> some View {
        let state = installer.state(of: model)
        let installed = installer.isInstalled(model)
        let supported = LocalModelEngine.canRunHere
        let shortage = shortage(of: model, state: state)

        CompanionRow(
            isSelected: ai.choice == .local(model.id),
            isSelectable: installed && supported,
            isDimmed: shortage != nil,
            isLocked: shortage != nil,
            title: model.name
        ) {
            ai.select(.local(model.id))
        } icon: {
            Image(model.logoName)
                .resizable()
                .scaledToFit()
        } badges: {
            HStack(spacing: 8) {
                abilityMarks(model.capabilities, acts: model.capabilities.contains(.toolCalling))
                if installer.recommended == model {
                    Text(AIText.recommendedBadge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Palette.selection)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Palette.selection.opacity(0.15), in: .capsule)
                        .lineLimit(1)
                        .fixedSize()
                        .help("Recommended for this Mac")
                }
            }
        } detail: {
            detailLine(of: model)
        } status: {
            localStatus(model, state: state, shortage: shortage)
        }
    }

    /// How far short this Mac falls of a model it has not got yet, if it does.
    private func shortage(of model: LocalModel, state: CompanionInstaller.State) -> AIText.Shortage? {
        switch state {
        case .notInstalled, .partial: AIText.shortage(installer.offer(for: model))
        case .downloading, .installed, .failed: nil
        }
    }

    @ViewBuilder
    private func localStatus(_ model: LocalModel, state: CompanionInstaller.State, shortage: AIText.Shortage?) -> some View {
        if !LocalModelEngine.canRunHere {
            Text("Needs macOS 27")
                .foregroundStyle(Palette.secondaryText)
        } else {
            switch state {
            case .notInstalled:
                if let shortage {
                    ShortageGauge(shortage: shortage)
                } else {
                    Button("Install…") { confirming = model }
                }
            case .partial(let received):
                if let shortage {
                    VStack(alignment: .trailing, spacing: 6) {
                        ShortageGauge(shortage: shortage)
                        Button("Remove…") { removing = model }
                    }
                } else {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(bytes(received)) of \(bytes(model.downloadBytes))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Palette.secondaryText)
                        HStack(spacing: 8) {
                            Button("Resume") { begin(model) }
                            Button("Remove…") { removing = model }
                        }
                    }
                    .fixedSize()
                }
            case .downloading(let fraction, let received, let total):
                HStack(spacing: 8) {
                    // The bar is as wide as the figures above it, so it never
                    // reaches the button beside it.
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(bytes(received)) of \(bytes(total))")
                            .font(.caption)
                            .monospacedDigit()
                            .lineLimit(1)
                            .foregroundStyle(Palette.secondaryText)
                        ProgressView(value: fraction)
                    }
                    .frame(width: 112)
                    Button("Stop", systemImage: "xmark.circle.fill") { installer.cancel(model) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(Palette.secondaryText)
                        .help("Stop the download. What has arrived is kept for next time.")
                }
            case .installed(let size):
                HStack(spacing: 8) {
                    Text(bytes(size))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                    Button("Remove…") { removing = model }
                }
            case .failed(let message):
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Palette.warning)
                        .help(message)
                    Button("Try Again") { begin(model) }
                }
            }
        }
    }

    /// The maker, the licence (a link) and the size.
    private func detailLine(of model: LocalModel) -> some View {
        HStack(spacing: 5) {
            Text("\(model.maker) ·")
            Link(model.licenseName, destination: model.licenseURL)
            Text("· \(bytes(model.downloadBytes))")
        }
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: - From an earlier version

    private func legacyRow(_ size: Int64) -> some View {
        CompanionRow(
            isSelected: ai.choice == .local(LocalModel.legacyID),
            isSelectable: false,
            isDimmed: true,
            isLocked: false,
            title: LocalModel.legacyName
        ) {
        } icon: {
            Image("GemmaLogo")
                .resizable()
                .scaledToFit()
        } badges: {
            EmptyView()
        } detail: {
            Text(AIText.legacyNote)
                .foregroundStyle(Palette.warning)
        } status: {
            HStack(spacing: 8) {
                Text(bytes(size))
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
                Button("Remove…") { removingLegacy = true }
            }
        }
    }

    // MARK: - Pieces

    /// What a model can do beyond words: a mark for each, explained under the pointer.
    private func abilityMarks(_ capabilities: AICapabilities, acts: Bool) -> some View {
        HStack(spacing: 6) {
            if capabilities.contains(.seesPictures) {
                AbilityMark(symbol: "photo", ability: .seesPictures)
            }
            if acts {
                AbilityMark(symbol: "hand.point.up.left", ability: .toolCalling)
            }
        }
    }

    /// Downloads a model and, when it is there, makes it the companion: the
    /// learner asked for it, and being asked to choose it afterwards is a step
    /// that answers itself.
    private func begin(_ model: LocalModel) {
        installer.install(model) { ai.select(.local(model.id)) }
    }

    private func sizeOf(_ model: LocalModel) -> Int64 {
        switch installer.state(of: model) {
        case .installed(let size), .partial(let size): return size
        default: return model.downloadBytes
        }
    }

    private func showFolder() {
        let folder = LibraryLocation.modelsURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// Plain "0 kB" at the start of a download rather than the "Zero kB" the
    /// formatter spells out by default.
    private func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file, spellsOutZero: false))
    }
}

extension LocalModel {
    /// The maker's mark in the asset catalogue.
    var logoName: String {
        maker == "Google" ? "GemmaLogo" : "QwenLogo" // not UI: a model maker, matched against data
    }
}

/// A small mark that says, when the pointer rests on it, what it means. A
/// popover rather than a system tooltip, which a row that can be clicked
/// swallows.
struct AbilityMark: View {
    let symbol: String
    let ability: AICapabilities

    @State private var resting = false
    @State private var shown = false

    var body: some View {
        Image(systemName: symbol)
            .font(.callout)
            .foregroundStyle(resting ? Palette.primaryText : Palette.secondaryText)
            .padding(2)
            .contentShape(.rect)
            .onHover { inside in
                resting = inside
                if inside {
                    Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        if resting { shown = true }
                    }
                } else {
                    shown = false
                }
            }
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                Text(AIText.abilityHelp(ability))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 220, alignment: .leading)
                    .padding(10)
            }
            .accessibilityLabel(AIText.abilityHelp(ability))
    }
}

/// How far short the Mac falls: a bar of what it has against what is needed,
/// the need marked at the end of it.
private struct ShortageGauge: View {
    let shortage: AIText.Shortage

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Capsule()
                .fill(Palette.subtleFill)
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(Palette.tertiaryText)
                            .frame(width: proxy.size.width * shortage.fraction)
                    }
                }
                .overlay(alignment: .trailing) {
                    Capsule()
                        .fill(Palette.warning)
                        .frame(width: 2, height: 12)
                }
            HStack {
                Text(shortage.have)
                Spacer(minLength: 8)
                Text(shortage.need)
                    .fontWeight(.medium)
                    .foregroundStyle(Palette.warning)
            }
            .font(.caption2)
            .foregroundStyle(Palette.secondaryText)
        }
        .frame(width: 170)
        .accessibilityElement(children: .combine)
    }
}

/// One model to choose: a round selection mark, its logo, its name and marks,
/// what it is, and on the right whatever it needs — installing, a download,
/// removing. A model this Mac cannot take is quiet and carries a lock.
struct CompanionRow<Icon: View, Badges: View, Detail: View, Status: View>: View {
    let isSelected: Bool
    let isSelectable: Bool
    let isDimmed: Bool
    let isLocked: Bool
    let title: String
    let choose: () -> Void
    @ViewBuilder var icon: () -> Icon
    @ViewBuilder var badges: () -> Badges
    @ViewBuilder var detail: () -> Detail
    @ViewBuilder var status: () -> Status

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: choose) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Palette.selection : Palette.tertiaryText)
            }
            .buttonStyle(.plain)
            .disabled(!isSelectable)
            .accessibilityLabel(isSelected ? "\(title), chosen" : "Choose \(title)")

            icon()
                .frame(width: 28, height: 28)
                .opacity(isDimmed ? 0.5 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(Palette.warning)
                            .padding(3)
                            .background(Circle().fill(Palette.card))
                            .offset(x: 5, y: 5)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                        .fixedSize()
                    badges()
                }
                detail()
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .opacity(isDimmed ? 0.5 : 1)

            Spacer(minLength: 12)

            status()
                .controlSize(.small)
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
        .onTapGesture { if isSelectable { choose() } }
    }
}
