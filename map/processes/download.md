---
type: process
status: verified
consumes:
  - ../objects/app/AppState.md
  - ../objects/app/ClipRange.md
  - ../objects/engine/ProbeService.md
  - ../objects/platform/ToolResolution.md
produces:
  - ../objects/app/Job.md
  - ../objects/platform/PartialRecovery.md
date: 2026-12-07
branch: feature/clip-progress
---

# download

A pasted URL, clipboard suggestion, or `penguin://` link becomes a verified
file in the destination folder, with a history entry — never a half-written
file. When a clip is chosen, the delivered file is only that span.

## Input → Movement → Output

Input: a URL and settings from [AppState](../objects/app/AppState.md), plus an
optional timestamp range. Movement: probe → preview/confirm (with clip
validation) → enqueue → serial run in a temp directory → parse tagged progress →
verify output and move it. Output: a `Job` in a terminal state, a file in the
destination, a history entry carrying the range, and either removed or retained
partials.

## Why this shape

The obvious shortcut — write straight to the destination and update progress
from any stdout line — would leave half-files and let stale output move a job
forward. Each gate (probe, confirmation, nonce, containment check) exists to
make that impossible. A clip is confirmed and re-validated against the probe
before the run, because a range that no longer fits must fail visibly instead of
silently downloading the whole item.

## Steps

1. Paste, clipboard suggestion, or a `penguin://` link calls `submitURL` or `handleURLScheme` — `Sources/Penguin/App/AppState.swift:199`, `:258`
2. Probe before enqueue — `Sources/PenguinCore/Services/DownloadManager.swift:757`
3. Collections require confirmation and a finite limit — `:855`
4. Preview confirmation clamps an optional clip — `:384-397`; a later probe re-validates it — `:862-879`
5. Enqueue and run serially — `:289`, `:708`, `:714`
6. Mint a nonce per run and parse only tagged records — `:983-984`; `Sources/PenguinCore/Engine/ProgressParser.swift:72`
7. A clipped run starts in `cutting`; ffmpeg's own stderr status lines become a fraction and ETA, and the finishing steps are named — `Sources/PenguinCore/Services/DownloadManager.swift:954`, `:1179-1230`; `Sources/PenguinCore/Engine/ProgressParser.swift:76`
8. Keep partials on failure, remove them after the verified move — `:1164-1165`, `:1146`, `:620-621`
9. Persist queue and history — `:1661`, `:1351`

## If you change this

- **Hits:** [Job](../objects/app/Job.md), [ClipRange](../objects/app/ClipRange.md), [ArgumentBuilder](../objects/engine/ArgumentBuilder.md), [ProcessRunner](../objects/engine/ProcessRunner.md), [ProgressParser](../objects/engine/ProgressParser.md), [CookiePipeline](../objects/platform/CookiePipeline.md), [PartialRecovery](../objects/platform/PartialRecovery.md), fixtures and canary tests
- **Does not hit:** [release](release.md), [update-check](update-check.md) — they run outside the download loop

## Surfaces

| Surface | Role |
|---|---|
| Popover UI | input, preview with clip editor, confirmation, progress |
| `DownloadManager` | owns the whole movement |
| Fake yt-dlp tests | exercise it without network |

## See

- Objects: [AppState](../objects/app/AppState.md), [DownloadManager](../objects/app/DownloadManager.md), [ClipRange](../objects/app/ClipRange.md)
- Source: `Sources/PenguinCore/Services/DownloadManager.swift`
