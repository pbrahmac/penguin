# Penguin

**A whimsical, native macOS menu-bar GUI for [yt-dlp](https://github.com/yt-dlp/yt-dlp).**

Penguin makes common media downloads easier to start and monitor without replacing yt-dlp or hiding the capabilities of the tool underneath.

> **Early development:** Penguin is a personal tool in early development and is not a stable release. Features and setup instructions may change. It targets Apple Silicon Macs running macOS 26 (Tahoe) or later. The source is public under AGPL-3.0-or-later (see [License](#license)).

## Why Penguin?

- Native SwiftUI menu-bar experience: click the icon, paste a link, download. The icon turns into a progress ring with a percentage while something downloads, and completion/failure notifications can reveal the file or retry a failed job.
- A preview of what you are about to download (title, thumbnail, duration, estimated size) before anything starts.
- Video and audio downloads. The default video preset is **Compatible, up to 1080p**: H.264 video and AAC audio in an MP4 that plays in QuickTime and on your other Apple devices.
- **Clip downloads:** for a single video or its audio, turn on **Clip** in the preview card and enter a start and end time (`90`, `1:30`, or `0:01:30`) to download only that range. The cut is frame-accurate, the range is shown in the queue and in history, and the preview clamps an end past the video’s duration.
- **Automation:** a script, Shortcut, or another app can hand Penguin a `penguin://download` link. Penguin opens the normal preview for you to confirm; it never starts downloading on its own — unless you turn on **Let penguin:// links download without review** in Settings and the link carries `auto=1`.
- A serial queue with progress and cancellation.
- Resumable downloads: partial files stay in Penguin's cache, so a retry or relaunch continues where it stopped. Only a finished, verified file is moved into your destination folder. A clipped download keeps its range across retries but restarts that range, because the bundled ffmpeg downloader cannot resume its partial output.
- Recent-download history that removes entries whose file you deleted from disk.
- Optional browser-cookie support for sites where you are authorized to access the content.
- Includes compatible, signed yt-dlp, ffmpeg/ffprobe, and a JavaScript runtime that yt-dlp needs for some sites; no separate installation is required.

Penguin is a graphical front end, not a media host or a way to bypass DRM, paywalls, or access controls.

## Requirements

- macOS 26 (Tahoe) or later.
- Apple Silicon Mac (`arm64`).

Penguin bundles compatible, version-pinned builds of [yt-dlp](https://github.com/yt-dlp/yt-dlp), [FFmpeg](https://ffmpeg.org/) (including `ffprobe`), and the JavaScript runtime yt-dlp uses for some sites. You do not need to install Homebrew, Python, yt-dlp, or FFmpeg separately.

In Settings, you can optionally override the bundled tools by selecting your own `yt-dlp`, `ffmpeg`/`ffprobe`, and JavaScript-runtime executable paths. Choose **Automatic** to return to Penguin's bundled versions. Existing Homebrew or other user-managed installations can be used by selecting their paths manually, or through automatic discovery when the bundled tools are unavailable.

## Installing a release

Download `Penguin-<version>.dmg` from the [latest release](https://github.com/pbrahmac/penguin/releases/latest), open it, and drag **Penguin** into the **Applications** folder shown in the window.

Penguin is not notarized. On first launch macOS may say the developer cannot be verified:

1. Right-click **Penguin.app** in Applications and choose **Open**.
2. Choose **Open** again in the dialog.
3. If macOS still blocks it, run:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Penguin.app
   ```

## Keeping up to date

Sites change often, and yt-dlp is updated frequently to keep up, so Penguin ships releases with a newer bundled yt-dlp.

**Settings › General › Check Now** compares Penguin's version with the newest release on [GitHub](https://github.com/pbrahmac/penguin/releases). When a newer release exists, Penguin says so and links to its DMG. Automatic checks run at launch and once a day while Penguin is open (unless you turn them off).

An available update is hard to miss: the menu-bar icon changes, the popover shows a **Download** banner, and Settings shows the new version. If notifications are allowed, Penguin can also post one alert per new version; that is a separate toggle in Settings. If a download fails because a site has changed, Penguin also offers to check for an update.

A Sparkle-enabled build can install updates itself. Releases publish a signed appcast, and **Settings › General** offers **Check Now** plus an optional **Install updates automatically** switch (off by default). An update never interrupts a download: installation waits until the queue is idle and then happens on quit. Because Penguin is ad-hoc signed, macOS may ask again for permissions (Full Disk Access, Keychain) after an update; a Developer ID signature is the long-term fix.

The first release with the appcast must be installed by hand once; later releases can update themselves.

## Using Penguin

1. Click the Penguin icon in the menu bar.
2. Paste a link into the field (if a link is already on your clipboard, Penguin offers it as a one-click suggestion, which can be turned off in Settings), or send one from a script with a [`penguin://` link](#sending-links-from-scripts-and-shortcuts).
3. Check the preview, choose video or audio and a quality, optionally set a **Clip** range, and download.

Drag-and-drop, a global hotkey, and Share extensions are not supported.

## Sending links from scripts and Shortcuts

`penguin://download` lets a shell script, AppleScript, or Shortcut hand Penguin a link. The value of `url` must be a percent-encoded absolute `http` or `https` address, and one link is handled per invocation:

```bash
open "penguin://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Daqz-KE-bpKQ"

# Audio only, as MP3
open "penguin://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Daqz-KE-bpKQ&mode=audio&audioFormat=mp3"

# Compatible MP4 capped at 720p, only 12:30–18:00
open "penguin://download?url=https%3A%2F%2Fexample.com%2Ftalk&mode=video&preset=compatible&maxHeight=720&start=12:30&end=18:00"

# Skip the review window and start downloading at once (see auto below)
open "penguin://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Daqz-KE-bpKQ&mode=audio&audioFormat=mp3&auto=1"

# Save into a specific folder instead of the one in Settings (see destination below)
open "penguin://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Daqz-KE-bpKQ&mode=video&destination=%7E%2FMovies%2FAnimals"
```

In AppleScript: `open location "penguin://download?url=…"`. In Shortcuts, use **Open URLs**.

| Parameter | Values | Default |
|---|---|---|
| `url` | Percent-encoded absolute `http`/`https` URL (required) | — |
| `mode` | `video`, `audio` | Your saved mode |
| `preset` | `compatible`, `best` | Your saved preset |
| `maxHeight` | `360`, `480`, `720`, `1080`, `1440`, `2160` | Your saved cap |
| `audioFormat` | `m4a`, `mp3`, `opus`, `flac`, `original` | Your saved format |
| `start`, `end` | `ss`, `mm:ss`, or `hh:mm:ss` (optional milliseconds) | Whole item |
| `auto` | `1`, `true`, `yes`, or a bare `auto` to skip the preview; `0`, `false`, `no` to not | Ask first (review window) |
| `destination` | Percent-encoded absolute path, or `~/…` | The folder in Settings |

- Penguin **enqueues the link and opens a review window with the normal preview**; it does not start downloading. Any app on your Mac can open the scheme, so confirming the preview is the consent step.
- `auto=1` skips that review window and starts downloading after the link checks out — **only if** you have turned on **Let penguin:// links download without review** in Settings. The setting is off by default, and with it off `auto` is ignored and the review window opens as usual. Even with it on, `auto` skips only the preview: a playlist/collection, a duplicate of something already downloaded, and a low-disk-space warning still pause for your confirmation. Leave the setting off unless your own scripts need unattended downloads, since any app on your Mac can open the scheme.
- `destination=` saves into that folder instead of the Settings folder. The preview card shows the exact folder before you confirm, and the folder is created if it does not exist yet. Relative paths are rejected; use an absolute path or `~/…`. The choice sticks to the job (collection items and retries save there too) and is part of what makes a link “the same” for duplicate purposes. Combined with `auto=1`, a link-named folder is used unattended only when the Settings opt-in above is on; otherwise the preview shows it for confirmation as usual.
- Unknown parameters are ignored so newer links keep working. A known parameter with an invalid value is rejected with a message instead of silently falling back to a different quality.
- Only `http` and `https` targets are accepted. Without `destination=`, downloads go to the folder in Settings.
- Repeating the same link while its job is still in Penguin does not add it twice. Once that job finishes, the same link is a new download. A burst of links is rate-limited so a stuck script cannot flood the queue.
- If Penguin is already running, the link goes to the running copy and is queued exactly once.

## Cookies and browser sessions

Cookie support is optional. **The default mode is None**, so public downloads do not require a browser, Yab, or a cookie file.

Planned cookie options:

1. **None** — download without browser cookies.
2. **Manual cookie file** — select a Netscape-format cookies file. Penguin works from a temporary copy and never modifies your file.
3. **Browser extraction** — use yt-dlp's supported browser-cookie extraction. Safari is the default browser choice; it requires Full Disk Access for Penguin in System Settings › Privacy & Security. Other browsers may ask for your login password.
4. **Yab** — optional integration for users of the [Yab](https://github.com/yetanotherbrowser/yab) browser.

**About Yab.** Settings › Cookies › Yab has a **Check Access** button that confirms the Keychain permission and decryption before a download; macOS should be asked once per launch, and “Always Allow” is remembered for the same signed build. Yab can render pages with WebKit or Chromium. Penguin's Yab integration reads cookies from Yab's **Chromium** tabs only. If you signed in to a site in a WebKit tab, Penguin will not see that session; open the site in a Chromium tab and sign in there. Cookies from a brand-new sign-in may not be saved to disk by the browser right away, and session-only cookies may never be saved. Private spaces are not supported.

Cookie support does not guarantee that a website will accept a session. Cookies can expire or be revoked, and a successful extraction is not proof that the target site will authorize a download. Only use cookies for content you are entitled to access. Penguin does not bypass DRM or other access controls.

## Current status

Penguin is in early development. The single status board is
[PROGRESS.md](PROGRESS.md): phase checklist, verification snapshot, and known
gaps. Notarization and clean-Mac Gatekeeper validation remain externally limited
(no certificate on the development machine; see
[_shared/signing.md](_shared/signing.md)).

A checked item there indicates project planning or implementation status only;
it does not imply a public release is available.

Planned work is prioritized in [`ROADMAP.md`](ROADMAP.md).

## Building from source

The project uses Swift Package Manager and includes a `build.sh` script to assemble the macOS app bundle.

The build requires Xcode with the macOS 26 SDK and Swift 6. From the repository root:

```bash
./_tools/fetch-tools.sh     # download the pinned tools into Tools/
./build.sh                   # assemble dist/Penguin.app
open dist/Penguin.app

./_tools/make-dmg.sh        # optional: drag-to-Applications disk image
```

The disk image needs `dmgbuild` (`python3 -m pip install --user dmgbuild`).
The full release procedure is in [`_shared/releasing.md`](_shared/releasing.md).

The tools are pinned in `Tools/manifest.json`. `_tools/fetch-tools.sh`
checks each download against its recorded SHA-256; `_tools/verify-tools.sh`
then confirms the installed helpers are executable arm64 binaries. The app
bundle contains yt-dlp, FFmpeg/ffprobe, Deno, and Sparkle; nothing else needs to
be installed.

Run the test suite with:

```bash
swift test
```

The normal suite uses a fake yt-dlp and never touches the network. To exercise
the real bundled tools against a small Creative Commons item:

```bash
PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary
```

A development build is ad-hoc signed and is not equivalent to a
Developer ID-signed, notarized release. The release pipeline and its current
limitation are documented in [`_shared/signing.md`](_shared/signing.md).

See [`PROGRESS.md`](PROGRESS.md) for the phase-by-phase state and
[`AGENTS.md`](AGENTS.md) for how the repository is organized for agents.

## Download behavior and limitations

- The input flow is designed around one link at a time.
- Playlist and channel/collection links are detected using yt-dlp metadata, not URL pattern guessing. Penguin asks for confirmation and requires a finite limit when the collection size is unknown or potentially unbounded. A link that points at a video inside a playlist downloads just that video unless you choose to expand it.
- Live streams and upcoming premieres cannot be downloaded. A stream that has finished and become a normal video can be.
- The default Compatible preset is capped at 1080p, because H.264 often tops out there. Choosing "Best available" may produce WebM/MKV files with VP9/AV1 video that QuickTime cannot play. Penguin reports the actual file type and codecs that were downloaded.
- MP4 is a merge preference, not a guarantee that every source can be losslessly converted to MP4.
- Downloads run serially. You can queue another link while one is active; closing the menu-bar popover does not cancel the active download.
- Partial files are kept in Penguin's own temp directory so a retry can resume where it stopped. Finished files are moved into the destination folder only after they are verified, so the destination never sees a half-finished file.
- Unfinished partial files are removed after 7 days without activity. You can clear them sooner in **Settings › Downloads › Clear…**.
- If the app quits, the running download is stopped and kept as interrupted; **Retry** resumes it. A transient network failure also gets one automatic retry after a short delay.
- Subtitles and SponsorBlock are not supported.

## Privacy and security

- Cookie support is opt-in.
- Extracted cookies are treated as secrets, are not written to history or logs, and temporary cookie files are removed after the job ends. Penguin only exports cookies for the site you are downloading from.
- Diagnostics redact secrets and avoid recording cookie contents or authentication headers.
- Penguin invokes yt-dlp and helper tools using explicit executable paths and argument arrays rather than shell-interpolated commands, and ignores any personal yt-dlp configuration files so behavior is consistent.
- Bundled executables remain inside the signed app bundle; custom paths are explicit user overrides.
- Penguin is not sandboxed, because it needs to launch tools and read other apps' data for cookie support. It is not intended for the Mac App Store.

## Contributing

Penguin is currently a personal project, but its source is public. Issues and pull requests are welcome, and the implementation plan in [`_shared/spec.md`](_shared/spec.md) describes the intended scope and architecture.

## License

Penguin is licensed under the **GNU Affero General Public License, version 3 or later (AGPL-3.0-or-later)**. See `LICENSE` and `THIRD_PARTY_NOTICES.txt` for bundled third-party software (yt-dlp, FFmpeg, Sparkle, and the JavaScript runtime, each under its own license).
