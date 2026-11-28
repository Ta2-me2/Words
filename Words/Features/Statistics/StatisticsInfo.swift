import Foundation

/// What each block of Statistics is, behind its ⓘ: what is counted, how to
/// read it, and an example on numbers (DECISIONS п. 187).
enum StatisticsInfo {

    static let vocabulary = InfoNote(
        title: "Vocabulary",
        lines: [
            "Every word of this language, by how far along it is.",
            "**Not started** — added, not studied yet.",
            "**Learning** — studied, comes back the same day or the next.",
            "**In review** — learned: comes back after a wait that grows with each right answer.",
            "**Known well** — in review, and the wait has grown past 3 weeks.",
            "Below: **answers given** in reviews (practice is not counted), how many **a day** over the last month, and the share **answered right** — anything but Again."
        ],
        example: "Example: 120 words — 20 not started, 30 learning, 70 in review. 15 of those 70 wait over 3 weeks, so they are also known well."
    )

    static let remembering = InfoNote(
        title: "Remembering",
        lines: [
            "Of the learned words that came back for review, the share you still remembered — answered anything but Again.",
            "**Aimed for** — the share you chose in the language settings, under Words remembered. The waits are planned to reach it.",
            "Only scheduled reviews count. Practice and words still being learned do not."
        ],
        example: "Example: 50 words came back last week and you forgot 6 — 88% remembered against 90% aimed for. That is on target."
    )

    static let waits = InfoNote(
        title: "By how long the word waited",
        lines: [
            "The same share, split by how long each word waited since its last review.",
            "The line marks what you aim for. A green bar reaches it; an orange one falls short — waits that long are too long for you.",
            "Pale rows stand on fewer than 10 answers: too few to judge yet."
        ],
        example: "Example: 1–3 days at 95%, over 3 months at 70% — long waits are where words slip away."
    )

    static let overTime = InfoNote(
        title: "Over time",
        lines: [
            "The share remembered in each period, to see whether it is changing.",
            "**Young** — words that waited under 3 weeks. **Known** — 3 weeks or more. **All** — both together."
        ],
        example: "Example: last month 84%, last year 90% — lately it is going worse than usual."
    )

    static let declaredKnown = InfoNote(
        title: "Words you already knew",
        lines: [
            "A new word you mark Easy the first time skips learning and comes back in about a month.",
            "**Set aside on sight** — how many such words. **Not back yet** — still waiting. **Kept** — of those that came back, the share you still remembered."
        ],
        example: "Example: 40 set aside, 30 came back, 27 remembered — 90% kept: you really knew them."
    )

    static let reviews = InfoNote(
        title: "Reviews",
        lines: [
            "Answers in scheduled reviews each day over the last 30 days. Practice is not counted.",
            "Point at a bar to see the day and its number."
        ],
        example: "Example: a gap of empty days, then a tall bar — the cards waited and came due all at once."
    )

    static let comingUp = InfoNote(
        title: "Coming Up",
        lines: [
            "How many cards come due each day over the next 14 days. Cards already late are counted today.",
            "New words are not counted: how many you take each day is set in the language settings."
        ],
        example: "Example: 23 today and 12 tomorrow, then 1 or 2 a day — after two busy days it gets quiet."
    )

    static let answers = InfoNote(
        title: "Answers",
        lines: [
            "How you answered in scheduled reviews, all time.",
            "**Again** — forgotten: the word comes back soon. **Hard**, **Good**, **Easy** — remembered; the easier, the longer the next wait.",
            "Most answers are usually Good."
        ],
        example: "Example: 42 Again out of 223 — about one word in five forgotten. Many Again means the waits are too long or too many new words come at once."
    )
}
