import Foundation

/// The catalogue of on-device models, which one suits a Mac, what counts as
/// installed, and carrying on an interrupted download — all without MLX or a
/// network (DECISIONS пп. 105–109).

private func gib(_ count: Int) -> UInt64 { UInt64(count) << 30 }

private func facts(_ ram: Int, free: Int64 = 100_000_000_000) -> MacFacts {
    MacFacts(memoryBytes: gib(ram), freeDiskBytes: free)
}

private func model(_ id: String) -> LocalModel { LocalModel.named(id)! }

private func temporaryFolder() -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "words-models-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A model's files on disk: `blobs/<blob>` of `blobBytes`, and the named
/// files in the snapshot of its pinned revision.
private func makeFiles(_ model: LocalModel, in folder: URL, snapshot names: [String], blob: String = "blob", blobBytes: Int = 1000) {
    let manager = FileManager.default
    let repo = ModelFolder.repoFolder(model.repository, in: folder)
    let blobs = repo.appending(path: "blobs", directoryHint: .isDirectory)
    try? manager.createDirectory(at: blobs, withIntermediateDirectories: true)
    manager.createFile(atPath: blobs.appending(path: blob).path, contents: Data(count: blobBytes))
    let snapshot = ModelFolder.snapshot(of: model, in: folder)
    try? manager.createDirectory(at: snapshot, withIntermediateDirectories: true)
    for name in names {
        manager.createFile(atPath: snapshot.appending(path: name).path, contents: Data("x".utf8))
    }
}

func checkModelCatalog() {
    section("Every model in the catalogue has its own abilities")

    let ids = LocalModel.all.map(\.id)
    check("four models, in the order of the spec", ids == ["qwen35-2b", "gemma4-e4b", "qwen35-4b", "qwen35-9b"])
    check("ids are unique", Set(ids).count == ids.count)
    check("the 2B and Gemma see pictures and do not act",
          model("qwen35-2b").capabilities == [.seesPictures] && model("gemma4-e4b").capabilities == [.seesPictures])
    check("the 4B and 9B see pictures and act",
          model("qwen35-4b").capabilities == [.seesPictures, .toolCalling]
          && model("qwen35-9b").capabilities == [.seesPictures, .toolCalling])
    check("each is pinned to a full commit",
          LocalModel.all.allSatisfy { $0.revision.count == 40 && $0.revision.allSatisfy(\.isHexDigit) })
    check("each has a licence and stop tokens",
          LocalModel.all.allSatisfy { $0.licenseName == "Apache-2.0" && !$0.stopTokens.isEmpty })
    check("Qwen ends on its token, Gemma on its own",
          model("qwen35-4b").stopTokens == ["<|im_end|>"] && model("gemma4-e4b").stopTokens == ["<turn|>"])
    check("a Mac that cannot run them gets no abilities",
          LocalModel.all.allSatisfy { $0.engineCapabilities(canRun: false).isEmpty })
    check("a Mac that can gets the catalogue's",
          model("qwen35-9b").engineCapabilities(canRun: true) == [.seesPictures, .toolCalling])
    check("the smallest Mac for each",
          LocalModel.all.map(ModelAdvice.minimumRAM) == [8, 16, 16, 24])

    section("Models are shown by class of power")

    check("three classes, from the lightest",
          LocalModel.Tier.allCases == [.fast, .medium, .heavy])
    check("each model is in one",
          LocalModel.Tier.allCases.flatMap { LocalModel.models(in: $0).map(\.id) } == ids)
    check("the 2B is fast, Gemma and the 4B medium, the 9B heavy",
          LocalModel.models(in: .fast).map(\.id) == ["qwen35-2b"]
          && LocalModel.models(in: .medium).map(\.id) == ["gemma4-e4b", "qwen35-4b"]
          && LocalModel.models(in: .heavy).map(\.id) == ["qwen35-9b"])
    check("each class says what it asks of the Mac",
          AIText.tierNote(.fast) == "Small and quick. Needs a Mac with 8 GB of memory."
          && AIText.tierNote(.medium) == "Balanced. Needs a Mac with 16 GB of memory."
          && AIText.tierNote(.heavy) == "The most capable. Needs a Mac with 24 GB of memory.")
    check("the classes have names",
          LocalModel.Tier.allCases.map(AIText.tierTitle) == ["Fast", "Medium", "Heavy"])
    check("each mark says what it means in the app",
          AIText.abilityHelp(.seesPictures).contains("picture") && AIText.abilityHelp(.toolCalling).contains("approval")
          && AIText.abilityHelp(.seesPictures) != AIText.abilityHelp(.toolCalling))

    section("A model the Mac cannot take shows how far short it falls")

    let memory = AIText.shortage(.needsMemory(gigabytes: 24, has: 16))
    check("memory: what the Mac has, what is needed, two thirds of the way",
          memory?.have == "This Mac 16 GB" && memory?.need == "Needs 24 GB"
          && abs((memory?.fraction ?? 0) - 16.0 / 24.0) < 0.0001)
    let space = AIText.shortage(.needsDisk(bytes: 7_177_100_288, free: 4_100_000_000))
    check("space: free against needed",
          space?.have == "Free 4.1 GB" && space?.need == "Needs 7.2 GB"
          && abs((space?.fraction ?? 0) - 4_100_000_000.0 / 7_177_100_288.0) < 0.0001)
    check("nothing free is an empty gauge", AIText.shortage(.needsDisk(bytes: 5_000_000_000, free: 0))?.fraction == 0)
    check("a model that can be taken has no shortage",
          AIText.shortage(.recommended) == nil && AIText.shortage(.available) == nil && AIText.shortage(.installed) == nil)

    section("Gemma 3 from 1.x is known, and no longer a choice")

    check("it is not in the catalogue", LocalModel.named("gemma-3-4b") == nil)
    check("it still has a name", LocalModel.displayName(for: "gemma-3-4b") == "Gemma 3 4B")
    check("catalogue models are named, strangers by their id",
          LocalModel.displayName(for: "qwen35-4b") == "Qwen3.5-4B" && LocalModel.displayName(for: "zzz") == "zzz")
    check("choosing it gives “retired”, even with the folder in place",
          LocalModel.readiness(for: "gemma-3-4b", canRun: true, isInstalled: { _ in true }) == .retired("Gemma 3 4B"))
    check("a catalogue model not on disk is not installed",
          LocalModel.readiness(for: "qwen35-2b", canRun: true, isInstalled: { _ in false }) == .notInstalled("Qwen3.5-2B"))
    check("on disk it is ready",
          LocalModel.readiness(for: "qwen35-2b", canRun: true, isInstalled: { _ in true }) == .ready)
    check("on a Mac that cannot run it, unsupported",
          LocalModel.readiness(for: "qwen35-2b", canRun: false, isInstalled: { _ in true }) == .unsupported)
    check("an id nobody knows is not installed",
          LocalModel.readiness(for: "zzz", canRun: true, isInstalled: { _ in true }) == .notInstalled("zzz"))
    check("the words for it",
          AIText.problem(.retired("Gemma 3 4B")) == "Gemma 3 4B is no longer supported. Choose a new model in Settings, or Apple Intelligence.")
}

@MainActor
func checkModelAdviceAndHub() async {
    section("Which model suits this Mac")

    check("sixteen gibibytes are sixteen", ModelAdvice.gigabytes(ofMemory: gib(16)) == 16)
    func pick(_ ram: Int) -> String? { ModelAdvice.recommended(memoryBytes: gib(ram))?.id }
    check("4 GB: nothing fits", pick(4) == nil)
    check("8, 12 and 15 GB: the 2B", pick(8) == "qwen35-2b" && pick(12) == "qwen35-2b" && pick(15) == "qwen35-2b")
    check("16, 18 and 23 GB: the 4B", pick(16) == "qwen35-4b" && pick(18) == "qwen35-4b" && pick(23) == "qwen35-4b")
    check("24, 32 and 64 GB: the 9B", pick(24) == "qwen35-9b" && pick(32) == "qwen35-9b" && pick(64) == "qwen35-9b")
    check("Gemma 4 is never the recommendation",
          [4, 8, 12, 15, 16, 18, 23, 24, 32, 64].allSatisfy { pick($0) != "gemma4-e4b" })

    func offer(_ id: String, ram: Int, free: Int64 = 100_000_000_000, downloaded: Int64 = 0, installed: Bool = false) -> ModelOffer {
        ModelAdvice.offer(for: model(id), facts: facts(ram, free: free), downloadedBytes: downloaded, installed: installed)
    }
    check("the 9B on 16 GB: needs 24", offer("qwen35-9b", ram: 16) == .needsMemory(gigabytes: 24, has: 16))
    check("the 9B on 24 GB: recommended", offer("qwen35-9b", ram: 24) == .recommended)
    check("Gemma on 16 GB: available, not recommended", offer("gemma4-e4b", ram: 16) == .available)
    check("Gemma on 8 GB: needs 16", offer("gemma4-e4b", ram: 8) == .needsMemory(gigabytes: 16, has: 8))
    check("the 4B on 16 GB: recommended", offer("qwen35-4b", ram: 16) == .recommended)

    section("Free space decides whether it can be downloaded")

    let needed: Int64 = 1_749_102_592 + 2_000_000_000
    check("exactly the size and the margin is enough", offer("qwen35-2b", ram: 8, free: needed) == .recommended)
    check("a byte less is not",
          offer("qwen35-2b", ram: 8, free: needed - 1) == .needsDisk(bytes: 3_749_102_592, free: 3_749_102_591))
    check("a partial download needs only what is still to come",
          ModelAdvice.requiredDisk(for: model("qwen35-2b"), alreadyDownloaded: 1_000_000_000) == 2_749_102_592)
    check("and never less than the margin",
          ModelAdvice.requiredDisk(for: model("qwen35-2b"), alreadyDownloaded: 9_000_000_000) == ModelAdvice.diskMargin)
    check("the partial one fits where the whole would not",
          offer("qwen35-2b", ram: 8, free: 2_800_000_000, downloaded: 1_000_000_000) == .recommended
          && offer("qwen35-2b", ram: 8, free: 2_800_000_000) != .recommended)
    check("memory is said before space", offer("qwen35-9b", ram: 16, free: 0) == .needsMemory(gigabytes: 24, has: 16))
    check("an installed model is always there", offer("qwen35-9b", ram: 8, free: 0, installed: true) == .installed)

    section("Why a model is not offered, in words")

    check("not enough memory",
          AIText.offerProblem(.needsMemory(gigabytes: 24, has: 16)) == "Needs a Mac with 24 GB of memory or more. This one has 16 GB.")
    let disk = AIText.offerProblem(.needsDisk(bytes: 7_977_100_288, free: 3_000_000_000)) ?? ""
    check("not enough space", disk.contains("8.0 GB") && disk.contains("3.0 GB"))
    check("the others have nothing to say",
          AIText.offerProblem(.recommended) == nil && AIText.offerProblem(.available) == nil && AIText.offerProblem(.installed) == nil)

    section("A choice left over from 1.x does not move on its own")

    let other = FakeAIEngine("qwen35-2b", name: "Qwen3.5-2B")
    let old = FakeAIEngine("gemma-3-4b", name: "Gemma 3 4B")
    old.readiness = .retired("Gemma 3 4B")
    let hub = AIHub(choice: .local("gemma-3-4b"), make: { $0 == .local("gemma-3-4b") ? old : other }, remember: { _ in })
    check("the engine is the old one, said to be retired",
          hub.choice == .local("gemma-3-4b") && hub.engine.readiness == .retired("Gemma 3 4B") && other.sessions.isEmpty)
}

func checkModelFolder() {
    section("Only a finished download is installed")

    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let m = model("qwen35-2b")

    check("nothing there: absent", ModelFolder.status(of: m, in: folder) == .absent
          && ModelFolder.installedSnapshot(of: m, in: folder) == nil && ModelFolder.legacyBytes(in: folder) == nil)
    check("the repository folder is named the way the cache names it",
          ModelFolder.repoFolder(m.repository, in: folder).lastPathComponent == "models--mlx-community--Qwen3.5-2B-4bit")

    makeFiles(m, in: folder, snapshot: [], blob: "etag.incomplete")
    if case .partial = ModelFolder.status(of: m, in: folder) {
        check("a half-written file: partial", !ModelFolder.isInstalled(m, in: folder))
    } else {
        check("a half-written file: partial", false)
    }

    makeFiles(m, in: folder, snapshot: ["config.json", "model-00001-of-00002.safetensors"])
    var halfway = false
    if case .partial(let bytes) = ModelFolder.status(of: m, in: folder) { halfway = bytes > 0 }
    check("configuration and one weights file but no marker: still partial, not installed",
          halfway && !ModelFolder.isInstalled(m, in: folder))

    try? ModelFolder.markInstalled(m, in: folder)
    check("marked: installed", ModelFolder.isInstalled(m, in: folder)
          && ModelFolder.installedSnapshot(of: m, in: folder) == ModelFolder.snapshot(of: m, in: folder))
    var size: Int64 = 0
    if case .installed(let bytes) = ModelFolder.status(of: m, in: folder) { size = bytes }
    check("and its size is known", size > 0)

    let marker = ModelFolder.repoFolder(m.repository, in: folder).appending(path: ModelFolder.markerName)
    check("the marker holds the revision", (try? String(contentsOf: marker, encoding: .utf8)) == m.revision)

    try? Data("somebody-else".utf8).write(to: marker)
    check("a marker for another revision does not count", !ModelFolder.isInstalled(m, in: folder))
    try? Data(m.revision.utf8).write(to: marker)
    try? FileManager.default.removeItem(at: ModelFolder.snapshot(of: m, in: folder).appending(path: "config.json"))
    check("a marker without the configuration does not count", !ModelFolder.isInstalled(m, in: folder))

    let bare = model("qwen35-4b")
    makeFiles(bare, in: folder, snapshot: ["config.json"])
    var refused = false
    do { try ModelFolder.markInstalled(bare, in: folder) } catch { refused = (error as? ModelFolderError) == .incomplete }
    check("nothing is marked while weights are missing", refused && !ModelFolder.isInstalled(bare, in: folder))

    section("Gemma 3 from 1.x is found, and can be removed")

    let legacy = ModelFolder.repoFolder(LocalModel.legacyRepository, in: folder).appending(path: "blobs", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: legacy.appending(path: "x").path, contents: Data(count: 1000))
    check("its size is known", (ModelFolder.legacyBytes(in: folder) ?? 0) > 0)
    try? ModelFolder.remove(repository: LocalModel.legacyRepository, in: folder)
    check("and after removing it is gone", ModelFolder.legacyBytes(in: folder) == nil)

    section("The models live in the library's own folder")

    check("Models inside the data folder, which WORDS_DATA_FOLDER moves",
          LibraryLocation.modelsURL == LibraryLocation.folder.appending(path: "Models", directoryHint: .isDirectory))
    check("free space is read for a folder that is not there yet",
          ModelFolder.freeBytes(at: folder.appending(path: "not/yet", directoryHint: .isDirectory)) > 0)
}

/// Stands in for the network: what each call to `download` does is scripted.
@MainActor
private final class FakeTransport {
    var steps: [(LocalModel, URL) async throws -> Void] = []
    private(set) var downloads = 0
    private(set) var unloads = 0

    var transport: ModelTransport {
        ModelTransport(
            download: { [self] model, folder, _ in
                let step = steps[min(downloads, steps.count - 1)]
                downloads += 1
                try await step(model, folder)
            },
            unload: { [self] in unloads += 1 },
            facts: { _ in MacFacts(memoryBytes: gib(16), freeDiskBytes: 100_000_000_000) }
        )
    }
}

@MainActor
func checkModelInstaller() async {
    section("An interrupted download carries on, and only then counts")

    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let m = model("qwen35-2b")
    let fake = FakeTransport()
    var sawBlobAgain = false
    fake.steps = [
        { model, folder in
            makeFiles(model, in: folder, snapshot: ["config.json"], blob: "first")
            throw CancellationError()
        },
        { model, folder in
            let blob = ModelFolder.repoFolder(model.repository, in: folder).appending(path: "blobs/first")
            sawBlobAgain = FileManager.default.fileExists(atPath: blob.path)
            makeFiles(model, in: folder, snapshot: ["config.json", "model.safetensors"], blob: "second")
        },
    ]
    let installer = CompanionInstaller(folder: folder, transport: fake.transport)
    check("at the start nothing is installed", installer.state(of: m) == .notInstalled && !installer.isInstalled(m))

    var chosen = 0
    installer.install(m) { chosen += 1 }
    await waitUntil { fake.downloads == 1 && installer.state(of: m) != .notInstalled && !isDownloading(installer.state(of: m)) }
    var partial = false
    if case .partial(let bytes) = installer.state(of: m) { partial = bytes > 0 }
    check("stopped halfway: partial, not installed, nothing chosen",
          partial && !installer.isInstalled(m) && chosen == 0 && !ModelFolder.isInstalled(m, in: folder))

    installer.install(m) { chosen += 1 }
    await waitUntil { installer.isInstalled(m) }
    check("installed again: it went on from what was there", sawBlobAgain && fake.downloads == 2)
    check("now installed, marked, and chosen once",
          installer.isInstalled(m) && ModelFolder.isInstalled(m, in: folder) && chosen == 1)

    section("A stopped run, ending late, does not take the next one's Stop away")

    let racing = model("qwen35-9b")
    final class Gate: @unchecked Sendable { var open = false }
    let gateA = Gate()
    let gateB = Gate()
    var log: [String] = []
    // The fake takes its steps by the number of the call, and two were made.
    let calls = fake.downloads
    fake.steps = Array(repeating: { _, _ in }, count: calls) + [
        { _, _ in
            log.append("A starts")
            // Does not notice that it was stopped, until it is let go.
            while !gateA.open { await Task.yield() }
            log.append("A ends")
        },
        { _, _ in
            log.append("B starts")
            while !gateB.open { await Task.yield() }
            log.append("B ends")
        },
        { model, folder in makeFiles(model, in: folder, snapshot: ["config.json", "model.safetensors"]) },
    ]
    let downloadsBefore = calls
    installer.install(racing)
    await waitUntil { fake.downloads == downloadsBefore + 1 }
    check("a download is going", isDownloading(installer.state(of: racing)))
    installer.cancel(racing)
    check("Stop is answered at once, though the run has not ended", !isDownloading(installer.state(of: racing)))
    installer.install(racing)
    check("starting again shows a download", isDownloading(installer.state(of: racing)))
    await Task.yield()
    check("the new run waits for the old one: no two write the same file", fake.downloads == downloadsBefore + 1)
    gateA.open = true
    await waitUntil { fake.downloads == downloadsBefore + 2 }
    check("once the old run has ended, the new one starts", log == ["A starts", "A ends", "B starts"])
    check("and it is shown as downloading, the old run's ending having changed nothing",
          isDownloading(installer.state(of: racing)))
    installer.cancel(racing)
    check("so Stop works on it too", !isDownloading(installer.state(of: racing)))
    gateB.open = true
    await waitUntil { log.last == "B ends" }
    await Task.yield()
    check("and its late ending leaves it stopped, not installed",
          !isDownloading(installer.state(of: racing)) && !installer.isInstalled(racing))
    installer.install(racing)
    await waitUntil { installer.isInstalled(racing) }
    check("then it can still be installed", installer.isInstalled(racing))
    await installer.remove(racing)

    section("A download that ends without the weights is not an install")

    let other = model("qwen35-4b")
    fake.steps = [{ model, folder in makeFiles(model, in: folder, snapshot: ["config.json"]) }]
    installer.install(other) { chosen += 1 }
    await waitUntil { if case .failed = installer.state(of: other) { true } else { false } }
    var failed = false
    if case .failed = installer.state(of: other) { failed = true }
    check("it says it failed, and nothing is marked", failed && !ModelFolder.isInstalled(other, in: folder) && chosen == 1)

    section("Removing lets go of memory and of the disk")

    await installer.remove(m)
    check("removed: memory let go, folder gone, not installed",
          fake.unloads == 2 && ModelFolder.status(of: m, in: folder) == .absent && installer.state(of: m) == .notInstalled)

    section("Gemma 3 from 1.x is noticed")

    check("not there at first", installer.legacyBytes == nil)
    let legacy = ModelFolder.repoFolder(LocalModel.legacyRepository, in: folder).appending(path: "blobs", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: legacy.appending(path: "x").path, contents: Data(count: 1000))
    installer.refresh()
    check("found after a look at the disk", (installer.legacyBytes ?? 0) > 0)
    await installer.removeLegacy()
    check("and removed", installer.legacyBytes == nil)

    section("What the installer offers on a 16 GB Mac")

    check("the 9B needs more memory", installer.offer(for: model("qwen35-9b")) == .needsMemory(gigabytes: 24, has: 16))
    check("the 4B is the recommendation", installer.recommended?.id == "qwen35-4b")
}

private func isDownloading(_ state: CompanionInstaller.State) -> Bool {
    if case .downloading = state { return true }
    return false
}
