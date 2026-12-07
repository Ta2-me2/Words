<div align="center">
  <img src="Words/Resources/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Words app icon" />

  # Words

  **A little practice. A growing vocabulary.**

  A native macOS app for learning words — with spaced repetition, your own decks, and Wordy, an AI companion that runs on your Mac or on the provider you choose.

  No account. No server. Your vocabulary stays on your Mac.

  [Download](https://github.com/Ta2-me2/Words/releases/latest) · [Install](#install) · [Build from source](#building) · [Report an issue](https://github.com/Ta2-me2/Words/issues)

  [![Checks](https://github.com/Ta2-me2/Words/actions/workflows/checks.yml/badge.svg)](https://github.com/Ta2-me2/Words/actions/workflows/checks.yml)
</div>

---

## About

Words gives the vocabulary you collect a place to grow. Add a word, bring in a list, or import an Anki deck, then learn through daily reviews, examples, audio, and visual associations.

Reviews use **FSRS** — the Free Spaced Repetition Scheduler, the one Anki ships — written out in this project rather than imported, so two words learned on the same afternoon can end up months apart. Alongside your cards, **Wordy** explains words and grammar, keeps your conversations, remembers how you like to learn, and — when you ask — builds decks and fills in examples, never changing a thing until you press **Apply**. **WordFall** and **Dictation** turn your own vocabulary into games.

> Built with SwiftUI for Apple silicon Macs. The library is one JSON file and a folder of media on your own disk. Wordy runs on Apple Intelligence, on a model downloaded to the same Mac, or on an API key of your own — your choice, and nothing leaves the Mac unless you pick a provider that lives elsewhere.

### New in 2.0

- **Wordy**, one companion everywhere: in the first-launch introduction, beside the card, in Chats, in Dictation and in the Words EX browser extension.
- **Your choice of AI**: Apple Intelligence, four local models with a recommendation for your Mac, or OpenAI-compatible, Anthropic and Gemini APIs.
- **Chats**, **memory**, and **actions with Apply and Undo**.
- **Getting Started** on Home, a one-minute introduction, a new Dictation, and a Games shelf.
- **Words EX**: the Chrome extension explains a series' lines with the AI chosen in Words, even while Words is closed.

---

## Features

### Home

Your daily learning at a glance. See the reviews and new words waiting for you, choose a study direction, and start a session. A streak tracker and activity calendar help you follow your routine, with an overview of all your languages below.

The first launch takes under a minute: Wordy asks what you are learning and in which language you want the meanings, shows one live card, and hands you to Home. There a **Getting Started** block offers the next steps — **First Words** (a starter deck from Wordy, an Anki deck, a `.wordspack` or your own), **AI**, **Tutor** (your goal, level and minutes a day) and **Words EX**. Do each or hide it; the block goes away when nothing is left.

- Set daily limits for new words and reviews, with separate limits for individual decks.
- Choose the days you want to study and use streak freezes when life gets busy.
- Ready for another round? **I want more** adds to today's allowance without changing your usual limits.

<p align="center">
  <img src="https://github.com/user-attachments/assets/899c8bc3-d20a-424f-9d49-8d5aefe2fcb7" width="92%" alt="Words Home with daily reviews, a streak tracker, and an activity calendar" />
</p>

### Add Words

Four ways in: one word at a time, a whole list pasted, an Anki `.apkg` deck, or a `.wordspack` another copy of Words exported. Only the word and its meaning are required; add pronunciation notes, gender, an example sentence, its translation, and a personal note whenever they help.

- The one-word side is an empty card rather than a form: every field stands where the finished card puts it, and Tab moves from one to the next.
- Type an article with a word, such as **die Mutter**, and Words files the gender.
- Attach a photo or draw an association with PencilKit to make a word more memorable.
- Paste lists with flexible formatting — blank lines, Markdown bullets, tabs, a dash where a semicolon should be — or copy the included prompt to have an AI prepare one for you.

**Examples, written for you.** A word is easier to keep when it comes with a sentence, and writing one for every word is the part people give up on. A button beside the example has the companion write the sentence and its translation, on this Mac, in the pair of languages you are studying — in the single-word editor, in every row of a pasted list, and in the Library, which goes over the words that have none in a run, oldest first. Nothing is saved until you have read it: what it writes arrives in the field, where it can be corrected or thrown away before the word goes in.

<p align="center">
  <img src="https://github.com/user-attachments/assets/65bf471d-d9ee-450a-8d5e-60bcb808a048" width="92%" alt="Adding a single word, with the article typed in front of it and the gender filed automatically" />
</p>

The Anki importer reads the messes real shared decks arrive in: it guesses which field is the word, which the meaning, which the article, and lines recordings and pictures up with the notes they belong to.

<p align="center">
  <img src="https://github.com/user-attachments/assets/66738fab-5763-463a-ba37-74e29ac94057" width="92%" alt="Importing an Anki deck, mapping its fields onto a Words card with a preview beside it" />
</p>

### Library

A home for every word you collect. Organize your vocabulary into decks and subdecks, give them their own icons, and search your library as it grows. See each word's meaning, deck, audio, visual association, learning stage, and next review date in one table. A word with no example can be given one by the companion — the Library writes them in a run, oldest first, and nothing is saved until you have read it.

<p align="center">
  <img src="https://github.com/user-attachments/assets/bb4b8889-bf98-4944-b1c8-23f6477b2235" width="92%" alt="Words Library showing vocabulary, decks, learning stages, and review dates" />
</p>

### Statistics

See how your vocabulary is developing: words you have not started, words you are learning, and words you know well. Follow your review activity, recall rate, and daily average, then look ahead at the reviews coming up.

It also checks the schedule itself: the share of words you meant to remember against the share that actually came back, grouped by how long each had waited. If the two disagree, one setting puts it right.

<p align="center">
  <img src="https://github.com/user-attachments/assets/6c0480b4-f05f-4a30-88b9-78cc1c605cd8" width="92%" alt="Statistics with vocabulary progress, review history, and upcoming reviews" />
</p>

### Review & Practice

Learn in either direction — word → meaning, meaning → word, or a mix of both. Reveal the answer, listen to the word and its example, then rate your recall with Again, Hard, Good, or Easy. FSRS uses your response to schedule the next review.

For extra repetition, switch to practice without changing your review schedule, using today's cards or an endless session. Keyboard shortcuts keep reviews moving: Space reveals the meaning, 1–4 rates your answer, and P plays the word.

<p align="center">
  <img src="https://github.com/user-attachments/assets/010cc48f-1c18-4285-8bf9-b754163459ae" width="92%" alt="Review card with a meaning, example sentence, audio, and four recall ratings" />
</p>

### Games

Both games are played with the language's own words, and neither touches your schedule.

- **Dictation** — a phrase is read aloud and you type it back; all you see is its shape, one first letter per word. It plays your words, the examples kept with them, or sentences you write yourself, and a word with no example can be given one by the companion without leaving the game. Marked word by word, with a dropped accent told apart from a word got wrong, and a daily goal of its own.
- **WordFall** — a RealityKit vocabulary game built around your own decks. Choose a deck and study direction, find the right meaning as you play, and follow your points, levels, and accuracy.

<p align="center">
  <img src="https://github.com/user-attachments/assets/e92e842a-4c42-4fb0-8381-6f71945d0499" width="92%" alt="Dictation: a phrase read aloud, typed back into a box per word, and marked word by word" />
</p>

<p align="center">
  <img src="docs/screenshots/wordfall.png" width="92%" alt="WordFall vocabulary game with deck selection, levels, points, and accuracy" />
</p>

### Wordy

Wordy is the small cloud that lives in every AI feature of Words. Click it beside a card and it slides out to the corner of the sheet with a conversation about the word you are learning: a hint while you are still trying to remember, an example, a grammar question in your own language. The ratings and Space keep working until you click into the chat.

- **Chats.** Every conversation is kept — from reviews, practice, Dictation, Words EX, or started on its own — and can be continued later with the same card in mind. Search them, archive them, send an answer **To Note** or **To Example** of the card. A long chat is compacted before it outgrows a small model.
- **Memory.** Wordy notes what it learns about you — your level, your goal, that you like short answers — with a line in the chat you can undo. Settings ▸ Wordy lists every fact to edit or delete, and one switch turns memory off.
- **Actions.** Ask for *a deck of 20 words about airports*, *examples for the words that have none* or *fewer new words on weekdays*. Wordy answers with a card showing exactly what will be added or changed and an **Apply** button; every applied change has its own **Undo**, which survives a restart. Wordy cannot delete a word or a deck, and cannot touch your schedule or review history — the checks in `Tests/run.sh` hold it to that. Fields Wordy wrote carry a small mark until you edit them.
- **Your prompts.** Settings ▸ Wordy ▸ **Edit Prompts…** shows every instruction Wordy is given, and lets you rewrite any of them or put the original back.

### Choosing an AI

Settings ▸ AI offers three kinds of engine. Wordy never switches between them on its own: if one fails — no network, an expired key, a rate limit — it says why in plain words and offers to answer with another one you already have.

| | What it needs | What it can do |
|---|---|---|
| **Apple Intelligence** | A Mac where it is turned on; nothing to download | Works right after the introduction. Explains and chats; no actions. |
| **Local models** | macOS 27 and a download of 1.7–6 GB from Hugging Face | Runs entirely on your Mac through [MLX](https://github.com/ml-explore/mlx-swift-lm). |
| **API** | Your own key | OpenAI-compatible (OpenAI, OpenRouter, Groq, DeepSeek, or Ollama and LM Studio on `localhost`), Anthropic, Google Gemini. |

The local models, all Apache-2.0:

| Class | Model | On disk | Actions |
|---|---|---|---|
| Fast | Qwen3.5-2B | 1.75 GB | — |
| Medium | Qwen3.5-4B | 3.06 GB | ✓ |
| Medium | Gemma 4 E4B | 5.18 GB | — (the one that reads a word from a picture) |
| Heavy | Qwen3.5-9B | 5.98 GB | ✓ |

Settings recommends one by your Mac's memory — 8 GB: Qwen3.5-2B, 16 GB: Qwen3.5-4B, 24 GB and more: Qwen3.5-9B — and greys out what will not fit, showing what you have against what it needs. Downloads continue in the background.

API keys are kept in the macOS Keychain, never in a file. When you connect a provider, Words says plainly that cards, card pictures, chats and Wordy's memory will be sent there. **Check Connection** tries the model and finds out whether it can see pictures and use actions.

### Words EX

**Words EX** is a companion Chrome extension for watching series with subtitles in the language you are learning. **Connect Browser…** in Words links the two: words you already have are highlighted in the subtitles by stage — new, learning, known — and words you mark in a series land in a deck of their own in Words. Explanations, translations and the chat in the extension's panel come from the AI chosen in Words, even while Words is closed: the extension wakes it without a window, with an icon in the menu bar, and Words unloads the model after five quiet minutes. Your API keys stay in Words unless you turn on **Share API keys with Words EX**.

### Languages & Voices

Thirty-one languages to learn, nineteen of which have gender rules written for them — and if yours is not among them, add it yourself with its own name and flag. Keep separate language pairs, choose the language you want meanings in, pick an available macOS voice, adjust its speed, and decide whether words and examples play automatically when an answer appears.

Gender is kept as a gender rather than as an article, so the same word is marked the way each language marks it: German says *die Mutter* out loud, Russian prints *жен.* beside the entry and reads neither aloud.

Use your own recordings, or write a transcription the way you write sounds down, for the languages no system voice will ever read — Georgian is in the list, and macOS has no voice for it. Additional macOS voices can be installed from the language settings.

<p align="center">
  <img src="docs/screenshots/languages.png" width="92%" alt="Language settings with a language pair, flag, voice, playback speed, and automatic audio options" />
</p>

### Export

Export is its own section. Tick whole languages, a deck, or one subdeck; leave behind the photographs, the recordings, the drawings or your own schedule; and write it all into one `.wordspack` — a plain zip with readable JSON and a media folder, which another copy of Words opens with the decks exactly as they were.

Importing only ever adds: a word already in the language is left as it is, and nothing you have studied is overwritten — so a deck can be handed to somebody, taken back with their additions in it, and opened without losing a day of your own schedule. It is also how a library moves to another Mac, or is kept somewhere safe: the file is readable, and nothing in it needs this app to be understood.

<p align="center">
  <img src="https://github.com/user-attachments/assets/018d4916-a495-4cf8-82dc-c6c89b9cef9d" width="92%" alt="Export: languages, decks and subdecks ticked, with the media and schedule to include beside them" />
</p>

---

## Your Data

Your library is stored locally as a JSON file, with folders beside it for everything else:

```text
~/Library/Application Support/Words/
├── Library.json    Languages, decks, words, and review history
├── Media/          Recordings, photographs, and drawings
├── Chats/          One file per conversation with Wordy
├── Wordy/          Wordy's memory and your own prompts
├── Games/          Game progress
├── Inbox/          Words arriving from Words EX
└── Models/         Downloaded local models
```

No account or hosted backend is required. With Apple Intelligence or a local model, your vocabulary and conversations stay on your Mac. With an API provider, the card you ask about, the chat and Wordy's memory go to that provider — Words tells you so when you connect it. Model and voice downloads need an internet connection.

---

## Install

Download the `.dmg` from [Releases](https://github.com/Ta2-me2/Words/releases/latest), open it, and drag **Words** to **Applications**.

The first launch needs one extra step. The app is signed ad hoc, not with a paid Apple Developer certificate, so macOS will not open it straight away:

1. Open **System Settings ▸ Privacy & Security**.
2. Scroll down to the line saying Words was blocked, and click **Open Anyway**.
3. Confirm. macOS remembers the decision; every later launch is ordinary.

If macOS says instead that the app **is damaged and should be moved to the Trash**, that is the quarantine flag on a download it cannot check. Remove it from your installed copy:

```bash
xattr -dr com.apple.quarantine /Applications/Words.app
```

Only run that on a copy downloaded from this project's releases. If you would rather not take anyone's word for what you are running, [build it yourself](#building) — it is three commands, and nothing in it needs an account.

## Requirements

- **macOS 26 or later** for the app, Apple Intelligence and the API providers.
- **macOS 27** for the local models.
- A Mac with **Apple silicon**.
- **Xcode 27 with Swift 6.4** to build from source.

## Building

```bash
git clone https://github.com/Ta2-me2/Words.git
cd Words
open Words.xcodeproj
```

Build and run from Xcode. The first build resolves the Swift packages and asks you to trust MLX's build plugins — choose **Trust & Enable**.

<details>
<summary><strong>Command-line build &amp; troubleshooting</strong></summary>

Build from Terminal:

```bash
xcodebuild -project Words.xcodeproj -scheme Words -configuration Debug \
  -derivedDataPath build -skipPackagePluginValidation -skipMacroValidation build
```

MLX compiles Metal kernels. If the build stops at `cannot execute tool 'metal'`, install the toolchain:

```bash
xcodebuild -downloadComponent MetalToolchain
```

To build the disk image a release page carries:

```bash
Scripts/make-dmg.sh
```

The app is signed ad hoc and is not sandboxed. No Apple Developer account is needed to build or run it locally.

</details>

### Checks

```bash
Tests/run.sh
```

More than 4,700 checks over the scheduler, the queue, the day's allowance, decks and subdecks, the import formats, the Anki reader, the streak, the store, the export package, the dictation marking, what each of the thirty-one languages does with gender, the bridge to Words EX, the API adapters, chats and memory, and what Wordy may and may not change. They compile as a command-line binary and need no window.

```bash
swift test --package-path Packages/WordFallSDK
```

The game's own checks, kept apart because they take about a minute.

For the project structure and the decisions behind it, see [ARCHITECTURE.md](ARCHITECTURE.md).

---

## Built With

SwiftUI · FSRS · RealityKit · PencilKit · Apple Intelligence · Foundation Models · [MLX](https://github.com/ml-explore/mlx-swift-lm)

---

<div align="center">
  Made with care by <a href="https://github.com/Ta2-me2">Daniil Lavrov</a>

  MIT License — see <a href="LICENSE">LICENSE</a>. The packages under <code>Packages/</code> are covered by the same licence; the models and libraries Words downloads are each under their own.
</div>
