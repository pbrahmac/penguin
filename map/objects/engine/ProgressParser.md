---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/ProgressParser.swift
date: 2026-12-06
branch: 831e7ba
---

# ProgressParser

Product: "progress you can trust". Code: `ProgressParser`, which accepts only
lines carrying this run's nonce and a known record tag.

## Why this shape

yt-dlp stdout is untrusted and mixed with human text. A nonce made fresh per run
(`Sources/PenguinCore/Services/DownloadManager.swift:911`) means a stale or forged line cannot be mistaken
for a machine record; an unprefixed line is never parsed as one.

## Shape

- Parser and nonce: `Sources/PenguinCore/Engine/ProgressParser.swift:61-65`
- Prefix guard: `:72-73`
- `MachineRecord` variants: `:52`
- Download / post-process records: `:3`, `:40`
- Nonce minted per run: `Sources/PenguinCore/Services/DownloadManager.swift:911-912`
- Templates that emit it: `Sources/PenguinCore/Engine/ArgumentBuilder.swift:44-46`

Citations: `Sources/PenguinCore/Engine/ProgressParser.swift:61,72`

## Connected to

- **owns:** decoded `MachineRecord` values
- **owned-by:** `DownloadStreamState` in [DownloadManager](../app/DownloadManager.md)
- **joins:** [ArgumentBuilder](ArgumentBuilder.md), progress fixtures, `ProgressSnapshot`
- **looks-like-but-is-not:** `ErrorClassifier` — that reads stderr text, not tagged JSON records

## If you change this

- **Hits:** [ArgumentBuilder](ArgumentBuilder.md) templates, `DownloadStreamState`, record fixtures, the nonce invariant in `_shared/invariants.md`
- **Does not hit:** probe JSON, format selection, [ProcessRunner](ProcessRunner.md) itself

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | ingests records |
| Views | read `ProgressSnapshot` |
| Fixture tests | decode recorded lines |

## See

- Source: `Sources/PenguinCore/Engine/ProgressParser.swift`
