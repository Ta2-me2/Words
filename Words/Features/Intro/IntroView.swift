import SwiftUI

/// The first thing anybody sees.
///
/// One scene, and one Wordy: created once at the top, it only moves — to the
/// middle to be talked to, up and small to sit over the live card, back to the
/// middle to turn into the logo. Everything it says is in a bubble pointing at
/// it; everything the learner does (a field, buttons, the card) is outside.
///
/// The sequence is Wordy says hello → "What are you learning?" → "And the
/// meanings?" → one live card with a grade → a last line → the wordmark.
/// Nothing is saved until `onFinished`, and the card never is.
struct IntroView: View {

    /// Called once, with what was settled on.
    let onFinished: (IntroResult) -> Void

    @State private var model = IntroModel()
    @State private var listing = false
    @State private var naming = false
    @State private var arrived = false
    @State private var revealed = false
    @FocusState private var typing: Bool

    private let aiReady = AppleEngine.currentReadiness == .ready

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stage: IntroStage { model.stage }

    private var move: Animation {
        reduceMotion ? .easeInOut(duration: 0.3) : .spring(duration: 0.75, bounce: 0.16)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                IntroBackdrop()
                burst(in: geo)
                creature(in: geo)
                column(in: geo)
            }
            .animation(move, value: stage)
            .animation(move, value: arrived)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.25), value: revealed)
        .toolbar(.hidden, for: .windowToolbar)
        .modifier(Choosers(listing: $listing, naming: $naming, pick: pick))
        .task {
            arrived = true
            model.begin()
        }
        .onChange(of: stage) { _, now in
            if case .asking = now { typing = true }
            if case .card = now { revealed = false }
            if case .done(let result) = now { Speaker.shared.stop(); onFinished(result) }
        }
    }

    // MARK: - Wordy

    private func creature(in geo: GeometryProxy) -> some View {
        WordyView(state: stage.wordy, size: wordySize)
            .scaleEffect(arrived ? 1 : 0.45)
            .opacity(arrived ? wordyOpacity : 0)
            .position(x: geo.size.width * wordyAcross, y: geo.size.height * wordyHeight)
    }

    private var wordyAcross: Double { onCard ? 0.14 : 0.5 }

    private var onCard: Bool {
        if case .card = stage { return true }
        return false
    }

    private var wordySize: CGFloat { onCard ? 130 : 170 }

    private var wordyHeight: Double {
        switch stage {
        case .card: 0.30
        case .becoming, .done: 0.47
        default: 0.28
        }
    }

    /// It goes as the specks come out of it.
    private var wordyOpacity: Double {
        switch stage {
        case .becoming, .done: 0
        default: 1
        }
    }

    // MARK: - What it says, and what you do

    private func column(in geo: GeometryProxy) -> some View {
        Group {
            if onCard {
                // Wordy stands on the left with its cloud under it; the card
                // takes the rest, as in practice.
                HStack(alignment: .center, spacing: 28) {
                    SpeechBubble { speech }
                        .frame(width: 270)
                        .transition(.opacity)
                        .frame(maxHeight: .infinity, alignment: .center)
                        .offset(y: geo.size.height * 0.14)
                    controls
                        .frame(maxWidth: 640)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 20) {
                    if hasSpeech {
                        SpeechBubble { speech }
                            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
                    }

                    controls
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, geo.size.height * wordyHeight + 104)
            }
        }
        .opacity(columnShows ? 1 : 0)
        .allowsHitTesting(columnShows)
    }

    private var hasSpeech: Bool {
        switch stage {
        case .waking, .becoming, .done: false
        default: true
        }
    }

    private var columnShows: Bool {
        switch stage {
        case .waking, .becoming, .done: false
        default: true
        }
    }

    private func line(_ title: LocalizedStringResource, _ detail: LocalizedStringResource, size: CGFloat = 30) -> some View {
        line(Text(title), Text(detail), size: size)
    }

    /// Text that arrives already localized, from outside the view.
    private func line(verbatim title: String, _ detail: String, size: CGFloat = 30) -> some View {
        line(Text(title), Text(detail), size: size)
    }

    private func line(_ title: Text, _ detail: Text, size: CGFloat) -> some View {
        VStack(spacing: 6) {
            title
                .font(.system(size: size, weight: .semibold, design: .rounded))
            detail
                .font(size < 25 ? .callout : .title3)
                .foregroundStyle(Palette.secondaryText)
        }
        .transition(.blurReplace)
    }

    @ViewBuilder
    private var speech: some View {
        switch stage {
        case .asking:
            line("Hello.", "What are you learning? Write “hello” in that language.", size: 34)

        case .thinking:
            ThinkingDots().transition(.blurReplace)

        case .choosing:
            line("“\(model.typed)”", "A few languages say it that way. Which is yours?")

        case .lost:
            line("I don’t know that one.", "Show me which language you mean.")

        case .replying(let choice):
            VStack(spacing: 10) {
                Text(choice.reply ?? choice.displayName)
                    .font(.system(size: 46, weight: .semibold, design: .rounded))
                    .reads(choice.code ?? "en")
                HStack(spacing: 8) {
                    Text(choice.flag).font(.title2)
                    Text("\(choice.displayName) it is.")
                        .font(.title3)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .transition(.blurReplace)

        case .meanings:
            line("And the meanings?", "Which language should the translations be in?")

        case .card:
            if revealed {
                VStack(spacing: 8) {
                    line("Tap the speaker to hear it.",
                         "Press P too. This is the system voice and it can sound flat — later, in Settings, you can download a much better one.",
                         size: 19)
                    Text("Now tell me how it went: Again if you forgot, Easy if it came at once.")
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                }
                .transition(.blurReplace)
            } else {
                line("Here is a card.",
                     "Press Show Meaning, then choose how easy the word was. That is how every review goes.",
                     size: 19)
            }

        case .farewell(let result):
            let words = FirstLaunch.farewell(aiReady: aiReady)
            line(verbatim: words.title, words.detail, size: 30)
                .id(result.meaningsCode)

        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch stage {
        case .asking: asking
        case .choosing(let codes): choosing(codes)
        case .lost: lost
        case .meanings: meanings
        case .card(let result): liveCard(result)
        case .farewell:
            Button("Let’s go") { model.leave() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        default:
            Color.clear.frame(height: 1)
        }
    }

    private var asking: some View {
        VStack(spacing: 12) {
            TextField("", text: $model.typed, prompt: Text(verbatim: "привет · hola · 你好"))
                .textFieldStyle(.plain)
                .font(.system(size: 30, weight: .regular, design: .rounded))
                .multilineTextAlignment(.center)
                .focused($typing)
                .onSubmit(model.submit)
                .padding(.vertical, 16)
                .padding(.horizontal, 26)
                .background {
                    Capsule(style: .continuous)
                        .fill(.quaternary.opacity(0.45))
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(typing ? Color.accentColor.opacity(0.55) : .clear, lineWidth: 2)
                        }
                }
                .animation(.smooth(duration: 0.25), value: typing)

            quiet("or choose from a list") { listing = true }
        }
    }

    private func choosing(_ codes: [String]) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                ForEach(codes, id: \.self) { code in
                    Button { model.choose(.known(code)) } label: {
                        VStack(spacing: 6) {
                            Text(LanguageCatalog.defaultFlag(for: code)).font(.system(size: 30))
                            Text(LanguageCatalog.name(for: code)).font(.callout.weight(.medium))
                        }
                        .frame(minWidth: 112)
                        .padding(.vertical, 16)
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(.quaternary.opacity(0.4))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            quiet("none of these") { model.askAgain() }
        }
    }

    private var lost: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Button("Choose from a list") { listing = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                Button("Make my own") { naming = true }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }

            quiet("let me type it again") { model.askAgain() }
        }
    }

    /// The meanings' language, offered as the Mac's own. The whole block is
    /// the menu, with the same up-and-down arrows as the language switcher in
    /// the sidebar, so it reads as something to press.
    private var meanings: some View {
        VStack(spacing: 18) {
            Menu {
                Picker("Language", selection: $model.meaningsCode) {
                    ForEach(LanguageCatalog.sortedCodes, id: \.self) { code in
                        Text("\(LanguageCatalog.defaultFlag(for: code))  \(LanguageCatalog.name(for: code))")
                            .tag(code)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 12) {
                    Text(LanguageCatalog.defaultFlag(for: model.meaningsCode)).font(.system(size: 30))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(LanguageCatalog.name(for: model.meaningsCode))
                            .font(.title3.weight(.medium))
                        Text("Translations in this language")
                            .font(.caption)
                            .foregroundStyle(Palette.secondaryText)
                    }

                    Spacer(minLength: 12)

                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(Palette.secondaryText)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 18)
                .frame(width: 320)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.quaternary.opacity(0.45))
                }
                .contentShape(.rect(cornerRadius: 16, style: .continuous))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Choose the language of the translations")

            Button("Continue") { model.confirmMeanings() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - The live card

    /// The card as it is in practice: the same face on a plain surface, and
    /// the same bar underneath — Show Meaning, then the four answers.
    @ViewBuilder
    private func liveCard(_ result: IntroResult) -> some View {
        if case .known(let code) = result.learning {
            let profile = LanguageProfile(
                name: LanguageCatalog.name(for: code),
                learningCode: code,
                nativeCode: result.meaningsCode,
                flag: result.learning.flag
            )
            if let entry = FirstLaunch.sampleEntry(learning: code, meanings: result.meaningsCode, profileID: profile.id) {
                let canHear = Speaker.hasVoice(for: code)

                VStack(spacing: 0) {
                    CardFace(
                        entry: entry,
                        profile: profile,
                        isRevealed: revealed,
                        canHearWord: canHear,
                        canHearExample: canHear,
                        listen: { Speaker.shared.speak(entry.term, in: profile) },
                        listenExample: { Speaker.shared.speak(entry.example, in: profile) },
                        beforeAnswer: { EmptyView() },
                        afterAnswer: {
                            if !canHear {
                                Text("There’s no \(LanguageCatalog.name(for: code)) voice on this Mac, so this card is silent.")
                                    .font(.caption)
                                    .foregroundStyle(Palette.tertiaryText)
                                    .multilineTextAlignment(.center)
                            }
                        }
                    )

                    VStack(spacing: 8) {
                        if revealed {
                            HStack(spacing: 8) {
                                ForEach(Array(ReviewGrade.allCases.enumerated()), id: \.element) { index, grade in
                                    gradeButton(grade, key: index + 1)
                                }
                            }
                        } else {
                            Button("Show Meaning") { revealed = true }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.large)
                                .keyboardShortcut(.space, modifiers: [])
                        }

                        Text(revealed
                             ? "1 – 4 to answer · P to hear it"
                             : "Space to show the meaning")
                            .font(.caption)
                            .foregroundStyle(Palette.tertiaryText)
                    }
                    .padding(.horizontal, Metrics.cardPadding)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
                    .overlay(alignment: .top) { Divider() }
                }
                .background {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Palette.page)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
                .animation(.smooth(duration: 0.25), value: revealed)
            }
        }
    }

    /// Good is the answer most reviews end with, so it is the one the eye
    /// lands on — as in practice.
    @ViewBuilder
    private func gradeButton(_ grade: ReviewGrade, key: Int) -> some View {
        let label = Text(grade.title)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
        let shortcut = KeyEquivalent(Character("\(key)"))
        if grade == .good {
            Button { model.finishCard() } label: { label }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(shortcut, modifiers: [])
        } else {
            Button { model.finishCard() } label: { label }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .keyboardShortcut(shortcut, modifiers: [])
        }
    }

    private func quiet(_ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(.plain)
            .font(.callout)
            .foregroundStyle(Palette.secondaryText)
    }

    private func pick(_ choice: IntroChoice) {
        listing = false
        naming = false
        model.choose(choice)
    }

    // MARK: - The wordmark

    @ViewBuilder
    private func burst(in geo: GeometryProxy) -> some View {
        switch stage {
        case .becoming, .done:
            WordmarkBurst(onDone: { model.finish() })
                .position(x: geo.size.width * 0.5, y: geo.size.height * 0.47)
                .transition(.opacity)
        default:
            EmptyView()
        }
    }
}

/// The ways out of the questions, carried together so the lists and the
/// make-your-own sheet are offered from wherever they are asked for.
private struct Choosers: ViewModifier {
    @Binding var listing: Bool
    @Binding var naming: Bool
    var pick: (IntroChoice) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $listing) {
                LanguageChoice(
                    onPick: { pick(.known($0)) },
                    onInvent: { listing = false; naming = true }
                )
            }
            .sheet(isPresented: $naming) {
                InventLanguage { name, flag in pick(.invented(name: name, flag: flag)) }
            }
    }
}

/// The wash behind everything.
///
/// Two very slow blooms in the companion's own colours, far too slow to watch
/// and just fast enough that the screen is never quite still. The point is for
/// the background to feel lit rather than painted — a flat panel behind a soft
/// object makes the object look like a sticker on it.
///
/// Not the window's usual background, and not private to the introduction
/// either: it is also what is shown while the library is still being read, so
/// that the first frame anybody sees is this and not the frame of an app they
/// have not set up yet.
struct IntroBackdrop: View {

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            ZStack {
                base
                bloom(WordmarkPalette.sky, x: 0.24 + sin(t * 0.045) * 0.05, y: 0.26 + cos(t * 0.037) * 0.05, strength: 0.34)
                bloom(WordmarkPalette.blush, x: 0.76 + cos(t * 0.041) * 0.05, y: 0.74 + sin(t * 0.033) * 0.05, strength: 0.30)
                bloom(WordmarkPalette.lit, x: 0.62 + sin(t * 0.029 + 2) * 0.04, y: 0.86 + cos(t * 0.035) * 0.04, strength: 0.18)

                RadialGradient(
                    colors: [.clear, (scheme == .dark ? Color.black : Color(red: 0.42, green: 0.45, blue: 0.56)).opacity(scheme == .dark ? 0.45 : 0.10)],
                    center: .center,
                    startRadius: 180,
                    endRadius: 760
                )
            }
            .ignoresSafeArea()
        }
    }

    private var base: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(red: 0.055, green: 0.067, blue: 0.106), Color(red: 0.086, green: 0.082, blue: 0.133)]
                : [Color(red: 0.976, green: 0.984, blue: 0.996), Color(red: 0.957, green: 0.961, blue: 0.984)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func bloom(_ colour: Color, x: Double, y: Double, strength: Double) -> some View {
        GeometryReader { proxy in
            RadialGradient(
                colors: [colour.opacity(strength * (scheme == .dark ? 0.85 : 1)), colour.opacity(0)],
                center: UnitPoint(x: x, y: y),
                startRadius: 0,
                endRadius: max(proxy.size.width, proxy.size.height) * 0.58
            )
            .blendMode(scheme == .dark ? .plusLighter : .normal)
        }
    }
}
