# Penguin — Implementation Plan

This document is a self-contained plan for implementing Penguin, a macOS menu bar app that wraps yt-dlp. A new agent should be able to implement it from this document alone, without any prior context.

## Overview

Penguin is a native SwiftUI app (`MenuBarExtra`) that lives in the macOS menu bar and downloads videos and audio via yt-dlp. It is not an Xcode project — it is a Swift Package with a `build.sh` script that assembles a `.app` bundle. This keeps the repo simple and buildable from the command line.

The app is called **Penguin**. The repo is `https://github.com/pbrahmac/penguin.git`.

**Portability requirement:** the app must work for anyone on macOS, not just the machine it was developed on. No machine-specific paths, usernames, or UUIDs may be hardcoded. Everything machine-specific (yt-dlp location, Yab profile, ffmpeg) must be discovered at runtime, with a clear error and install instructions when something is missing.

## Environment assumptions (generic)

- macOS 13+ (for `MenuBarExtra`), Apple Silicon or Intel
- Xcode / Swift toolchain (for building; not required at runtime)
- yt-dlp installed (e.g. `brew install yt-dlp`) — required at runtime
- ffmpeg installed (e.g. `brew install ffmpeg`) — required for audio extraction and video merging
- Yab browser (Chromium-based) — optional; used for cookie extraction. Other browsers are also supported.

## Discovery at runtime (no hardcoded paths)

### yt-dlp
1. Search `PATH` for `yt-dlp` (e.g. via `which` or a `Process` lookup).
2. Fall back to common install locations: `/opt/homebrew/bin/yt-dlp` (Apple Silicon Homebrew) and `/usr/local/bin/yt-dlp` (Intel Homebrew).
3. If not found, show a clear error in the popover with the install command (`brew install yt-dlp`) and disable the Download button.

### ffmpeg
- Check `PATH` for `ffmpeg`. If missing, show a clear error with the install command (`brew install ffmpeg`) and disable audio downloads (video downloads may still work if yt-dlp can merge without ffmpeg — but in practice ffmpeg is required, so disable downloads entirely).

### Yab cookie profile
- Yab stores cookies in a Chromium SQLite DB at `~/Library/Application Support/Yab/Chromium/space-<id>/Cookies`.
- **Do not hardcode the space UUID.** At runtime, enumerate `~/Library/Application Support/Yab/Chromium/space-*/Cookies` and use the first one found. If none exists, show a clear error ("Yab not found or no cookie profile found") and fall back to the manual cookies.txt option.
- Yab's keychain item is `Yab Safe Storage` (service name). This is the standard for Yab and is not machine-specific.

### Python interpreter for cookie extraction
- Read the shebang line of the yt-dlp script (e.g. `#!/opt/homebrew/Cellar/yt-dlp/.../bin/python`) to find the Python interpreter yt-dlp was installed with. Use that Python to run the embedded `extract_cookies.py`. This avoids depending on the system `python3`, which may not have `yt_dlp` importable.

## Startup dependency check & install flow

On launch, the app runs a dependency check **before** showing the normal popover. The check is non-destructive and read-only; installation only happens after the user clicks a button.

### Step 1 — Check dependencies (read-only)
- Find yt-dlp (PATH → `/opt/homebrew/bin/yt-dlp` → `/usr/local/bin/yt-dlp`).
- Find ffmpeg (PATH → `/opt/homebrew/bin/ffmpeg` → `/usr/local/bin/ffmpeg`).
- If both are found → normal mode (Download button enabled).

### Step 2 — If anything is missing, show a setup popover
- The popover shows which dependencies are missing (e.g. "yt-dlp: not found", "ffmpeg: not found").
- A prominent **"Install dependencies"** button.
- A **"Skip for now"** button (user can install manually later; Download stays disabled).

### Step 3 — Install (user-initiated, streamed)
The app runs the install as a subprocess and streams output into the popover.

**If Homebrew is missing** (`brew` not on PATH, `/opt/homebrew/bin/brew`, or `/usr/local/bin/brew`):
- On **Apple Silicon**: run the official installer with `NONINTERACTIVE=1` (skips the interactive "Press RETURN" prompt):
  `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"`
  - This may need `sudo` for `/etc/paths.d` and chown; in non-interactive mode it uses `sudo -n` and continues with `HOMEBREW_NO_SUDO=1` if sudo is unavailable.
  - Requires a usable `git` and `curl` (present on macOS with Command Line Tools).
  - On failure, show the error and the manual install command.
- On **Intel**: the official installer does not support Intel Macs. Show a manual message with the Homebrew install command and the yt-dlp/ffmpeg install commands; do not attempt the install.

**Once Homebrew is present**, install the missing packages:
- `brew install yt-dlp` (if yt-dlp missing)
- `brew install ffmpeg` (if ffmpeg missing)
- Run them as one command if both are missing (`brew install yt-dlp ffmpeg`).
- yt-dlp and ffmpeg are prebuilt bottles — no compilation, no sudo required.

### Step 4 — Re-check and enable
- After the install subprocess exits, re-run the dependency check.
- If both are found → switch to normal mode (Download button enabled).
- If still missing → show the error and the manual install commands.

### Failure handling
- Any subprocess failure (non-zero exit, timeout, or missing git/curl) → show the error in the popover with the manual install commands:
  - `brew install yt-dlp ffmpeg`
  - Homebrew: `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"`
- The app never installs anything without the user clicking "Install dependencies".
- The install runs in the background; the popover shows live progress (last N lines of output) and a cancel button.

## Architecture

```
yt-dlp-gui/
├── Package.swift                  # Swift Package, executable target
├── Sources/
│   └── Penguin/
│       ├── App.swift              # @main, MenuBarExtra
│       ├── MenuBarContent.swift   # popover UI
│       ├── DownloadManager.swift  # queue + yt-dlp subprocess
│       ├── CookieExtractor.swift  # finds yt-dlp, runs helper, returns cookies.txt
│       ├── Settings.swift         # UserDefaults-backed settings
│       ├── RecentDownloads.swift  # persisted recent list
│       └── Resources/
│           └── extract_cookies.py # embedded helper (monkeypatch + cookies.txt writer)
├── build.sh                       # swift build + assemble .app bundle
├── Info.plist                     # bundle metadata
├── README.md
└── PLAN.md
```

## Key components

### 1. Menu bar UI (`MenuBarContent.swift`)

- `MenuBarExtra` with a download icon (e.g. `arrow.down.circle`).
- Popover containing:
  - URL text field (paste from clipboard; a "Paste" button)
  - Format picker: **Video** / **Audio**
  - Quality dropdown (video only): Best / 2160p / 1440p / 1080p / 720p / 480p / 360p
  - Audio format picker (audio only): mp3 (default) / m4a / opus — audio quality is always highest (`--audio-quality 0`), no quality dropdown
  - **Download** button (disabled when URL empty or yt-dlp/ffmpeg missing)
  - Progress bar + percentage + speed/ETA while downloading
  - Recent downloads list (last ~10) with "Reveal in Finder"
  - Settings gear → popover/sheet: output folder, cookies source, default quality/format
- Keyboard: ⌘↩ to download from the URL field.

### 2. Download manager (`DownloadManager.swift`)

- Serial queue (one active download at a time; queue the rest).
- Spawns `yt-dlp` as a subprocess (`Process`), stdout/stderr captured.
- Builds the command:
  - Video: `yt-dlp -f "bv*[height<=1080]+ba/b" --merge-output-format mp4 --cookies <file> -o "<output>/%(title)s.%(ext)s" <url>`
    - For "Best": no height cap (`-f "bv*+ba/b"`)
    - For 2160p/1440p/1080p/720p/480p/360p: `-f "bv*[height<=<N>]+ba/b"`
  - Audio: `yt-dlp -x --audio-format mp3 --audio-quality 0 --cookies <file> -o "<output>/%(title)s.%(ext)s" <url>`
- Parses stdout for `[download]  NN.N%` progress → updates UI.
- On completion: sends a macOS notification ("Download complete"), adds to recent downloads, reveals in Finder on click.
- On failure: notification with the error; keeps the queue going.
- Cancel button per active download.

### 3. Cookie extraction (`CookieExtractor.swift` + `extract_cookies.py`)

- Find yt-dlp (see Discovery above).
- Read the shebang line of the yt-dlp script → the Python interpreter.
- Run that Python with the embedded `extract_cookies.py`, passing the Yab profile path. The helper:
  - Monkeypatches `yt_dlp.cookies._get_chromium_based_browser_settings` to return `keyring_name='Yab'`.
  - Calls `extract_cookies_from_browser('chromium', profile_path)`.
  - Writes a Netscape `cookies.txt` to a temp file.
- Returns the cookies.txt path; the app passes `--cookies <file>` to yt-dlp.
- Cookie extraction happens per-download (fresh cookies), not cached — avoids stale auth.

### 4. Browser picker (cookies)

Settings gets a **"Cookies from"** dropdown with all yt-dlp-supported browsers:
- **Yab** (default) — custom extraction path (above)
- Chrome, Chromium, Brave, Edge, Opera, Vivaldi, Whale — yt-dlp's native `--cookies-from-browser <browser>` (handles the correct keychain item automatically)
- Safari — yt-dlp native (`--cookies-from-browser safari`)
- Firefox — yt-dlp native (`--cookies-from-browser firefox`)
- **Manual cookies.txt** — user-supplied path (skips extraction)

For Yab: custom extraction → `--cookies <file>`. For all other browsers: `--cookies-from-browser <browser>` directly. For manual: `--cookies <user-path>`.

### 5. Settings (`Settings.swift`)

- Output folder (default `~/Downloads`)
- Cookies source: Yab (default) / Chrome / Chromium / Brave / Edge / Safari / Firefox / Opera / Vivaldi / Whale / Manual path
- Default quality / audio format
- Persisted in `UserDefaults`.

### 6. Recent downloads (`RecentDownloads.swift`)

- JSON file in `~/Library/Application Support/Penguin/recent.json`.
- Stores: title, path, format, timestamp.
- "Reveal in Finder" via `NSWorkspace.shared.activateFileViewerSelecting`.

### 7. Build & packaging (`build.sh`)

- `swift build -c release`
- Assemble `Penguin.app` (binary + Info.plist + embedded Python helper).
- `codesign --force --deep --sign - Penguin.app` (ad-hoc, local use).
- Optional: `open Penguin.app` to launch.
- No Xcode project needed — builds from the command line.

## What is NOT in scope

- No login/sign-in flow (Yab handles that).
- No video editing / format conversion beyond yt-dlp's defaults.
- No auto-update of yt-dlp.
- No multi-space cookie selection (only one profile exists in practice; can add later).

## Risks / notes

- **yt-dlp / ffmpeg missing**: the startup flow (see above) checks for both on launch and offers to install them via Homebrew. If the install fails or the user skips, the app shows the manual install commands and disables downloads.
- **Keychain prompt**: `security find-generic-password` may prompt for the login keychain password on first run — that's expected and one-time.
- **Cookies per download**: extraction is fast (~1s); running it per download keeps auth fresh.
- **Swift Package + .app bundle**: slightly less polished than an Xcode project, but keeps the repo simple and buildable from the CLI.
- **Yab not installed**: the app must still work for other browsers; Yab is only the default cookie source, not a hard dependency.

## Build order

1. `Package.swift` + `App.swift` (menu bar icon, empty popover) — verify it launches.
2. `DependencyCheck.swift` — read-only check for yt-dlp/ffmpeg + setup popover (Install/Skip buttons).
3. `Installer.swift` — Homebrew install flow (official installer with `NONINTERACTIVE=1`, then `brew install yt-dlp ffmpeg`), streamed output, re-check on completion.
4. `CookieExtractor.swift` + `extract_cookies.py` — verify cookies.txt generation.
5. `DownloadManager.swift` — spawn yt-dlp, parse progress, notifications.
6. `MenuBarContent.swift` — full UI (URL field, format, quality dropdown, progress, recent list).
7. `Settings.swift` + `RecentDownloads.swift` — persistence.
8. `build.sh` + `Info.plist` + `README.md`.
