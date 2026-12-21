import AppKit
import SwiftUI

/// Add Words ▸ One Word — an empty card, filled in (F33).
///
/// The screen is the thing it makes. It is drawn with the numbers and fonts
/// `CardFace` is drawn with (`CardStyle`), in the same order: the word large
/// and in the middle with its gender beside it, the way it is said underneath,
/// the picture under that, then the line the card draws when the answer comes
/// out, and below it the meaning, the example and its translation, and the
/// note last of all. Somebody who has studied one card knows what this screen
/// is before reading a word of it.
///
/// A field has no label and no well: empty, it is a grey word where the text
/// will be; under the pointer it has a thin frame, and a frame in the
/// selection colour while it is typed into. Every part of the card is on it
/// from the start, in its own place: pronunciation under the word, the picture
/// as a box to drop a photo on or choose one from, the example, its
/// translation and the note under the meaning. The word and the example each
/// have a speaker and a microphone: the speaker reads it, or plays the
/// learner's own take, and the microphone opens a small menu to record one.
struct WordCardEditor: View {
    let profile: LanguageProfile

    /// Shared with the list side, and with the deck a learner arrived from.
    @Binding var deckID: UUID?

    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AIHub.self) private var ai
    private let speaker = Speaker.shared

    /// The card as it stands: what was typed, what Wordy wrote, and the rules
    /// between the two (`WordDraft`).
    @State private var draft = WordDraft()

    /// A drawing or a photo chosen before the word it belongs to exists. It is
    /// held here until the word is added, then written to the library with it.
    @State private var drawing: DrawingContent = .none
    @State private var thumbnail: NSImage?
    @State private var isDrawing = false
    @State private var isChoosingPhoto = false
    @State private var isLoadingPhoto = false
    @State private var photoProblem: String?
    @State private var isTargeted = false

    /// What this sitting has put in, newest first. Kept as identifiers so the
    /// rows follow any later edit.
    @State private var added: [UUID] = []
    @State private var asking: WordActionRequest?

    /// Wordy filling in the card. Its own object, so a request in flight
    /// survives the card being retyped around it — and is let go of the moment
    /// the word it was for changes.
    @State private var writer = SentenceWriter()
    @State private var wordy = WordyDriver()
    /// What the request in flight was asked for: where the dots stand.
    @State private var asked: Set<EntryField> = []

    /// The word being written has no identifier yet, and the speaker wants one
    /// to say which word it is reading. This stands in for it until there is a
    /// real one, and is never written anywhere.
    @State private var draftID = UUID()
    /// The same for the example, so only the one being read shows it.
    @State private var exampleID = UUID()

    /// What was recorded for the word and for its example, held until the word
    /// is added. Temporary files, like the picture is held in memory.
    @State private var takes: [Slot: Take] = [:]
    @State private var recordingSlot: Slot?
    @State private var openMenu: Slot?
    @State private var audioProblem: String?
    private let recorder = Recorder.shared
    @State private var takePlayer = TakePlayer()

    @State private var hovered: Field?
    /// The required field Add Word was pressed without, until it is filled.
    @State private var missing: Field?
    @State private var isOverWord = false
    @State private var isOverGender = false
    @State private var isOverPicture = false
    @State private var genderAnchor = ViewAnchor()

    @FocusState private var focus: Field?

    /// The fields of the card, in the order it is filled in — which is also
    /// the order Tab walks.
    /// What can be recorded on a card.
    private enum Slot: Hashable {
        case word, example
    }

    /// A recording, whole, with the part of it that is kept.
    private struct Take {
        var url: URL
        var trim: TakeTrim
        var peaks: [Float] = []
    }

    private enum Field: Hashable, CaseIterable {
        case term, transcription, meaning, example, exampleTranslation, note

        /// What the field is, shown over it while the pointer is on it or
        /// the cursor in it (DECISIONS п. 210): a placeholder goes as soon as
        /// the field is filled, and a filled card does not say where what is.
        var name: LocalizedStringResource {
            switch self {
            case .term: "Word"
            case .transcription: "Pronunciation"
            case .meaning: "Meaning"
            case .example: "Example"
            case .exampleTranslation: "Translation"
            case .note: "Note"
            }
        }
    }

    /// Room a field has beyond its text on each side, for the cursor. Taken
    /// back out of the gaps beside it, so the text stands where the card's does.
    private static let slack: CGFloat = 6
    /// How far outside its text a field's frame is drawn. Drawn, not laid
    /// out: the gaps between rows stay the card's.
    nonisolated private static let frameOutset = CGSize(width: 4, height: 2)
    /// How far beside the example its speaker and microphone stand.
    private static let buttonGap: CGFloat = 8
    /// A picture on the card being made is not sized against a window, as the
    /// card's is; it gets a fixed share of the range the card allows.
    private static let pictureHeight: CGFloat = 160

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                card
                beneath
                if !recent.isEmpty { addedJustNow }
            }
            .frame(maxWidth: Metrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .pageInsets()
        }
        .wordActionDialog($asking)
        .alert("That photo can’t be used", isPresented: Binding(
            get: { photoProblem != nil },
            set: { if !$0 { photoProblem = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(photoProblem ?? "")
        }
        .task { focus = .term }
        .onChange(of: router.addWordsFocus) { focus = .term }
        .onChange(of: bareTerm) {
            // What arrives for a word no longer in the card would be about
            // something else entirely.
            if writer.isWriting { writer.cancel() }
            writer.forget()
        }
        .onChange(of: wordyLayer, initial: true) { _, new in wordy.update(layer: new) }
        .onDisappear {
            speaker.stop()
            takePlayer.stop()
            // A window closed with the microphone open must not leave it open.
            recorder.cancel()
            recorder.discardCutTake()
            recordingSlot = nil
        }
        // A recording that reached its limit stopped by itself; nobody pressed
        // Stop, so this is where it is taken.
        .onChange(of: recorder.cutTake) {
            guard let cut = recorder.collectCutTake() else { return }
            if let slot = recordingSlot {
                recordingSlot = nil
                keep(cut.url, seconds: cut.seconds, as: slot)
            } else {
                try? FileManager.default.removeItem(at: cut.url)
            }
        }
        .alert("The recording did not work", isPresented: Binding(
            get: { audioProblem != nil },
            set: { if !$0 { audioProblem = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(audioProblem ?? "")
        }
        .onChange(of: router.addMode) { speaker.stop() }
        .sheet(isPresented: $isDrawing) {
            AssociationSheet(term: bareTerm, meaning: draft.meaning, existing: existingDrawing) { drawn, strokes in
                take(strokes == 0 ? .none : .drawing(drawn, strokes: strokes))
            }
        }
        .fileImporter(isPresented: $isChoosingPhoto, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { takePhoto(from: url) }
        }
    }

    // MARK: - The card

    private var card: some View {
        VStack(spacing: CardStyle.spacing) {
            word

            picture

            // The line the card draws between what is asked and what answers
            // it. Here it says the same thing: above it is the word, below it
            // is everything the learner is trying to remember about the word.
            Divider().frame(width: CardStyle.ruleWidth)

            answer

            remark
        }
        .frame(maxWidth: Metrics.readableWidth)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, Metrics.cardPadding)
        .background(Palette.card, in: .rect(cornerRadius: Metrics.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .strokeBorder(isTargeted ? Palette.selection : Palette.separator, lineWidth: isTargeted ? 2 : 1)
        }
        .overlay(alignment: .topTrailing) { wordyButton.padding(10) }
        // A photo can be dropped anywhere on the card: the card is where it goes.
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            takePhoto(from: url)
            return true
        } isTargeted: { isTargeted = $0 }
        .animation(.easeOut(duration: 0.12), value: isTargeted)
        // Tab is written down here rather than left to the window's own idea of
        // what comes next: the order a card is filled in is the order it reads
        // in, from the top, and it should not change when the layout does.
        .onKeyPress(.tab, phases: .down) { press in
            let order = Field.allCases
            guard let focus, let index = order.firstIndex(of: focus) else { return .ignored }
            let step = press.modifiers.contains(.shift) ? order.count - 1 : 1
            self.focus = order[(index + step) % order.count]
            return .handled
        }
    }

    // MARK: - The word

    private var word: some View {
        VStack(spacing: CardStyle.wordSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: CardStyle.spacing(after: shownMark) - Self.slack) {
                if let mark = shownMark { genderMark(mark) }
                termField
            }
            // Where the gender would stand, for a word that has none yet.
            // Hung beside the word rather than laid out with it, so the word
            // does not move when the pointer arrives.
            .overlay(alignment: .leading) {
                if marksGender, shownMark == nil {
                    genderPlaceholder
                        .hangs(before: CardStyle.spacing(after: nil) - Self.slack)
                }
            }

            said
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .onHover { isOverWord = $0 }
        // So the gender stands on the side of the word the card will put it
        // on, and an Arabic word is typed from the right-hand edge.
        .reads(profile.learningCode)
    }

    private var termField: some View {
        // "die Mutter" is typed as one thing and shown as the card will show
        // it once the cursor has left: the article beside the word.
        let showsBare = focus != .term && typedGender != nil
        return slot(.term) {
            field(
                .term, $draft.term, prompt: "Word", font: CardStyle.word,
                shown: showsBare ? bareTerm : nil
            )
        }
        .layoutPriority(1)
    }

    /// Where the card shows "der", "die" or "das", so does this — and where
    /// it shows "жен.", so does this. A click opens the genders the language
    /// has.
    private func genderMark(_ mark: GenderMark) -> some View {
        Text(mark.text)
            .font(CardStyle.font(for: mark))
            .foregroundStyle(Palette.secondaryText)
            .background { frame(isFocused: false, isHovered: isOverGender, isMissing: false) }
            .background(ViewAnchor.Reader(anchor: genderAnchor))
            .contentShape(.rect)
            .onHover { isOverGender = $0 }
            .onTapGesture { chooseGender() }
            .help(genderHelp)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Gender: \(mark.text)")
    }

    private var genderPlaceholder: some View {
        Group {
            Text("—")
                .font(genderFont)
                .foregroundStyle(Palette.tertiaryText)
                .opacity(isOverWord ? 1 : 0)
                .contentShape(.rect)
                .onTapGesture { chooseGender() }
                .help(genderHelp)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Gender")
        }
        .background(ViewAnchor.Reader(anchor: genderAnchor))
    }

    /// The learner's own: Wordy does not write pronunciations (DECISIONS 161).
    private var said: some View {
        slot(.transcription) {
            field(
                .transcription, $draft.transcription, prompt: "Pronunciation",
                font: CardStyle.transcription, color: Palette.secondaryText
            )
        }
    }

    // MARK: - The answer

    private var answer: some View {
        VStack(spacing: CardStyle.answerSpacing) {
            means

            audioButtons(.word)

            VStack(spacing: CardStyle.exampleSpacing) {
                if isAwaiting(.example), isBlank(draft.example) {
                    dots(CardStyle.example)
                } else {
                    sentence
                }
                if isAwaiting(.example), isBlank(draft.exampleTranslation) {
                    dots(CardStyle.translation)
                } else {
                    sentenceMeaning
                }
            }
            .padding(.top, CardStyle.exampleSpacing)
        }
    }

    private var means: some View {
        let size = CardStyle.meaningSize(of: draft.meaning)
        return slot(.meaning) {
            field(
                .meaning, $draft.meaning, prompt: "Meaning",
                font: size.font, alignment: size.alignment
            )
            .frame(maxWidth: size == .text ? .infinity : nil, alignment: .leading)
        }
    }

    // MARK: - Sound

    /// A speaker and a microphone. The speaker reads the text in the Mac's
    /// voice — or plays the learner's own take, once there is one, as a card
    /// does — and the microphone opens a small menu to record one.
    private func audioButtons(_ slot: Slot) -> some View {
        let isWord = slot == .word
        let id = isWord ? draftID : exampleID
        let take = takes[slot]
        let text = isWord ? spokenTerm : draft.example
        let isSpeaking = speaker.speakingEntryID == id || takePlayer.playing == id
        let isRecording = recorder.isRecording && recordingSlot == slot

        return HStack(spacing: isWord ? 14 : 8) {
            if canHearWord || take != nil {
                Button {
                    if take != nil {
                        playTake(slot)
                    } else {
                        takePlayer.stop()
                        speaker.speak(text, in: profile, entryID: id)
                    }
                } label: {
                    Image(systemName: isSpeaking ? "speaker.wave.2.fill" : (take == nil ? "speaker.wave.2" : "waveform"))
                        .imageScale(isWord ? .large : .small)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.secondaryText)
                .disabled(take == nil && isBlank(text))
                .help(take == nil
                      ? (isWord ? "Hear how the Mac says it" : "Hear the example")
                      : (isWord ? "Play your recording" : "Play your recording of the example"))
                .accessibilityLabel(isWord ? "Listen" : "Listen to the example")
            }

            Button {
                openMenu = openMenu == slot ? nil : slot
            } label: {
                Image(systemName: isRecording ? "mic.fill" : "mic")
                    .imageScale(isWord ? .large : .small)
                    .foregroundStyle(isRecording ? Palette.critical : Palette.secondaryText)
            }
            .buttonStyle(.borderless)
            .help(isWord ? "Record the word in your own voice" : "Record the example in your own voice")
            .accessibilityLabel(isWord ? "Record the word" : "Record the example")
            .popover(
                isPresented: Binding(get: { openMenu == slot }, set: { if !$0 { closeMenu(slot) } }),
                arrowEdge: .bottom
            ) { recordingMenu(slot) }
        }
        .padding(.top, isWord ? 2 : 0)
    }

    /// As simple as it can be: Record, then Stop — and then Play, Record Again
    /// and Delete.
    private func recordingMenu(_ slot: Slot) -> some View {
        let isRecording = recorder.isRecording && recordingSlot == slot
        let take = takes[slot]
        let id = slot == .word ? draftID : exampleID

        return VStack(alignment: .leading, spacing: 8) {
            if isRecording {
                menuRow("Stop", systemImage: "stop.fill") { toggleRecording(slot) }

                HStack(spacing: 8) {
                    Circle().fill(Palette.critical).frame(width: 7, height: 7)
                    Text(String(format: "%.1f s", recorder.seconds))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                    Capsule()
                        .fill(Palette.subtleFill)
                        .frame(width: 70, height: 4)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(Palette.secondaryText)
                                .frame(width: 70 * recorder.level, height: 4)
                        }
                        .animation(.easeOut(duration: 0.08), value: recorder.level)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            } else if take != nil {
                TakeTrimView(
                    peaks: takes[slot]?.peaks ?? [],
                    trim: Binding(
                        get: { takes[slot]?.trim ?? TakeTrim(duration: 0) },
                        set: { takes[slot]?.trim = $0 }
                    ),
                    position: takePlayer.playing == id ? takePlayer.position : nil
                )
                .padding(.horizontal, 2)

                HStack(spacing: 12) {
                    Button { playTake(slot) } label: {
                        Image(systemName: takePlayer.playing == id ? "stop.fill" : "play.fill")
                    }
                    .help(takePlayer.playing == id ? "Stop" : "Play")
                    .accessibilityLabel("Play")

                    Button { toggleRecording(slot) } label: {
                        Image(systemName: "mic")
                    }
                    .help("Record again")
                    .accessibilityLabel("Record again")

                    Spacer(minLength: 0)

                    Button {
                        deleteTake(slot)
                        openMenu = nil
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .foregroundStyle(Palette.critical)
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            } else {
                menuRow("Record", systemImage: "mic") { toggleRecording(slot) }
            }
        }
        .padding(6)
        .frame(width: 180)
    }

    private func menuRow(_ title: LocalizedStringResource, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: systemImage) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var sentence: some View {
        slot(.example) {
            field(.example, $draft.example, prompt: "Example", font: CardStyle.example)
        }
        // Beside the sentence the way a card puts them, and hung there rather
        // than laid out with it, so the sentence stays in the middle.
        .overlay(alignment: .trailing) {
            audioButtons(.example).hangs(after: Self.buttonGap)
        }
        // The sentence only. Its translation is in the other language and
        // reads the other way.
        .reads(profile.learningCode)
    }

    private var sentenceMeaning: some View {
        slot(.exampleTranslation) {
            field(
                .exampleTranslation, $draft.exampleTranslation, prompt: "Translation",
                font: CardStyle.translation, color: Palette.secondaryText
            )
        }
    }

    private var remark: some View {
        slot(.note) {
            field(.note, $draft.note, prompt: "Note", font: CardStyle.note, color: Palette.secondaryText)
        }
    }

    // MARK: - One field of the card

    /// A field that is exactly as large as its text.
    ///
    /// A text field takes whatever width it is offered, and a card's text is
    /// centred and no wider than itself — that is what puts the article right
    /// beside the word. So the size is a `Text`'s: the same string in the same
    /// font, invisible, with the field laid over it. An empty field is the
    /// size of its placeholder.
    ///
    /// `shown`, when given, is drawn in place of what is being edited; the
    /// field is still there to take the cursor.
    private func field(
        _ field: Field,
        _ text: Binding<String>,
        prompt: LocalizedStringResource,
        font: Font,
        color: Color = Palette.primaryText,
        alignment: TextAlignment = .center,
        shown: String? = nil
    ) -> some View {
        let value = shown ?? text.wrappedValue
        return (value.isEmpty ? Text(prompt) : Text(value))
            .font(font)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Self.slack)
            .hidden()
            .overlay {
                TextField("", text: text, prompt: Text(prompt), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(font)
                    .foregroundStyle(color)
                    .multilineTextAlignment(alignment)
                    // If the field breaks a line where the text did not, it
                    // grows over its neighbour rather than lose the line.
                    .fixedSize(horizontal: false, vertical: true)
                    .focused($focus, equals: field)
                    // Return in the word goes on to the meaning; anywhere else
                    // the card is finished.
                    .onSubmit { if field == .term { focus = .meaning } else { add() } }
                    .accessibilityLabel(Text(prompt))
                    .opacity(shown == nil ? 1 : 0)
            }
            .overlay {
                if let shown {
                    Text(shown)
                        .font(font)
                        .foregroundStyle(color)
                        .multilineTextAlignment(alignment)
                        .accessibilityHidden(true)
                }
            }
    }

    /// What marks a field as one: nothing until the pointer is over it, a thin
    /// frame then, and a frame in the selection colour while it has the cursor.
    private func slot<Content: View>(_ field: Field, @ViewBuilder content: () -> Content) -> some View {
        let isFocused = focus == field
        return content()
            .background { frame(isFocused: isFocused, isHovered: hovered == field, isMissing: isMissing(field)) }
            .overlay(alignment: .top) {
                // The word is the card's headline and says what it is; a
                // caption over its tall text only covered the letters.
                if field != .term, isFocused || hovered == field || isMissing(field) {
                    caption(for: field)
                }
            }
            .contentShape(.rect)
            .onTapGesture { focus = field }
            .onHover { over in
                if over { hovered = field } else if hovered == field { hovered = nil }
            }
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }

    /// Hung over the field's frame, on the card's own colour so it reads over
    /// whatever row is above; laid over the card, so nothing moves.
    private func caption(for field: Field) -> some View {
        let isMissing = isMissing(field)
        return HStack(spacing: 3) {
            if isMissing {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Palette.critical)
            }
            Text(field.name)
        }
        .font(.caption2)
        .foregroundStyle(Palette.secondaryText)
        .fixedSize()
        .padding(.horizontal, 4)
        .background(Palette.card, in: .capsule)
        .alignmentGuide(.top) { $0[.bottom] + Self.frameOutset.height + 1 }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    /// A required field left empty is outlined in red: the word has no
    /// caption to say so.
    private func frame(isFocused: Bool, isHovered: Bool, isMissing: Bool) -> some View {
        RoundedRectangle(cornerRadius: Metrics.smallRadius, style: .continuous)
            .strokeBorder(
                isMissing ? Palette.critical : (isFocused ? Palette.selection : (isHovered ? Palette.separator : .clear)),
                lineWidth: isFocused ? 2 : 1
            )
            .padding(.horizontal, -Self.frameOutset.width)
            .padding(.vertical, -Self.frameOutset.height)
    }

    /// Where something Wordy is writing will be.
    private func dots(_ font: Font) -> some View {
        Text("···")
            .font(font)
            .foregroundStyle(Palette.tertiaryText)
            .accessibilityLabel("Wordy is writing")
    }

    // MARK: - The picture

    /// A word has one place for a picture and two ways of filling it — a
    /// photograph, or a drawing of your own. Empty, it is a box that says so:
    /// drop a photo on it, choose one, paste one, or draw. Once either is in,
    /// the picture stands where the card shows it.
    @ViewBuilder
    private var picture: some View {
        if drawing == .none {
            pictureBox
        } else {
            taken
        }
    }

    /// Two halves: a photograph on the left — chosen, or pasted, or dropped on
    /// the card — and a drawing of your own on the right. Narrow, so there is
    /// no more room in it than the two need.
    private var pictureBox: some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                Button { isChoosingPhoto = true } label: {
                    Image(systemName: "photo")
                        .font(.system(size: 26))
                        .frame(width: 56, height: 38)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.selection)
                .help("Choose a photo — or drop one anywhere on the card")
                .accessibilityLabel("Choose a photo")

                Text("or")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)

                Button("Paste") { paste() }
                    .buttonStyle(.link)
                    .font(.callout)
                    .disabled(!canPaste)
            }
            .frame(maxWidth: .infinity)

            Divider().padding(.vertical, 6)

            Button { isDrawing = true } label: {
                Image(systemName: "scribble")
                    .font(.system(size: 26))
                    .frame(width: 56, height: 38)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.selection)
            .disabled(bareTerm.isEmpty)
            .help(bareTerm.isEmpty ? "Type the word first." : "Draw an association")
            .accessibilityLabel("Draw an association")
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 12)
        .frame(width: 230)
        .overlay {
            RoundedRectangle(cornerRadius: CardStyle.pictureRadius, style: .continuous)
                .strokeBorder(
                    isTargeted ? Palette.selection : Palette.separator,
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1, dash: isTargeted ? [] : [6, 4])
                )
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Picture")
    }

    private var taken: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Color.clear.frame(width: 96, height: 64)
            }
        }
        .background(isDrawn ? AssociationCanvas.paper : Color.clear)
        .clipShape(.rect(cornerRadius: CardStyle.pictureRadius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if isOverPicture {
                HStack(spacing: 8) {
                    Button(isDrawn ? "Edit…" : "Replace…", systemImage: isDrawn ? "pencil" : "photo") { changePicture() }
                    Button("Remove", systemImage: "xmark") { take(.none) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: .capsule)
                .padding(6)
            }
        }
        .onHover { isOverPicture = $0 }
        .contextMenu {
            Button(isDrawn ? "Edit…" : "Replace…") { changePicture() }
            Button("Remove", role: .destructive) { take(.none) }
        }
        .frame(maxWidth: CardStyle.pictureMaxWidth, maxHeight: Self.pictureHeight)
        .accessibilityLabel(isDrawn ? "An association of your own" : "A photograph")
    }

    // MARK: - Wordy

    /// One button for everything Wordy can write on a card: whatever is still
    /// empty among gender, pronunciation and example (DECISIONS 159).
    @ViewBuilder
    private var wordyButton: some View {
        if ai.engine.readiness != .unsupported {
            HStack(spacing: 6) {
                if isFilling {
                    Button("Stop") { writer.cancel() }
                        .buttonStyle(.link)
                        .font(.caption)
                }

                Button(action: fill) {
                    // With nothing to answer it, Wordy sleeps: eyes shut and
                    // a little dimmed, rather than staring off to one side.
                    WordyView(state: isUnavailable ? .sleeping : wordy.state, size: ChatWindowPlacement.wordyIconSize)
                        .padding(3)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("g", modifiers: .command)
                .disabled(fillProblem != nil)
                .opacity(isUnavailable ? 0.5 : (fillProblem == nil ? 1 : 0.7))
                .help(fillProblem ?? String(localized: "\(ai.engine.name) writes an example sentence and its translation (⌘G). It can make mistakes."))
                .accessibilityLabel("Fill in with Wordy")
            }
        }
    }

    // MARK: - Under the card

    private var beneath: some View {
        VStack(spacing: 10) {
            if let refusal = writer.refusal(for: bareTerm) {
                StatusLabel(.warning, refusal)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // A deck is not part of the card — it is where the card is filed —
            // so it sits under it rather than on it.
            // In a grouped row, as in Settings, so it does not float loose.
            if !decks.isEmpty {
                GroupedRows {
                    GroupedRow(showsDivider: false) {
                        HStack(spacing: 12) {
                            Text("Deck")
                            Spacer(minLength: 8)
                            Picker("Deck", selection: $deckID) {
                                Text("None").tag(UUID?.none)
                                Divider()
                                ForEach(decks) { deck in
                                    Text(store.library.path(of: deck)).tag(Optional(deck.id))
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                }
                .padding(.bottom, 6)
            }

            // Never greyed (Д-008): pressed too soon, it takes the cursor to
            // what is missing and says that it is needed.
            Button("Add Word") { add() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: Metrics.readableWidth)
        .frame(maxWidth: .infinity)
    }

    private var addedJustNow: some View {
        VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
            SectionHeader("Added Just Now")

            GroupedRows {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, entry in
                    GroupedRow(showsDivider: index < recent.count - 1) {
                        row(for: entry)
                    }
                }
            }
        }
        .frame(maxWidth: Metrics.readableWidth)
        .frame(maxWidth: .infinity)
    }

    private func row(for entry: Entry) -> some View {
        HStack(spacing: 12) {
            Text(entry.displayTerm(in: profile))
                .font(.body.weight(.medium))
                .lineLimit(1)

            Text(entry.meaning)
                .foregroundStyle(Palette.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button("Edit", systemImage: "pencil") { router.editWord(entry.id) }
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
                .foregroundStyle(Palette.secondaryText)
                .help("Edit this word")

            Button("Delete", systemImage: "trash") {
                asking = WordActionRequest(.delete, ids: [entry.id], store: store) {
                    store.deleteEntries(ids: [entry.id])
                    added.removeAll { $0 == entry.id }
                }
            }
            .buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            .foregroundStyle(Palette.secondaryText)
            .help("Delete this word")
        }
    }

    // MARK: - What it knows

    private var marksGender: Bool {
        LanguageGenders.marksGender(profile.learningCode)
    }

    /// The gender as the card will show it, or nothing while the article that
    /// says it is still in the word being typed.
    private var shownMark: GenderMark? {
        let language = profile.learningCode
        if focus == .term, typedGender != nil { return nil }
        guard let gender = draft.resolvedGender(language: language) else { return nil }
        return LanguageGenders.mark(gender, before: bareTerm, language: language)
    }

    /// What the article typed with the word says, if one was typed.
    private var typedGender: Gender? {
        draft.split(language: profile.learningCode).gender
    }

    /// An article is set as large as the word, a label as a note beside it —
    /// and so is the place either would stand in.
    private var genderFont: Font {
        let language = profile.learningCode
        guard let first = LanguageGenders.genders(for: language).first,
              let mark = LanguageGenders.mark(first, language: language)
        else { return CardStyle.word }
        return CardStyle.font(for: mark)
    }

    /// What a gender is for, which is a different sentence depending on what
    /// the language does with it.
    private var genderHelp: String {
        guard let first = LanguageGenders.genders(for: profile.learningCode).first,
              let mark = LanguageGenders.mark(first, language: profile.learningCode)
        else { return "" }

        return mark.isSpoken
            ? String(localized: "Type the article with the word, or choose it here.")
            : String(localized: "Shown beside the word on the card.")
    }

    /// "die" reads better than "Feminine" for a German learner, and "жен."
    /// better than either for a Russian one. Both come from where the card
    /// gets them, which is how the menu and the card are guaranteed to agree.
    private func markLabel(for gender: Gender) -> String {
        LanguageGenders.mark(gender, language: profile.learningCode)?.text ?? gender.short
    }

    /// The word without the article typed in front of it. "die Mutter" is how
    /// a German learner writes a noun, and "die Mutter" is not a word Wordy
    /// can be asked to use in a sentence.
    private var bareTerm: String {
        draft.bareTerm(language: profile.learningCode)
    }

    /// What the speaker is given: the article with the word, the way the card
    /// says it.
    private var spokenTerm: String {
        let bare = bareTerm
        guard let which = draft.resolvedGender(language: profile.learningCode),
              let article = LanguageGenders.article(which, language: profile.learningCode)
        else { return bare }
        return "\(article) \(bare)"
    }

    /// The app only ever offers to say a word out loud where there is a voice
    /// to say it with. A word that does not exist yet can have no recording of
    /// its own, so the language's voice is the whole of the question.
    private var canHearWord: Bool {
        Speaker.voice(for: profile) != nil
    }

    private var decks: [Deck] {
        store.library.decks(in: profile.id)
    }

    private var recent: [Entry] {
        added.compactMap { store.library.entry(id: $0) }
    }

    private var isComplete: Bool { draft.isComplete }

    private var isDrawn: Bool {
        if case .drawing = drawing { return true }
        return false
    }

    private var existingDrawing: Data? {
        if case .drawing(let data, _) = drawing { return data }
        return nil
    }

    private var canPaste: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    /// Add Word was pressed without it, and it is still empty.
    private func isMissing(_ field: Field) -> Bool {
        guard missing == field else { return false }
        return isBlank(field == .term ? draft.term : draft.meaning)
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - What is on the card

    private var isFilling: Bool {
        writer.isWriting(bareTerm)
    }

    /// Whether Wordy has been asked for this and has not answered yet.
    private func isAwaiting(_ field: EntryField) -> Bool {
        isFilling && asked.contains(field)
    }

    private var isUnavailable: Bool {
        AIText.problem(ai.engine.readiness) != nil
    }

    /// Why Wordy cannot be asked: no engine to ask, no word to ask about, or
    /// nothing left that it writes.
    private var fillProblem: String? {
        if let problem = AIText.problem(ai.engine.readiness) { return problem }
        if bareTerm.isEmpty { return String(localized: "Type the word first.") }
        if draft.wanted(language: profile.learningCode).isEmpty {
            return String(localized: "The example is already filled in.")
        }
        return nil
    }

    private var wordyLayer: WordyLayer {
        if AIText.problem(ai.engine.readiness) != nil { return .noModel }
        if isFilling { return .thinking }
        if writer.refusal(for: bareTerm) != nil { return .failed }
        return .idle
    }

    // MARK: - Doing

    // MARK: Recording

    private func toggleRecording(_ slot: Slot) {
        if recorder.isRecording {
            let target = recordingSlot ?? slot
            recordingSlot = nil
            guard let result = recorder.stop() else {
                audioProblem = String(localized: "That was too short to be a word. Nothing was kept.")
                return
            }
            keep(result.url, seconds: result.seconds, as: target)
        } else {
            Task {
                guard await recorder.requestAccess() else {
                    audioProblem = String(localized: "Allow microphone access in System Settings ▸ Privacy & Security.")
                    return
                }
                speaker.stop()
                takePlayer.stop()
                if recorder.start(to: store.scratchURL()) {
                    recordingSlot = slot
                } else {
                    audioProblem = recorder.startFailure ?? String(localized: "The microphone could not be started.")
                }
            }
        }
    }

    /// Keeps a take for the slot, in place of the one it had.
    private func keep(_ url: URL, seconds: Double, as slot: Slot) {
        takePlayer.stop()
        if let old = takes[slot] { try? FileManager.default.removeItem(at: old.url) }
        takes[slot] = Take(url: url, trim: TakeTrim(duration: seconds))
        // The waveform follows once it has been read.
        Task {
            let peaks = await WaveformPeaks.load(url, count: 36)
            if takes[slot]?.url == url { takes[slot]?.peaks = peaks }
        }
    }

    private func deleteTake(_ slot: Slot) {
        speaker.stop()
        takePlayer.stop()
        if let old = takes[slot] { try? FileManager.default.removeItem(at: old.url) }
        takes[slot] = nil
    }

    /// Plays the part that is kept; pressed again while it plays, stops it.
    private func playTake(_ slot: Slot) {
        guard let take = takes[slot] else { return }
        let id = slot == .word ? draftID : exampleID
        if takePlayer.playing == id {
            takePlayer.stop()
            return
        }
        speaker.stop()
        takePlayer.play(take.url, from: take.trim.start, to: take.trim.end, id: id)
    }

    /// Closing the menu in the middle of a recording ends it, and keeps it.
    private func closeMenu(_ slot: Slot) {
        takePlayer.stop()
        if recorder.isRecording, recordingSlot == slot { toggleRecording(slot) }
        openMenu = nil
    }

    private func changePicture() {
        if isDrawn { isDrawing = true } else { isChoosingPhoto = true }
    }

    /// The genders the *language* has, never every gender there is: Spanish
    /// has two and Dutch's two are not the same two, and a menu offering a
    /// third would be asking about something the language does not do.
    private func chooseGender() {
        let language = profile.learningCode
        let current = draft.resolvedGender(language: language)
        var choices = [MenuChoice(title: "—", isOn: current == nil) { setGender(nil) }]
        for gender in LanguageGenders.genders(for: language) {
            choices.append(MenuChoice(title: markLabel(for: gender), isOn: current == gender) { setGender(gender) })
        }
        Task { PopUpMenu.show(choices, under: genderAnchor) }
    }

    /// A gender chosen by hand is the answer. An article typed with the word
    /// would say otherwise — or would say it still, after "—" — so it comes
    /// off the word.
    private func setGender(_ gender: Gender?) {
        draft.term = bareTerm
        draft.gender = gender
    }

    /// Asks Wordy for what is still empty, in one request.
    private func fill() {
        let language = profile.learningCode
        let wanted = draft.wanted(language: language)
        guard fillProblem == nil, !writer.isWriting else { return }
        asked = wanted
        writer.fill(
            bareTerm, word: bareTerm, meaning: draft.meaning, wanted: wanted,
            for: profile, engine: ai.engine
        ) { made in
            // Only into what is still empty: something typed while Wordy was
            // writing stays.
            if !draft.take(made, language: language).isEmpty { wordy.react(.happy) }
        }
    }

    private func take(_ content: DrawingContent) {
        drawing = content
        switch content {
        case .none: thumbnail = nil
        case .drawing(let data, _): thumbnail = AssociationRenderer.image(from: data)
        case .photo(let data, _): thumbnail = NSImage(data: data)
        }
    }

    private func takePhoto(from url: URL) {
        guard !isLoadingPhoto else { return }
        isLoadingPhoto = true
        Task {
            let result = await PhotoLoading.load(from: url)
            isLoadingPhoto = false
            switch result {
            case .success(let prepared): take(.photo(prepared.data, fileExtension: prepared.fileExtension))
            case .failure(let refusal): photoProblem = refusal.message
            }
        }
    }

    private func paste() {
        guard let image = NSPasteboard.general.readObjects(forClasses: [NSImage.self])?.first as? NSImage,
              let tiff = image.tiffRepresentation,
              let prepared = PhotoPreparation.prepare(tiff)
        else { return }
        take(.photo(prepared.data, fileExtension: prepared.fileExtension))
    }

    private func add() {
        guard isComplete else {
            let wanted: Field = isBlank(draft.term) ? .term : .meaning
            missing = wanted
            focus = wanted
            return
        }
        missing = nil
        // The card is about to be emptied; anything still being written for it
        // is for a word that will no longer be in it.
        writer.cancel()
        speaker.stop()
        if recorder.isRecording {
            recorder.cancel()
            recordingSlot = nil
        }

        // "die Mutter" is how a German learner writes a noun; the gender is in
        // what they typed, and asking for it again would be asking twice.
        let language = profile.learningCode
        guard let entry = store.addEntry(
            profileID: profile.id,
            deckID: deckID,
            term: draft.bareTerm(language: language),
            meaning: draft.meaning,
            gender: draft.resolvedGender(language: language),
            transcription: draft.transcription,
            example: draft.example,
            exampleTranslation: draft.exampleTranslation,
            note: draft.note,
            aiWritten: draft.aiWritten(language: language)
        ) else { return }

        switch drawing {
        case .none:
            break
        case .drawing(let data, let strokes):
            Task { await store.attachAssociation(data, strokeCount: strokes, to: entry.id) }
        case .photo(let data, let fileExtension):
            Task { await store.attachPicture(data, fileExtension: fileExtension, to: entry.id) }
        }

        for (slot, take) in takes {
            let output = store.scratchURL()
            Task {
                // Cut once, here: until now the whole recording was kept, so
                // the handles could be pulled back out.
                var source = take.url
                if !take.trim.isWhole,
                   await TakeExporter.trimmed(take.url, from: take.trim.start, to: take.trim.end, into: output) {
                    source = output
                }
                await store.attachAudio(
                    from: source, to: entry.id, kind: .recorded,
                    seconds: take.trim.isWhole ? take.trim.duration : take.trim.length,
                    toExample: slot == .example
                )
                try? FileManager.default.removeItem(at: take.url)
                try? FileManager.default.removeItem(at: output)
            }
        }
        takePlayer.stop()
        takes = [:]
        openMenu = nil
        exampleID = UUID()

        added.insert(entry.id, at: 0)
        draft = WordDraft()
        take(.none)
        draftID = UUID()
        asked = []
        focus = .term
    }
}

private extension View {

    /// In an overlay aligned to the leading edge: stands this before that
    /// edge, `gap` away, instead of on it. Whichever way the row reads.
    func hangs(before gap: CGFloat) -> some View {
        alignmentGuide(.leading) { size in
            size[.trailing] + (size[.trailing] >= size[.leading] ? gap : -gap)
        }
    }

    /// In an overlay aligned to the trailing edge: stands this after that
    /// edge, `gap` away.
    func hangs(after gap: CGFloat) -> some View {
        alignmentGuide(.trailing) { size in
            size[.leading] - (size[.trailing] >= size[.leading] ? gap : -gap)
        }
    }
}
