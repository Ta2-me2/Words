import Foundation

/// What Wordy said at the end of past sittings (`SittingCheer.Memory`), kept
/// per library in the app's preferences.
///
/// Not in `Library.json`: it is about how often Wordy speaks, not about the
/// words. Keyed by `libraryID`, as `StartProgress` is, because the preferences
/// are shared by every data folder.
struct CheerMemoryStore {

    static let keyPrefix = "wordy.cheers."

    let defaults: UserDefaults

    static var live: CheerMemoryStore { CheerMemoryStore(defaults: .standard) }

    static func key(for libraryID: UUID) -> String {
        keyPrefix + libraryID.uuidString
    }

    /// A memory that cannot be read is no memory: the worst that follows is
    /// one line more than the measure allows.
    func memory(for libraryID: UUID) -> SittingCheer.Memory {
        guard let data = defaults.data(forKey: Self.key(for: libraryID)),
              let memory = try? JSONDecoder().decode(SittingCheer.Memory.self, from: data)
        else { return SittingCheer.Memory() }
        return memory
    }

    func save(_ memory: SittingCheer.Memory, for libraryID: UUID) {
        guard let data = try? JSONEncoder().encode(memory) else { return }
        defaults.set(data, forKey: Self.key(for: libraryID))
    }
}
