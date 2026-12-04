# Signing and notarization

Penguin is developed and tested unsigned/ad-hoc on this machine. There is no
Developer ID certificate here, so the public-release pipeline is written but
cannot be exercised end to end. This document records exactly what works, what
does not, and what a release engineer needs to finish.

## Development build (works)

`./build.sh` assembles `dist/Penguin.app` and then runs
`scripts/sign-adhoc.sh`:

1. Signs Sparkle's XPC services, `Updater.app`, `Autoupdate`, and the framework.
2. Signs the PyInstaller `Python.framework` (after restoring its version
   symlinks; the ZIP distribution flattens them).
3. Signs every nested Mach-O file in `Contents/Helpers` individually.
4. Attempts the app-level seal.

The app-level seal is unavailable because `codesign` treats plain data
directories inside the yt-dlp onedir (`python3.14`, `*.dist-info`, and the
`_internal` tree) as nested bundles. Signing one of those directories fails with
`bundle format unrecognized`, and `--deep` fails the same way. The outer seal
therefore cannot cover the helper tree.

What this means in practice:

- The app launches locally without a quarantine prompt.
- `codesign --verify --strict` on the app fails, because the outer seal is
  missing. `scripts/verify-bundle.sh` reports this as a development signature
  rather than a failure.
- Gatekeeper on another Mac, notarization, and stapling are not satisfied.

## The onedir problem

The yt-dlp macOS release is a PyInstaller **onedir** tree. Codesign's bundle
heuristics do not fit it:

- `_internal/python3.14` is a data directory, not a bundle.
- `_internal/*.dist-info` directories carry package metadata, not code.
- `Python.framework` originally has copied version directories instead of
  symlinks; build.sh restores the standard layout.

Signing each Mach-O works. Wrapping the tree in a flat bundle (`Info.plist` plus
an executable at the root) also signs, but the outer app then refuses the flat
bundle's `_CodeSignature` resources. There is no supported `codesign` flag that
excludes a subtree from the outer seal.

### Options for a public release

1. **Ship the helper as a signed archive.** Store a zipped, checksummed onedir
   in `Contents/Resources`, then unpack it into
   `~/Library/Application Support/Penguin/Tools/<version>` on first launch.
   The archive is data, so the app seal is unaffected. This is the most
   reliable route and keeps atomic updates possible.
2. **Use a helper `.app` wrapper.** Put the onedir inside
   `Contents/Helpers/yt-dlp.app/Contents/MacOS/` and sign it as a real app
   bundle. `DependencyManager` resolves the executable inside it. This needs
   testing on a clean Mac before relying on it.
3. **Ship yt-dlp as a single-file executable.** The `yt-dlp_macos` single-file
   build has no onedir tree. It starts more slowly and unpacks itself on each
   run, but it removes the sealing problem entirely. The manifest currently
   pins the onedir build for speed and for the JS runtime integration.

Until one of these is implemented and verified, public distribution is
blocked; development builds are unaffected.

## Developer ID pipeline (written, not run)

`scripts/sign-and-notarize.sh` implements the intended release flow:

```bash
DEVELOPER_ID_APPLICATION="Developer ID Application: Name (TEAMID)" \
NOTARY_PROFILE=PenguinNotary \
./scripts/sign-and-notarize.sh
```

It signs nested code inside-out with the hardened runtime and a secure
timestamp, signs the app, verifies, creates a compressed DMG, submits it with
`notarytool --wait`, staples, validates, and runs `spctl`.

It stops at the app-level seal for the reason above. Once the helper packaging
is changed, the same script should complete without edits.

Prerequisites that do not exist on this machine:

- A Developer ID Application certificate and its private key.
- An App Store Connect team ID and an app-specific password (or API key) stored
  with `xcrun notarytool store-credentials`.
- A second Mac (or VM) with no development tools, to confirm Gatekeeper opens
  the notarized build and that every bundled helper runs under it.

## Sparkle updates

Development builds have an empty `SUFeedURL` and `SUPublicEDKey`, so the updater
stays dormant and **Check Now** explains that no feed is configured. Release
builds pass:

```bash
SPARKLE_FEED_URL=https://example.com/appcast.xml \
SPARKLE_PUBLIC_ED_KEY=... \
./build.sh
```

`scripts/make-appcast.sh` wraps Sparkle's `generate_appcast`. The EdDSA private
key lives in the login Keychain (`generate_keys`), never in the repository.
Host the appcast and the archives together, and sign the archive with the same
Developer ID identity used for the app.

Sparkle itself is linked from SwiftPM, copied into `Contents/Frameworks`, and
signed by both scripts. There is no delta-update generation in this repository;
Sparkle's tool produces deltas when the previous archives are present in the
same directory.

## Verification performed here

- `./build.sh` completes and produces `dist/Penguin.app`.
- The bundled `yt-dlp`, `ffmpeg`, `ffprobe`, and `deno` report their pinned
  versions from inside the bundle.
- The app launches as a menu-bar process (`LSUIElement`).
- `scripts/verify-bundle.sh` passes every check except the outer seal, which is
  expected and reported as a development signature.
- `codesign -dv` shows ad-hoc signatures on the main executable, Sparkle, the
  Python framework, and the nested Mach-O helpers.

Not verified: Gatekeeper on a clean Mac, notarization, stapling, Sparkle
self-update from a previous release, and Developer ID trust.
