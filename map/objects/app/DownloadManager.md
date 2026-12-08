---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Services/DownloadManager.swift
date: 2026-12-07
branch: feature/clip-progress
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
- Recovers interrupted queue at startup: `:190`
- Enqueue rejects clips on collections; job carries the range: `:299-300`, `:317`
- Preview confirmation re-validates and clamps the chosen range: `:384-408`
- Serial run loop and per-job process: `:708`, `:932`
- Per-run nonce and parser: `:984-985`
- Post-probe clip re-validation and estimate: `:866-882`
- A detected collection drops the range: `:833-841`
- Clip runs start in the cutting stage; ffmpeg status updates become a fraction and ETA: `:954`, `:1179-1230`
- Finishing steps are named: `:1199`
- Retry and automatic retry preserve the range: `:609`, `:1442`
- Duplicate key includes exact clip equality: `:1661`, `:1676`
- Retry reuses the original temp directory: `:621`
- Partials survive failure/cancel/quit and are removed only after the verified move: `:1094-1122`, `:1153`
- Single transition gate: `:1517-1519`
- Persists queue and publishes snapshots: `:1701`, `:1714`
- `ManagerSnapshot` / `ManagerEvent` surface: `:5`, `:71`

Citations: `Sources/PenguinCore/Services/DownloadManager.swift:99,384,1179`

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
