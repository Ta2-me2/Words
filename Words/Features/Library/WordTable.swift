import AppKit
import SwiftUI

/// The vocabulary table, drawn by AppKit.
///
/// A SwiftUI `Table` gives every cell a hosting view of its own and measures
/// every row it shows. At a few hundred words that was the whole cost of the
/// Library: scrolling spent half its time re-measuring rows that are all one
/// line tall, every row scrolled past kept seven hosting views alive, and
/// leaving the screen afterwards took seconds to take them down again — each
/// one removing itself from observers the window keeps in a single list. A
/// table of plain cells, of one fixed height, reused as they scroll out of
/// sight, costs the same at ten words and at ten thousand.
struct WordTable: NSViewRepresentable {
    let rows: [WordRow]
    @Binding var selection: Set<UUID>
    @Binding var sort: WordSort

    /// The time the Due column is said against. Only the rows on screen are
    /// redrawn when it moves on.
    let now: Date

    /// The word being spoken, whose speaker is drawn filled.
    let speakingID: UUID?
    /// Whether it is that word's example being heard.
    let speakingExample: Bool

    let play: (UUID) -> Void
    let playExample: (UUID) -> Void
    let open: (UUID) -> Void
    let delete: (Set<UUID>) -> Void

    /// The menu for the rows a right click is about: the selection when the
    /// click was inside it, the clicked row when it was not, nothing when it
    /// was below the rows.
    let menu: (Set<UUID>) -> [NSMenuItem]

    static let rowHeight: CGFloat = 24

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = WordTableView()
        table.style = .inset
        table.rowHeight = Self.rowHeight
        table.usesAutomaticRowHeights = false
        table.usesAlternatingRowBackgroundColors = false
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        for column in WordColumn.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = column.title
            let (minimum, ideal) = Self.widths(column)
            tableColumn.minWidth = minimum
            tableColumn.width = ideal
            tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: true)
            table.addTableColumn(tableColumn)
        }

        // Before the delegate is set, so that showing the order does not read
        // as choosing it.
        table.sortDescriptors = [NSSortDescriptor(key: sort.column.rawValue, ascending: sort.ascending)]

        let coordinator = context.coordinator
        coordinator.table = table
        coordinator.rows = rows
        coordinator.speakingID = speakingID
        coordinator.speakingExample = speakingExample
        coordinator.now = now
        table.dataSource = coordinator
        table.delegate = coordinator
        table.target = coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked(_:))
        table.onDelete = { [weak coordinator] in coordinator?.deleteSelection() }

        let contextMenu = NSMenu()
        contextMenu.delegate = coordinator
        table.menu = contextMenu

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        coordinator.showSelection()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let table = coordinator.table else { return }

        if coordinator.rows != rows {
            let previousCount = coordinator.rows.count
            coordinator.rows = rows
            coordinator.speakingID = speakingID
            coordinator.speakingExample = speakingExample
            coordinator.now = now
            coordinator.isUpdating = true
            coordinator.reloadShown(previousCount: previousCount)
            coordinator.isUpdating = false
        } else {
            if coordinator.speakingID != speakingID || coordinator.speakingExample != speakingExample {
                let changed = [coordinator.speakingID, speakingID].compactMap { $0 }
                coordinator.speakingID = speakingID
                coordinator.speakingExample = speakingExample
                coordinator.reloadAudio(for: changed)
            }
            if coordinator.now != now {
                coordinator.now = now
                coordinator.reloadVisibleDue()
            }
        }

        let current = NSSortDescriptor(key: sort.column.rawValue, ascending: sort.ascending)
        if table.sortDescriptors.first?.key != current.key || table.sortDescriptors.first?.ascending != current.ascending {
            coordinator.isUpdating = true
            table.sortDescriptors = [current]
            coordinator.isUpdating = false
        }

        coordinator.showSelection()
    }

    private static func widths(_ column: WordColumn) -> (CGFloat, CGFloat) {
        switch column {
        case .word: (120, 200)
        case .meaning: (140, 240)
        case .deck: (80, 120)
        case .audio: (52, 60)
        case .drawing: (56, 64)
        case .stage: (100, 120)
        case .due: (90, 120)
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var parent: WordTable
        weak var table: WordTableView?
        var rows: [WordRow] = []
        var speakingID: UUID?
        var speakingExample = false
        var now = Date.now

        /// Set while the table is being brought into line with SwiftUI, so that
        /// the callbacks this causes are not taken for the learner's doing.
        var isUpdating = false

        init(_ parent: WordTable) {
            self.parent = parent
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let identifier = tableColumn?.identifier,
                  let column = WordColumn(rawValue: identifier.rawValue),
                  rows.indices.contains(row)
            else { return nil }

            let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? WordCell
                ?? WordCell(column: column, target: self, action: #selector(playClicked(_:)),
                            exampleAction: #selector(exampleClicked(_:)))
            cell.identifier = identifier
            let isSpeaking = rows[row].id == speakingID
            cell.show(rows[row], isSpeaking: isSpeaking && !speakingExample, isSpeakingExample: isSpeaking && speakingExample, now: now)
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdating, let table else { return }
            let chosen = Set(table.selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0].id : nil })
            if chosen != parent.selection { parent.selection = chosen }
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isUpdating,
                  let first = tableView.sortDescriptors.first,
                  let key = first.key,
                  let column = WordColumn(rawValue: key)
            else { return }
            let chosen = WordSort(column: column, ascending: first.ascending)
            if chosen != parent.sort { parent.sort = chosen }
        }

        /// Selects the rows SwiftUI says are selected, by identity: after a
        /// search or a new order the same words are on different lines.
        func showSelection() {
            guard let table else { return }
            var indexes = IndexSet()
            if !parent.selection.isEmpty {
                for (index, row) in rows.enumerated() where parent.selection.contains(row.id) {
                    indexes.insert(index)
                }
            }
            guard indexes != table.selectedRowIndexes else { return }
            isUpdating = true
            table.selectRowIndexes(indexes, byExtendingSelection: false)
            isUpdating = false
        }

        /// New rows, drawn into the cells already on screen.
        ///
        /// `reloadData` throws every row view away and builds them again; on a
        /// letter typed into the search that was most of the time the letter
        /// cost (stage 25c). Only the rows the table has views for — on screen
        /// and the few it prepares around them — are asked again, and their
        /// cells are reused; the rest are asked for when they scroll in.
        func reloadShown(previousCount: Int) {
            guard let table else { return }
            if rows.count != previousCount { table.noteNumberOfRowsChanged() }
            let shown = table.rows(in: table.visibleRect.union(table.preparedContentRect))
            let end = min(shown.location + shown.length, rows.count)
            guard shown.location < end else { return }
            table.reloadData(
                forRowIndexes: IndexSet(integersIn: shown.location..<end),
                columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns)
            )
        }

        /// The Due column of the rows on screen, said again against the time
        /// that has just moved on. The rest are said when they scroll in.
        func reloadVisibleDue() {
            guard let table,
                  let column = table.tableColumns.firstIndex(where: { $0.identifier.rawValue == WordColumn.due.rawValue })
            else { return }
            let visible = table.rows(in: table.visibleRect)
            guard visible.length > 0 else { return }
            table.reloadData(forRowIndexes: IndexSet(integersIn: visible.location..<(visible.location + visible.length)), columnIndexes: IndexSet(integer: column))
        }

        func reloadAudio(for ids: [UUID]) {
            guard let table,
                  let column = table.tableColumns.firstIndex(where: { $0.identifier.rawValue == WordColumn.audio.rawValue })
            else { return }
            let indexes = IndexSet(rows.indices.filter { ids.contains(rows[$0].id) })
            table.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(integer: column))
        }

        @objc func playClicked(_ sender: NSButton) {
            guard let table else { return }
            let row = table.row(for: sender)
            guard rows.indices.contains(row) else { return }
            parent.play(rows[row].id)
        }

        @objc func exampleClicked(_ sender: NSButton) {
            guard let table else { return }
            let row = table.row(for: sender)
            guard rows.indices.contains(row) else { return }
            parent.playExample(rows[row].id)
        }

        @objc func doubleClicked(_ sender: Any?) {
            guard let table, rows.indices.contains(table.clickedRow) else { return }
            parent.open(rows[table.clickedRow].id)
        }

        func deleteSelection() {
            guard !parent.selection.isEmpty else { return }
            parent.delete(parent.selection)
        }

        // MARK: The context menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table else { return }

            let clicked = table.clickedRow
            let ids: Set<UUID>
            if rows.indices.contains(clicked) {
                ids = table.selectedRowIndexes.contains(clicked)
                    ? parent.selection
                    : [rows[clicked].id]
            } else {
                ids = []
            }

            for item in parent.menu(ids) {
                menu.addItem(item)
            }
        }
    }
}

/// The table itself, which also answers the Delete key.
final class WordTableView: NSTableView {
    var onDelete: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        // Delete and Forward Delete, as a table of files answers them.
        if event.keyCode == 51 || event.keyCode == 117, !selectedRowIndexes.isEmpty {
            onDelete()
        } else {
            super.keyDown(with: event)
        }
    }

    @objc func delete(_ sender: Any?) {
        onDelete()
    }
}

/// One cell of the vocabulary table. Built once per column kind and then only
/// refilled as it is reused.
final class WordCell: NSTableCellView {
    private let column: WordColumn

    private let primary = NSTextField(labelWithString: "")
    private let secondary = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let button = NSButton()
    private let exampleButton = NSButton()

    /// What the icon is drawn in when the row is not selected.
    private var iconColor: NSColor = .secondaryLabelColor

    init(column: WordColumn, target: AnyObject, action: Selector, exampleAction: Selector) {
        self.column = column
        super.init(frame: .zero)

        for label in [primary, secondary] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            label.cell?.truncatesLastVisibleLine = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.translatesAutoresizingMaskIntoConstraints = false
        }
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown
        button.translatesAutoresizingMaskIntoConstraints = false

        switch column {
        case .word:
            // The article in grey, then the word in a heavier weight.
            secondary.textColor = .secondaryLabelColor
            secondary.setContentCompressionResistancePriority(.required, for: .horizontal)
            secondary.setContentHuggingPriority(.required, for: .horizontal)
            primary.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            let stack = NSStackView(views: [secondary, primary])
            stack.orientation = .horizontal
            stack.spacing = Self.markGap
            stack.translatesAutoresizingMaskIntoConstraints = false
            wordStack = stack
            addSubview(stack)
            pin(stack)

        case .meaning, .deck, .due:
            if column == .deck { primary.textColor = .secondaryLabelColor }
            if column == .due {
                primary.textColor = .secondaryLabelColor
                primary.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            }
            addSubview(primary)
            pin(primary)
            textField = primary

        case .audio:
            // The word, then its example sentence.
            for (control, selector) in [(button, action), (exampleButton, exampleAction)] {
                control.translatesAutoresizingMaskIntoConstraints = false
                control.isBordered = false
                control.bezelStyle = .regularSquare
                control.imagePosition = .imageOnly
                control.contentTintColor = .secondaryLabelColor
                control.target = target
                control.action = selector
                addSubview(control)
                NSLayoutConstraint.activate([
                    control.centerYAnchor.constraint(equalTo: centerYAnchor),
                    control.widthAnchor.constraint(equalToConstant: 22),
                    control.heightAnchor.constraint(equalToConstant: 18),
                ])
            }
            NSLayoutConstraint.activate([
                button.leadingAnchor.constraint(equalTo: leadingAnchor),
                exampleButton.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 2),
            ])
            primary.stringValue = "—"
            primary.textColor = .tertiaryLabelColor
            addSubview(primary)
            pin(primary)

        case .drawing:
            addSubview(icon)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
                icon.centerYAnchor.constraint(equalTo: centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 18),
                icon.heightAnchor.constraint(equalToConstant: 16),
            ])

        case .stage:
            primary.textColor = .secondaryLabelColor
            let stack = NSStackView(views: [icon, primary])
            stack.orientation = .horizontal
            stack.spacing = 5
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            pin(stack)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("Not built from an archive.")
    }

    /// Held so the gap between the mark and the word can change per row.
    private var wordStack: NSStackView?

    private static let markGap: CGFloat = 4

    private func pin(_ view: NSView) {
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            view.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    func show(_ row: WordRow, isSpeaking: Bool, isSpeakingExample: Bool = false, now: Date) {
        switch column {
        case .word:
            secondary.stringValue = row.mark
            secondary.isHidden = row.mark.isEmpty
            // An elided article is part of the word it stands in front of, so
            // the gap between the two labels closes: "l'eau", not "l' eau".
            wordStack?.spacing = row.markJoins ? 0 : Self.markGap
            // An Arabic word belongs at the right-hand edge of its column with
            // its mark after it. Setting the direction on the cell flips the
            // leading edge the stack is pinned to as well as the order of the
            // two labels inside it, so one line does both.
            let direction: NSUserInterfaceLayoutDirection = row.readsRightToLeft ? .rightToLeft : .leftToRight
            userInterfaceLayoutDirection = direction
            wordStack?.userInterfaceLayoutDirection = direction
            primary.alignment = row.readsRightToLeft ? .right : .left
            secondary.alignment = primary.alignment
            primary.stringValue = row.term
            toolTip = row.markedTerm

        case .meaning:
            primary.stringValue = row.meaning
            toolTip = row.meaning

        case .deck:
            primary.stringValue = row.deckName.isEmpty ? "—" : row.deckName
            toolTip = nil

        case .due:
            primary.stringValue = row.dueText(now: now)
            toolTip = nil

        case .audio:
            let audible: Bool
            if case .none = row.audio { audible = false } else { audible = true }
            button.isHidden = !audible
            exampleButton.isHidden = !row.exampleAudible
            primary.isHidden = audible || row.exampleAudible
            let symbol = isSpeaking ? "speaker.wave.2.fill" : (row.audio.hasClip ? "waveform" : "speaker.wave.2")
            button.image = Self.symbol(symbol, description: row.audio.hasClip ? String(localized: "Play recording") : String(localized: "Listen"))
            toolTip = switch row.audio {
            case .clip(.recorded): String(localized: "Your recording. Click to play.")
            case .clip(.imported): String(localized: "Imported recording. Click to play.")
            case .voice: String(localized: "No recording. Click to hear the system voice.")
            case .none: nil
            }
            // The sentence itself on the example's button: what is about to
            // be heard, readable without opening the word.
            exampleButton.image = Self.symbol(isSpeakingExample ? "text.bubble.fill" : "text.bubble",
                                              description: String(localized: "Listen to the example"))
            exampleButton.toolTip = switch (row.example.isEmpty, row.exampleHasClip) {
            case (false, true): String(localized: "“\(row.example)”\nRecording of the example. Click to play.")
            case (false, false): String(localized: "“\(row.example)”\nClick to hear the example.")
            case (true, _): String(localized: "Recording of the example. Click to play.")
            }
            button.toolTip = toolTip
            toolTip = nil

        case .drawing:
            let symbol = row.hasPicture ? "photo" : (row.hasAssociation ? "lightbulb.fill" : "lightbulb")
            icon.image = Self.symbol(symbol, description: nil)
            iconColor = row.hasPicture || row.hasAssociation ? .secondaryLabelColor : .tertiaryLabelColor
            toolTip = row.hasPicture
                ? String(localized: "Has a photo")
                : (row.hasAssociation ? String(localized: "Has a drawing") : String(localized: "No drawing"))

        case .stage:
            icon.image = Self.symbol(row.stageSymbol, description: nil)
            iconColor = .secondaryLabelColor
            primary.stringValue = row.stageTitle
            toolTip = nil
        }
        applyColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    /// A selected row is filled with the accent colour, and grey on it is
    /// unreadable: everything drawn in the row turns to the colour text takes
    /// on a selection, as the system's own tables do.
    private func applyColors() {
        let selected = backgroundStyle == .emphasized
        icon.contentTintColor = selected ? .alternateSelectedControlTextColor : iconColor
        button.contentTintColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
        exampleButton.contentTintColor = button.contentTintColor
    }

    private static var symbols: [String: NSImage] = [:]

    private static func symbol(_ name: String, description: String?) -> NSImage? {
        if let cached = symbols[name] { return cached }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(.init(pointSize: NSFont.systemFontSize, weight: .regular, scale: .small))
        symbols[name] = image
        return image
    }
}
