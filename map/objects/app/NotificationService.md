---
type: object
cluster: app
universe: live
status: verified
entity: Sources/Penguin/App/NotificationService.swift
date: 2026-12-07
branch: feature/menu-bar-progress
---

# NotificationService

Product: "the alert when a download ends, and what it can do". Code:
`NotificationService`, the UserNotifications wrapper that registers the
completion/failure categories and routes their buttons back to `AppState`.

## Why this shape

A notification that only says "done" makes you go find the file yourself. The
categories carry the actions that make sense for each outcome: reveal or open a
finished file, retry a failure. Actions run in the app's delegate, so they reuse
the same `AppState` methods as the popover instead of a second code path. The
service is also a no-op outside a real `.app`, because a bare SwiftPM
executable has no notification center.

## Shape

- Class and category/action identifiers: `Sources/Penguin/App/NotificationService.swift:8`, `:11`
- Category registration: `:26-44`
- Authorization state and request: `:46-83`
- Posting with category and job/path payload: `:85-110`
- Foreground presentation and action routing: `:112-132`

## Connected to

- **owns:** notification categories, authorization state, action response parsing
- **owned-by:** app lifecycle (`AppState.open`)
- **joins:** [AppState](AppState.md), `FinishedJob`, history/output paths, Settings notifications toggle
- **looks-like-but-is-not:** the in-app notice banner — that is `AppState.notice`, always authoritative even when notifications are denied

## If you change this

- **Hits:** notification actions, `AppState.handleNotificationAction`, completion and failure copy, Settings authorization UI
- **Does not hit:** download engine, queue persistence, update checks

## Surfaces

| Surface | Role |
|---|---|
| macOS Notification Center | renders the banner and its buttons |
| `AppState` | receives the routed action |
| `FinishedJob` | supplies title, outcome, job ID, output path |

## See

- Source: `Sources/Penguin/App/NotificationService.swift`
