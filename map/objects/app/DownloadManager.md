---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Services/DownloadManager.swift
date: 2026-12-06
branch: 831e7ba
---

# DownloadManager

Product: "the queue". Code: `DownloadManager`, the actor that solely owns queue
and process state.

## Why this shape

One owner keeps UI from mutating state behind the manager's back. Every state
change goes through `transition(_:to:)`, which guards on
`JobState.canTransition(to:)`; that table, not the caller, decides legality.
Partial files and cookies are also owned here, so a cancel/failure/quit can
keep a resumable job instead of leaving the destination half-written.

## Shape

- Actor declaration: `Sources/PenguinCore/Services/DownloadManager.swift:99`
- Owns the sweeper and partial store: `:107-108`
- Recovers interrupted queue at startup: `:190-194`
- Serial run loop and per-job process: `:676`, `:704`, `:863`
- Per-run nonce and parser: `:911-912`
- Partials removed only after the verified move: `:1072-1074`
- Kept on failure/cancel/quit for resume: `:655`, `:1092-1093`
- Retry reuses the original temp directory: `:1327-1328`
- Single transition gate: `:1402-1404`
- Persists queue and publishes snapshots: `:1582`, `:1595`
- `ManagerSnapshot` / `ManagerEvent` surface: `:5`, `:71`

Citations: `Sources/PenguinCore/Services/DownloadManager.swift:99,676,1402`

## Connected to

- **owns:** queue (`QueueEnvelope`), active run, `DownloadStreamState`, per-job temp directories
- **owned-by:** nothing; it is the root service
- **joins:** [AppState](../app/AppState.md), [Job](../app/Job.md), [ProcessRunner](../engine/ProcessRunner.md), [ProbeService](../engine/ProbeService.md), [CookiePipeline](../platform/CookiePipeline.md), [PartialRecovery](../platform/PartialRecovery.md), [Store](../platform/Store.md)
- **looks-like-but-is-not:** `AppState` — it mirrors snapshots and calls methods; it does not own state

## If you change this

- **Hits:** [Job](../app/Job.md) transition table, [ProgressParser](../engine/ProgressParser.md), [ProcessRunner](../engine/ProcessRunner.md), probe results, partial retention, history, [AppState](../app/AppState.md)
- **Does not hit:** SwiftUI views, theme, the DMG pipeline — they consume snapshots or build artifacts, not queue state

## Surfaces

| Surface | Role |
|---|---|
| Penguin UI (`AppState`) | calls methods, reads `ManagerSnapshot` |
| Tests | drive it through the fake yt-dlp toolchain |
| `Store` | receives queue and history writes |

## See

- Source: `Sources/PenguinCore/Services/DownloadManager.swift`
