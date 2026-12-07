---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/ProbeService.swift
date: 2026-12-06
branch: 831e7ba
---

# ProbeService

Product: "the preview before you download". Code: `ProbeService`, which runs
yt-dlp in dump-json mode and decodes a `ProbeResult`.

## Why this shape

Probing happens before a job becomes active, using the same argv discipline as a
download but a separate output collector. It also decides whether a link is a
collection, live, or a single video — the policy checks in the spec are based on
metadata, not URL guessing.

## Shape

- Actor and failure type: `Sources/PenguinCore/Engine/ProbeService.swift:11`, `:3`
- Output collector: `:100`
- JSON decode: `Sources/PenguinCore/Engine/ProbeJSON.swift:6`
- Result model: `Sources/PenguinCore/Models/ProbeResult.swift`
- Actual-file reporting: `Sources/PenguinCore/Engine/MediaInspector.swift:90`

Citations: `Sources/PenguinCore/Engine/ProbeService.swift:11,100`

## Connected to

- **owns:** the preview `ProbeResult` and collection/live classification
- **owned-by:** [DownloadManager](../app/DownloadManager.md)
- **joins:** [ArgumentBuilder](ArgumentBuilder.md), [ProcessRunner](ProcessRunner.md), preview and confirmation UI
- **looks-like-but-is-not:** [ProgressParser](ProgressParser.md) — that parses progress during a run, not metadata before one

## If you change this

- **Hits:** preview card, duplicate detection, collection confirmation, live/upcoming handling, probe fixtures
- **Does not hit:** [ProgressParser](ProgressParser.md), [PartialRecovery](../platform/PartialRecovery.md), the release pipeline

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | probes before enqueue |
| Views | show title, thumbnail, duration, size |
| Tests | decode recorded probe JSON |

## See

- Source: `Sources/PenguinCore/Engine/ProbeService.swift`
