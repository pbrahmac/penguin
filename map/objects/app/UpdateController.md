---
type: object
cluster: app
universe: live
status: verified
entity: Sources/Penguin/App/UpdateController.swift
date: 2026-12-06
branch: 831e7ba
---

# UpdateController

Product: "Check Now" and the update banner. Code: `UpdateController`, which
uses Sparkle when a feed exists and GitHub Releases otherwise.

## Why this shape

Development builds are unsigned and have no appcast, so a feed-only check would
never report anything. The GitHub fallback keeps updates visible without a
certificate. Checks are deferred while a download is active so a banner cannot
interrupt a job, and at most one notification is posted per new version.

## Shape

- Class and state: `Sources/Penguin/App/UpdateController.swift:12`, `:15-17`
- Feed/key guard and fallback: `:49-55`
- Manual check: `:93`; deferral hook: `:111`
- GitHub check: `:119`; periodic check: `:181`
- Repository key from Info.plist: `:216`

Citations: `Sources/Penguin/App/UpdateController.swift:49,93,119`

## Connected to

- **owns:** update status, available version, one-per-version notice state
- **owned-by:** app lifecycle and `AppState`
- **joins:** [GitHubRelease](../platform/GitHubRelease.md), Settings UI, menu-bar icon state, `NotificationService`
- **looks-like-but-is-not:** Sparkle's `SUUpdater` — only used when a feed and EdDSA key are configured

## If you change this

- **Hits:** [GitHubRelease](../platform/GitHubRelease.md), Settings row, popover banner, menu-bar icon, notification preference, release visibility decision
- **Does not hit:** [DownloadManager](DownloadManager.md), the DMG build, signing pipeline — it only reports a published release

## Surfaces

| Surface | Role |
|---|---|
| Settings / popover | reads status, calls `checkForUpdates()` |
| `GitHubReleaseClient` | supplies the latest release |
| Notification service | posts the once-per-version alert |

## See

- Source: `Sources/Penguin/App/UpdateController.swift`
