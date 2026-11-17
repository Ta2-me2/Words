import Foundation

/// One file of a model repository, as Hugging Face lists it.
nonisolated struct RemoteFile: Equatable, Sendable {
    let path: String
    let size: Int64
    /// What the file is stored under in `blobs/`: its content hash.
    let etag: String
}

nonisolated enum ModelDownloadError: Error, Equatable, LocalizedError {
    case badListing
    case badResponse(Int)
    case wrongSize(String)

    var errorDescription: String? {
        switch self {
        case .badListing: String(localized: "Hugging Face did not list the model’s files.")
        case .badResponse(let code): String(localized: "Hugging Face answered with an error (\(code)).")
        case .wrongSize(let path): String(localized: "\(path) did not arrive in the size it should have.")
        }
    }
}

/// Fetches a model from Hugging Face into the folder layout `ModelFolder`
/// reads (`blobs/<hash>`, `snapshots/<revision>/<file>` as a link to the blob).
///
/// Written here rather than taken from the Hugging Face package because that
/// one keeps what is arriving in a temporary file and moves it into place only
/// when the whole file is there: stop it, or quit the app, and everything of
/// the file in flight is lost. Here every piece goes to `<hash>.incomplete` as
/// it arrives, so what is on disk is exactly what has been received, and the
/// next run asks the server for the rest (`Range`).
nonisolated struct ModelDownloader: Sendable {

    var host = URL(string: "https://huggingface.co")!
    /// Made anew for each request, so a check can put a fake server in it.
    var makeConfiguration: @Sendable () -> URLSessionConfiguration = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        return configuration
    }

    /// What a model is made of: its weights, its configuration and tokenizer,
    /// and its chat template. Nothing else in the repository is wanted.
    static let patterns = ["*.safetensors", "*.json", "*.jinja"]

    // MARK: - Listing

    private nonisolated struct Entry: Decodable {
        nonisolated struct LFS: Decodable { let oid: String }
        let type: String
        let path: String
        let size: Int64?
        let oid: String
        let lfs: LFS?
    }

    func files(of model: LocalModel) async throws -> [RemoteFile] {
        var components = URLComponents(
            url: host.appending(path: "api/models/\(model.repository)/tree/\(model.revision)"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "recursive", value: "true")]
        guard let url = components?.url else { throw ModelDownloadError.badListing }

        let session = URLSession(configuration: makeConfiguration())
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ModelDownloadError.badResponse(http.statusCode)
        }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            throw ModelDownloadError.badListing
        }
        let files = entries.compactMap { entry -> RemoteFile? in
            guard entry.type == "file", let size = entry.size,
                  Self.patterns.contains(where: { fnmatch($0, entry.path, 0) == 0 })
            else { return nil }
            return RemoteFile(path: entry.path, size: size, etag: entry.lfs?.oid ?? entry.oid)
        }
        guard !files.isEmpty else { throw ModelDownloadError.badListing }
        return files
    }

    // MARK: - Downloading

    /// How much has arrived, and when it was last said.
    private struct Tally {
        var done: Int64
        let total: Int64
        var lastReport = Date.distantPast
        let report: @Sendable (Int64, Int64) -> Void

        mutating func add(_ count: Int64) {
            done += count
            say(force: false)
        }

        mutating func say(force: Bool) {
            guard force || Date().timeIntervalSince(lastReport) >= 0.1 else { return }
            lastReport = Date()
            report(done, total)
        }
    }

    /// Downloads the model into `folder`, carrying on from whatever is there.
    ///
    /// - Parameter progress: bytes received so far, of how many in all; what
    ///   was there before the call counts as received.
    /// - Throws: `CancellationError` when the task is cancelled; whatever had
    ///   arrived stays on disk. Also when the network fails: the same.
    func download(
        _ model: LocalModel,
        into folder: URL,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws {
        let files = try await files(of: model)
        let manager = FileManager.default
        let blobs = ModelFolder.repoFolder(model.repository, in: folder)
            .appending(path: "blobs", directoryHint: .isDirectory)
        let snapshot = ModelFolder.snapshot(of: model, in: folder)
        try manager.createDirectory(at: blobs, withIntermediateDirectories: true)
        try manager.createDirectory(at: snapshot, withIntermediateDirectories: true)

        var tally = Tally(
            done: files.reduce(0) { $0 + min(Self.received(of: $1, in: blobs), $1.size) },
            total: files.reduce(0) { $0 + $1.size },
            report: progress
        )
        tally.say(force: true)

        for file in files {
            try Task.checkCancellation()
            try await fetch(file, of: model, blobs: blobs, tally: &tally)
            try link(file, in: snapshot)
        }
        tally.say(force: true)
    }

    private static func size(of url: URL) -> Int64 {
        // Not through the URL's resource values: a URL remembers what it was
        // asked, and the file grows while this is read again and again.
        let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber
        return size?.int64Value ?? 0
    }

    /// What is already on disk of a file: all of it, or the part of it.
    private static func received(of file: RemoteFile, in blobs: URL) -> Int64 {
        let blob = blobs.appending(path: file.etag)
        if FileManager.default.fileExists(atPath: blob.path) { return file.size }
        return size(of: blobs.appending(path: file.etag + ".incomplete"))
    }

    private enum Event: Sendable {
        case response(HTTPURLResponse)
        case data(Data)
    }

    /// Gets a file into `blobs/<hash>`: what is missing of it, appended to
    /// `<hash>.incomplete`, and the whole of it moved into place at the end.
    private func fetch(
        _ file: RemoteFile,
        of model: LocalModel,
        blobs: URL,
        tally: inout Tally
    ) async throws {
        let manager = FileManager.default
        let blob = blobs.appending(path: file.etag)
        let incomplete = blobs.appending(path: file.etag + ".incomplete")
        if manager.fileExists(atPath: blob.path) { return }

        var attempts = 0
        while true {
            attempts += 1
            var offset = Self.size(of: incomplete)
            if offset > file.size {
                // More than the file is long: what is there is not this file.
                try? manager.removeItem(at: incomplete)
                tally.done -= offset
                offset = 0
            }

            var restart = false
            if offset < file.size {
                var request = URLRequest(url: try resolveURL(model, file.path))
                if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") } // not UI: an HTTP header

                var handle: FileHandle?
                do {
                    receiving: for try await event in stream(request) {
                        switch event {
                        case .response(let http):
                            switch http.statusCode {
                            case 206 where offset > 0:
                                break
                            case 200:
                                if offset > 0 {
                                    // The server sent the whole file, not the rest of it.
                                    try? manager.removeItem(at: incomplete)
                                    tally.done -= offset
                                    offset = 0
                                }
                            case 416 where offset > 0 && attempts == 1:
                                // The server does not like the offset: start over.
                                try? manager.removeItem(at: incomplete)
                                tally.done -= offset
                                restart = true
                                break receiving
                            default:
                                throw ModelDownloadError.badResponse(http.statusCode)
                            }
                            if !manager.fileExists(atPath: incomplete.path) {
                                manager.createFile(atPath: incomplete.path, contents: nil)
                            }
                            let opened = try FileHandle(forWritingTo: incomplete)
                            try opened.seekToEnd()
                            handle = opened
                        case .data(let data):
                            try handle?.write(contentsOf: data)
                            tally.add(Int64(data.count))
                        }
                    }
                    try handle?.close()
                } catch {
                    try? handle?.close()
                    // A stopped download ends as one, whatever the network says.
                    if Task.isCancelled { throw CancellationError() }
                    throw error
                }
                try Task.checkCancellation()
                if restart { continue }
            }

            let arrived = Self.size(of: incomplete)
            if arrived < file.size {
                // The connection ended early. What came stays for the next run.
                throw URLError(.networkConnectionLost)
            }
            if arrived > file.size {
                try? manager.removeItem(at: incomplete)
                tally.done -= arrived
                throw ModelDownloadError.wrongSize(file.path)
            }
            try manager.moveItem(at: incomplete, to: blob)
            return
        }
    }

    private func resolveURL(_ model: LocalModel, _ path: String) throws -> URL {
        let encoded = path.split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")
        guard let url = URL(string: "\(host.absoluteString)/\(model.repository)/resolve/\(model.revision)/\(encoded)")
        else { throw ModelDownloadError.badListing }
        return url
    }

    /// `snapshots/<revision>/<path>` as a link to the blob, the way the cache of
    /// the Hugging Face tools keeps it.
    private func link(_ file: RemoteFile, in snapshot: URL) throws {
        let manager = FileManager.default
        let place = snapshot.appending(path: file.path)
        try manager.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        let depth = file.path.split(separator: "/").count - 1
        let target = String(repeating: "../", count: depth + 2) + "blobs/" + file.etag
        try? manager.removeItem(at: place)
        try manager.createSymbolicLink(atPath: place.path, withDestinationPath: target)
    }

    // MARK: - The connection

    private func stream(_ request: URLRequest) -> AsyncThrowingStream<Event, any Error> {
        let configuration = makeConfiguration()
        return AsyncThrowingStream { continuation in
            let session = URLSession(
                configuration: configuration,
                delegate: StreamDelegate(continuation),
                delegateQueue: nil
            )
            let task = session.dataTask(with: request)
            continuation.onTermination = { _ in
                task.cancel()
                session.invalidateAndCancel()
            }
            task.resume()
        }
    }

    /// Hands each piece to the stream as it comes, rather than at the end.
    private final class StreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let continuation: AsyncThrowingStream<Event, any Error>.Continuation

        init(_ continuation: AsyncThrowingStream<Event, any Error>.Continuation) {
            self.continuation = continuation
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            if let http = response as? HTTPURLResponse { continuation.yield(.response(http)) }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            continuation.yield(.data(data))
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            if let error {
                continuation.finish(throwing: error)
            } else {
                continuation.finish()
            }
        }
    }
}
