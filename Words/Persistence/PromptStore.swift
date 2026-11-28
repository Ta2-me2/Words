import Foundation
import Observation

/// The learner's changes to Wordy's prompts, on disk, and the only thing that
/// writes them: `Wordy/Prompts.json` (F41, DECISIONS п. 190).
///
/// Only what differs from the standard text is kept, each with the
/// fingerprint of the standard it was changed from: a standard improved in a
/// later version reaches everyone who never changed it, and a prompt changed
/// from an older standard is marked. Whatever is read or changed is
/// registered as the set in use (`WordyPrompts.register`). A file that cannot
/// be read is set aside under a dated name and the standard set is used.
@Observable
@MainActor
final class PromptStore {

    /// One changed prompt as the file keeps it.
    nonisolated struct Edit: Codable, Equatable, Sendable {
        var text: String
        /// `WordyPrompts.fingerprint` of the standard template it replaced.
        var standard: String
    }

    nonisolated struct File: Codable, Equatable, Sendable {
        static let currentFormat = 1
        var format = currentFormat
        /// By `PromptKey` raw value. A key this version does not know — from a
        /// newer one — is kept as it is and written back.
        var prompts: [String: Edit] = [:]
    }

    private(set) var file = File()
    private(set) var isLoaded = false
    /// The name the unreadable file was set aside under.
    private(set) var setAside: String?
    private(set) var writeFailure: String?

    @ObservationIgnored private let root: URL

    init(root: URL = LibraryLocation.folder) {
        self.root = root
    }

    nonisolated static func url(root: URL) -> URL {
        MemoryStore.folder(root: root).appending(path: LibraryLocation.promptsFilename)
    }

    /// The set the file holds.
    var prompts: WordyPrompts { Self.prompts(from: file) }

    nonisolated static func prompts(from file: File) -> WordyPrompts {
        var overrides: [PromptKey: String] = [:]
        for (name, edit) in file.prompts {
            if let key = PromptKey(rawValue: name) { overrides[key] = edit.text }
        }
        return WordyPrompts(overrides: overrides)
    }

    /// Changed prompts whose standard text has changed since.
    var outdated: Set<PromptKey> {
        Set(file.prompts.compactMap { name, edit in
            PromptKey(rawValue: name).flatMap { $0.standardFingerprint == edit.standard ? nil : $0 }
        })
    }

    // MARK: - Reading

    /// The set on disk, read and nothing else: `nil` for a file that is
    /// missing or cannot be read, which stays where it is.
    nonisolated static func peek(root: URL) -> WordyPrompts? {
        guard let data = try? Data(contentsOf: url(root: root)),
              let file = try? JSONDecoder().decode(File.self, from: data)
        else { return nil }
        return prompts(from: file)
    }

    /// Reads the file once and registers what it holds. The file is a few
    /// kilobytes at most, read before the first model is asked.
    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        let url = Self.url(root: root)
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
            if let data = try? Data(contentsOf: url),
               let read = try? JSONDecoder().decode(File.self, from: data) {
                file = read
            } else {
                setAside = Self.setAside(url, root: root)
            }
        }
        WordyPrompts.register(prompts)
    }

    private static func setAside(_ url: URL, root: URL) -> String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmmss"
        let fileManager = FileManager.default
        var name = "Prompts-unreadable-\(stamp.string(from: .now)).json"
        var n = 2
        while fileManager.fileExists(atPath: MemoryStore.folder(root: root).appending(path: name).path(percentEncoded: false)) {
            name = "Prompts-unreadable-\(stamp.string(from: .now))-\(n).json"
            n += 1
        }
        try? fileManager.moveItem(at: url, to: MemoryStore.folder(root: root).appending(path: name))
        return name
    }

    // MARK: - Changing

    /// Keeps `text` as the template of `key`; the standard text itself is
    /// not kept, so changing a prompt back is the same as restoring it.
    func set(_ key: PromptKey, to text: String) {
        guard isLoaded else { return }
        if text == key.standard {
            guard file.prompts[key.rawValue] != nil else { return }
            file.prompts[key.rawValue] = nil
        } else {
            let edit = Edit(text: text, standard: key.standardFingerprint)
            guard file.prompts[key.rawValue] != edit else { return }
            file.prompts[key.rawValue] = edit
        }
        changed()
    }

    /// Keeps a change made from an older standard as it is, and stops
    /// marking it: the standard it now stands beside is the current one.
    func keepMine(_ key: PromptKey) {
        guard isLoaded, var edit = file.prompts[key.rawValue], edit.standard != key.standardFingerprint else { return }
        edit.standard = key.standardFingerprint
        file.prompts[key.rawValue] = edit
        changed()
    }

    func restore(_ key: PromptKey) {
        set(key, to: key.standard)
    }

    /// Every prompt back to the standard. Keys of a newer version stay.
    func restoreAll() {
        guard isLoaded else { return }
        let known = Set(PromptKey.allCases.map(\.rawValue))
        let kept = file.prompts.filter { !known.contains($0.key) }
        guard kept.count != file.prompts.count else { return }
        file.prompts = kept
        changed()
    }

    private func changed() {
        WordyPrompts.register(prompts)
        save()
    }

    // MARK: - Writing

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(file)
            let url = Self.url(root: root)
            if file.prompts.isEmpty {
                // Nothing changed is no file at all.
                if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                    try FileManager.default.removeItem(at: url)
                }
            } else {
                try FileManager.default.createDirectory(at: MemoryStore.folder(root: root), withIntermediateDirectories: true)
                try AtomicFile.write(data, to: url)
            }
            writeFailure = nil
        } catch {
            writeFailure = error.localizedDescription
        }
    }
}
