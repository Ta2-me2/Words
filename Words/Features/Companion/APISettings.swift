import SwiftUI

/// The API row in Settings › AI: an AI reached over the network with the
/// learner's own key. The row is chosen like any other; its form sets the
/// service, the address, the model and the key, and checks that they work.
struct APISettings: View {
    @Environment(AIHub.self) private var ai

    @State private var draft = APIConnection(
        provider: .openAICompatible, address: APIProvider.openAICompatible.defaultAddress, model: "")
    @State private var key = ""
    /// The key as it is stored for this service: what is in the field and
    /// equal to it was not typed here, and is not written down again.
    @State private var storedKey = ""
    @State private var isOpen = false
    @State private var isChecking = false
    @State private var result: Outcome?
    @State private var warning: APIConnection?
    @State private var problem: String?
    @State private var isLoaded = false

    private let store = APIConnectionStore.live
    private let acknowledgement = APIAcknowledgement.live

    private struct Outcome {
        let text: String
        let isProblem: Bool
    }

    private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Complete, and with a key where one is needed.
    private var canChoose: Bool {
        draft.isComplete && (!draft.needsKey || !trimmedKey.isEmpty)
    }

    var body: some View {
        Section {
            CompanionRow(
                isSelected: ai.choice == .api,
                isSelectable: canChoose,
                isDimmed: false,
                isLocked: false,
                title: "API"
            ) {
                choose()
            } icon: {
                Image(systemName: "network")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Palette.primaryText)
                    .padding(3)
            } badges: {
                marks(APIModels.capabilities(of: draft))
            } detail: {
                Text("Your own key: OpenAI, OpenRouter, Groq, DeepSeek, Anthropic, Google Gemini — or Ollama and LM Studio on this Mac.")
            } status: {
                HStack(spacing: 8) {
                    if canChoose {
                        Label("Ready", systemImage: "checkmark.circle")
                            .foregroundStyle(Palette.secondaryText)
                    } else {
                        Text("Set up")
                            .foregroundStyle(Palette.secondaryText)
                    }
                    Button(isOpen ? "Done" : "Edit…") {
                        if isOpen { commit() }
                        isOpen.toggle()
                    }
                }
            }

            if isOpen { form }
        } footer: {
            if let problem {
                StatusLabel(.critical, problem)
            } else if !draft.isOnThisMac {
                Text("Questions go to \(draft.serviceName) under its terms. The key is kept in Keychain.")
                if draft.usesFreeTier { Text(AIText.freeTierNote) }
            } else {
                Text("This server runs on your Mac. Nothing you ask it leaves it.")
            }
        }
        .onAppear(perform: load)
        .onDisappear(perform: commit)
        // Words EX changed a key while this window was open.
        .onChange(of: BridgeHost.shared.keysRevision) { reloadKey() }
        .alert(
            "Send your words to \(warning?.serviceName ?? "")?",
            isPresented: .init(get: { warning != nil }, set: { if !$0 { warning = nil } }),
            presenting: warning
        ) { connection in
            Button("Use \(connection.serviceName)") {
                acknowledgement.acknowledge(connection)
                activate()
            }
            Button("Cancel", role: .cancel) { }
        } message: { connection in
            Text(AIText.cloudWarning(service: connection.serviceName, freeTier: connection.usesFreeTier))
        }
    }

    // MARK: - The form

    @ViewBuilder
    private var form: some View {
        Picker("Service", selection: presetBinding) {
            ForEach(APIPreset.all, id: \.name) { preset in
                Text(preset.name).tag(Optional(preset.name))
            }
            Divider()
            Text("Other (OpenAI-compatible)").tag(String?.none)
        }

        TextField("Address", text: addressBinding)
            .onSubmit(commit)

        if draft.provider == .gemini {
            Picker("Model", selection: geminiBinding) {
                ForEach(GeminiModel.all) { model in
                    Text(model.name).tag(Optional(model.id))
                }
                Divider()
                Text("Other").tag(String?.none)
            }
        }

        if draft.provider != .gemini || geminiBinding.wrappedValue == nil {
            TextField(draft.provider == .gemini ? "Model Name" : "Model", text: modelBinding, prompt: Text(modelHint))
                .onSubmit(commit)
        }

        if draft.needsKey {
            SecureField("Key", text: $key)
                .onSubmit(commit)
        } else {
            LabeledContent("Key") {
                Text("Not needed on this Mac")
                    .foregroundStyle(Palette.secondaryText)
            }
        }

        if draft.provider == .gemini {
            Toggle("Free tier", isOn: freeTierBinding)
                .help("On for a key made in Google AI Studio without billing. Words then keeps to the free tier’s limit of requests a minute.")
        }

        HStack(spacing: 10) {
            Button("Check Connection", action: check)
                .disabled(!draft.isComplete || isChecking || (draft.needsKey && trimmedKey.isEmpty))
            if isChecking { ProgressView().controlSize(.small) }
            Spacer()
            if draft.needsKey {
                Button("Remove Key", role: .destructive, action: removeKey)
                    .disabled(trimmedKey.isEmpty)
            }
        }

        if let result {
            Group {
                if result.isProblem {
                    StatusLabel(.warning, result.text)
                } else {
                    Text(result.text)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func marks(_ capabilities: AICapabilities) -> some View {
        HStack(spacing: 6) {
            if capabilities.contains(.seesPictures) { AbilityMark(symbol: "photo", ability: .seesPictures) }
            if capabilities.contains(.toolCalling) { AbilityMark(symbol: "hand.point.up.left", ability: .toolCalling) }
        }
    }

    private var modelHint: String {
        switch draft.serviceName {
        case "Ollama": "llama3.2" // not UI: a service's name, matched against data
        case "LM Studio": String(localized: "the model loaded in LM Studio") // not UI: the case is a service's name
        default:
            switch draft.provider {
            case .openAICompatible: "gpt-4o"
            case .anthropic: "claude-sonnet-4-5"
            case .gemini: "gemini-2.5-flash"
            }
        }
    }

    // MARK: - Bindings

    /// Changing what the connection is makes an earlier check no longer
    /// about it.
    private func changed() {
        draft.checkedCapabilities = nil
        result = nil
    }

    /// `nil` is a model of another name, typed in its own field.
    private var geminiBinding: Binding<String?> {
        Binding(
            get: { GeminiModel.all.first { $0.id == draft.model }?.id },
            set: {
                draft.model = $0 ?? ""
                changed()
            }
        )
    }

    /// It changes how requests are sent, not what the model can do: an earlier
    /// check still stands.
    private var freeTierBinding: Binding<Bool> {
        Binding(
            get: { draft.usesFreeTier },
            set: {
                draft.isFreeTier = $0
                commit()
            }
        )
    }

    /// Gemini starts on the model Words EX starts on.
    private func offerModel() {
        if draft.provider == .gemini, draft.model.isEmpty { draft.model = GeminiModel.standard }
    }

    private var presetBinding: Binding<String?> {
        Binding(
            get: {
                let address = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
                return APIPreset.all.first { $0.provider == draft.provider && $0.address == address }?.name
            },
            set: { name in
                guard let preset = APIPreset.all.first(where: { $0.name == name }) else {
                    draft.provider = .openAICompatible
                    changed()
                    return
                }
                draft.provider = preset.provider
                draft.address = preset.address
                // The model this service was last used with, here or in Words EX.
                draft.model = store.sync.modelHint(for: draft) ?? ""
                offerModel()
                changed()
                // Another service has its own key; the old one is not carried over.
                readKey()
            }
        )
    }

    private var addressBinding: Binding<String> {
        Binding(
            get: { draft.address },
            set: {
                let account = draft.keyAccount
                draft.address = $0
                changed()
                guard draft.keyAccount != account else { return }
                // Another host has its own key. One read from the Keychain
                // belongs to the old host; one just typed is kept.
                let typed = trimmedKey != storedKey
                let stored = store.key(for: draft) ?? ""
                if !stored.isEmpty || !typed { key = stored }
                storedKey = stored
            }
        )
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { draft.model },
            set: {
                draft.model = $0
                changed()
            }
        )
    }

    // MARK: - Actions

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        if let saved = store.load() {
            draft = saved
            offerModel()
            readKey()
        }
    }

    private func readKey() {
        key = store.key(for: draft) ?? ""
        storedKey = key
    }

    /// What is being typed stays; what was only shown is shown anew.
    private func reloadKey() {
        guard isLoaded, trimmedKey == storedKey else { return }
        readKey()
        result = nil
    }

    /// Writes the connection and the key down, and lets the engine read them
    /// again if the API is the one answering.
    private func commit() {
        guard isLoaded, !draft.host.isEmpty else { return }
        do {
            try store.save(draft, key: trimmedKey == storedKey ? nil : trimmedKey)
            storedKey = trimmedKey
            problem = nil
        } catch {
            problem = String(localized: "The key could not be saved to the Keychain.")
        }
        if ai.choice == .api { ai.refresh() }
    }

    private func check() {
        commit()
        let connection = draft
        let secret = trimmedKey.isEmpty ? nil : trimmedKey
        isChecking = true
        result = nil
        Task {
            let outcome = await APIProbe.run(connection: connection, key: secret, transport: URLSessionTransport())
            isChecking = false
            // Edited while it was running: the answer is about something else.
            guard draft == connection else { return }
            switch outcome {
            case .success(let found):
                draft.checkedCapabilities = found.rawValue
                result = Outcome(text: AIText.connectionWorks(found), isProblem: false)
                commit()
            case .failure(let failure):
                result = Outcome(text: AIText.connectionProblem(failure, service: connection.serviceName), isProblem: true)
            }
        }
    }

    private func removeKey() {
        key = ""
        do {
            try store.removeKey(for: draft)
            storedKey = ""
        } catch {
            problem = String(localized: "The key could not be removed from the Keychain.")
        }
        result = nil
        if ai.choice == .api { ai.refresh() }
    }

    private func choose() {
        commit()
        if acknowledgement.isAcknowledged(draft) {
            activate()
        } else {
            warning = draft
        }
    }

    private func activate() {
        if ai.choice == .api { ai.refresh() } else { ai.select(.api) }
    }
}
