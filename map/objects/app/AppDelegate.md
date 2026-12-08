---
type: object
cluster: app
universe: live
status: verified
entity: Sources/Penguin/App/AppDelegate.swift
date: 2026-12-07
branch: feature/url-scheme
---

# AppDelegate

Product: "one Penguin, and links that arrive from outside it". Code:
`AppDelegate`, the macOS lifecycle hook for launch, quit, and `penguin://`
delivery.

## Why this shape

A menu-bar app has two external entrances a view cannot own: the quit request
when a download is active, and a URL delivered by LaunchServices. Both live
here. The single-instance guard also belongs here, with one twist: a second copy
must not quit before it has seen whether a link launched it, or that link would
be dropped. So termination is decided in `applicationDidFinishLaunching`, after
`application(_:open:)` has had its chance, and a link received by a doomed copy
is forwarded to the running one.

## Shape

- Single-instance detection, deferred: `Sources/Penguin/App/AppDelegate.swift:12`
- Link delivery: `:29`; forwarding a link to the running copy: `:36-54`
- Accessory activation policy and the "no link, so quit" path: `:56`
- Quit confirmation: `:67`; duplicate copies never open the queue: `:69`
- Forwarded-link receiver: `:82`

## Connected to

- **owns:** duplicate-instance detection, link forwarding, quit confirmation
- **owned-by:** `PenguinApp` (`@NSApplicationDelegateAdaptor`)
- **joins:** [AppState](AppState.md), [URLScheme](URLScheme.md), `PenguinApp`
- **looks-like-but-is-not:** the single-instance *guard* is a policy, not a
  lock; the store and `DownloadManager` still assume one process owns the queue

## If you change this

- **Hits:** launch with a `penguin://` link, quitting during a download,
  activation policy when a review window closes, two-copy behaviour
- **Does not hit:** download engine, persistence format, update checks

## Surfaces

| Surface | Role |
|---|---|
| `applicationWillFinishLaunching` | starts listening for a forwarded link; records a running copy |
| `application(_:open:)` | hands `penguin://` URLs to `AppState` or forwards them |
| `applicationShouldTerminate` | asks before stopping active work |

## See

- Source: `Sources/Penguin/App/AppDelegate.swift`
