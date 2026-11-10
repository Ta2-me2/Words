import Foundation
import Observation

/// What installing needs from outside the app, so that carrying on a download
/// is checked without a network (the real one is `ModelTransport.live`).
struct ModelTransport {
    /// Fetches the model into the folder, carrying on from what is there.
    var download: @MainActor (LocalModel, URL, @escaping @MainActor @Sendable (Progress) -> Void) async throws -> Void
    /// Lets go of the models in memory.
    var unload: @MainActor () async -> Void
    /// Memory and free space, for saying what can be installed.
    var facts: @MainActor (URL) -> MacFacts
}

/// Installing and removing the models that can answer about a card.
///
/// Lives as long as the app rather than as long as the Settings window: a
/// three-gigabyte download is not something closing a window should throw away.
@Observable
final class CompanionInstaller {

    enum State: Equatable {
        case notInstalled
        /// Some of it is on disk; installing again carries on from there.
        case partial(bytes: Int64)
        /// How far along, and how many bytes of how many.
        case downloading(fraction: Double, received: Int64, total: Int64)
        case installed(bytes: Int64)
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    /// Gemma 3 from 1.x, if it is still on the disk: how much it takes.
    private(set) var legacyBytes: Int64?
    private(set) var facts: MacFacts
    let folder: URL

    @ObservationIgnored private let transport: ModelTransport
    @ObservationIgnored private var downloads: [String: Task<Void, Never>] = [:]

    init(folder: URL, transport: ModelTransport) {
        self.folder = folder
        self.transport = transport
        self.facts = transport.facts(folder)
        refresh()
    }

    func state(of model: LocalModel) -> State {
        states[model.id] ?? .notInstalled
    }

    func isInstalled(_ model: LocalModel) -> Bool {
        if case .installed = state(of: model) { return true }
        return false
    }

    /// The model that suits this Mac's memory.
    var recommended: LocalModel? {
        ModelAdvice.recommended(memoryBytes: facts.memoryBytes)
    }

    func offer(for model: LocalModel) -> ModelOffer {
        var downloaded: Int64 = 0
        if case .partial(let bytes) = state(of: model) { downloaded = bytes }
        return ModelAdvice.offer(for: model, facts: facts, downloadedBytes: downloaded, installed: isInstalled(model))
    }

    /// Reads what is on disk again, leaving a download in progress alone.
    func refresh() {
        facts = transport.facts(folder)
        for model in LocalModel.all where downloads[model.id] == nil {
            switch ModelFolder.status(of: model, in: folder) {
            case .absent: states[model.id] = .notInstalled
            case .partial(let bytes): states[model.id] = .partial(bytes: bytes)
            case .installed(let bytes): states[model.id] = .installed(bytes: bytes)
            }
        }
        legacyBytes = ModelFolder.legacyBytes(in: folder)
    }

    /// - Parameter whenInstalled: run once the whole model is on disk, and not
    ///   when the download was stopped or failed. It is how installing a model
    ///   also chooses it: nobody downloads three gigabytes in order not to use
    ///   them.
    func install(_ model: LocalModel, whenInstalled: (@MainActor () -> Void)? = nil) {
        guard downloads[model.id] == nil else { return }
        let already = ModelFolder.bytes(ofRepository: model.repository, in: folder)
        states[model.id] = .downloading(
            fraction: min(1, Double(already) / Double(model.downloadBytes)),
            received: already,
            total: model.downloadBytes
        )
        let folder = folder

        downloads[model.id] = Task { [weak self, transport] in
            do {
                try await transport.download(model, folder) { progress in
                    self?.report(progress, for: model)
                }
                try Task.checkCancellation()
                try ModelFolder.markInstalled(model, in: folder)
                self?.finish(model, failure: nil, whenInstalled: whenInstalled)
            } catch is CancellationError {
                self?.finish(model, failure: nil)
            } catch ModelFolderError.incomplete {
                self?.finish(model, failure: "The download ended before the whole model arrived. Try again to continue it.")
            } catch {
                self?.finish(model, failure: Task.isCancelled ? nil : error.localizedDescription)
            }
        }
    }

    /// Stops a download. What had arrived stays on disk, so installing again
    /// carries on from there.
    func cancel(_ model: LocalModel) {
        downloads[model.id]?.cancel()
    }

    func remove(_ model: LocalModel) async {
        await removeFolder(of: model.repository, id: model.id)
    }

    /// Deletes Gemma 3 from 1.x.
    func removeLegacy() async {
        await removeFolder(of: LocalModel.legacyRepository, id: LocalModel.legacyID)
    }

    private func removeFolder(of repository: String, id: String) async {
        await transport.unload()
        do {
            try ModelFolder.remove(repository: repository, in: folder)
            refresh()
        } catch {
            states[id] = .failed(error.localizedDescription)
        }
    }

    private func report(_ progress: Progress, for model: LocalModel) {
        guard downloads[model.id] != nil else { return }
        let fraction = min(max(progress.fractionCompleted, 0), 1)
        // The progress counts bytes when the server says how many there are,
        // and files when it does not; the model's own size is the fallback.
        let total = progress.totalUnitCount > 1_000_000 ? progress.totalUnitCount : model.downloadBytes
        states[model.id] = .downloading(fraction: fraction, received: Int64(Double(total) * fraction), total: total)
    }

    private func finish(
        _ model: LocalModel,
        failure: String?,
        whenInstalled: (@MainActor () -> Void)? = nil
    ) {
        downloads[model.id] = nil
        refresh()
        if let failure {
            states[model.id] = .failed(failure)
        } else if isInstalled(model) {
            whenInstalled?()
        }
    }
}
