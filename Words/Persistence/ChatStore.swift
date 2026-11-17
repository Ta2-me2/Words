import Foundation
import Observation

/// The conversations with Wordy on disk, and the only thing that writes them:
/// `Chats/<id>.json`, one file each (DECISIONS п. 132).
///
/// A file that cannot be read is left exactly as it is and reported; it never
/// stops the others from loading, and nothing here ever overwrites it.
@Observable
@MainActor
final class ChatStore {

    struct Shelf: Sendable {
        var chats: [Chat]
        /// Names of the files that could not be read.
        var unreadable: [String]
    }

    /// What is on disk under one chat id.
    enum Lookup: Sendable {
        case missing
        case found(Chat)
        case unreadable
    }

    /// Chats written for the bridge, so that an open list knows to read again.
    private(set) var outsideSaves = 0

    /// Why the last write failed, until one works. A conversation that is not
    /// on disk is one the learner is about to lose.
    private(set) var writeFailure: String?

    @ObservationIgnored private let root: URL
    @ObservationIgnored private var writing: Task<Void, Never>?
    /// What could not be written, by chat, to try once more on `flush`.
    @ObservationIgnored private var failed: [UUID: Data] = [:]

    init(root: URL = LibraryLocation.folder) {
        self.root = root
    }

    nonisolated static func folder(root: URL) -> URL {
        root.appending(path: LibraryLocation.chatsFolder, directoryHint: .isDirectory)
    }

    nonisolated static func url(for id: UUID, root: URL) -> URL {
        folder(root: root).appending(path: "\(id.uuidString).json")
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

    // MARK: - Writing

    /// Writes the chat. Writes go one after another, so an older state can
    /// never land on top of a newer one.
    func save(_ chat: Chat) {
        let data: Data
        do {
            data = try Self.encoder.encode(chat)
        } catch {
            writeFailure = error.localizedDescription
            return
        }
        let id = chat.id
        let root = root
        let previous = writing
        writing = Task {
            await previous?.value
            let outcome = await Self.write(data, id: id, root: root)
            if let outcome {
                failed[id] = data
                writeFailure = outcome
            } else {
                failed[id] = nil
                if failed.isEmpty { writeFailure = nil }
            }
        }
    }

    /// Removes the chat's file, after what is queued has been written, so that
    /// a late write cannot bring it back. True when the file is gone.
    @discardableResult
    func delete(id: UUID) async -> Bool {
        await writing?.value
        failed[id] = nil
        let url = Self.url(for: id, root: root)
        return await Task.detached(priority: .utility) { () -> Bool in
            let fileManager = FileManager.default
            guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else { return true }
            return (try? fileManager.removeItem(at: url)) != nil
        }.value
    }

    /// Waits for what is queued, tries once more what failed, and says whether
    /// everything is on disk. Called when the app quits.
    @discardableResult
    func flush() async -> Bool {
        await writing?.value
        for (id, data) in failed {
            if let outcome = await Self.write(data, id: id, root: root) {
                writeFailure = outcome
            } else {
                failed[id] = nil
            }
        }
        if failed.isEmpty { writeFailure = nil }
        return writeFailure == nil && failed.isEmpty
    }

    /// The reason the write failed, or nil when it worked.
    private nonisolated static func write(_ data: Data, id: UUID, root: URL) async -> String? {
        await Task.detached(priority: .utility) { () -> String? in
            do {
                try FileManager.default.createDirectory(at: folder(root: root), withIntermediateDirectories: true)
                try AtomicFile.write(data, to: url(for: id, root: root))
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
    }

    // MARK: - Reading

    /// Every chat on disk, the latest first.
    func loadAll() async -> Shelf {
        let folder = Self.folder(root: root)
        return await Task.detached(priority: .userInitiated) { () -> Shelf in
            let fileManager = FileManager.default
            guard let names = try? fileManager.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) else {
                return Shelf(chats: [], unreadable: [])
            }
            var chats: [Chat] = []
            var unreadable: [String] = []
            for name in names.sorted() where name.hasSuffix(".json") {
                // Anything that is not named like a chat is not ours.
                guard UUID(uuidString: String(name.dropLast(".json".count))) != nil else { continue }
                do {
                    let data = try Data(contentsOf: folder.appending(path: name))
                    chats.append(try Self.decoder.decode(Chat.self, from: data))
                } catch {
                    unreadable.append(name)
                }
            }
            chats.sort { $0.updatedAt > $1.updatedAt }
            return Shelf(chats: chats, unreadable: unreadable)
        }.value
    }

    /// A chat written from outside the windows (the bridge): saved, and the
    /// list of chats told to read again.
    func saveFromOutside(_ chat: Chat) {
        save(chat)
        outsideSaves += 1
    }

    func lookup(id: UUID) async -> Lookup {
        let url = Self.url(for: id, root: root)
        return await Task.detached(priority: .userInitiated) { () -> Lookup in
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return .missing }
            guard let data = try? Data(contentsOf: url), let chat = try? Self.decoder.decode(Chat.self, from: data) else {
                return .unreadable
            }
            return .found(chat)
        }.value
    }

    func load(id: UUID) async -> Chat? {
        let url = Self.url(for: id, root: root)
        return await Task.detached(priority: .userInitiated) { () -> Chat? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? Self.decoder.decode(Chat.self, from: data)
        }.value
    }
}
