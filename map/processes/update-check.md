---
type: process
status: verified
consumes:
  - ../objects/app/UpdateController.md
  - ../objects/platform/GitHubRelease.md
produces: []
date: 2026-12-07
branch: feature/sparkle-updates
---

# update-check

At launch and once a day, Penguin learns whether a newer release exists, makes
it visible without interrupting a download, and (when configured) installs it
through Sparkle.

## Input → Movement → Output

Input: `SUFeedURL` / `SUPublicEDKey` from Info.plist, the Sparkle Keychain key
at release time, and the GitHub repository key. Movement: use Sparkle if the
feed is configured; otherwise call the public Releases API, compare versions,
and defer while a job is active. Output: a changed menu-bar icon, a popover
banner, a Settings status, at most one notification per new version, and for
Sparkle either a prompt or a background download that installs on quit.

## Why this shape

The feed is an EdDSA-signed appcast, so an update cannot be forged even though
the app is ad-hoc signed. Site breakage is often fixed by a newer bundled
yt-dlp, so the GitHub fallback keeps Check Now useful when no feed exists.
Deferring during a download and capping notifications prevent noise and lost
work.

## Steps

1. Configure: feed/key guard, else GitHub fallback — `Sources/Penguin/App/UpdateController.swift:40-60`
2. Sparkle start, automatic checks, automatic downloads policy — `:67-74`
3. Interactive Check Now — `:104`; defer while active — `:122`
4. GitHub fallback: call the Releases API — `:130`, `Sources/PenguinCore/Services/GitHubReleaseClient.swift:102`
5. Compare versions — `Sources/PenguinCore/Models/ReleaseVersion.swift`
6. Periodic daily check — `Sources/Penguin/App/UpdateController.swift:192`
7. Postpone install until the queue is idle — `:258-272`
8. Announce and open the DMG in the fallback path — `:181`, `:114`

## If you change this

- **Hits:** [UpdateController](../objects/app/UpdateController.md), [GitHubRelease](../objects/platform/GitHubRelease.md), Settings UI, menu-bar icon state, notifications, repository visibility decision, `_shared/releasing.md`
- **Does not hit:** [download](download.md), [release](release.md), [CookiePipeline](../objects/platform/CookiePipeline.md)

## Surfaces

| Surface | Role |
|---|---|
| Settings / popover | status, Check Now, Download link, automatic install |
| Menu-bar icon | changed state |
| Notification service | one alert per version |
| Sparkle appcast | signed feed hosted on GitHub Releases |

## See

- Objects: [UpdateController](../objects/app/UpdateController.md)
- Source: `Sources/Penguin/App/UpdateController.swift`
