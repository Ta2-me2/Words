import Charts
import SwiftUI

/// The report for a teacher as a PDF: A4 pages drawn by SwiftUI into a vector
/// file, so the text stays text — searchable, sharp when printed.
///
/// Page one is the last week day by day, page two the last thirty days, and
/// the pages after them every word learned in those thirty days. The colours
/// are fixed and light: paper has no dark mode.
enum StudyReportPDF {

    static let pageSize = CGSize(width: 595, height: 842)
    static let margin: CGFloat = 42
    /// Rows of learned words on one page, in each of its two columns.
    static let wordRowsPerColumn = 44

    static func data(_ report: StudyReport) -> Data? {
        let pages = pages(report)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        let info = [
            kCGPDFContextTitle: String(localized: "Study Report: \(report.profile.name)"),
            kCGPDFContextCreator: AppVersion.described,
        ] as CFDictionary
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, info)
        else { return nil }

        for (index, page) in pages.enumerated() {
            let renderer = ImageRenderer(content:
                ReportPage(report: report, number: index + 1, of: pages.count) { page }
                    .environment(\.colorScheme, .light)
            )
            renderer.proposedSize = ProposedViewSize(pageSize)
            renderer.render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
            }
        }
        context.closePDF()
        return data as Data
    }

    static func pages(_ report: StudyReport) -> [AnyView] {
        var pages: [AnyView] = [AnyView(WeekPage(report: report)), AnyView(MonthPage(report: report))]
        let perPage = wordRowsPerColumn * 2
        let words = report.learnedWords
        for start in stride(from: 0, to: words.count, by: perPage) {
            let chunk = Array(words[start ..< min(words.count, start + perPage)])
            pages.append(AnyView(WordsPage(report: report, words: chunk, isFirst: start == 0)))
        }
        return pages
    }
}

// MARK: - Look

/// The page's own colours: the same on every Mac, whatever its appearance.
private enum Ink {
    static let primary = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let secondary = Color(red: 0.43, green: 0.43, blue: 0.45)
    static let tertiary = Color(red: 0.62, green: 0.62, blue: 0.64)
    static let accent = Color(red: 0.16, green: 0.45, blue: 0.86)
    static let warning = Color(red: 0.89, green: 0.45, blue: 0.12)
    static let fill = Color(red: 0.95, green: 0.95, blue: 0.97)
    static let rule = Color(red: 0.88, green: 0.88, blue: 0.9)
}

private enum Format {
    static func duration(_ seconds: Double) -> String {
        seconds > 0 ? WeekBlock.duration(seconds) : "—"
    }

    static func count(_ value: Int) -> String { value > 0 ? value.formatted() : "—" }

    static func percent(_ recall: RecallCount) -> String {
        recall.share.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    /// With the year for a heading; without it for a row under one.
    static func span(_ period: StudyReport.Period, year: Bool = true) -> String {
        guard let first = period.first, let last = period.last else { return "" }
        guard first != last else {
            let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
            return first.formatted(year ? style.year() : style)
        }
        let style = Date.IntervalFormatStyle.interval.day().month(.abbreviated)
        return (first ..< last).formatted(year ? style.year() : style)
    }
}

/// The frame of every page: the margins, and the line at the bottom.
private struct ReportPage<Content: View>: View {
    let report: StudyReport
    let number: Int
    let of: Int
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Spacer(minLength: 12)
            HStack {
                Text("\(report.profile.name) · made with Words on \(report.madeAt.formatted(date: .long, time: .omitted))")
                Spacer()
                Text("Page \(number) of \(of)")
            }
            .font(.system(size: 8))
            .foregroundStyle(Ink.tertiary)
        }
        .padding(StudyReportPDF.margin)
        .frame(width: StudyReportPDF.pageSize.width, height: StudyReportPDF.pageSize.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Ink.primary)
        .font(.system(size: 10))
    }
}

private struct SectionTitle: View {
    let title: LocalizedStringKey
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if let detail {
                Text(detail).font(.system(size: 10)).foregroundStyle(Ink.secondary)
            }
        }
        .padding(.bottom, 8)
    }
}

/// A row of large figures, each over its label.
private struct Figures: View {
    let items: [(value: String, label: String)]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(items.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 2) {
                    Text(items[index].value)
                        .font(.system(size: items.count > 5 ? 15 : 17, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(items[index].label)
                        .font(.system(size: 8.5))
                        .foregroundStyle(Ink.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(Ink.fill, in: .rect(cornerRadius: 8))
    }
}

/// The headline figures of a period.
private func figures(_ period: StudyReport.Period, withAverage: Bool = false) -> Figures {
    var items: [(String, String)] = [
        ("\(period.studiedDays) / \(period.days.count)", String(localized: "Days studied")),
        (Format.duration(period.seconds), String(localized: "Time")),
    ]
    if withAverage {
        items.append((Format.duration(period.secondsPerStudiedDay), String(localized: "Per study day")))
    }
    items += [
        (period.learned.formatted(), String(localized: "Words learned")),
        (period.answers.formatted(), String(localized: "Reviews")),
        (Format.percent(period.recall), String(localized: "Remembered")),
    ]
    return Figures(items: items)
}

/// A thin bar of a share, on its track.
private struct ShareBar: View {
    let share: Double
    var fill: Color = Ink.accent

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Ink.fill)
                if share > 0 {
                    Capsule().fill(fill).frame(width: max(2, geometry.size.width * min(1, share)))
                }
            }
        }
        .frame(height: 5)
    }
}

/// A table: the heading row, then rows ruled apart.
private struct Table<Row: View>: View {
    let columns: [(title: String, width: CGFloat?)]
    let count: Int
    @ViewBuilder var row: (Int) -> Row

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(columns.indices, id: \.self) { index in
                    cell(Text(columns[index].title), width: columns[index].width, index: index)
                }
            }
            .font(.system(size: 8.5, weight: .medium))
            .foregroundStyle(Ink.secondary)
            .padding(.bottom, 5)
            Rectangle().fill(Ink.rule).frame(height: 0.75)
            ForEach(0 ..< count, id: \.self) { index in
                row(index)
                    .padding(.vertical, 5)
                Rectangle().fill(Ink.rule).frame(height: 0.75)
            }
        }
    }

    @ViewBuilder
    private func cell(_ text: Text, width: CGFloat?, index: Int) -> some View {
        if let width {
            text.frame(width: width, alignment: index == 0 ? .leading : .trailing)
        } else {
            text.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Cell: View {
    let text: String
    var width: CGFloat?
    var leading = false
    var muted = false

    var body: some View {
        let label = Text(text).monospacedDigit().foregroundStyle(muted ? Ink.tertiary : Ink.primary).lineLimit(1)
        if let width {
            label.frame(width: width, alignment: leading ? .leading : .trailing)
        } else {
            label.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Words in two columns: the word, then what it means, then a note.
private struct WordColumns: View {
    let words: [StudyReport.Word]
    let rows: Int
    let note: (StudyReport.Word) -> String?

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            column(Array(words.prefix(rows)))
            column(Array(words.dropFirst(rows)))
        }
    }

    private func column(_ words: [StudyReport.Word]) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            ForEach(words) { word in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(word.term).fontWeight(.medium).lineLimit(1).layoutPriority(1)
                    Text(word.meaning.replacingOccurrences(of: "\n", with: "; "))
                        .foregroundStyle(Ink.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    if let note = note(word) {
                        Text(note).font(.system(size: 8.5)).foregroundStyle(Ink.tertiary).monospacedDigit()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - Page one: the week

private struct WeekPage: View {
    let report: StudyReport

    /// Words of the week shown here; the rest are on the last pages.
    private static let wordRows = 9

    var body: some View {
        let week = report.week
        VStack(alignment: .leading, spacing: 22) {
            header
            vocabulary
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Last 7 Days", detail: Format.span(week))
                figures(week)
                days(week)
            }
            learned
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Study Report").font(.system(size: 22, weight: .bold))
            Text("\(report.profile.flag) \(report.profile.name) · \(report.profile.languagePair)")
                .font(.system(size: 11))
                .foregroundStyle(Ink.secondary)
        }
    }

    private var vocabulary: some View {
        let summary = report.vocabulary
        let parts: [(Int, String, Double)] = [
            (summary.mature, String(localized: "Known well"), 1),
            (max(0, summary.known - summary.mature), String(localized: "In review"), 0.6),
            (summary.learning, String(localized: "Learning"), 0.35),
            (summary.newWords, String(localized: "Not started"), 0.14),
        ]
        let total = max(1, parts.reduce(0) { $0 + $1.0 })
        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Vocabulary Now", detail: String(localized: "\(summary.words) words in all"))
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(parts.indices, id: \.self) { index in
                        if parts[index].0 > 0 {
                            Rectangle()
                                .fill(Ink.accent.opacity(parts[index].2))
                                .frame(width: max(2, geometry.size.width * Double(parts[index].0) / Double(total) - 2))
                        }
                    }
                }
            }
            .frame(height: 8)
            .clipShape(.rect(cornerRadius: 3))
            HStack(spacing: 18) {
                ForEach(parts.indices, id: \.self) { index in
                    HStack(spacing: 5) {
                        Circle().fill(Ink.accent.opacity(parts[index].2)).frame(width: 7, height: 7)
                        Text("\(parts[index].1): \(parts[index].0)")
                    }
                }
            }
            .font(.system(size: 9))
            .foregroundStyle(Ink.secondary)
        }
    }

    private func days(_ week: StudyReport.Period) -> some View {
        let longest = max(60, week.days.map(\.seconds).max() ?? 0)
        return Table(
            columns: [
                (String(localized: "Day"), 92), (String(localized: "Time"), nil),
                (String(localized: "Words learned"), 70), (String(localized: "Reviews"), 60),
                (String(localized: "Remembered"), 66),
            ],
            count: week.days.count
        ) { index in
            let day = week.days[index]
            HStack(spacing: 8) {
                Cell(text: Format.day(day.date), width: 92, leading: true, muted: !day.isStudied)
                HStack(spacing: 8) {
                    Text(day.isStudied ? Format.duration(day.seconds) : String(localized: "No study"))
                        .monospacedDigit()
                        .foregroundStyle(day.isStudied ? Ink.primary : Ink.tertiary)
                        .frame(width: 70, alignment: .leading)
                    ShareBar(share: day.seconds / longest)
                }
                .frame(maxWidth: .infinity)
                Cell(text: Format.count(day.learned), width: 70, muted: day.learned == 0)
                Cell(text: Format.count(day.answers), width: 60, muted: day.answers == 0)
                Cell(text: Format.percent(day.recall), width: 66, muted: day.recall.total == 0)
            }
        }
    }

    @ViewBuilder
    private var learned: some View {
        let words = report.learnedThisWeek
        if !words.isEmpty {
            let shown = Array(words.prefix(Self.wordRows * 2))
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: "Words Learned This Week", detail: "\(words.count)")
                WordColumns(words: shown, rows: Self.wordRows) { _ in nil }
                if words.count > shown.count {
                    Text("And \(words.count - shown.count) more: all the words of the last 30 days are at the end.")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Ink.secondary)
                        .padding(.top, 2)
                }
            }
        }
    }
}

// MARK: - Page two: the month

private struct MonthPage: View {
    let report: StudyReport

    private static let hardRows = 6

    var body: some View {
        let month = report.month
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Last 30 Days", detail: Format.span(month))
                figures(month, withAverage: true)
                chart(month)
            }
            weeks
            activities
            hard
            glossary
        }
    }

    private func chart(_ month: StudyReport.Period) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Minutes a day").font(.system(size: 8.5)).foregroundStyle(Ink.secondary)
            Chart(month.days) { day in
                BarMark(
                    x: .value("Day", day.date, unit: .day), // not UI: chart value label, never shown
                    y: .value("Minutes", day.seconds / 60) // not UI: chart value label, never shown
                )
                .foregroundStyle(Ink.accent)
                .cornerRadius(1.5)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine().foregroundStyle(Ink.rule)
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .foregroundStyle(Ink.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Ink.rule)
                    AxisValueLabel().foregroundStyle(Ink.secondary)
                }
            }
            .frame(height: 110)
        }
    }

    private var weeks: some View {
        let weeks = report.monthWeeks
        return VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: "Week by Week")
            Table(
                columns: [
                    (String(localized: "Week"), 120), (String(localized: "Days studied"), nil),
                    (String(localized: "Time"), 70), (String(localized: "Words learned"), 70),
                    (String(localized: "Reviews"), 60), (String(localized: "Remembered"), 66),
                ],
                count: weeks.count
            ) { index in
                let week = weeks[index]
                HStack(spacing: 8) {
                    Cell(text: Format.span(week, year: false), width: 120, leading: true)
                    Cell(text: "\(week.studiedDays) / \(week.days.count)", muted: week.studiedDays == 0)
                    Cell(text: Format.duration(week.seconds), width: 70, muted: week.seconds == 0)
                    Cell(text: Format.count(week.learned), width: 70, muted: week.learned == 0)
                    Cell(text: Format.count(week.answers), width: 60, muted: week.answers == 0)
                    Cell(text: Format.percent(week.recall), width: 66, muted: week.recall.total == 0)
                }
            }
        }
    }

    @ViewBuilder
    private var activities: some View {
        let sources = report.month.sources
        if !sources.isEmpty {
            let total = max(1, report.month.seconds)
            let week = report.week.spent
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle(title: "What the Time Went On")
                Table(
                    columns: [
                        (String(localized: "Activity"), 130), ("", nil),
                        (String(localized: "Last 7 days"), 80), (String(localized: "Last 30 days"), 80),
                    ],
                    count: sources.count
                ) { index in
                    let item = sources[index]
                    HStack(spacing: 8) {
                        Cell(text: item.source.title, width: 130, leading: true)
                        ShareBar(share: item.seconds / total).frame(maxWidth: .infinity)
                        Cell(text: Format.duration(week[item.source] ?? 0), width: 80)
                        Cell(text: Format.duration(item.seconds), width: 80)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var hard: some View {
        let words = report.hardWords
        if !words.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: "Hardest Words", detail: String(localized: "forgotten most often in these 30 days"))
                WordColumns(words: Array(words.prefix(Self.hardRows * 2)), rows: Self.hardRows) {
                    String(localized: "×\($0.forgotten)")
                }
            }
        }
    }

    private var glossary: some View {
        let target = Int((report.profile.desiredRetention * 100).rounded())
        return VStack(alignment: .leading, spacing: 3) {
            Text("**Time**: everything done in the app: flashcards, extra practice and the word games.")
            Text("**Words learned**: new words that passed their first steps and went on to regular review.")
            Text("**Reviews**: flashcard answers, extra practice not included.")
            Text("**Remembered**: of the words that came back for review after a break, the share still known. The schedule aims at \(target)%.")
        }
        .font(.system(size: 8.5))
        .foregroundStyle(Ink.secondary)
        .padding(.top, 4)
    }
}

// MARK: - The last pages: every word learned

private struct WordsPage: View {
    let report: StudyReport
    let words: [StudyReport.Word]
    let isFirst: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isFirst {
                SectionTitle(title: "Words Learned in the Last 30 Days", detail: "\(report.learnedWords.count)")
            } else {
                SectionTitle(title: "Words Learned in the Last 30 Days (continued)")
            }
            WordColumns(words: words, rows: StudyReportPDF.wordRowsPerColumn) {
                $0.date.map { $0.formatted(.dateTime.day().month(.abbreviated)) }
            }
        }
    }
}
