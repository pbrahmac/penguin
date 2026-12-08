---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Services/DownloadManager.swift
date: 2026-12-07
branch: feature/clip-downloads
---

# DownloadManager

Product: "the queue". Code: `DownloadManager`, the actor that solely owns queue
and process state.

## Why this shape

One owner keeps UI from mutating state behind the manager's back. Every state
change goes through `transition(_:to:)`, which guards on
`JobState.canTransition(to:)`; that table, not the caller, decides legality.
Partial files and cookies are also owned here, so a cancel/failure/quit can
keep a resumable job instead of leaving the destination half-written. Clip
validation is repeated here after every probe, so a range stored by an older
session cannot reach yt-dlp without a fresh duration check.

## Shape

- Actor declaration: `Sources/PenguinCore/Services/DownloadManager.swift:99`
- Owns the sweeper and partial store: `:107-108`
- Recovers interrupted queue at startup: `:190-194`
- Enqueue rejects clips on collections; job carries the range: `:295-299`, `:317`
- Preview confirmation re-validates and clamps the chosen range: `:384-397`
- Serial run loop and per-job process: `:708`, `:714`, `:1003`
- Per-run nonce and parser: `:977-978`
- Post-probe clip re-validation and estimate: `:862-879`
- A detected collection drops the range: `:832-840`
- Clip runs start in the indeterminate `cutting` stage: `:953-954`
- Estimate uses the clip fraction: `:1247`
- Retry and automatic retry preserve the range: `:620`, `:1442`
- Duplicate key includes exact clip equality: `:1620`, `:1626`, `:1638`
- Partials kept on failure/cancel/quit: `:1164-1165`
- Partials removed only after the verified move: `:1146`
- Retry reuses the original temp directory: `:620-621`
- Single transition gate: `:1477-1479`
- Persists queue and publishes snapshots: `:1661`, `:1674`
- `ManagerSnapshot` / `ManagerEvent` surface: `:5`, `:71`

Citations: `Sources/PenguinCore/Services/DownloadManager.swift:99,384,1614`

## Connected to

- **owns:** queue (`QueueEnvelope`), active run, `DownloadStreamState`, per-job temp directories, clip re-validation
- **owned-by:** nothing; it is the root service
- **joins:** [AppState](../app/AppState.md), [Job](../app/Job.md), [ClipRange](../app/ClipRange.md), [ArgumentBuilder](../engine/ArgumentBuilder.md), [ProcessRunner](../engine/ProcessRunner.md), [ProbeService](../engine/ProbeService.md), [CookiePipeline](../platform/CookiePipeline.md), [PartialRecovery](../platform/PartialRecovery.md), [Store](../platform/Store.md)
- **looks-like-but-is-not:** `AppState` — it mirrors snapshots and calls methods; it does not own state

## If you change this

- **Hits:** [Job](../app/Job.md) transition table, [ProgressParser](../engine/ProgressParser.md), [ProcessRunner](../engine/ProcessRunner.md), probe results, partial retention, history, clip duplicate key/estimates, [AppState](../app/AppState.md)
- **Does not hit:** SwiftUI views, theme, the DMG pipeline — they consume snapshots or build artifacts, not queue state

## Surfaces

| Surface | Role |
|---|---|
| Penguin UI (`AppState`) | calls methods, reads `ManagerSnapshot` |
| Tests | drive it through the fake yt-dlp toolchain |
| `Store` | receives queue and history writes |

## See

- Source: `Sources/PenguinCore/Services/DownloadManager.swift`
