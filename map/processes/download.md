---
type: process
status: verified
consumes:
  - ../objects/app/AppState.md
  - ../objects/engine/ProbeService.md
  - ../objects/platform/ToolResolution.md
produces:
  - ../objects/app/Job.md
  - ../objects/platform/PartialRecovery.md
date: 2026-12-06
branch: 831e7ba
---

# download

A pasted URL becomes a verified file in the destination folder, with a history
entry — never a half-written file.

## Input → Movement → Output

Input: a URL and settings from [AppState](../objects/app/AppState.md). Movement:
probe → preview/confirm → enqueue → serial run in a temp directory → parse tagged
progress → verify output and move it. Output: a `Job` in a terminal state, a
file in the destination, a history entry, and either removed or retained partials.

## Why this shape

The obvious shortcut — write straight to the destination and update progress
from any stdout line — would leave half-files and let stale output move a job
forward. Each gate (probe, confirmation, nonce, containment check) exists to
make that impossible.

## Steps

1. Paste or clipboard suggestion calls `submitURL` — `Sources/Penguin/App/AppState.swift:178`
2. Probe before enqueue — `Sources/PenguinCore/Services/DownloadManager.swift:1162`
3. Collections require confirmation and a finite limit — `:412`
4. Enqueue and run serially — `:670`, `:676`, `:704`
5. Mint a nonce per run and parse only tagged records — `:911-912`; `Sources/PenguinCore/Engine/ProgressParser.swift:72`
6. Keep partials on failure, remove them after the verified move — `:1072-1074`, `:1092-1093`
7. Persist queue and history — `:1582`, `:1278`

## If you change this

- **Hits:** [Job](../objects/app/Job.md), [ProcessRunner](../objects/engine/ProcessRunner.md), [ProgressParser](../objects/engine/ProgressParser.md), [CookiePipeline](../objects/platform/CookiePipeline.md), [PartialRecovery](../objects/platform/PartialRecovery.md), fixtures and canary tests
- **Does not hit:** [release](release.md), [update-check](update-check.md) — they run outside the download loop

## Surfaces

| Surface | Role |
|---|---|
| Popover UI | input, preview, confirmation, progress |
| `DownloadManager` | owns the whole movement |
| Fake yt-dlp tests | exercise it without network |

## See

- Objects: [AppState](../objects/app/AppState.md), [DownloadManager](../objects/app/DownloadManager.md)
- Source: `Sources/PenguinCore/Services/DownloadManager.swift`
