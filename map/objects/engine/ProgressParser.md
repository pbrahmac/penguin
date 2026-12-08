---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/ProgressParser.swift
date: 2026-12-07
branch: feature/clip-progress
---

# ProgressParser

Product: "progress you can trust". Code: `ProgressParser`, which accepts only
lines carrying this run's nonce and a known record tag, plus
`FFmpegProgressParser` for the ranged download's ffmpeg status lines.

## Why this shape

yt-dlp stdout is untrusted and mixed with human text. A nonce made fresh per run
(`Sources/PenguinCore/Services/DownloadManager.swift:984`) means a stale or forged line cannot be mistaken
for a machine record; an unprefixed line is never parsed as one. A ranged
download emits no incremental record, so the only live signal is ffmpeg's own
stderr (`frame=… time=… speed=… elapsed=…`); that is parsed separately and can
never be confused with a nonce record.

## Shape

- Parser and nonce: `Sources/PenguinCore/Engine/ProgressParser.swift:105-109`
- Prefix guard: `:116-117`
- `MachineRecord` variants: `:52`
- Download / post-process records: `:3`, `:40`
- `FFmpegProgress` and its parser: `:62`, `:76`, `:79`
- Nonce minted per run: `Sources/PenguinCore/Services/DownloadManager.swift:984-985`
- Templates that emit it: `Sources/PenguinCore/Engine/ArgumentBuilder.swift:44-46`

Citations: `Sources/PenguinCore/Engine/ProgressParser.swift:76,105,116`

## Connected to

- **owns:** decoded `MachineRecord` values and ffmpeg cut progress
- **owned-by:** `DownloadStreamState` in [DownloadManager](../app/DownloadManager.md)
- **joins:** [ArgumentBuilder](ArgumentBuilder.md), [ProcessRunner](ProcessRunner.md), progress fixtures, `ProgressSnapshot`
- **looks-like-but-is-not:** `ErrorClassifier` — that reads stderr text, not tagged JSON records

## If you change this

- **Hits:** [ArgumentBuilder](ArgumentBuilder.md) templates, `DownloadStreamState`, record fixtures, the nonce invariant in `_shared/invariants.md`, clip progress in the active card
- **Does not hit:** probe JSON, format selection, [ProcessRunner](ProcessRunner.md) itself

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | ingests records and cut progress |
| Views | read `ProgressSnapshot` |
| Fixture tests | decode recorded lines |

## See

- Source: `Sources/PenguinCore/Engine/ProgressParser.swift`
