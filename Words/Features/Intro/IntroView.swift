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
///
/// On a first launch the window is not simply there: Wordy arrives from behind
/// the corner of the screen and draws it (`PreludeStage`, F50), and this waits
/// with its Wordy exactly where that one lands. Everything Wordy says is typed
/// out (`IntroLine`), and what the learner does arrives under it once it has
/// been said. Music and small sounds go with it (`IntroSound`).
struct IntroView: View {

    /// Called once, with what was settled on.
    let onFinished: (IntroResult) -> Void

    @State private var model = IntroModel()
    @State private var listing = false
    @State private var naming = false
    /// After the prelude Wordy is already here, full size.
    @State private var arrived = PreludeStage.shared.isActive
    @State private var revealed = false
    /// The stage whose line Wordy has finished typing.
    @State private var spokenFor: IntroStage?
    /// A line is being typed: Wordy talks.
    @State private var typingLine = false
    @FocusState private var typing: Bool

    private let aiReady = AppleEngine.currentReadiness == .ready
    private let prelude = PreludeStage.shared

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
            .onAppear { tellPrelude(geo) }
            .onChange(of: geo.size) { tellPrelude(geo) }
        }
        .overlay(alignment: .topTrailing) {
            IntroSoundButton()
                .padding(14)
                .opacity((columnShows || stage == .waking) && !prelude.isActive ? 1 : 0)
                .animation(.easeInOut(duration: 0.5).delay(0.8), value: prelude.isActive)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.25), value: revealed)
        .toolbar(.hidden, for: .windowToolbar)
        .modifier(Choosers(listing: $listing, naming: $naming, pick: pick))
        .task {
            await prelude.untilFinished()
            IntroSound.shared.begin()
            arrived = true
            // After the prelude: once its panel has faded off the window
            // (0.65 s), or its Wordy would be seen twice.
            model.begin(after: prelude.state == .finished ? .milliseconds(850) : .milliseconds(900))
        }
        .onChange(of: stage) { old, now in
            typingLine = false
            if case .card = now { revealed = false }
            sound(from: old, to: now)
            if case .done(let result) = now { Speaker.shared.stop(); onFinished(result) }
        }
        .onChange(of: spoken) { _, now in
            guard now, columnShows else { return }
            // The farewell has nothing under it: it goes on by itself.
            if case .farewell = stage { return }
            IntroSound.shared.play(.pop)
            if case .asking = stage { typing = true }
        }
    }

    /// Wordy has said its line for this stage: what the learner does may come.
    ///
    /// Worked out from the stage itself rather than kept in a flag that is
    /// reset when the stage changes: a reset in `onChange` comes a frame late,
    /// and for that frame the next card or menu showed and then vanished
    /// until the line was typed.
    private var spoken: Bool {
        !Self.speaks(stage) || spokenFor == stage
    }

    /// Where this Wordy stands before the first question, for the prelude to
    /// land on.
    private func tellPrelude(_ geo: GeometryProxy) {
        let frame = geo.frame(in: .global)
        prelude.wordyInWindow = CGPoint(x: frame.minX + frame.width * 0.5,
                                        y: frame.minY + frame.height * IntroLayout.restingHeight)
    }

    /// Stages in which Wordy says a line that is typed out before anything
    /// else arrives.
    private static func speaks(_ stage: IntroStage) -> Bool {
        switch stage {
        case .asking, .choosing, .lost, .meanings, .card, .farewell: true
        default: false
        }
    }

    private func sound(from old: IntroStage, to now: IntroStage) {
        let sound = IntroSound.shared
        switch now {
        case .replying: sound.play(.happy)
        case .lost: sound.play(.unsure)
        case .card: sound.duck(true)
        case .farewell: sound.duck(false); sound.play(.happy)
        case .becoming: sound.play(.whoosh); sound.end(over: 4)
        default: break
        }
    }

    // MARK: - Wordy

    private func creature(in geo: GeometryProxy) -> some View {
        WordyView(state: wordyState, size: wordySize)
            .scaleEffect(arrived ? 1 : 0.45)
            .opacity(arrived ? wordyOpacity : 0)
            .position(x: geo.size.width * wordyAcross, y: geo.size.height * wordyHeight)
    }

    private var wordyAcross: Double { onCard ? 0.14 : 0.5 }

    private var onCard: Bool {
        if case .card = stage { return true }
        return false
    }

    private var wordySize: CGFloat { onCard ? 130 : IntroLayout.wordySize }

    private var wordyHeight: Double {
        switch stage {
        case .card: 0.30
        case .waking, .becoming, .done: IntroLayout.restingHeight
        default: 0.28
        }
    }

    /// Talking while a line is typed; awake from the start if it arrived
    /// through the prelude, where it has already woken and said hello.
    private var wordyState: WordyState {
        switch stage {
        // Awake already when the window takes over, exactly as the prelude's
        // Wordy is: eyes opening after the hand-over gave it away.
        case .waking where prelude.state != .unused: return .rest
        case .asking: return typingLine ? .talking : .rest
        case .choosing, .meanings, .card: return typingLine ? .talking : (stage.wordy == .talking ? .rest : stage.wordy)
        default: return typingLine && stage.wordy == .rest ? .talking : stage.wordy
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
                        .opacity(spoken ? 1 : 0)
                        .offset(y: spoken ? 0 : 18)
                        .allowsHitTesting(spoken)
                        .animation(.spring(duration: 0.55, bounce: 0.2), value: spoken)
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
                        .opacity(spoken ? 1 : 0)
                        .offset(y: spoken ? 0 : 18)
                        .scaleEffect(spoken ? 1 : 0.96, anchor: .top)
                        .allowsHitTesting(spoken)
                        .animation(.spring(duration: 0.55, bounce: 0.2), value: spoken)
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
        line(verbatim: String(localized: title), String(localized: detail), size: size)
    }

    /// Text that arrives already localized, from outside the view. Typed out;
    /// a new text is a new line, typed from its start.
    private func line(verbatim title: String, _ detail: String, size: CGFloat = 30) -> some View {
        IntroLine(
            title: title,
            detail: detail,
            size: size,
            onTyping: { typingLine = $0 },
            onDone: { [stage] in spokenFor = stage }
        )
        .id(title + "\n" + detail)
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
                         "Press P to hear it. Better voices are in Settings.",
                         size: 19)
                    Text("Now tell me how it went: Again if you forgot, Easy if it came at once.")
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                        .opacity(typingLine ? 0 : 1)
                        .animation(.smooth(duration: 0.4), value: typingLine)
                }
                .transition(.blurReplace)
            } else {
                line("Here is a card.",
                     "Show the meaning, then rate how well you knew it.",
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

            // The same Continue as on the next step, once there is something
            // to go on with (Д-007). Its place is kept while the field is
            // empty, so nothing under it moves when it comes. Return in the
            // field still answers; the button has no shortcut of its own, or
            // one Return would answer twice.
            let canGoOn = !Greetings.normalise(model.typed).isEmpty
            Button("Continue", action: model.submit)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .opacity(canGoOn ? 1 : 0)
                .disabled(!canGoOn)
                .accessibilityHidden(!canGoOn)
                .animation(.easeOut(duration: 0.15), value: canGoOn)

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
                                    .foregroundStyle(Palette.secondaryText)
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
                            .foregroundStyle(Palette.secondaryText)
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
            WordmarkBurst(onDone: { model.finish() }, onAssemble: { IntroSound.shared.play(.chime) })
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
