<div align="center">
  <img src=".github/assets/banner.webp" width="100%" alt="Words, a free vocabulary app for macOS: learn words in 31 languages, a little every day. Spaced repetition, an AI companion, word games and Anki import.">
  <br><br>
  <a href="https://github.com/Ta2-me2/Words/releases/latest"><img src=".github/assets/download.png" width="206" alt="Download Words for macOS, free"></a>
  <br>
  <sub>macOS 26 or later, Apple silicon</sub>
</div>

<br>
<p align="center"><img src=".github/assets/review.webp" width="100%" alt="A review: a Spanish word appears, then its meaning and example, and a rating brings the next card"></p>

## What it does

### 🧠 Remember words for good

Words shows you each word shortly before you would forget it. Press <kbd>Space</kbd> to see the answer, then rate how well you remembered it. Easy words come back in weeks or months, hard ones much sooner.

### 💬 Ask Wordy

Wordy is the AI companion next to your card. Ask for a hint, another example or the grammar behind a phrase. Wordy can also do the work for you: ask for a deck of 20 words about airports, look it over and press **Apply**.

<p align="center"><img src=".github/assets/wordy.webp" width="100%" alt="Asking Wordy for another example during a review, then for a new deck, which is added with Apply"></p>

### ✍️ Add words your way

Type one word, paste a whole list or import an Anki deck. Wordy can write the example sentence. Add a photo, a drawing or your own recording to make the word stick.

<p align="center"><img src=".github/assets/add.webp" width="100%" alt="Typing a word with its article, letting Wordy write the example and adding a photo"></p>

### 🎮 Play with your words

**Dictation** reads a phrase aloud and you type what you heard. **WordFall** is a downhill race: steer through the gate with the right answer. Games never change your review schedule.

<p align="center"><img src=".github/assets/games.webp" width="100%" alt="Steering through gates in WordFall, then typing a phrase by ear in Dictation"></p>

### 🍿 Collect words from shows

[Words EX](https://github.com/Ta2-me2/WordsEX) is a free Chrome extension for learning from YouTube, Netflix and other sites with subtitles. Press **+** on a word and it goes to Words, together with the line it came from. To link the two, open **Settings → General** in Words and click **Connect** next to your browser.

<p align="center"><img src=".github/assets/words-ex.webp" width="100%" alt="A word from the subtitles of a video becomes a card in Words, together with its line"></p>

<a id="install"></a>

## Get started

1. [Download Words](https://github.com/Ta2-me2/Words/releases/latest), open the `.dmg` and drag **Words** to **Applications**.
2. Open Words. macOS will block it the first time, because the app isn't signed with a paid Apple Developer certificate. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.
3. Tell Wordy which language you are learning. **Getting Started** on Home then helps you add your first words.

When a new version comes out, an **Update** button appears at the bottom of the sidebar. Click it, and Words updates itself.

<details>
<summary>macOS says the app is damaged?</summary>
<br>

macOS says this about downloaded apps it can't verify. Run this command in Terminal, but only for a copy downloaded from this project's releases:

```bash
xattr -dr com.apple.quarantine /Applications/Words.app
```

</details>

## Turn on AI for free

> [!IMPORTANT]
> Words works without AI, but AI is what brings Wordy to life: explanations, examples, whole decks on request. **You can get it for free with a Gemini key from Google.**
>
> 1. Open [Google AI Studio](https://aistudio.google.com/apikey), sign in with your Google account and click **Create API key**. Copy the key.
> 2. In Words, open **Settings → AI**. Next to **API**, click **Edit…**, choose **Google Gemini** and paste the key into **Key**.
> 3. Click **Check Connection**. When it says **Works**, select **API** in the list.
>
> It stays free as long as you don't turn on billing in Google AI Studio.

<sub>The free tier has request limits and isn't available in some countries. Google may use what you send to improve its products.</sub>

Prefer something else? All of these are in **Settings → AI**:

| | What you need | Good to know |
|---|---|---|
| **Apple Intelligence** | A Mac with Apple Intelligence turned on | Free, nothing to download. Explains and chats, but can't add words or make decks for you |
| **A model on your Mac** | macOS 27 and 2–6 GB of disk space | Free, private and works offline. Words recommends one that suits your Mac |
| **Your own API key** | A key from OpenAI, Anthropic, OpenRouter, Groq or DeepSeek | You pay the provider. Ollama and LM Studio work too, without a key |

## Coming from Anki?

> [!TIP]
> Go to **Add Words → From Anki** and choose your `.apkg` file. Words finds the word, the meaning, the recordings and the pictures, and shows you the finished card before you import.

<sub>If Words can't read the file, export the deck from Anki again with **Support older Anki versions** turned on. Your Anki review history isn't imported, so the words start as new.</sub>

## Keys

| During a review | |
|:-:|---|
| <kbd>Space</kbd> | Show the answer |
| <kbd>1</kbd> <kbd>2</kbd> <kbd>3</kbd> <kbd>4</kbd> | Again, Hard, Good, Easy |
| <kbd>P</kbd> / <kbd>Shift</kbd> <kbd>P</kbd> | Hear the word / the example |
| <kbd>Esc</kbd> | Stop for now and continue later the same day |

| Anywhere in Words | |
|:-:|---|
| <kbd>⌘</kbd> <kbd>R</kbd> | Start a review |
| <kbd>⌘</kbd> <kbd>N</kbd> | Add a word |
| <kbd>⌘</kbd> <kbd>I</kbd> | Paste a list of words |
| <kbd>⌘</kbd> <kbd>1</kbd> … <kbd>7</kbd> | Switch between sections |

| In Dictation | |
|:-:|---|
| <kbd>⌘</kbd> <kbd>J</kbd> / <kbd>⌘</kbd> <kbd>L</kbd> | Hear the phrase again / slower |
| <kbd>Shift</kbd> <kbd>⌘</kbd> <kbd>H</kbd> | Show the phrase |

## Hidden gems

Small things you might not find on your own.

**While you study**

| Try this | What happens |
|---|---|
| **Study More Today…** in the **Study** menu | More cards for today, your usual limits stay the same |
| **Endless Practice** in the same menu | Practice as long as you like without changing the schedule |
| Click **⋯** above the card | Fix a typo or draw a picture without leaving the review |
| **To Note** or **To Example** under Wordy's answer | Saves the answer to the card |
| Right-click Wordy | Start a new conversation or hide Wordy |

**When you add words**

| Try this | What happens |
|---|---|
| Type *die Mutter* | Words understands the article and saves the gender |
| Press <kbd>⌘</kbd> <kbd>G</kbd> | Wordy writes the example and its translation |
| Drop a photo anywhere on the card | It becomes the word's picture |
| **AI Prompt…** next to a pasted list | A ready prompt, so any AI can write a list Words understands |
| **File → Add Recordings…** | Matches a folder of audio files to your words by name |

**Around the app**

| Look here | What you get |
|---|---|
| **Freeze Today** on Home | Keeps your streak on a day off, twice a week |
| **Words remembered** in the language settings | Fewer reviews or less forgetting, you choose the balance |
| **Export → Statistics** | A PDF report for your teacher, or detailed statistics to show an AI |
| **Export → Back Up Library** | Everything in one file, ready to open on another Mac |
| **Settings → Wordy** | What Wordy remembers about you, and every prompt behind the answers. You can edit both |

---

**Privacy.** No accounts, no analytics. Your words are stored on your Mac in `~/Library/Application Support/Words`. They leave it only if you choose an AI provider on the internet, and Words tells you first. Once a day Words asks GitHub whether there is a newer version; you can turn that off in **Settings → General**.

**Found a bug or have an idea?** [Open an issue](https://github.com/Ta2-me2/Words/issues).

<a id="building"></a>

## Build from source

Requires Xcode 27 and a Mac with Apple silicon. You don't need an Apple Developer account.

```bash
git clone https://github.com/Ta2-me2/Words.git
open Words/Words.xcodeproj
```

Press **Run** in Xcode. The first time, it asks about MLX's build plugins: choose **Trust & Enable**. If the build stops at `cannot execute tool 'metal'`, run `xcodebuild -downloadComponent MetalToolchain`.

`Tests/run.sh` runs the checks, no window needed. How the app is built inside: [ARCHITECTURE.md](ARCHITECTURE.md).

## License

The code is under the [MIT License](LICENSE). AI models you download in Words come under their own licenses. Logos and trademarks belong to their owners.
