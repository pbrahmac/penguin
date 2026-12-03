# Penguin — Handoff

This file is kept current so another agent (or person) can take over at any time.
Read this first, then `PROGRESS.md`, then the relevant section of `PLAN.md`.

## Current state

- Branch: `deepseek-implementation` (based on `main`, which contains only `README.md` and `PLAN.md`).
- Phase: 0 — environment survey and spikes just started.
- Build state: no Swift package yet.
- Known machine constraints:
  - macOS 27.2.1, Xcode 27.2, Swift 6.4.2, macOS 27.2 SDK (targets macOS 26.0+).
  - **No code-signing identity** (`security find-identity` reports 0). Builds are unsigned/ad-hoc only.
  - Homebrew `yt-dlp` 2026.11.23, `ffmpeg` 9.1, `ffprobe`, `deno` 2.9.8 are installed and available for spikes.
  - Yab is installed (`/Applications/yab.app`, `~/Library/Application Support/Yab`), so the Yab cookie spike is possible locally.
  - Network access works (GitHub reachable).

## Decisions made with the user

1. **Third-party binaries:** commit `Tools/manifest.json`, download/verification scripts and `.gitignore` the actual payload. Fetch locally so the app can be self-contained for testing.
2. **Signing:** stop at unsigned/ad-hoc builds. Document the Developer ID/notarization pipeline but do not attempt it.
3. **Scope:** build the full app (Phases 0–7 as far as possible); document anything externally limited (notarization, appcast hosting, clean-Mac test).
4. **Testing:** real, small, public/CC downloads are allowed for validation.
5. **Git:** commit per phase, split into smaller feature commits when a phase is large.

## How to build / test

(Filled in as the project takes shape — see `PROGRESS.md` for the latest commands.)

## Things to watch out for

- `yt-dlp` flags marked `[VERIFY]` in `PLAN.md` were checked against the pinned version; results are recorded in `docs/yt-dlp-flags.md`.
- Progress records are nonce-authenticated. Never parse unprefixed yt-dlp lines as machine records.
- All partial files must stay inside Penguin's Caches temp directory; cancellation deletes them immediately.
- Do not log or persist cookie values or authentication headers.

## Next steps

See `PROGRESS.md` and the "Next steps" section at the bottom (kept up to date).
