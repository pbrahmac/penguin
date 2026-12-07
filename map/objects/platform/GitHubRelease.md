---
type: object
cluster: platform
universe: live
status: verified
entity: Sources/PenguinCore/Services/GitHubReleaseClient.swift
date: 2026-12-06
branch: 831e7ba
---

# GitHub release check

Product: "Check Now for unsigned builds". Code: `GitHubReleaseClient` with
`ReleaseVersion` comparison.

## Why this shape

The public repository is the update channel for ad-hoc builds that cannot use a
Sparkle feed. The client decodes only the fields Penguin needs, ignores
prereleases, and finds the first DMG asset so the app can link to a download
without a hosted appcast.

## Shape

- Release model and fields: `Sources/PenguinCore/Services/GitHubReleaseClient.swift:4`, `:28`, `:37`
- First DMG asset: `:62`
- Client and endpoint: `:69`, `:102`
- Version comparison: `Sources/PenguinCore/Models/ReleaseVersion.swift`
- Consumer: `Sources/Penguin/App/UpdateController.swift:119`
- Visibility decision: `_shared/decisions.md` row 6

Citations: `Sources/PenguinCore/Services/GitHubReleaseClient.swift:4,62,102`

## Connected to

- **owns:** the decoded latest public release
- **owned-by:** [UpdateController](../app/UpdateController.md)
- **joins:** public repository visibility, `_tools/tag-release.sh`, release notes
- **looks-like-but-is-not:** Sparkle appcast — that needs a feed URL and EdDSA key

## If you change this

- **Hits:** [UpdateController](../app/UpdateController.md), version comparison tests, release asset naming, public-visibility decision
- **Does not hit:** [DownloadManager](../app/DownloadManager.md), [ToolResolution](ToolResolution.md), the signing pipeline

## Surfaces

| Surface | Role |
|---|---|
| `UpdateController` | calls the API and compares versions |
| Settings / popover | show the available version and link |

## See

- Source: `Sources/PenguinCore/Services/GitHubReleaseClient.swift`
