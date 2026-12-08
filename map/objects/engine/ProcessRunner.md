---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/ProcessRunner.swift
date: 2026-12-07
branch: feature/clip-progress
---

# ProcessRunner

Product: "the thing that runs yt-dlp". Code: `ProcessRunner`, an actor that
spawns into its own process group, drains both pipes, and escalates cancellation.

## Why this shape

Cancellation has to kill yt-dlp **and** its children; a plain `Process` kill
leaves helpers running and a blocked pipe can deadlock the reader. SIGINT first
gives yt-dlp a chance to flush a resumable partial, then SIGTERM/SIGKILL enforce
the stop. Lines are split on both LF and CR because ffmpeg reports ranged-cut
progress with carriage returns; without that, nothing would reach the parser
until the process ended.

## Shape

- Actor: `Sources/PenguinCore/Engine/ProcessRunner.swift:47`
- `posix_spawn` + process-group note: `:43`, `:231`, `:247`
- Cancellation escalation SIGINT → SIGTERM → SIGKILL: `:129-130`, `:145-152`
- File actions / working directory: `:209-231`
- Concurrent line draining, CR/LF terminators: `:274`, `:289-290`
- `ProcessSpec` / `ProcessEvent` / `ProcessExit`: `:4`, `:18`, `:23`

Citations: `Sources/PenguinCore/Engine/ProcessRunner.swift:47,129,290`

## Connected to

- **owns:** child process group, pipes, escalation timers
- **owned-by:** [DownloadManager](../app/DownloadManager.md) (and the probe path)
- **joins:** [ArgumentBuilder](ArgumentBuilder.md), probe collector, [ErrorClassifier](ErrorClassifier.md), fake-toolchain tests
- **looks-like-but-is-not:** `OrphanSweeper` — that kills *leftover* groups at startup, not a live job

## If you change this

- **Hits:** [ArgumentBuilder](ArgumentBuilder.md) invocation, cancellation in [DownloadManager](../app/DownloadManager.md), error classification, partial resumability, fake-toolchain tests
- **Does not hit:** [FormatSelector](FormatSelector.md), [ProgressParser](ProgressParser.md) — they produce or parse data, not processes

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` / `ProbeService` | launch processes |
| Tests | substitute fake yt-dlp |
| `OrphanSweeper` | cleans groups after a crash |

## See

- Source: `Sources/PenguinCore/Engine/ProcessRunner.swift`
