import SwiftUI

/// ‹ › beside a block's title: further into what the block shows, and back.
/// Left is always earlier in time.
struct PageArrows: View {
    let earlier: LocalizedStringResource
    let later: LocalizedStringResource
    var hasEarlier: Bool
    var hasLater: Bool
    /// Towards earlier (-1) or later (1).
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            arrow("chevron.left", earlier, hasEarlier) { move(-1) }
            arrow("chevron.right", later, hasLater) { move(1) }
        }
    }

    private func arrow(_ symbol: String, _ title: LocalizedStringResource, _ isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(width: 14, height: 14)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(!isEnabled)
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}

/// "30 Nov – 6 Dec", as the reader's own language writes a stretch of days.
enum DaySpan {
    static func text(_ first: Date, _ last: Date) -> String {
        guard !Calendar.current.isDate(first, inSameDayAs: last) else {
            return first.formatted(.dateTime.day().month(.abbreviated))
        }
        let sameYear = Calendar.current.component(.year, from: first) == Calendar.current.component(.year, from: .now)
            && Calendar.current.component(.year, from: last) == Calendar.current.component(.year, from: .now)
        let style = Date.IntervalFormatStyle.interval.day().month(.abbreviated)
        return (first..<last).formatted(sameYear ? style : style.year())
    }
}
