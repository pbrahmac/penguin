---
type: object
cluster: app
universe: live
status: verified
entity: Sources/Penguin/App/AppState.swift
date: 2026-12-07
branch: main
---

# AppState

Product: "what the popover shows". Code: `AppState`, the observable projection
of `ManagerSnapshot` plus the actions views call.

## Why this shape

The UI never edits manager state directly: it binds to a snapshot and sends
intents (`submitURL`, `confirmPreview`, `retry`). This keeps the invariant that
`DownloadManager` is the only writer, and lets settings, clipboard, file panels
and Keychain checks live in one place instead of in views.

`penguin://` links enter through the same object (`handleURLScheme`), because
they are just another intent: parse, de-duplicate, enqueue, show a preview. The
link adds presentation state (the review window's error/status) but no second
path into the manager.

## Shape

- Class and snapshot field: `Sources/Penguin/App/AppState.swift:12`, `:15`
- Observes the manager: `:165`
- Menu-bar progress and accessibility: `:116`, `:121`
- Intent methods: `:257` submit, `:460` collection confirm, `:465` preview confirm with an optional clip, `:506` retry
- Notification actions: `:227`
- URL scheme: `:316` handle a link, `:350` clear the review window
- Settings mutation and tool overrides: `:546`, `:658`, `:679`
- Yab access and diagnostics: `:691`, `:695`, `:744`
- Windows: `:767` settings, `:771` history

Citations: `Sources/Penguin/App/AppState.swift:12,116,165,257`

## Connected to

- **owns:** clipboard suggestion, pending confirmation state, tool/cookie UI state, incoming-link review state
- **owned-by:** the SwiftUI views in `Sources/Penguin/Views/`
- **joins:** [DownloadManager](../app/DownloadManager.md), [ToolResolution](../platform/ToolResolution.md), [CookiePipeline](../platform/CookiePipeline.md), [UpdateController](UpdateController.md), [URLScheme](URLScheme.md), [AppDelegate](AppDelegate.md)
- **looks-like-but-is-not:** `ManagerSnapshot` — that is data; AppState is the live object around it

## If you change this

- **Hits:** every view that binds through it, manager method signatures, settings UI, the link review window
- **Does not hit:** engine internals, the JSON store format, the release pipeline

## Surfaces

| Surface | Role |
|---|---|
| `Sources/Penguin/Views/` | reads snapshot, calls actions |
| `DownloadManager` | emits events and snapshots |
| App delegate | wires lifecycle, notifications, and `penguin://` delivery |

## See

- Source: `Sources/Penguin/App/AppState.swift`
