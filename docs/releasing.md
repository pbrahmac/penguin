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
./scripts/make-dmg.sh
```

This writes `dist/Penguin-<version>.dmg` and its `.sha256` file. It uses
[dmgbuild](https://github.com/dmgbuild/dmgbuild) to write the Finder layout
directly, so no Automation permission prompt appears:

```bash
python3 -m pip install --user dmgbuild
```

The window background is generated from
`scripts/make-dmg-background.swift` into `Packaging/`. `make-dmg.sh` mounts the
finished image, checks `Penguin.app` and the `Applications` shortcut, and
verifies the app signature.

## 4. Copy the notices

```bash
cp dist/Penguin.app/Contents/Resources/THIRD_PARTY_NOTICES.txt dist/
```

## 5. Tag the release

After the release commits are on `main` and pushed:

```bash
./scripts/tag-release.sh 0.1.1
```

It creates the annotated `v0.1.1` tag, force-moves the shared `latest` tag to
the same commit, and pushes both. `latest` always names the newest published
release; `vX.Y.Z` tags remain immutable.

## 6. Publish on GitHub

Write release notes that include the unsigned-app instructions and the FFmpeg
notice, then publish without `--prerelease` and with `--latest`:

```bash
gh release create v0.1.1 \
  dist/Penguin-0.1.1.dmg \
  dist/Penguin-0.1.1.dmg.sha256 \
  dist/THIRD_PARTY_NOTICES.txt \
  --title "Penguin 0.1.1" \
  --notes-file /tmp/penguin-release-notes.md \
  --latest
```

A non-prerelease release is what gives GitHub's **Latest** badge. Do not create
a `latest` *GitHub release*; the moving `latest` **git tag** is the extra marker.

## Release checklist

- [ ] Version and build number bumped and committed.
- [ ] `swift test` passes.
- [ ] `./build.sh` reports a valid bundle.
- [ ] `./scripts/make-dmg.sh` mounts and verifies the image.
- [ ] Disk image opened once and the drag layout checked.
- [ ] `scripts/tag-release.sh` pushed `vX.Y.Z` and `latest`.
- [ ] GitHub release has the DMG, checksum, notices, and unsigned instructions.
- [ ] Release is marked **Latest** and is not a pre-release.

## Known external limitations

- The app is not notarized, so first launch requires right-click → Open or
  removing the quarantine attribute.
- The Sparkle feed stays dormant until a hosted appcast and EdDSA key exist.
- The bundled FFmpeg is the GPL development build; a public production release
  should switch to `scripts/build-ffmpeg.sh` and ship its notices.
