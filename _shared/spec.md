# Penguin — Implementation Plan

> **Status:** Planning / early development (plan revision 3)
> **Platform:** macOS 26 (Tahoe) and later
> **Architecture:** Apple Silicon (`arm64`)
> **UI:** SwiftUI menu-bar app, designed for macOS 26 and Liquid Glass
> **Core engine:** `yt-dlp`
> **Supporting tools:** `ffmpeg` / `ffprobe`, a JavaScript runtime for yt-dlp (see §3.1)

> **How to read this revision.** Product decisions D1–D11 have been confirmed and are recorded in §14; this revision applies them throughout. Items marked **[VERIFY]** are factual claims about third-party tools (yt-dlp flags, Chromium internals, Yab internals) that must be confirmed against the exact pinned versions in Phase 0 and then locked down by a test. Do not treat a **[VERIFY]** item as established.

## 1. Product goals

Penguin is a native macOS menu-bar interface for `yt-dlp`. It should make common downloads approachable without hiding the power or limitations of the underlying tool.

The initial product should provide:

- A compact menu-bar interface for submitting URLs (paste, a clipboard suggestion, or a `penguin://` link) and monitoring work (§4.1).
- A preview of what is about to be downloaded (title, thumbnail, duration, estimated size) before the download starts.
- Video and audio download modes with understandable quality choices, including a default 1080p preset that produces files that play natively on a Mac.
- Optional browser-cookie support for sites where the user is entitled to access content.
- A reliable serial download queue, including progress, cancellation, and recovery from individual failures. Each download is atomic: it either completes and appears in the destination folder, or leaves nothing behind (§4.7, §6.4).
- A concise recent-download history.
- Self-contained operation: bundled, pinned tools; no Homebrew, Python, or manual setup.
- A way to stay current with yt-dlp, because site extractors break continuously (§9.1).
- A native macOS experience that respects system appearance and uses Liquid Glass where it improves hierarchy and interaction.

### Non-goals for the first release

- A general-purpose media library or media player.
- A browser, account manager, or service-specific authentication system.
- Downloading protected content by bypassing DRM, paywalls, or access controls.
- Installing or managing Homebrew on the user's behalf.
- Multi-space Yab management, advanced queue scheduling, queue reordering by drag, an explicit pause button (interrupted downloads can resume), or extensive playlist/channel management.
- Recording live streams. Live and not-yet-started streams are rejected with a clear message; a finished stream that has become a normal video is downloadable (§4.6).
- Mac App Store distribution (the app is intentionally not sandboxed; §2.3).
- Intel support.
- Subtitles, SponsorBlock, and per-site tuning UI. Embedded metadata and thumbnails are in scope for audio only (§4.5).
- Extra entry points: drag-and-drop, a global hotkey, a Share extension, or dropping links on the menu-bar icon. Paste, the clipboard suggestion, and `penguin://` links are the only input paths.

## 2. Platform and design decisions

### 2.1 Deployment target

Set the deployment target to **macOS 26.0** and build with the macOS 26 SDK (Xcode 26 or later).

This is intentional, not an accidental minimum. Penguin's design direction includes Liquid Glass, introduced with macOS 26. SwiftUI is an appropriate framework for adopting the new system design. Do not lower the deployment target or add compatibility branches for older releases.

Use system controls and materials by default. Apply Liquid Glass to appropriate control surfaces, navigation, and actions; do not place glass behind every content region. A `MenuBarExtra` window is already a system-material surface, so do not stack a second glass layer behind the whole popover. Keep download information, progress, and text legible and visually calm. Prefer standard SwiftUI components and system behavior over hand-built imitations of system controls.

### 2.2 Architecture

- Native SwiftUI app. Menu-bar host is `MenuBarExtra` (`.window` style) unless the Phase 0 spike (§11) shows it cannot meet the requirements in §7.1, in which case fall back to an `NSStatusItem` + `NSPanel`/`NSPopover` host with the same SwiftUI content. Because paste is the only input path, nothing else requires `NSStatusItem`.
- Apple Silicon only (`arm64`) for the initial release.
- Swift Package Manager project.
- `build.sh` assembles the `.app` bundle from the Swift package build output and resources.
- Keep the download engine isolated behind a small service layer so UI state does not depend on yt-dlp output details.
- Use a dedicated process-runner abstraction for subprocess launch, process-group management, output parsing, cancellation, and test doubles (§6.1).
- Store user preferences, the persisted queue, and recent-download metadata in an app-specific Application Support location (§2.5). Do not store cookies or authentication secrets in history or logs.

Suggested source layout (adjust names to the actual package as implementation evolves):

```text
Penguin/
├── Package.swift
├── Sources/
│   ├── Penguin/                     # App target (UI + wiring)
│   │   ├── App/
│   │   ├── UI/
│   │   └── Resources/
│   └── PenguinCore/                 # No UI imports; fully unit-testable
│       ├── Models/                  # Job, ItemJob, Settings, HistoryEntry
│       ├── Engine/
│       │   ├── ArgumentBuilder.swift     # Pure: settings + job -> [String]
│       │   ├── FormatSelector.swift      # Pure: preset -> selector/sort args
│       │   ├── ProgressParser.swift      # Pure: nonce-prefixed records
│       │   ├── ErrorClassifier.swift     # Pure: stderr/exit -> DownloadError
│       │   ├── ProbeService.swift
│       │   └── ProcessRunner.swift       # posix_spawn, process groups, escalation
│       ├── Services/
│       │   ├── DependencyManager.swift
│       │   ├── DownloadManager.swift     # actor; owns queue + state
│       │   ├── CookieManager.swift
│       │   ├── Cookies/
│       │   │   ├── NetscapeCookieWriter.swift
│       │   │   ├── ChromiumCookieReader.swift
│       │   │   └── YabCookieSource.swift
│       │   ├── DiskSpaceChecker.swift
│       │   ├── NetworkConfig.swift       # proxy discovery
│       │   ├── SleepAssertion.swift
│       │   ├── Persistence/              # Store, migrations, atomic writes
│       │   └── Logging.swift             # os.Logger + redaction
│       └── Support/
├── Tools/                           # Pinned third-party binaries + manifest (build input)
│   ├── manifest.json                # versions, URLs, SHA-256, licenses, build config
│   └── ...
├── Tests/
│   ├── PenguinCoreTests/
│   ├── Fixtures/                    # recorded stderr corpus, probe JSON, cookie DBs
│   └── FakeYtDlp/                   # scriptable fake executable
├── build.sh
├── AGENTS.md                       # L0 routing for agents
├── CONTEXT.md                      # L1 flow and checks
├── _shared/                        # factory: spec, invariants, decisions, runbooks
│   ├── spec.md                     # this document
│   ├── invariants.md
│   └── ...
├── _tools/                         # build, verify, package, link-check
│   ├── sign-and-notarize.sh
│   ├── verify-bundle.sh
│   └── links.py
├── map/                            # system map: nouns, verbs, impact index
│   ├── objects/
│   ├── processes/
│   └── effects/CONTEXT.md
├── README.md
├── PROGRESS.md                     # live status (one home)
└── HANDOFF.md                      # pointer only
```

There is no Python helper resource. Yab cookie support is implemented in Swift (§5.3).

### 2.3 Not sandboxed (explicit)

Penguin is a **non-sandboxed, Developer ID–signed, hardened-runtime** app. This is required, not incidental: it spawns bundled and user-selected executables, reads other applications' data for cookie extraction, and writes to user-chosen folders. Consequences, stated so they are not rediscovered later:

- The Mac App Store is not a distribution target.
- Even unsandboxed, macOS prompts (TCC) for access to Downloads, Desktop, Documents, removable volumes, and network volumes. Include the relevant usage-description strings in `Info.plist` and design the UI so the first download to a protected folder explains the system prompt.
- Do not request `com.apple.security.app-sandbox` or broad extra entitlements on the main app. Entitlements needed by helper executables apply to those helpers only (§9.2).

### 2.4 Concurrency model

Define this up front; retrofitting it is expensive.

- Build with Swift 6 toolchain and **strict concurrency checking** on `PenguinCore`.
- `DownloadManager` is an `actor`. It is the single owner of the queue, job state, and the active process handle. All state transitions go through it; the UI observes an `@Observable`/`AsyncStream` projection on the main actor.
- `ProcessRunner` instances are owned by the manager for exactly one process lifetime. Pipe readers are structured child tasks of the run and end when the process and both pipes reach EOF.
- Probes are performed by the same runner abstraction. Probes are bounded: at most one probe runs at a time and probes may run while a download is active (they are short and do not consume bandwidth meaningfully), but a probe never starts a second *download* process (§6.4).
- Persistence is a separate actor with a single writer. No view or model writes files directly.
- Any single-process invariants (one instance of the app, one active download) are enforced in code and tested, not assumed (§7.1 single-instance guard).

### 2.5 Persistence

- Location: `~/Library/Application Support/Penguin/` (settings, queue, history) and `~/Library/Caches/Penguin/` (yt-dlp cache, temp download directories, probe cache). Resolve via `FileManager` URLs; never hard-code paths.
- Format: versioned JSON (`schemaVersion` in every file), written atomically (write to temp file in the same directory, `fsync`, `rename`). Sizes are bounded (history ≤ 200 entries; queue ≤ a few hundred jobs), so a database is not warranted.
- Corruption recovery: if a file fails to decode, move it aside as `*.corrupt-<timestamp>`, start from defaults, and surface a non-blocking notice. Never crash on a bad store.
- Migrations: a forward-only chain keyed by `schemaVersion`. A newer-than-known version triggers a read-only "this data was created by a newer Penguin" state, not data loss.
- Single-writer actor (§2.4) plus a single-instance guard (§7.1) prevents two processes corrupting the same files.
- The persisted queue stores only what is needed to resume: job IDs, URLs (sanitized for logs, but stored as entered), chosen options, an optional clip range, state, temp-directory name, and timestamps. It never stores cookie content or secrets.

## 3. Runtime dependencies and discovery

### 3.1 Bundled dependencies and user overrides

Penguin ships compatible, pinned builds of `yt-dlp`, `ffmpeg`/`ffprobe`, and a JavaScript runtime for yt-dlp inside the signed application bundle. A normal user should be able to install Penguin and start downloading without installing Homebrew, Python, or any dependency separately.

**yt-dlp packaging.**

- Use the official standalone macOS release of yt-dlp, but prefer the **onedir** build (`yt-dlp_macos.zip`) over the single-file `yt-dlp_macos` executable **[VERIFY asset names for the pinned release]**. A onefile PyInstaller binary unpacks itself into a temporary directory on every launch (slow, adds I/O on each probe and download) and is fragile under re-signing. The onedir build starts faster and its Mach-O contents can be signed individually.
- Ship it unmodified except for signing. Record the release tag and checksum in `Tools/manifest.json`; `build.sh` fails if the checksum does not match.

**JavaScript runtime.**

- Current yt-dlp relies on an external JavaScript runtime (Deno is the documented default) to solve YouTube challenges, plus a bundled challenge-solver component **[VERIFY against the pinned release: required runtime, minimum version, how to point yt-dlp at it, and whether the standalone build already includes the solver component]**.
- Bundle a pinned, signed JS runtime in `Contents/Resources/Tools` and pass it explicitly (the flag is `--js-runtimes` in recent releases **[VERIFY]**). Do not rely on a runtime found on `PATH`.
- Account for the size and license of this runtime in §9.4. If a future yt-dlp release changes this requirement, the update (§9.1) must carry the change.

**FFmpeg.**

- Include an Apple Silicon FFmpeg build that provides both `ffmpeg` and `ffprobe`. Prefer a **reproducible, LGPL-only build from source** configured with only the components Penguin needs (demux/mux, remux to MP4/M4A/MKV/WebM, `libmp3lame`, `libopus`, FLAC, the native AAC encoder, and image codecs for thumbnail embedding). A narrow configuration keeps the license obligations small and the binary lean. If a third-party build is used instead, its provenance, build configuration, and license must be understood and recorded (§9.4). Do not download arbitrary binaries at runtime.
- Penguin invokes FFmpeg as a separate executable, so FFmpeg's license does not become Penguin's license; it does create distribution obligations for FFmpeg itself (license text, source availability, attribution).

**Pinning and placement.**

- Pin dependency versions for each Penguin release and record versions, source URLs, checksums, and license/build information in `Tools/manifest.json`.
- Place executables in `Contents/Resources/Tools` (and the yt-dlp onedir tree in `Contents/Resources/Tools/yt-dlp/`). Resolve them with bundle APIs; never assume the current working directory or a source-tree-relative path.
- Execute the bundled tools directly from the app bundle. Do not copy them into Application Support on first launch: keeping them in the signed bundle makes the app and its executable dependencies one release artifact and avoids a mutable-binary update mechanism.
- Update bundled dependencies as part of a Penguin app release (§9.1). Do not silently self-update executable code independently of the signed app.

**User overrides.** Penguin must also provide a manual escape hatch for users who want to use their own installations. In Settings, provide separate executable-path controls for:

- `yt-dlp`
- `ffmpeg` (and, where needed, the corresponding `ffprobe` executable)
- the JavaScript runtime

Each control should support choosing a file through an open panel, displaying the active path and detected version, validating the selection, and resetting to **Automatic**. Do not require users to type paths, but allow direct text entry/paste as a convenience. Persist only the selected paths, not copies of the binaries.

**Resolution behavior.**

1. A valid explicit user override wins.
2. In **Automatic** mode, use Penguin's bundled executable.
3. If the bundled executable is unavailable or incompatible (for example, in a development build that omits it), search sensible locations *explicitly*: `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, and other common user-managed locations. A GUI-launched app inherits a minimal `PATH` (`/usr/bin:/bin:/usr/sbin:/sbin`), so the process `PATH` alone will not find Homebrew. As a *discovery-only* convenience, Penguin may ask the user's login shell for its `PATH` once at startup (a fixed, non-interpolated command with no user input), and must treat the result as a list of candidate directories to validate, not as trusted configuration.
4. If no valid executable is found, show a clear dependency error with the relevant Settings control.

Resolve and retain absolute executable URLs after validation. Check that the selected file exists, is executable, is a Mach-O binary with an `arm64` slice (a user-chosen `x86_64`-only binary is rejected with an explanation rather than silently run under Rosetta), and can report a compatible version. Show the active version and path. Revalidate after the path changes and when the app updates. Do not silently fall back from an explicitly configured path to a different executable: explain the invalid override and let the user reset to Automatic.

Use the resolved yt-dlp executable as `Process.executableURL`/spawn path. **Do not use yt-dlp's `--exec` option to select the yt-dlp executable**: `--exec` runs a command after a download. Pass arguments as a structured argument array; never build a shell command string or invoke a shell to interpolate user input.

When invoking yt-dlp, pass the resolved ffmpeg location using `--ffmpeg-location` with the binary or containing directory as appropriate. Ensure the selected `ffmpeg` and `ffprobe` belong to a compatible build and are treated as a pair when required.

### 3.2 Environment isolation

Penguin must make yt-dlp behave identically on every machine and in every test, so it must not inherit the user's environment or configuration. The baseline argument set and environment are specified in Appendix A; the rules are:

- Always pass `--ignore-config`. A user's `~/.config/yt-dlp/config` (for example one containing `--quiet` or `-o`) would break progress parsing and output-path handling.
- Disable plugin discovery (`--no-plugin-dirs` **[VERIFY]**) and self-update (`--no-update`).
- Point the cache at Penguin's own `Caches` directory (`--cache-dir`).
- Construct the child environment explicitly (do not pass through the parent's). Include only what is needed: a minimal `PATH`, `HOME`, `LANG`/`LC_ALL` set to a UTF-8 locale, `TMPDIR` pointing at Penguin's temp area, proxy variables when configured (§8.3), and nothing that could carry secrets.
- Pass `--color never` (or the pinned version's equivalent) and `--no-mtime` (so Finder does not sort by upload date).

### 3.3 Setup flow

- On first launch, validate the bundled dependencies and show their versions in the dependency/settings area. Do not require a separate install wizard when the bundled tools are healthy.
- If a user explicitly configures a custom path, validate it and explain any problem (missing file, non-executable file, incompatible architecture, failed version check, or missing `ffprobe`).
- If the app bundle is incomplete or a bundled tool fails validation, offer troubleshooting and allow the user to select a custom executable. Do not silently run a remote shell installer or request administrator privileges.
- Re-run validation after the user changes a path or after a Penguin update.
- Downloads that do not require ffmpeg should not be blocked solely because ffmpeg is unavailable. Explain which features require it (for example, merging separate streams or audio extraction).
- Homebrew-installed tools remain supported through automatic discovery or manual path selection, but Homebrew is optional and is never installed or managed by Penguin.
- If the app is running from a disk image or a quarantined/translocated location, prompt to move it to `/Applications` (a translocated app cannot be updated in place; §9.1).

## 4. Download behavior

### 4.1 Input and entry points

**Validation.**

- Accept a single URL in the first MVP. Keep the internal model capable of multiple jobs, but do not imply that pasted multi-URL input is supported until implemented.
- Trim surrounding whitespace and validate that the input is a URL with an **`http` or `https`** scheme and a host. Reject every other scheme (including `file`), and reject any input that begins with `-`.
- Handle malformed URLs, unsupported schemes, short links, redirects, and URLs containing query parameters without crashing.
- Pass the URL as one process argument, **after a `--` separator**, so it can never be parsed as an option. Never interpolate it into a shell command.
- Local file paths are out of scope for the initial release.

**Entry points.** v1 has three:

1. **Paste or type** into the URL field in the popover. The field takes focus when the popover opens, and standard paste (`⌘V`) must work.
2. **Clipboard suggestion** — when the popover opens and the clipboard holds a valid URL, offer it as a one-click "Download this link" suggestion (never auto-start). Provide a setting to turn this off. Reading the pasteboard may trigger the macOS pasteboard-access notice; handle denial gracefully.
3. **`penguin://download` links** — a script, Shortcut, or other app hands Penguin a link. One link per invocation. The grammar is a percent-encoded absolute `http`/`https` `url` plus optional `mode`, `preset`, `maxHeight`, `audioFormat`, `start`, `end`, `auto`, and `destination`; unknown parameters are ignored for forward compatibility, invalid known parameters are rejected with a visible message. Parsing and validation live in `PenguinCore` so they are tested without AppKit. A link does not start downloading on its own: it enqueues a job and opens a review window with the same preview card, because any local app can open the scheme. The one exception is `auto=1` (also `auto=true`/`yes`, or a bare `auto`), which skips the preview — but only when the person has enabled "Let penguin:// links download without review" in Settings (off by default); with the setting off, `auto` changes nothing. Even when allowed, `auto` skips only the preview: collections, duplicates, and low-disk warnings still wait for confirmation. A `destination` parameter (absolute path, or `~/…`, tilde-expanded and standardized by the parser; relative, empty, or over-long values are rejected) pins the job to that folder instead of the Settings destination: it is stored on the job, inherited by collection children and retries, shown verbatim in the preview card as the consent surface, created if missing when the download starts, and rejected at enqueue if it already exists as a file. Combined with `auto=1` it is honored unattended only under the same Settings opt-in; with the opt-in off the preview still shows the folder for confirmation. The raw link is capped at 8 KB, repeated invocations of the same link are ignored while its job is alive, and a burst limit stops a stuck script from flooding the queue. If another copy of Penguin already owns the queue, the link is handed to that copy instead of starting a second process, and the queue processes it exactly once. The scheme is registered in `Info.plist` as `CFBundleURLTypes` with the `penguin` scheme.

Everything else (drag-and-drop, hotkey, Share extension, menu-bar-icon drops) is out of scope and listed in the non-goals.

### 4.2 Probing and preview

Every URL is probed before anything is downloaded.

- Probe with yt-dlp metadata output (`--dump-single-json`, with `--flat-playlist` for collections) rather than inferring anything from URL strings.
- From the probe, derive: single item vs. playlist/channel/collection, title, uploader, duration, thumbnail, estimated size, available heights and codecs, live status (`live_status` / `is_live`), availability, and age-gating.
- Show a **preview card** (title, thumbnail, duration, estimated size, detected type) with the quality choices that are actually available for this item. Only offer heights that exist.
- Detect **duplicates**: the same URL already queued/active, or the same extractor+ID already in history. Warn and let the user proceed deliberately.
- Probes can be slow or fail. Show an indeterminate "Checking link…" state with a cancel action and a bounded timeout. A failed probe leads to a clear error (§8), not a download attempt with guessed options.
- **Never reuse probe results to download later.** Media URLs in probe output are signed and expire in minutes to hours. The download process always resolves formats itself at start time. A cached probe may be reused only for *display* (title/thumbnail) of queued items.
- Probe output is untrusted input (§6.2); sanitize every string before display.

### 4.3 Playlist and channel policy

Do not infer playlist or channel behavior from URL string patterns alone. Use yt-dlp's metadata/flat-playlist probing to determine what the URL represents.

For the first release:

- Single videos proceed directly to format selection and download.
- A URL that carries *both* a video and a playlist (for example a watch URL with a list parameter) defaults to **the single video** (`--no-playlist`), with an explicit offer to expand to the playlist.
- If the URL resolves to a playlist or channel/collection, show a confirmation step with the detected item count when available.
- Do not begin an unbounded channel or collection download without explicit confirmation.
- If the item count is unknown or the collection is potentially unbounded, require the user to choose a finite limit or cancel. Examples of unbounded or very large collections: auto-generated "Mix"/radio playlists, channel tabs with thousands of entries, search-result pages.
- Probing a huge collection must itself be bounded: use `--lazy-playlist` and a probe limit so a channel with thousands of entries cannot stall the UI; report "N+ items" when truncated.
- Make the meaning of any limit explicit (maximum number of entries, not a promise that every entry is available) and pass it with `--playlist-end`.
- Handle private, unavailable, deleted, and region-restricted entries as per-entry failures where yt-dlp can continue (`--ignore-errors`); summarize partial success.
- Do not silently convert a collection URL into an unexpectedly large download.

If reliable probing cannot establish the collection size or type, present a cautious confirmation rather than assuming it is a single video.

**Job model for collections.** A collection is a **parent job** that owns **item jobs**. Each item job has its own state, progress, and output; the parent reports aggregate progress ("3 of 20 — 1 failed"). Cancelling the parent cancels the active item and removes the unstarted items; cancelling an item skips only that item. A partial-success parent ends in `completedWithFailures`. Notifications are coalesced per parent, never per item (§7.3).

### 4.4 Video formats and quality

Offer a small set of understandable choices rather than exposing raw format syntax in the primary UI.

| Preset | Intent | Notes |
| --- | --- | --- |
| **Compatible (Mac)** | Plays natively in QuickTime, Photos, iOS, and the Files app | H.264 video + AAC audio in MP4. On many sites (notably YouTube) H.264 tops out at 1080p; the UI states this. **Default preset, with a 1080p maximum height.** |
| **Best available** | Highest quality the site offers | May produce VP9/AV1 video and Opus audio in MKV/WebM, which QuickTime does not play. The UI says so. |
| **Maximum height** (2160p, 1440p, 1080p, 720p, 480p, 360p) | Cap the resolution | Applied to either of the above. Only heights present in the probe are shown. |

**Default:** *Compatible (Mac)* with a 1080p maximum height, so the common case is one click on Download. If the source has no H.264 variant at or under 1080p, fall back per the rules below and tell the user the result may not play in QuickTime, rather than silently producing a different codec.

Construct and test format selectors so a requested maximum height is respected by **every** fallback branch. A selector such as:

```text
bv*[height<=1080]+ba/b
```

is not sufficient for a strict 1080p maximum because the final `/b` fallback can select a higher-resolution combined format. Use a constrained fallback, such as:

```text
bv*[height<=1080]+ba/b[height<=1080]
```

For the Compatible preset, prefer a sort-based selection (`-S "res:1080,vcodec:h264,acodec:m4a"` style) combined with strict height filters **[VERIFY exact expression against representative extractors]**, then merge/remux to MP4. Verify behavior against representative extractor metadata, including cases where no matching format exists. If no format satisfies the requested cap, show a clear failure or offer an explicit "Best available" choice; do not silently exceed the selected maximum.

`--merge-output-format mp4` is a merge preference. It does not guarantee every source can be converted losslessly or that every download will be MP4, and a VP9/Opus stream remuxed into MP4 still will not play in QuickTime. Do not rename a file to `.mp4` unless the resulting container is actually MP4. After the download, inspect the result (with `ffprobe` when available) and surface the **actual container and codecs**, flagging "may not play in QuickTime" when relevant.

### 4.5 Audio mode

- Use yt-dlp's audio extraction options and ffmpeg for conversion.
- Offer a small set of common output formats: **M4A** (default; no re-encode when the source is AAC), **MP3**, **Opus**, **FLAC**, and "original audio (no conversion)".
- Distinguish source quality from conversion bitrate. Do not promise a codec/quality the source does not contain; converting a low-quality source to FLAC does not improve it, and the UI should not imply otherwise.
- Embed metadata and cover art by default for audio (`--embed-metadata`, `--embed-thumbnail`, with thumbnail conversion to a supported format). This requires ffmpeg; if embedding fails, the file is still delivered and the failure is reported as a warning, not a job failure.
- Explain that conversion requires ffmpeg.
- Verify the resulting file and extension before reporting success.

### 4.6 Live streams, premieres, and upcoming videos

- If the probe reports a live stream (`is_live`), an upcoming premiere (`is_upcoming`), a stream still being processed after it ended (`post_live`), or a stream with unknown duration, **do not start a download**. Show "Live streams can't be downloaded until they've finished" (or "This video hasn't started yet") with the scheduled time when known. For `post_live`, say it is still processing and can be retried later. **[VERIFY the exact `live_status` values for the pinned yt-dlp.]**
- Never allow an unbounded recording to be created by accident. If recording is added later, it needs an explicit stop control, a size/time cap, and its own state.
- A finished live stream that has become a regular video is treated as a normal video.

### 4.7 Output location, temp files, and naming

- Provide a configurable destination folder; choose a sensible default such as the user's Downloads folder.
- Ensure the destination exists and is writable before starting. Handle first-use TCC prompts (§2.3) and removable/network volumes that may be disconnected.
- **Download into a Penguin-owned temp directory, then move.** Pass `--paths "temp:<Caches/Penguin/jobs/<jobID>>"` and `--paths "home:<destination>"` (the temp directory must be on the same volume as the destination where practical so the final move is a rename; otherwise accept a copy and verify free space for both). This confines `.part`, `.ytdl`, fragment, and intermediate merge files to a directory Penguin owns, so cleanup never touches unrelated user files and users never see half-finished files in their Downloads folder.
- **Atomic per item.** Nothing appears in the destination until the final file is complete and verified. On cancel, failure, or interruption the item's partial files stay in its temp directory so a retry can resume with `--continue`; they expire after 7 days and can be cleared in Settings. A completed item removes its temp directory.
- Avoid overwriting existing files (`--no-overwrites`). Use a predictable template that includes the media ID, for example `%(title).150B [%(id)s].%(ext)s`. Truncate by bytes (not characters) so the final name stays within the 255-byte filesystem limit including the extension and any collision suffix.
- Use yt-dlp's actual output path (`--print` with an `after_move:` template carrying the per-run nonce, §6.2) rather than reconstructing the path from the title. Before using or persisting that path, **verify it resolves inside the destination directory** and that the file exists.
- Handle invalid filename characters, Unicode normalization, duplicate names, disk-full conditions, permission errors, and disconnected/removable destination volumes.
- **Disk-space preflight.** Estimate the required size from the probe (`filesize` / `filesize_approx`, summed across selected formats), reserve roughly 2× for merge/post-processing, and compare against `volumeAvailableCapacityForImportantUsageKey` of the temp and destination volumes. Warn before starting; if the size is unknown, warn when free space is very low. Also handle running out of space mid-download as a distinct failure (§8).
- Show an "Open in Finder" action (`NSWorkspace.activateFileViewerSelecting`) only when the final file exists.

## 5. Cookies and authentication

### 5.1 Default behavior

The default cookie mode is **None**. Public downloads must work without Yab, a browser profile, or a cookie file.

Cookie support is optional and only used when the user chooses it or configures it. Explain that cookies represent the user's authenticated browser session and should only be used for content they are authorized to access.

### 5.2 Supported cookie modes

Implement in this order:

1. **None** — no cookie arguments.
2. **Manual cookie file** — user selects a Netscape-format cookies file through a file picker. Validate readability and format as far as practical; let the user replace or clear the file. **yt-dlp rewrites the cookie file it is given when it exits**, so Penguin passes a **per-job temporary copy** (owner-only permissions, §5.4) rather than the user's original, and never writes back to the original. This refines the earlier "never copy" rule: the copy is ephemeral, is deleted when the job ends, and is created only because yt-dlp would otherwise modify the user's file.
3. **Native browser extraction** — use yt-dlp's supported `--cookies-from-browser` option for browsers yt-dlp actually supports on the bundled version. Present only those browsers; do not claim every browser is supported. Extract **once per queue run** where possible (writing to a Penguin-owned jar with `--cookies`) rather than prompting per job.
4. **Yab** — optional integration implemented in Swift (§5.3).

Yab must not be a prerequisite for first-run use or ordinary public downloads.

**macOS-specific prompts and permissions** (apply to modes 3 and 4):

- Reading a Chromium-family browser's cookies requires its "Safe Storage" Keychain item; macOS shows a password prompt naming Penguin. **Explain this before triggering it** ("macOS will ask for your login password so Penguin can read your browser's cookies once") and tell users that "Always Allow" avoids repeat prompts for the same signed build.
- Safari's cookie store requires Full Disk Access. Detect the failure, explain it, and deep-link to the relevant System Settings pane. Do not request Full Disk Access preemptively.
- If a keychain is locked or the user denies access, report a distinct, retryable setup error, not a download failure.

### 5.3 Yab integration

**What Yab is (as it affects this design).** Yab is a macOS browser with two page engines: **WebKit** (the default) and **Chromium** (CEF) on Apple silicon, selectable per tab or per site. Each Yab *space* has its own persistent Chromium request context; private contexts have no cache path and therefore no on-disk cookies. Cookies set in **WebKit** tabs live in WebKit's own store, not in a Chromium cookie database. Penguin's Yab integration targets **Chromium** cookies only (v1 scope); this has a user-visible consequence handled below.

**Design.**

- Keep Yab integration isolated behind `CookieManager` / `YabCookieSource`, implemented **in Swift with no Python and no dependency on yt-dlp internals**. The earlier Python helper that called yt-dlp's private `_get_chromium_based_browser_settings` is removed: it required a system Python with yt-dlp installed as a module (a frozen yt-dlp binary cannot be imported), which contradicted the zero-dependency goal, and it depended on an unstable private API.
- Implement a generic `ChromiumCookieReader` (also reusable for other Chromium-family browsers) that does the following **[VERIFY each step against Yab's actual CEF version in Phase 0]**:
  1. Locate the cookie database for the selected Yab space (inside that space's CEF request-context cache path; the space→path mapping must be discovered from a real Yab install, not guessed).
  2. Copy the SQLite database together with its journal/WAL files to a Penguin-owned temp location with `0600` permissions (or use SQLite's backup API on a read-only connection) so reading never contends with a running Yab or modifies Yab's data. Delete the copy immediately afterward.
  3. Obtain the encryption key. Chromium on macOS derives an AES key from a Keychain "Safe Storage" password via PBKDF2-HMAC-SHA1 (salt `saltysalt`, 1003 iterations, 16-byte key). **Which Keychain service/account Yab's CEF build uses — or whether it uses a mock keychain / a different scheme — is unknown from public docs and must be determined empirically.** The design must not assume `Chrome Safe Storage`.
  4. Decrypt `v10`-prefixed values with AES-128-CBC (IV of 16 spaces). Newer Chromium database versions prepend a 32-byte SHA-256 of the host key to the plaintext, which must be stripped; handle both layouts based on the database's meta version.
  5. Convert `expires_utc` (microseconds since 1601-01-01) to Unix time; map `is_secure`, `is_httponly`, and domain-leading-dot semantics to Netscape fields (HttpOnly cookies use the `#HttpOnly_` prefix).
  6. Write a Netscape-format jar to a Penguin-owned temp file with `0600` permissions (§5.4).
- **Least privilege:** export only cookies whose domain matches the target URL's host and its parent domains (plus an explicit per-site allowlist where a site legitimately needs related domains, e.g. a sign-in domain). Never export the whole cookie jar.
- **Known limitations to surface to the user, as distinct messages:**
  - *No cookies found for this site in Yab's Chromium tabs.* Often the user signed in through a **WebKit** tab. Explain this and suggest opening the site in a Chromium tab in Yab and signing in there.
  - *Cookies may not be on disk yet.* Chromium flushes cookies to disk on a delay, and **session cookies (no expiry) are not persisted** unless the browser is configured to persist them. A freshly signed-in session may be invisible until Yab flushes or restarts. Offer "I just signed in — try again".
  - *Selected space is private or has no cache path.* Not supported.
  - *Yab not installed / data folder not found / unsupported Yab data version.* Distinct setup errors; the version range supported by the reader is documented and tested.
  - *Keychain locked or access denied.* Retryable setup error.
- A successful extraction only proves that extraction succeeded; it does not prove the target website will accept the session. Do not assume a session exists or can be validated before contacting the site.
- Separate pre-download cookie-extraction errors from authentication/authorization failures reported by yt-dlp during a download (§8).
- For the initial release, support one explicitly selected/default Yab space only. Multi-space selection and management are deferred; do not describe them as required MVP functionality.
- **Implementation decision (D1):** Yab's code is not Penguin's to change, so the Swift `ChromiumCookieReader` above is the implementation. The `CookieSource` protocol keeps the reader replaceable, so a Yab-provided export could be adopted later without touching the rest of Penguin.

```swift
protocol CookieSource {
    func cookies(for url: URL) async throws -> NetscapeCookieJar   // already domain-filtered
}
```

### 5.4 Cookie security and lifecycle

- Never log cookie contents, authentication headers, or secrets.
- Temporary cookie files are created with a unique name, `0600` permissions, in a Penguin-owned directory (not a world-readable temp location), and deleted after success, failure, and cancellation. Also perform cautious cleanup of Penguin-owned abandoned temporary files at startup (only files matching Penguin's own naming scheme).
- Pass cookie files by path argument, never cookie values on the command line (command lines are visible to other processes via `ps`).
- Do not persist extracted cookies in preferences, history, crash reports, or diagnostic logs.
- Keep the manual cookie-file *path* as a user preference only; the per-job copy is ephemeral (§5.2).
- Explain that cookies can expire or be revoked and that the user may need to sign in again in their browser.

## 6. Download process and state management

### 6.1 Process execution

`Foundation.Process` is sufficient for launching but cannot place the child in its own process group, which the cancellation requirement in §6.4 needs (killing yt-dlp alone would orphan `ffmpeg`). Therefore `ProcessRunner` uses **`posix_spawn`** (with `POSIX_SPAWN_SETPGROUP` so each job gets its own process group) or an equivalent wrapper, with:

- The absolute yt-dlp executable path.
- Arguments as an array of individual strings (Appendix A).
- An explicitly constructed environment (§3.2).
- Separate stdout and stderr pipes.
- Concurrent draining of both pipes so neither can fill and deadlock; line-based reading with a maximum line length (a hostile or buggy line cannot exhaust memory).
- A lifecycle owner that retains the process and pipe readers until termination, reaps the child, and records the exit status/signal.

Do not launch through `/bin/sh`, `zsh`, or `bash`. Do not concatenate arguments into a shell string.

**Termination.** `ProcessRunner.terminate()` escalates: send `SIGINT` to the process group (yt-dlp handles it and exits cleanly), wait a short timeout, then `SIGTERM`, wait, then `SIGKILL` to the group. It resolves only when the child has been reaped. The manager never starts another process while a prior one is still terminating.

**Orphan protection.** Write a per-job pidfile (process group ID and start time) in Penguin's Caches directory. At launch, find pidfiles whose processes are still alive and match yt-dlp/ffmpeg, terminate them, and clean up. This covers a Penguin crash or force-quit, which would otherwise leave downloads running invisibly.

**Keeping the Mac awake.** While a job is active, hold a `ProcessInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], …)` assertion so App Nap and idle sleep do not throttle or suspend the download; release it when the queue is idle. Handle system sleep/wake and network changes mid-download as a normal interruption (§6.4, §8).

### 6.2 Progress reporting and untrusted output

Do not rely exclusively on matching a human-readable `[download] NN.N%` line. yt-dlp output can change, and progress output is not guaranteed to have one fixed format.

- Use `--newline` and a deliberate `--progress-template` that emits a machine-readable record (for example the progress dictionary as JSON) **[VERIFY exact template syntax and that progress is emitted when `--print` is also used; `--print` implies quiet/simulate semantics that must be overridden]**.
- Prefix **every machine-readable line** (progress records and `--print` output such as the final path) with a **per-run random nonce**. The parser accepts a line as a record only if it carries the current run's nonce. A video title, uploader name, or error message is attacker-controlled and could otherwise forge a progress line or a final-path line.
- Parse progress separately from informational messages and errors.
- Treat progress as optional: some extractors, metadata probes, post-processing steps, or live streams may not provide a normal percentage.
- Represent unknown progress honestly (indeterminate state) rather than showing a fabricated percentage.
- Parse and display speed, ETA, and downloaded/total size only when available.
- Track post-processing separately from byte transfer (use a separate `postprocess` template) so the UI does not appear stuck at 100%.
- Treat all strings from yt-dlp as untrusted for display: strip control characters and bidirectional-override characters, cap length, and never interpret them as markup or paths.

### 6.3 State model

Model each job with an explicit state, such as:

- `queued`
- `probing`
- `awaitingConfirmation` (collections, duplicates, disk-space warnings)
- `downloading`
- `processing`
- `completed`
- `completedWithFailures` (collections only)
- `failed`
- `cancelling`
- `cancelled`
- `interrupted` (app quit/crash/sleep during a run; never auto-retried)

Keep process state, progress, final output URL, timestamps, retry count, and a sanitized user-facing error on the job. Use stable job IDs. Ensure state transitions are serialized (the `DownloadManager` actor, §2.4), validated against an explicit transition table, and cannot accidentally mark a cancelled or failed job as completed.

### 6.4 Queue behavior

- Run one **download** process at a time in the initial release (probes are separate and bounded; §2.4).
- Users can add jobs while another job is running. The active download must not disable submission of the next job.
- Display the active job and queued jobs separately or in a clearly ordered list.
- Support removing a queued job and cancelling the active job.
- A failed job must not prevent the next queued job from starting.
- **Downloads are atomic (D7, revised).** Partial files stay in Penguin's own per-job temp directory (§4.7), so the destination never sees a half-finished file. Cancel, failure, and interruption keep the partials so **Retry** can resume with `--continue`; a successful download moves the verified file into the destination and removes its temp directory. Partials expire after 7 days without activity and can be cleared in Settings.
- **Clips (single items only).** The preview can cut one video or audio item to a timestamp range. Input accepts `ss`, `mm:ss`, or `hh:mm:ss` with an optional fractional second; the start must be at least zero and before the end, and an end past the probed duration is clamped. The card shows the normalized range, its length, and a proportional size estimate. The range is fixed once the run starts; changing it means a new job. The output filename and history entry carry the range, and duplicate detection keys on media ID, mode, and exact range, so a full download and different clips do not collide. Clipped runs use `--download-sections` with `--force-keyframes-at-cuts` for frame-accurate edges. yt-dlp emits no incremental download record for the ranged phase, but ffmpeg's own status lines are parsed into a determinate cutting percentage with an ETA, and the post-processing steps are shown separately. A retry keeps the range and temp directory but restarts that bounded span; ranged downloads cannot byte-resume.
- Retries are explicit except for one automatic retry after a transient network-style failure. The automatic attempt reuses the partial files and never repeats a successful download.
- Cancellation must terminate the yt-dlp process **and its process group** (§6.1), then clean up Penguin-owned temporary cookie files.
- Do not start a second process while the prior process is still terminating.
- Closing the menu-bar popover must not cancel the active process.
- **App quit.** If a job is active, quitting asks for confirmation ("A download is in progress. Quit and stop it?"). On confirmed quit, terminate children (§6.1), keep the active job's temp directory, mark the job `interrupted`, and persist the queue. Do not imply background continuation after quit. On next launch, show interrupted jobs with an explicit **Retry** action that resumes from the stored partials; do not retry interrupted jobs automatically.
- **Crash/force-quit.** Orphan sweep (§6.1), deletion of any leftover job temp directories, and `interrupted` marking at next launch.
- **Sleep/wake and network change.** A sleep during a transfer typically surfaces as a network error; classify it as `interrupted`/retryable, not as a permanent failure.

### 6.5 History

Persist a bounded recent-download history containing only necessary metadata, such as title, source host, final path, media ID, mode, clip range, completion date, and outcome.

- Do not persist cookies, raw command lines containing secrets, or full diagnostic output.
- Handle deleted/moved files gracefully (show as "file not found"; disable Open in Finder).
- Provide clear-history behavior and a reasonable retention limit.
- History must not be presented as a media library or imply that files remain available.

## 7. User interface

### 7.1 Menu-bar mechanics

Specify these explicitly; menu-bar apps fail in ways ordinary apps do not.

- **Popover behavior.** `MenuBarExtra` window popovers dismiss when focus is lost, which interacts badly with open/save panels and sheets. File pickers must be launched in a way that keeps the popover alive (or the popover must be re-presented after the panel closes). Verify text-field focus and paste work reliably when the popover opens. If Phase 0 shows these cannot be made reliable, switch the host per D6.
- **Settings window.** An agent (`LSUIElement`) app has no Dock icon or app menu, so opening a Settings scene needs explicit handling (temporarily switching activation policy, then restoring it). Settings is reachable from the popover and from the menu-bar icon's context menu.
- **Menu-bar icon states.** Distinct, accessible icon states for idle, active (a progress ring and percentage), queued, and error/attention. Do not rely on color alone.
- **Single instance.** Launching a second copy activates the first and exits.
- **Launch at login.** Optional setting using `SMAppService`, off by default.
- **Quit confirmation** when a job is active (§6.4).
- **Keep working with the popover closed:** the manager runs independent of any view lifecycle.

### 7.2 Main menu-bar experience

Use a compact hierarchy:

1. URL entry (with clipboard suggestion) and primary download action.
2. Preview/confirmation card for the pending URL.
3. Current download with progress/status and cancel action.
4. Queue with queued-job count and remove actions.
5. Recent downloads.
6. Settings/help entry points.

Allow submission of another URL while a job is running. Keep the menu-bar item and popover useful when there is no active job, when a job is queued, and when a job fails. Provide clear empty, loading, success, failure, interrupted, and indeterminate-progress states, with an actionable next step on every error (§8).

### 7.3 Visual design and accessibility

- Follow macOS 26 conventions and use Liquid Glass selectively for controls and interactive surfaces.
- Let content remain the visual focus; avoid glass panels behind every section.
- Respect light/dark appearance, Reduce Transparency, Increase Contrast, Reduce Motion, and other relevant accessibility settings.
- Ensure contrast and legibility over translucent backgrounds.
- Use native controls, standard menu behavior, keyboard navigation, VoiceOver labels, and sensible focus order.
- Avoid relying on color alone to communicate state.
- Handle very long titles (truncate in the middle with full text in a tooltip/accessibility label) and right-to-left text.
- Put all user-facing strings in a String Catalog from the start so localization is possible later.

### 7.4 Notifications

- Request notification permission contextually, when the user enables notifications or when a completion notification is first useful.
- If permission is denied, downloads must continue normally and the in-app status remains authoritative.
- Notify on completion/failure only when appropriate; coalesce per collection rather than per entry.
- Completion and failure notifications carry actions where they are meaningful: **Show in Finder**, **Open**, and **Retry** (failure). Tapping the notification reveals the output when there is one.
- Do not claim a notification was delivered if the system denied permission.

### 7.5 Settings

Include settings for:

- Download destination.
- Video/audio defaults and quality preset (§4.4).
- Cookie mode and its associated configuration.
- Optional completion notifications; launch at login; clipboard suggestion.
- yt-dlp, ffmpeg/ffprobe, and JS-runtime executable paths, versions, and re-detection.
- Network: proxy (Automatic from system / Manual / None), optional rate limit.
- Yab integration status and selected space when selected.
- Updates: automatic-check toggle and "Check now" (§9.1).
- Diagnostics: view/export log (§8.4) and an opt-in toggle for any crash/usage reporting (off by default; no reporting is built in v1 unless added deliberately).

## 8. Errors, diagnostics, and resilience

Map common failures to actionable, non-technical messages while retaining useful technical detail for troubleshooting.

### 8.1 Error taxonomy

At minimum, distinguish:

- Invalid or unsupported URL.
- Missing yt-dlp, ffmpeg, or JS runtime; executable not runnable or incompatible version/architecture.
- Metadata/probe failure and probe timeout.
- Live stream / premiere / upcoming (§4.6).
- No format matching the selected quality.
- **Extractor broken / site changed** (the common "yt-dlp needs an update" case) — message directs to updating Penguin (§9.1).
- **Bot check / "sign in to confirm you're not a bot"**, HTTP 403, HTTP 429 / rate limiting, and similar anti-automation responses. These have no guaranteed fix; the message says so honestly and suggests updating Penguin, waiting, or using cookies.
- Network interruption (including sleep/wake), DNS failure, proxy failure, TLS/certificate failure, and remote server errors.
- Cookie extraction failure (by cause, §5.3) versus website authentication/session rejection.
- Age-restricted, members-only, private, unavailable, deleted, geo-restricted, and premium-only media.
- Disk full, destination unavailable, permission denied (including TCC), and filename-length problems.
- ffmpeg merge/conversion failure.
- Cancellation and unexpected process termination.

### 8.2 Classification

yt-dlp exit codes are coarse; classification depends on parsing stderr, which is brittle. Therefore:

- `ErrorClassifier` is a pure function `(exitStatus, stderrLines, jobContext) -> DownloadError`, with a conservative fallback (`.unknown` plus sanitized technical detail) so an unrecognized message is never misreported as a specific cause.
- Maintain a **fixture corpus** of real stderr samples in `Tests/Fixtures` (Appendix B) and test the classifier against it. When a new real-world message is found, add it to the corpus first.
- Re-run the corpus against each newly pinned yt-dlp as part of the dependency bump (§9.1).

### 8.3 Network behavior

- **Proxy.** yt-dlp does not read macOS system proxy settings, and a Finder-launched app has no shell proxy variables. Provide a proxy setting; in Automatic mode read the system proxy configuration (`CFNetworkCopySystemProxySettings`) and pass `--proxy` when a simple HTTP/HTTPS/SOCKS proxy is configured. PAC/auto-config proxies are not supported in v1; say so.
- **TLS.** Never default to `--no-check-certificates`. Corporate TLS interception surfaces as a certificate error with guidance (custom CA support is deferred).
- **Timeouts and retries.** Set explicit `--socket-timeout`, `--retries`, and `--fragment-retries`. Do not automatically retry at the job level (§6.4).
- Optional rate limit (`--limit-rate`) in Settings.

### 8.4 Diagnostics and logging

- Use `os.Logger` with privacy annotations; URLs are logged as private/sanitized (strip query strings and fragments, which may carry tokens).
- Provide an optional diagnostics view or export with **bounded, rotating** logs that never include cookie contents, authentication headers, or secrets.
- A diagnostics bundle includes: Penguin version, macOS version, the resolved tool versions and paths, the sanitized argument list (with the URL redacted down to its host), and recent classified errors.
- Do not automatically retry errors that could repeat a large download or trigger rate limits; any retry action is explicit.

## 9. Updates, build, signing, and distribution

### 9.1 Staying current

**The problem.** Site extractors break continuously. A yt-dlp pinned to "update only with Penguin releases" will be broken for some sites for part of every month. Treat updating as a core feature, not an afterthought.

**Mechanism (decided, D4).** Option A:

- Ship Penguin updates with **Sparkle 2** (EdDSA-signed appcast, hosted with the release artifacts). Since Penguin is not sandboxed, Sparkle's standard installer path applies. Sign the Sparkle framework and its helper/XPC components inside-out in `build.sh`.
- The appcast and the update zip are GitHub release assets. The feed URL is `https://github.com/pbrahmac/penguin/releases/latest/download/appcast.xml`, so it always resolves to the newest release's appcast. The EdDSA **public** key is a default in `build.sh` and therefore in every build; the **private** key lives only in the release Mac's login Keychain and is never committed.
- A **CI job** (`_tools/bump-yt-dlp.sh`) checks for new yt-dlp releases on a schedule, updates `Tools/manifest.json` (version + checksum), runs the full test suite including the fixture corpus and the canary download (§10), and opens a PR (or cuts a release automatically if green). This keeps the gap between a yt-dlp fix and a Penguin release to days.
- When a download fails with an "extractor broken / site changed" classification (§8.1), Penguin checks for a newer Penguin release and offers to install it.

"Option B" (a separate, signed side-channel that updates only the bundled yt-dlp without a full app release) is **out of scope for v1** because it is a security-sensitive update system of its own (trusted provenance, cryptographic verification, correct signing/entitlements for a replaced executable, and rollback). The architecture keeps executable resolution behind `DependencyManager` so Option B can be added later without restructuring.

**Rules.**

- Do not silently self-update executable code independently of the signed app.
- Updates are user-visible and user-controlled (automatic checks can be toggled; installation prompts unless the user enabled automatic installation). Automatic installation is **off by default**; when on, Sparkle downloads in the background and installs on quit.
- The updater must not interrupt an active download without confirmation; defer installation until the queue is idle.
- App Translocation/quarantine: an app run from a disk image or Downloads cannot update itself in place. Detect and prompt to move to `/Applications` (§3.3).

### 9.2 App assembly and signing

`build.sh` should:

- Build the release configuration for `arm64` with the macOS 26 deployment target.
- Assemble a correctly structured `.app` bundle.
- Include required SwiftPM resources, app icon, `Info.plist`, usage-description strings, `Tools/` helpers placed in `Contents/Resources/Tools`, and Sparkle.
- Set bundle identifier, version, build number, minimum system version.
- Verify the bundle contains the expected executables and resources, that every helper is `arm64`, and that dependency checksums match `Tools/manifest.json`.

**Signing and notarization.** The bundled command-line tools are executable nested code and must be included in the release signing/notarization process.

- Sign every nested Mach-O deliberately and **inside-out**: each `.so`/`.dylib`/executable inside the yt-dlp onedir tree, then `ffmpeg`, `ffprobe`, the JS runtime, Sparkle components, and finally the app. Enumerate Mach-O files programmatically so none is missed. **Do not use `codesign --deep` as the signing strategy.**
- Use a **Developer ID Application** certificate, Hardened Runtime, and a secure timestamp.
- Entitlements are **per executable and minimal**. The yt-dlp (PyInstaller/Python) helper typically needs `com.apple.security.cs.disable-library-validation` because it loads libraries signed by a different identity, and may need additional JIT/unsigned-memory entitlements; the JS runtime typically needs JIT-related entitlements **[VERIFY: start with none, add only what the Phase 0 spike proves necessary, and record why]**. The main app and `ffmpeg`/`ffprobe` get none beyond what they require. Never grant a helper's entitlements to the whole app.
- Keep the bundled executables inside the signed app bundle and execute them from there. Avoid modifying the bundle after signing or copying unsigned replacement binaries into it.
- Verify each helper's signature and architecture as part of the release build, then verify the final app's signature and notarization status.
- Notarize with Apple's notary service, wait for acceptance, and staple the ticket.
- Test the downloaded artifact on a clean macOS 26 Apple Silicon machine, including Gatekeeper launch behavior and the first run of each bundled tool.
- Do not tell users to disable Gatekeeper or remove quarantine as the normal installation path.
- For local development, ad-hoc signing may be used where appropriate, but clearly distinguish development builds from release builds.

### 9.3 Packaging and distribution

- **Personal-first.** While Penguin is a personal tool, builds run on the author's own Mac and the Sparkle appcast can be served from any static host. Public distribution (notarized, stapled `.dmg`/`.zip` on GitHub Releases) is deferred until Penguin is open-sourced; the notarization pipeline is still exercised once in Phase 0 so a public release is not a surprise.
- Expect an installed size on the order of 100 MB or more (yt-dlp onedir, FFmpeg, ffprobe, JS runtime). Prefer Sparkle delta updates to keep updates small.
- **Hosting and legal posture (applies when going public).** Projects in this space have been subject to repository takedown notices and platform terms-of-service disputes. Keep the README's statement that Penguin is a front end and does not bypass DRM or access controls; add a short in-app notice that users are responsible for complying with site terms and applicable law; avoid marketing copy that emphasizes circumventing restrictions; and keep the repository free of anything that reads as a circumvention tool. Consider where the repository and releases are hosted with this in mind. This is a risk-management note, not legal advice; obtain legal review before a public launch.

### 9.4 Licenses and notices

- Penguin is licensed **AGPL-3.0-or-later** (D3). Add the `LICENSE` file and SPDX headers from the start. The bundled components are compatible: yt-dlp (Unlicense), Sparkle (MIT), and the JS runtime (permissive) are fine, and FFmpeg runs as a separate executable. The AGPL's network-use clause has little practical effect on a local desktop app, but anyone receiving Penguin binaries is entitled to the corresponding source, so keep release artifacts and source in sync.
- yt-dlp is released into the public domain (Unlicense) but bundles/depends on components with their own licenses; its standalone build's third-party notices must be collected and shipped.
- Ship FFmpeg's license text and the exact build configuration, and make corresponding source available as its license requires. An LGPL-only build (§3.1) keeps these obligations modest; a GPL build (which enables more codecs) increases them and must be a deliberate choice.
- Ship the JS runtime's license and notices.
- Include Sparkle's license. Generate a single `THIRD_PARTY_NOTICES` file at build time from `Tools/manifest.json` and display it in the app's About window.

## 10. Testing strategy

Use unit tests for deterministic logic and integration tests with a fake yt-dlp executable. Avoid requiring real websites or personal browser profiles for the normal test suite. Use Swift Testing where available.

### Unit tests

- URL validation (scheme allowlist, leading `-`, whitespace, unusual but valid URLs) and `--` separation.
- Format-selector generation for every preset, including strict maximum-height fallbacks and the Compatible preset.
- Argument construction (Appendix A baseline), `--paths`, and correct use of the resolved executable path.
- Executable discovery across explicit locations, user overrides, architecture rejection, and the minimal-`PATH` GUI case.
- Progress-template parsing, **nonce enforcement (forged lines rejected)**, missing fields, malformed lines, over-long lines, and indeterminate progress.
- Job state transitions (valid and invalid), queue ordering, collection parent/child aggregation, and interruption recovery.
- Final-output path handling, containment check, byte-truncated filenames, and collision-safe templates.
- Error classification against the fixture corpus; log/URL redaction.
- Cookie handling: Netscape writer, domain filtering/least privilege, temp-file permissions (`0600`) and cleanup on success/failure/cancel, and the Chromium reader against **recorded fixture databases** covering both plaintext layouts (with and without the host-hash prefix), expired, session, secure, and HttpOnly cookies.
- Persistence: atomic writes, corruption recovery, migration chain, newer-schema handling.
- Disk-space preflight arithmetic and the 255-byte filename budget.

### Integration tests (fake yt-dlp)

- A scriptable fake executable emits scripted stdout/stderr/exit codes, including: normal progress, no progress, huge/hostile lines, nonce-spoofing titles, blocked pipes (verifies concurrent draining), delayed exit, ignoring `SIGINT`/`SIGTERM` (verifies escalation), and spawning a child (verifies process-group kill).
- Cancellation leaves no orphan process, no stray cookie file, no temp directory, and a consistent queue.
- Orphan sweep after a simulated crash.

### Canary tests (real yt-dlp, scheduled CI)

- Weekly and on every dependency bump: run the **real bundled yt-dlp** against a small, stable, public-domain/Creative Commons video (for example hosted on the Internet Archive) and assert that probing, progress records, `--print` output, and the final file all behave as the parser expects. This catches template and output drift in yt-dlp before users do.
- A small matrix of real extractor probes for the error classifier is optional and must not gate releases (sites change).

### Manual tests

- Public single-video download with cookie mode None; Compatible vs Best presets and actual output container/codecs; QuickTime playback.
- Manual cookie file selection, replacement, clearing, malformed file, unreadable file, and verification that the user's original file is not modified.
- Native browser extraction where supported; Keychain prompt wording and denial; Safari Full Disk Access path.
- Yab: Yab not installed, Yab running vs. closed, signed in via a Chromium tab vs. a WebKit tab, session-cookie-only sign-in, private space, locked keychain, unsupported data version.
- Single video, playlist, "watch URL with list", channel, auto-mix, unknown item count, finite limit, partial failure, live and upcoming videos.
- No matching quality; audio extraction with and without ffmpeg; embedded metadata/thumbnail failure as a warning.
- Network interruption, sleep/wake mid-download, VPN change, proxy configured, rate limiting, bot-check responses, partial playlist failure.
- Cancel active job (verify partials stay in the temp directory and nothing appears in the destination), retry resumes the partials, remove queued job, close popover during download, quit with confirmation, force-quit and relaunch, orphan cleanup.
- Disk full, permission denied (including first-use TCC prompt), destination removed, removable volume disconnected, very long titles.
- Notifications allowed and denied; launch at login; single-instance behavior; App Translocation prompt.
- Light/dark appearance, Liquid Glass surfaces, Reduce Transparency/Motion, VoiceOver, keyboard navigation.
- Sparkle update from the previous release; update deferred while a download is active.
- Signed/notarized release installed on a clean supported Mac, with first run of every bundled tool under Gatekeeper.

## 11. Implementation phases

### Phase 0 — Walking skeleton and risk spikes

The goal is to learn the expensive facts first, before building UI on top of them.

- Minimal menu-bar app that launches the **bundled** yt-dlp (onedir), FFmpeg, and JS runtime, and downloads one public video.
- **Signed with Developer ID, hardened runtime, notarized, and run on a clean Mac.** Determine exactly which entitlements each helper needs and whether the onedir signing approach works. Record the results.
- Confirm required yt-dlp flags against the pinned version: `--ignore-config`, plugin disabling, `--js-runtimes`, `--progress-template` + `--print` interplay, `--paths temp:/home:`, `after_move` printing, nonce-prefixed output. Capture real output as fixtures.
- `posix_spawn` runner with process-group termination proven against a yt-dlp+ffmpeg job.
- **Menu-bar host spike:** confirm `MenuBarExtra` is adequate — verify that the URL field takes focus and paste works on open, file-picker behavior, and Settings window opening. Fall back to `NSStatusItem` only if one of these fails (D6).
- **Yab cookie spike:** inspect a real Yab install to find (a) where Chromium-space cookie databases live and how spaces map to paths, (b) which Keychain item/scheme (or mock keychain) the CEF build uses, (c) the database meta version/plaintext layout, (d) whether session cookies are persisted, (e) whether WebKit and Chromium tabs share any cookie state. Write down the findings in `_shared/yab-cookies.md`. Yab cannot be modified (D1), so the Swift reader is the only path; if the findings show it is not viable, Yab support is dropped from v1 (the manual cookie file and native browser modes remain) rather than adding a Python dependency.
- Decide the LGPL FFmpeg build configuration and produce a reproducible build recipe.

**Exit criteria:** a signed, notarized build downloads a video on a clean Mac; each uncertain item above is resolved or has a documented fallback; the host choice (D6) is confirmed and the Yab reader's viability is known.

### Phase 1 — Foundation and bundled dependencies

- Create the full Swift package structure, `build.sh`, `Tools/manifest.json`, and verification scripts.
- Set macOS 26.0 deployment target and `arm64` architecture; strict concurrency on.
- Establish the menu-bar UI, app lifecycle, single-instance guard, and persistence layer (store, migrations, corruption recovery).
- Implement dependency resolution (bundled → overrides → discovery), environment isolation (§3.2), validation, and Settings controls for executable paths.
- Define job, settings, and history models and the state-transition table.

**Exit criteria:** the app launches as a menu-bar app on macOS 26; bundled dependency status is accurate and actionable; custom executable paths can be selected, validated, and reset to Automatic; persistence survives corrupt files.

### Phase 2 — Basic download vertical slice

- One URL, cookie mode None, probe + preview, Best available video.
- Launch yt-dlp through the runner with the Appendix A baseline; drain stdout/stderr concurrently; nonce-based progress; post-processing state.
- Temp-directory download, final path from `after_move`, containment check, file-existence verification.
- Sleep assertion; useful classified errors from the fixture corpus.

**Exit criteria:** a public single-video download completes reliably without Yab or cookies; hostile titles cannot spoof state.

### Phase 3 — Queue, history, and lifecycle

- Enqueue while a job is active; serial processing; remove queued; cancel active with escalation (partials kept for resume); retry resumes the partials.
- Popover closure does not affect work; quit confirmation; interrupted-job recovery; orphan sweep.
- Persist bounded history; explicit retry action for failed/cancelled/interrupted jobs.

**Exit criteria:** a failed/cancelled/interrupted job does not corrupt the queue or block subsequent jobs; no orphan processes after any termination path.

### Phase 4 — Format and audio controls

- Quality presets including **Compatible (Mac)**, with tested strict height limits; only-available-heights from the probe.
- Audio extraction, output formats, metadata/thumbnail embedding.
- ffmpeg validation, truthful container/codec reporting, QuickTime-compatibility hint.
- Destination selection, disk-space preflight, collision-safe byte-truncated naming.

**Exit criteria:** selected constraints are respected, and the app reports the actual output file correctly.

### Phase 5 — Cookie support

- Manual cookie file (with per-job copy).
- Supported native browser extraction (once per run).
- Yab via the approach chosen in Phase 0 (Swift reader or Yab-provided export), with the distinct errors listed in §5.3.
- Secure temporary-file lifecycle, least-privilege domain filtering, error separation.

**Exit criteria:** public downloads work with no cookies; each cookie mode fails safely and explains its own setup/authentication errors; the user's original cookie file is never modified.

### Phase 6 — Collections and polish

- Metadata-based playlist/channel detection with bounded probing, explicit confirmation, finite limits, parent/child jobs, and partial-failure summaries.
- Live/upcoming handling; duplicate detection.
- Entry points: paste, the clipboard suggestion, and `penguin://` links (§4.1).
- Complete Liquid Glass design, accessibility, settings, notifications, proxy support, diagnostics, and resilience testing.

**Exit criteria:** collection URLs cannot accidentally trigger unbounded downloads; primary UI states are understandable and accessible.

### Phase 7 — Release engineering

> Penguin is a personal tool first. Sparkle and the yt-dlp bump CI are still needed for personal use (a stale yt-dlp is the main failure mode). Notarization, stapling, and the clean-machine Gatekeeper test are required only when Penguin is released publicly, though Phase 0 exercises them once.

- Sparkle integration, appcast hosting, delta updates; `bump-yt-dlp.sh` CI and canary tests.
- Third-party notices, README, versioning, app icon, release packaging.
- Developer ID signing, Hardened Runtime, notarization, and stapling for the final pipeline.
- Test installing, updating, and running the downloaded release on a clean Mac.

**Exit criteria:** a signed, notarized Apple Silicon release launches normally under Gatekeeper on macOS 26 or later, updates itself, and ships with correct third-party notices.

## 12. Release acceptance checklist

- [ ] macOS 26.0+ and Apple Silicon requirements are explicit; the app is documented as non-sandboxed.
- [ ] Public single-video downloads work with cookie mode None.
- [ ] yt-dlp is launched through its absolute executable path via the runner; `--exec` is not misused; every invocation uses the Appendix A baseline (`--ignore-config` etc.) and `--` before the URL.
- [ ] Bundled yt-dlp (onedir), ffmpeg/ffprobe, and the JS runtime are signed inside-out with minimal per-helper entitlements, version-pinned, checksum-verified, and validated at runtime.
- [ ] Settings provides separate manual path overrides for yt-dlp, ffmpeg/ffprobe, and the JS runtime, with an Automatic reset.
- [ ] ffmpeg is discovered and passed using `--ffmpeg-location`.
- [ ] Dependency setup works without Homebrew or any separately installed Python runtime; no code path invokes system Python.
- [ ] Homebrew-installed tools remain usable through discovery or manual path overrides; Penguin never installs Homebrew.
- [ ] Penguin has an update mechanism, and a documented process keeps yt-dlp current.
- [ ] Queue accepts new jobs while a download is running.
- [ ] Active cancellation (process-group kill with escalation, immediate temp-directory deletion), atomic downloads with restart-from-zero retry, queued removal, popover closure, quit confirmation, crash recovery, and orphan cleanup have defined and tested behavior.
- [ ] The Mac stays awake during downloads; sleep/wake is handled as an interruption.
- [ ] Progress parsing is nonce-authenticated and handles missing/unknown progress and post-processing.
- [ ] Strict quality caps apply to all selector fallback branches; the Compatible preset yields QuickTime-playable files, or the UI says when it cannot.
- [ ] Output extension/container/codecs and final path are verified (inside the destination), not guessed.
- [ ] All partial files live in Penguin's temp directory; cleanup never touches unrelated files.
- [ ] Disk-space preflight and mid-download disk-full handling exist.
- [ ] Live streams and upcoming videos cannot start an unbounded download.
- [ ] Playlist/channel downloads require explicit confirmation and finite limits where needed; collections use parent/child jobs with coalesced notifications.
- [ ] Cookie modes are optional; secrets are never logged, persisted, or placed on command lines; cookie files are `0600` and deleted; the user's cookie file is never modified.
- [ ] Yab support is optional, single-space for MVP, Chromium-only with the WebKit/session-cookie/flush limitations explained, implemented without Python or yt-dlp internals, and least-privilege.
- [ ] Errors are actionable (including bot-check and extractor-broken cases) and diagnostics are sanitized.
- [ ] Proxy and TLS behavior are defined; no certificate checks are disabled by default.
- [ ] Persistence is versioned, atomic, and recovers from corruption.
- [ ] Tests cover core state, process, format, cookie, and filesystem failure paths; canary tests run on a schedule.
- [ ] Third-party notices and licenses (including FFmpeg's exact build configuration) ship with the app; Penguin's own license is stated.
- [ ] Liquid Glass use is selective, legible, and accessible.
- [ ] (Public release) A signed, notarized release is verified on a clean Mac, including an update from the previous version; exercised once in Phase 0.

## 13. Risks (summary)

| Risk | Impact | Mitigation |
| --- | --- | --- |
| yt-dlp extractors break between Penguin releases | Downloads fail for popular sites | Scheduled dependency-bump CI, Sparkle updates, honest "update" error (§9.1) |
| PyInstaller helper fails under re-signing/notarization | Release blocked late | Phase 0 skeleton on a clean Mac; onedir build |
| YouTube requires JS runtime / PO tokens / bot checks | Failures with no clean fix | Bundle runtime; classify and message honestly; cookies as a user option |
| Yab Chromium cookie storage differs from assumptions | Yab mode unusable | Phase 0 spike; prefer a Yab-provided export (D1); documented fallbacks |
| WebKit-tab sign-ins invisible to Chromium-cookie reader | Users confused | Distinct "no cookies found" message explaining engines |
| Orphaned yt-dlp/ffmpeg after crash | Hidden bandwidth/disk use | Process groups, pidfiles, launch sweep |
| Repository/hosting takedown or ToS disputes | Distribution disruption | Careful positioning, legal review, mirrors of source/notices (§9.3) |
| FFmpeg license mistakes | Compliance exposure | LGPL-only reproducible build, generated notices, documented configuration |
| MenuBarExtra limitations (focus, panels, drops) | Poor UX | Phase 0 spike; NSStatusItem fallback (D6) |

## 14. Decisions

All product decisions are confirmed. Phase 0 may still surface new questions; add them here.

| ID | Decision | Outcome |
| --- | --- | --- |
| D1 | Yab cookie approach | Yab's code cannot be changed, so cookies are read by a Swift `ChromiumCookieReader` (§5.3). |
| D2 | Yab scope | Chromium-space cookies only; WebKit-tab sign-ins are not visible, and the UI explains this. |
| D3 | Audience and license | Personal tool first; may be open-sourced later under **AGPL-3.0-or-later**. Public distribution work is deferred (§9.3). |
| D4 | Keeping yt-dlp current | Sparkle 2 plus frequent releases driven by scheduled bump CI. No separate yt-dlp-only updater. |
| D5 | Default video preset | **Compatible (Mac), 1080p maximum.** |
| D6 | Menu-bar host | `MenuBarExtra`; `NSStatusItem` fallback only if the Phase 0 spike fails. Pasting a URL into the popover is the only requirement. |
| D7 | Cancel semantics | Atomic downloads: partials stay in the job temp directory; cancel/failure/interruption keep them for resume, and retry continues with `--continue`. Partials expire after 7 days. |
| D8 | Live streams | Rejected unless finished and downloadable as a normal video. |
| D9 | Entry points | Paste, the clipboard suggestion, and `penguin://download` links. A link opens a review window and never downloads on its own — unless it carries `auto=1` and the person opted in in Settings, which skips only the preview (collections, duplicates, and low-disk warnings still confirm). A link may name a `destination` folder; the preview shows it as the consent step, and unattended use rides on the same opt-in. |
| D10 | Extra features | No subtitles or SponsorBlock. Audio metadata/thumbnail embedding only. |
| D11 | Persistence format | Versioned, atomic JSON; no database. |

## Appendix A — yt-dlp baseline invocation

Every invocation of yt-dlp (probe and download) starts from this baseline. Flags marked **[VERIFY]** must be confirmed against the pinned yt-dlp in Phase 0 and then locked by tests. `<nonce>` is a fresh random token per process run.

```text
--ignore-config
--no-update
--no-plugin-dirs                       [VERIFY]
--cache-dir  <Caches/Penguin/yt-dlp>
--color never                          [VERIFY]
--no-mtime
--newline
--no-playlist                          # unless the user confirmed a collection
--ffmpeg-location <resolved ffmpeg>
--js-runtimes <runtime:path>           [VERIFY]
--socket-timeout 30  --retries 5  --fragment-retries 5
--paths  temp:<Caches/Penguin/jobs/<jobID>>
--paths  home:<destination>
-o  "%(title).150B [%(id)s].%(ext)s"
--no-overwrites
--continue
--progress
--progress-template "download:<nonce> %(progress)j"        [VERIFY]
--progress-template "postprocess:<nonce> %(progress)j"     [VERIFY]
--print "after_move:<nonce> %(filepath)s"                  [VERIFY; interplay with implied --quiet]
[format / audio flags from FormatSelector]
[--cookies <per-job temp jar> when a cookie mode is active]
[--proxy <url> when configured]   [--limit-rate <rate> when configured]
[--playlist-end N --ignore-errors  for confirmed collections]
--
<url>
```

Probe invocation: the same baseline minus download/paths/progress flags, plus `--dump-single-json` (and `--flat-playlist --lazy-playlist` for collection probing with a bounded entry limit), with a hard timeout.

Child environment (constructed, not inherited): minimal `PATH`, `HOME`, `LANG=en_US.UTF-8`, `LC_ALL=en_US.UTF-8`, `TMPDIR=<Caches/Penguin/tmp>`, and proxy variables only when configured.

## Appendix B — Error fixture corpus (starter list)

Seed `Tests/Fixtures/stderr/` with real captured samples for at least: URL unsupported; video unavailable / removed; private video; members-only; age-restricted (with and without cookies); geo-restricted; "Sign in to confirm you're not a bot"; HTTP 403; HTTP 429; "Requested format is not available"; premiere not yet started; live stream; "Music Premium" only; network unreachable / timeout / connection reset; DNS failure; TLS certificate failure; proxy refused; extractor failure after a site change ("Unable to extract …"); fragment download failure; ffmpeg not found; ffmpeg merge failure; disk full ("No space left on device"); permission denied; filename too long; cookie file malformed; cookie file unreadable. Each fixture stores the stderr lines, the exit status, the yt-dlp version that produced it, and the expected `DownloadError` case.

## Appendix C — Summary of changes in revision 2 (historical; see Appendix D for revision 3)

- **Added Phase 0** (signed/notarized walking skeleton and risk spikes) so signing, entitlements, flag behavior, menu-bar host, and Yab cookie storage are learned before UI work.
- **Replaced the Python Yab helper** with a Swift implementation (or a Yab-provided export); removed all Python from the runtime path.
- **Added a yt-dlp update strategy** (Sparkle + scheduled bump CI) and an error path for "site changed".
- **Specified yt-dlp packaging** (onedir), the JavaScript runtime, per-helper minimal entitlements, and LGPL-oriented FFmpeg licensing guidance.
- **Specified process management** (`posix_spawn` process groups, escalating termination, pidfiles, orphan sweep, sleep assertion).
- **Isolated yt-dlp from the user's environment** (`--ignore-config`, plugin/update/cache control, explicit environment).
- **Hardened untrusted-output handling** (nonce-authenticated machine records, path containment, display sanitization, URL scheme allowlist, `--` separator).
- **Moved partial downloads into a Penguin-owned temp directory** and defined cancel semantics (revised in Appendix D: cancel now deletes immediately).
- **Added probe-driven preview, duplicate detection, live/upcoming handling, collection parent/child jobs, and bounded collection probing.**
- **Added a Compatible (Mac) preset**, codec-aware reporting, and QuickTime-compatibility messaging.
- **Added menu-bar mechanics** (popover/panel behavior, Settings from an agent app, single instance, launch at login, entry points) and a host fallback plan.
- **Added concurrency model, persistence design, disk-space preflight, proxy/TLS/network behavior, TCC/Keychain/Full-Disk-Access handling, and cookie-file mutation safeguards.**
- **Expanded error taxonomy and classifier testing** (fixture corpus, canary tests) and added a risk table and a decision log with proposed defaults.

## Appendix D — Changes in revision 3 (decisions applied)

- **Yab:** Swift reader is the only implementation; no export hook. Chromium-only scope confirmed. If the Phase 0 spike finds it unviable, Yab support is dropped from v1 rather than reintroducing Python.
- **License:** AGPL-3.0-or-later; public-release work (notarization pipeline for distribution, hosting, legal posture) deferred, with the pipeline exercised once in Phase 0.
- **Default preset:** Compatible (Mac) at 1080p.
- **Atomic downloads (superseded):** cancel/failure/interruption keep partials in the job temp directory for resume; `--continue` is used, partials expire after 7 days, and Settings can clear them. The destination still only receives verified files.
- **Live streams:** rejected unless finished (`post_live` treated as "still processing").
- **Entry points:** paste and clipboard suggestion only; drag-and-drop, URL scheme, hotkey, Share extension, and menu-bar-icon drops removed from scope; `NSStatusItem` no longer needed for any feature.
- **Scope:** subtitles and SponsorBlock out; audio metadata/thumbnail embedding kept.
