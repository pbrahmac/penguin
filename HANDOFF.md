# Penguin — Handoff

This file is kept current so another agent (or person) can take over at any
time. Read this first, then `PROGRESS.md`, then the relevant section of
`PLAN.md`.

## Current state

- Branch: `main` (the implementation branch was merged in PR #1).
- Repository visibility: **public**.
- Released: `v0.1.2`, marked **Latest** on GitHub. The moving `latest` git tag
  points at the same commit as the newest `vX.Y.Z` tag.
- **Check Now** compares the app version with
  `https://api.github.com/repos/pbrahmac/penguin/releases/latest` when Sparkle
  has no feed. It reports the new version and opens the DMG. Automatic checks
  run at launch and once a day; an update also changes the menu-bar icon, shows
  a popover banner, and can post one notification per version. Sparkle remains
  the path for signed in-app installation.
- Unfinished downloads keep their partial files in the per-job temp directory
  for 7 days, so **Retry** resumes instead of restarting. Settings › Downloads
  can clear them manually, and transient network failures get one automatic
  retry after 20 seconds.
- Phases 0–6 are implemented and tested; Phase 7 is implemented except for
  operations that need a Developer ID certificate, a hosted appcast, or a clean
  second Mac.
- `swift build` passes. `swift test` passes 67 tests in 15 suites.
- `./build.sh` produces `dist/Penguin.app` and verifies the bundle.
- `./scripts/make-dmg.sh` produces a drag-to-Applications disk image and
  verifies the mounted app.
- The Dock icon is the same white SF Symbol bird as the menu bar, on the teal
  gradient.
- The real-download canary passes against a Creative Commons archive.org item.

## Machine constraints

- macOS 27.2.1, Xcode 27.2, Swift 6.4.2, macOS 27.2 SDK (deployment target 26.0).
- **No code-signing identity.** Development builds are ad-hoc signed, but the
  app-level seal is valid: the PyInstaller onedir lives in
  `Contents/Resources/Tools` (sealed as data) and every nested Mach-O is signed.
  Developer ID, notarization, and clean-Mac Gatekeeper remain untested. See
  `docs/signing.md`.
- Network access works; the pinned tools and Sparkle are fetched from GitHub.
- Yab is installed. The cookie reader was verified against the live Yab
  database with its Keychain key; a fresh “Always Allow” prompt was not clicked
  by an agent.

## Decisions made with the user

1. **Third-party binaries:** commit `Tools/manifest.json` and scripts; ignore the
   payload with `.gitignore`; fetch locally with `scripts/fetch-tools.sh`.
2. **Signing:** stop at unsigned/ad-hoc builds. Document the Developer ID and
   notarization pipeline, but do not attempt it without a certificate.
3. **Scope:** build the full app; document everything externally limited.
4. **Testing:** real, small, public/Creative Commons downloads are allowed.
5. **Git:** commit per phase, split into feature commits when a phase is large.
6. **Repository visibility:** public, so unsigned builds can check GitHub
   releases anonymously. Making it private again breaks **Check Now** unless a
   Sparkle appcast is configured.

## How to build, test, and run

```bash
./scripts/fetch-tools.sh          # one-time: download pinned yt-dlp/ffmpeg/ffprobe/deno
swift build                       # debug build
swift test                        # 66 fixture/fake-toolchain/unit tests, no network
./build.sh                        # release app in dist/Penguin.app
open dist/Penguin.app             # menu-bar app

# Opt-in real-network canary (bundled tools, archive.org CC video)
PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary

# Check for a new yt-dlp and update the manifest
scripts/bump-yt-dlp.sh            # dry run
scripts/bump-yt-dlp.sh --apply    # writes, fetches, tests, canaries

# Release packaging
scripts/make-dmg.sh               # dist/Penguin-<version>.dmg + SHA-256
scripts/tag-release.sh 0.1.1      # v0.1.1 plus the moving `latest` tag
```

## Important invariants

- `DownloadManager` is the single owner of queue and process state. Views only
  mirror `ManagerSnapshot` and call manager methods.
- Progress records are nonce-authenticated (`<nonce>dl|pp|path`). Never parse an
  unprefixed yt-dlp line as a machine record.
- Downloads are atomic: partial files stay inside the per-job temp directory and
  are never written to the destination. They are kept on cancel/failure/quit so
  a retry can resume, and are removed after completion or 7 days without
  activity. The destination only sees verified files.
- Cookie values never enter logs, history, or persisted queue state.
- Collection items are separate child jobs with their own temp directories and
  a parent aggregate job.
- Format selection applies the height cap to every fallback branch.
- `JobState.canTransition(to:)` is the authority on legal transitions; do not
  assign `state` directly outside `DownloadManager`.

## Phase 7 state

- Sparkle 2.10.1 is a SwiftPM dependency, linked into the app, copied to
  `Contents/Frameworks`, and signed. `UpdateController` starts only when
  `SUFeedURL` and `SUPublicEDKey` are non-empty; development builds show that
  no feed is configured.
- `build.sh` substitutes `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_ED_KEY` into
  `Info.plist`.
- `scripts/make-appcast.sh` expects Sparkle's `generate_appcast` in
  `SPARKLE_BIN` or on `PATH`.
- `scripts/sign-and-notarize.sh` is the release pipeline. It now seals the app;
  the remaining steps need a Developer ID certificate and are untested here
  (see `docs/signing.md`).
- CI workflows: `.github/workflows/ci.yml` and `bump-yt-dlp.yml`.

## Recommended next steps

1. Generate `Sources/Penguin/Resources/Localizable.xcstrings` and migrate
   interpolated strings to `String(localized:)`.
2. When certificates/accounts exist: run the Developer ID pipeline, notarize,
   staple, test Gatekeeper on a clean Mac, and confirm a Sparkle update from a
   previous version.
3. When a fresh Yab session is available: click “Always Allow” once and confirm
   the prompt does not return on the next launch of the same build.
4. Optional: run `scripts/build-ffmpeg.sh` and switch the manifest to the LGPL
   build for a public release.

## Useful files

- `PLAN.md` — full specification.
- `README.md` — product behavior and scope.
- `PROGRESS.md` — phase checklist and verification snapshot.
- `docs/signing.md` — development signature, release pipeline, notarization.
- `docs/releasing.md` — disk image, tags, GitHub release, and `latest` process.
- `docs/yt-dlp-flags.md`, `docs/yab-cookies.md`, `docs/ffmpeg-build.md` — spikes.
- `Sources/PenguinCore/Services/DownloadManager.swift` — queue/probe/download.
- `Sources/Penguin/App/AppState.swift` — UI projection and actions.
- `Tests/PenguinCoreTests/ManagerIntegrationTests.swift` — fake toolchain harness.
