---
type: process
status: verified
consumes:
  - ../objects/app/UpdateController.md
  - ../objects/platform/GitHubRelease.md
produces: []
date: 2026-12-06
branch: 831e7ba
---

# update-check

At launch and once a day, Penguin learns whether a newer release exists and
makes it visible without interrupting a download.

## Input → Movement → Output

Input: `SUFeedURL` / `SUPublicEDKey` from Info.plist and the GitHub repository
key. Movement: use Sparkle if the feed is configured; otherwise call the public
Releases API, compare versions, and defer while a job is active. Output: a
changed menu-bar icon, a popover banner, a Settings status, and at most one
notification per new version.

## Why this shape

Unsigned builds cannot use a signed Sparkle feed, and site breakage is often
fixed by a newer bundled yt-dlp. Checking anonymously against GitHub keeps Check
Now useful; deferring during a download and capping notifications prevent noise.

## Steps

1. Configure: feed/key guard, else GitHub fallback — `Sources/Penguin/App/UpdateController.swift:49-55`
2. Interactive Check Now — `:93`; defer while active — `:111`
3. Call the Releases API — `:119`, `Sources/PenguinCore/Services/GitHubReleaseClient.swift:102`
4. Compare versions — `Sources/PenguinCore/Models/ReleaseVersion.swift`
5. Periodic daily check — `Sources/Penguin/App/UpdateController.swift:181`
6. Announce and open the DMG — `:170`, `:103`

## If you change this

- **Hits:** [UpdateController](../objects/app/UpdateController.md), [GitHubRelease](../objects/platform/GitHubRelease.md), Settings UI, menu-bar icon state, notifications, repository visibility decision
- **Does not hit:** [download](download.md), [release](release.md), [CookiePipeline](../objects/platform/CookiePipeline.md)

## Surfaces

| Surface | Role |
|---|---|
| Settings / popover | status and Download link |
| Menu-bar icon | changed state |
| Notification service | one alert per version |

## See

- Objects: [UpdateController](../objects/app/UpdateController.md)
- Source: `Sources/Penguin/App/UpdateController.swift`
