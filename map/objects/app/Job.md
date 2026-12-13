---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Models/Job.swift
date: 2026-12-13
branch: main
---

# Job / JobState

Product: "a download in the queue". Code: `Job`, with `JobState.canTransition(to:)`
as the authority on legal state changes.

## Why this shape

A single transition table prevents views or recovery code from putting a job in
an impossible state. Collection items are separate child jobs with their own
temp directories and one aggregate parent, so a partial collection can be
retried without re-probing everything. A clip range is copied onto the job, not
kept in the view, so retry and relaunch can recreate the same cut; it is fixed
once the run starts. A link-named download folder works the same way:
`destinationFolder` lives on the job (nil = Settings folder at download time)
so retries, auto-retries, and collection children inherit it.

## Shape

- `JobState` and `JobKind`: `Sources/PenguinCore/Models/Job.swift:9`, `:3`
- Transition authority: `:53`
- `cutting` stage: `:84`; it is indeterminate only while it has no fraction: `:119-121`
- `CollectionPlan` and `PendingConfirmation`: `:131`, `:159`
- `Job`: `:167`; `clip`: `:178`; `destinationFolder`: `:182` (resolved against Settings at `:304`); `QueueEnvelope`: `:373`
- Transitions are funneled through `DownloadManager`: `Sources/PenguinCore/Services/DownloadManager.swift:1477`

Citations: `Sources/PenguinCore/Models/Job.swift:9,53,167`

## Connected to

- **owns:** `ProgressSnapshot`, temp directory name, collection plan, pending confirmation, clip range, per-job destination folder
- **owned-by:** `QueueEnvelope` persisted by [Store](../platform/Store.md)
- **joins:** [DownloadManager](DownloadManager.md), [AppState](AppState.md), [ClipRange](ClipRange.md), history entries
- **looks-like-but-is-not:** `HistoryEntry` — that is a finished record, not queue state

## If you change this

- **Hits:** transition guard in [DownloadManager](DownloadManager.md), every view that renders state, queue persistence/migrations, collection parent/child logic, history creation, clip duplicate key and size estimate
- **Does not hit:** [ProcessRunner](../engine/ProcessRunner.md) signals, [FormatSelector](../engine/FormatSelector.md) presets

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | mutates state through `transition` |
| Views | read state and drive confirmation cards |
| `Store` | writes the queue envelope |

## See

- Source: `Sources/PenguinCore/Models/Job.swift`
