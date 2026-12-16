<p align="center"><img src="landing/public/assets/icon.png" width="96" alt="Wasla icon"></p>

<h1 align="center">Wasla — وصلة</h1>

<p align="center"><b>Your whole computer, in one island.</b><br>
Messages, prayer times, the Qur'an, your clipboard, files and tasks, one hover away at the top of your screen.</p>

<p align="center">
  <a href="https://wasla.abdelkarim17dev.workers.dev"><b>Website &amp; downloads →</b></a><br>
  Free beta · macOS 14+ (Apple Silicon) · Windows 10/11 (64-bit) · Darija, Français, English, العربية · Made in Morocco
</p>

| Mac: it lives in the notch | Windows: a pill at the top of the screen |
|---|---|
| ![Wasla on Mac](landing/public/assets/mac-home.png) | ![Wasla on Windows](landing/public/assets/win-home.png) |

## What it does

| | Mac | Windows |
|---|:-:|:-:|
| **Messages**: WhatsApp (several numbers), WhatsApp Business, Gmail, Instagram, Messenger, Outlook. Reply from the island or say « plus tard ». | ✓ | ✓ |
| **Salat**: prayer times by your country's method (Habous in Morocco), the adhan, morning and evening adhkar | ✓ | ✓ |
| **Qur'an**: Warsh text, your khatma page by page | ✓ | ✓ |
| **Clipboard**: a price in dollars becomes dirhams, a link becomes a QR code, a phone number opens WhatsApp | ✓ | ✓ |
| **Files**: rename, convert, compress, make a PDF or a zip; drop the file on the island. Screenshots. | ✓ | ✓ |
| **Home**: clock, next prayer, music controls, Focus timer, latest messages, quick note, weather | ✓ | ✓ |
| **Tasks**: to do, in progress, done | ✓ | ✓ |
| **Hder** (⌃⌥D): dictate in Darija, French or English; the text is typed where your cursor is | ✓ | |
| **Meeting Copilot**: listens to the meeting and suggests what to answer and what to ask | ✓ | |
| **Voice reminders** (⌃⌥R): « Fakkarni ghedda m3a 10 » and it's saved | ✓ | |
| **Text from the screen** (⌃⌥T), lyrics, translation | ✓ | |
| **IA tab**: your Claude Code and Codex sessions and usage (off by default) | ✓ | |

On Windows, **Ctrl+Shift+Space** opens the island and **Ctrl+Shift+V** opens the clipboard.

## Install

Neither app is signed by Apple or Microsoft yet, so both systems warn you the first time.

**Mac**
1. Download the zip from the [website](https://wasla.abdelkarim17dev.workers.dev), open it and drag **Wasla** into Applications.
2. Open Wasla. If macOS says *"Wasla.app" Not Opened*, click **Done** (the app is not notarized by Apple yet).
3. Go to **System Settings → Privacy & Security**, scroll to the bottom, click **Open Anyway** and confirm with your password or Touch ID.
4. Hover over the notch.

**Windows**
1. Run the downloaded installer.
2. If Windows shows *"Windows protected your PC"*: **More info → Run anyway**.
3. Press **Ctrl+Shift+Space**.

> The Windows installer on the website is **0.2.3**. It was built before the privacy changes below (strict CSP, file access limited to your user folder, rounded weather location). The next installer goes up once it has been tested on a real PC.

## Privacy

Wasla has **no server, no account and no analytics**. Nothing is sent to us.

Some features call these services directly from your computer:

| Service | What it receives | When |
|---|---|---|
| [open-meteo.com](https://open-meteo.com) | your position rounded to about 10 km (Windows: also the city you type) | weather |
| WhatsApp, Gmail, Instagram, Messenger, Outlook | your own accounts, in their own web pages inside the app | Messages |
| [lrclib.net](https://lrclib.net) | song title, artist and length | lyrics, if « Paroles » is on (Mac) |
| Google Translate | the text you translate | only when you click Translate (Mac) |
| Claude Code CLI (Anthropic) | the text or transcript you send | Copilot, Hder summary, voice reminders (Mac, on your action) |
| Apple Maps | the city you search | choosing your city (Mac) |
| open.er-api.com, mp3quran.net, hisnmuslim.com | nothing personal (downloads only) | currency rates, recitations, adhkar audio |
| Fontshare, Google Fonts | nothing personal (font files) | Windows interface fonts |

**Works offline:** prayer times and adhan, Qur'an, adhkar, clipboard, files, tasks, reminders, calendar, Focus, music controls, and Hder dictation (whisper.cpp runs on your Mac).

The **IA tab** (Mac) reads `~/.claude` and `~/.codex` on your computer to show your sessions. It is off for new users: nothing is read until you turn it on in Réglages.

## Build from source

### Mac

Needs macOS 14+, Xcode 16 (Swift 6) and [cmake](https://cmake.org) (`brew install cmake`).

```sh
cd mac
scripts/run.sh       # builds, wraps build/Island.app, signs it ad hoc and starts it
scripts/package.sh   # build/dist/Wasla.app and Wasla-mac-arm64.zip, without starting it
```

- With an ad hoc signature, macOS asks for its permissions again after every build. `scripts/signing-setup.sh` creates a local self-signed identity (in its own keychain under `~/Library/Application Support/Island/signing`) so they stick.
- **Hder** needs [whisper.cpp](https://github.com/ggml-org/whisper.cpp) (`brew install whisper.cpp`) and the model `ggml-large-v3-turbo-q5_0.bin` in `~/.local/share/whisper-models/`. The better Darija model is optional: `scripts/darija/setup.sh` (needs [uv](https://github.com/astral-sh/uv), downloads about 1.8 GB).
- **Copilot, Hder summaries and voice reminders** use the [Claude Code](https://claude.com/claude-code) CLI, signed in, at `~/.local/bin/claude`.
- Video and WebP conversions use `ffmpeg` and `cwebp` from Homebrew (`brew install ffmpeg webp`).

### Windows

Tauri 2 (Rust + WebView2) and React. Needs Node 22, Rust stable and the [Tauri prerequisites](https://tauri.app/start/prerequisites/).

```sh
cd windows
npm ci
npm run tauri dev    # the app
npm run dev          # only the interface, in a browser: http://localhost:5420/?preview=open&tab=home
npx tauri build      # the installer
```

Every push to `main` that touches `windows/` builds the installer on GitHub Actions (artifact **Wasla-Windows**) and runs `cargo audit` and `npm audit`. More in [windows/README.md](windows/README.md).

### Website

```sh
cd landing
npm ci
npm run dev          # http://localhost:5430
```

## Repository

| Folder | What |
|---|---|
| [`mac/`](mac) | macOS app (SwiftUI + AppKit) |
| [`windows/`](windows) | Windows app (Tauri 2 + React) |
| [`landing/`](landing) | the website (Vite, GSAP) |
| [`design-explorations/`](design-explorations) | design studies for the website |

Both apps share the Messages bridge: `mac/Resources/Bridge/notify.js` and `windows/src-tauri/bridge/notify.js` are the same file; keep them in step.

## Credits

- Adhan recordings by Mokhtar Hadj Slimane and Mishary Rashid al-Afasy (archive.org, Public Domain Mark).
- Qur'an text and font (Warsh): King Fahd Glorious Qur'an Printing Complex, used unchanged under its terms.
- Adhkar: [Seen-Arabic/Morning-And-Evening-Adhkar-DB](https://github.com/Seen-Arabic/Morning-And-Evening-Adhkar-DB) (MIT).
- Icons: [Hugeicons](https://hugeicons.com) free set (MIT).
- Parts of the notch code come from [LiveIsland](https://github.com/charonova/LiveIsland) (MIT, © 2026 Aissam Irhir).
- Now playing on Mac: [mediaremote-adapter](mac/ThirdParty/mediaremote-adapter) (BSD-3-Clause, © 2025 Jonas van den Berg and contributors).

Full list with sources and checksums: [mac/Resources/SOURCES.md](mac/Resources/SOURCES.md).

## Feedback

Bugs and ideas: [open an issue](https://github.com/karim98ake/wasla/issues).
