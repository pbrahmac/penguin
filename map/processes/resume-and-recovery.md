---
type: process
status: verified
consumes:
  - ../objects/platform/PartialRecovery.md
  - ../objects/app/Job.md
produces: []
date: 2026-12-06
branch: 831e7ba
---

# resume-and-recovery

An interrupted or failed download is restarted from its partial file rather
than from zero, and abandoned state is swept away.

## Input → Movement → Output

Input: a persisted queue plus per-job temp directories and PID records.
Movement: at launch, mark interrupted jobs and sweep orphan process groups; on
failure, keep the partial and optionally retry once; on Retry, reuse the same
temp directory; after a verified move, delete the partials; on a timer, flush
partials older than 7 days. Output: a job that continues, or removed state.

## Why this shape

Deleting a partial on failure would make Retry a lie; never deleting one would
leak disk. Reusing the directory name is what lets yt-dlp `--continue` find the
bytes. The sweep is separate because a crashed process leaves no manager to
clean up after itself.

## Steps

1. Recover interrupted queue at startup — `Sources/PenguinCore/Services/DownloadManager.swift:190-194`
2. Keep partials on quit/cancel/failure — `:655`, `:1092-1093`
3. Reuse temp directory on retry — `:1327-1328`; one automatic retry at `:1328-1353`
4. Sweep orphan groups and unknown directories — `Sources/PenguinCore/Services/OrphanSweeper.swift:49`, `:77`
5. Flush expired partials — `Sources/PenguinCore/Services/PartialDownloads.swift:60`, `Sources/PenguinCore/Services/DownloadManager.swift:1517`
6. Remove partials only after the verified move — `Sources/PenguinCore/Services/DownloadManager.swift:1072-1074`

## If you change this

- **Hits:** [DownloadManager](../objects/app/DownloadManager.md), [Job](../objects/app/Job.md), [ProcessRunner](../objects/engine/ProcessRunner.md), `PenguinPaths`, settings Clear, partial tests
- **Does not hit:** [release](release.md), [Store](../objects/platform/Store.md) JSON format, [CookiePipeline](../objects/platform/CookiePipeline.md)

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | owns the movement |
| Settings | shows totals and Clear action |
| `OrphanSweeper` | startup cleanup |

## See

- Objects: [PartialRecovery](../objects/platform/PartialRecovery.md)
- Source: `Sources/PenguinCore/Services/PartialDownloads.swift`
