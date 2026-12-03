# Penguin — Implementation Plan

> **Status:** Planning / early development  
> **Platform:** macOS 26 (Tahoe) and later  
> **Architecture:** Apple Silicon (`arm64`)  
> **UI:** SwiftUI menu-bar app, designed for macOS 26 and Liquid Glass  
> **Core engine:** `yt-dlp`  
> **Supporting tool:** `ffmpeg`

## 1. Product goals

Penguin is a native macOS menu-bar interface for `yt-dlp`. It should make common downloads approachable without hiding the power or limitations of the underlying tool.

The initial product should provide:

- A compact menu-bar interface for submitting URLs and monitoring work.
- Video and audio download modes with understandable quality choices.
- Optional browser-cookie support for sites where the user is entitled to access content.
- A reliable serial download queue, including progress, cancellation, and recovery from individual failures.
- A concise recent-download history.
- Clear dependency discovery and setup guidance.
- A native macOS experience that respects system appearance and uses Liquid Glass where it improves hierarchy and interaction.

### Non-goals for the first release

- A general-purpose media library or media player.
- A browser, account manager, or service-specific authentication system.
- Downloading protected content by bypassing DRM, paywalls, or access controls.
- Installing or managing Homebrew on the user's behalf.
- Multi-profile Yab management, advanced queue scheduling, or extensive playlist/channel management.
- Intel support.

## 2. Platform and design decisions

### 2.1 Deployment target

Set the deployment target to **macOS 26.0** and build with the macOS 26 SDK (Xcode 26 or later).

This is intentional, not an accidental minimum. Penguin's design direction includes Liquid Glass, introduced with macOS 26. SwiftUI is an appropriate framework for adopting the new system design. Do not lower the deployment target to macOS 13 or add compatibility branches for older releases.

Use system controls and materials by default. Apply Liquid Glass to appropriate control surfaces, navigation, and actions; do not place glass behind every content region. Keep download information, progress, and text legible and visually calm. Prefer standard SwiftUI components and system behavior over hand-built imitations of system controls.

### 2.2 Architecture

- Native SwiftUI app using `MenuBarExtra`.
- Apple Silicon only (`arm64`) for the initial release.
- Swift Package Manager project.
- `build.sh` assembles the `.app` bundle from the Swift package build output and resources.
- Keep the download engine isolated behind a small service layer so UI state does not depend on yt-dlp output details.
- Use a dedicated process/runner abstraction for subprocess launch, output parsing, cancellation, and test doubles.
- Store user preferences and recent-download metadata in an app-specific Application Support location. Do not store cookies or authentication secrets in history or logs.

Suggested source layout (adjust names to the actual package as implementation evolves):

```text
Penguin/
├── Package.swift
├── Sources/
│   └── Penguin/
│       ├── App/
│       ├── UI/
│       ├── Models/
│       ├── Services/
│       │   ├── DependencyManager.swift
│       │   ├── DownloadManager.swift
│       │   ├── DownloadProcess.swift
│       │   ├── ProgressParser.swift
│       │   ├── CookieManager.swift
│       │   └── HistoryStore.swift
│       └── Resources/
│           └── extract_cookies.py
├── Tests/
│   └── PenguinTests/
├── build.sh
├── README.md
└── PLAN.md
```

The Python helper must be included in the built app as a Swift Package resource (for example, through a declared resource bundle) and located at runtime through `Bundle.module` or the appropriate bundle API. Do not assume the current working directory or a source-tree-relative path exists in a packaged app.

## 3. Runtime dependencies and discovery

### 3.1 Bundled dependencies and user overrides

Penguin ships compatible, pinned builds of `yt-dlp` and `ffmpeg`/`ffprobe` inside the signed application bundle. A normal user should be able to install Penguin and start downloading without installing Homebrew, Python, or either dependency separately.

- Use the official standalone macOS release of yt-dlp where practical (the `yt-dlp_macos` executable is self-contained and avoids a separate Python runtime dependency).
- Include an Apple Silicon-compatible FFmpeg build that provides both `ffmpeg` and `ffprobe`. Prefer a reproducible build from source or a well-maintained, trusted distribution whose provenance, build configuration, and license are understood. Do not download arbitrary binaries at runtime.
- Pin dependency versions for each Penguin release and record their versions, source URLs, checksums, and relevant license/build information in the repository.
- Place the executables in a deliberate app-bundle location such as `Contents/Helpers` or a dedicated resources directory. Resolve them using bundle APIs; never assume the current working directory or a source-tree-relative path.
- Execute the bundled tools directly from the app bundle. Do not copy them into Application Support on first launch: keeping them in the signed bundle makes the app and its executable dependencies one release artifact and avoids a separate mutable-binary update mechanism.
- Update bundled dependencies as part of a Penguin app release. Do not silently self-update executable code independently of the signed app.

Penguin must also provide a manual escape hatch for users who want to use their own installations. In Settings, provide separate executable-path controls for:

- `yt-dlp`
- `ffmpeg` (and, where needed, the corresponding `ffprobe` executable)

Each control should support choosing a file through an open panel, displaying the active path and detected version, validating the selection, and resetting to **Automatic**. Do not require users to type paths, but allow direct text entry/paste as a convenience. Persist only the selected paths, not copies of the binaries.

Resolution behavior:

1. A valid explicit user override wins.
2. In **Automatic** mode, use Penguin's bundled executable.
3. If the bundled executable is unavailable or incompatible (for example, in a development build that omits it), search the current process `PATH` and sensible common locations, including `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, and other common user-managed install locations where practical.
4. If no valid executable is found, show a clear dependency error with the relevant Settings control.

Resolve and retain absolute executable URLs after validation. Check that the selected file exists, is executable, and can report a compatible version/architecture. Show the active version and path. Revalidate after the path changes and when the app updates. Do not silently fall back from an explicitly configured path to a different executable: explain the invalid override and let the user reset to Automatic.

Use the resolved yt-dlp executable as `Process.executableURL`. **Do not use yt-dlp's `--exec` option to select the yt-dlp executable**: `--exec` runs a command after a download. Pass arguments as a structured argument array; never build a shell command string or invoke a shell to interpolate user input.

When invoking yt-dlp, pass the resolved ffmpeg location using `--ffmpeg-location` with the binary or containing directory as appropriate. Ensure the selected `ffmpeg` and `ffprobe` belong to a compatible build and are treated as a pair when required.

### 3.2 Setup flow

- On first launch, validate the bundled dependencies and show their versions in the dependency/settings area. Do not require a separate install wizard when the bundled tools are healthy.
- If a user explicitly configures a custom path, validate it and explain any problem (missing file, non-executable file, incompatible architecture, failed version check, or missing `ffprobe`).
- If the app bundle is incomplete or a bundled tool fails validation, offer troubleshooting and allow the user to select a custom executable. Do not silently run a remote shell installer or request administrator privileges.
- Re-run validation after the user changes a path or after a Penguin update.
- Downloads that do not require ffmpeg should not be blocked solely because ffmpeg is unavailable. Explain which features require it (for example, merging separate streams or audio extraction).
- Homebrew-installed tools remain supported through automatic discovery or manual path selection, but Homebrew is optional and is never installed or managed by Penguin.

## 4. Download behavior

### 4.1 Input and validation

- Accept a single URL in the first MVP. Keep the internal model capable of multiple jobs, but do not imply that pasted multi-URL input is supported until implemented.
- Trim surrounding whitespace and validate that the input is a supported URL with a scheme and host.
- Handle malformed URLs, unsupported schemes, short links, redirects, and URLs containing query parameters without crashing.
- Do not assume every URL is a single video. Use yt-dlp metadata probing to determine whether the URL resolves to a single item, playlist, channel, or another collection.
- Pass the URL as one process argument. Never interpolate it into a shell command.
- Local file paths are out of scope for the initial release.

### 4.2 Playlist and channel policy

Do not infer playlist or channel behavior from URL string patterns alone. Use yt-dlp's metadata/flat-playlist probing to determine what the URL represents.

For the first release:

- Single videos proceed directly to format selection and download.
- If the URL resolves to a playlist or channel/collection, show a confirmation step with the detected item count when available.
- Do not begin an unbounded channel or collection download without explicit confirmation.
- If the item count is unknown or the collection is potentially unbounded, require the user to choose a finite limit or cancel.
- Make the meaning of any limit explicit (maximum number of entries, not a promise that every entry is available).
- Handle private, unavailable, deleted, and region-restricted entries as per-entry failures where yt-dlp can continue; summarize partial success.
- Do not silently convert a collection URL into an unexpectedly large download.

If reliable probing cannot establish the collection size or type, present a cautious confirmation rather than assuming it is a single video.

### 4.3 Video formats and quality

Offer a small set of understandable choices (for example: Best available, 1080p, 720p, and lower resolutions where useful) rather than exposing raw format syntax in the primary UI.

Construct and test format selectors so a requested maximum height is respected by **every** fallback branch. A selector such as:

```text
bv*[height<=1080]+ba/b
```

is not sufficient for a strict 1080p maximum because the final `/b` fallback can select a higher-resolution combined format. Use a constrained fallback, such as:

```text
bv*[height<=1080]+ba/b[height<=1080]
```

and verify behavior against representative extractor metadata, including cases where no matching format exists. If no format satisfies the requested cap, show a clear failure or offer an explicit “Best available” choice; do not silently exceed the selected maximum.

For Best available, allow yt-dlp to choose the best compatible format. Use `--merge-output-format mp4` only as a merge preference. It does not guarantee every source can be converted losslessly or that every download will be MP4. Do not rename a file to `.mp4` unless the resulting container is actually MP4. Surface the actual final extension/container.

### 4.4 Audio mode

- Use yt-dlp's audio extraction options and ffmpeg for conversion.
- Offer a small set of common output formats/quality settings.
- Explain that conversion requires ffmpeg.
- Do not promise a particular codec/quality when the source does not contain it; distinguish source quality from conversion bitrate.
- Verify the resulting file and extension before reporting success.

### 4.5 Output location and naming

- Provide a configurable destination folder; choose a sensible default such as the user's Downloads folder.
- Ensure the destination exists and is writable before starting.
- Avoid overwriting existing files. Use a predictable template that includes the media ID where possible, for example `%(title)s [%(id)s].%(ext)s`.
- Use yt-dlp's actual output path/after-move information rather than reconstructing the final path from the title.
- Handle invalid filename characters, duplicate names, disk-full conditions, permission errors, and disconnected/removable destination volumes.
- Remove or report incomplete `.part` files according to a deliberate cleanup policy. Never delete unrelated user files.
- Show an “Open in Finder” action only when the final file exists.

## 5. Cookies and authentication

### 5.1 Default behavior

The default cookie mode is **None**. Public downloads must work without Yab, a browser profile, or a cookie file.

Cookie support is optional and only used when the user chooses it or configures it. Explain that cookies represent the user's authenticated browser session and should only be used for content they are authorized to access.

### 5.2 Supported cookie modes

Implement in this order:

1. **None** — no cookie arguments.
2. **Manual cookie file** — user selects a Netscape-format cookies file through a file picker. Validate readability and format as far as practical; let the user replace or clear the file.
3. **Native browser extraction** — use yt-dlp's supported `--cookies-from-browser` option for supported browsers. Present only browsers yt-dlp actually supports on the bundled/current version; do not claim that every browser is supported.
4. **Yab** — optional integration through the Python helper for users who use Yab.

Yab must not be a prerequisite for first-run use or ordinary public downloads.

### 5.3 Yab helper

- Keep Yab integration isolated behind `CookieManager`.
- Package the helper as a SwiftPM resource and resolve it from the app bundle.
- Invoke Python with a resolved executable and argument array, not a shell command string.
- Treat yt-dlp's private/internal browser-settings APIs (including `_get_chromium_based_browser_settings`, if still required) as unstable implementation details. Isolate the dependency, document the supported yt-dlp version range, and add compatibility tests against the minimum supported and current versions.
- Detect missing Yab, Python, unsupported versions, inaccessible profiles, locked keychains, and unavailable browser spaces as distinct setup errors.
- Do not assume a browser session exists or can be validated before contacting the target site. A successful cookie extraction only proves that extraction succeeded; it does not prove the target website will accept the session.
- Separate pre-download cookie extraction errors from authentication/authorization failures reported by yt-dlp during a download.
- For the initial release, support one explicitly selected/default Yab space only. Multi-space selection and management are deferred; do not describe them as required MVP functionality.

### 5.4 Cookie security and lifecycle

- Never log cookie contents, authentication headers, or secrets.
- If a temporary cookie file is required, create a unique file with owner-only permissions (`0600`) in an appropriate temporary location.
- Delete temporary cookie files after success, failure, and cancellation. Also perform cautious cleanup of Penguin-owned abandoned temporary files at startup.
- Do not persist extracted cookies in preferences, history, crash reports, or diagnostic logs.
- Keep manual cookie-file paths as user preferences only; never copy the file into the app's data directory unless the user explicitly asks.
- Explain that cookies can expire or be revoked and that the user may need to sign in again in their browser.

## 6. Download process and state management

### 6.1 Process execution

Use `Process` with:

- `executableURL` set to the absolute yt-dlp executable URL.
- `arguments` as an array of individual arguments.
- An explicitly constructed environment that includes the required executable paths.
- Separate stdout and stderr pipes.
- Concurrent draining of both pipes to avoid deadlocks when either pipe fills.
- A lifecycle owner that retains the process and pipe readers until termination.

Do not launch through `/bin/sh`, `zsh`, or `bash`. Do not concatenate arguments into a shell string.

### 6.2 Progress reporting

Do not rely exclusively on matching a human-readable `[download] NN.N%` line. yt-dlp output can change, and progress output is not guaranteed to have one fixed format.

- Use `--newline` and a deliberate `--progress-template` for machine-oriented progress records.
- Parse progress separately from informational messages and errors.
- Treat progress as optional: some extractors, metadata probes, post-processing steps, or live streams may not provide a normal percentage.
- Represent unknown progress honestly (indeterminate state) rather than showing a fabricated percentage.
- Parse and display speed, ETA, and downloaded/total size only when available.
- Track post-processing separately from byte transfer so the UI does not appear stuck at 100%.

### 6.3 State model

Model each job with an explicit state, such as:

- `queued`
- `probing`
- `downloading`
- `processing`
- `completed`
- `failed`
- `cancelling`
- `cancelled`

Keep process state, progress, final output URL, timestamps, and a sanitized user-facing error on the job. Use stable job IDs. Ensure state transitions are serialized and cannot accidentally mark a cancelled or failed job as completed.

### 6.4 Queue behavior

- Run one download process at a time in the initial release.
- Users can add jobs while another job is running. The active download must not disable submission of the next job.
- Display the active job and queued jobs separately or in a clearly ordered list.
- Support removing a queued job and cancelling the active job.
- A failed job must not prevent the next queued job from starting.
- Define what happens when the app quits: do not imply background continuation if the process is terminated. On next launch, mark interrupted jobs appropriately; do not automatically retry without user consent.
- Closing the menu-bar popover must not cancel the active process.
- Cancellation must terminate the yt-dlp process and any child process group used for ffmpeg/post-processing, then clean up Penguin-owned temporary cookie files.
- Do not start a second process while the prior process is still terminating.

### 6.5 History

Persist a bounded recent-download history containing only necessary metadata, such as title, source host, final path, media ID, mode, completion date, and outcome.

- Do not persist cookies, raw command lines containing secrets, or full diagnostic output.
- Handle deleted/moved files gracefully.
- Provide clear-history behavior and a reasonable retention limit.
- History must not be presented as a media library or imply that files remain available.

## 7. User interface

### 7.1 Main menu-bar experience

Use a compact hierarchy:

1. URL entry and primary download action.
2. Current download with progress/status and cancel action.
3. Queue with queued-job count and remove actions.
4. Recent downloads.
5. Settings/help entry points.

Allow submission of another URL while a job is running. Keep the menu-bar item and popover useful when there is no active job, when a job is queued, and when a job fails.

### 7.2 Visual design

- Follow macOS 26 conventions and use Liquid Glass selectively for controls and interactive surfaces.
- Let content remain the visual focus; avoid glass panels behind every section.
- Respect light/dark appearance, Reduce Transparency, and other relevant accessibility settings.
- Ensure contrast and legibility over translucent backgrounds.
- Use native controls, standard menu behavior, keyboard navigation, VoiceOver labels, and sensible focus order.
- Avoid relying on color alone to communicate state.
- Provide clear empty, loading, success, failure, and indeterminate-progress states.

### 7.3 Notifications

- Request notification permission contextually, when the user enables notifications or when a completion notification is first useful.
- If permission is denied, downloads must continue normally and the in-app status remains authoritative.
- Notify on completion/failure only when appropriate; avoid noisy notifications for every playlist entry.
- Do not claim a notification was delivered if the system denied permission.

### 7.4 Settings

Include settings for:

- Download destination.
- Video/audio defaults and quality.
- Cookie mode and its associated configuration.
- Optional completion notifications.
- yt-dlp and ffmpeg executable paths, versions, and re-detection.
- Yab integration status when selected.

## 8. Errors, diagnostics, and resilience

Map common failures to actionable, non-technical messages while retaining useful technical detail for troubleshooting.

At minimum, distinguish:

- Invalid or unsupported URL.
- Missing yt-dlp or ffmpeg.
- Executable not runnable or incompatible version.
- Metadata/probe failure.
- No format matching the selected quality.
- Network interruption, rate limiting, and remote server errors.
- Cookie extraction failure.
- Website authentication/session rejection.
- Private, unavailable, deleted, or restricted media.
- Disk full, destination unavailable, and permission denied.
- ffmpeg merge/conversion failure.
- Cancellation and unexpected process termination.

Show a concise explanation and a useful next step where possible. Provide an optional diagnostics view or export with bounded, rotating logs. Sanitize URLs where they may contain tokens, and never include cookie contents, authentication headers, or secrets. Do not automatically retry errors that could repeat a large download or trigger rate limits; any retry action should be explicit.

## 9. Build, signing, and distribution

### 9.1 App assembly

`build.sh` should:

- Build the release configuration for `arm64` with the macOS 26 deployment target.
- Assemble a correctly structured `.app` bundle.
- Include required SwiftPM resources, app icon, `Info.plist`, and helper scripts.
- Set bundle identifier, version, build number, minimum system version, and appropriate privacy usage strings if any are needed.
- Verify the app bundle contains the expected executable and resources.

### 9.2 Signing and notarization

The bundled command-line tools are executable nested code and must be included in the release signing/notarization process.

- Sign the bundled `yt-dlp`, `ffmpeg`, `ffprobe`, and any other executable helpers with the appropriate Developer ID identity and hardened-runtime settings where applicable.
- Sign nested code deliberately from the inside out, then sign the containing app. Do not use `codesign --deep` as the signing strategy.
- Keep the bundled executables inside the signed app bundle and execute them from there. Avoid modifying the bundle after signing or copying unsigned replacement binaries into it.
- Verify each helper's signature and architecture as part of the release build, then verify the final app's signature and notarization status.
- Include the required third-party license notices and comply with the exact FFmpeg build's license obligations. FFmpeg's licensing depends on the enabled components and build configuration; document the actual configuration rather than assuming every build has the same license.
- If dependencies are ever downloaded or updated independently after installation, treat that as a separate security-sensitive update system: verify trusted provenance and cryptographic integrity before execution, and design signing/notarization and license compliance for those update artifacts. This is out of scope for the initial release.

For public distribution:

- Sign with a **Developer ID Application** certificate.
- Enable Hardened Runtime and use a secure timestamp.
- Sign nested code deliberately in the correct order. Do not use `codesign --deep` as the signing strategy; identify and sign nested executable code/resources explicitly.
- Notarize the distributable with Apple's notary service, wait for acceptance, and staple the ticket where applicable.
- Verify signatures and notarization status on the final artifact.
- Test the downloaded artifact on a clean macOS 26 Apple Silicon machine, including Gatekeeper launch behavior.
- Do not tell users to disable Gatekeeper or remove quarantine as the normal installation path.

For local development, ad-hoc signing may be used where appropriate, but clearly distinguish development builds from release builds.

## 10. Testing strategy

Use unit tests for deterministic logic and integration tests with a fake yt-dlp executable. Avoid requiring real websites or personal browser profiles for the normal test suite.

### Unit tests

- URL normalization and validation.
- Format-selector generation, including strict maximum-height fallbacks.
- Argument construction and correct use of `Process.executableURL`.
- Executable discovery across PATH and common install locations.
- Progress-template parsing, missing fields, malformed lines, and indeterminate progress.
- Job state transitions and queue ordering.
- Final output path handling and collision-safe templates.
- Error classification and log redaction.
- Cookie temporary-file permissions and cleanup.

### Integration and manual tests

- Public single-video download with cookie mode set to None.
- Manual cookie file selection, replacement, clearing, malformed file, and unreadable file.
- Native browser extraction where supported.
- Yab missing, Python missing, keychain locked, profile unavailable, and incompatible yt-dlp internal API.
- Expired/rejected cookies versus cookie-extraction failure.
- Single video, playlist, channel/collection, unknown item count, and finite item limit.
- Multiple formats, no matching quality, and actual output container/extension.
- Audio extraction with and without ffmpeg.
- Network interruption, rate limiting, remote errors, and partial playlist failure.
- Cancel active job, remove queued job, close popover during download, and quit/relaunch during download.
- Disk full, permission denied, destination folder removed, and removable volume disconnected.
- ffmpeg failure and post-processing delay.
- Notifications allowed and denied.
- Light/dark appearance, Liquid Glass surfaces, Reduce Transparency, VoiceOver, and keyboard navigation.
- Signed/notarized release installed on a clean supported Mac.

## 11. Implementation phases

### Phase 1 — Foundation and bundled dependencies

- Create the Swift package and app bundle build script.
- Set macOS 26.0 deployment target and `arm64` architecture.
- Establish the menu-bar UI and app lifecycle.
- Define job, settings, and history models.
- Add pinned yt-dlp and FFmpeg/ffprobe binaries to the app bundle and validate them at runtime.
- Implement automatic bundled-tool selection, fallback discovery, and separate user-configurable executable overrides.
- Sign nested helper executables as part of release assembly.

**Exit criteria:** the app launches as a menu-bar app on macOS 26; bundled dependency status is accurate and actionable; custom executable paths can be selected, validated, and reset to Automatic.

### Phase 2 — Basic download vertical slice

- Implement one URL, cookie mode None, Best available video.
- Launch yt-dlp using `Process.executableURL` and argument arrays.
- Drain stdout/stderr concurrently.
- Report progress and post-processing state.
- Verify final output path and file existence.
- Surface useful errors.

**Exit criteria:** a public single-video download completes reliably without Yab or cookies.

### Phase 3 — Queue and history

- Allow enqueueing while a job is active.
- Add serial queue processing, remove queued job, and cancel active job.
- Ensure popover closure does not affect work.
- Persist bounded history and recover interrupted jobs on relaunch.

**Exit criteria:** a failed/cancelled job does not corrupt the queue or block subsequent jobs.

### Phase 4 — Format and audio controls

- Add quality presets with tested strict height limits.
- Add audio extraction and output format choices.
- Add ffmpeg validation and truthful output-container reporting.
- Add destination selection and collision-safe naming.

**Exit criteria:** selected constraints are respected, and the app reports the actual output file correctly.

### Phase 5 — Cookie support

- Add manual cookie-file support.
- Add supported native browser extraction.
- Add optional Yab integration with one selected/default space.
- Add secure temporary-file lifecycle and error separation.

**Exit criteria:** public downloads work with no cookies; each cookie mode fails safely and explains its own setup/authentication errors.

### Phase 6 — Collection handling and polish

- Add metadata-based playlist/channel detection and explicit confirmation.
- Add finite item limits and partial-failure summaries.
- Complete Liquid Glass design, accessibility, settings, and notifications.
- Add diagnostics and resilience testing.

**Exit criteria:** collection URLs cannot accidentally trigger unbounded downloads; primary UI states are understandable and accessible.

### Phase 7 — Release engineering

- Finalize README, versioning, app icon, and release packaging.
- Implement Developer ID signing, Hardened Runtime, notarization, and stapling.
- Test the downloaded release on a clean Mac.

**Exit criteria:** a signed, notarized Apple Silicon release launches normally under Gatekeeper on macOS 26 or later.

## 12. Release acceptance checklist

- [ ] macOS 26.0+ and Apple Silicon requirements are explicit.
- [ ] Public single-video downloads work with cookie mode None.
- [ ] yt-dlp is launched through its absolute executable URL; `--exec` is not misused.
- [ ] Bundled yt-dlp and ffmpeg/ffprobe are signed, version-pinned, and validated.
- [ ] Settings provides separate manual path overrides for yt-dlp and ffmpeg/ffprobe, with an Automatic reset.
- [ ] ffmpeg is discovered and passed using `--ffmpeg-location`.
- [ ] Dependency setup works without Homebrew or a separately installed Python runtime.
- [ ] Homebrew-installed tools remain usable through discovery or manual path overrides; Penguin never installs Homebrew.
- [ ] Queue accepts new jobs while a download is running.
- [ ] Active cancellation, queued removal, popover closure, and app quit have defined behavior.
- [ ] Progress parsing handles missing/unknown progress and post-processing.
- [ ] Strict quality caps apply to all selector fallback branches.
- [ ] Output extension/container and final path are verified, not guessed.
- [ ] Playlist/channel downloads require explicit confirmation and finite limits where needed.
- [ ] Cookie modes are optional; secrets are never logged or persisted.
- [ ] Yab is optional, single-space for MVP, and isolated from unstable yt-dlp internals.
- [ ] Errors are actionable and diagnostics are sanitized.
- [ ] Tests cover core state, process, format, cookie, and filesystem failure paths.
- [ ] Liquid Glass use is selective, legible, and accessible.
