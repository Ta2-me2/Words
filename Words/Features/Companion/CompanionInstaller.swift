import Foundation
import Observation

/// What installing needs from outside the app, so that carrying on a download
/// is checked without a network (the real one is `ModelTransport.live`).
struct ModelTransport {
    /// Fetches the model into the folder, carrying on from what is there. The
    /// progress is bytes received (what was already there counts), and of how
    /// many in all.
    var download: @MainActor (LocalModel, URL, @escaping @MainActor @Sendable (Int64, Int64) -> Void) async throws -> Void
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
    /// A download in progress, and which run it is: a run that was stopped
    /// may still be ending when the next one starts, and must not touch it.
    @ObservationIgnored private var downloads: [String: (run: UUID, task: Task<Void, Never>)] = [:]
    /// Stopped runs that have not ended yet. The next run waits for them, so
    /// two never write the same file.
    @ObservationIgnored private var stopping: [String: Task<Void, Never>] = [:]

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
        let run = UUID()
        let previous = stopping[model.id]

        let task = Task { [weak self, transport] in
            await previous?.value
            do {
                try await transport.download(model, folder) { received, total in
                    self?.report(received: received, total: total, for: model, run: run)
                }
                try Task.checkCancellation()
                try ModelFolder.markInstalled(model, in: folder)
                self?.finish(model, run: run, failure: nil, whenInstalled: whenInstalled)
            } catch is CancellationError {
                self?.finish(model, run: run, failure: nil)
            } catch ModelFolderError.incomplete {
                self?.finish(model, run: run, failure: String(localized: "The download ended before the whole model arrived. Try again to continue it."))
            } catch {
                self?.finish(model, run: run, failure: Task.isCancelled ? nil : error.localizedDescription)
            }
        }
        downloads[model.id] = (run, task)
    }

    /// Stops a download. What had arrived stays on disk, so installing again
    /// carries on from there. The screen says so at once; the run itself may
    /// take a moment to end.
    func cancel(_ model: LocalModel) {
        guard let current = downloads[model.id] else { return }
        downloads[model.id] = nil
        current.task.cancel()
        stopping[model.id] = current.task
        refresh()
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

    private func report(received: Int64, total: Int64, for model: LocalModel, run: UUID) {
        guard downloads[model.id]?.run == run, total > 0 else { return }
        states[model.id] = .downloading(
            fraction: min(max(Double(received) / Double(total), 0), 1),
            received: received,
            total: total
        )
    }

    private func finish(
        _ model: LocalModel,
        run: UUID,
        failure: String?,
        whenInstalled: (@MainActor () -> Void)? = nil
    ) {
        guard downloads[model.id]?.run == run else {
            // A run that was stopped, ending late: nothing of it is the
            // current state, except what is on disk now.
            if downloads[model.id] == nil {
                stopping[model.id] = nil
                refresh()
            }
            return
        }
        downloads[model.id] = nil
        refresh()
        if let failure {
            states[model.id] = .failed(failure)
        } else if isInstalled(model) {
            whenInstalled?()
        }
    }
}
