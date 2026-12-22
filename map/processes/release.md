---
type: process
status: verified
consumes:
  - ../objects/platform/ToolResolution.md
  - ../objects/app/UpdateController.md
produces: []
date: 2026-12-07
branch: feature/sparkle-updates
---

# release

Pinned tools and Swift output become a signed .app, a DMG, a signed Sparkle
appcast, and a tagged GitHub release.

## Input → Movement → Output

Input: a version, `Tools/manifest.json`, the Sparkle EdDSA key in the login
Keychain, and the built Swift package.
Movement: fetch/verify tools → `build.sh` assemble and ad-hoc sign → verify the
bundle → make the DMG → zip the app and sign the appcast → tag → publish with
`--latest`. Output: `dist/Penguin.app`, a checksummed DMG, a signed
`appcast.xml` plus update zip, and `vX.Y.Z` plus the moving `latest` tag.

## Why this shape

A release must be reproducible and verifiable before it is published: the
manifest pins checksums, `_tools/verify-bundle.sh` checks architecture and
signature, and the moving `latest` tag is what Check Now relies on. Sparkle
verifies updates with the EdDSA key instead of Apple's signature, so the private
key stays in the Keychain and the public key is committed in `build.sh`.

## Steps

1. `./_tools/fetch-tools.sh`, then `./_tools/verify-tools.sh` — see `_tools/CONTEXT.md`
2. `./build.sh` assembles `dist/Penguin.app` and runs `_tools/verify-bundle.sh`
3. `./_tools/make-dmg.sh` builds the drag-to-Applications image and SHA-256
4. `./_tools/make-update-archive.sh` zips the app; `SPARKLE_BIN=… DOWNLOAD_URL_PREFIX=… _tools/make-appcast.sh dist/sparkle` signs the appcast
5. `./_tools/tag-release.sh <version>` pushes `vX.Y.Z` and force-moves `latest`
6. Publish the GitHub release as Latest with the DMG, zip, and appcast — `_shared/releasing.md`
7. Developer ID, notarization and Gatekeeper are externally limited — `_shared/signing.md`, `_shared/environment.md`

## If you change this

- **Hits:** [ToolResolution](../objects/platform/ToolResolution.md), [UpdateController](../objects/app/UpdateController.md), `_tools/CONTEXT.md`, workflows, notices, [GitHubRelease](../objects/platform/GitHubRelease.md), decision 6 and 9 in `_shared/decisions.md`
- **Does not hit:** [download](download.md), [cookie-extraction](cookie-extraction.md), [Store](../objects/platform/Store.md)

## Surfaces

| Surface | Role |
|---|---|
| `build.sh` / `_tools/` | run the steps |
| GitHub Actions | scheduled bump; cuts the release automatically when green and `SPARKLE_PRIVATE_KEY` is set, else opens a PR |
| GitHub Releases | published artifacts, including the Sparkle appcast |

## See

- Objects: [ToolResolution](../objects/platform/ToolResolution.md), [UpdateController](../objects/app/UpdateController.md)
- Source: `build.sh`, `_tools/CONTEXT.md`, `_shared/releasing.md`
