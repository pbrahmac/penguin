---
type: object
cluster: app
universe: live
status: verified
entity: Sources/Penguin/App/AppState.swift
date: 2026-12-13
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
path into the manager. One presentation exception: an `auto=1` link with the
Settings opt-in enqueues silently (no review window) and is tracked in
`incomingLinkAutoStart` so `reconcileIncomingLink` can still surface a gate or
failure in the window; the manager, not AppState, enforces the opt-in. A
`destination=` folder is passed through to `enqueue` unchanged — the preview
card renders it from the job, so a non-auto link's consent covers it.

## Shape

- Class and snapshot field: `Sources/Penguin/App/AppState.swift:12`, `:15`
- Observes the manager: `:171`
- Menu-bar progress and accessibility: `:106`, `:127`
- Intent methods: `:270` submit, `:536` collection confirm, `:541` preview confirm with an optional clip, `:582` retry
- Notification actions: `:240`
- URL scheme: `:330` handle a link, `:382` accept (auto-start gate for the window), `:469` reconcile, `:365` clear the review window
- Settings mutation and tool overrides: `:622`, `:734`, `:755`
- Yab access and diagnostics: `:767`, `:771`, `:804`
- Windows: `:843` settings, `:847` history

Citations: `Sources/Penguin/App/AppState.swift:12,106,171,270`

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
