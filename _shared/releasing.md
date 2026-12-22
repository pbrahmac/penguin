# Releasing Penguin

Penguin ships as an unsigned, ad-hoc-signed app inside a drag-to-Applications
disk image. There is no Developer ID certificate on the build machine, so
releases are marked **Latest** on GitHub but documented as unsigned.

## 1. Bump the version

`build.sh` defaults to the current version:

```bash
VERSION=0.1.1
BUILD_NUMBER=2
```

Bump both in `build.sh` (and the fallback in
`Sources/Penguin/App/AppState.swift`) for a new release, then commit.

## 2. Build and test

```bash
swift build
swift test
VERSION=0.1.1 BUILD_NUMBER=2 ./build.sh
```

`build.sh` assembles `dist/Penguin.app`, bundles the pinned tools, and verifies
the seal. For an extra check, run the opt-in real-network canary:

```bash
PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary
```

## 3. Build the disk image

```bash
./_tools/make-dmg.sh
```

This writes `dist/Penguin-<version>.dmg` and its `.sha256` file. It uses
[dmgbuild](https://github.com/dmgbuild/dmgbuild) to write the Finder layout
directly, so no Automation permission prompt appears:

```bash
python3 -m pip install --user dmgbuild
```

The window background is generated from
`_tools/make-dmg-background.swift` into `Packaging/`. `make-dmg.sh` mounts the
finished image, checks `Penguin.app` and the `Applications` shortcut, and
verifies the app signature.

## 4. Copy the notices

```bash
cp dist/Penguin.app/Contents/Resources/THIRD_PARTY_NOTICES.txt dist/
```

## 5. Sparkle update archive and appcast

Sparkle updates ride in a zip of the app, beside the DMG:

```bash
./_tools/make-update-archive.sh
SPARKLE_BIN="$PWD/Tools/sparkle/bin" \
DOWNLOAD_URL_PREFIX="https://github.com/pbrahmac/penguin/releases/download/v0.2.1/" \
./_tools/make-appcast.sh dist/sparkle
```

- `Tools/sparkle/bin` comes from the Sparkle release archive (2.10.1) and is
  gitignored. Download it to `Tools/sparkle` if it is missing.
- The EdDSA private key lives in your login **Keychain**, generated once with
  `generate_keys`. It must never enter the repository, and it must never be
  lost: without it, no installed copy can ever accept another update. Back it
  up if this Mac is not the only copy.
- `SUPublicEDKey` and `SUFeedURL` are defaults in `build.sh`; every build from
  this branch on carries them. The feed is
  `https://github.com/pbrahmac/penguin/releases/latest/download/appcast.xml`,
  which always resolves to the newest release's `appcast.xml` asset.
- Keep older zips in `dist/sparkle/` if you want `generate_appcast` to emit
  delta updates. Delete them and the appcast only carries a full update.
  Upload every generated `.delta` file beside the zip: the appcast names it.
  Older full-archive entries in the appcast point at the newest release URL and
  are never selected by a client (Sparkle always prefers the newest item), so
  they do not need their old zips re-uploaded.
- The archive and `appcast.xml` must be uploaded to the **same** GitHub release
  as the DMG, or the `latest/download/appcast.xml` URL will point at a feed
  whose enclosure 404s.

The first release that carries the feed URL must be installed by hand once
(right-click → Open). Only releases after it can update themselves.

## 6. Tag the release

After the release commits are on `main` and pushed:

```bash
./_tools/tag-release.sh 0.1.1
```

It creates the annotated `v0.1.1` tag, force-moves the shared `latest` tag to
the same commit, and pushes both. `latest` always names the newest published
release; `vX.Y.Z` tags remain immutable.

## 7. Publish on GitHub

Write release notes that include the unsigned-app instructions and the FFmpeg
notice, then publish without `--prerelease` and with `--latest`:

```bash
gh release create v0.1.1 \
  dist/Penguin-0.1.1.dmg \
  dist/Penguin-0.1.1.dmg.sha256 \
  dist/THIRD_PARTY_NOTICES.txt \
  dist/sparkle/Penguin-0.1.1.zip \
  dist/sparkle/appcast.xml \
  --title "Penguin 0.1.1" \
  --notes-file /tmp/penguin-release-notes.md \
  --latest
```

A non-prerelease release is what gives GitHub's **Latest** badge. Do not create
a `latest` *GitHub release*; the moving `latest` **git tag** is the extra marker.

## Update checks and the repository

The app's **Check Now** button queries
`https://api.github.com/repos/pbrahmac/penguin/releases/latest` when no Sparkle
feed is configured. GitHub's `/latest` endpoint ignores drafts and pre-releases,
and the app compares the tag (`v0.1.2`) with its own
`CFBundleShortVersionString` numerically.

For anonymous update checks to work, the repository must remain **public**. If
it becomes private again, either restore public visibility or configure a
Sparkle appcast (see `_shared/signing.md`). A release is not offered to the app
until it is published as a non-prerelease, so publish promptly after tagging.

After publishing, open **Settings › General** in the previous build and press
**Check Now** to confirm it offers the new version.

## Automated yt-dlp bump releases

The scheduled **Bump yt-dlp** workflow (`.github/workflows/bump-yt-dlp.yml`)
checks for a newer yt-dlp, applies the manifest change, and runs the full test
suite and real-download canary. When yt-dlp changed and the tests pass:

- If the repository secret **`SPARKLE_PRIVATE_KEY`** is set, the workflow bumps
  the patch version and build number with `_tools/bump-app-version.sh` in
  `build.sh` and `AppState.swift`, builds the app and DMG, regenerates the
  signed Sparkle appcast (seeding `dist/sparkle` with the previous release's zip
  and `appcast.xml` for deltas), commits to `main`, pushes `vX.Y.Z` and
  `latest` via `_tools/tag-release.sh`, publishes the release as **Latest**,
  and records it in `PROGRESS.md`.
- If the secret is missing, it falls back to pushing a `bump-yt-dlp-<version>`
  branch and opening (or updating) a pull request, so the bump is reviewed
  instead of publishing an unsigned appcast.

Store the secret once from the release Mac (never commit the key):

```bash
Tools/sparkle/bin/generate_keys -x /tmp/penguin-sparkle.key
gh secret set SPARKLE_PRIVATE_KEY < /tmp/penguin-sparkle.key
rm -f /tmp/penguin-sparkle.key
```

`_tools/make-appcast.sh` reads `SPARKLE_PRIVATE_KEY` when set and pipes it to
`generate_appcast` on standard input; otherwise it uses the login Keychain as
before.

## Release checklist

- [ ] Version and build number bumped and committed.
- [ ] `swift test` passes.
- [ ] `./build.sh` reports a valid bundle with `SUFeedURL` and `SUPublicEDKey` set.
- [ ] `./_tools/make-dmg.sh` mounts and verifies the image.
- [ ] Disk image opened once and the drag layout checked.
- [ ] `./_tools/make-update-archive.sh` wrote the zip and `make-appcast.sh` wrote a signed `appcast.xml`.
- [ ] `_tools/tag-release.sh` pushed `vX.Y.Z` and `latest`.
- [ ] GitHub release has the DMG, checksum, notices, Sparkle zip, and appcast, and is marked **Latest**.
- [ ] Release is marked **Latest** and is not a pre-release.
- [ ] The previous build's **Check Now** finds the new release (repository public).
- [ ] After the first Sparkle-enabled release is installed by hand, the next release installs itself from the app.

## Known external limitations

- The app is not notarized, so first launch requires right-click → Open or
  removing the quarantine attribute.
- Automatic updates are EdDSA-verified but the app is ad-hoc signed, so macOS
  may treat an update as a new app identity and re-prompt for TCC permissions
  (Full Disk Access, Downloads) or Yab's Keychain access. A Developer ID
  certificate is the long-term fix.
- The first Sparkle-enabled release must be installed by hand; there is no
  update path from an older build without the feed.
- The bundled FFmpeg is the GPL development build; a public production release
  should switch to `_tools/build-ffmpeg.sh` and ship its notices.
