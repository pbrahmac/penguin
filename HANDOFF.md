# Penguin — Handoff

This file is kept current so another agent (or person) can take over at any
time. Read this first, then `PROGRESS.md`, then the relevant section of
`PLAN.md`.

## Current state

- Branch: `deepseek-implementation` (based on `main`).
- Phases 0–6 are implemented and tested; Phase 7 is implemented except for
  operations that need a Developer ID certificate, a hosted appcast, or a clean
  second Mac.
- `swift build` passes. `swift test` passes 58 tests in 13 suites.
- `./build.sh` produces `dist/Penguin.app` and verifies the bundle.
- The real-download canary passes against a Creative Commons archive.org item.

## Machine constraints

- macOS 27.2.1, Xcode 27.2, Swift 6.4.2, macOS 27.2 SDK (deployment target 26.0).
- **No code-signing identity.** Development builds are ad-hoc signed. The
  app-level seal is omitted because codesign cannot seal PyInstaller's onedir
  tree. See `docs/signing.md` for the exact failure and the three release
  options.
- Network access works; the pinned tools and Sparkle are fetched from GitHub.
- Yab is installed, but a live Keychain read was intentionally not triggered.

## Decisions made with the user

1. **Third-party binaries:** commit `Tools/manifest.json` and scripts; ignore the
   payload with `.gitignore`; fetch locally with `scripts/fetch-tools.sh`.
2. **Signing:** stop at unsigned/ad-hoc builds. Document the Developer ID and
   notarization pipeline, but do not attempt it without a certificate.
3. **Scope:** build the full app; document everything externally limited.
4. **Testing:** real, small, public/Creative Commons downloads are allowed.
5. **Git:** commit per phase, split into feature commits when a phase is large.

## How to build, test, and run

```bash
./scripts/fetch-tools.sh          # one-time: download pinned yt-dlp/ffmpeg/ffprobe/deno
swift build                       # debug build
swift test                        # 58 fixture/fake-toolchain/unit tests, no network
./build.sh                        # release app in dist/Penguin.app
open dist/Penguin.app             # menu-bar app

# Opt-in real-network canary (bundled tools, archive.org CC video)
PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary

# Check for a new yt-dlp and update the manifest
scripts/bump-yt-dlp.sh            # dry run
scripts/bump-yt-dlp.sh --apply    # writes, fetches, tests, canaries
```

## Important invariants

- `DownloadManager` is the single owner of queue and process state. Views only
  mirror `ManagerSnapshot` and call manager methods.
- Progress records are nonce-authenticated (`<nonce>dl|pp|path`). Never parse an
  unprefixed yt-dlp line as a machine record.
- Downloads are atomic: partial files stay inside the per-job temp directory and
  are deleted on cancel/failure/quit. The destination only sees verified files.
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
- `scripts/sign-and-notarize.sh` is the release pipeline. It will stop at the
  app-level seal until the onedir packaging is changed (see `docs/signing.md`).
- CI workflows: `.github/workflows/ci.yml` and `bump-yt-dlp.yml`.

## Recommended next steps

1. Generate `Sources/Penguin/Resources/Localizable.xcstrings` and migrate
   interpolated strings to `String(localized:)`.
2. Choose a public-release helper packaging (zipped onedir is the recommended
   route) and re-run the Developer ID pipeline.
3. When certificates/accounts exist: notarize, staple, test Gatekeeper on a
   clean Mac, and confirm a Sparkle update from a previous version.
4. When a real Yab session is available: verify the Keychain prompt wording and
   a signed-in Chromium-space cookie read.
5. Optional: add `scripts/build-ffmpeg.sh` for the LGPL-only FFmpeg build and
   switch the manifest for a public release.

## Useful files

- `PLAN.md` — full specification.
- `README.md` — product behavior and scope.
- `PROGRESS.md` — phase checklist and verification snapshot.
- `docs/signing.md` — signing limitation, release options, notarization steps.
- `docs/yt-dlp-flags.md`, `docs/yab-cookies.md`, `docs/ffmpeg-build.md` — spikes.
- `Sources/PenguinCore/Services/DownloadManager.swift` — queue/probe/download.
- `Sources/Penguin/App/AppState.swift` — UI projection and actions.
- `Tests/PenguinCoreTests/ManagerIntegrationTests.swift` — fake toolchain harness.
