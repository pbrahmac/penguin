---
type: process
status: verified
consumes:
  - ../objects/platform/ToolResolution.md
produces: []
date: 2026-12-06
branch: 831e7ba
---

# release

Pinned tools and Swift output become a signed .app, a DMG, and a tagged GitHub
release.

## Input → Movement → Output

Input: a version, `Tools/manifest.json`, and the built Swift package.
Movement: fetch/verify tools → `build.sh` assemble and ad-hoc sign → verify the
bundle → make the DMG → tag → publish with `--latest`. Output: `dist/Penguin.app`,
a checksummed DMG, and `vX.Y.Z` plus the moving `latest` tag.

## Why this shape

A release must be reproducible and verifiable before it is published: the
manifest pins checksums, `_tools/verify-bundle.sh` checks architecture and signature,
and the moving `latest` tag is what the unsigned app's Check Now relies on.

## Steps

1. `./_tools/fetch-tools.sh`, then `./_tools/verify-tools.sh` — see `_tools/CONTEXT.md`
2. `./build.sh` assembles `dist/Penguin.app` and runs `_tools/verify-bundle.sh`
3. `./_tools/make-dmg.sh` builds the drag-to-Applications image and SHA-256
4. `./_tools/tag-release.sh <version>` pushes `vX.Y.Z` and force-moves `latest`
5. Publish the GitHub release as Latest — `_shared/releasing.md`
6. Developer ID, notarization and Gatekeeper are externally limited — `_shared/signing.md`, `_shared/environment.md`

## If you change this

- **Hits:** [ToolResolution](../objects/platform/ToolResolution.md), `_tools/CONTEXT.md`, workflows, notices, [GitHubRelease](../objects/platform/GitHubRelease.md), decision 6 in `_shared/decisions.md`
- **Does not hit:** [download](download.md), [cookie-extraction](cookie-extraction.md), [Store](../objects/platform/Store.md)

## Surfaces

| Surface | Role |
|---|---|
| `build.sh` / `_tools/` | run the steps |
| GitHub Actions | scheduled bump and CI |
| GitHub Releases | published artifact |

## See

- Objects: [ToolResolution](../objects/platform/ToolResolution.md)
- Source: `build.sh`, `_tools/CONTEXT.md`
