import Foundation
import Observation

/// What Wordy remembers, on disk, and the only thing that writes it:
/// `Wordy/Memory.json` (DECISIONS п. 143).
///
/// A file that cannot be read is set aside under a dated name, never written
/// over; memory then starts empty.
@Observable
@MainActor
final class MemoryStore {

    private(set) var memory = WordyMemory()
    private(set) var isLoaded = false
    /// Grows with every change, so that a conversation can tell its model's
    /// picture of the memory is out of date.
    private(set) var revision = 0
    /// The name the unreadable file was set aside under.
    private(set) var setAside: String?
    private(set) var writeFailure: String?

    @ObservationIgnored private let root: URL
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var failed: Data?

    init(root: URL = LibraryLocation.folder) {
        self.root = root
    }

    nonisolated static func folder(root: URL) -> URL {
        root.appending(path: LibraryLocation.wordyFolder, directoryHint: .isDirectory)
    }

    nonisolated static func url(root: URL) -> URL {
        folder(root: root).appending(path: LibraryLocation.memoryFilename)
    }

    private nonisolated static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private nonisolated static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: - Reading

    /// The memory as it is on disk, read and nothing else: a file that is
    /// missing or cannot be read gives `nil` and stays where it is. For the
    /// bridge while the app has no window; `load` is what the app uses.
    nonisolated static func peek(root: URL) -> WordyMemory? {
        guard let data = try? Data(contentsOf: url(root: root)) else { return nil }
        return try? decoder.decode(WordyMemory.self, from: data)
    }

    func load() async {
        guard !isLoaded else { return }
        let root = root
        let outcome = await Task.detached(priority: .userInitiated) { () -> (WordyMemory, String?) in
            let url = Self.url(root: root)
            let fileManager = FileManager.default
            guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else { return (WordyMemory(), nil) }
            do {
                let data = try Data(contentsOf: url)
                return (try Self.decoder.decode(WordyMemory.self, from: data), nil)
            } catch {
                let stamp = DateFormatter()
                stamp.locale = Locale(identifier: "en_US_POSIX")
                stamp.dateFormat = "yyyy-MM-dd-HHmmss"
                var name = "Memory-unreadable-\(stamp.string(from: .now)).json"
                var target = Self.folder(root: root).appending(path: name)
                var n = 2
                while fileManager.fileExists(atPath: target.path(percentEncoded: false)) {
                    name = "Memory-unreadable-\(stamp.string(from: .now))-\(n).json"
                    target = Self.folder(root: root).appending(path: name)
                    n += 1
                }
                do {
                    try fileManager.moveItem(at: url, to: target)
                    return (WordyMemory(), name)
                } catch {
                    return (WordyMemory(), name)
                }
            }
        }.value
        memory = outcome.0
        setAside = outcome.1
        isLoaded = true
    }

    /// The facts the model may be told about: none while memory is off.
    func facts(for profileID: UUID?) -> [MemoryFact] {
        memory.isOn ? memory.facts(for: profileID) : []
    }

    // MARK: - Changing

    @discardableResult
    func remember(_ text: String, profileID: UUID?, source: MemorySource, chatID: UUID?) -> MemoryFact? {
        guard isLoaded, let fact = memory.add(text, profileID: profileID, source: source, chatID: chatID) else { return nil }
        changed()
        return fact
    }

    func forget(id: UUID) {
        guard isLoaded, memory.remove(id: id) != nil else { return }
        changed()
    }

    @discardableResult
    func edit(id: UUID, text: String) -> Bool {
        guard isLoaded, memory.edit(id: id, text: text) else { return false }
        changed()
        return true
    }

    func forgetAll() {
        guard isLoaded else { return }
        memory.forgetAll()
        changed()
    }

    func setOn(_ on: Bool) {
        guard isLoaded, memory.isOn != on else { return }
        memory.isOn = on
        changed()
    }

    private func changed() {
        revision += 1
        save()
    }

    // MARK: - Writing

    private func save() {
        let data: Data
        do {
            data = try Self.encoder.encode(memory)
        } catch {
            writeFailure = error.localizedDescription
            return
        }
        let root = root
        let previous = writing
        writing = Task {
            await previous?.value
            if let outcome = await Self.write(data, root: root) {
                failed = data
                writeFailure = outcome
            } else {
                failed = nil
                writeFailure = nil
            }
        }
    }

    @discardableResult
    func flush() async -> Bool {
        await writing?.value
        if let data = failed {
            if let outcome = await Self.write(data, root: root) {
                writeFailure = outcome
            } else {
                failed = nil
                writeFailure = nil
            }
        }
        return writeFailure == nil && failed == nil
    }

    private nonisolated static func write(_ data: Data, root: URL) async -> String? {
        await Task.detached(priority: .utility) { () -> String? in
            do {
                try FileManager.default.createDirectory(at: folder(root: root), withIntermediateDirectories: true)
                try AtomicFile.write(data, to: url(root: root))
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
    }
}
