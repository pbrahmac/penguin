#!/bin/bash
# Build a drag-to-Applications disk image for Penguin.
#
# Usage:
#   ./scripts/make-dmg.sh [dist/Penguin.app] [output.dmg]
#
# Requires dmgbuild (python3 -m pip install --user dmgbuild). It writes the
# Finder layout directly, so no Automation permission prompt is needed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP="${1:-$ROOT/dist/Penguin.app}"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
OUTPUT="${2:-$ROOT/dist/Penguin-$VERSION.dmg}"

if [[ ! -d "$APP" ]]; then
  echo "App not found: $APP" >&2
  echo "Run ./build.sh first." >&2
  exit 1
fi

if ! python3 -c 'import dmgbuild' 2>/dev/null; then
  echo "dmgbuild is required: python3 -m pip install --user dmgbuild" >&2
  exit 1
fi

BACKGROUND="$ROOT/Packaging/dmg-background.png"
if [[ ! -f "$BACKGROUND" ]]; then
  echo "Generating the disk-image background..."
  swift "$ROOT/scripts/make-dmg-background.swift"
fi

if ! codesign --verify --strict "$APP" 2>/dev/null; then
  echo "The app does not have a valid signature: $APP" >&2
  echo "Run ./build.sh (it signs ad-hoc by default) or sign it first." >&2
  exit 1
fi

# A mounted /Volumes/Penguin from an earlier build would make the new volume
# appear as "Penguin 1" and dmgbuild would fail to set its layout.
hdiutil detach "/Volumes/Penguin" -force >/dev/null 2>&1 || true

rm -f "$OUTPUT"
mkdir -p "$(dirname "$OUTPUT")"

echo "Building $OUTPUT from $APP..."
python3 -m dmgbuild \
  -s "$ROOT/scripts/dmg-settings.py" \
  -D app="$APP" \
  -D background="$BACKGROUND" \
  -D volume_icon="$ROOT/Sources/Penguin/Resources/AppIcon.icns" \
  "Penguin" "$OUTPUT"

# Mount the finished image and make sure what a user will see is intact.
MOUNT=$(mktemp -d "${TMPDIR:-/tmp}/penguin-dmg.XXXXXX")
cleanup() {
  hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
  rmdir "$MOUNT" 2>/dev/null || true
}
trap cleanup EXIT

hdiutil attach "$OUTPUT" -readonly -nobrowse -mountpoint "$MOUNT" >/dev/null
if [[ ! -d "$MOUNT/Penguin.app" ]]; then
  echo "The disk image does not contain Penguin.app" >&2
  exit 1
fi
if [[ ! -L "$MOUNT/Applications" ]]; then
  echo "The disk image is missing the Applications shortcut" >&2
  exit 1
fi
codesign --verify --strict "$MOUNT/Penguin.app"
MOUNTED_VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$MOUNT/Penguin.app/Contents/Info.plist")
if [[ "$MOUNTED_VERSION" != "$VERSION" ]]; then
  echo "Version mismatch: bundle says $VERSION, mounted app says $MOUNTED_VERSION" >&2
  exit 1
fi
hdiutil detach "$MOUNT" >/dev/null
trap - EXIT
rmdir "$MOUNT"

(cd "$(dirname "$OUTPUT")" && shasum -a 256 "$(basename "$OUTPUT")") > "$OUTPUT.sha256"
echo
echo "✓ Built $OUTPUT ($(du -h "$OUTPUT" | cut -f1))"
echo "  Version: $VERSION"
echo "  SHA-256: $(cut -d' ' -f1 "$OUTPUT.sha256")"
