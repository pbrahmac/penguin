---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Models/ClipRange.swift
date: 2026-12-07
branch: feature/clip-downloads
---

# Clip range

Product: "Clip downloads". Code: `ClipRange`, the fixed timestamp range, with
`ClipTime` for input parsing and canonical display.

## Why this shape

The preview accepts loose input (`ss`, `mm:ss`, `hh:mm:ss`, optional fraction)
but stores seconds. That one normalized value is the duplicate key, the yt-dlp
section argument, the filename token, and the progress/display text. Keeping
validation here rather than in the view means a restored or retried range is
re-checked against a fresh probe before it can reach the child process.

## Shape

- Parser and canonical formatter: `Sources/PenguinCore/Models/ClipRange.swift:9`, `:38`
- yt-dlp stamp and filename token: `:62`, `:74`
- `ClipRange`, display range and length: `:129`, `:140`, `:145`
- Filename suffix and section syntax: `:149`, `:153`
- Validation/clamping and preview resolution: `:158`, `:175`
- Exact equality is deliberate: a full download and two clips are three outputs (`:126-129`)
- CLI encoding: `Sources/PenguinCore/Engine/ArgumentBuilder.swift:57-62`

Citations: `Sources/PenguinCore/Models/ClipRange.swift:9,129,158`

## Connected to

- **owns:** timestamp syntax, range validation and clamping, filename token
- **owned-by:** `Job.clip` and `HistoryEntry.clip`
- **joins:** [ArgumentBuilder](../engine/ArgumentBuilder.md), [DownloadManager](DownloadManager.md), `ProbeResult` sizing, the preview card
- **looks-like-but-is-not:** `ProbeResult.duration` — that is the source of truth; `ProgressSnapshot` only displays a stage

## If you change this

- **Hits:** duplicate detection, proportional size estimate, filename budget, preview validation text, queue/history decoding
- **Does not hit:** probe JSON decoding, [ProcessRunner](../engine/ProcessRunner.md), collection aggregation

## Surfaces

| Surface | Role |
|---|---|
| Preview card | parses fields, shows length and estimate, disables Download when invalid |
| `DownloadManager` | clamps against the probe, fixes the range on the job, keys duplicates |
| `ArgumentBuilder` | emits `--download-sections` and the range filename suffix |
| History / queue | persists and renders the range |

## See

- Source: `Sources/PenguinCore/Models/ClipRange.swift`
