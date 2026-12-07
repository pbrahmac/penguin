---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Models/Job.swift
date: 2026-12-06
branch: 831e7ba
---

# Job / JobState

Product: "a download in the queue". Code: `Job`, with `JobState.canTransition(to:)`
as the authority on legal state changes.

## Why this shape

A single transition table prevents views or recovery code from putting a job in
an impossible state. Collection items are separate child jobs with their own
temp directories and one aggregate parent, so a partial collection can be
retried without re-probing everything.

## Shape

- `JobState` and `JobKind`: `Sources/PenguinCore/Models/Job.swift:9`, `:3`
- Transition authority: `:53`
- Verified-output note: `:121`
- `CollectionPlan` and `PendingConfirmation`: `:128`, `:156`
- `Job`: `:164`; `QueueEnvelope`: `:347`
- Transitions are funneled through `DownloadManager`: `Sources/PenguinCore/Services/DownloadManager.swift:1402`

Citations: `Sources/PenguinCore/Models/Job.swift:9,53,164`

## Connected to

- **owns:** `ProgressSnapshot`, temp directory name, collection plan, pending confirmation
- **owned-by:** `QueueEnvelope` persisted by [Store](../platform/Store.md)
- **joins:** [DownloadManager](DownloadManager.md), [AppState](AppState.md), history entries
- **looks-like-but-is-not:** `HistoryEntry` — that is a finished record, not queue state

## If you change this

- **Hits:** transition guard in [DownloadManager](DownloadManager.md), every view that renders state, queue persistence/migrations, collection parent/child logic, history creation
- **Does not hit:** [ProcessRunner](../engine/ProcessRunner.md) signals, [FormatSelector](../engine/FormatSelector.md) presets

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | mutates state through `transition` |
| Views | read state and drive confirmation cards |
| `Store` | writes the queue envelope |

## See

- Source: `Sources/PenguinCore/Models/Job.swift`
