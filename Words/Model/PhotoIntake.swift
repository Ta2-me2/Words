import Foundation

/// Getting the bytes of a photograph the learner pointed at, with limits.
///
/// What is pointed at may be a file on this Mac, or — dragged out of a browser
/// — a web address. Either can be far bigger than a photo of a word has any
/// reason to be, and a web address is a download that can take as long as it
/// likes. So both are read away from the main thread, a size is refused before
/// it is read, and every refusal has a reason a person can read.
nonisolated enum PhotoIntake {

    /// More than this is not a photograph of a word, whatever it is.
    static let largestFile: Int64 = 50_000_000

    /// How long a download may take before it is given up on.
    static let downloadTimeout: TimeInterval = 20

    struct Refusal: Error, Equatable, Sendable {
        let message: String
    }

    static func tooLarge(_ bytes: Int64) -> Refusal {
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let limit = ByteCountFormatter.string(fromByteCount: largestFile, countStyle: .file)
        return Refusal(message: String(localized: "That file is \(size). A photo over \(limit) is too large to keep with a word."))
    }

    static let notAPicture = Refusal(message: String(localized: "That isn’t a picture Words can read. Use a JPEG, PNG, HEIC or similar image."))

    static func unreadable(_ detail: String? = nil) -> Refusal {
        Refusal(message: detail.map { String(localized: "That photo could not be read: \($0)") } ?? String(localized: "That photo could not be read."))
    }

    /// Which kinds of address can be read at all.
    static func refusal(forScheme url: URL) -> Refusal? {
        switch url.scheme?.lowercased() {
        case "file", "http", "https": nil
        default: Refusal(message: String(localized: "That can’t be used as a photo. Drop an image file or a link to one."))
        }
    }

    /// The bytes behind `url`, or the reason there are none.
    static func read(_ url: URL) async -> Result<Data, Refusal> {
        if let refusal = refusal(forScheme: url) { return .failure(refusal) }
        return url.isFileURL ? await readFile(url) : await download(url)
    }

    private static func readFile(_ url: URL) async -> Result<Data, Refusal> {
        await Task.detached(priority: .userInitiated) { () -> Result<Data, Refusal> in
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if values?.isDirectory == true { return .failure(notAPicture) }
            if let size = values?.fileSize, Int64(size) > largestFile { return .failure(tooLarge(Int64(size))) }
            do {
                return .success(try Data(contentsOf: url, options: .mappedIfSafe))
            } catch {
                return .failure(unreadable(error.localizedDescription))
            }
        }.value
    }

    private static func download(_ url: URL) async -> Result<Data, Refusal> {
        var request = URLRequest(url: url)
        request.timeoutInterval = downloadTimeout
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return .failure(unreadable(String(localized: "the server answered \(http.statusCode)")))
            }
            if response.expectedContentLength > largestFile {
                return .failure(tooLarge(response.expectedContentLength))
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if Int64(data.count) > largestFile { return .failure(tooLarge(Int64(data.count))) }
            }
            return .success(data)
        } catch is CancellationError {
            return .failure(unreadable(String(localized: "it was cancelled")))
        } catch {
            return .failure(unreadable(error.localizedDescription))
        }
    }
}
