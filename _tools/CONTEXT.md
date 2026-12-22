# _tools — executable steps

One job: build, verify, package, and link-check the workspace. Every command
runs from the repository root. The command is the step; its Check is the stop.
Scripts resolve `ROOT` from their own location, so moving them here does not
change what they see.

## Inputs

- Reference (every run): `../Tools/manifest.json` — pinned third-party tools
- Reference (every run): `../_shared/releasing.md`, `../_shared/signing.md`
- Working (this run): `../Sources/`, `../Tests/`, `../Packaging/`

Do NOT load: all scripts at once. Read only the row for the step you are running,
and the runbook it points at when the step is a release step.

## Steps

| Step | Command | Output / Check |
|---|---|---|
| Fetch tools | `./_tools/fetch-tools.sh` | installs `Tools/` payload; check with `verify-tools.sh` |
| Verify tools | `./_tools/verify-tools.sh` | exit 0 = pinned arm64 executables are present |
| Build | `./build.sh` | `dist/Penguin.app`; it runs `verify-bundle.sh` at the end |
| Verify bundle | `./_tools/verify-bundle.sh dist/Penguin.app` | exit 0 = arch, metadata, icon, notices, strict signature |
| Disk image | `./_tools/make-dmg.sh` | `dist/Penguin-<version>.dmg` + `.sha256`; mounted app must pass `codesign --verify --strict` |
| Update archive | `./_tools/make-update-archive.sh` | `dist/sparkle/Penguin-<version>.zip`; Sparkle's update payload |
| Tag release | `./_tools/tag-release.sh <version>` | `vX.Y.Z` and the moving `latest` tag both pushed |
| Bump yt-dlp | `./_tools/bump-yt-dlp.sh` (dry run), then `--apply` | `Tools/manifest.json` + lockfile; tests and canary must pass |
| Bump app version | `./_tools/bump-app-version.sh` | increments `build.sh` and the `AppState.swift` fallback; prints the new version |
| Appcast | `SPARKLE_BIN=… DOWNLOAD_URL_PREFIX=… ./_tools/make-appcast.sh dist/sparkle` | signed `appcast.xml`; needs Sparkle `generate_appcast` and the Keychain key |
| Ad-hoc sign | `./_tools/sign-adhoc.sh <app>` | `codesign --verify --strict` passes |
| Release sign | `./_tools/sign-and-notarize.sh <app>` | externally limited: needs a Developer ID certificate |
| Notices | `python3 -I ./_tools/make-notices.py` | `THIRD_PARTY_NOTICES.txt`; verified by `build.sh` |
| Icon | `swift ./_tools/make-icon.swift` | `AppIcon.icns`; verified by `build.sh` |
| DMG background | `swift ./_tools/make-dmg-background.swift` | `Packaging/dmg-background*.png`; `make-dmg.sh` must mount correctly |
| DMG layout | `python3 -m dmgbuild -s ./_tools/dmg-settings.py …` | invoked by `make-dmg.sh`; check the mounted Finder layout |
| String catalog | `python3 -I ./_tools/make-string-catalog.py` | `Sources/Penguin/Resources/Localizable.xcstrings`; `swift build` must pass |
| Fixtures | `./_tools/capture-fixtures.sh` | refreshed probe/progress/error fixtures; `swift test` must pass |
| LGPL FFmpeg | `./_tools/build-ffmpeg.sh` | `Tools/ffmpeg-lgpl`; update the manifest and notices |
| Link check | `python3 -I ./_tools/links.py` | printed result ends in `0 broken` |
| Index | `python3 -I ./_tools/index.py map/objects/<cluster> …` | rewrites each `_index.md`; never hand-edit those files |

## Check

A release step is done only when its own Check passes; if it needs a
certificate, feed, or hosted archive, stop and write `check.md` with
`fail: <why>` beside the intended output. Code steps stop at `swift test`.
The two validator scripts (`links.py`, `index.py`) are standard-library Python
and are copied from the ICM skill; do not add dependencies to them.
