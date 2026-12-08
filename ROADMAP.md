# Penguin Roadmap

> **Status:** living document · last updated 2026-12-07
> **Shipped work:** [PROGRESS.md](PROGRESS.md) · **Current behavior:** [README.md](README.md) · **Original build plan:** [_shared/spec.md](_shared/spec.md)
>
> This is a prioritized backlog, not a schedule or a promise. Items move up or
> down as Penguin is used. `_shared/spec.md` records how the first release was built;
> this file is where post-0.1 work is decided. Anything listed here that was
> previously an explicit non-goal is a proposal to revisit that decision, not a
> silent scope change.

## How priorities are chosen

1. **Useful in daily downloads** — things that remove a repeated choice, a
   failed download, or a trip to another tool.
2. **Fits the menu-bar model** — small, focused, and safe to leave running.
3. **Low new trust surface** — Penguin spawns tools and reads browser data, so
   features that add new ways to trigger downloads must have an explicit
   consent point.
4. **Cheap to verify** — preference goes to work that can be covered by the
   existing fake-toolchain tests and, where needed, one real-download canary.

Effort is a rough guide for this project, not a committed estimate:
**S** = a focused session or two, **M** = a few sessions, **L** = a week or more
of design and implementation.

## Priority summary

| # | Item | Tier | Effort | Notes |
|---|------|------|--------|-------|
| 1 | ~~**Clip downloads by timestamp**~~ | Shipped | M–L | See [PROGRESS.md](PROGRESS.md) Phase 8; its range grammar feeds the URL scheme |
| 2 | **`penguin://` URL scheme** | P1 — next | S–M | Requested; ship after clip grammar so it is complete |
| 3 | **Automatic in-app updates (Sparkle)** | P1 — next | M | Release infrastructure; Sparkle is already linked |
| 4 | Drag-and-drop and drop-on-icon | P2 | S | Natural macOS input path |
| 5 | Saved presets and per-site rules | P2 | M | Removes repeated format choices |
| 6 | Subtitle download and embedding | P2 | M | Revisit an earlier non-goal |
| 7 | Chapter splitting and chapter picker | P2 | M | Natural follow-on to clips |
| 8 | Filename templates and per-site folders | P2 | S–M | Keeps downloads organized |
| 9 | Menu-bar progress and notification actions | P2 | S | The app lives in the menu bar |
| 10 | History actions | P2 | S | Re-download, reveal, copy link, remove |
| 11 | Playlist item picker | P3 | M | Current flow is confirm-with-limit |
| 12 | Pause and configurable concurrency | P3 | M | Serial queue is the safe default |
| 13 | Shortcuts.app actions / App Intents | P3 | S–M | Complements the URL scheme |
| 14 | Browser share extension | P3 | M | Depends on the URL scheme |
| 15 | SponsorBlock marking/removal | P3 | S–M | Policy and UX decision |
| 16 | Import/export and storage dashboard | P3 | S | Backup, migration, cache visibility |
| 17 | Scheduled downloads / time windows | P3 | M | Niche; only if a real workflow needs it |

**Recommended order:** clip downloads are shipped, so the URL scheme is next.
Its parameter grammar includes the clip range from the start (see below).
Automatic updates are release infrastructure rather than a new UI surface, so
they can proceed in parallel once an appcast and signing key exist.

---

## P1 — Next

### 1. Clip downloads by timestamp — shipped

**Status:** shipped. See [PROGRESS.md](PROGRESS.md) Phase 8 and
[`_shared/yt-dlp-flags.md`](_shared/yt-dlp-flags.md) for the verified pinned-build
behaviour. Kept here as the reference for the URL scheme's range grammar.

**User story:** “Download only 12:30–18:00 of this 30-minute talk” or “give me
the last five minutes of this piece as audio.”

**Why first:** it is the most direct improvement for the kind of media Penguin
is used for (long talks, music practice, ambient recordings), and it fits the
existing preview → confirm → queue flow without a new entry point.

**Scope for the first version**

- Single videos only. For a playlist or channel, keep clipping disabled until
  there is a clear rule for whether the range applies to every item.
- Video and audio modes.
- A **Clip** control in the preview card with start and end fields. Accept
  `ss`, `mm:ss`, and `hh:mm:ss` (with optional milliseconds), and normalize to
  the same display format.
- Validate against the probed duration: start must be at least zero, end must
  be greater than start, and end is clamped to the duration. Show the resulting
  clip length before download.
- Default to a frame-accurate cut. In the bundled yt-dlp (2026.11.23) that
  means `--download-sections "*START-END"` plus `--force-keyframes-at-cuts`.
  The latter re-encodes video and is slower; verify the audio path separately.
  A “fast, keyframe-aligned” option can come later.
- Estimate the clip size from the full estimate proportionally and label it as
  approximate. Re-encoding can change the actual size.
- Name the output with a readable range suffix, included in the existing
  filename-length budget.
- Store the range on the job and in history, and show it in both places.

**Design notes**

- The duplicate key becomes `mediaID + mode + clip range`. A full download and
  a clip of the same media are different outputs, and two different clips are
  different again. Recent duplicate work already separates video and audio;
  this is the next axis.
- The range is fixed once the download starts. Changing it means a new job, not
  a mutation of a running one.
- Retry and relaunch should keep the clip parameters and reuse the existing
  per-job temp directory, exactly as unclipped retries do.
- Progress needs a distinct “cutting” stage if yt-dlp downloads the source
  first and then re-encodes. Check what the pinned build reports before
  designing the progress copy.
- Verify with the pinned build whether `--download-sections` trims DASH/HLS
  input efficiently or downloads more than the requested range. Mark this
  `[VERIFY]` in the implementation task, following the `_shared/spec.md` convention.

**Done when**

- [x] The preview validates and displays a clip range for both modes.
- [x] A clipped download produces a file of roughly the requested duration and
  reports the range in history.
- [x] A retry keeps the clip range and re-fetches only the requested span.
  Byte-level resume is not available: the pinned build sends ranged input
  through `FFmpegFD`, which always overwrites its `.part` output. See
  [`_shared/yt-dlp-flags.md`](_shared/yt-dlp-flags.md).
- [x] Full-video and clipped downloads of the same media do not falsely collide.
- [x] ArgumentBuilder and parser tests cover each accepted time format and each
  rejection case.

### 2. `penguin://` URL scheme

**Status:** shipped. The grammar and examples are in
[README.md](README.md#sending-links-from-scripts-and-shortcuts); parsing lives
in `PenguinCore/Support/URLScheme.swift` so it is tested without AppKit.

**User story:** a script, Shortcut, or another app hands Penguin a link without
the person pasting it:

```bash
open "penguin://download?url=https%3A%2F%2Fexample.com%2Fwatch%3Fv%3Dabc&mode=video&maxHeight=1080"
```

**Why second:** it is relatively small and unlocks automation, a browser share
extension, and Shortcuts. It should land after clipping so its grammar can
include `start` and `end` from day one.

**URL grammar**

```text
penguin://download
  ?url=<percent-encoded absolute http(s) URL>   required
  &mode=video|audio                             optional
  &preset=compatible|best                       optional
  &maxHeight=360|480|720|1080|1440|2160         optional
  &audioFormat=m4a|mp3|opus|flac|original       optional
  &start=<timestamp>                            optional, after clipping
  &end=<timestamp>                              optional, after clipping
```

- One link per invocation in the first version.
- Unknown parameters are ignored for forward compatibility; invalid known
  parameters are rejected with a visible message rather than silently falling
  back to a different quality.
- Only `http` and `https` targets are accepted. Reject `file:`, `data:`,
  `javascript:`, and other schemes. Do not accept a destination path from the
  URL; downloads use the configured destination folder.

**Behavior and safety**

- The URL enqueues a job and **shows the preview**; it never starts downloading
  on its own. Any local app or web page can invoke a custom scheme, so the
  preview is the consent gate. A future “trusted automation” setting could skip
  it, but not in the first version.
- If Penguin is not running, macOS launches it and the URL is handled once the
  queue is ready. The existing single-instance guard must forward the URL to
  the running copy instead of starting a second process.
- Rate-limit and de-duplicate rapid repeated invocations so a stuck script
  cannot flood the queue.
- Cap the raw URL length (for example 8 KB) and never pass its contents through
  a shell.

**Implementation notes**

- Register `CFBundleURLTypes` / `CFBundleURLSchemes = ["penguin"]` in the app's
  `Info.plist` and handle the Apple Event (or `application(_:open:)`) in the
  app delegate.
- Keep parsing in `PenguinCore` so it is unit-testable without AppKit.
- Document examples for `open`, `osascript`, and Shortcuts in the README once
  the scheme ships.
- `MenuBarExtra` has no public API to open its popover, so a link opens a small
  dedicated window that hosts the same confirmation card. A second copy of the
  app forwards the link to the running copy over a distributed notification.

**Done when**

- [x] A valid URL from Terminal opens Penguin with a populated preview.
- [x] Malformed, oversized, and non-http(s) URLs are rejected with a clear message.
- [x] Invoking the scheme while Penguin is running queues the item exactly once.
- [x] Parser tests cover percent-encoding, missing parameters, invalid values, and
  the accepted time formats shared with clipping.

### 3. Automatic in-app updates (Sparkle)

**Status:** implemented. The appcast is generated and signed locally; the
end-to-end install still needs a published Sparkle-enabled release, and the
first such release must be installed by hand once.

**User story:** Penguin notices a new release, downloads it, verifies it, quits,
replaces itself, and relaunches — the person never fetches a DMG by hand.

**Short answer:** yes. Sparkle 2 is already linked, bundled, and signed, and
`UpdateController` already uses it when `SUFeedURL` and `SUPublicEDKey` are set.
Without those values it falls back to the GitHub release check and opens the
DMG. The missing work is the release feed and signing pipeline, not a new
updater.

**What Sparkle can do**

- Check on a schedule and download in the background.
- Verify the archive against the app's `SUPublicEDKey` before extracting it.
- Replace the app in place, preserve its data, and relaunch it.
- Install on quit by default, or immediately once active work has finished.
  The current `shouldPostponeRelaunchForUpdate` delegate already waits for a
  running download; the persisted queue and resumable partials make the
  relaunch safe.
- Be a fully automatic install after an opt-in, rather than only a prompt.

**What is missing**

1. **An EdDSA key pair.** Generate it once with Sparkle's `generate_keys`; put
   the public key in `Info.plist` (`SUPublicEDKey`) and keep the private key in
   the login Keychain or a release-only CI secret. The same public key must
   stay in every release, because Sparkle will not accept an update that
   silently drops or changes it.
2. **A stable HTTPS appcast.** Generate it with `scripts/make-appcast.sh` (a
   wrapper around `generate_appcast`) and host it somewhere that does not
   change, such as GitHub Pages or
   `https://github.com/pbrahmac/penguin/releases/latest/download/appcast.xml`.
   The appcast must point at signed archives; keeping previous archives in the
   same folder lets `generate_appcast` emit delta updates, which matters because
   the bundled tools make the full DMG about 150 MB.
3. **Release automation.** Each release needs to build the archive, sign it with
   the EdDSA key, regenerate the appcast, upload both, and only then publish the
   GitHub release. `build.sh` already accepts `SPARKLE_FEED_URL` and
   `SPARKLE_PUBLIC_ED_KEY`; the release docs need to make those mandatory.
4. **A setting and a policy.** Add an **Install updates automatically** option
   (probably off by default, or “download automatically, install on quit”) and
   wire it to Sparkle's `automaticallyDownloadsUpdates` / `SUAutomaticallyUpdate`
   keys. Manual **Check Now** should still offer a normal Sparkle install prompt.
   Silent installation while a download is running should always wait.
5. **A first-adoption note.** The first release that contains the feed URL must
   be installed by hand once; only releases after that can update themselves.

**Ad-hoc signing vs. Developer ID**

Auto-update does not strictly require a paid Apple Developer account. Sparkle
supports an EdDSA-signed, ad-hoc-signed app — the Sparkle maintainers use that
configuration for their own test app — and Sparkle removes the quarantine flag
from the installed update. The current ad-hoc build can therefore be made
self-updating.

The catch is identity. An ad-hoc signature changes with every build, so macOS
can treat each update as a different app for permission purposes. In practice
that can re-prompt for Full Disk Access (needed for Safari cookies), Downloads
or Desktop access, and Yab's Keychain “Always Allow” decision after an update.
A Developer ID signature gives the app a stable identity and is the right
long-term fix; notarization additionally removes the first-launch Gatekeeper
warning for new users. Treat Developer ID as a prerequisite for offering
automatic updates to anyone beyond this Mac, not as a prerequisite for making
the mechanism work.

**Safety and edge cases**

- Auto-install only through Sparkle's EdDSA-verified path. Never auto-install
  the GitHub fallback DMG, which has no update signature.
- Keep the appcast on HTTPS and keep the private key out of the repository and
  build artifacts.
- Refuse to update when running from a read-only mount, a disk image, or a
  translocated location; tell the person to move Penguin to Applications.
- Preserve settings, queue, history, and partial downloads. Those live in
  Application Support and the cache, so replacing the bundle should not touch
  them; verify that after a real update.
- If installation needs authorization (for example, a non-admin user updating
  an app in `/Applications`), Sparkle will ask; do not describe that case as
  fully silent.

**Done when**

- [ ] An older Sparkle-enabled build finds a test appcast, downloads the update,
  verifies its EdDSA signature, installs it, and relaunches without a manual
  DMG download.
- [ ] A tampered or unsigned archive is rejected.
- [ ] An update arriving during a download waits, then installs and leaves the
  interrupted job resumable.
- [ ] Settings, queue, history, and destination preferences survive the update.
- [x] Turning automatic installation off still allows manual checks and installs.

### 4. Clip progress feedback

**User story:** “I clipped a ten-minute span and only saw ‘Cutting…’ with a bar
that never moved; I couldn’t tell whether it was working or stuck.”

**Why now:** clips are the one long operation with no incremental progress,
because the ranged ffmpeg downloader emits only a final record. A vague stage
makes a healthy download look hung, and it is the weakest part of the clip
feature we just shipped.

**Scope to discuss**

- What the child actually exposes during a ranged run (ffmpeg's own time
  output, the growing `.part` file, or nothing usable).
- A real fetch-and-cut stage if any signal is available; otherwise an honest,
  informative indeterminate state (range, length, elapsed time, expected size).
- A distinct finishing stage for muxing/metadata/move, so “cutting” never covers
  post-processing.
- Cancel/retry behavior and what the active card shows for a clipped job.

**Done when:** a clipped download shows meaningful progress or an honest
elapsed-time state, the finishing steps are named, and a stuck run is
distinguishable from a working one.

**Status:** implemented. ffmpeg's own `time=` status lines are parsed into a
percentage and ETA, the finishing steps are named, and a run with no status
line falls back to the elapsed-time state. Verified against a real ffmpeg
stderr capture and the fake toolchain; the in-app view still deserves a manual
look.

### 5. Menu-bar progress and notification actions

**User story:** “I want to see how a download is doing without opening the
popover, and act on the notification when it finishes.”

**Scope**

- A progress ring or percentage in the menu-bar icon while a job is active,
  with ETA in the popover.
- **Show in Finder**, **Retry**, and **Open** actions on completion and failure
  notifications.

**Done when:** the menu-bar icon reflects progress, not just state, and the
notification actions work for completed and failed jobs.

**Status:** implemented. The icon draws a progress ring with the percentage
(template image, so it follows light/dark), the popover header shows percentage
and ETA, and completion/failure notifications carry Show in Finder, Open, and
Retry actions. Notification actions are only exercised in a bundled `.app`, so
they need a manual check.

---

## P2 — Candidates worth doing next

| Feature | Effort | Why / notes |
|---------|--------|-------------|
| **Drag-and-drop and drop-on-icon** | S | Accept links dragged onto the popover or menu-bar icon. Reuses the existing validation and preview, and is the most expected macOS input path. Revisits the current paste-only non-goal. |
| **Saved presets and per-site rules** | M | Let a host map to mode, preset, height cap, cookie mode, and destination (“YouTube → 1080p compatible”, “SoundCloud → m4a”). Removes the same choices on every link. Show the matched rule in the preview so it is never invisible. |
| **Subtitle download and embedding** | M | The most common missing yt-dlp capability. Start with a language picker and “embed when the container supports it”, then sidecar files. Revisits an explicit non-goal, so confirm the product decision first. |
| **Chapter splitting and chapter picker** | M | The bundled yt-dlp already supports `--split-chapters`. Natural after clips: choose a chapter or split a whole talk into files. Needs a naming template and collision handling. |
| **Filename templates and per-site folders** | S–M | Tokens such as title, uploader, date, media ID, and clip range, plus an optional subfolder per host. Preview the result in Settings and keep the existing length budget. |
| **History actions** | S | Extend each history row with re-download, reveal in Finder, copy source link, and remove. History already searches and opens files; this makes it a usable record rather than a read-only list. |

## P3 — Explore later

| Feature | Effort | Why / notes |
|---------|--------|-------------|
| **Playlist item picker** | M | Let the person choose specific items or a numeric range instead of only confirming a bounded collection. Useful for long channels; needs a compact selection UI. |
| **Pause and configurable concurrency** | M | Resume exists, but an explicit **Pause** is easier to understand than cancel-then-retry. Parallel downloads can help, but risk rate limits; keep serial as the default and make concurrency opt-in. |
| **Shortcuts.app actions / App Intents** | S–M | Native automation with inputs and results. Complements the URL scheme; evaluate after the scheme ships to avoid building two automation surfaces at once. |
| **Browser share extension** | M | A Safari App Extension (and, if practical, a Chromium companion) that hands the current page to Penguin. The URL scheme is the transport; signing and distribution still need work. |
| **SponsorBlock marking/removal** | S–M | Add `--sponsorblock-mark` or `--sponsorblock-remove` with category choices. Needs a clear default and a visible indication in the output metadata. |
| **Import/export and storage dashboard** | S | Export settings, queue, and history for backup or migration; show cache and partial-download size next to the existing clear action. |
| **Scheduled downloads / time windows** | M | Queue a download for later or restrict it to a time window. Niche for a desktop app; only pursue if a real workflow needs it. |

### My top picks among the candidates

1. **Drag-and-drop** — small, familiar, and removes the most friction after
   paste. It also makes the app feel native rather than form-like.
2. **Saved presets and per-site rules** — the biggest long-term convenience:
   stop answering the same format questions for the same site.
3. **Subtitles** — the most visible missing capability compared with using
   yt-dlp directly; treat it as a product decision because it was previously
   out of scope.
4. **Chapter splitting** — nearly free after clipping and especially useful for
   talks, courses, and music collections.

---

## Explicitly not planned

These remain out of scope unless the product direction changes:

- Bypassing DRM, paywalls, or access controls.
- Recording live streams or upcoming premieres.
- A general media library or player.
- A full browser or account manager.
- Mac App Store distribution or sandboxing.
- Intel Mac support.

## How an item gets promoted

A candidate becomes ready to implement when it has:

1. a concrete user story and a scope boundary,
2. an acceptance check that can be automated or repeated by hand,
3. a decision on where it sits in the UI and in the job model,
4. a note on what it changes in the README or existing non-goals.

Small polish items can skip the formality, but anything that adds a new input
path, a new download mode, or a new write location needs the four above first.
