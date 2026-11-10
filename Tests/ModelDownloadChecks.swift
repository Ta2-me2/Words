import Foundation

/// The download of a model, against a fake Hugging Face that can cut the
/// connection, hold it, ignore `Range` and answer with errors: what arrives
/// is on disk as it arrives, and the next run asks for the rest.

/// What the fake server holds and how it behaves; set by a check, read by the
/// protocol on its own thread.
nonisolated final class FakeHubState: @unchecked Sendable {
    private let lock = NSLock()
    private var _files: [String: Data] = [:]
    private var _tree: [[String: Any]] = []
    private var _ignoreRange = false
    private var _dropAfter: [String: Int] = [:]
    private var _holdAfter: [String: Int] = [:]
    private var _failWith: [String: Int] = [:]
    private var _requests: [(path: String, range: String?)] = []

    func reset() {
        lock.lock(); defer { lock.unlock() }
        _files = [:]; _tree = []; _ignoreRange = false
        _dropAfter = [:]; _holdAfter = [:]; _failWith = [:]; _requests = []
    }

    func add(_ path: String, _ data: Data, oid: String, lfs: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        _files[path] = data
        var entry: [String: Any] = ["type": "file", "path": path, "size": data.count, "oid": oid]
        if let lfs { entry["lfs"] = ["oid": lfs, "size": data.count, "pointerSize": 130] }
        _tree.append(entry)
    }

    /// A file in the listing that nobody wants, like a README.
    func addDirectory(_ path: String) {
        lock.lock(); defer { lock.unlock() }
        _tree.append(["type": "directory", "path": path, "oid": "d"])
    }

    func treeJSON() -> Data {
        lock.lock(); defer { lock.unlock() }
        return (try? JSONSerialization.data(withJSONObject: _tree)) ?? Data()
    }

    func file(_ path: String) -> Data? { lock.lock(); defer { lock.unlock() }; return _files[path] }

    var ignoreRange: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _ignoreRange }
        set { lock.lock(); defer { lock.unlock() }; _ignoreRange = newValue }
    }

    func dropAfter(_ path: String, _ bytes: Int?) {
        lock.lock(); defer { lock.unlock() }
        _dropAfter[path] = bytes
    }

    func holdAfter(_ path: String, _ bytes: Int?) {
        lock.lock(); defer { lock.unlock() }
        _holdAfter[path] = bytes
    }

    func failWith(_ path: String, _ status: Int?) {
        lock.lock(); defer { lock.unlock() }
        _failWith[path] = status
    }

    func drop(_ path: String) -> Int? { lock.lock(); defer { lock.unlock() }; return _dropAfter[path] }
    func hold(_ path: String) -> Int? { lock.lock(); defer { lock.unlock() }; return _holdAfter[path] }
    func fail(_ path: String) -> Int? { lock.lock(); defer { lock.unlock() }; return _failWith[path] }

    func note(_ path: String, range: String?) {
        lock.lock(); defer { lock.unlock() }
        _requests.append((path, range))
    }

    func ranges(of path: String) -> [String?] {
        lock.lock(); defer { lock.unlock() }
        return _requests.filter { $0.path == path }.map(\.range)
    }

    var fileRequests: Int { lock.lock(); defer { lock.unlock() }; return _requests.count }
}

nonisolated let fakeHub = FakeHubState()

nonisolated final class FakeHub: URLProtocol, @unchecked Sendable {
    private let stoppedLock = NSLock()
    private var stopped = false

    private var isStopped: Bool {
        stoppedLock.lock(); defer { stoppedLock.unlock() }
        return stopped
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        DispatchQueue.global().async { self.serve() }
    }

    override func stopLoading() {
        stoppedLock.lock(); stopped = true; stoppedLock.unlock()
    }

    private func send(_ status: Int, headers: [String: String] = [:]) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    }

    private func serve() {
        guard let url = request.url else { return }
        let path = url.path
        if path.contains("/api/models/") {
            send(200)
            client?.urlProtocol(self, didLoad: fakeHub.treeJSON())
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        guard let marker = path.range(of: "/resolve/"),
              let slash = path[marker.upperBound...].firstIndex(of: "/")
        else { send(404); client?.urlProtocolDidFinishLoading(self); return }
        let name = String(path[path.index(after: slash)...])
        let range = request.value(forHTTPHeaderField: "Range")
        fakeHub.note(name, range: range)

        if let status = fakeHub.fail(name) {
            send(status)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        guard let data = fakeHub.file(name) else {
            send(404); client?.urlProtocolDidFinishLoading(self); return
        }

        var start = 0
        if let range, !fakeHub.ignoreRange,
           let digits = range.split(separator: "=").last?.split(separator: "-").first,
           let offset = Int(digits) {
            start = offset
        }
        if start > data.count {
            send(416)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        var headers = ["Content-Length": String(data.count - start)]
        if start > 0 { headers["Content-Range"] = "bytes \(start)-\(data.count - 1)/\(data.count)" }
        send(start > 0 ? 206 : 200, headers: headers)

        let body = data.subdata(in: start..<data.count)
        let dropAt = fakeHub.drop(name)
        let holdAt = fakeHub.hold(name)
        var sent = 0
        while sent < body.count {
            if isStopped { return }
            if let dropAt, sent >= dropAt {
                // Let what was sent be taken before the line goes.
                Thread.sleep(forTimeInterval: 0.1)
                client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
                return
            }
            if let holdAt, sent >= holdAt {
                var waited = 0
                while !isStopped, waited < 1000 { Thread.sleep(forTimeInterval: 0.005); waited += 1 }
                return
            }
            var end = min(sent + 1000, body.count)
            if let dropAt, sent < dropAt { end = min(end, dropAt) }
            if let holdAt, sent < holdAt { end = min(end, holdAt) }
            client?.urlProtocol(self, didLoad: body.subdata(in: sent..<end))
            sent = end
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func bytes(_ count: Int, seed: Int = 0) -> Data {
    Data((0..<count).map { UInt8(($0 &* 7 &+ seed) % 251) })
}

private func hubDownloader() -> ModelDownloader {
    ModelDownloader(host: URL(string: "https://hub.test")!, makeConfiguration: {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeHub.self]
        return configuration
    })
}

/// Progress as the downloader reports it, from whatever thread it likes.
private nonisolated final class Progress: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [(Int64, Int64)] = []
    func add(_ done: Int64, _ total: Int64) { lock.lock(); values.append((done, total)); lock.unlock() }
    var all: [(Int64, Int64)] { lock.lock(); defer { lock.unlock() }; return values }
}

private func stockHub() {
    fakeHub.reset()
    fakeHub.add("config.json", bytes(5_000, seed: 1), oid: "oid-config")
    fakeHub.add("tokenizer.json", bytes(20_000, seed: 2), oid: "oid-tokenizer")
    fakeHub.add("model.safetensors", bytes(300_000, seed: 3), oid: "pointer", lfs: "sha-model")
    fakeHub.add("README.md", bytes(100), oid: "oid-readme")
    fakeHub.addDirectory("assets")
}

private func sizeOnDisk(_ url: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)??.intValue) ?? -1
}

func checkModelDownloader() async {
    let model = LocalModel.named("qwen35-2b")!
    let folder = FileManager.default.temporaryDirectory.appending(path: "words-dl-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: folder) }
    let blobs = ModelFolder.repoFolder(model.repository, in: folder).appending(path: "blobs", directoryHint: .isDirectory)
    func incomplete() -> URL { blobs.appending(path: "sha-model.incomplete") }
    func reset() { try? FileManager.default.removeItem(at: folder); stockHub() }

    section("The listing: only what a model is made of")

    reset()
    let listed = try? await hubDownloader().files(of: model)
    check("weights, configuration and tokenizer; no README, no folder",
          listed?.map(\.path) == ["config.json", "tokenizer.json", "model.safetensors"])
    check("a big file is named by its content hash, a small one by its own",
          listed?.map(\.etag) == ["oid-config", "oid-tokenizer", "sha-model"])
    check("with their sizes", listed?.map(\.size) == [5_000, 20_000, 300_000])

    section("A whole download lands where the app looks")

    reset()
    let progress = Progress()
    var failed = false
    do { try await hubDownloader().download(model, into: folder, progress: progress.add) } catch { failed = true }
    check("it finishes", !failed)
    let snapshot = ModelFolder.snapshot(of: model, in: folder)
    check("each file is there, through the snapshot, byte for byte",
          (try? Data(contentsOf: snapshot.appending(path: "model.safetensors"))) == fakeHub.file("model.safetensors")
          && (try? Data(contentsOf: snapshot.appending(path: "config.json"))) == fakeHub.file("config.json")
          && (try? Data(contentsOf: snapshot.appending(path: "tokenizer.json"))) == fakeHub.file("tokenizer.json"))
    check("nothing is left half-written",
          !FileManager.default.fileExists(atPath: incomplete().path))
    check("the app can mark it installed",
          (try? ModelFolder.markInstalled(model, in: folder)) != nil && ModelFolder.isInstalled(model, in: folder))
    let reports = progress.all
    check("progress ends at everything", reports.last?.0 == 325_000 && reports.last?.1 == 325_000)
    check("and never goes back or past the end",
          zip(reports, reports.dropFirst()).allSatisfy { $0.0 <= $1.0 } && reports.allSatisfy { $0.0 <= $0.1 })
    check("what is on disk is the sum of the files", ModelFolder.bytes(ofRepository: model.repository, in: folder) == 325_000)

    section("Nothing is fetched twice")

    let before = fakeHub.fileRequests
    let again = Progress()
    do { try await hubDownloader().download(model, into: folder, progress: again.add) } catch { failed = true }
    check("a second run asks for no file", fakeHub.fileRequests == before && !failed)
    check("and says it is all there at once", again.all.first?.0 == 325_000)

    section("An interrupted download keeps what arrived and goes on from it")

    reset()
    fakeHub.dropAfter("model.safetensors", 100_000)
    var dropped = false
    do { try await hubDownloader().download(model, into: folder, progress: { _, _ in }) } catch { dropped = true }
    check("the connection is cut: the download fails", dropped)
    check("exactly what arrived is on disk", sizeOnDisk(incomplete()) == 100_000)
    check("and it is counted as downloaded", ModelFolder.bytes(ofRepository: model.repository, in: folder) == 5_000 + 20_000 + 100_000)
    check("it is not installed", !ModelFolder.isInstalled(model, in: folder))

    fakeHub.dropAfter("model.safetensors", nil)
    let resumed = Progress()
    do { try await hubDownloader().download(model, into: folder, progress: resumed.add) } catch { failed = true }
    check("the next run asks only for the rest", fakeHub.ranges(of: "model.safetensors").last == "bytes=100000-")
    check("it starts from what was there, not from nothing", resumed.all.first?.0 == 125_000)
    check("the file is whole, byte for byte",
          (try? Data(contentsOf: snapshot.appending(path: "model.safetensors"))) == fakeHub.file("model.safetensors"))
    check("and nothing is left half-written", !FileManager.default.fileExists(atPath: incomplete().path))
    check("it can be marked installed",
          (try? ModelFolder.markInstalled(model, in: folder)) != nil && ModelFolder.isInstalled(model, in: folder))

    section("Stopping keeps what had arrived")

    reset()
    fakeHub.holdAfter("model.safetensors", 120_000)
    let running = Task { try await hubDownloader().download(model, into: folder, progress: { _, _ in }) }
    var waited = 0
    while sizeOnDisk(incomplete()) < 120_000, waited < 1000 {
        try? await Task.sleep(for: .milliseconds(10))
        waited += 1
    }
    check("the bytes are on disk while it is still going", sizeOnDisk(incomplete()) == 120_000)
    running.cancel()
    var stoppedProperly = false
    do { try await running.value } catch { stoppedProperly = error is CancellationError }
    check("a stopped download ends as stopped", stoppedProperly)
    check("and what had arrived is still there", sizeOnDisk(incomplete()) == 120_000)
    fakeHub.holdAfter("model.safetensors", nil)
    do { try await hubDownloader().download(model, into: folder, progress: { _, _ in }) } catch { failed = true }
    check("going on after a stop completes the file",
          (try? Data(contentsOf: snapshot.appending(path: "model.safetensors"))) == fakeHub.file("model.safetensors")
          && fakeHub.ranges(of: "model.safetensors").last == "bytes=120000-")

    section("A server that ignores Range")

    reset()
    fakeHub.dropAfter("model.safetensors", 100_000)
    do { try await hubDownloader().download(model, into: folder, progress: { _, _ in }) } catch { }
    fakeHub.dropAfter("model.safetensors", nil)
    fakeHub.ignoreRange = true
    let whole = Progress()
    do { try await hubDownloader().download(model, into: folder, progress: whole.add) } catch { failed = true }
    check("the file is whole and right, not the old part with a whole one after it",
          (try? Data(contentsOf: snapshot.appending(path: "model.safetensors"))) == fakeHub.file("model.safetensors"))
    check("progress never passes the end", whole.all.allSatisfy { $0.0 <= $0.1 } && whole.all.last?.0 == 325_000)

    section("Errors are told apart")

    reset()
    fakeHub.failWith("model.safetensors", 404)
    var notFound: ModelDownloadError?
    do { try await hubDownloader().download(model, into: folder, progress: { _, _ in }) } catch { notFound = error as? ModelDownloadError }
    check("a missing file is an answer from the server, not a half model", notFound == .badResponse(404))
    check("and nothing of it is marked installed", (try? ModelFolder.markInstalled(model, in: folder)) == nil)

    reset()
    fakeHub.failWith("model.safetensors", nil)
    // The part on disk is longer than the file: it is not this file's.
    try? FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: incomplete().path, contents: bytes(400_000, seed: 9))
    do { try await hubDownloader().download(model, into: folder, progress: { _, _ in }) } catch { failed = true }
    check("a leftover longer than the file is thrown away and the file fetched afresh",
          (try? Data(contentsOf: snapshot.appending(path: "model.safetensors"))) == fakeHub.file("model.safetensors"))
}
