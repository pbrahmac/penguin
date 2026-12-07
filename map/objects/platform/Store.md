---
type: object
cluster: platform
universe: live
status: verified
entity: Sources/PenguinCore/Services/Persistence/Store.swift
date: 2026-12-06
branch: 831e7ba
---

# Store

Product: "settings, queue and history survive a quit". Code: `Store`, a
single-writer persistence actor using versioned JSON.

## Why this shape

Atomic writes (temp file, fsync, rename, directory fsync) mean a crash cannot
leave a half-written queue. A corrupt file is moved aside and defaults are used,
so a bad upgrade does not stop the app from launching. No database is needed for
three small envelopes.

## Shape

- Actor and atomic-write note: `Sources/PenguinCore/Services/Persistence/Store.swift:24-27`
- Load paths: `:144`, `:150`, `:165`, `:180`
- Migration and corruption recovery: `:221`, `:238-244`
- Write with rename and directory fsync: `:257`, `:277-279`
- Envelopes: `SettingsEnvelope` (`Models/Settings.swift:109`), `QueueEnvelope` (`Models/Job.swift:347`), `HistoryEnvelope` (`Models/HistoryEntry.swift:101`)

Citations: `Sources/PenguinCore/Services/Persistence/Store.swift:24,221,277`

## Connected to

- **owns:** three JSON files in Application Support and their schema versions
- **owned-by:** [DownloadManager](../app/DownloadManager.md) and [AppState](../app/AppState.md)
- **joins:** [Job](../app/Job.md), `HistoryEntry`, settings UI
- **looks-like-but-is-not:** [PartialRecovery](PartialRecovery.md) — those are files in a temp directory, not persisted state

## If you change this

- **Hits:** migrations, queue and history models, settings defaults, corruption notice, tests
- **Does not hit:** cookie jars, partial downloads, bundle resources, cookies-by-invariant rule

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | writes queue and history |
| `AppState` | writes settings |
| Tests | exercise migrations and recovery |

## See

- Source: `Sources/PenguinCore/Services/Persistence/Store.swift`
