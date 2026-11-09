import Foundation

/// One audio file lined up against the word it belongs to.
nonisolated struct AudioMatch: Identifiable, Hashable, Sendable {
    var id = UUID()
    var filename: String
    var entryID: UUID
    var term: String
    /// Whether the word already has a clip that this one would replace.
    var replacesExisting: Bool
}

/// What matching a folder of recordings against a vocabulary would do.
nonisolated struct AudioMatchPlan: Hashable, Sendable {
    var matches: [AudioMatch] = []
    var unmatched: [String] = []
    /// Files for a word another file in the pile already covers.
    var duplicates: [String] = []

    var isEmpty: Bool { matches.isEmpty && unmatched.isEmpty && duplicates.isEmpty }
}

/// Lining up a pile of audio files with the words they were recorded for.
///
/// By filename, because that is what people actually have: a folder of
/// `Mutter.m4a`, `der Berg.mp3`, `Straße.wav`. No manifest, no naming rules to
/// read first — and anything that does not line up is reported rather than
/// guessed at.
nonisolated enum AudioMatcher {

    static func plan(filenames: [String], entries: [Entry], language: String) -> AudioMatchPlan {
        var byKey: [String: Entry] = [:]
        for entry in entries {
            byKey[key(entry.term)] = entry
        }

        var plan = AudioMatchPlan()
        // One recording a word: where it sits in `plan.matches`, and whether
        // its file is named exactly as the word is.
        var slot: [UUID: (index: Int, exact: Bool)] = [:]

        for filename in filenames {
            let stem = (filename as NSString).deletingPathExtension
            // A file named the way the word is written down, article and all.
            let (bare, _) = LanguageGenders.split(term: stem, language: language)

            let exactEntry = byKey[key(stem)]
            if let entry = exactEntry ?? byKey[key(bare)] {
                let exact = exactEntry != nil
                let match = AudioMatch(
                    filename: filename,
                    entryID: entry.id,
                    term: entry.term,
                    replacesExisting: entry.audio != nil
                )
                if let taken = slot[entry.id] {
                    // The name that is the whole word beats one that only is
                    // once its article is off; between equals, the first.
                    if exact, !taken.exact {
                        plan.duplicates.append(plan.matches[taken.index].filename)
                        plan.matches[taken.index].filename = filename
                        slot[entry.id] = (taken.index, true)
                    } else {
                        plan.duplicates.append(filename)
                    }
                } else {
                    slot[entry.id] = (plan.matches.count, exact)
                    plan.matches.append(match)
                }
            } else {
                plan.unmatched.append(filename)
            }
        }

        return plan
    }

    /// Words are the same word whatever the case, and whatever a file system
    /// did to the accents on the way.
    static func key(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// The same file given twice — a folder and a file from it, or one folder
    /// chosen twice — counts once.
    static func unique(_ files: [URL]) -> [URL] {
        var seen: Set<String> = []
        return files.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    /// Which file goes to which word: one file a word, the first of a name.
    static func pairs(_ plan: AudioMatchPlan, files: [URL]) -> [(url: URL, entryID: UUID)] {
        let byName = Dictionary(files.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        return plan.matches.compactMap { match in
            byName[match.filename].map { ($0, match.entryID) }
        }
    }
}
