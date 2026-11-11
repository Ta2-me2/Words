import Foundation

/// What an entry is, where it is not simply a word.
///
/// A line of dialogue somebody could not make out is studied like a word and
/// scheduled like a word, but it is not one: a game that asks for its meaning
/// among three answers gives itself away by its length, and a screen offering
/// to write it an example is offering something it has no use for. Everything
/// else — the queue, the cards, dictation — treats it as it treats any entry.
///
/// Read from a string rather than decoded as a case, so a package written by a
/// later version, with a kind this one has never heard of, still opens: an
/// unknown kind is no kind at all, which is an ordinary word.
nonisolated enum EntryKind: String, Codable, Sendable {
    case phrase
}

/// A word and what it means: the thing the learner actually adds.
///
/// The fields that will arrive later — examples, audio, an image, a gender —
/// hang off this type. The cards hang off it too, so deleting a word takes its
/// schedule with it and nothing is left behind pointing at nothing.
nonisolated struct Entry: Identifiable, Codable, Hashable, Sendable {

    var id: UUID
    var profileID: UUID

    /// The deck this word is filed under, or `nil` for the words that have not
    /// been filed anywhere. A deck is a shelf, not a container: a word with no
    /// deck is still a word in the language.
    var deckID: UUID?

    /// The word in the language being learned.
    var term: String

    /// What it means, in the language the learner already speaks.
    var meaning: String

    /// What this entry is, where it is not an ordinary word. Absent is the
    /// ordinary case and writes no key, so a library of words looks exactly as
    /// it did before phrases existed.
    var kind: EntryKind?

    /// The word's grammatical gender, where its language has one. Stored as a
    /// gender rather than as an article: the article is the language's business.
    var gender: Gender?

    /// How the word is said, written however the learner likes: IPA, the sounds
    /// spelled out in an alphabet they read, a rhyme. Free text on purpose —
    /// the languages that need this most are the ones no voice will ever read
    /// aloud, and their learners each have their own way of writing sounds down.
    var transcription: String

    /// A sentence the word is used in, and what that sentence means.
    var example: String
    var exampleTranslation: String

    /// Anything worth remembering with it: a gender, a plural, a sentence.
    var note: String

    /// A recording of the word, if it has one. Absent means the system voice
    /// reads it instead.
    var audio: AudioClip?

    /// A recording of the example sentence, if it has one. Absent means the
    /// system voice reads the example.
    var exampleAudio: AudioClip?

    /// Where the word was picked up, where anything said so. Absent is the
    /// ordinary case and writes no key: a word typed in by hand came from
    /// nowhere but the learner.
    var source: EntrySource?

    /// A photograph kept with the word and shown with it. Never at the same
    /// time as an association: see `Picture`.
    var picture: Picture?

    /// A picture the learner drew for it, if they drew one.
    var association: Association?

    /// The fields Wordy wrote and nobody has touched since (F30), in the order
    /// of `EntryField.allCases`. Absent is the ordinary case and writes no key.
    /// Set it only through `aiWritten`, which keeps the list honest.
    private(set) var aiFields: [EntryField]?

    var createdAt: Date
    var updatedAt: Date

    /// The questions asked about this word. One for now.
    var cards: [Card]

    init(
        id: UUID = UUID(),
        profileID: UUID,
        deckID: UUID? = nil,
        term: String,
        meaning: String,
        gender: Gender? = nil,
        transcription: String = "",
        example: String = "",
        exampleTranslation: String = "",
        note: String = "",
        audio: AudioClip? = nil,
        exampleAudio: AudioClip? = nil,
        picture: Picture? = nil,
        association: Association? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        cards: [Card] = [Card()],
        kind: EntryKind? = nil,
        source: EntrySource? = nil,
        aiWritten: Set<EntryField> = []
    ) {
        self.id = id
        self.profileID = profileID
        self.deckID = deckID
        self.term = term
        self.meaning = meaning
        self.kind = kind
        self.source = source
        self.gender = gender
        self.transcription = transcription
        self.example = example
        self.exampleTranslation = exampleTranslation
        self.note = note
        self.audio = audio
        self.exampleAudio = exampleAudio
        self.picture = picture
        self.association = association
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.cards = cards
        self.aiFields = nil
        self.aiWritten = aiWritten
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        profileID = try container.decode(UUID.self, forKey: .profileID)
        deckID = try container.decodeIfPresent(UUID.self, forKey: .deckID)
        term = try container.decode(String.self, forKey: .term)
        meaning = try container.decode(String.self, forKey: .meaning)
        // Through the string rather than straight into the case: one field this
        // version does not recognise must not make a whole package unreadable.
        kind = try container.decodeIfPresent(String.self, forKey: .kind).flatMap(EntryKind.init(rawValue:))
        gender = container.decodeKnown(Gender.self, forKey: .gender)
        transcription = try container.decodeIfPresent(String.self, forKey: .transcription) ?? ""
        example = try container.decodeIfPresent(String.self, forKey: .example) ?? ""
        exampleTranslation = try container.decodeIfPresent(String.self, forKey: .exampleTranslation) ?? ""
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        audio = try container.decodeIfPresent(AudioClip.self, forKey: .audio)
        exampleAudio = try container.decodeIfPresent(AudioClip.self, forKey: .exampleAudio)
        source = try container.decodeIfPresent(EntrySource.self, forKey: .source)
        picture = try container.decodeIfPresent(Picture.self, forKey: .picture)
        association = try container.decodeIfPresent(Association.self, forKey: .association)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        let stored = try container.decodeDroppingUnknown([Card].self, forKey: .cards) ?? []
        // A word with no card could never be studied, and would sit in the list
        // as something the app quietly refuses to teach.
        cards = stored.isEmpty ? [Card()] : stored
        // Read through plain strings, and forgiven if it is not even a list:
        // a mark this version cannot read must not make the word unreadable.
        aiFields = nil
        let raw = (try? container.decodeIfPresent([String].self, forKey: .aiFields)) ?? nil
        aiWritten = Set((raw ?? []).compactMap(EntryField.init(rawValue:)))
    }

    /// The fields Wordy wrote that still say what it wrote. Setting it drops
    /// duplicates and fields with nothing in them.
    var aiWritten: Set<EntryField> {
        get { Set(aiFields ?? []) }
        set {
            let kept = EntryField.allCases.filter {
                newValue.contains($0) && !text(of: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            aiFields = kept.isEmpty ? nil : kept
        }
    }

    /// A field's value as text; a gender is its raw value, nothing is "".
    func text(of field: EntryField) -> String {
        switch field {
        case .term: term
        case .meaning: meaning
        case .gender: gender?.rawValue ?? ""
        case .transcription: transcription
        case .example: example
        case .exampleTranslation: exampleTranslation
        case .note: note
        }
    }

    func isAIWritten(_ field: EntryField) -> Bool { aiWritten.contains(field) }

    /// How this word can be heard, given what the language has to read it with.
    func audioAvailability(hasVoice: Bool) -> AudioAvailability {
        if let audio { return .clip(audio.source) }
        return hasVoice ? .voice : .none
    }

    /// Every file this word owns, for taking with it when it goes.
    var mediaFiles: [String] {
        [audio?.file, exampleAudio?.file, picture?.file, association?.file].compactMap { $0 }
    }

    /// Whether there is a drawing worth showing.
    var hasAssociation: Bool {
        guard let association else { return false }
        return !association.isEmpty
    }

    /// The card the first version studies.
    var recognitionCard: Card? {
        cards.first { $0.direction == .recognition } ?? cards.first
    }

    func card(id: UUID) -> Card? {
        cards.first { $0.id == id }
    }

    /// What the language shows beside this word to say what gender it is: an
    /// article the word is said with, a short label it is only shown with, or
    /// nothing at all.
    ///
    /// Asked with the word rather than with the gender alone, because French
    /// and Italian change the article to fit what follows it.
    func genderMark(in profile: LanguageProfile) -> GenderMark? {
        guard let gender else { return nil }
        return LanguageGenders.mark(gender, before: term, language: profile.learningCode)
    }

    /// The word as it should be read: with its article, where the language has
    /// one that is said out loud. What is stored stays the bare word, so
    /// sorting and searching are not thrown by a hundred entries beginning
    /// with "die".
    ///
    /// A gender that is shown rather than said — Russian "жен." — is not in
    /// here, and that is the whole reason the mark knows which it is. Every
    /// caller of this reads the result aloud, dictates it or puts it in a
    /// game, and none of them should be saying a dictionary's abbreviation.
    func displayTerm(in profile: LanguageProfile) -> String {
        guard let mark = genderMark(in: profile), mark.isSpoken else { return term }
        return mark.phrase(with: term)
    }

    /// The article alone, for the places that draw it in its own style beside
    /// the word. `nil` where the language has no article to say.
    func articlePrefix(in profile: LanguageProfile) -> String? {
        guard let mark = genderMark(in: profile), mark.isSpoken else { return nil }
        return mark.text
    }

    /// Everything a search should look through — the source's label among it,
    /// so that typing the name of a series finds the words it left behind.
    var searchableText: String {
        [term, meaning, transcription, example, exampleTranslation, note, source?.label ?? ""]
            .joined(separator: " ")
    }

    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return searchableText.localizedCaseInsensitiveContains(trimmed)
    }
}
