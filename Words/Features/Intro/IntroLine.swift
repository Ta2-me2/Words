import SwiftUI

/// One line of Wordy's in the introduction, typed out (F50): the title at the
/// pace of somebody saying it, then the detail, a soft tick for each letter.
///
/// The whole text is laid out from the first frame and the letters not yet
/// typed are clear, so the cloud round it is its final size at once and
/// nothing jumps as the line grows. Under Reduce Motion it is all there at once.
struct IntroLine: View {
    let title: String
    let detail: String
    var size: CGFloat = 30
    /// Called with true when the typing starts and false when it is done.
    var onTyping: (Bool) -> Void = { _ in }
    /// Called once, when the last letter is shown.
    var onDone: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began: Date?
    @State private var done = false
    @State private var lastShown = 0

    private var titleLetters: [Character] { Array(title) }
    private var detailLetters: [Character] { Array(detail) }

    var body: some View {
        TimelineView(.animation(paused: done || began == nil)) { context in
            let shown = counts(at: context.date)
            VStack(spacing: 6) {
                Text(partly(titleLetters, shown.title, colour: Palette.primaryText))
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                Text(partly(detailLetters, shown.detail, colour: Palette.secondaryText))
                    .font(size < 25 ? .callout : .title3)
            }
            .onChange(of: shown.title + shown.detail) { _, now in advanced(to: now) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: detail.isEmpty ? title : title + "\n" + detail))
        .onAppear(perform: start)
    }

    private func counts(at date: Date) -> (title: Int, detail: Int) {
        guard !done, let began else { return (titleLetters.count, detailLetters.count) }
        return IntroTyping.shown(title: titleLetters.count, detail: detailLetters.count,
                                 at: date.timeIntervalSince(began))
    }

    private func start() {
        if reduceMotion {
            done = true
            onDone()
            return
        }
        began = Date()
        onTyping(true)
    }

    private func advanced(to now: Int) {
        guard !done else { return }
        if now > lastShown {
            let letters = titleLetters + detailLetters
            if letters.indices.contains(now - 1), !letters[now - 1].isWhitespace { IntroSound.shared.tick() }
            lastShown = now
        }
        if now >= titleLetters.count + detailLetters.count {
            done = true
            onTyping(false)
            onDone()
        }
    }

    /// The first `count` letters in `colour`, the rest there but clear.
    private func partly(_ letters: [Character], _ count: Int, colour: Color) -> AttributedString {
        var seen = AttributedString(String(letters.prefix(count)))
        seen.foregroundColor = colour
        var unseen = AttributedString(String(letters.dropFirst(count)))
        unseen.foregroundColor = .clear
        return seen + unseen
    }
}
