<div align="center">

<img src="docs/icon.png" width="128" alt="TelePrompter icon">

# TelePrompter

**A teleprompter for Mac that listens, and keeps up with you.**

### [Download for Mac](https://github.com/LakshyaSingh/TelePrompter/releases/latest/download/TelePrompter.dmg)

[Visit the website and watch the film](https://teleprompter-mac.vercel.app)

Free · macOS 26 or later · Apple silicon and Intel

<img src="docs/prompter.png" width="620" alt="The prompter window: words already spoken are dimmed, upcoming words are bright">

</div>

Most teleprompters scroll at a fixed speed and make you chase them. This one follows your voice. Slow down, stop, or
reword a sentence, and it stays with you. It lives in the menu bar and floats just under your camera.

## Highlights

- **Follows your voice.** Each word dims as you say it. Skip a paragraph or go off script, and it finds you again after a few matching words.
- **Private.** The prompter is hidden from screen sharing and recordings by default. Speech is recognized on your Mac whenever the language supports it.
- **Right under the camera.** Opens out of the Dynamic Island or the notch, or hangs from the top of any other screen, so you look almost straight into the lens.
- **Three ways to scroll.** Follow your *voice*, move with any *sound*, or roll at a *constant* speed.
- **Quick to start.** Copy some text and press **Start from Clipboard**, or right-click selected text and choose **Services → Start TelePrompter**.
- **Opens your files.** Word, PDF, Markdown, RTF and plain text, plus the speaker notes from a PowerPoint deck.
- **Shows how long is left.** A progress line and a time estimate that adjusts to how fast you read.
- **Hands-free.** Move around with spoken commands, keyboard keys, foot pedals, clickers or game controllers.
- **Looks how you like.** Fonts, sizes, spacing, colors, reading height, mirroring for teleprompter glass, and presets to save it all.

<div align="center">
<img src="docs/settings.png" width="420" alt="General settings with a live text preview">
<img src="docs/menu-bar.png" width="420" alt="Menu Bar settings with a live preview of the menu">
</div>

## Install

1. **[Download TelePrompter.dmg](https://github.com/LakshyaSingh/TelePrompter/releases/latest/download/TelePrompter.dmg)**
2. Open it and drag **TelePrompter** to **Applications**.
3. Open TelePrompter. macOS will say it can't verify the app, so click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to TelePrompter.

You only do steps 3 and 4 once. The warning appears because the app isn't notarized by Apple.

Needs macOS 26 or later, on Apple silicon or Intel. A short welcome sets up microphone and
speech recognition access the first time you open it.

TelePrompter checks once a day for a newer version, then downloads and installs it when you say so. You can turn the
check off in **Settings → About**. If you have version 1.2 or earlier, download the new version from here one last time.
macOS may ask for microphone and speech access again after an update.

## Using it

1. Copy the text you want to read.
2. Click the quotation mark in the menu bar and press **Start from Clipboard**. To use a document instead, click the folder.
3. Start talking.

Anything in `[square brackets]` is a note to yourself: it's shown dimmed, and you don't need to say it.

| Key | Action |
|---|---|
| `⌥⌘P` | Play or pause, from any app |
| `⌥⌘F` | Make the prompter follow your pointer, from any app |
| `Space` | Play or pause |
| `↑` `↓` | Previous or next sentence |
| `←` `→` | Previous or next paragraph |
| `⌘+` `⌘−` | Text size |
| `⌘E` | Edit the script |

You can also click a word to jump to it, or scroll with two fingers and rest for a second to continue from there.

## How it works

| Folder | What's inside |
|---|---|
| `Sources/Audio` | Microphone input, speech recognition, and the matcher that lines up speech with the script |
| `Sources/Prompter` | The floating window, text rendering, and scrolling |
| `Sources/MenuBar` | The menu bar icon and popover |
| `Sources/Settings` | The settings window |
| `Sources/Model` | Preferences, scripts, presets and stats |
| `Sources/Input` | Global shortcuts, keyboards and controllers |

**When you go off script:** if you change, add or skip a few words, TelePrompter looks ahead in the script for the last
few words you said and picks up from there.

**When your Mac mishears you:** speech recognition often guesses a word, then corrects it a moment later. TelePrompter
rechecks your place each time, so those corrections don't make the script jump backwards.

Transcription uses Apple's `SpeechAnalyzer`, and falls back to `SFSpeechRecognizer` for other languages.

## License

[MIT](LICENSE)
