import SwiftUI

/// An answer typed out as it arrives (F48): letter by letter at a quick,
/// steady pace that speeds up rather than fall behind, the newest letters
/// fading in. A message read again later appears whole, and so does
/// everything under Reduce Motion.
struct TypedText: View {
    let text: String
    /// More of it may still come: it is typed. False for a message that was
    /// already complete when it appeared.
    let isArriving: Bool
    /// The colour the text is drawn in, which the fading letters take.
    var color: Color = Palette.primaryText

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the typing has got to (`TypingPace`); nil while the text is shown whole.
    @State private var head: Double?
    @State private var formatted = AttributedString()
    @State private var lastTick: Date?

    var body: some View {
        TimelineView(.animation(paused: !isTyping)) { context in
            Text(visible)
                .onChange(of: context.date) { _, now in tick(now) }
        }
        .onAppear {
            formatted = Self.formatted(text)
            head = isArriving && !reduceMotion ? 0 : nil
        }
        .onChange(of: text) { formatted = Self.formatted(text) }
        .onChange(of: reduceMotion) { if reduceMotion { head = nil } }
    }

    private var total: Int { formatted.characters.count }

    private var isTyping: Bool {
        guard let head else { return false }
        return head < TypingPace.end(of: total)
    }

    private func tick(_ now: Date) {
        guard let head else { return }
        let seconds = lastTick.map { min(0.1, now.timeIntervalSince($0)) } ?? 0
        lastTick = now
        let next = TypingPace.advance(head: head, total: total, seconds: seconds, isArriving: isArriving)
        // Typed to the end of an answer that is complete: from now on it is
        // shown whole, and nothing is worked out per frame.
        self.head = next >= TypingPace.end(of: total) && !isArriving ? nil : next
        if self.head == nil || next >= TypingPace.end(of: total) { lastTick = nil }
    }

    /// The letters typed so far, the newest still fading in.
    private var visible: AttributedString {
        guard let head else { return formatted }
        let shown = TypingPace.shown(head: head, total: total)
        let characters = formatted.characters
        let end = characters.index(characters.startIndex, offsetBy: shown)
        var result = AttributedString(formatted[formatted.startIndex..<end])
        var index = result.characters.index(result.characters.startIndex, offsetBy: max(0, shown - TypingPace.fadeLength))
        var offset = max(0, shown - TypingPace.fadeLength)
        while index < result.characters.endIndex {
            let next = result.characters.index(after: index)
            let opacity = TypingPace.opacity(of: offset, head: head)
            if opacity < 1 { result[index..<next].foregroundColor = color.opacity(opacity) }
            index = next
            offset += 1
        }
        return result
    }

    /// The model writes Markdown — bold words, italic sentences, lists. The
    /// inline part is drawn; line breaks are kept as they came.
    static func formatted(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
