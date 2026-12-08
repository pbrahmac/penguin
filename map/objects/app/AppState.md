---
type: object
cluster: app
universe: live
status: verified
entity: Sources/Penguin/App/AppState.swift
date: 2026-12-07
branch: feature/clip-downloads
---

# AppState

Product: "what the popover shows". Code: `AppState`, the observable projection
of `ManagerSnapshot` plus the actions views call.

## Why this shape

The UI never edits manager state directly: it binds to a snapshot and sends
intents (`submitURL`, `confirmPreview`, `retry`). This keeps the invariant that
`DownloadManager` is the only writer, and lets settings, clipboard, file panels
and Keychain checks live in one place instead of in views.

## Shape

- Class and snapshot field: `Sources/Penguin/App/AppState.swift:12`, `:15`
- Observes the manager: `:136`
- Intent methods: `:178` submit, `:233` collection confirm, `:238` preview confirm with an optional clip, `:279` retry
- Settings mutation and tool overrides: `:319`, `:430`, `:451`
- Yab access and diagnostics: `:467`, `:500`
- Manifest notice path: `:558-562`

Citations: `Sources/Penguin/App/AppState.swift:12,136,178`

## Connected to

- **owns:** clipboard suggestion, pending confirmation state, tool/cookie UI state
- **owned-by:** the SwiftUI views in `Sources/Penguin/Views/`
- **joins:** [DownloadManager](../app/DownloadManager.md), [ToolResolution](../platform/ToolResolution.md), [CookiePipeline](../platform/CookiePipeline.md), [UpdateController](UpdateController.md)
- **looks-like-but-is-not:** `ManagerSnapshot` — that is data; AppState is the live object around it

## If you change this

- **Hits:** every view that binds through it, manager method signatures, settings UI
- **Does not hit:** engine internals, the JSON store format, the release pipeline

## Surfaces

| Surface | Role |
|---|---|
| `Sources/Penguin/Views/` | reads snapshot, calls actions |
| `DownloadManager` | emits events and snapshots |
| App delegate | wires lifecycle and notifications |

## See

- Source: `Sources/Penguin/App/AppState.swift`
