#!/bin/bash
# Zip the built app into the archive Sparkle publishes beside the DMG.
#
# Usage:
#   ./_tools/make-update-archive.sh [version]
#
# Writes dist/sparkle/Penguin-<version>.zip from dist/Penguin.app. The version
# defaults to the bundle's CFBundleShortVersionString. Keep older archives in
# dist/sparkle/ when you want generate_appcast to emit delta updates.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/dist/Penguin.app"

if [[ ! -d "$APP" ]]; then
  echo "error: $APP not found. Run ./build.sh first." >&2
  exit 1
fi

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")}"
OUT_DIR="$ROOT/dist/sparkle"
ARCHIVE="$OUT_DIR/Penguin-$VERSION.zip"

mkdir -p "$OUT_DIR"
rm -f "$ARCHIVE"
ditto -c -k --keepParent "$APP" "$ARCHIVE"

echo "✓ $ARCHIVE"
shasum -a 256 "$ARCHIVE"
