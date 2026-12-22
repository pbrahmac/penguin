#!/bin/bash
# Increment Penguin's default patch version and build number for an automatic
# release, updating build.sh and the AppState.swift fallback together.
#
# Usage:
#   ./_tools/bump-app-version.sh
#
# Prints the new version on stdout. Intended for the scheduled yt-dlp bump
# workflow; for a manual release, bump the values as described in
# _shared/releasing.md.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

python3 - <<'PY'
import pathlib
import re
import sys

build_path = pathlib.Path("build.sh")
state_path = pathlib.Path("Sources/Penguin/App/AppState.swift")

build_text = build_path.read_text(encoding="utf-8")
version_match = re.search(r'^VERSION="\$\{VERSION:-([^}"]+)\}"$', build_text, re.MULTILINE)
build_match = re.search(r'^BUILD_NUMBER="\$\{BUILD_NUMBER:-([^}"]+)\}"$', build_text, re.MULTILINE)
if not version_match or not build_match:
    raise SystemExit("error: could not find VERSION/BUILD_NUMBER defaults in build.sh")

old_version = version_match.group(1)
old_build = build_match.group(1)
parts = old_version.split(".")
if not parts or not all(part.isdigit() for part in parts):
    raise SystemExit(f"error: unexpected version format in build.sh: {old_version}")
if not old_build.isdigit():
    raise SystemExit(f"error: unexpected build number in build.sh: {old_build}")

components = [int(part) for part in parts]
components[-1] += 1
new_version = ".".join(str(part) for part in components)
new_build = str(int(old_build) + 1)

build_text = build_text.replace(
    f'VERSION="${{VERSION:-{old_version}}}"',
    f'VERSION="${{VERSION:-{new_version}}}"',
    1,
)
build_text = build_text.replace(
    f'BUILD_NUMBER="${{BUILD_NUMBER:-{old_build}}}"',
    f'BUILD_NUMBER="${{BUILD_NUMBER:-{new_build}}}"',
    1,
)

state_text = state_path.read_text(encoding="utf-8")
fallback = re.search(r'(\?\? ")([0-9]+\.[0-9]+\.[0-9]+)(")', state_text)
if not fallback:
    raise SystemExit("error: could not find the AppInfo.version fallback in AppState.swift")
if fallback.group(2) != old_version:
    raise SystemExit(
        f"error: AppState.swift fallback {fallback.group(2)} does not match build.sh version {old_version}"
    )
state_text = state_text[:fallback.start(2)] + new_version + state_text[fallback.end(2):]

build_path.write_text(build_text, encoding="utf-8")
state_path.write_text(state_text, encoding="utf-8")
print(
    f"Bumped app version {old_version} (build {old_build}) -> {new_version} (build {new_build})",
    file=sys.stderr,
)
print(new_version)
PY
