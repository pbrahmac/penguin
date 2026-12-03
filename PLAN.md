# Penguin — Implementation Plan

This document is a self-contained plan for implementing Penguin, a macOS menu bar app that wraps yt-dlp. A new agent should be able to implement it from this document alone, without any prior context.

## Overview

Penguin is a native SwiftUI app (`MenuBarExtra`) that lives in the macOS menu bar and downloads videos and audio via yt-dlp. It is not an Xcode project — it is a Swift Package with a `build.sh` script that assembles a `.app` bundle. This keeps the repo simple and buildable from the command line.

The app is called **Penguin**. The repo is `https://github.com/pbrahmac/penguin.git`.

**Portability requirement:** the app must work for anyone on macOS, not just the machine it was developed on. No machine-specific paths, usernames, or UUIDs may be hardcoded. Everything machine-specific (yt-dlp location, Yab profile, ffmpeg) must be discovered at runtime, with a clear error and install instructions when something is missing.

**Distribution:** Penguin ships two ways — see [Distribution & release](#distribution--release). By default most users install the **prebuilt release** posted to GitHub (primary path); advanced users can optionally build it from source. The prebuilt path is signing + notarization, which ad-hoc local development is *not*.

### Target platforms

- **macOS 26 (Tahoe) and later (Golden Gate)**, Apple Silicon (arm64) only. Intel Macs are out of scope — the installer and the build assume Homebrew at `/opt/homebrew/bin`, never `/usr/local/bin`.
- Nothing older than macOS 26 is supported; do not target `macOS 13+`.

## Environment assumptions (generic)

- macOS 26 (Tahoe)/arm64 (see Target platforms above)
- Xcode / Swift toolchain (for building from source; not required at runtime)
- yt-dlp installed (e.g. `brew install yt-dlp`) — required at runtime
- ffmpeg installed (e.g. `brew install ffmpeg`) — required for audio extraction and video merging. yt-dlp needs it to merge two-part downloads and every non-single-file video.
- Yab browser (Chromium-based) — optional; used for cookie extraction by default. Other browsers are also supported.
- A GUI menu-bar app runs with a **minimal PATH** (`/usr/bin:/bin:/usr/sbin:/sbin`). Do not rely on Homebrew's `/opt/homebrew/bin` being on that PATH — the app and its subprocesses must wire it up explicitly (see Discovery → subprocess PATH).

## Discovery at runtime (no hardcoded paths)

### yt-dlp
1. Search `PATH` for `yt-dlp` (via `Process` lookup or `which`).
2. Fall back to common install locations: `/opt/homebrew/bin/yt-dlp` (Apple Silicon Homebrew). The Intel-style `/usr/local/bin/yt-dlp` fallback is out of scope.
3. If not found, show a clear error in the popover with the install command (`brew install yt-dlp`) and disable the Download button.

### ffmpeg
- Check `PATH` for `ffmpeg`. If missing, show a clear error with the install command (`brew install ffmpeg`) and disable downloads entirely (both audio and video). yt-dlp needs ffmpeg to merge two-part downloads, and every video download except a source that is already a single file goes through this merge.

### Spawning yt-dlp and finding its dependencies (subprocess PATH)
- **This is the one thing that must not be missed.** The app launches yt-dlp as a subprocess. A menu-bar GUI app launched from Finder/DMG gets a **minimal PATH** (`/usr/bin:/bin:/usr/sbin:/sbin`), so Homebrew's `/opt/homebrew/bin/yt-dlp` and `/opt/homebrew/bin/ffmpeg` are **not** on yt-dlp's subprocess PATH. yt-dlp then spawns `ffmpeg` (to merge video+audio) in its *own* subprocess, which inherits this broken PATH — so **every** video/audio download silently fails even after the startup check passes.
- **Fix, always:** when spawning the `Process`, locate yt-dlp and ffmpeg at runtime (as above) and:
  - Set `executable` to the **absolute** path of yt-dlp.
  - Extend the subprocess environment `PATH` to include the directories of both yt-dlp and ffmpeg, plus `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin` (e.g. prepend `/opt/homebrew/bin`).
  - Robustly, also pass `--ffmpeg-location <abs path to ffmpeg>` (and `--exec <abs yt-dlp>`) so yt-dlp's own path lookup is authoritative regardless of the inherited PATH.
- Apply the same PATH handling to the Python helper's interpreter (invoke it by absolute path from its shebang).

### Yab cookie profile
- Yab stores cookies in a Chromium SQLite DB at `~/Library/Application Support/Yab/Chromium/space-<id>/Cookies`.
- **Do not hardcode the space UUID, and do not rely on "the first one found."** Listing order is not deterministic, and a user with multiple spaces/sign-in profiles can have several `space-*` directories. Prefer the **most recently modified** `space-*/Cookies` DB. Better: enumerate `~/Library/Application Support/Yab/spaces.json` to learn each space's **name**, and persist a per-space selection in Settings (see Cookie extraction) so a user with several spaces can pick the right one.
- The profile directory is a **live, mutable target** owned by a running Chromium process: the `space-<id>` directory can be recreated or renamed at any time and may be momentarily invisible during enumeration. So **verify the `Cookies` file actually exists at use time**, and if extraction fails (file missing/locked, or the space has no session for the target site), surface a clear, user-visible error like *"Couldn't read cookies from Yab — make sure you're signed into the site in Yab, then try again"* in the popover and stop the download. Do not surface a raw exception.
- Yab's keychain item is `Yab Safe Storage` (service name) — the standard for Yab and not machine-specific.

### Cookies: None
- Add a **None** cookies option. Cookies are only needed for sites with auth/age/member restrictions; public videos work with **no cookies at all**. A user without a browser (or downloading a public video) should be able to proceed with no cookie source. When **None** is selected, pass no cookie flags to yt-dlp.

### Python interpreter for cookie extraction
- Read the shebang line of the yt-dlp script (e.g. `#!/opt/homebrew/Cellar/yt-dlp/.../bin/python`) to find the Python interpreter yt-dlp was installed with; verify it can `import yt_dlp` (Homebrew's yt-dlp bundles its own Python, so it will). Fall back in order if needed: the shebang interpreter → a `python3 -c "import yt_dlp"` probe.
- If yt-dlp is a **static single-file binary** (e.g. the GitHub Releases build) rather than a Python script, there is no shebang to follow: it carries no interpreter and needs a separate Python+yt-dlp environment for the Yab custom extraction. In that case, skip the custom Yab extraction (fall back to the native `--cookies-from-browser` browsers and Manual/None), or prompt the user to install the Python version of yt-dlp to unlock Yab cookies.

## Startup dependency check & install flow

On launch, the app runs a dependency check **before** showing the normal popover. The check is non-destructive and read-only; installation only happens after the user clicks a button.

### Step 1 — Check dependencies (read-only)
- Find yt-dlp (PATH → `/opt/homebrew/bin/yt-dlp`).
- Find ffmpeg (PATH → `/opt/homebrew/bin/ffmpeg`).
- If both are found → normal mode (Download button enabled).

### Step 2 — If anything is missing, show a setup popover
- The popover shows which dependencies are missing (e.g. "yt-dlp: not found", "ffmpeg: not found").
- A prominent **"Install dependencies"** button.
- A **"Skip for now"** button (user can install manually later; Download stays disabled).

### Step 3 — Install (user-initiated, streamed)
The app runs the install as a subprocess and streams output into the popover.

**If Homebrew is missing** (`brew` not on PATH, or `/opt/homebrew/bin/brew`):
- On **Apple Silicon**: run the official installer with `NONINTERACTIVE=1` (skips the interactive "Press RETURN" prompt):
  `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"`
  - This may need `sudo` for `/etc/paths.d` and chown; in non-interactive mode it uses `sudo -n` and continues with `HOMEBREW_NO_SUDO=1` if sudo is unavailable.
  - Requires a usable `git` and `curl` (present on macOS with Command Line Tools).
  - **A menu-bar GUI app typically has no TTY and no cached admin credential, so `sudo` may fail with "a terminal is required to run the sudo command." If the install fails this way, fall back to showing the manual Homebrew install command and asking the user to run it themselves in Terminal.**
  - On failure, show the error and the manual install command.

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
├── dist.sh                        # release: sign + notarize + DMG
├── Info.plist                     # bundle metadata (LSUIElement=true, min macOS 26)
├── README.md
└── PLAN.md
```

## Key components

### 1. Menu bar UI (`MenuBarContent.swift`)

- `MenuBarExtra` with a download icon (e.g. `arrow.down.circle`).
- Popover containing:
  - URL text field (paste from clipboard; a "Paste" button). On paste, **extract just the URL(s)** (strip surrounding prose and whitespace).
  - Format picker: **Video** / **Audio**
  - Quality dropdown (video only): Best / 2160p / 1440p / **1080p (default)** / 720p / 480p / 360p
  - Audio format picker (audio only): mp3 (default) / m4a / opus — audio quality is always highest (`--audio-quality 0`), no quality dropdown
  - **Download** button — disabled when the URL is empty, when yt-dlp/ffmpeg is missing, when a download is already running, or when the chosen cookie source can't be resolved.
  - Progress bar + percentage + speed/ETA while downloading. The UI models the three download phases (downloading → **processing** [ffmpeg, no percentage] → complete); "Download complete" only appears after the merge/postprocessor finishes, and the download button + icon flip to show the state of the **queue** even when the popover is closed (e.g. a spinner/badge).
  - **Playlist/channel guard:** if the pasted URL matches a YouTube playlist or channel, show a confirmation ("This matches N videos… Continue, with a limit of X?") before downloading, rather than silently queueing everything.
  - **Cookie failure surfaced in the popover:** if the selected cookie source can't be read (missing profile, or that space isn't signed into the site), show the reason in the popover and keep Download disabled — do not only notify.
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

- Find yt-dlp (see Discovery → subprocess PATH).
- Read the shebang line of the yt-dlp script → the Python interpreter; verify it can `import yt_dlp` (Homebrew's yt-dlp bundles its own Python, so it will).
- Run that Python with the embedded `extract_cookies.py`, passing the Yab profile path. The helper:
  - **macOS is special:** `yt_dlp.cookies.get_cookie_decryptor` ignores a `keyring` override on `darwin` and only forwards `browser_keyring_name`, so the native `keyring=` shortcut does **not** work here. The helper must wrap `_get_chromium_based_browser_settings` to preserve the Chromium config but **set `cfg['keyring_name'] = 'Yab'`**, then call `extract_cookies_from_browser('chromium', <absolute profile path>)`.
  - Writes the resulting Netscape `cookies.txt` to a temp file with **0600** permissions and returns that path; the app passes `--cookies <file>` to yt-dlp.
- Because the profile directory is a live/mutable target (see Discovery → Yab cookie profile), the helper must handle a missing/locked `Cookies` DB gracefully — surface a clear "couldn't read cookies from Yab" error rather than crashing.
- Cookie extraction happens per-download (fresh cookies), not cached — avoids stale auth. (~1s.)

### 4. Browser picker (cookies)

Settings gets a **"Cookies from"** dropdown with all yt-dlp-supported browsers:
- **Yab** (default) — custom extraction path (above)
- Chrome, Chromium, Brave, Edge, Opera, Vivaldi, Whale — yt-dlp's native `--cookies-from-browser <browser>` (handles the correct keychain item automatically)
- Safari — yt-dlp native (`--cookies-from-browser safari`)
- Firefox — yt-dlp native (`--cookies-from-browser firefox`)
- **None** — no cookies at all (public videos / users without a browser)
- **Manual cookies.txt** — user-supplied path (skips extraction)

For Yab: custom extraction → `--cookies <file>`. For all other browsers: `--cookies-from-browser <browser>` directly. For manual: `--cookies <user-path>`. For None: no cookie flag.

### 5. Settings (`Settings.swift`)

- Output folder (default `~/Downloads`; also offer a **Documents** alias so users who don't want the Downloads TCC prompt can pick elsewhere).
- Cookies source: Yab (default) / Chrome / Chromium / Brave / Edge / Opera / Vivaldi / Whale / Safari / Firefox / **None** / Manual path
- Default video quality (last-used, else `1080p`) / default audio format (mp3)
- Persisted in `UserDefaults`.
- **Notification permission** is requested once at first launch (see Download manager).

### 6. Recent downloads (`RecentDownloads.swift`)

- JSON file in `~/Library/Application Support/Penguin/recent.json`.
- Stores: title, path, format, timestamp.
- On load, **drop entries whose file no longer exists** instead of showing broken links.
- "Reveal in Finder" via `NSWorkspace.shared.activateFileViewerSelecting`.

### 7. Build & packaging — from source (`build.sh`)

- `swift build -c release` (arm64 / Apple Silicon).
- Assemble `Penguin.app` (binary + `Info.plist` + embedded `Resources/extract_cookies.py`).
- Ad-hoc sign for local use: `codesign --force --deep --sign - Penguin.app`.
- Optional: `open Penguin.app` to launch.
- No Xcode project needed — builds from the command line.

> Ad-hoc signing is fine for local/dev builds, **not** for a release you ship (see [Distribution & release](#distribution--release)). For a release you need a Developer ID signature + notarization so first launch isn't blocked by Gatekeeper.

## Distribution & release

The primary path is a **prebuilt release** posted to GitHub (`github.com/pbrahmac/penguin`); building from source is optional.

### Prebuilt release (primary)
- `build.sh` produces `Penguin.app`; `dist.sh` then:
  1. **Sign with an Apple Developer ID** (`codesign --force --deep --sign "Penguin" Penguin.app`) and **notarize** (`xcrun notarytool submit …`) so macOS doesn't block first launch with "the developer cannot be verified." Ad-hoc signing is **not** acceptable here.
  2. Pack as a **dmg** (or `.zip`) and post it as a dated GitHub Release asset; keep a "latest release" note pinned.
- **Update flow:** the release page has a dated `.app.dmg` (with README instructions); Penguin can check for updates at launch and/or via a menu item ("Check for updates").
- **First-run friction (macOS 26):** a non-sandboxed Penguin writing to `~/Downloads` may prompt to allow access to files in Downloads; document this as expected. If notarization fails on a user's machine, the release README includes the one-time `xattr -d com.apple.quarantine Penguin.app` workaround.

### Build from source (optional)
- `build.sh`: `swift build -c release` + assemble `Penguin.app` (binary + `Info.plist` + `Resources/extract_cookies.py`).
- `Info.plist`: `LSMinimumSystemVersion` = macOS 26, `LSUIElement = true` (hides the Dock icon, matching the README).
- Ad-hoc sign for local use; document the quarantine workaround.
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
- **GUI-app subprocess PATH (high risk)**: a menu-bar app is launched from Finder/DMG with the minimal PATH `/usr/bin:/bin:/usr/sbin:/sbin`, so Homebrew's `/opt/homebrew/bin/yt-dlp` and `/opt/homebrew/bin/ffmpeg` are **not** on the subprocess PATH. yt-dlp then spawns ffmpeg itself in its own subprocess, which inherits the broken PATH — so every merge/convert fails silently even after the startup check passes. Fix: spawn yt-dlp by absolute path with an extended environment PATH (and `--ffmpeg-location`).
- **First-download TCC prompt (macOS 26)**: on macOS 26, a non-sandboxed app writing to `~/Downloads` may prompt to allow access to files in Downloads. Expect it and document it; the Settings "Documents" alias avoids it.
- **GUI-app `sudo`**: installing Homebrew from the app needs `sudo`, but a GUI app usually has no TTY and no cached admin credential, so `sudo` may fail with "a terminal is required to run the sudo command." The install flow must fall back to showing the manual command.
- **Notification permission**: request `UNUserNotificationCenter` authorization once at first launch, not lazily on the first completion (otherwise the first download errors on a denied prompt).
- **Keychain consent lost on rebuild**: an ad-hoc-signed app (`codesign -`) has no stable identity, so macOS re-prompts for the Yab keychain password on every rebuild. For a release, sign with a **stable self-signed / Developer ID certificate** so the one-time consent persists.
- **Cookies ≠ sign-in**: extracted cookies may not contain a session for the target site (e.g. the chosen Yab space isn't signed into YouTube), so the download fails with a cryptic 403. Surface "not signed into this site in your browser" as a first-class error and show cookie failures in the popover (which is often closed).
- **Yab profile is transient**: the `space-<id>` Chromium directory is owned by a running Chromium process and can be recreated/renamed at any time; verify the `Cookies` file exists at use time and fail gracefully if not.
- **Static-binary yt-dlp**: a yt-dlp built as a single binary (no shebang) has no Python interpreter to follow, so the custom Yab extraction can't run — fall back to native `--cookies-from-browser` browsers / Manual / None, or ask the user to install the Python version of yt-dlp to unlock Yab.
- **Extractor breakage over time**: YouTube sites break frequently and nothing auto-updates yt-dlp; show the yt-dlp version and nudge users to `brew upgrade yt-dlp` rather than silently shipping a broken extractor.

## Build order

1. `Package.swift` + `App.swift` (menu bar icon, empty popover) — verify it launches.
2. `DependencyCheck.swift` — read-only check for yt-dlp/ffmpeg + setup popover (Install/Skip buttons).
3. `Installer.swift` — Homebrew install flow (official installer with `NONINTERACTIVE=1`, then `brew install yt-dlp ffmpeg`), streamed output, re-check on completion.
4. `CookieExtractor.swift` + `extract_cookies.py` — verify cookies.txt generation.
5. `DownloadManager.swift` — spawn yt-dlp, parse progress, notifications.
6. `MenuBarContent.swift` — full UI (URL field, format, quality dropdown, progress, recent list).
7. `Settings.swift` + `RecentDownloads.swift` — persistence.
8. `build.sh` + `Info.plist` (LSUIElement=true, min macOS 26) + `dist.sh`.

## Testing & acceptance

Verify each component against a real macOS 26/arm64 device:

- **Build:** `swift build -c release` produces a launchable `Penguin.app`.
- **Fresh machine (nothing installed):** first launch shows the setup popover; "Install dependencies" runs the non-interactive Homebrew install + `brew install yt-dlp ffmpeg`; re-check enables Download. Test with Yab present *and* absent.
- **Public download (no cookies):** a public video downloads fully → "Download complete" notification, recent list, Finder reveal. Confirms the **None** cookies path.
- **Authed download (cookies):** a site requiring cookies downloads **only** when signed in in the chosen Yab space → confirms the `keyring_name='Yab'` → "Yab Safe Storage" path and per-space selection.
- **Merge/ffmpeg:** a two-part video downloads, merges, and produces one playable `.mp4` → confirms the merge phase, the fixture subprocess PATH, and completion detection.
- **Settings:** change output folder + cookies source + default quality; confirm persistence across relaunch.
- **Resilience:** cancel mid-download deletes the `.part` file; missing output folder / missing browser surface clear errors in the popover.
- **Release:** the signed + notarized app opens on first launch **without** the Gatekeeper "cannot be opened" dialog.
