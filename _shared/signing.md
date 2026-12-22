# Signing and notarization

Penguin is developed and tested unsigned/ad-hoc on this machine. There is no
Developer ID certificate here, so the public-release pipeline is written but
cannot be exercised end to end. This document records exactly what works, what
does not, and what a release engineer needs to finish.

## Development build (works)

`./build.sh` assembles `dist/Penguin.app` and then runs
`_tools/sign-adhoc.sh`:

1. Signs Sparkle's XPC services, `Updater.app`, `Autoupdate`, and the framework.
2. Signs the PyInstaller `Python.framework` (after restoring its version
   symlinks; the ZIP distribution flattens them).
3. Signs every nested Mach-O file in `Contents/Resources/Tools` individually.
4. Signs the app itself.

The app-level seal is now valid. The pinned tools live in
`Contents/Resources/Tools`, not `Contents/Helpers`. `codesign` treats every
item under `Contents/Helpers` as a nested code object, and the PyInstaller
onedir contains plain data files (`THIRD_PARTY_LICENSES.txt`, `*.dist-info`,
`python3.14`) that cannot be signed as code. Under `Contents/Resources` the
same files are sealed as data, while the Mach-O files inside are still signed
individually.

What this means in practice:

- `codesign --verify --strict` passes on `dist/Penguin.app`.
- The app launches locally without a quarantine prompt.
- The valid signature lets macOS remember an “Always Allow” decision for
  Yab's Keychain item across launches of the same build.
- Gatekeeper on another Mac, notarization, and stapling still need a Developer
  ID certificate; they are not satisfied by an ad-hoc signature.

## The onedir layout

The yt-dlp macOS release is a PyInstaller **onedir** tree. Its contents are a
mix of executables, shared libraries, a Python framework, and plain data. The
bundle therefore keeps it under `Contents/Resources/Tools/yt-dlp`, signs every
Mach-O file, and seals the whole thing as app resources. `Python.framework`
originally has copied version directories instead of symlinks; `build.sh`
restores the standard layout before signing.

### Public release

With a Developer ID Application certificate, `_tools/sign-and-notarize.sh`
signs the nested frameworks and Mach-O files with the hardened runtime and a
secure timestamp, seals the app, creates a DMG, and submits it. The app seal is
no longer the blocker it once was. Remaining unknowns are external: the notary
service's assessment of the PyInstaller tree, Gatekeeper on a clean Mac, and
stapling. None can be exercised without a certificate and a second machine.

## Developer ID pipeline (written, not run)

`_tools/sign-and-notarize.sh` implements the intended release flow:

```bash
DEVELOPER_ID_APPLICATION="Developer ID Application: Name (TEAMID)" \
NOTARY_PROFILE=PenguinNotary \
./_tools/sign-and-notarize.sh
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

## Updates

When `SUFeedURL` and `SUPublicEDKey` are both set, Penguin uses Sparkle for
signed in-app updates. They are now defaults in `build.sh`, so every build
carries them; if either is missing, **Check Now** falls back to the public
GitHub Releases API and compares the app's version with the latest release,
linking to the DMG rather than installing it. The repository name comes from
`PenguinGitHubRepository` in `Info.plist` (`pbrahmac/penguin`), and the
repository must stay public for anonymous checks.

The feed is `https://github.com/pbrahmac/penguin/releases/latest/download/appcast.xml`;
the update zip and `appcast.xml` are uploaded as assets of the same release.

```bash
# Only needed to override the committed defaults:
SPARKLE_FEED_URL=https://example.com/appcast.xml \
SPARKLE_PUBLIC_ED_KEY=... \
./build.sh
```

`_tools/make-update-archive.sh` zips the app and `_tools/make-appcast.sh` wraps
Sparkle's `generate_appcast`. The EdDSA private key lives in the login Keychain
(`generate_keys`), never in the repository. For automatic releases in GitHub
Actions it is stored as the encrypted repository secret
`SPARKLE_PRIVATE_KEY`; `_tools/make-appcast.sh` pipes that value to
`generate_appcast --ed-key-file -` without creating a key file. Host the appcast
and the archives together. The archive is signed by Sparkle's EdDSA signature;
it is not Developer ID signed, because no certificate exists on this machine.

Sparkle itself is linked from SwiftPM, copied into `Contents/Frameworks`, and
signed by both scripts. Deltas are produced when the previous archives are
present in the same directory.

## Verification performed here

- `./build.sh` completes and produces `dist/Penguin.app`.
- The bundled `yt-dlp`, `ffmpeg`, `ffprobe`, and `deno` report their pinned
  versions from inside the bundle.
- The app launches as a menu-bar process (`LSUIElement`).
- `_tools/verify-bundle.sh` passes, including `codesign --verify --strict`.
- `codesign -dv` shows an ad-hoc signature on the app, with a sealed resource
  envelope covering the helper tree, plus signatures on Sparkle, the Python
  framework, and every nested Mach-O.
- A Yab cookie jar produced by Penguin is accepted by yt-dlp (verified against
  the installed Yab database and a public YouTube video).

Not verified: Gatekeeper on a clean Mac, notarization, stapling, Sparkle
self-update from a previous release, and Developer ID trust.
