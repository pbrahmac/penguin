---
type: object
cluster: platform
universe: live
status: verified
entity: Sources/PenguinCore/Services/PartialDownloads.swift
date: 2026-12-06
branch: 831e7ba
---

# Partial download recovery

Product: "Retry continues instead of restarting". Code: `PartialDownloadStore`
with `OrphanSweeper` and `OutputFileAvailability`.

## Why this shape

A partial file lives in the job's own temp directory and is never written to the
destination. Keeping it across cancel, failure and quit makes resume possible;
a 7-day expiry and an orphan sweep stop abandoned directories and process groups
from accumulating. The destination sees only a verified file.

## Shape

- Store and retention: `Sources/PenguinCore/Services/PartialDownloads.swift:19`, `:50`, `:60`, `:75`
- Orphan process groups and temp dirs: `Sources/PenguinCore/Services/OrphanSweeper.swift:22`, `:49`, `:65-68`, `:77`
- Output verification: `Sources/PenguinCore/Support/OutputFileAvailability.swift:9`
- Temp path convention: `Sources/PenguinCore/Support/PenguinPaths.swift:49`
- Manager lifecycle: `Sources/PenguinCore/Services/DownloadManager.swift:655` keep, `:1072-1074` remove after verified move, `:1327-1328` resume, `:1517` flush expired
- Settings Clear action: `Sources/Penguin/App/AppState.swift:339`

Citations: `Sources/PenguinCore/Services/PartialDownloads.swift:19,60`

## Connected to

- **owns:** per-job temp directories and their expiry
- **owned-by:** [DownloadManager](../app/DownloadManager.md)
- **joins:** [ProcessRunner](../engine/ProcessRunner.md) via orphan PID records, settings Clear action, retry path
- **looks-like-but-is-not:** [Store](Store.md) — JSON state, not download bytes

## If you change this

- **Hits:** [DownloadManager](../app/DownloadManager.md), `PenguinPaths`, retry tests, settings Clear, the atomicity invariant in `_shared/invariants.md`
- **Does not hit:** cookie jars, [Store](Store.md) envelopes, [GitHubRelease](GitHubRelease.md)

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | keeps, resumes, flushes partials |
| Settings | shows totals and clears them |
| `OrphanSweeper` | cleans up after a crash |

## See

- Source: `Sources/PenguinCore/Services/PartialDownloads.swift`
