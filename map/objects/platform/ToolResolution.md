---
type: object
cluster: platform
universe: live
status: verified
entity: Sources/PenguinCore/Services/DependencyManager.swift
date: 2026-12-06
branch: 831e7ba
---

# Tool resolution

Product: "bundled tools, or your own". Code: `DependencyManager` producing
`ToolStatus` / `ResolvedTools` from `Tools/manifest.json`.

## Why this shape

Resolution order is bundled → explicit override → discovery, and every candidate
is validated as an executable of the right kind before use. A single resolver
keeps the build, the UI tool rows, and the yt-dlp invocation from disagreeing
about which binary is active.

## Shape

- Actor: `Sources/PenguinCore/Services/DependencyManager.swift:126`
- Resolution order: `:177`, `:221`, `:243`
- Validation and version reporting: `:261`, `:304`
- Resolution result: `Sources/PenguinCore/Engine/ResolvedTools.swift`
- Pinned manifest: `Tools/manifest.json`
- Manifest notice path: `Sources/Penguin/App/AppState.swift:558`

Citations: `Sources/PenguinCore/Services/DependencyManager.swift:126,177,261`

## Connected to

- **owns:** `ToolStatus` per kind and the active executable URLs
- **owned-by:** [AppState](../app/AppState.md) and [DownloadManager](../app/DownloadManager.md)
- **joins:** `ArgumentBuilder` (executable path), `build.sh`, `_tools/fetch-tools.sh`, `_tools/bump-yt-dlp.sh`, CI workflows
- **looks-like-but-is-not:** [ArgumentBuilder](../engine/ArgumentBuilder.md) — that decides arguments, not the binary

## If you change this

- **Hits:** [ArgumentBuilder](../engine/ArgumentBuilder.md), tool-override settings, `Tools/manifest.json`, build and bump scripts, CI, notices
- **Does not hit:** cookie decryption, format selection, progress parsing

## Surfaces

| Surface | Role |
|---|---|
| Settings | selects override or Automatic |
| `DownloadManager` | receives `ResolvedTools` |
| Build scripts | install and verify pinned binaries |

## See

- Source: `Sources/PenguinCore/Services/DependencyManager.swift`
