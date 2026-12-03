# Penguin — Implementation Progress

Branch: `deepseek-implementation`
Started: 2026-12-02
Plan: `PLAN.md` (revision 3)

Status legend: `[ ]` not started · `[~]` in progress · `[x]` done · `[!]` blocked/externally limited

## Ground rules

- Each phase is implemented, compiled, and tested before moving on.
- Commits are small and traceable; one or more per phase.
- Anything that cannot be verified on this machine is marked `[!]` and documented in `HANDOFF.md`.

## Phase 0 — Walking skeleton and risk spikes

- [ ] Create branch, progress tracking, handoff docs
- [ ] Pin and fetch yt-dlp (onedir), FFmpeg/ffprobe, Deno; record checksums in `Tools/manifest.json`
- [ ] Verify yt-dlp flags against pinned version (`--ignore-config`, `--no-plugin-dirs`, `--js-runtimes`, progress/print templates, `--paths`, `after_move`)
- [ ] Capture real output fixtures (probe JSON, progress, stderr corpus seeds)
- [ ] `posix_spawn` process-group runner spike (SIGINT→SIGTERM→SIGKILL)
- [ ] MenuBarExtra host spike (focus, paste, settings window, file panels)
- [ ] Yab cookie spike → `docs/yab-cookies.md`
- [ ] FFmpeg build/config decision → `docs/ffmpeg-build.md`
- [ ] Walking-skeleton app downloads a real video end to end

## Phase 1 — Foundation and bundled dependencies

- [ ] Swift package structure, `build.sh`, manifest verification scripts
- [ ] macOS 26 target, arm64, strict concurrency
- [ ] Menu-bar app lifecycle, single-instance guard, activation policy
- [ ] Persistence (versioned JSON, atomic writes, migrations, corruption recovery)
- [ ] Dependency resolution (bundled → override → discovery), environment isolation, validation
- [ ] Settings controls for executable paths
- [ ] Models (Job, Settings, HistoryEntry) + state transition table

## Phase 2 — Basic download vertical slice

- [ ] URL validation + clipboard suggestion
- [ ] Probe + preview + duplicate detection
- [ ] Runner baseline invocation, concurrent pipe draining, nonce progress
- [ ] Temp-directory download, after_move path, containment + existence checks
- [ ] Sleep assertion, classified errors

## Phase 3 — Queue, history, lifecycle

- [ ] Enqueue while active, serial processing, remove/cancel/retry
- [ ] Quit confirmation, interruption recovery, orphan sweep
- [ ] Bounded history + open in Finder

## Phase 4 — Format and audio controls

- [ ] Compatible/Best presets, strict height caps, available heights
- [ ] Audio formats, metadata/thumbnail embedding
- [ ] ffprobe reporting, QuickTime compatibility hint
- [ ] Destination selection, disk-space preflight, filename budget

## Phase 5 — Cookie support

- [ ] Manual cookie file with per-job copy
- [ ] Native browser extraction
- [ ] Yab Chromium reader (fixture-tested)
- [ ] Cookie temp-file lifecycle, domain filtering, error separation

## Phase 6 — Collections and polish

- [ ] Collection detection, bounded probing, confirmation, parent/child jobs
- [ ] Live/upcoming handling
- [ ] Full UI states, Liquid Glass, accessibility, notifications, proxy, diagnostics
- [ ] String Catalog

## Phase 7 — Release engineering

- [ ] Sparkle integration + appcast generation
- [ ] `scripts/bump-yt-dlp.sh` + canary tests
- [ ] Third-party notices, LICENSE, README updates, app icon
- [!] Developer ID signing / notarization / clean-Mac Gatekeeper test (no certificate on this machine)
