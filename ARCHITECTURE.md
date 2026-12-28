# Words

A local macOS application for learning foreign vocabulary. One window, one file,
no account. Wordy, the companion, answers through whichever AI the learner chose:
Apple Intelligence, a model downloaded once and run on the Mac, or an API key of
their own. Only the last sends anything away — the card asked about, the chat and
Wordy's memory, to the provider named in the warning shown when it is connected;
the library and the schedule never leave the Mac.

Requires macOS 26; the local models need macOS 27. Built with Xcode 27 (Swift 6.4), SwiftUI, Swift 6 with complete
strict concurrency and `MainActor` default isolation.

## The loop

Create a language → add words → see what is ready today → review → grade how
well the word came back → get the next date. Everything in the app serves that
loop.

## The window

The sidebar is navigation, not selection. Which language is being studied is a
separate question, answered by the switcher above it — a flag, a name, and every
other language behind it. The seven sections are:

- **Home** — what today and tomorrow ask for, which way round the cards are
  asked, the streak, a year of activity, the words that will not stick, and,
  once there is more than one language with a history, how they compare. Until
  each is done or hidden, a **Getting Started** block above it offers the first
  steps: first words, an AI, the Tutor introduction, Words EX.
- **Add Words** — a screen rather than a sheet, because adding is the thing done
  most often. Four ways in: one word at a time, a whole list pasted, dropped or
  chosen from disk, an Anki deck, or a package another copy of Words wrote. The
  one-word side is an empty card rather than a form — every field stands where
  the finished card puts what goes in it, so somebody who has studied a card
  knows what they are making while they make it. The two package sides are the
  same screen with different nouns: choose the file, see what is inside it and
  how a card will come out, say where it goes, watch it arrive.
- **Library** — every word in the language, with the decks under it in the
  sidebar and each deck's subdecks under that. Selecting a deck filters the
  table and narrows the sitting; selecting a deck with subdecks takes them in
  too. What is folded in the sidebar is kept between launches in the app's
  defaults (`sidebar.decksExpanded`, `sidebar.collapsedDecks`), not in the
  library.
- **Chats** — every conversation with Wordy in the language, wherever it was
  started, with an Archive tab; see *Chats* below.
- **Statistics** — the long view: vocabulary by stage, reviews a day, the next
  fortnight's forecast, and how the answers went. Each block explains itself
  behind an ⓘ beside its title (`InfoButton`, the texts in `StatisticsInfo`)
  rather than in small print; every list of shares — the waits, the answers —
  is drawn by one row, `StatisticsRow`.
- **Games** — a shelf of games played with the language's own words: WordFall
  and Dictation, each a cover with its own figures, a deck menu and Play. A
  game is played in the window's main area beside the sidebar, and grows with
  the window.
- **Export** — languages, decks and subdecks ticked into one `.wordspack`; see
  *Handing a deck to somebody* below.

The app's own preferences — how it looks, which AI Wordy answers with, Wordy's
memory and prompts, the languages — are behind ⌘, and behind the button next to the sidebar toggle, which
are the same window. There was briefly a popover there with the one preference
that existed at the time; two doors onto the same room, one of which showed half
of it, is how a learner comes to believe the other half does not exist.

## Three things worth knowing

**Gender is a fact about the word, not an article.** A word carries `f`, `m`,
`n` or `c`; what the language *shows* for that gender belongs to the language,
so the same word in two languages is marked two different ways. There are two
kinds of mark and the difference is not cosmetic — it decides what the voice
reads. German puts a word in front of the noun and you say it: *die Mutter*,
both words. Russian puts nothing in front of anything; its gender is a note a
dictionary prints beside the entry — *жен.* — and reading that aloud would be
reading out a footnote. `GenderMark` is that distinction, and everything
downstream asks it rather than guessing from the language code: speech takes
only the marks that are spoken, the card shows both, in one place.

A language is given articles only when its articles tell its genders *apart*.
Romanian has free indefinite articles and is written with labels anyway,
because *un* is both its masculine and its neuter — a mark that cannot answer
the question it is asked is not a mark. The Scandinavian three print the
*indefinite* article, because their definite one is a suffix on the word
(*bil* → *bilen*) and a preposed *den* would be wrong. French and Italian ask
the word as well as the gender, since the article elides in front of it:
*l'eau*, *lo studente*. Nineteen of the thirty-one languages have rules;
twelve mark no gender at all, which is the honest answer for Turkish or
Japanese rather than a gap.

A learner never has to reach for the gender control: typing "die Mutter" files
the word as *Mutter*, feminine, and the words written that way before the field
existed were lifted the same way when the file was upgraded to format 2 —
and again at format 4, for the eighteen languages that had no rules the first
time round. A typed article is read as the *citation form* it is, which is what
the word field asks for; German *der* is also a feminine dative and Dutch *de*
is the plural of every noun, so somebody filing a declined form gets the gender
of the headword they did not type, and the picker beside the field is how they
put it right. Only a *definite* article is taken off, and only in front of
what looks like a noun: *un peu*, *ein bisschen*, *un momento* and *o que* are
phrases and stay as written, in the import, in the word windows and when an
older library is upgraded. French and Italian *l'* is either gender, so it comes
off without a guess; the indefinite articles are still understood when a
gender column carries them.

**The first screen is a conversation, not a form.** A library with no language
in it has either never been used or has just been emptied, and both want the
same screen — so there is no "has seen the introduction" flag anywhere; the
library already answers the question, and the language the introduction creates
is what makes the answer change. It is gated on the file having really been
read, because a library that failed to open also has no languages in it, and
inviting somebody to start again on top of their own words is the one
unforgivable thing that screen could do.

The introduction's character is Wordy (`WordyView`), one instance for the whole
scene: it only moves (to the middle, small above the card, back to the middle
where it fades as the wordmark forms). `IntroModel` is one `IntroStage` value —
hello, "What are you learning?", "And the meanings?", one live `CardFace` with a
grade, a last line, the wordmark — and nothing is written until the end, when
`LibraryStore.startFirstLanguage` creates the language with no words. The card
is built from `FirstLaunch.sampleEntry` and is never saved; a made-up language
has no text for it and skips it. `CloudShape` and `WordmarkPalette` remain only
for the logo's burst. The first question has the same Continue as the next
step, kept in place and shown once something is typed; Return in the field
answers as before, and the button has no shortcut, or one Return would answer
twice. "Or choose from a list" opens `LanguageChoice`: two columns, so no name
is cut, and a search over the name the Mac uses, the English name, the
language's own name and the code (`LanguageCatalog.matching`).

On a real first launch (no `Library.json` in the data folder, a window wanted,
motion not reduced; `WORDS_INTRO_PRELUDE=1`/`0` forces it on or off) the window
does not simply appear (F50). `PreludeWindowCatcher`, in the window's
background, sets the window's alpha to 0 as it is attached; `PreludeStage`
centres it, waits for `IntroView` to report where its Wordy stands, and plays
the prelude in a clear, borderless `PreludePanel` over the whole screen:
Wordy peeks out from behind the top right corner, notices the learner, hops
out, is glad, jumps to the exact point where the window's Wordy stands, and
draws the window's outline with sparks before its backdrop fills in
(`PreludeScene`). Then the window fades in under the fading panel. A click,
Return, Space or Escape skips to the hand-over; a watchdog shows the window
if anything goes wrong. All timing and geometry is in `Model/IntroPrelude.swift`, on the model's own `PlanePoint` and `PlaneRect` (`Model/Plane.swift`: Foundation alone gives `CGRect` no `midX` and `CGPoint` no equality; `PlaneGeometry.swift` in the prelude's views turns them into CoreGraphics),
(`PreludeTimeline`, `PreludeMoves`, `PreludeOutline`, `PreludeSpark`, `PreludeMark`,
`IntroTyping`) and checked in `Tests/IntroPreludeChecks.swift`.

Wordy's lines in the introduction are typed out (`IntroLine`): the whole text is
laid out at once with the untyped letters clear, so the cloud never resizes;
the field and buttons arrive under it once it has been said. Music and sounds
(`IntroSound`) are synthesised by `Model/IntroScore.swift` from sine waves and
noise, rendered once off the main thread and played through one
`AVAudioEngine` with a reverb; the speaker in the corner turns them off
(`UserDefaults` `intro.sound`). No audio files ship with the app.

After the introduction Home opens with "Getting Started" (`StartBlockView`): a
row per first step — words, an AI for Wordy, Words EX — each with the button
that goes there and "Hide". The rules are `StartBlock.remaining` in `Model`
(`StartSteps.swift`): a step is shown while it is neither done nor hidden, and
the block leaves with its last row. "Done" is never stored; it is read each
time from `StartFacts` — the library has a word, the chosen engine is `ready`,
some browser's permission file points at this copy of Words
(`BrowserConnection.isAnyConnected`). Only "hidden" is kept, by `StartProgress`
in the app's preferences under `start.hidden.<libraryID>`, because preferences
are shared by every data folder and another library must begin from the
beginning. Any library with an undone step sees the block, including one from
before 2.0. The AI and Words EX buttons open the Settings window on the right
tab through `AppSettings.settingsTab`, which `SettingsView` binds its `TabView`
to. (`AppSettings` keeps no theme: Words looks the way the Mac is set
to, and the `appearance` preference of earlier versions is removed at launch.) Every row has one button, so all of them fit at the smallest window; the
words row keeps its other ways in (a first deck from Wordy, Anki, a
`.wordspack`) behind a "More Ways" menu. Home works out the rows itself
(`StartBlockView.remaining`) and tells the block whether its top row leads:
while Today has work, "Start Review" — a plain prominent button beside an
arrow that holds the other ways to study — is the one blue button on the
page, and while the words row is there Today has no "Add Words" of its own.

Home shows nothing about the past before there is one (`HomeData.Panels`):
This Week appears with the first answer anywhere in the library, practice
included, because its streak is the library's; Activity with the first answer
in the language that is not practice, the only kind its squares count.
Statistics is an empty state until the language has an answer, and offers
the step that fills it — "Add Words" or "Start Review"
(`StatisticsData.Blank`).

The fourth row is "Tell Wordy about yourself" (`IntroductionSheet`): a goal, a
level and minutes a day, chosen from lists so it works before any AI is set
up. `LibraryStore.introduce` writes them in one go — the minutes become the
language's `dailyNewLimit` (5, 10, 20, 30; the weekday and weekend overrides
are cleared, reviews stay unlimited), three facts go into Wordy's memory with
the source `introduction`, replacing the ones the last introduction wrote, and
`StartProgress` marks the library as introduced. That mark is the one "done"
that is stored: limits and facts cannot say afterwards where they came from.

"Ask Wordy…" in the words row opens `StarterDeckSheet`, available once the
chosen engine is ready. `StarterDeck` (Model) asks the engine for twenty words
of the level in the format A List reads (`ListPrompt`, no tools, so any engine
can write it), reads the answer with `WordImport`, drops the words the language
already has and hands the rest to `WordyChanges.propose` as an `addWords`
action. From there it is the same card, Apply and Undo as every change of
Wordy's, with every field marked as written by AI. The reading of such a list —
the request's tail, `WordImport`, dropping words already here and lines whose
meaning is the word again, the limit, `propose` — is `WordyWordList`, shared
with a deck on a topic asked for in a chat (`TopicDeck`, below).

Which language somebody means is read from a table of greetings rather than
guessed by a recogniser, because one short word is not enough for one:
*hallo* is German, Dutch, Danish and Norwegian, and a recogniser that picks one
of them picks wrong three times in four. Both scripts are held — *привет* and
*privet* — since somebody who decided this morning to learn Russian has no
Cyrillic keyboard. Where a form is shared the companion asks, and that is the
best moment in the whole sequence rather than a failure of it. What it cannot
place at all it says so about, and offers the list or a language of your own.

**A card holds two languages, so it is laid out in two directions.** Arabic and
Hebrew read right to left and their meanings, written in Russian or English, do
not. So the direction is applied to each run of text in one language — the word
with its mark, the example sentence — rather than to the screen: flipping the
whole card would put the translation's full stop on the wrong end and its
listen button on the wrong side. Which languages those are is asked of the
system rather than listed, like the names and for the same reason. What it
moves is the order of things in a row (the mark to the right of the noun, the
listen button to the left of the sentence) and the base direction a mixed line
is laid against, which is what decides where a sentence's full stop lands. The
gender control is the one place the direction is written out by hand: it is an
AppKit segmented control underneath and lays its segments out left to right
whatever the environment says, so its choices are reversed instead.

**Languages the learner added.** `CustomLanguage` is a name and a flag under a
private-use code, kept in the library document so it travels with an export.
It carries nothing else, because inventing the grammar of a language the app
has never seen is the one thing it must not do: a custom language behaves
exactly like the twelve shipped ones that mark no gender. Its name is asked
for from everywhere — a card's header, a profile's subtitle, the text handed
to the model — so the catalogue holds a registered mirror of what the library
has, written at the two points where the library changes. It cannot be deleted
while a profile is studying it, and because it has no code the system knows,
every installed voice is offered for it rather than none.

**Practice changes nothing.** Going over today's cards again, or an endless
shuffle of a deck, moves no schedule and starts no new word — but it is written
down, marked `isPractice`, and left out of every figure the app shows. Time
spent is time spent; it must simply never be mistaken for the work the scheduler
did.

An endless sitting draws its next card rather than queuing it: every word in
scope carries a weight, the next one is picked at random in proportion to it,
and the weight is what the last answer said about the word. A queue of fixed
length is a loop — answer the first dozen words and they come round for ever
while the rest of the library is never reached — which is exactly what
`EndlessDeck` exists to avoid. A word not yet shown this sitting outweighs one
already known, so the first pass covers new ground; a word answered Again is
worth nine of one answered Good and thirty of one answered Easy; and no weight
is ever nought, so nothing is unreachable. None of it survives the sitting.

**Asking the system anything costs something.** `speechVoices()` is a trip out
of the process — 45 to 105 ms — so the answer is cached, and the Library asks it
once for the whole table rather than once per row. The catalogue of voices that
could still be installed is read from the file macOS publishes for its own
settings, so the list is the system's rather than one written here that would go
stale. Neither can be downloaded by an application: that list leads to System
Settings.

**A word is heard, not stored twice.** A word with a recording of its own plays
that file; a word without one is read by the system voice chosen for its
language. Nothing is generated and kept: a voice can be changed at any moment,
and a library full of files made by last month's voice would be a library that
had quietly gone out of date. What the Library's Audio column shows is
therefore three states — a recording of one's own, the system voice, or nothing
at all because the Mac has no voice for that language.

**A speaker that cannot speak is not drawn.** Nothing in the app offers to say
a word it cannot say: no speaker beside the card, no "P to hear it" under it,
no icon in the Audio column, and no link to System Settings to go and install a
voice that was never published. Georgian is the case that proves it — macOS has
no voice for it and offers none, so a Georgian card carries no sound at all
until the learner records one. What such a word gets instead is a
**transcription**: free text under the word, on the prompt side and the answer
side both, written however its learner writes sounds down — IPA, the sounds
spelled in an alphabet they read, a rhyme. It travels with the word rather than
with the language because it is the word's, and it is never a clue: it sits
with the word wherever the word is, so a card asking for the word keeps it back
until the word is out.

**Stopping is not finishing.** A sitting with a plan is written down after
every answer, so closing the window leaves the queue, the order and the count
exactly where they were, and opening it again says "Resumed" rather than
starting over. A snapshot belongs to one day and to one scope; tomorrow it is
gone, and nothing is lost by that, because a card left unfinished is either
still due or still new and comes back on its own. An endless sitting is not
kept: it is a stream rather than a queue, with no place in it to return to.

**The bar shows what is left, not only how much.** Over the card, the share
that is done is filled in the accent colour, and the rest is tinted, dimmed,
by kind: reviews, new words, and words that come back before the sitting ends
(`StudyMix`, in `Model`). The session works the mix out as it opens and after
each answer, in one pass over the library, never per frame.

**The end of a sitting is a moment, and its figures come from what was
written down** (F52, stage 25i5). `SittingEndView` replaces the system's
"nothing here" view: Wordy pleased, "Remembered N of M", the new words met, the
streak with "+1 today" when this sitting opened the day, one Done at the bottom
(Return and Esc) and a grey "Practice More" with the same menu as Home's
Practice. The figures are `SittingSummary.make` (`Model`), read from the
`ReviewRecord`s of the sitting's cards since it began — a sitting picked up
again counts from the start of its day, so it is counted whole. Remembered is
the *first* answer in the sitting, not Again, and only for cards met before:
Again on a new word is meeting it. Wordy's face is happy whenever something was
answered; it says something only on an occasion (`SittingCheer`: the first
sitting, a round streak, coming back after a break, all of twenty or more
remembered), at most once a day, never in the same words twice running. What
it said is kept per library in the preferences (`CheerMemoryStore`), not in
the library file. The lines are fixed and in the String Catalog: a model would
have to load at the end of every sitting, and would find something to praise
every time.

A sheet whose route changes while it is up — Practice More, Start under Wordy's
answer — is a new sheet (`.id(route.id)` in `RootView`), not the old view handed
new arguments with its old state. The same route again is closed and opened
anew (`Router.present`).

**A learning step still falls inside the day it was set on.** A word answered at
four o'clock is wanted again at ten past, and until then it is unfinished work
rather than finished work — so the day's figures count it, and the queue offers
it. Counting only what is ready *this minute* is what let a review abandoned
half-way report the day as done. Reviews are unaffected: their dates are whole
days already.

**Every word gets its own interval, and the buttons say so in advance.** There
is no ladder of fixed intervals anywhere: two words learned in the same sitting
can end up months apart, because the schedule is read off what each card's own
history says about it. The four grade buttons carry the dates they will give,
worked out by the same code that will then give them — including the few
percent of spread that keeps a hundred words learned together from arriving
together for the rest of their lives, which is why that spread is drawn from a
number the card owns rather than from chance.

**How much forgetting is acceptable is the learner's to decide.** One slider per
language, from 80 % to 97 %, and it is the single number that decides how much
work a day holds. It belongs to the language rather than to the app because
appetite differs, and it is passed into the scheduler rather than stored in it,
because a goal is not an implementation detail.

**A picture is offered to the words that need one, and to no others.** Of the
last five answers on a card, three or more Again or Hard, and the app quietly
offers a board to draw on — after the meaning is on screen, never before, since
a learner who cannot remember the word has nothing to draw a picture of. One
moving window covers both cases worth catching (three bad answers in a row, and
a word lost again and again over a month) and, because it moves, it lets go on
its own: three good answers push the bad ones out and the offer stops appearing
without anybody dismissing it. Once a drawing exists, that same rule decides
whether it is shown as a hint *before* the answer.

**The daily allowance belongs to whatever is being studied.** A deck spends its
own, counted against its own limit, so working through one shelf does not use up
another's day. The language-wide figure can therefore read nought while a deck
still has words to start — which is the point of studying a deck at all. A
subdeck that sets no limit works to the deck it sits in before it works to the
language, and a deck studied as a whole counts every word started in any of its
subdecks against its own limit.

**Decks go two levels deep, and a deck contains its subdecks.** "Germany" holds
"A1" and "A2"; "A1" holds words and nothing else. Studying "Germany", counting
it, filtering the table by it or playing a game with it all take in its
subdecks, and a word can still be filed in "Germany" itself. A third level is
where a sidebar stops being a map, and every list of decks in the app would
have to learn to draw a tree — so everywhere but the sidebar a subdeck is named
by where it sits, "Germany › A1", and listed straight after its deck. Taking a
deck away never takes a word: a subdeck's words go up into its deck, and a deck
at the top takes its subdecks with it and leaves every word in the language.
The sheet that makes a deck shows the sidebar as it is about to look, and can
make the subdecks in the same breath, because a structure is easier to see
than to describe.

**A limit on reviews moves work; it does not remove it.** A language can cap
the cards it takes on from earlier days — none by default, because whatever a
limit holds back is simply still due tomorrow. It is counted from the cards
themselves (a word from an earlier day, answered today, once however often it
lapses) and across the whole language rather than per deck: new words are a
shelf's business, reviews are the cost of everything already learned. Work
already begun today — a word met this morning, one forgotten an hour ago —
always continues, so a limit never leaves a word half-learned. What is held
back is what can best afford to wait: the earliest-due cards go first.

**"I want more" — Study More Today… in the menus — changes today and nothing else.** Once the day's cards are
done, the learner can add new words and reviews to today without touching the
settings. The new words are a number added to every allowance for the day; the
reviews are a list of cards chosen at the moment of asking — first whatever the
review limit held back, then the words due soonest — and each leaves the list
by being answered. Bringing a word forward is a real review, asked for out
loud, and FSRS measures the gap that actually passed, so a word answered early
gains less from it. The extra is stamped with its day and ignored on any other,
which is how tomorrow stays an ordinary day.

## Layers

```
Words/
  App/            The window, the menu bar, the sidebar, the language switcher
  AI/             The engines Wordy answers through (Apple, local, API), keys, downloads
  Bridge/         The browser bridge's side in the app: the socket, the requests, idling
  DesignSystem/   Palette, Metrics, surfaces, empty states, activity calendar and its layout
  Model/          Languages, decks, words, cards, gender, import, audio, history, insights
  Services/       Speaking a word aloud, and recording one
  Scheduling/     When a card is next wanted
  Persistence/    The library on disk, and the store the interface talks to
  Anki/           Reading Anki packages, and guessing where their fields go
  Exchange/       Zip, and the package Words writes for another copy of itself
  Features/       Intro, Home, Words (add + edit), Library (+ decks), Statistics, Study,
                  Chats, Wordy, Companion (settings, examples), Games (+ Dictation), Export,
                  Language, Association, Audio, Updates (the button)
  Resources/      Assets, Wordy's body, the String Catalog
Bridge/           The broker Chrome starts (words-bridge): a relay to the app's socket
Tests/            Checks for everything above that has no window in it
Packages/
  WordFallSDK/    The game, as its developer ships it: a local Swift package
  WordsCompanion/ Installing and running a language model on this Mac (MLX)
  AppUpdates/     Finding and installing a newer Words (Sparkle)
Config/           The Info.plist keys Xcode has no build setting for
```

The dependency direction is one way: `Features` and `App` know about `AI`
(the engines that answer, and which one is chosen) and `Persistence`; `AI` knows
about `Model`; `Persistence` knows about `Anki`, `Exchange`, `Model` and
`Scheduling`, and `Model` and `Scheduling` know about nothing but Foundation and the Swift standard library (`Synchronization` included) — no windows, no platform services.
`Anki` and `Exchange` add only what macOS ships — SQLite and the Compression
framework. That is what lets the whole
learning loop be checked without launching the application.

### Model

`Library` is the entire document: `profiles`, `decks`, `entries`, `reviews`,
and the `sessions` that were stopped rather than finished. A
`LanguageProfile` is a language being learned, the language its meanings are
written in (the two may be the same: English explained in English), and the flag
it is recognised by. A `Deck` is a shelf inside one
language, with an optional parent and an icon — a system symbol, which tints
like every other sidebar row, or an emoji, drawn as itself. A word may sit on
one deck or on none. Deleting a deck asks which of two things was meant: a deck
made by hand is a shelf, and its words move up a level; a deck that arrived as a
package is the words, and they go with it — recordings, photos and drawings
included, review history kept. Files are only ever deleted once nothing left in
the library points at them, so two words sharing one recording can never cost
each other their sound. `DeckScope` is what studying a deck is drawn from — the deck,
its subdecks, and the limit it works to — worked out by the library, which is
the only thing that knows which decks sit inside which, and handed to the
queue, which then never has to ask. The tree is repaired whenever a file is
read: a link to a deck that is not there, to itself, to another language or
from a third level brings that deck to the top, and nothing is deleted.
Repairs made while decks are being written one at a time tolerate a parent that
has not arrived yet, so the result never depends on the order of two lines. An `Entry` is a
word, its meaning, a note, and the `Card`s asked about it — one `.recognition`
card today, with `.production`, audio, images and other exercises fitting the
same shape later. Deleting a word takes its cards with it; the review history is
never deleted, because it is a record of study that happened.

Two fields on an `Entry` say where it stands rather than what it means, and both
are absent on an ordinary typed-in word, so a library of those looks exactly as
it did before either existed. `kind` marks an entry that is studied like a word
but is not one — `.phrase`, a line of dialogue somebody could not make out. It
is scheduled, asked in reviews and dictated like anything else, and kept out of
exactly two places: a game, where its length among three answers would give the
answer away, and the screen offering to write an example for words that have
none, which it has no use for. It is read out of a package as a string and
turned into a case afterwards, so a kind a later version invents leaves the word
readable as an ordinary one rather than refusing the file. `EntrySource` is
where the word was picked up — a label like "Friends S02E05 · 12:34" and,
sometimes, somewhere to go back to. It is a field rather than a line at the end
of the note because the note is drawn on the back of a card as plain text, and
an address in it is a long string nobody can follow; given its own line the card
can make the label the thing you click. Only `http` and `https` are offered as
links: the package it arrived in was written by another program, and a
`file:///` behind a friendly label is the oldest trick there is.

A third field, `aiFields` (library format 5), says which text fields Wordy wrote
and nobody has changed since. It is
read through plain strings and forgiven if it is anything but a list, so a mark
a later version invents never refuses the file, and it is written only when
there is something to say. Code outside `Entry` reads and sets it as the set
`aiWritten`, which drops repeats and fields with nothing in them. The rule is
per field (`AIMark.kept`): an example Wordy wrote is marked only if the text
that is saved is still, spaces aside, the text Wordy wrote, and
`Library.editEntry` takes the mark off any field whose text a hand changed. The
mark travels in a `.wordspack` (format stays 1) and with the example a package
fills into a word. It is drawn by `WordyMark`, a still `WordyView`, beside the
example and translation in the word editor and nowhere else: the card and the
Library table stay clean.

`EndlessDeck` is the order of an endless sitting, and the one place in the app
where chance decides anything. It is a value with an injectable generator, so
the checks below can assert what a distribution does rather than hoping.

`WordImport` reads a pasted or dropped list — `word;meaning;gender;
[transcription];example;translation;note`, everything after the meaning
optional. Two of those fields are recognised rather than positioned, which is
what lets the format grow without every list written against the old one
breaking: the gender by being `f`, `m` or `n`, so a third field that is not one
of those is an example; the transcription by the brackets it is written in —
`[ˈvasɐ]`, `/ˈvasɐ/` — which no example sentence is, so it needs no column of
its own and no empty one when it is missing. An empty column kept for a field
the language does not have (a gender, in a language with none) is dropped, so
that a note written last is read as the note. So is the transcription column
the hint itself shows, left empty (`Bahnsteig;platform;m;;Der Zug…;The
train…`): a translation of an example nobody wrote means nothing, so an empty
field with text after it is that column, not an empty example — read the other
way, the sentence would become the translation and the translation the note.
The preview shows the example, its translation and the note under the word, so
a field that still lands in the wrong place is seen before the import. It forgives what a person's file
actually contains — blank lines, Markdown headings and bullets, tabs, a dash
where a semicolon should be — and reports
what it could not read instead of guessing. Nothing is added until the plan has
been shown: how many words, which are already in the language, which lines were
skipped.

`ListHint` is the grey text in an empty A List box (and in Dictation's Your
Sentences): example lines for English, German, French, Spanish, Italian and
Russian, with the meanings in the profile's meanings language when that is one
of the six and in English otherwise; any other language is shown the format
alone. The checks read its lines with `WordImport`, so it cannot promise what the
import would not accept.

`ListPrompt` writes the instructions A List offers to copy into an AI chat: the
format and nothing else, for the language's own names, genders and articles —
the request itself is the learner's to write underneath. It is written from the
parser's rules rather than beside them, and the checks read lines built the way
the prompt describes, so the two cannot drift apart unnoticed. A learner's edited
version is kept on the language; the standard one is never stored, so a learner
who never changed it gets the standard one as it improves. The code fences an
AI puts round a list are skipped by the import.

### Handing a deck to somebody

A library that can only be filled is half a library. `Exchange` is the other
half: `.wordspack`, a plain zip holding `words.json` and a `Media/` folder, with
a `README.txt` saying what it is for whoever opens it without the app. The JSON
is the library's own types — languages, decks, words, reviews — encoded as the
library encodes them, so nothing is lost in translation and nothing has to be
kept in step by hand. `format` is the promise: a package from a later version
says so and is refused, rather than read wrongly.

`ZipArchive` reads; `ZipWriter` writes, entry by entry so an archive is never
held in memory whole. Text is deflated and media is not: a JPEG deflates to
slightly more than it started as. A package holds at most 65,534 files and
4 GB (there is no zip64; `ZipArchive` would not read it): `ZipWriter` and
`WordsPackage.write` refuse beyond that with `ZipWriter.Failure` before the
file at the destination is touched. The package is written beside the chosen
file under a `.partial` name and put in its place only once whole
(`replaceItemAt`), so a failed export leaves the previous file as it was.
`ZipArchive` checks the CRC32 of every entry it reads and refuses an entry
that claims more than 2 GiB, or more than deflate can expand its bytes to.

What counts as the same word or deck is `Sameness` in `Model` — one rule for
the text import, the package import, `.wordsremove`, matching recordings and
the Anki import: case, width and Unicode composition are ignored; accents are
not ("schon" is not "schön"). Deck names, and the deck path in `.wordsremove`,
are compared the same way.

- **What goes.** `ExportPlan` turns a set of ticks into a package. A deck keeps
  the deck above it only when that one is coming too, so exporting "A1" hands
  over "A1" rather than an empty "Germany" with something hidden inside it.
  Each kind of file can be left behind on its own — the words stay and the
  links come off them — and so can the schedule, which is off by default:
  a deck that arrives already half-learned by somebody else is a deck with a
  wrong schedule. The voice identifier never travels; it is a fact about a Mac.
- **What arrives.** `PackageImport` works out the whole of an import before
  anything is written, and gives everything new identifiers. A package is
  somebody else's library, and keeping its identifiers would let an import
  overwrite a word already here — including its schedule, the one thing in the
  app that cannot be got back. New identifiers make an import a thing that only
  ever adds; words are matched by how they are spelled, so opening the same
  package twice adds nothing the second time, and a deck of a name already in
  that place is that deck rather than a second one. A word with no meaning is
  left out and counted (`Plan.incomplete`), and a package with two languages
  under one identifier is refused as damaged.
- **A word already here is filled in, never replaced.** Only ever adding does
  not have to mean only ever adding *words*. Somebody who has studied
  *wiederholen* for a year and then hears it said in a film should end up with
  the year's schedule and the actor's voice, not a choice between them — so a
  duplicate is no longer simply skipped. `PackageImport.EntryUpdate` is the
  whole of what a package may do to a word that is here: an empty example takes
  the package's, together with its translation, because half of one sentence
  under half of another is worse than a gap; the voice saying that sentence is
  attached only where the sentence on the card is the sentence the clip says,
  and a recording of the word only where there is none, because the word is
  spelled the same here as there; where it was picked up is kept only where
  something of the package's is now on the card to have come from there. There
  is no field in that update for a meaning, a note, a deck or a card, which is
  how the schedule is safe: not by a rule that could be got wrong, but by
  there being nothing to write it with. Every field is asked again whether it
  is still empty at the moment of writing, so a card answered between the
  preview and the button keeps the answer it was given, and a word deleted in
  between is simply not there. A file is renamed — and so promised a place in
  the library — only once its clip is actually being attached, so a package
  that changes nothing leaves nothing behind.
- **Files before words.** The store writes the media first and the words after,
  so nothing ever points at a file that is not there; a file that cannot be
  written is dropped from the word that wanted it. A file missing from the
  library at export time is reported and left out rather than failing the
  export — a lost photograph is not a reason to lose a thousand words.
- **Two paths.** Export opens on a choice at the top: Share Decks or Back Up
  Library (`ExportModel.Path`, remembered). Sharing is the tree of ticks with
  the schedule left behind unless asked for. A backup asks nothing —
  `ExportSelection.everything(in:)` is every deck, every word in no deck, every
  kind of file and the progress — because a copy for oneself or for another Mac
  that quietly lost the schedule would lose the one thing that cannot be typed
  in again. Both write the same `.wordspack`; the button is in the window's
  toolbar, not in a bar along the bottom edge, and what was written is said at
  the top of the page with a way to show the file in the Finder.
- **Where it is.** Export is its own section, showing every language at once
  rather than the one being studied: the deck somebody wants to hand over is
  often not the one they are in. Opening a package is a fourth side of Add
  Words, because that is where adding words already lives.
- **Statistics out.** Export also writes one language's statistics, as of the
  moment it is saved: a PDF for a teacher and a JSON file for an AI
  (`StatisticsExport`). `StudyReport` (`Model`) is what the PDF says: the last
  seven days one by one (ending yesterday while today is still untouched), the
  last thirty in sum and by calendar week, the vocabulary, the words learned and
  the words forgotten most. `StudyReportPDF` draws its A4 pages with SwiftUI
  through `ImageRenderer` into a vector PDF, in fixed light colours. `StudyExport`
  (`Model`) is the JSON: every day with anything in it, every word with its
  scheduler state and its answers as letters, totals over four periods, the
  remembering tables, the forecast, and notes on what each field means, in
  English for a model; keys sorted, so the same history gives the same bytes.
  Both count by the screens' own rules (`StudyTally`, `StudyTime`,
  `TrueRetention`), so neither can disagree with Statistics.

`Speaker` plays recordings through `LevelledPlayer`, which brings each to the
voice's loudness: `Loudness` (`Model`) measures a clip once — short blocks,
silence and the loudest tenth left out — and the gain goes into the PreGain of
Apple's peak limiter, which keeps a boosted spike under full scale. Film lines
from Words EX come in 15–20 dB under the voice; without this the example after
a word was barely heard. The Library plays a word's example from a second
button in its Audio column (`Speaker.speakingExample` tells the two apart).

`Speaker` decides how a word is said — its own file or the language's voice, the
article included, and the example sentence after it if the language is set to
read it — so no screen has to know which. `Recorder` writes the learner's own voice to a
temporary file, and only a recording that is kept is copied into the library. A
recording stops at 20 seconds (`RecordingRules`); one that stops by itself is not
thrown away but waits on a `RecordingShelf` for the open editor to collect it and say
it was cut, a microphone that will not start gives a reason, and an editor that goes
away stops the recording and removes its file.
Both live in `Services`, both are given to the interface through the
environment, and neither knows anything about the vocabulary.

Files that belong to a word — a recording of the word, a recording of its
example, a photograph or a drawing — live in `Media/` beside the library rather
than inside a document that is meant to stay readable, and go when the word goes.
Their kind is read from their first bytes (`MediaKind`), not from their names:
decks in the wild carry pictures called `photo.jpg!d`.

A word has **one place for a picture**, filled one of two ways. A `Picture` is a
photograph and is part of the word: shown with it on every card, before the
answer and after. An `Association` is a drawing the learner made, and it is
offered rather than shown. The store keeps them apart — a photo put on a drawn
word replaces the drawing, and a word with a photo is not given a drawing — so
the card never has two images competing for one memory.

`Association` is a drawing hung on a word. What the model holds is a path, a
stroke count and a date; the drawing itself is a file in Apple's own format —
`PKDrawing`'s data representation, the type PencilKit reads and writes — named
after the word it belongs to. That is what makes it portable: an association is
a document in its own right, readable by anything that understands the format,
and a library exported as a folder carries its drawings unchanged with no
conversion step to write. `AssociationPrompt` holds the rule for when one is
worth offering, and is checked without a window like everything else here.

`Insights` turns that history into everything the Home and Statistics screens
show: the activity calendar, today's and tomorrow's plan, the words that keep
being forgotten, the forecast, the accuracy. Pure functions over the model, so
no view counts anything for itself and every number on screen can be checked
without a window.

Nothing here is worked out in a view's `body`. `LibraryStore.revision` moves with
every change to the library; each screen that reads the whole library has a type
without SwiftUI that works its figures out together (`Library.deckCounts` for the
sidebar, `LibraryTable` for the vocabulary, `HomeData` (with `StudyTally`, the history of a
language by day, kept until the library changes: Home adds any week up from seven of its
days, `StudyWeek`), `StatisticsData` (the charts take their pages from its counts by day,
`ChartPage`),
`ExportModel`) and keeps them in a `Memo` under a key made of the revision and
everything else the answer depends on — the language, the sort, the day. A click
on a row changes none of those, so it costs nothing. The streak, the calendar and
the statistics read `ReviewTally`, the history counted by day in one pass, rather
than walking every answer for each figure.

Home's "See All" opens the Library with only the hard words
(`Router.showHardWords`, `Insights.isDifficult`). The filter is the router's and
lasts until something else is selected; it is not kept between launches.

What is waiting depends on the day, not the minute: a card is due today when its
date falls before today ends, and the new-word allowance, the review limit,
today's extra and today's stopped sitting are all counted by day. So
`LibraryStore.deckCounts` and `studyMenuFigures` (what the Study menu quotes
besides its counts) are kept until the library changes or the day turns, and the
half-minute tick of `AppClock` costs nothing. Every screen that quotes a count —
the sidebar, the Study menu and its per-deck labels, the Library's subtitle,
Home — reads it from there. `StudyQueue` works out the day once
(`CalendarDay`, a half-open range) instead of asking the calendar about every
card, and counts what is due without planning it in order when no review limit
applies. `Scripts/make-big-library.sh` writes a library of 20 000 words and
100 000 answers, and an Anki deck of 50 000 notes, to measure this on;
`Scripts/profile-bursts.py` reads a Time Profiler trace and lists every stretch
the main thread did not come back to the run loop.

`TrueRetention` answers the one question the rest of the app takes on trust:
whether the schedule keeps its promise. The learner asks for a share of words to
still be there when they come round — nine in ten by default — and this counts
the share that was. Anki shows the same figure under the name true retention,
and the word that matters in it is *true*: only a scheduled review of a card
that had been waiting on an interval is counted. A learning step answered three
minutes after the last one is not a memory being tested, practice is chosen
rather than asked for, and counting either would quietly turn a hard month into
a good one. The screen cuts it three ways — the last month against the goal, by
how long the word had waited, and over time with young cards and known ones
apart — because a figure that is fine on three days and poor on three months is
not a memory problem but a scheduling one, and the two want different answers.
It also measures the app's own rule rather than FSRS's: the words answered Easy
on sight, set aside for a month on that alone, counted separately so that the
rule can be judged.

`StudySnapshot` is a sitting that was left: the cards still in front of it, the
ones already done, the count it started with, and the day it belongs to. At most
one per language, deck and mode; writing a new one throws away everything that
is no longer today's.

`DailyExtra` is today's "I want more" for one language: a number of extra new
words and a list of cards brought into the day. At most one per language, never
older than today, and thrown away the moment a newer one is written.

`Library.recordReview` is the whole learning loop in one method: the scheduler
decides the new state, the card takes it, the history gets a line. It lives in
the model so it can be tested without a window.

### Scheduling

`ReviewScheduler` is a protocol with one method, and the split beneath it is the
point of the layer.

`FSRS` is the memory model and knows nothing else: no stages, no clock, no
calendar. Two numbers describe a card — **stability**, the days it can go before
recall falls to nine in ten, and **difficulty**, from 1 to 10 — and every answer
moves both. The formulas and the twenty-one default weights are FSRS-6 as
published by the open-spaced-repetition project and shipped with Anki. They are
written out rather than pulled from a package: this is one page of arithmetic,
it is stable across versions, and every line of it is checked. What is *not*
here is the optimiser that fits the weights to one person's history; the
published defaults are used until it exists, which is FSRS's own advice for the
first several hundred reviews, and only `FSRS.defaultWeights` has to change
after that.

`FSRSScheduler` knows about the day: learning steps of 3 and 15 minutes, one
relearning step of 10 minutes, a floor of one day after a lapse, whole-day
intervals landing at midnight, and a ceiling of a hundred years. It is
configured by a value, not by constants scattered through it.

Easy as the very first answer a word ever gets is "I Know This Word" on the
button, and the scheduler treats it as that rather than as a quick recall:
there is nothing yet for the word to have come quickly compared with. The
memory is declared instead of measured — the stability that puts the word a
month out at the learner's own retention, and the difficulty of an easy word —
so it lands past the three weeks that count as known well, and from then on it
is an ordinary card that can lapse like any other. Every later Easy is the
ordinary one. Only a sitting that counts offers it: practice changes nothing,
so its Easy stays Easy.

`ScheduleMigration` replays a card's whole history through the new arithmetic
when a library written by the old algorithm is opened. Nothing is guessed and no
due date moves — which is what the review history has been kept for since the
first day.

No screen computes a date, and no screen asks how an interval was reached.

`StudyQueue` decides what a sitting is made of — learning first, then reviews
oldest first, then as many new words as the day's allowance permits — which is a
separate question from when a card is ready, and is kept in a separate file.
New words come in the order they were added, or, if the language asks for it,
in a random order drawn from each card's own fixed number and the date: the
same words all day, so a sitting stopped and begun again goes on with them,
and a different handful tomorrow.

`StudyDirection` turns a language's cards around — the meaning shown, the word
recalled — or mixes the two, and is chosen beside Start Review. It is the same
card and the same schedule asked from the other side, not a second card: the
learner asked to practise the other way, not for twice the reviews. A mixed
sitting draws each card's side from the card and a number of the sitting's own,
so a word being learned keeps its side between steps. Sound never moves: it is
always the word and the example, and always after the answer, because the
meaning is what the learner already speaks.

`Streak` counts days in a row from the history of answers — any answer, practice
included, in any language: a streak is about coming back. The only part of it
that is stored is `Library.streakFreezes`, because a freeze is a decision rather
than something that happened. Two a week, for today only, and only when there is
a streak for it to keep; a frozen day keeps the run without adding to it, and a
frozen day that was studied after all counts as studied and gives its freeze
back.

### Persistence

One JSON file at `~/Library/Application Support/Words/Library.json`, written by
an actor through a temporary file and an atomic replace. A file that cannot be
decoded is moved aside intact, never overwritten. `LibraryStore` holds the one
in-memory copy, autosaves 800 ms after the last change, and saves immediately
when a session ends or the app quits. Saves run one after another: one asked
for while another is writing waits for it, and the store keeps the task of the
write in flight so that other work (the inbox, below) can wait for it too.

Reading is forgiving about what it may be forgiving about, and strict about the
rest. A file stamped with a format *newer* than `Library.currentFormatVersion`
is refused (`Library.ReadError.newerFormat`) and set aside intact as
`Library (newer version …).json`: reading it as current would drop the fields
this build does not know at the next save. Inside a file of the right version,
a value this build cannot name never fails the whole library — a string-backed
enumeration is read through its raw value (`decodeKnown`) and replaced by a
safe one, and a card or an interrupted sitting of a kind that does not exist
here is left out of its list (`UnknownValue`, `decodeDroppingUnknown`). The
history keeps every record. Words and decks filed under a language the file
does not list are not dropped: the language is brought back as "Recovered
words" (code `und`) so they appear and are written out again. The Dictation
progress file reads the same way: every key optional, unfamiliar hints and
sources replaced or stepped over.

Saving and quitting. After a read that failed, the in-memory library is an
empty stand-in, so `saveNow` and the autosave do nothing until a `load` succeeds
(a file that is only temporarily out of reach is never replaced by it). A save
that fails leaves `saveState = .failed(WriteProblem)`; the window shows a bar
across the top (`SaveFailureBanner`) until a save works, and the next change
tries again. `WriteProblem` (Persistence) reads the error's code, and the codes
of the errors it wraps, into one of five kinds — no permission, read-only disk,
full disk, folder gone, other — and the bar says that in the app's own words,
with the folder's path and Show in Finder (the nearest folder still on disk);
the system's text, which names the temporary file, is only its tooltip. The
Dictation's progress file reports the same way, and so does the dialog at quit.
A
file that could not be copied into the library (a recording, a photo, a drawing)
is not a failed save: `attachAudio`, `attachPicture` and `attachAssociation` set
`mediaFailure` instead, shown by `MediaFailureNotice` until it is dismissed, and
leave `saveState` alone. A
word's recordings and photos are not deleted when the word is: `discard` only
marks them, and they are removed after the library without them has been written
(`removeWrittenOff`), so a failed or interrupted write leaves files the disk's
library still points at. `.wordsremove` goes through the same path. When a
library file was moved aside (`Library (unreadable …).json`, `Library (newer
version …).json`) the store lists it (`setAside`) and the window says where it
is (`SetAsideNotice`) on the introduction and in the app, until dismissed. A
file with the open library's own `libraryID` was put back since and is not
listed. The notices sit above the detail column rather than the split view,
which does not pass an outer inset on to its columns.
Quitting (`AppDelegate.applicationShouldTerminate`) waits for the library
(`saveForQuit`), WordFall (`WortfallHost.flushAll`) and every open
`DictationStore` (`DictationStore.flushAll`); if any write failed it asks —
Try Again, Don't Quit, Quit Without Saving — instead of closing. `DictationStore`
writes one state after another, reports a failed write (`writeFailure`), and
tells a progress file that exists but cannot be read from one that is not there:
the first is never replaced.

Dates a card is due are whole calendar days from the start of the day it was
answered (`Calendar.date(byAdding: .day)`), not 86 400 seconds, so the night the
clocks change does not move a due date by one.

### Chats

Every conversation with Wordy that has a question in it is one file,
`Chats/<id>.json`, beside the library. `Chat` (in `Model`) knows where it began,
the card (id, word and meaning as they were), the language pair, the AI that
answered last and the messages; errors shown in the chat are kept with a flag
and never sent to a model. Reading forgives what it can (an unknown origin is a
free chat, a message of an unknown role is dropped) and refuses a format newer
than `Chat.currentFormat`. `ChatStore` writes one file after another through
`AtomicFile` (the same temporary-file-and-swap the library uses), waits for them
at quit, and reads every file it can: one it cannot read is named in
`Shelf.unreadable` and left untouched. Whether a chat's word still exists is
worked out on reading (`Chat.cardStatus(in:)`), never stored. A chat put away
into Archive carries `archivedAt` (optional; absent reads as current) and keeps
its place by date. The Chats section shows the current chats or Archive; a
click picks one chat and opens it, ⌘- and ⇧-click pick several, and Select in
a chat's menu starts picking where every plain click adds or removes one and
nothing opens; Esc ends it (`ChatPicking`, in `Model`, so the rules are checked
without a window). The picked chats are archived, brought back or deleted
together. Archiving closes the open chat first, so it
cannot write itself back without the field.

`CardAssistant` writes its conversation when a question is asked and again when
the answer ends; starting over closes the file and the next question opens
another, while "answer with another AI" goes on in the same one.

`ChatContext` is the arithmetic of a conversation's context without a model: the
window of each engine and the Mac-dependent advice mark, a generous token
estimate, `slice` (the card and the question always stay, of the history the
latest whole turns), the plan to compact and the ring's fill and colour.

A conversation goes on from its file (stage 13a). `AIEngine.makeSession` takes a
`history` of `AIHistoryEntry` (only answered turns, never the errors shown in the
chat): Apple Intelligence and the MLX models start a `LanguageModelSession` from a
`Transcript` (`TranscriptHistory`), `APISession` starts with it as its own
history. The summary of a compaction and the card go in the session's first
prompt, not in its instructions. Before each question `CardAssistant.prepare`
checks `ChatContext.needsCompaction`; if the request would not fit, the model
summarises the older turns (`Chat.compaction`, written with the chat), and when it
cannot, `ChatContext.slice` cuts the history without a model and says so in the
prompt. The ring in the chat's field shows `CardAssistant.gauge` as a filled
sector in a thin circle — not an arc, which beside the send button reads as a
spinner — in the accent colour turning red past half; its popover offers
Compact. Changing the AI, in Settings or by "answer with", builds a new
`CardAssistant` on the same `Chat`, so the new engine is given what was said.

The Chats section (`Features/Chats`) lists the chats of the current language
(`ChatStore.loadAll`, filtered by `profileID`, searched by `ChatSearch`) and opens
one in the same `AssistantPanel` as beside a card, on a `CardAssistant` built from
the chat: the card is rebuilt from the library (`CardBrief(entry:)`) or, for a
deleted word, from what the chat remembers. A chat with no card is a free chat
(`entryID` and `card` are optional; the instructions do not mention a card).
`Library.put(answer:as:on:)` puts an answer on the card's note or example and keeps
the AI mark honest. On its own page (`fullPage`) the conversation is one
column centred in the pane, `AssistantPanel.pageColumn` wide — the text inside
its margins is `Metrics.readableWidth`, so a line of an answer stays a line
that can be read — and the field under it is as wide.

### Wordy's memory

What Wordy remembers about the learner is one file, `Wordy/Memory.json`
(`WordyMemory` in `Model`; format 1). It holds the `isOn` switch and a list of
`MemoryFact`s: a one-line text of at most 200 characters, a section (general, or
the id of a language profile), a source (`chat`, `introduction`, `learner`), the
chat it came from and a date. A section keeps at most 40 facts, the oldest going
first, and a duplicate (case and accents ignored) is not written. `MemoryStore`
(`Persistence`) is its only writer: it writes through `AtomicFile`, one write after
another, waits for them at quit, and refuses changes before `load()` has run. A file
it cannot read, or one of a newer format, is renamed `Memory-unreadable-<date>.json`
and memory starts empty. Every change raises `revision`.

`CardAssistant` builds its instructions from the base text plus
`MemoryText.block`: the facts the profile may see (its own and the general ones,
newest first) and `LearnerTrends` (hard words, minutes and days of the last week,
the usual time of day, all worked out from `Library.reviews` when the chat opens
and never stored), cut to a budget of `min(800, window / 8)` tokens. With memory
off, the block is empty. A session remembers the `revision` it was made with; when
the memory has changed since, the next question starts a new session from the same
history. After an answer (never an error, never on Apple Intelligence) the
assistant asks the same model, in a session of its own, for at most one lasting
fact in a fixed one-line form (`MemoryText.parse`); a fact found is remembered and
a `MemoryMark` is added to the chat, shown as a quiet line above the answer where
the learner can edit or forget the fact. A new question puts the reading in
progress aside.

Settings › Wordy (`Features/Wordy/WordySettings.swift`) lists every fact by section
(general, each profile that has facts, languages no longer in the library) and edits,
removes, adds or forgets them all through `MemoryStore`; "forget everything" clears
`Memory.json`'s facts only.

### Wordy's prompts

Every instruction the app gives a model is a template in `Model/WordyPrompts.swift`
(F41): a `PromptKey` with a group, an English standard text, the placeholders the
app fills, and — for the five prompts whose answer the app parses (memory
extraction, word list, example sentence, card fill, dictation phrases) — the parts
of the text that describe that answer. `WordyPrompts.render` fills `{name}` with a
value; a value of `nil` takes the placeholder's whole line out ("- has studied
{streak_days} days in a row." on the first day), a name with no value stays as
typed. The alternatives the app chooses between are prompts too: the tutor's
`{study_mode}`, `{focus}` and `{library}` are `tutorReview`/`tutorPractice`,
`tutorCard`/`tutorFreeChat`, `tutorSearch`/`tutorNoSearch`; `{by_hand}` in `acting`
and `cannotAct` is `byHand`. Lines the app works out from the language (the
list's format and gender column, the length of an example, the labelled lines of
a card fill) are values. Unchanged, every prompt is byte for byte the text the app
sent before templates: `Tests/WordyPromptChecks.swift` holds them to
`Tests/Fixtures/wordy-prompts.txt`, taken from the code before the change.

The set in use is registered once (`WordyPrompts.register`, a `Mutex`, like
`LanguageCatalog.register`) and every builder takes `prompts: WordyPrompts = .current`,
so chats, games, sheets and the bridge's chat get a learner's changes without the
set being handed down through views; the checks, which register nothing, measure
the standard set. `PromptStore` (`Persistence`) reads and
writes `Wordy/Prompts.json` and registers what it holds: only the prompts that
differ from the standard, each with the FNV-1a fingerprint of the standard it
replaced, so an improved standard reaches everyone who never changed it and a
prompt changed from an older one is marked (`outdated`). Setting a prompt to its
standard text removes it; with nothing changed there is no file. A file it cannot
read is renamed `Prompts-unreadable-<date>.json`; keys of a newer version are kept
and written back. `BridgeHost` owns the store, so it is read with a window or
without one. Tools are prompts too (group `tools`): a tool's description, then one
line per parameter beginning with its name; `WordyPrompts.described` gives an
`AITool` those texts and keeps its names, `isRequired` and `choices` from
`WordyTools.all`, so a change cannot break the schema (a parameter without a line is
described by nothing and reported). So is what goes beside a question (group
`question`): the card or dictation phrase on screen, whether it is turned over, the
answer to keep back (`keepsAnswerHidden`), library facts, the question, the reply
language, the summary and the Apply / Not now / Undo notes. A line that is there only
on a condition carries a placeholder whose value is empty, or `nil` to drop it
(`{when_picture}`). The editor is a window of its own, "Wordy’s Prompts"
(`Features/Wordy/PromptEditor.swift`, opened from Settings › Wordy): a warning until
the learner ticks "Don’t ask again", the prompts by group, the text of one with its
placeholders as buttons and `WordyPrompts.report` under it, Restore Standard and
Restore All. A change is kept 0.4 s after the last key and when the prompt is left.
The names, uses and placeholder notes people read are in
`Features/Wordy/PromptTexts.swift`, from the String Catalog. A List's "AI Prompt…" (`ListPrompt.standard`, `LanguageProfile.listPrompt`)
is for another AI's chat and stays apart.

### Wordy's actions

What Wordy may change (F29) is plain `Model` code, checked without a window.
`WordyTools.action(from:profileID:in:)` turns a tool call (`WordyToolCall`: a name
and string arguments) into a `WordyAction` — add words to a deck, change fields of
words, change study settings — or a `WordyRefusal`. A tool named like a deletion,
a reset or the history, and any argument named like a schedule or the history
(`due`, `stability`, `cards`, `reviews`…), is refused with `forbidden(...)` and a
sentence that says how to do it by hand. `WordyChanges.propose` then works out a
`WordyProposal` — the new deck, the new words, the examples a word already here is
given, the fields as they are and as they will be, the settings before and after —
and writes nothing. `apply` writes it on a copy of the library and gives the copy
back only if a comparison with the original finds no word or deck gone, no card
changed, no new word that is not new, no answer or session touched and no profile
changed beyond its six study settings (`StudySettings`); otherwise it returns
`forbidden` and the library is as it was. A field changed by the learner between
the proposal and Apply is skipped. Every field written is marked as Wordy's
(`aiWritten`, F30).

A word that is already in the language is never replaced or moved: it may be given
an example when it has none. That rule is `DuplicateFill`, shared with
`PackageImport` (DECISIONS п. 9). `apply` returns a `WordyReceipt` (`Codable`,
format 1: the deck and words created, each field before and after, the settings
before and after) and `undo(receipt, in:)` takes it back — a field only if it still
says what Apply wrote, a created word only if it has not been answered or edited
since, a created deck only if it is empty, a setting only if it is unchanged —
and names what stayed (`WordyUndoResult`). The receipt is kept by
the app in the chat file (`Chat.changeMarks`, stage 16b), so Undo works after a restart.

The six tools a model is offered are described once, in `WordyTools.all`
(`WordyToolSpec`: a name, what it is for, and string parameters). A parameter
(`AITool.Parameter`) says whether it is required and, when it takes one of a
few values, lists them (`choices`): Foundation Models gets an optional property
and an `anyOf` schema (`FoundationTool`), the APIs `required` and `enum`
(`APIFormat.schema`). Told that every parameter was required, models filled in
settings nobody asked for and named a deck "all"; now only `edit_word`'s three,
`start_session`'s kind and filter, and the field and the question of the reading
tools are required. A deck named "all", "все" and the like is no deck
(`WordyTools.meansNoDeck`) unless the language has a deck of that name. The three that
write are `add_words`, `edit_word` and `change_study_settings`. The other three
only read or start something and are answered from the library as it is, writing
nothing: `fill_missing` (`WordyTools.fillRequest`) names the words that lack an
example, a pronunciation or a gender, oldest first and at most a hundred, phrases
left out; `start_session` (`WordyTools.launch`) turns "review / practice / game" and
"due / difficult / new / deck" into a `WordyLaunch` — a title and the words — or
refuses a set with no words or too few for a game; `get_statistics`
(`WordyStatistics.answer`) answers "forgotten most", "time studied", "progress" and
"due today" in a sentence worked out from `Library.reviews` (practice does not
count as forgetting). Reading calls get the same refusal of schedule and history
arguments as writing ones. Which models call them right was measured through
these same tools and instructions (below).

`add_words` takes the words themselves, or a `topic` and a `count` (5–30, 20 by
default): "a deck of twenty words about the airport". A list written inside a tool
call came back as "рейк = рейк", in the wrong language or not at all, so for a topic
the tool asks the same AI again, without tools, through `WordyToolSource.writeList`
(`CardAssistant` makes that session), for a list in the format A List reads
(`TopicDeck.request`), and proposes what `WordyWordList` reads of it, in a deck named
after the topic unless the call names one. `WordyChanges.propose` skips a line whose
meaning is the word again (`WordySkipReason.sameAsWord`) and drops an example that is
its own translation. The tools a chat gets name its languages in the description of
`words` (`WordyTools.parameters(of:learning:meanings:)`), and `fill_missing` says in
which language to write the examples.

In a chat a model that can call tools is given all six through `WordyToolbox` (`Model`): `reply(to:…)` answers a call from
the library as it is and, for `start_session`, also returns a `WordyStart` — the ordinary
review of a deck or of what is due, a practice of the words Wordy picked, or a game over
them. Nothing starts by itself: `CardAssistant` keeps the `WordyStart` in memory under the
answer being written (`starts`, never in the chat's file) and `AssistantPanel` draws a Start
button, which calls `Router.launch`. A practice of picked words is `StudyMode.chosen`
(`StudySelection`: a title and entry ids) — each card once, "Again" sends it to the end,
nothing is rescheduled, no half-finished sitting is kept. A game opens WordFall on a
collection of its own (`GameVocabulary.chosen`, id `wordy`) through `Router.gameLaunch`.
The menu bar reaches screens' own buttons the same way: New Chat, Export…, Write
Examples… and Statistics → Save PDF… / Save JSON… call `Router.perform`, which
opens the screen and leaves a `ScreenCommand`; the screen takes it and clears it
(`onChange(of: router.command, initial: true)`), so the command does exactly what
the button does, with the button's own conditions.
A model "can act" when its engine's `canAct` says so: by default, when it reports
`.toolCalling` (the local 4B and 9B, API models known to call tools). Apple Intelligence
calls tools — the library search in the cloud uses them — but `AppleEngine.acts` is
false: on the app's own tools it proposed junk (DECISIONS п. 182). Any other model gets
`WordyToolbox.cannotActInstructions` and no tools. `WordyToolbox.chatInstructions` puts
the paragraph about tools (or the one about not having them) before the tutor's
instructions: for a model that acts, after
"be brief, two to five sentences" it lost to an answer that described the change in
words and called nothing. Sessions with tools allow 1200 tokens for an answer.

A profile also has `weekdayNewLimit` and `weekendNewLimit` (both optional, library
format 6); `LanguageProfile.newLimit(on:)` picks the limit of a day, and the queue
and tomorrow's plan use it. A deck's own limit still wins.

**A word already known does not spend the day (library format 7).** Easy as a
card's very first answer — "I know this word" — sets `SchedulingState.declaredKnownAt`
along with the month-long interval. With `LanguageProfile.replacesKnownWords` on
(the default), `StudyQueue.newAllowance` leaves such cards out of the words started
today, and a scheduled `StudySession` asks `Library.newQueue` (`StudyQueue.newCards`,
the new-word tail of `build`) for the next word not already in the sitting and adds
it at the end. A pack of mostly familiar words then still yields the day's number of
words actually learned. The field is written only on cards that have it.

### Anki

Anki decks have no fixed shape: each author decides what the fields are and how
a card is laid out, and three decks examined when this was written had three
unrelated structures. So the import does not pretend to know. It reads, guesses,
shows the guess as a real card, and lets the learner correct it.

- `ZipArchive` and `AnkiPackage` read a package and interpret nothing. Entries
  are stored or deflated, which the Compression framework decodes; the database
  is SQLite. When a package holds both `collection.anki21` and
  `collection.anki2`, the older one is a stub whose one note says "please update
  Anki", and it is ignored. The newest format compresses everything with zstd,
  which macOS has no decoder for: it is refused with the one sentence that fixes
  it — export again with "Support older Anki versions".
- `AnkiText` takes an Anki field apart: markup off, entities decoded (all of HTML Latin-1 and the usual punctuation), tables kept
  as lines, `[sound:]` and `<img>` pulled out as files, `N/A` recognised as empty.
- `AnkiMapping` holds which field goes where, **per note type** — a note type is
  what gives its notes one shape, so a card that comes out right means a deck
  that comes out right. Its first guess uses the field names, which language a
  field is named after, where it sits on Anki's card, and what is actually in
  it: a field that is the same in every note is an author's name, a field of
  digits is an id, and a single recording belongs to the word or the example
  depending on whether its size keeps pace with the length of the sentence.
  Several recordings go by their names first — "Audio_Wort" reads the word
  however heavy its files — then by which one keeps pace with the example. A
  field with nothing in it but "der", "die" and "das" (or `m`, `f`, `n`) is the
  article, however empty it is for the words that are not nouns, and a field of
  its own in the note, like "Plural" or "Verbformen", is labelled with its name.
  The
  guess is a guess; the preview exists because roughly one deck in ten will need
  a correction, and chasing the other one in ten is not the aim.
- `AnkiImport` pours notes through the mapping into a plan. A German noun
  written the way a dictionary writes it, "die Ansage, -n", becomes a word, a
  gender and a plural in the note; an article in a field of its own says the
  gender outright and wins over one typed into the word. A word is a duplicate only if its meaning is
  the same too: "der Anschluss" as a connection and as a train to catch are two
  words.
- Sound is all or nothing: the deck's recordings where it has them, or Words'
  voice for everything. A card that reads the word in one voice and the example
  in another sounds like two apps.
- Nothing about a deck of 50 000 notes runs on the main thread for long.
  `AnkiImportModel.prepare` reads the package and works out the first plan, the
  deck layout and the sound choice away from the window; a change of mapping or
  sound plans again away from it too, the answer to the latest change alone is
  taken in, and Import waits while `isPlanning`. The words go into the library
  in one `Library.upsert(_:)` that finds each by its identity in a table.

`CardFace` is the card, extracted from the study sheet so the import preview is
the card that will be studied rather than a sketch of it — including its
recordings, played straight out of the package. It shows either side first; the
word keeps layout priority over its article, because a selectable text in a row
is offered half the row and cut short before the article has taken its share.

The card is laid out by a small `Layout` of its own. Everything on it is measured
first, and the photo gets the height that is left, between a floor and a
ceiling: large before the answer, smaller once the meaning, the example and its
translation have arrived. A fixed-size photo pushed exactly those off the bottom
of the sheet. The note is the one thing allowed to run past the edge, where it
scrolls, because a card without its note is still a card and a card without its
example is not.

### Drawing

macOS has no `PKCanvasView` and no `PKToolPicker`; Apple ships those for iPad
only, and the header says so — everything else in PencilKit is here. So the
board, the tools and the gestures are this app's, and the ink is not: every mark
becomes a `PKStroke` in a `PKDrawing` and is drawn by PencilKit's own renderer,
which is why a pencil looks like a pencil. Shapes are strokes too — an arrow is
two, because one path cannot lift off the paper — so they erase, undo and export
exactly the way a hand-drawn line does. There is no text tool: a word already
has its meaning written under it, and an association made of words is not an
association.

Two things about that renderer are worth knowing. It lightens dark ink when it
draws into a dark appearance, which is right on a dark canvas and wrong here, so
drawings are always rendered in the light appearance — this paper is always
paper. And `PKDrawing` cannot be built in a process with no bundle identifier:
PencilKit writes to preferences on the way, and a command-line binary traps.
That is why the drawing lives in `Features` and nothing below it knows about
PencilKit at all — the checks below run as a command-line binary.

### The AI layer

Everything that asks a model — the card assistant, the example-sentence button
in Add Words, A List, the Library and the dictation game — asks an `AIEngine`
and does not know who answers. The protocol and its plain types live in
`Model` (`AIEngine.swift`): an `AISession` keeps one conversation and
`stream`s the answer as the whole text so far; a cancelled reader cancels the
engine's work; a picture is the bytes of a file, given only to an engine whose
`capabilities` include `seesPictures`; tools take string parameters. The
adapters live in `Words/AI`: `AppleEngine` (the model on the Mac, or Private
Cloud Compute where the app has it), `LocalModelEngine` (a model installed in
Settings, run by MLX) and the `FoundationModelsSession` both share, because
both are a Foundation Models `LanguageModel`.

- **Failures are kinds.** An answer fails with an `AIFailure` (offline, bad
  key, rate limit, model missing, context full, unsupported language, refusal,
  time-out, other) and the words for each are `AIText`'s, so every screen says
  the same thing.
- **One place chooses.** `AIHub` holds the chosen engine, keeps the choice in
  `UserDefaults` under the old `companion` key, and lets go of the engine it
  replaces. Nothing moves to another engine on its own, ever: a failure stays
  a failure until the learner chooses (scenario С16) — otherwise words could
  leave for the cloud unasked. A model id the catalogue no longer has stays
  chosen and reads "not installed".
- **Over the network.** `APIEngine` (`Words/AI`) reaches OpenAI and the
  services that speak its language (OpenRouter, Groq, DeepSeek, Ollama and LM
  Studio on this Mac), Anthropic and Gemini, with no SDK. What each service
  sends and reads is in `Model`, so it is checked offline: `SSEParser` reads
  the stream byte by byte, `APIFormat` hands a request to `OpenAIFormat`,
  `AnthropicFormat` or `GeminiFormat` and folds each event into an
  `APIStreamState`, and turns a service's error body into an `AIFailure`.
  `APIExchange` reads one request to its end through an `APITransport` (an
  ephemeral `URLSession`; the checks use a recorded one); `APISession` keeps
  the history, runs tool calls for up to five rounds and takes a failed
  question back out. `AISession.replies` streams an `AIReply` — the answer
  and what the model thought, both whole so far; engines that show no
  thoughts get it from `stream`. With `AIOptions.thinks` an engine whose
  `capabilities` include `thinks` is asked to think: Claude adaptively with
  summarised thoughts (a budget before 4.6), Gemini with `includeThoughts`,
  OpenRouter with `reasoning`; the formats read the thoughts apart from the
  answer. Claude's answer is kept as the `APIBlock`s it came in and goes back
  in the tool loop unchanged — the service checks its thinking blocks'
  signatures and their places. Local models and Apple Intelligence do not
  think: in a probe (`model-spike think`) Qwen3.5 thought for a minute and a
  half without answering, and Apple's model refuses. A Gemini connection is of the free tier until the learner says
  otherwise (`APIConnection.usesFreeTier`): `APIPace` then keeps its requests under the
  limit of a minute, one count for the whole app and each model, and waits out one short
  refusal; a day's limit is `AIFailure.dailyLimit`. The key is in the Keychain, read once a run through `KeychainKeyStore.shared` (a `RememberedKeyStore`: an ad hoc build asks for the password on every read, and chats look for other AIs while they draw) (`KeychainKeyStore`, account
  `<provider>@<host>`); the address and model are plain settings
  (`APIConnectionStore`) and never hold the key. A model not on the list in
  `APIModels` is text only until `APIProbe` finds it can do more.
- **Checked without a model.** `Tests/FakeAIEngine.swift` answers from a
  script — pieces, a failure, a hang — so streaming, stopping, every failure
  kind and the no-switching rule are checked in `Tests/run.sh`.

### The card assistant

Every chat — beside a card, in Chats, in Wordy's window — is an
`AssistantPanel` over a `CardAssistant`. Its answers are typed out as they
arrive (`TypedText`; the pace is `TypingPace` in `Model`, quick and faster the
further behind), whole when they were complete before they appeared or under
Reduce Motion. For a model that can think the composer has a Think button
(`@AppStorage("chatThinks")`); the thoughts run in a small window while the
model thinks and fold into "Thought for 12 s" once it answers (`ThoughtView`).
They are kept in the chat file (`ChatMessage.thought`, `thoughtSeconds`) and
never sent to a model.

Beside every card in a sitting is a small Wordy (`WordyView`) that opens a
conversation about that card, through the AI layer.
`CardAssistant` holds one conversation for one card and goes when the card does;
`AssistantText` writes everything the model is told, and the checks read it
without the model. What the conversation holds lives in `AssistantConversation`
(in `Model`): each question opens a numbered turn, and an answer still arriving
for a turn that Start Over has since ended changes nothing — checked without a
model.

- **Which model.** The `AIEngine` that `AIHub` hands it (above): Apple's, or one
  the learner installed (below). `CardAssistant` streams from an `AISession`
  and keeps the kind of the last failure (`failure`), which is what Wordy's
  "error" state and "answer with another AI" will read. Private Cloud Compute —
  Apple's larger model with a longer memory, reasoning and pictures — is a
  managed entitlement Apple grants to developers in the App Store Small Business
  Program; `AppleEngine` uses it when the app is signed with
  `com.apple.developer.private-cloud-compute` and the service is ready, and
  every request fails without it, so nothing else ever tries. The instructions,
  the card, the safeguards and the window above them do not know which engine
  is answering. An engine that cannot see pictures is given the card as text
  and is not told it has a picture.
- **What it is told.** The instructions (the app's own words only): the
  languages, the size of the library, words known well, the streak, whether the
  sitting counts, and how to answer. The card (in the prompt, because its text
  may come from somebody else's deck): the word with its article, the meaning,
  example, translation, note, deck, how the word is going, which way round the
  card is asked, whether it has been turned over — and its picture, attached,
  where the model can see pictures (macOS 27).
- **What was learned from asking it.** Measured on this Mac, the model on
  device answered grammar questions with confident mistakes when prompted
  loosely, so every rule that mattered moved next to the question. Told once
  not to give the answer away, it opened a hint with the meaning; the answer
  is now named and forbidden beside each question while the card is face down.
  Told to reply in the learner's language, it answered Russian in English; the
  app now names the language, found with `NLLanguageRecognizer` and leaning to
  the learner's own languages when a short Russian question reads as
  Ukrainian. Given a library search tool (an `AITool`), it did not call it for Russian
  questions and invented the library's contents — so the tool is given only
  to an engine in the cloud that can call tools, words a question names are looked up by the app and
  stated as facts in the prompt. (The app's own "In your library: …" line under
  the question is gone: the learner found it noisy.)
- **Where it sits.** The chat is a window of its own beside the sitting's
  sheet (`WordyChatWindow`: a borderless, clear child window of the sheet, so
  it moves with it), never inside it. Opening it, Wordy leaves the card's
  corner and flies past the sheet's edge — the window covers that corner for
  the flight and lets clicks through — and lands level with the sheet's top, at
  the same size — it only moves; one pane of Liquid Glass opens under it and grows with the
  conversation down to the sheet's bottom edge. `ChatWindowPlacement`
  (DesignSystem, checked without a window) puts it to the right, or mirrored
  to the left at the screen's edge.
  Wordy moves between two points only — 0 in the card's corner, 1 beside the
  sheet — on one curve with no overshoot, and the window's frame is set once
  for the whole time the chat is open. macOS does not pass clicks through
  clear pixels, so the window takes the mouse only while the pointer is over
  Wordy or the glass (polled while open) and never while Wordy is moving.
  Under Reduce Motion nothing travels or changes size: Wordy leaves the corner
  and fades in beside the sheet (`Stage.onlyFades`), and the glass only fades.
  The window often stands half over the app's light window and half over a
  dark desktop, so under the conversation and its field the glass carries the
  window's own colour at 72% (`PanelSurface`): the rim, light and shadow stay,
  the edge behind does not run through the text. Under Reduce Transparency the
  layer is solid.
- **Hiding Wordy.** Right click → Hide Wordy shrinks it into a chat button in
  the sheet's header (a matched geometry effect within the sheet); that
  button's menu asks about the card or brings Wordy back. `wordyMatch` and
  `wordyTransition` (Features/Wordy) carry the flight, and under Reduce Motion
  give a fade instead — in the sitting, in Dictation, and for the Wordy that
  moves to the corner of Chats. The choice is
  `AppSettings.showsWordyInSittings`, also a toggle in Settings → Wordy.
- **Keys.** While the chat's window has the keyboard, the sheet's shortcuts
  (Space, 1–4, P, ⇧P, Esc) do not reach the card (`StudyKeys.active`). Esc
  anywhere in the chat hands the keyboard back to the sheet and leaves the
  chat open; a click on the sheet does the same.
- **Cost.** Wordy is drawn only while its window can be seen (`WindowVisibility`)
  and not at all under Reduce Motion. One Wordy moves at a time: beside the
  card, or above the chat once it has flown there; the chat's rows carry none,
  so a long chat costs no more than a short one. (The sphere this replaced turned only under
  the pointer or while an answer was written: turning all the time it held an
  idle sitting at 7% of a processor.)
- **What Wordy shows.** The button takes `WordyLayer` from the conversation
  (`CardAssistant.wordyLayer`), or from the engine's readiness alone before
  there is one; an engine that cannot answer is "no model". Above the chat
  (`ChatWordy`) it follows the conversation live: thinking, talking, error.
- Russian is not among the languages Apple's models support (neither the one
  on the Mac nor the cloud one, in 27.0); it answers, but with more mistakes
  and without the guardrails a supported language gets. An error for an
  unsupported language is explained rather than shown raw. A model the learner
  installs is the way out of that: Gemma speaks Russian.

### A model of one's own

Words › Settings… (⌘,) has two tabs: General, and AI Companion — which model
answers beside the cards, and installing the ones that run here. Settings is its
own scene in `WordsApp`, so `SettingsLink` works from inside a sitting; the
choice is one string, `"apple"` or a model's id, kept by `AIHub` (below). The
AI tab lists Apple Intelligence, then the local models in one block grouped by
class of power (`LocalModel.Tier`), each with its maker's logo, marks for what
it can do (a popover explains each), its licence and size; a model the Mac
cannot take is dimmed with a gauge of what the Mac has against what is needed
(`AIText.shortage`), and Gemma 3 from 1.x appears in a block of its own while its
folder is on the disk.

`Packages/WordsCompanion` keeps the machine-learning half at arm's length: the
app target sees a description of weights (`ModelWeights`) and a factory, and
nothing of MLX. The catalogue itself is in the app, in `Model`, so that it can
be checked without MLX: `LocalModel` lists the four models (Qwen3.5-2B, Gemma 4
E4B, Qwen3.5-4B, Qwen3.5-9B; each pinned to a commit, with its size, its peak
memory, what it can do and its licence), and `ModelAdvice` picks one by the
Mac's memory and says why another is not offered (memory first, then free
space: the size still to come plus 2 GB). `CompanionStore` does three things:

- **Getting it.** `ModelDownloader` (Foundation only, in `Words/AI`) lists the
  pinned revision through the Hugging Face tree API and fetches only
  `*.safetensors`, `*.json` and `*.jinja` into `Models/` inside the data folder
  (so `WORDS_DATA_FOLDER` moves it too), in the layout of the Hugging Face
  cache (`blobs/<hash>`, `snapshots/<revision>/<file>` as a link), so removing
  a model is removing a folder. Every piece goes to `<hash>.incomplete` as it
  arrives, so what is on disk is exactly what was received: stop it or quit the
  app and the next run asks the server for the rest with `Range` (a server that
  ignores it gets the file again from the start). The Hugging Face package is
  not used for this: it keeps a file in flight in a temporary file and loses it
  on a stop. A model counts as installed only when `ModelFolder` has written
  the `.words-installed` marker (holding the revision) after a download that
  finished with a configuration and weights in it; anything less is *partial*:
  it resumes, or is removed. `CompanionInstaller` lives as long as the app, not
  as long as the window, and gets its network from a `ModelTransport`, so
  resuming is checked with a fake. It tells runs apart: a stopped run that is
  still ending neither changes what the screen shows nor lets the next run
  start before it has ended. Gemma 3 4B from 1.x is not in the catalogue;
  `ModelFolder.legacyBytes` finds its folder, and a stored choice of it reads
  as `AIReadiness.retired`.
- **Running it.** `CompanionStore.languageModel(_:cacheDirectory:folder:)`
  returns an `MLXLanguageModel`, which *is* a `FoundationModels.LanguageModel` —
  the same `LanguageModelSession` as Apple's, so prompts, streaming, the picture
  and every safeguard above are untouched. It is loaded from the installed
  snapshot rather than by name, so nothing reaches the network at answer time;
  the stop tokens come from the catalogue.
- **Letting go of it.** A model holds gigabytes of unified memory for as long as
  its weights are loaded. The end of a sitting unloads them
  (`CompanionStore.unload()`); the next question loads them again, which is a
  few seconds once.

The licence is the learner's to accept, not the app's: installing asks, names
Google and the Gemma Terms of Use, and offers to open them first. Ollama is not
involved — a model installed for Ollama is in Ollama's own packaging, and asking
somebody to install a second application to use a feature of this one is the
thing being avoided.

### Example sentences

A word with an example on it is worth more than a word without one: it is what
the card shows under the meaning, and it is what the dictation game plays. Most
libraries have hundreds without. So the companion writes them, in the three
places where somebody is already looking at a word that has none.

- **One word being typed in.** A button beside the Example field in Add Words.
  The fields fill in and can be typed over — what the model wrote is a draft
  like anything else in that form, and it is saved with the word or thrown away
  with it.
- **A list being pasted.** The same button in each row of the preview, in the
  Example column. What comes back is kept beside the plan rather than in it,
  filed under the word: the list is read again from the text on every keystroke,
  and a sentence that took the model five seconds must not vanish because a
  letter was typed three lines below it. The two are put together once, at the
  moment of import.
- **Words already in the library.** A run over every word in the language, or in
  a deck, that has no example — from the Library's toolbar, from a right click
  on a selection, or from the dictation game. One at a time, oldest first,
  shown as they arrive. Nothing reaches the library until the learner has read
  it: a model writing grammar for somebody who cannot yet check it is exactly
  the case where a review step is not optional.

What all three share is `SentenceWriter` — the session, the options, the asking,
and how a failure is described in a line that fits beside a field.
`SentenceMaker` is the run over many words: it knows nothing of the model (the asking is a
closure; `SentenceMaker+Companion.swift` supplies it, so the rules are checked in
`Tests/run.sh`). It stops when its sheet closes, gives up on four refusals in a row rather
than four in all, and "Continue" takes the words still waiting. It asks through the same two calls;
`SentencePrompt` holds what the model is told and what counts as an answer.

One Word asks for more than a sentence. The card being made there is a
`WordDraft` (`Model`): what was typed, what Wordy wrote, and the rules between
the two — an article typed with the word is its gender (`LanguageGenders.split`),
Wordy fills only what is empty (`wanted`, `take`), and a field is saved with
Wordy's mark only while it still says what Wordy wrote (`aiWritten`).
At rest the card shows only placeholders; the field under the pointer or
the cursor has its name hung over its frame, on the card's colour, and the
word and the meaning say they are required. Add Word is never greyed: pressed
before the card is complete it puts the cursor in the first empty required
field and marks it. A gender
typed as an article is the learner's and outranks Wordy's, even when typed
afterwards. `SentenceWriter.fill` asks for what `wanted` names — since
DECISIONS 161 only the example; `CardFillPrompt` can still ask for a gender or a
pronunciation and holds what is asked —
a few labelled lines, no tools, so any ready engine can answer — and reads each
part on its own: the example through `SentencePrompt.read`, a gender only if the
language has it, a pronunciation only if it is short and not the word again.
Asked for an example alone, it is the same request as everywhere else.

The screen (`WordCardEditor`) is that card, drawn with what `CardFace` is drawn
with. `CardStyle` (`Features/Study`) holds a card's gaps, fonts, the width of
its rule, the rule for how a meaning is set by its length, and how a gender mark
is set; both views read it and neither has a number of its own. A field is an
invisible `Text` — the same string in the same font — with a `TextField` laid
over it, because a text field takes all the width it is offered and a card's
text is no wider than itself; that is what puts the article beside the word.
Each field has 6 pt of room for the cursor on either side, taken back out of the
gaps next to it. The frame a field gets under the pointer and while it has the
cursor is drawn outside it and takes no part in layout, and neither do Wordy's
marks or the pale "—" where a gender would be.

Every part of the card is on it from the start, in its own place, so the empty
card shows what a card is made of: the pronunciation field under the word (set
like the card's, smaller than the word), a drop box where the picture will be
(Photo…, Paste, Draw an Association…, or a photo dropped anywhere on the card),
and the example, its translation and the note under the meaning. Tab is handled
by the card, through the fields from the top. An article typed with the word
stays in the draft's `term`; once the cursor has left, the view shows the word
without it and the article as the gender. A gender chosen from the menu takes
the article off the word. That menu is an AppKit menu opened under a view
(`PopUpMenu`, on a `ViewAnchor`).

One Wordy in the card's corner (⌘G) calls `SentenceWriter.fill` with
`draft.wanted` — the example, if it is empty — and the answer goes through
`draft.take`. While it writes, dots stand where the example will be; a refusal
is a line under the card. With no engine able to answer, Wordy sleeps, dimmed.
No field wears Wordy's mark on this screen; what Wordy wrote is still tracked in
`draft.aiWritten` and saved with the word (F30).

The picture box is two halves — a photograph (choose, Paste, or drop one on the
card) and a drawing — and the word and the example each have a speaker and a
microphone. The speaker reads the text in the Mac's voice, or plays the take
once there is one; the microphone opens a small popover over the shared
`Recorder`: Record, then Stop. A finished take is drawn as a waveform
(`TakeTrimView`, peaks from `WaveformPeaks`) with a handle at each end; pulling
one in dims that part, pulling it out gives it back, so nothing is lost until
the word is added. `TakeTrim` (`Model`) holds the rules — never past the
recording, never shorter than a word, the ends never crossing. Play and the
speaker play only the part that is kept, through `TakePlayer`, whose position
moves a line across the waveform. A take is a temporary file held in the editor
until the word is added; then `TakeExporter` cuts it if it was trimmed, and it
is attached with `LibraryStore.attachAudio` (`toExample` for the sentence) and
the temporary files removed.

The reading is the part worth writing down, because it is what has to survive a
model going wrong. Models answer tidily most of the time and then, every so
often, with a label, a bullet, quotation marks, an apology, or a paragraph
explaining the sentence they have just written. So the answer is searched rather
than parsed: the first line that is a sentence using the word — length checked,
word checked by its stem so an inflected form counts — is the sentence, and the
next line that is not that sentence again is the translation. Lines are tried in
two passes, those ending the way a sentence ends before the rest, because "Here
is an example with Haus, which means house:" mentions the word too and is not
the answer. A sentence and its translation on one line are split on the dash
between them. A translation that runs to an essay is dropped while the sentence
is kept; an answer with no sentence in it at all is refused, because a wrong
example is worse than none. The model is also held to 200 tokens and a low
temperature: an example sentence is wanted correct, not interesting, and a
runaway answer on a Mac costs the learner the wait.

### Dictation

The app's own game, and the one that practises the half of a language the rest
of it cannot: hearing it. A phrase is read aloud, its shape is on screen — how
many words, and what each begins with — and the learner types it back.

- **What it is played with.** Three things, each switched on or off: the words
  of the language one at a time, the example kept with a word, and sentences
  written straight into the game. The first two are built from the library
  every time the game opens rather than stored, so a word renamed or deleted
  changes the game at once; what is kept is the progress, under a key that
  survives the editing.
- **Where the companion fits.** Asked to, it writes an example for each word
  that has none — and writes it onto the word, as its example, not into the
  game. The work then counts twice: the sentence is played here, and it is on
  the card during an ordinary sitting. It is the same run the Library offers,
  described under [Example sentences](#example-sentences) below; the game opens
  it pointed at its own deck.
- **The screen.** Laid out like Home — what today asks for, what the game is
  played with, how it has been going, a year of days — and the sitting itself
  is a sheet the size of a review (`Metrics.session*`) with the same header.
  Its buttons — hear again, slower, hint, show, Check or Next, and Done at the
  end — follow the phrase in its column rather than a bar at the bottom edge
  of the window. A box per word, with that word's shape under it, and the
  typing goes into the boxes themselves. Wordy sits in the top right corner, as
  small as beside a review card, and answers with its face only (`DictationWordy`); a sitting ends on
  a summary (`DictationSummary`) instead of closing.
- **Wordy in the game.** With an AI to ask, Wordy in the corner is the button
  that opens the same chat window as beside a review card; the phrase is the
  card (`CardBrief.isDictation`) and stays hidden from the replies until it has
  been marked or shown. The chat is kept as a `dictation` chat. After each
  phrase the app writes Wordy's line (`DictationLines`), which is also the
  words of the verdict under the phrase — one line, the mark's symbol and
  colour with Wordy's words, not a status and a remark saying the same; at the end the model
  is asked for a remark from the sitting's figures (`DictationSummaryText`),
  and the app's own template stands in when it cannot answer.
  On request Wordy also helps while typing (`DictationHelp`: a letter or a
  word, worked out by the app and worth one more hearing; the meaning and the
  explanation of mistakes, asked of the model), and writes new phrases from
  the learner's words at the level it remembers (`DictationPhrases`), offered
  on a card with Apply and Undo and kept in the game's own sentences, marked
  as Wordy's.
- **Why the boxes are AppKit.** A box has to hand the keyboard to its
  neighbour inside the keystroke that asked for it. SwiftUI's own focus cannot:
  `@FocusState` is applied on the next pass through the view tree, and a space
  typed quickly is followed by its letter before that pass happens — which is
  how "Das Haus ist sehr gross" came out as "Das | Hausi | sts | ehrg | ross",
  and why the boxes were once replaced by a single field. `WordBoxField` wraps
  an `NSTextField` whose delegate calls `makeFirstResponder` itself, which is
  synchronous: by the time the next key event is dispatched the next box is
  already the one being typed into. The same delegate makes the row read as one
  line of text — Backspace at the start of a box goes back to the one before,
  the arrow keys cross at the edges, Tab and ⇧Tab step, Return checks, and a
  phrase pasted into the first box lands a word in each. It also turns off the
  Mac's automatic spelling correction, which exists precisely to replace a
  half-typed foreign word and would mark the learner wrong for something they
  did not type.
- **Marking.** Word by word, and case and punctuation are not what is being
  practised, so they are not what is marked wrong. What was typed stays where
  it was typed, in the colour it earned, and the word it should have been
  appears under it in green: nothing moves, so the two are compared in place. A letter a keyboard will not
  make — `groß` typed `gross`, `Bär` typed `Bar` or `Baer` — is *almost*: shown,
  not failed. The grade nobody presses comes out of the answer: everything
  right first time is Easy, one word out is Hard, two is Again, and a phrase
  looked up is Again whatever was typed after it. A phrase looked up also
  earns no word (`DictationResult.wasShown`, `wordsRight`, `isClean`): its
  words are marked right on screen, where they are, but the accuracy, the
  day, the phrase's record, "every word" and the run in a row count them as
  wanted and not caught.
- **The day.** The same shape as the rest of the app — a few phrases never
  heard before, plus everything that has come round again — moved by the same
  FSRS. But it is the game's own schedule, in the game's own file: however well
  a phrase is typed here, no card's due date moves. A phrase that fell apart
  comes back four places later in the same sitting, and counts once.
- **Clearing up.** Deleting a language takes every game's file with it, and the
  orphans left by a game that was not running are swept on the next launch.
  Both work from the folders on disk rather than from a list in the code, so
  the next game added is covered without anybody remembering to add it.

### Drawn, not built

Two places draw instead of building views, for the same reason. A year of
activity is three hundred and seventy-one squares; three hundred and
seventy-one views — each measured, laid out, and given a tooltip whose text was
formatted whether anyone read it or not — cost a third of a second every time
Home opened. `ActivityCalendar` draws the year in one `Canvas` and answers the
pointer by working out which square it is over. `HoverNote` is what a drawn
shape says when the pointer is on it: the activity grid, the stage bar and all
three charts use the same small panel, because a shape with a number behind it
cannot be read.

A `Canvas` answers no hit test of its own, whatever content shape it is given,
so the tracking lives on the view around it and reads positions in the grid's
own coordinate space.

### Games

A game is a package somebody else writes, and the app treats it as one.
`Packages/WordFallSDK` is WordFall exactly as its developer ships it — a local
Swift package with its own sources, tests and documentation — linked into the
app target as `WortfallKit` and `WortfallCore`. Nothing inside it is edited
here; a new release is dropped in over the old one. (The game was called
Wortfall until 2.2.2; the rename changed its display name and icon, not its
modules, which is why the code that wraps it still says `Wortfall`.)

What the app supplies is the vocabulary and a place to keep what the game
learns:

- `GameVocabulary` decides which words go in: the whole language first, called
  "All Words" because a game's picker has to call it something, then every deck
  by name. A choice of three needs one right answer and two wrong ones, so a
  collection of fewer than three words is left out rather than offered and then
  refused. Words go in the way they are read — with their article — and are
  identified by the word itself, so the game's statistics survive an edit.
- `GameStorage` decides where: one file per game per language, at
  `Games/<game>/<language id>.json` inside the library's folder, so a
  vocabulary and everything that grew out of it travel and disappear together.
- `WortfallHost` owns one progress model per language. Deleting a language lets
  any queued write land first and then removes the file, so a save already on
  its way cannot bring it back; files left by languages that no longer exist
  are swept up when the library opens. Quitting waits for the game's last
  answers to be written, as the game asks.

The shelf (`GamesView`) is two `GameCover`s, one per `GameKind`: a picture,
the game's name and summary, three figures, a menu of the words it is played
with, and Play. What the covers say is worked out in `Model/GameShelf` so it
can be checked without a window: WordFall's figures come from its progress
model (read through `WortfallHost`), Dictation's are counted exactly as its own
screen counts them. The deck chosen on a cover is the deck the game opens on:
WordFall reads it from `WortfallHost.selectedDeck` through
`GameShelf.wordFallDeck`, the same function its screen uses; Dictation's is its
own `deckID` setting. The shelf owns the one `DictationStore` of the language
and hands it to `DictationScreen`, so the shelf and the game share the setting
instead of copying it.

A game changes no schedule and writes nothing into the review history. It is
practice by another name, and its own statistics are its own.

### Interface

`NavigationSplitView` with a real sidebar, a unified toolbar, one `.searchable`
in the window (it belongs to the Library), an AppKit table for the vocabulary, Swift
Charts for the statistics, `ContentUnavailableView` for every empty and failed
state, and a sheet for the review itself. Colours, fonts, materials and controls
are the system's; the only values the app owns are the spacings in `Metrics` and
the meaningful colours in `Palette`. `Metrics.Space` (4, 8, 12, 16, 24) and
`Metrics.Radius` (6, 10, 14, 22) are the scale new and reworked screens take
their numbers from; older screens move over when they are touched anyway. Every
small icon button — ⓘ, the arrows beside a block's title, the sound buttons on
a card, the card's menu, the crosses on notices — uses `QuietIconButtonStyle`,
which answers to a press at least `Metrics.iconTarget` (24 pt) square: an
invisible overlay centred on the symbol reaches over its neighbours, so the
symbol and the row it sits in keep their size. A sheet takes its size from
`sheetFrame`: its width, the height its content asks for up to a ceiling, and
never taller than the window it comes down over less 24 pt — the root view
measures the window and hands the height down (`sheetRoom`), so on the smallest
window a sheet's form or list scrolls and its buttons stay in sight. Sheets
whose middle is meant to fill a set height (an editor, a list to work through)
keep that height, also capped by the window. `CountField` is a bordered field
in every form, so a number reads as something to type into. The meaningful colours are the four the app
started with, and the streak's orange and a frozen day's cyan. The activity calendar shades days with
the accent colour at four strengths, relative to the learner's own busiest day:
the quietest day is the full accent and busier days move towards the colour of
text, so a day with one answer stands 3.6:1 apart from an empty one.

Contrast is kept by rule rather than case by case. `tertiaryText` is only for
what can go unread — a dash, a zero, a sample in an empty field, something
switched off; anything to be read is `secondaryText` or `primaryText`. A colour
of state goes on a symbol and never on words: `StatusLabel` is every inline
warning, failure or success, an orange, red or green symbol beside words in
`primaryText`. On the bright fills — a streak day, a frozen day, the red
save-failure bar — symbols and text are `onBrightFill`, dark in both themes.

The vocabulary is an `NSTableView` behind `WordTable`, not a SwiftUI `Table`.
A SwiftUI table gives each cell a hosting view of its own and measures each row
it shows. At 834 words, scrolling spent half its main-thread time
re-measuring rows that are all one line tall, and every row scrolled past kept
seven hosting views alive until the screen was left — at which point taking
them down took over two seconds, each one removing itself from observers the
window keeps in one list, so the next section opened late. Plain cells of one
fixed height, reused as they scroll away, cost the same at any size: scrolling
the whole table now keeps up with the wheel, and leaving it is a few
milliseconds. Sorting is `WordRow.sorted(_:by:)`, which the checks read; the
context menu is built in Swift as `NSMenuItem`s that run closures.

A row does not carry its due date in words. "Ready", "Later today" and
"Thursday" depend on the time, and saying them for 20 000 rows was most of
building the table — again at every tick. The cell says it for the rows on
screen (`WordRow.dueText(now:)`), and a tick reloads only the Due column of the
visible rows. The rows are built once per revision, language, deck and order;
a letter typed into the search filters the built rows by their `searchText`
(the text `Entry.matches` looks through), and `WordTable` puts new rows into the
cells already on screen (`noteNumberOfRowsChanged` and a reload of the shown
rows) rather than `reloadData`, which throws every row view away.

Before that, every icon in a row had become a plain image, not one that could
play a content transition: such a symbol is drawn through a RenderBox layer of
its own, and scrolling had waited on the render server for each row — invisible
in a profile of the main thread unless `wait_for_synchronize` is counted as
work rather than idle.

A word on a card can be selected to copy it, and the selected text then takes
the keyboard and keeps it after the selection is gone. `KeyboardReclaimer`
hands the keyboard back to the sitting's window before any plain key is
handled, so Space, the digits and P keep working; ⌘C is left alone.

The One Word / A List / From Anki control is a segmented control in the toolbar,
and its glass animation runs on the main thread for about a third of a second
after a click. Two things took those frames. The screen read the mode in the
same body that built the toolbar, so every click handed SwiftUI a new toolbar
and AppKit laid out the clicked control again mid-animation — the whole control
faded out and back. And each side of the screen was built from nothing on each
switch, which froze the lens for 130 ms before it jumped to its place. The mode
is now read only inside `AddModeSwitch` and the picker, and the three sides are
kept once made, with the hidden ones transparent, disabled and out of the
accessibility tree — so each keeps its own default button, focus and drops to
itself. Found by recording the control with `screencapture -v` and reading it
frame by frame against a build whose clicks changed nothing; the Animation
Hitches instrument did not report it.

A known one that is not the app's: with the window narrow enough that the
Library's area is under about 800 points, hiding and showing the sidebar makes
the toolbar's search field collapse into a button for a frame or two mid-
animation. It happens with nothing but the search field in the toolbar, so it is
`NSSearchToolbarItem` itself; a wider window does not do it.

### Interface text

Every piece of interface text is in a String Catalog,
`Words/Resources/Localizable.xcstrings` (and `InfoPlist.xcstrings` for the
microphone prompt and the app's name). English is the only language; the
catalog is there so a translation is a new column, not a change to the code.

- A literal in a SwiftUI call (`Text("Start Review")`, `Button("Cancel")`) goes
  through the catalog on its own. Components that take text —
  `SectionHeader`, `SheetHeader`, `StatTile`, `LibraryEmptyState`, the import
  stages (`ImportInvitation`, `ImportProgress`, `ImportFailure`,
  `ImportSuccess`, `ImportFooter`), `LabelledValue`, `CountField`'s
  placeholder — and the titles of enums such as `AppSection` or the sketch
  tools take a `LocalizedStringResource`, so a literal at the call site is
  extracted too. A view's own helpers (`menuRow`, `line`, `setting`) do the
  same; a text that is composed from several counted parts is put together
  from `String(localized:)` pieces and passed as a `String`.
- AppKit text — `NSMenuItem`, `NSOpenPanel`/`NSSavePanel`, tooltips in the
  word table — is `String(localized:)`. `NSMenuItem.running(_:_:)` takes a
  `LocalizedStringResource`; `running(verbatim:_:)` is for the owner's own
  text, such as a deck's name in "Move to Deck".
- Text built outside a view is `String(localized:)`, which works in `Model`
  as well: it is Foundation, not SwiftUI.
- Data is never looked up: a word, a deck's name, a language pair go in as a
  plain `String` (or `"\(name)"`, whose key is just `%@`).
- A number with a noun is one key with `%lld` and `one`/`other` forms in the
  catalog (or `substitutions` when the sentence has more than one value);
  never `n == 1 ? "word" : "words"`.
- Text for a model — prompts, tool descriptions, tool results — stays English
  and outside the catalog. Where the same words are both shown and sent, the
  screen gets the catalog's and the model gets the English.
- Logic does not compare displayed strings: `DueText` works out *when* first
  and only then says it; the activity calendar groups weeks under a month by the month itself,
  not by its abbreviated name.

`xcodebuild -exportLocalizations -project Words.xcodeproj -scheme Words
-localizationPath <folder> -exportLanguage en` brings the catalog in line with
the code: new keys are added, missing ones marked stale. Code under
`#if DEBUG` (the Wordy gallery) is left out.

`Scripts/strings-check.py`, after a build, checks that nothing goes around the
catalog. It compares the catalog with the keys the compiler extracted
(`*.stringsdata`), then reads every string literal in `Words/` and
`Packages/WordsCompanion`: one that reads like text and was not extracted is an
error, unless its file is listed in `Scripts/strings-exempt.txt` with a reason
or its line says `// not UI: <reason>` (a product name, a folder name, a
value matched against data). A literal without interpolation is compared with
its key as written, so "90% suits" is not mistaken for a format. It also catches hand-made plurals,
localized calls in the files the `words-bridge` helper compiles (the helper has
no catalog), and Info.plist strings missing from `InfoPlist.xcstrings`. There
is no list of tolerated violations: any one fails the check.
`strings-check.py selftest` runs the fixtures in `Scripts/strings-fixtures/`.
The WordFall game's own strings are outside the catalog until its SDK is
changed.

Where the same thing is both shown and sent to a model, the type has two
members: one from the catalog for the window (`EntryField.title`,
`StudyDirection.title`, `LearnerLevel.name`, `WordyRefusal.message`,
`WordyStart.readyLine`) and an English literal for the model (`promptName`,
`promptTitle`, `explanation`, `promptLine`). The card of Wordy's changes builds
its own rows (`WordyCard.settingsRows`), while `WordyProposal.summary` is the
model's. A suggested question beside a card is asked in English; only its
button reads from the catalog. A multi-line prompt cannot carry a `// not UI:`
comment, so prompts written that way live in files of their own on the exempt
list (`DictationSummaryPrompt.swift`, `DictationHelp.swift`). The words of a
`ZipArchive.Failure` are in `ZipArchiveText.swift`, which only the app
compiles, because `words-bridge` compiles `ZipArchive.swift` without a catalog.

`Tests/run.sh` compiles the catalog next to the checks, so they read the real
plural forms, and then runs them a second time in a made-up language, `zz`, in
which every text of the catalog is wrapped in ‹ ›: there the window's text
changes and everything a model is told must stay English.

### Measuring models

Which local models the app offers was decided from measurements, not
reputation. A small standalone Swift package, `Spikes/ModelSpike` (never part of
the app target or of `Tests/run.sh`), downloaded a model, loaded it the way the
app does, and recorded speed, peak memory, whether it reads a picture, and how
reliably it calls tools for the actions Wordy may take; Apple Intelligence went
through the same session API. It compiled the app's `Model`, `Scheduling` and
`FoundationTool` and asked each model in the chat's own instructions, with the
chat's own tools over a fixed library, judging a run by what the card would show
and what the reply says. The numbers it produced are the ones in
`Model/LocalModel.swift`. The spike was taken out of the tree for the 2.0
release; it is in the history up to commit `1383803`, with its README and
`run-all.sh` for measuring another Mac.

### Wordy's look: `docs/WORDY.md`, `Spikes/WordySpike`

Wordy is the intro's cloud given some volume. Its body is one picture
(`docs/wordy/wordy-body.png`, about half a megabyte), made from a master frame
drawn in an image generator; everything that moves — the eyes, the shadow,
breathing, blinking, squash, tilt, the hop, the nod, the rhythm of talking — is
drawn by code on top of it, so it is one view at every size from 20 to 300 pt.
Generated video was tried first and dropped: it would not keep the character the
same from clip to clip. `docs/WORDY.md` is the brief: shape, colours, the eye
geometry, every state and what reads at 20 pt. `Spikes/WordySpike` holds the
tools, none of them in the app target: `render-reference.sh` renders the intro
companion from the app's sources (the reference the master frame came from),
`make-body.sh` cuts the body out of its flat green background and measures the
eyes off the master frame, and `preview.sh` opens a window with every state at
four sizes in both themes.

In the app (stage 9a) the numbers are in `Model/Wordy.swift`, Foundation only:
`WordyState` (nine states; `noModel` shares `error`'s look) with its table of
allowed changes, `Pose`, `Motion`, `WordyTransition` (the pose eased over 0.6 s
while the old state's motion is mixed into the new one's — never the rhythms
themselves, which is what made it shake), `WordyLayer` (what the AI layer says:
idle, thinking, talking, failed, no model; `CardAssistant.wordyLayer`) and
`WordyMind`, which picks the state: thinking or talking, then a running
reaction, then error or no model, then sleep, then rest. A reaction that ends
falls back to the base state under it. `Features/Wordy` holds `WordyDriver`
(a `WordyMind` plus a timer for the end of a reaction), `WordyView` (the body
picture from `Resources/wordy-body.png` plus code; `WindowVisibility` pauses its
`TimelineView` while the window cannot be seen, and Reduce Motion freezes it)
and, in Debug builds only, `WordyGallery` (Window › Wordy Gallery). The checks
are `Tests/WordyChecks.swift`.

## Checks

The app target pulls MLX and macro packages; after an Xcode or SDK update, delete `build/` before building (a stale cache keeps pointing at the old `swift-syntax` prebuilt), and install the Metal Toolchain if `metal` is missing.

```
Tests/run.sh
```

`Tests/run.sh` also compiles the String Catalog next to the binary, so
`String(localized:)` in the checks reads the forms the app ships
(`Tests/StringCatalogChecks.swift`). After a build of the app:

```
python3 -I Scripts/strings-check.py selftest
python3 -I Scripts/strings-check.py
```

The script builds into a temporary folder of its own (removed on exit), so two
runs at once do not step on each other, and runs the binary from `Tests/`, where
the Anki fixtures are. It does not cover the game: `swift test --package-path
Packages/WordFallSDK` runs the WordFall package's own checks (about 70 seconds).

Compiles the model, the scheduler, the queue, the insights, the import, the
session, the Anki reader and the store on their own and runs more than 4,700 checks: the scheduling rules, the day's
allowance, the order of a sitting, decks and what a deleted one does to its
words, a deck's own allowance, subdecks — what a deck contains, whose limit a
subdeck works to, where words go when either is taken away, the two levels
nothing may get past and the file that tries, and which characters are an
emoji — flags and the profiles written before they
existed, every line of the import format and the messes it arrives in, a
transcription found by its brackets wherever it sits and a note that stays last
whatever was left empty before it, a dictated phrase split into words and
marked against what was typed — an accent dropped told apart from a word got
wrong — and the day it builds, what a tick in the export tree comes to and a
package written, read back byte for byte and opened into a library that already
has half of it, what the card
assistant is told and the library words a question names, the order of the
vocabulary table, an Anki article kept in a field of its own and recordings
told apart by their names, the
prompt handed to an AI and the lists written the way it says, new words in
random order that hold for a day, cards turned around and mixed, a word known
before it was ever studied, the streak and its freezes, what each of the
thirty-one languages does with gender — every mark, the shape an article takes
in front of a word, the articles that prove nothing, the invariants a new row
has to satisfy, a language somebody added and a library written before
Norwegian moved to the code its voices are under — which language a typed hello
means, the seventeen greetings more than one language writes the same way, and
the promise that every language can be reached by typing and not only by
pointing, the three kinds of sitting and the promise that
two of them change nothing, a daily limit on reviews and what it may never hold back, the extra a learner asks for once the day is done and the promise that it is gone tomorrow, a sitting stopped half-way and picked up again the
same day, the arithmetic of the memory model and everything it is not allowed to
do — a stability of nought, an interval that shrinks, a Hard longer than a Good,
a button that promises one date and gives another — reading a library written by
the algorithm this one replaced, when a word is struggling badly enough to be
offered a picture and when it has recovered enough to stop being offered one,
reading Anki packages in both older formats and refusing the newest one with a
reason, what is left of an Anki field once the markup is off, the guess about
where each field goes and correcting it, dictionary forms, homonyms that are not
duplicates, a picture called `cat.jpg!d`, a deck brought in with its recordings
and photographs, a photo and a drawing that may not share a word,
what an endless sitting shows next and how often — that the words being lost
come round several times more than the ones that are known, that no word is
shown twice running, and that the whole library is reached,
every statistic on the Home and Statistics screens, what counts as remembering
and what is left out of it — practice, a word being met, a learning step, a word
being got back, another language's answers — where the line between a young card
and a known one falls and how long a word waited before it was asked,
editing and deleting, the JSON round trip, a file that has been got at, and
closing and opening the app again.

A screen that only fills in after months of reviews can be looked at today:
`WORDS_DATA_FOLDER` points a build at another folder, so a library made up for
the occasion can be opened without going anywhere near the one somebody is
learning from.

## Not here yet

Translation, sync and achievements. Onboarding, the streak and export were on
this list and are not any more: the introduction creates the first language,
the streak is on the Home screen with its freezes, and Export writes a
`.wordspack` that another copy of Words opens — drawings included, copied
rather than converted, which is why they were stored the way they are.

From Anki: the newest package format (it needs a zstd decoder), a learner's own
progress (Anki's review log could be replayed through FSRS the way the SM-2
history was), nested decks (Words has subdecks now, but the import still brings an
Anki deck with chapters in as one deck; `Parent::Child` in the package is the
obvious thing to map onto them next), and fill-in-the-blank cards, which are not a card Words
has. The
FSRS optimiser is the notable one: until it exists the published weights are
used for everybody, which is what FSRS recommends until a learner has several
hundred reviews behind them, and fitting them properly needs a numerical
optimiser rather than another page of arithmetic. What exists now is the screen
that says whether it is needed — if what was promised and what came back agree,
there is nothing to optimise — and the history it would be fitted to, which has
been kept since the first day.

Gender rules exist for nineteen of the thirty-one languages. The other twelve
mark no gender at all, which is the honest answer for Turkish or Japanese
rather than a gap, and a language somebody adds marks none until it is told
otherwise. Every rule that is written has checks behind it — what the mark
looks like, whether it is spoken, and what the voice is handed — because a rule
nobody has checked is worse than no rule.

## Updates

A release on GitHub carries the disk image and `appcast.xml`, a feed that says
which version it is. `Packages/AppUpdates` wraps Sparkle: once a day it reads
the feed at `releases/latest/download/appcast.xml`, an address GitHub always
resolves to the latest release, and compares `CFBundleVersion`. A newer one sets
`AppUpdater.available`, and `UpdateButton` appears at the foot of the sidebar.
Sparkle's own window never opens by itself: it would open over a sitting. What
was found is kept in the app's defaults, because the next check may be a day
away and the button should not vanish with a restart in between.

A press shows what is new; installing downloads the image, checks it, replaces
the app and opens it again. If that fails, the old copy stays and a link to the
release appears under the button. Both the image and the feed are signed with
an EdDSA key whose public half is in `Config/Words-Info.plist`. An ad-hoc code
signature says nothing about who made an app, so that key is the only proof of
origin there is, and there is no way to replace it if it is lost.

A Words the browser started has no window and does not check. A release goes
out with `Scripts/make-dmg.sh`, then `Scripts/make-appcast.sh VERSION`, which
refuses a build number that did not grow.

The window the image opens in is `Scripts/dmg/`: the picture (`background.mjs`
draws it) and `DS_Store`, the layout Finder saved. `make-dmg.sh` copies both, so
a release opens no windows; `layout.sh` saves the layout again after a change.

## The browser bridge

`Words/Bridge/` holds what the native messaging host `words-bridge` runs: the
framing (four bytes of length, then JSON) and a handler for `hello`, `snapshot`
`push` and `remove`, written against Foundation alone so `Tests/run.sh` can exercise it.
`snapshot` answers with every profile, whatever pair it learns, and the extension
picks the ones for its own learning languages and meanings language (BRIDGE.md,
"Any languages"); `settings.get` lists the same profiles.
The host never writes `Library.json`: it reads it with a few small `Decodable`
types of its own and drops `.wordspack` packages and `.wordsremove` requests
into `Inbox/` through a `.tmp` name and a rename, each named `<ms>-<uuid>`: the
time of writing in milliseconds, thirteen digits, then a uuid. `Bridge/main.swift` is the command-line entry point, and
`Scripts/install-bridge.sh` builds it into `Words.app/Contents/MacOS/`, signs the
app again ad hoc and writes the browser's permission file. The contract is
`docs/BRIDGE.md` in the Words EX repository.

Settings → General shows Words EX (its logo and an Install button that opens
`BrowserConnection.storeURL`, its Chrome Web Store page) and the browsers on this Mac. A browser is
found by its app (`NSWorkspace.urlForApplication(withBundleIdentifier:)`), not by
its data folder: other tools create empty `NativeMessagingHosts` folders for
browsers that were never installed. `BrowserConnection.known` lists the Chromium
browsers, each connected or disconnected on its own row;
`BrowserConnection.unsupported` (Safari, Firefox and a few more) are shown greyed
as not supported yet.

The app empties `Inbox/` itself (`LibraryStore.watchInbox`, `PackageInbox`).
Once the library has been read — never while it failed to load, or the empty
stand-in would be saved over it — the store takes in whatever is waiting and
then watches the folder with a `DispatchSource`, so a package the bridge renames
into place arrives while the window is open. Packages go in one at a time, in
order of file name, and never in the middle of a save. Each is read with
`WordsPackage` and planned with `PackageImport` exactly as From Words would,
with every language sent where From Words would suggest (the same pair of
languages, or a new one), and with no preview: duplicates are filled in, not
repeated, so the same package twice adds nothing. The file is deleted only once
the save holding its words has landed; if that save fails the file stays and is
read again next time. A file that does not open goes to `Inbox/Failed/` under a
name that overwrites nothing, the library untouched, and `inboxFailure` puts
one line on Home with Show in Finder. `.tmp` files are the bridge's, still being
written, and are left alone. Requests to collect while a pass is running are
folded into that pass, which looks again before it ends.

A `.wordsremove` is a list of words the extension added and the learner then
took back. It is taken in the same pass and in the same order as the packages —
by name, so "added, then taken back" arrives as it happened, whatever dates the
files carry — and `BrowserRemoval` carries it out: profile by language codes,
deck by its full path ("Show › S01E03"), word by the same spelling rule the
duplicate check uses (`Sameness`). It removes a word only if that word is not a phrase, every
card is still New and the review history has no answer for it; anything else,
and anything it cannot find, is left alone, so asking twice is harmless. Decks
are never removed. The file goes after the save, or straight away when nothing
changed; one that cannot be read goes to `Inbox/Failed/` like a package.

### Bridge 2.0: the AI over a socket

`ai.ask`, `ai.cancel` and `ai.status` do not run in the broker. `words-bridge` hands
them to `BridgeRelay` (`Words/Bridge`, Foundation and Darwin only), which keeps one
connection to Words on the Unix socket `bridge.sock` in the data folder (mode 0600, at
most 103 bytes of path) and passes frames on as they come. Reading the browser and
reading Words are separate, so a stream coming back never holds up an `ai.cancel` going
out. Only `ai.ask` and `keys.*` may start Words: `BridgeWake` launches `Words.app --bridge-host`
through `NSWorkspace` and waits up to 20 seconds for the socket (`no-words`
otherwise); `ai.status` and `ai.cancel` answer for themselves when nobody listens. A
connection that ends with requests unanswered turns each into `ai-failed` /
`interrupted`; a frame over `BridgeFrame.maxReply` (900 000 bytes, under Chrome's
1 MiB) becomes `ai-failed` / `other`. The commands of version 1 are still
`BridgeHandler`'s, and `hello` now also says `bridge: "2.0"` and `features: ["ai", "settings", "memory", "stages", "keys", "time"]`.

`time.put` brings the time Practice took in Words EX. It is written down like `remove`, as a
`.wordstime` file in `Inbox/`, and wakes nobody: a browser sends each day's whole sum, so one
sent twice counts once. The app adds it to `StudyTime.json` (`StudyTimeStore`), together with
WordFall's answers, which the game keeps without days; reviews and practice are in the history
and Dictation in its own file. `StudyTime` is the one count of them all that Home and
Statistics show.

`keys.put` and `keys.get` take the same road and may start Words too: they keep the API keys
of Words and Words EX the same, the last change winning. `BridgeKeys` reads the requests,
`APIKeySync` (`AI`) decides. When each key was typed, replaced or removed is in
`APIKeyLedger` (plain settings, never a key); keys older than the ledger enter it with the
Keychain's date, read without reading the key. A key from the browser goes to the Keychain and
changes neither the chosen AI nor the connection; an engine already using that service is made
again (`AIHub.refresh`). Keys go out only while "Share API keys with Words EX" is on (off by
default), only what is newer than the browser's, and only for the places it has: Claude, Gemini
and one OpenAI-compatible service. Then `hello` adds `"keys-get"` and `keysChangedAt`, so the
browser asks only when something changed. A request lost on the way is `io`, not `ai-failed`.

The broker also answers `settings.get` and `memory.read` itself, without waking Words, and
`snapshot` carries a `stage` per word and comes in pages. `BridgeStage` (Foundation only)
decides the stage from the recognition card: no repeats is `new`, a review interval of 21
days or more (`SchedulingState.matureDays`, kept equal by a check) is `known`, anything
else `learning`. A page of `snapshot` is cut at 880 000 bytes; `cursor` and `next` are
decimal indices of the first entry, and `profiles` and `decks` repeat on every page.
`BridgeSettings` reads the chosen AI from the app's own settings through `CFPreferences`
(domain `com.words.app`, keys `companion` and `apiConnection`), never the Keychain, so no
key can reach an answer of the broker's own; `memory.read` reads `Wordy/Memory.json` and gives the general
facts and those of the profiles in the library, of any pair, nothing else of a fact. The broker still writes
nothing but `Inbox/`.

In Words, `BridgeHost` (`App`) owns the `BridgeSocketServer` and the `AIHub` the app uses.
`BridgeAIResponder` answers one ask at a time, in order: it checks the engine's
readiness (`ai-unavailable` + `reason`), streams `chunk` / `reset` frames from the
whole-answer-so-far that an `AISession` yields (`BridgeChunker`), and ends with one
final frame; failures are `ai-failed` + `reason` (`AIFailure.bridgeReason`). The answer
names the engine and, for an API, its provider, never the key. A `schema` is appended
to the text as a JSON-only hint (`BridgeAIResponder.prompt`; ignored for `chat`, not held
to by the model), and `maxTokens` is capped at 16 384 for `translate` and `prepare`, 4096
otherwise. `Scripts/bridge-bench.py` translates a whole series through the broker with
the extension's own prompts and measures speed and answer shape. A `chat` ask gets
Wordy's instructions and the memory block of its language from `BridgeChat` (`Model`),
read with `FileLibraryPersistence.peek` and `MemoryStore.peek` when the app has not
loaded them; nothing is written to the library or the memory (in a chat from the browser Wordy only reads the memory). After a chat ask is answered, the responder hands the question and the whole answer to `ChatStore.recordBridgeAnswer` (`BridgeChat.record` decides what the chat becomes: origin `wordsEX`, the browser's `chatID`, the turns it had on the first ask, then the question and answer of each ask). The `ChatStore` is the one `BridgeHost` owns and the window uses, so a Words without a window writes `Chats/` (and flushes it on quit) while the library and the memory stay untouched; `outsideSaves` tells an open Chats section to read again. A Words the broker started
runs as an accessory app with a `MenuBarExtra`; its window stays closed until "Open
Words" (`WindowContent`), and `BridgeIdle` decides from the wall clock when to unload
the model (5 minutes without a request) and to quit (30), but only while the window
was never opened. `Scripts/bridge-ask.py` talks to the broker the way the browser does.

### Asking before words are lost, and photographs pointed at

Deleting words or starting them again cannot be undone (a deletion takes history and
files with it), so every way of doing either — Backspace in the table, the menus, the
word window, the trash in "Added Just Now" — goes through `WordActionRequest`, a
dialog worded by `WordActionPrompt` (`Model`) that counts the words that exist, not the
ids it was handed. A photograph dropped on a word or chosen in a panel is read by
`PhotoIntake` (`Model`) off the main thread, refused above 50 MB before it is read, and
downloaded with a time and size limit when it is a web address; `PhotoPreparation`
checks that the bytes are a picture and every refusal comes back as a sentence.
`ExportModel.reset()` ignores a changed tick while a package is being written and
`perform` turns a second write away.

The writing tools in a chat (stage 16b) only propose. `WordyToolbox.reply` runs
`WordyTools.action` and `WordyChanges.propose` and returns the `WordyProposal`; the model is
told that nothing has changed yet. `CardAssistant.propose` keeps one proposal per answer
in memory (`proposals`, never in the file) and joins the calls of one answer with
`WordyChanges.combine` (a field written twice is one change; new words for two decks are
turned down with `oneDeckPerCard`). `WordyCard` (`Model`) turns a proposal into the sections
of the card and the "Applied · …" and "Undone" lines; `WordyChangeCard` draws it under the
answer with Apply and Not now. Apply goes through `LibraryStore.applyWordy`
(`LibraryStore+Wordy.swift`) — `WordyChanges.apply` on a copy, replaced only on success —
and the receipt is stored as a `WordyChangeMark` in `Chat.changeMarks` (optional field,
chat format still 1). Undo is `LibraryStore.undoWordy`; the mark gets `undoneAt` and what
stayed. The model hears what happened (Apply, Not now, Undo) as a line before the next
question. `WordEditor` draws a `WordyMark` beside any field Wordy wrote and the learner
has not changed.
