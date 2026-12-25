# Penguin — Implementation Progress

Status board. [AGENTS.md](AGENTS.md) routes; [_shared/CONTEXT.md](_shared/CONTEXT.md)
holds the factory reference and the checks that stop a run.

Branch: `feature/sparkle-updates` (from `main` @ `373d369`)
Started: 2026-12-02
Plan: [_shared/spec.md](_shared/spec.md) (revision 3)
Released: `v0.3.1`, marked Latest on GitHub; the moving `latest` tag points at the same commit.

Status legend: `[ ]` not started · `[~]` in progress · `[x]` done · `[!]` blocked/externally limited

## Ground rules

- Each phase is implemented, compiled, and tested before moving on.
- Commits are small and traceable; one or more per phase.
- Anything that cannot be verified on this machine is marked `[!]` and documented in [_shared/environment.md](_shared/environment.md) / [_shared/signing.md](_shared/signing.md).

## Phase 0 — Walking skeleton and risk spikes

- [x] Create branch, progress tracking, handoff docs
- [x] Pin and fetch yt-dlp (onedir), FFmpeg/ffprobe, Deno; record checksums in `Tools/manifest.json`
- [x] Verify yt-dlp flags against pinned version (`--ignore-config`, `--no-plugin-dirs`, `--js-runtimes`, progress/print templates, `--paths`, `after_move`)
- [x] Capture real output fixtures (probe JSON, progress, stderr corpus seeds)
- [x] `posix_spawn` process-group runner spike (SIGINT→SIGTERM→SIGKILL)
- [x] MenuBarExtra host spike (focus, paste, settings window, file panels)
- [x] Yab cookie spike → `_shared/yab-cookies.md`
- [x] FFmpeg build/config decision → `_shared/ffmpeg-build.md`
- [x] Walking-skeleton app downloads a real video end to end (real-download canary)
- [!] Developer ID signing, hardened runtime, notarization, clean-Mac run — no certificate on this machine; pipeline written in `_tools/sign-and-notarize.sh` and documented in `_shared/signing.md`

## Phase 1 — Foundation and bundled dependencies

- [x] Swift package structure, `build.sh`, manifest verification scripts
- [x] macOS 26 target, arm64, strict concurrency (Swift 6 language mode)
- [x] Menu-bar app lifecycle, single-instance guard, activation policy
- [x] Persistence (versioned JSON, atomic writes, migrations, corruption recovery)
- [x] Dependency resolution (bundled → override → discovery), environment isolation, validation
- [x] Settings controls for executable paths
- [x] Models (Job, Settings, HistoryEntry) + state transition table

## Phase 2 — Basic download vertical slice

- [x] URL validation + clipboard suggestion
- [x] Probe + preview + duplicate detection
- [x] Runner baseline invocation, concurrent pipe draining, nonce progress
- [x] Temp-directory download, after_move path, containment + existence checks
- [x] Sleep assertion, classified errors
- [x] Real Creative Commons canary (`PENGUIN_REAL_DOWNLOAD=1`)

## Phase 3 — Queue, history, lifecycle

- [x] Enqueue while active, serial processing, remove/cancel/retry
- [x] Quit confirmation, interruption recovery, orphan sweep
- [x] Bounded history + open in Finder

## Phase 4 — Format and audio controls

- [x] Compatible/Best presets, strict height caps, available heights
- [x] Audio formats, metadata/thumbnail embedding
- [x] ffprobe reporting, QuickTime compatibility hint
- [x] Destination selection, disk-space preflight, filename budget

## Phase 5 — Cookie support

- [x] Manual cookie file with per-job copy
- [x] Native browser extraction
- [x] Yab Chromium reader (fixture-tested; real keychain prompt not exercised)
- [x] Cookie temp-file lifecycle, domain filtering, error separation
- [!] Live Yab Keychain prompt/signed-in session on this machine — intentionally deferred to avoid an unattended Keychain prompt; fixture coverage passes and the reader is written

## Phase 6 — Collections and polish

- [x] Collection detection, bounded probing, confirmation, parent/child jobs
- [x] Live/upcoming handling
- [x] Full UI states, Liquid Glass, accessibility labels, notifications, proxy, diagnostics
- [x] Menu-bar icon states, single instance, quit confirmation, launch at login
- [x] About panel and third-party notices
- [x] String Catalog (`Sources/Penguin/Resources/Localizable.xcstrings`) with a regeneration script

## Phase 7 — Release engineering

- [x] Sparkle 2 linked, copied into the bundle, signed, and wired to Settings (automatic checks + Check Now)
- [x] GitHub Releases update checks when Sparkle has no feed: version comparison, automatic launch check, status in Settings, and a link to the release DMG (`PenguinGitHubRepository`)
- [x] Update visibility and automatic checks: daily background check, menu-bar icon change, popover banner, and an optional once-per-version notification
- [x] Update deferred while a download is active
- [x] Resume partial downloads: per-job temp files survive failure/cancel/quit, retries share the original directory, 7-day expiry, manual **Clear Partial Downloads**, and one automatic retry for transient network failures
- [x] `_tools/bump-yt-dlp.sh` (check/apply, tests, canary) and scheduled CI workflow
- [x] Automatic release cut when the bump is green, using the `SPARKLE_PRIVATE_KEY` secret (falls back to a PR when unset)
- [x] `_tools/make-appcast.sh` (wraps Sparkle `generate_appcast`)
- [x] Third-party notices, LICENSE, README updates, app icon, versioning
- [x] `build.sh` assembles a launchable arm64 app with pinned helpers
- [x] `_tools/sign-and-notarize.sh` Developer ID pipeline (written, not runnable here)
- [!] Public appcast hosting / Sparkle self-update from a previous release — needs a feed URL, EdDSA key, and a hosted archive
- [!] Developer ID signing / notarization / clean-Mac Gatekeeper test — no certificate on this machine; see `_shared/signing.md`
- [x] Valid app-level seal: helpers live in `Contents/Resources/Tools` (sealed as data), every nested Mach-O is signed, and `codesign --verify --strict` passes
- [x] Drag-to-Applications disk image (`_tools/make-dmg.sh`, dmgbuild-based, with generated background and Finder layout)
- [x] Dock icon matches the menu-bar bird mark on the teal gradient
- [x] Release automation: `_tools/tag-release.sh` pushes `vX.Y.Z` and force-moves the `latest` tag; GitHub releases are published with `--latest`

## Phase 8 — Clip downloads

- [x] Start/end fields in the preview card for video and audio; `ss`, `mm:ss`, and `hh:mm:ss` with optional milliseconds
- [x] Validation against probed duration, clamped end, visible clip length, disabled download while invalid
- [x] Frame-accurate range via `--download-sections "*START-END"` + `--force-keyframes-at-cuts`
- [x] Proportional size estimate labelled approximate
- [x] Range suffix in the filename within the existing byte budget
- [x] Range persisted on the job and history; shown in the active card and history rows
- [x] Duplicate key is `mediaID + mode + clip`; full and different clips never collide
- [x] Retry, automatic retry, and relaunch keep the range and the per-job temp directory; the ranged span restarts because `FFmpegFD` cannot resume partial output
- [x] Determinate **Cutting** progress parsed from ffmpeg's own stderr status lines (percentage of the range, ETA from its speed), with a distinct finishing stage for muxing/metadata/move
- [x] Pinned-build behaviour recorded in `_shared/yt-dlp-flags.md`, including the ffmpeg `SSL_CERT_FILE` requirement

## Phase 9 — `penguin://` URL scheme

- [x] Register the `penguin` scheme in `Info.plist`; `_tools/verify-bundle.sh` checks it
- [x] Grammar parser in `PenguinCore`: required percent-encoded http(s) `url`, optional `mode`, `preset`, `maxHeight`, `audioFormat`, `start`, `end`; unknown parameters ignored, invalid known ones rejected, 8 KB cap
- [x] Clip parameters reuse the clipping grammar and produce a normal clip job
- [x] A link enqueues a job and opens a review window with the same preview card; it never downloads on its own
- [x] De-duplication while the matching job is alive, immediate-repeat suppression, and a burst limit
- [x] Single-instance handoff: a second copy forwards the link to the running copy and quits without opening the queue
- [x] Invalid links show a visible message and change nothing in the queue
- [x] Parser, percent-encoding, rejection, and live-job matching tests
- [x] README examples for `open`, AppleScript, and Shortcuts

## Phase 10 — In-app updates (Sparkle)

- [x] EdDSA key generated once with Sparkle's `generate_keys`; private key in the login Keychain, public key committed as a `build.sh` default
- [x] Appcast feed URL baked in: `https://github.com/pbrahmac/penguin/releases/latest/download/appcast.xml`
- [x] `build.sh` refuses a feed/key mismatch or a non-https feed
- [x] `_tools/make-update-archive.sh` zips the built app for Sparkle; `_tools/make-appcast.sh` signs the appcast with the Keychain key (verified locally: archive + signed `appcast.xml` with an `edSignature`)
- [x] **Install updates automatically** setting (off by default) wired to `SPUUpdater.automaticallyDownloadsUpdates`; manual Check Now keeps Sparkle's normal prompt
- [x] Install postponed while a download is active, then applied on quit
- [x] Settings round-trip and legacy-decode tests for the new setting
- [x] Release runbook covers archive, appcast, upload, key backup, and first adoption
- [!] End-to-end update (older build → appcast → install → relaunch) needs a published Sparkle-enabled release; the first one must be installed by hand

## Phase 11 — Clip progress and menu-bar progress

- [x] `ProcessRunner` splits CR- and LF-terminated lines so ffmpeg's carriage-return status updates arrive live
- [x] `FFmpegProgressParser` reads `time=`, `speed=`, and `elapsed=` from ffmpeg status lines and rejects metadata/`N/A`
- [x] `DownloadManager` turns the media time into a cutting fraction and ETA; `ProgressSnapshot.isIndeterminate` is no longer true for a cutting stage with a fraction
- [x] Active card shows `Cutting NN%`, the position within the clip, and an ETA; post-processing steps are named (“Saving…”, “Merging…”, …)
- [x] Clipped runs pass `--no-quiet`, since `--print` implies quiet and would otherwise hide ffmpeg's status lines (found after 0.2.3)
- [x] Unit tests for the parser and CR splitting; an integration test observes intermediate cutting progress from the fake toolchain
- [x] Menu-bar progress ring/percentage and notification actions (Show in Finder, Retry, Open)

## Phase 12 — `penguin://` auto-download (`auto=1`)

- [x] `auto` parameter in the `PenguinCore` grammar: `1`/`true`/`yes`/bare `auto` on, `0`/`false`/`no` off, anything else rejected loudly, duplicates rejected; `auto` is excluded from the link fingerprint (same download, different start)
- [x] Settings opt-in `allowURLSchemeAutoDownload`, off by default, decodes off for legacy settings; General settings toggle explains the trade-off
- [x] `DownloadManager.enqueue(autoStart:)` is the gate: it sets `previewConfirmed` only when the opt-in is on, so a disallowed or absent flag behaves exactly as before. Collections, duplicates, and low-disk warnings still park for confirmation (integration-tested)
- [x] AppState: an allowed auto link opens no review window; an auto repeat of a live job confirms its parked preview instead of showing it; a gate or failure still surfaces in the link window
- [x] Docs amended with the owner's approval: invariant, spec §4.1 + D9, decision 10 (qualifies decision 7), README table/examples, map cards

## Phase 13 — `penguin://` destination folder (`destination=`)

- [x] `destination` parameter in the `PenguinCore` grammar: percent-encoded absolute path or `~/…`, tilde-expanded and standardized (dot segments resolve visibly); relative, empty, control-character, and over-long values rejected loudly; duplicates rejected
- [x] Per-job `Job.destinationFolder` (nil = Settings folder at download time, legacy queue entries decode nil); `enqueue(destinationFolder:)` rejects an existing file at enqueue, a missing folder is created at download time like the Settings destination
- [x] Destination included in the link fingerprint (same link, different folder = different request); collection children, manual retries, automatic retries, and playlist expansion inherit it; disk-space check and produced-file fallback use the job's folder; completion notification names the actual folder
- [x] Consent model (decision 11): the preview and collection cards show the exact folder (“new folder” when it will be created) — confirming is the consent step; unattended use with `auto=1` rides on the Phase 12 Settings opt-in
- [x] Docs amended with the owner's approval: invariant, spec §4.1 + D9, decision 11, README table/examples, map cards (URLScheme, Job, AppState)

## Verification snapshot

- `swift build` passes with no errors or warnings.
- `swift test`: 110 tests in 18 suites pass (unit, persistence, cookies, process runner, fake-toolchain integration, clip parsing/arguments/estimate/cut progress, URL scheme parsing/matching/auto-start gating/destination, recorded real-output fixtures, release-version comparison, GitHub release decoding, settings migration, and partial-download retention/flush).
- `PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary` passes against archive.org.
- `./build.sh` produces `dist/Penguin.app`; bundled yt-dlp 2026.11.23, FFmpeg 9.1, Deno 2.9.8 report correctly from inside the bundle.
- Recorded probe, progress, postprocess, and error fixtures from the pinned build are decoded by the test suite.
- The app launches as an `LSUIElement` menu-bar process.
- `_tools/verify-bundle.sh` passes architecture, metadata, icon, notices, and the strict code-signature check.
- `_tools/make-dmg.sh` builds a 600×400 drag-to-Applications disk image; the mounted app passes `codesign --verify --strict` and the `.DS_Store` layout matches the generated background.
- `v0.2.4` is published on GitHub as the **Latest** release with a DMG, checksum, notices, Sparkle zip and deltas, and signed appcast; the `latest` git tag points at the same commit and `releases/latest/download/appcast.xml` serves the feed.
- A Yab cookie jar generated by Penguin (real database, real Keychain key) is accepted by yt-dlp and resolves a public YouTube video.
- A 10-second clip of `https://www.youtube.com/watch?v=aqz-KE-bpKQ` produced exactly 10.000 s in both video (MP4) and audio (M4A) modes with the pinned build.
- `open "penguin://download?url=…&mode=video&preset=best&maxHeight=720&start=10&end=20"` against a running dev build opened the review window on the probed preview with the range stored on the job; repeating it added nothing; a `file:` target opened an error window and left the queue unchanged.
- Phase 12 live check: with the Settings opt-in on (cookies temporarily set to none in a backed-up settings file; the ad-hoc build lacks the Full Disk Access the installed build has), `open "penguin://download?url=https%3A%2F%2Farchive.org%2Fdetails%2FBigBuckBunny_124&mode=audio&audioFormat=mp3&auto=1"` against a fresh `dist` build downloaded end to end with no review window — job `previewConfirmed`, MP3 saved to the destination. Settings, queue, and history were restored from backup afterward and the installed app relaunched.
- Phase 13 live check: same setup, with `destination=` pointing at a not-yet-existing temp folder while Settings still said `~/Downloads` — the job downloaded unattended into the created folder and `~/Downloads` was unchanged (verified by directory listing diff). State restored and installed app relaunched as above.
- `v0.3.0` (build 10) is published on GitHub as the **Latest** release (PR #11, CI green) with a DMG, checksum, notices, Sparkle zip and deltas (builds 6–9), and signed appcast; the `latest` git tag points at the same merge commit and `releases/latest/download/appcast.xml` serves the feed (enclosure and asset URLs verified returning 200).
- `_tools/make-update-archive.sh` + `_tools/make-appcast.sh` produced a signed `appcast.xml` (`sparkle:edSignature`) from the built app using the Keychain key; the app launches and quits cleanly with Sparkle configured.

- `v0.3.1` (build 11) was published automatically by the yt-dlp bump workflow as the **Latest** release with a DMG, checksum, notices, Sparkle zip, and appcast.

## Known gaps / follow-ups

1. Run the Developer ID pipeline, notarize, staple, and test Gatekeeper on a clean Mac when a certificate is available.
2. Confirm an “Always Allow” decision for Yab's Keychain item persists across launches of a stable signed build; the reader caches the derived key per process and the app now has a valid seal.
3. Exercise a real Sparkle update from a previous release once a feed URL and EdDSA key exist.
4. Run `_tools/build-ffmpeg.sh` and host its archive before a public release; the development bundle currently uses the GPL martin-riedl build and says so in the notices.
5. Migrate interpolated user-facing strings to `String(localized:)` as translations are added.
6. Clipped downloads cannot byte-resume: the pinned yt-dlp routes ranged input through `FFmpegFD`, which restarts the `.part` output. Retries preserve the range and re-fetch only that span. Revisit if yt-dlp adds resumable ranged downloads or if Penguin moves cutting to a post-download step.
7. The Sparkle install path has not been exercised end to end: it needs a published Sparkle-enabled release and a second release to update to. The archive and signed appcast generation are verified locally.
