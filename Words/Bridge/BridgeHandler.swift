import Foundation

/// What the broker answers, operation by operation: `docs/BRIDGE.md` in
/// Words EX is the contract, and this follows it to the letter.
///
/// The broker never writes the library. It reads `Library.json`, which the app
/// replaces atomically, so a read sees the old file or the new one and never
/// half of either; and it puts packages into `Inbox/`, which the app empties.
nonisolated struct BridgeHandler {

    static let bridgeVersion = "2.0"
    /// What this Words can do beyond version 1 (BRIDGE.md, "Мост 2.0"); stage 24
    /// adds "settings", "memory" and "stages".
    static let features = ["ai"]
    static let maxPack = 60 * 1024 * 1024

    /// The folder the library lives in: `LibraryLocation.folder`, passed in so
    /// the checks can use a folder of their own.
    let folder: URL
    let wordsVersion: String
    var newID: @Sendable () -> UUID = { UUID() }
    /// The time a file is written, for its name: the checks set their own.
    var now: @Sendable () -> Date = { Date() }

    private var libraryURL: URL { folder.appending(path: "Library.json") }
    private var inboxURL: URL { folder.appending(path: "Inbox", directoryHint: .isDirectory) }

    // MARK: - One request

    /// The bytes of the answer to the bytes of one request.
    func respond(to body: Data) -> Data {
        let reply = reply(to: body)
        let data = (try? JSONSerialization.data(withJSONObject: reply, options: [.withoutEscapingSlashes])) ?? Data()
        guard data.count <= BridgeFrame.maxReply else {
            // Chrome would drop the connection on this; say why instead.
            return Self.encode(Self.failure(id: reply["id"] as? String ?? "", code: "too-big",
                                            error: "Библиотека слишком велика для браузера: ответ больше 1 МБ. Постраничной выдачи пока нет"))
        }
        return data
    }

    private func reply(to body: Data) -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: body),
              let request = object as? [String: Any]
        else { return Self.failure(id: "", code: "bad-request", error: "Запрос не разобран") }

        let id = request["id"] as? String ?? ""
        let op = request["op"] as? String ?? ""
        guard !id.isEmpty, !op.isEmpty else {
            return Self.failure(id: id, code: "bad-request", error: "Запрос не разобран")
        }
        // JSON numbers arrive as NSNumber: 1 and 1.0 are the same version.
        guard let v = request["v"] as? NSNumber, v.intValue == 1, v.doubleValue == 1 else {
            return Self.failure(id: id, code: "version",
                                error: "Незнакомая версия протокола: \(request["v"].map { "\($0)" } ?? "нет")")
        }

        switch op {
        case "hello": return hello(id: id)
        case "snapshot": return snapshot(id: id)
        case "push": return push(id: id, request: request)
        case "remove": return remove(id: id, request: request)
        default: return Self.failure(id: id, code: "bad-request", error: "Неизвестная операция: \(op)")
        }
    }

    // MARK: - hello

    private func hello(id: String) -> [String: Any] {
        switch readLibrary() {
        case .failure(let failure): return failure.reply(id: id)
        case .success(let read):
            return Self.success(id: id, [
                "bridge": Self.bridgeVersion,
                "words": wordsVersion,
                "libraryID": read.library.libraryID,
                "changedAt": read.changedAt,
                "features": Self.features,
            ])
        }
    }

    // MARK: - snapshot

    private func snapshot(id: String) -> [String: Any] {
        switch readLibrary() {
        case .failure(let failure): return failure.reply(id: id)
        case .success(let read):
            // The shape of `KnownPack` in Words EX: every profile that learns
            // English, whatever its meanings are written in, with the decks and
            // words of those profiles. The extension picks the profile of its
            // own meanings language.
            let profiles = read.library.profiles.filter { $0.learningCode == "en" }
            let ids = Set(profiles.map(\.id))
            return Self.success(id: id, [
                "changedAt": read.changedAt,
                "profiles": profiles.map { ["id": $0.id, "learningCode": $0.learningCode, "nativeCode": $0.nativeCode] },
                "decks": read.library.decks.filter { ids.contains($0.profileID) }
                    .map { ["id": $0.id, "name": $0.name] },
                "entries": read.library.entries.filter { ids.contains($0.profileID) }.map { entry -> [String: Any] in
                    var out: [String: Any] = ["profileID": entry.profileID, "term": entry.term]
                    if let deck = entry.deckID { out["deckID"] = deck }
                    if let kind = entry.kind { out["kind"] = kind }
                    return out
                },
            ])
        }
    }

    // MARK: - push

    private func push(id: String, request: [String: Any]) -> [String: Any] {
        guard request["name"] is String, let pack = request["pack"] as? String else {
            return Self.failure(id: id, code: "bad-request", error: "Нужны name и pack")
        }
        // Base64 is four characters to three bytes: refuse before decoding what
        // would be decoded only to be thrown away.
        guard pack.utf8.count / 4 * 3 <= Self.maxPack else {
            return Self.failure(id: id, code: "too-big", error: "Пакет больше 60 МБ")
        }
        guard let bytes = Data(base64Encoded: pack) else {
            return Self.failure(id: id, code: "bad-request", error: "Это не пакет Words")
        }
        guard bytes.count <= Self.maxPack else {
            return Self.failure(id: id, code: "too-big", error: "Пакет больше 60 МБ")
        }
        guard let zip = try? ZipArchive(data: bytes), zip.contains("words.json") else {
            return Self.failure(id: id, code: "bad-request", error: "Это не пакет Words")
        }

        return queue(bytes, as: "wordspack", id: id)
    }

    // MARK: - remove

    static let maxRemovals = 200

    /// Takes a word back that the browser added. The broker only writes the
    /// request down; the app, which alone writes the library, decides what
    /// may go (`BrowserRemoval`).
    private func remove(id: String, request: [String: Any]) -> [String: Any] {
        guard let raw = request["items"] as? [Any], !raw.isEmpty, raw.count <= Self.maxRemovals else {
            return Self.failure(id: id, code: "bad-request", error: "items — непустой список, не больше \(Self.maxRemovals) записей")
        }
        var items: [[String: String]] = []
        for element in raw {
            guard let fields = element as? [String: Any] else {
                return Self.failure(id: id, code: "bad-request", error: "Запись списка — не объект")
            }
            var item: [String: String] = [:]
            for key in ["learningCode", "nativeCode", "deck", "term"] {
                guard let value = fields[key] as? String, !value.isEmpty else {
                    return Self.failure(id: id, code: "bad-request", error: "Нужны непустые learningCode, nativeCode, deck и term")
                }
                item[key] = value
            }
            items.append(item)
        }
        guard let body = try? JSONSerialization.data(
            withJSONObject: ["v": 1, "items": items] as [String: Any], options: [.sortedKeys, .withoutEscapingSlashes]
        ) else {
            return Self.failure(id: id, code: "bad-request", error: "Запрос не разобран")
        }
        return queue(body, as: "wordsremove", id: id)
    }

    /// `<ms>-<uuid>.<extension>`: the time the file is written, in milliseconds
    /// since 1970 and thirteen digits long, then the uuid for two files in one
    /// millisecond. The app takes the inbox in order of name, so what the
    /// browser asked for first is done first.
    static func inboxName(at date: Date, id: UUID, extension ext: String) -> String {
        let milliseconds = Int((date.timeIntervalSince1970 * 1000).rounded(.down))
        return "\(String(format: "%013ld", milliseconds))-\(id.uuidString.lowercased()).\(ext)"
    }

    /// Puts a file into `Inbox/` under a name of the kind above, through
    /// `.tmp` and a rename, and answers with the name.
    private func queue(_ bytes: Data, as ext: String, id: String) -> [String: Any] {
        let name = Self.inboxName(at: now(), id: newID(), extension: ext)
        let final = inboxURL.appending(path: name)
        let temporary = inboxURL.appending(path: "\(name).tmp")
        do {
            try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
            try bytes.write(to: temporary)
            // Same folder, so the rename is atomic: the app sees the whole
            // file under its final name or does not see it at all.
            try FileManager.default.moveItem(at: temporary, to: final)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            return Self.failure(id: id, code: "io", error: "Не удалось записать в Inbox: \(error.localizedDescription)")
        }
        return Self.success(id: id, ["queued": name])
    }

    // MARK: - The library, read

    private struct Read {
        var library: Stored
        var changedAt: String
    }

    private enum ReadFailure: Error {
        case missing
        case unreadable(String)

        func reply(id: String) -> [String: Any] {
            switch self {
            case .missing: BridgeHandler.failure(id: id, code: "no-library", error: "Words ещё не запускали")
            case .unreadable(let why): BridgeHandler.failure(id: id, code: "io", error: "Library.json не читается: \(why)")
            }
        }
    }

    /// Only what the broker answers with. Its own small types rather than the
    /// app's `Library`: the broker keeps working across the app's format
    /// changes for as long as these few keys stay where they are.
    private struct Stored: Decodable {
        var libraryID: String
        var profiles: [Profile]
        var decks: [Deck]
        var entries: [Entry]

        struct Profile: Decodable { var id: String; var learningCode: String; var nativeCode: String }
        struct Deck: Decodable { var id: String; var profileID: String; var name: String }
        struct Entry: Decodable { var profileID: String; var deckID: String?; var term: String; var kind: String? }
    }

    private func readLibrary() -> Result<Read, ReadFailure> {
        guard FileManager.default.fileExists(atPath: libraryURL.path) else { return .failure(.missing) }
        do {
            let data = try Data(contentsOf: libraryURL)
            let stored = try JSONDecoder().decode(Stored.self, from: data)
            let modified = try libraryURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? Date()
            return .success(Read(library: stored, changedAt: Self.stamp(modified)))
        } catch {
            return .failure(.unreadable(error.localizedDescription))
        }
    }

    // MARK: - Envelopes

    static func stamp(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .omitted))
    }

    static func success(id: String, _ value: [String: Any]) -> [String: Any] {
        ["v": 1, "id": id, "ok": true, "value": value]
    }

    static func failure(id: String, code: String, error: String) -> [String: Any] {
        ["v": 1, "id": id, "ok": false, "code": code, "error": error]
    }

    private static func encode(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }
}
