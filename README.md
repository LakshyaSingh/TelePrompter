<div align="center">

<img src="docs/icon.png" width="128" alt="TelePrompter icon">

# TelePrompter

**A teleprompter for Mac that listens, and keeps up with you.**

macOS 26+ · Swift · SwiftUI & AppKit

<img src="docs/prompter.png" width="620" alt="The prompter window: words already spoken are dimmed, upcoming words are bright">

</div>

Most teleprompters scroll at a fixed speed and make you chase them. This one follows your voice. Slow down, stop, or
reword a sentence, and it stays with you. It lives in the menu bar and floats just under your camera.

## Highlights

- **Follows your voice.** Each word dims as you say it. Skip a paragraph or go off script, and it finds you again after a few matching words.
- **Private.** The prompter is hidden from screen sharing and recordings by default. Speech is recognized on your Mac whenever the language supports it.
- **Three ways to scroll.** Follow your *voice*, move with any *sound*, or roll at a *constant* speed.
- **Quick to start.** Copy some text and press **Start from Clipboard**, or right-click selected text and choose **Services → Start TelePrompter**.
- **Hands-free.** Move around with spoken commands, keyboard keys, foot pedals, clickers or game controllers.
- **Looks how you like.** Fonts, sizes, spacing, colors, reading height, mirroring for teleprompter glass, and presets to save it all.

<div align="center">
<img src="docs/settings.png" width="420" alt="General settings with a live text preview">
<img src="docs/menu-bar.png" width="420" alt="Menu Bar settings with a live preview of the menu">
</div>

## Install

There's no download yet, so you'll need to build it. You need macOS 26 or later, a recent version of Xcode (built with
27.2), and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/LakshyaSingh/TelePrompter.git
cd TelePrompter
./Scripts/build.sh
```

The script builds the app and installs it to `/Applications/TelePrompter.app`, replacing any copy already there.
macOS asks for microphone and speech recognition access the first time you use Voice.

> [!TIP]
> If you have an Apple Development certificate, the script signs with it, and macOS remembers your permissions between
> builds. Without one the app still works, but you may be asked again after each build.

## Using it

1. Copy the text you want to read.
2. Click the quotation mark in the menu bar and press **Start from Clipboard**.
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

Recognizers often change their mind about words they've just reported. So the matcher re-aligns the whole recent
transcript with the script on every update, reusing the part that hasn't changed, and only moves forward unless you
allow it to go back. When the next word doesn't match, it searches the upcoming text for your last few words, allowing
for ones you added, changed or skipped.

Transcription uses Apple's `SpeechAnalyzer`, and falls back to `SFSpeechRecognizer` for other languages.

The Xcode project is generated from `project.yml`, and the icon from `Scripts/make_icon.py`.

## License

[MIT](LICENSE)
