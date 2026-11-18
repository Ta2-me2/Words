import AppKit
import Observation

/// A deck being looked at before it is imported.
///
/// Holds the package, the guess about which field goes where, and the plan that
/// guess produces — recomputed on every change the learner makes, so the card
/// in the preview is always the card the import would write.
@Observable
@MainActor
final class AnkiImportModel {

    /// Everything that takes real work, done away from the window.
    nonisolated struct Prepared: Sendable {
        var package: AnkiPackage
        var type: AnkiPackage.NoteType
        var notes: [ParsedAnkiNote]
        var mapping: AnkiMapping
        var fields: [AnkiFieldProfile]
        /// Where the notes sit in the package's decks, the recordings to take
        /// and the plan they make — worked out here too, so that opening a
        /// deck of 50 000 notes does not stop the window (stage 25c).
        var layout: AnkiDeckLayout
        var audio: AnkiAudioChoice
        var plan: AnkiImportPlan
    }

    /// - Parameter existing: the library's words, to tell which notes are
    ///   already there.
    nonisolated static func prepare(_ url: URL, profile: LanguageProfile, existing: [Entry], type chosen: Int64? = nil) async throws -> Prepared {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let package = try AnkiPackage.open(url)
        return try prepare(package, profile: profile, existing: existing, type: chosen)
    }

    nonisolated static func prepare(_ package: AnkiPackage, profile: LanguageProfile, existing: [Entry], type chosen: Int64?) throws -> Prepared {
        let types = package.usedNoteTypes
        guard let type = types.first(where: { $0.id == chosen }) ?? types.first else {
            throw AnkiPackage.Failure.unreadable(String(localized: "None of its notes has a note type Words can read."))
        }
        let notes = package.notes(of: type.id).map(ParsedAnkiNote.init)
        let mapping = AnkiMapping.suggest(for: type, notes: notes, package: package, profile: profile)
        let fields = AnkiFieldProfile.measure(type: type, notes: notes)
        let audio: AnkiAudioChoice = hasRecordings(mapping: mapping, fields: fields) ? .deck : .ourVoice
        return Prepared(
            package: package,
            type: type,
            notes: notes,
            mapping: mapping,
            fields: fields,
            layout: package.deckLayout(forNotes: notes.map(\.id)),
            audio: audio,
            plan: AnkiImport.plan(
                notes: notes, mapping: mapping, fieldNames: type.fields, profile: profile,
                audio: audio, package: package, existing: existing
            )
        )
    }

    let package: AnkiPackage
    let profile: LanguageProfile
    private(set) var type: AnkiPackage.NoteType
    private(set) var notes: [ParsedAnkiNote]
    private(set) var fields: [AnkiFieldProfile]
    private var existing: [Entry]

    var mapping: AnkiMapping { didSet { replan() } }
    var audio: AnkiAudioChoice = .deck { didSet { replan() } }

    /// Where the Anki deck's own decks sit, for the notes of this type.
    private(set) var layout: AnkiDeckLayout

    var target: AnkiDeckTarget = .none
    var subdeckStyle: AnkiSubdeckStyle = .none

    private(set) var plan = AnkiImportPlan()

    /// While a plan for the latest choice is being worked out away from the
    /// window. The plan shown until then is the previous one, so importing
    /// waits for it (`AnkiImportView`'s footer).
    private(set) var isPlanning = false

    /// The latest plan asked for; one that comes back for an earlier ask is
    /// thrown away.
    @ObservationIgnored private var planRequest = 0

    // What the window asks of the model on every redraw, kept until the plan or
    // the layout it was worked out from changes (A-042).

    /// Moves on every time a new plan is taken in.
    @ObservationIgnored private var planVersion = 0
    @ObservationIgnored private var noteIndex: [Int64: Int] = [:]
    @ObservationIgnored private var titles: (version: Int, byStyle: [AnkiSubdeckStyle: String]) = (-1, [:])

    private struct PlacementKey: Equatable {
        var planVersion: Int
        var target: AnkiDeckTarget
        var style: AnkiSubdeckStyle
        var libraryRevision: Int
    }

    @ObservationIgnored private let placementMemo = Memo<PlacementKey, AnkiDeckPlacement>()

    /// Only the notes the import would leave behind, for checking why.
    var showsSkippedOnly = false {
        didSet { position = 0 }
    }

    /// Moving to another note hides its meaning again, as a card would. Changing
    /// where a field goes does not: the learner is looking at the answer to see
    /// what the change did to it.
    var position = 0 {
        didSet { if position != oldValue { isRevealed = false } }
    }

    var isRevealed = false

    private let previewFolder: URL
    private var previewFiles: [String: URL] = [:]
    private var previewPictures: [String: NSImage] = [:]

    init(_ prepared: Prepared, profile: LanguageProfile, existing: [Entry]) {
        package = prepared.package
        type = prepared.type
        notes = prepared.notes
        fields = prepared.fields
        mapping = prepared.mapping
        layout = prepared.layout
        self.profile = profile
        self.existing = existing
        previewFolder = FileManager.default.temporaryDirectory.appending(path: "words-anki-preview-\(UUID().uuidString)")
        noteIndex = Self.index(of: prepared.notes)
        audio = prepared.audio
        subdeckStyle = layout.hasSubdecks ? .firstLevel : .none
        plan = prepared.plan
        planVersion = 1
    }

    /// Where the words go by default: a deck of the language that already has
    /// the deck's name, or a new one called that.
    func chooseTarget(in library: Library) {
        if let same = library.topLevelDecks(in: profile.id).first(where: {
            Sameness.isSameDeck($0.displayName, layout.baseName)
        }) {
            target = .existing(same.id)
        } else {
            target = .newDeck(layout.baseName)
        }
    }

    /// The decks the import would make or fill, for the words that would
    /// actually be imported.
    func placement(in library: Library, revision: Int) -> AnkiDeckPlacement {
        let key = PlacementKey(planVersion: planVersion, target: target, style: subdeckStyle, libraryRevision: revision)
        return placementMemo.value(for: key) {
            AnkiDeckPlacement.resolve(
                target: target,
                style: subdeckStyle,
                layout: layout,
                noteIDs: plan.usableIDs,
                profileID: profile.id,
                library: library
            )
        }
    }

    /// How a style reads in the menu: what it makes, with the first names as
    /// an example, since "first level" means nothing until it is seen.
    func title(for style: AnkiSubdeckStyle) -> String {
        guard style != .none else { return String(localized: "No Subdecks") }
        if titles.version != planVersion { titles = (planVersion, [:]) }
        if let known = titles.byStyle[style] { return known }

        let names = layout.subdecks(for: plan.usableIDs, style: style).map(\.name)
        let title: String
        if names.isEmpty {
            title = String(localized: "No Subdecks")
        } else {
            let shown = names.prefix(2).joined(separator: ", ")
            let more = names.count > 2 ? ", …" : ""
            title = String(localized: "\(names.count) Subdecks: \(shown)\(more)")
        }
        titles.byStyle[style] = title
        return title
    }

    deinit {
        try? FileManager.default.removeItem(at: previewFolder)
    }

    /// Another note type from the same package: the guess starts again.
    func switchType(to id: Int64) {
        guard id != type.id else { return }
        guard let prepared = try? Self.prepare(package, profile: profile, existing: existing, type: id) else { return }
        type = prepared.type
        notes = prepared.notes
        fields = prepared.fields
        noteIndex = Self.index(of: prepared.notes)
        layout = package.deckLayout(forNotes: prepared.notes.map(\.id))
        if !layout.styles.contains(subdeckStyle) { subdeckStyle = layout.hasSubdecks ? .firstLevel : .none }
        position = 0
        mapping = prepared.mapping
    }

    func refresh(existing: [Entry]) {
        self.existing = existing
        replan()
    }

    private static func index(of notes: [ParsedAnkiNote]) -> [Int64: Int] {
        Dictionary(notes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Works the plan out again for the latest choice, away from the window:
    /// on a deck of 50 000 notes it takes a quarter of a second (DECISIONS
    /// 80, stage 25c). Only the answer to the latest ask is taken in.
    private func replan() {
        planRequest += 1
        let request = planRequest
        isPlanning = true

        let (notes, mapping, fieldNames, profile, audio, package, existing) =
            (notes, mapping, type.fields, profile, audio, package, existing)
        Task {
            let plan = await Task.detached(priority: .userInitiated) {
                AnkiImport.plan(
                    notes: notes, mapping: mapping, fieldNames: fieldNames, profile: profile,
                    audio: audio, package: package, existing: existing
                )
            }.value
            guard request == planRequest else { return }
            self.plan = plan
            planVersion += 1
            isPlanning = false
            position = min(position, max(0, visible.count - 1))
        }
    }

    // MARK: - What the preview walks through

    var visible: [AnkiWord] {
        showsSkippedOnly ? plan.skipped : plan.words
    }

    var skippedCount: Int { plan.incomplete + plan.duplicates }

    var current: AnkiWord? { visible[safe: position] }

    var currentNote: ParsedAnkiNote? {
        guard let current else { return nil }
        return noteIndex[current.id].map { notes[$0] }
    }

    func step(_ offset: Int) {
        let count = visible.count
        guard count > 0 else { return }
        position = (position + offset + count) % count
    }

    /// Whether the deck brings recordings at all. A deck without any has
    /// nothing to choose between.
    var hasRecordings: Bool {
        Self.hasRecordings(mapping: mapping, fields: fields)
    }

    nonisolated private static func hasRecordings(mapping: AnkiMapping, fields: [AnkiFieldProfile]) -> Bool {
        !mapping.fields(for: .wordAudio).isEmpty || !mapping.fields(for: .exampleAudio).isEmpty
            || fields.contains { $0.withSound > 0.3 }
    }

    /// The word the preview shows: built from exactly what the import would
    /// write, with its sounds pointing into the package instead of the library.
    func previewEntry(for word: AnkiWord) -> Entry {
        var entry = word.previewEntry(profileID: profile.id)
        entry.id = Self.identifier(for: word.id)
        entry.audio = word.wordAudio.map { AudioClip(file: $0, source: .imported) }
        entry.exampleAudio = word.exampleAudio.map { AudioClip(file: $0, source: .imported) }
        return entry
    }

    func picture(for word: AnkiWord) -> NSImage? {
        guard let name = word.picture else { return nil }
        if let cached = previewPictures[name] { return cached }
        guard let data = package.mediaData(named: name), let image = NSImage(data: data) else { return nil }
        previewPictures[name] = image
        return image
    }

    /// Where a sound from the package can be played from: copied out once into
    /// a folder of its own, which goes when the preview does.
    func previewURL(_ name: String) -> URL? {
        if let url = previewFiles[name] { return url }
        guard let data = package.mediaData(named: name) else { return nil }
        let kind = MediaKind.sniff(data) ?? MediaKind(fileName: name)
        let url = previewFolder.appending(path: "\(previewFiles.count).\(kind.fileExtension)")
        do {
            try FileManager.default.createDirectory(at: previewFolder, withIntermediateDirectories: true)
            try data.write(to: url)
        } catch {
            return nil
        }
        previewFiles[name] = url
        return url
    }

    /// One sound straight from a field, for hearing what a field holds before
    /// deciding where it goes.
    func sound(inField index: Int) -> URL? {
        currentNote?.values[safe: index]?.sounds.first.flatMap(previewURL)
    }

    private static func identifier(for noteID: Int64) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        withUnsafeBytes(of: noteID.bigEndian) { raw in
            for (index, byte) in raw.enumerated() { bytes[8 + index] = byte }
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    // MARK: - Describing it

    /// Which slots a field can sensibly be put in, given what is in it. A field
    /// of recordings offered "Meaning" is a menu that invites a mistake.
    func choices(forField index: Int) -> [WordsSlot] {
        guard let field = fields[safe: index] else { return [.skip] }
        var slots: [WordsSlot] = []
        if field.characters > 0 { slots += [.word, .meaning, .example, .exampleTranslation, .note] }
        // Only for a field with an article or a gender in it somewhere: offered
        // for a field of sentences it would only be a way to lose them.
        if field.genders > 0 { slots.insert(.gender, at: min(1, slots.count)) }
        if field.withSound > 0 { slots += [.wordAudio, .exampleAudio] }
        if field.withPicture > 0 { slots.append(.picture) }
        return slots + [.skip]
    }

    /// Why the current note would not be imported, if it would not.
    var currentStatus: String? {
        guard let current else { return nil }
        if current.term.isEmpty { return String(localized: "Skipped: the word is empty in this note.") }
        if current.meaning.isEmpty { return String(localized: "Skipped: the meaning is empty in this note.") }
        if current.isDuplicate { return String(localized: "Skipped: already added.") }
        return nil
    }

    var recordingsDescription: String {
        let word = plan.words.contains { $0.wordAudio != nil }
        let example = plan.words.contains { $0.exampleAudio != nil }
        switch (audio, word, example) {
        case (.ourVoice, _, _):
            return String(localized: "Recordings aren’t imported. The system voice reads everything.")
        case (.deck, true, true):
            return String(localized: "Recordings: word and example.")
        case (.deck, true, false):
            return String(localized: "Recordings: word only. The system voice reads the example.")
        case (.deck, false, true):
            return String(localized: "Recordings: example only. The system voice reads the word.")
        case (.deck, false, false):
            return String(localized: "No recordings. The system voice reads everything.")
        }
    }
}
