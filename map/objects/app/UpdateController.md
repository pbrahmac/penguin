---
type: object
cluster: app
universe: live
status: verified
entity: Sources/Penguin/App/UpdateController.swift
date: 2026-12-07
branch: feature/sparkle-updates
---

# UpdateController

Product: "Check Now", the update banner, and self-installing updates. Code:
`UpdateController`, which uses Sparkle when a signed appcast is configured and
GitHub Releases otherwise.

## Why this shape

Development builds may have no appcast, so a feed-only check would never report
anything; the GitHub fallback keeps updates visible. Once a feed and public key
exist, Sparkle owns the check, download, EdDSA verification, and install, while
this object owns Penguin's policy: defer the install while a download runs, and
keep automatic installation off unless the person turns it on. Checks are
deferred while a download is active so a banner cannot interrupt a job, and at
most one notification is posted per new version.

## Shape

- Class and state: `Sources/Penguin/App/UpdateController.swift:12`, `:15-17`
- Configure with the install policy: `:40`; feed/key guard and GitHub fallback: `:54-60`
- Automatic checks toggle: `:81`; automatic install toggle: `:99`
- Manual check: `:104`; deferral hook: `:122`
- GitHub check: `:130`; periodic check: `:192`
- Repository key from Info.plist: `:226`
- Postpone install during a download: `:258-272`

Citations: `Sources/Penguin/App/UpdateController.swift:40,81,99,130`

## Connected to

- **owns:** update status, available version, one-per-version notice state, install deferral
- **owned-by:** app lifecycle and `AppState`
- **joins:** [GitHubRelease](../platform/GitHubRelease.md), Settings UI, menu-bar icon state, `NotificationService`, `Settings.automaticallyInstallUpdates`
- **looks-like-but-is-not:** Sparkle's `SPUUpdater` — it does the install; this controller only configures it and applies Penguin's policy

## If you change this

- **Hits:** Settings update controls, `build.sh` Sparkle defaults, `_tools/make-appcast.sh`, `_shared/releasing.md`, update-check process, `Settings` decoding
- **Does not hit:** download engine, [download](../../processes/download.md), probe decoding

## Surfaces

| Surface | Role |
|---|---|
| Settings › General | Check Now, automatic checks, automatic install |
| Popover banner / menu-bar icon | update visibility |
| Sparkle appcast | signed release feed hosted with the release assets |
| `build.sh` | substitutes `SUFeedURL` and `SUPublicEDKey` into Info.plist |

## See

- Source: `Sources/Penguin/App/UpdateController.swift`
- Release steps: `_shared/releasing.md`
