#!/bin/bash
# Assemble a self-contained Penguin.app from the Swift package build output.
#
# Usage:
#   ./build.sh                 # release build, ad-hoc signed
#   ./build.sh --debug         # debug build, ad-hoc signed
#   ./build.sh --no-sign       # leave the bundle unsigned
#   VERSION=0.2.0 BUILD_NUMBER=7 ./build.sh
#
# Developer ID signing and notarization live in _tools/sign-and-notarize.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CONFIGURATION="release"
SIGN=1
OUTPUT="$ROOT/dist"
VERSION="${VERSION:-0.3.1}"
BUILD_NUMBER="${BUILD_NUMBER:-11}"
SPARKLE_FEED_URL="${SPARKLE_FEED_URL:-https://github.com/pbrahmac/penguin/releases/latest/download/appcast.xml}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-IoT44Rsc+5qD3OIMhK+BbjuRxqh3epOAUbg1xsn0/xg=}"

# Sparkle is all-or-nothing: a feed without the matching public key (or the
# reverse) would silently disable updates or break the update chain.
if [[ -n "$SPARKLE_FEED_URL" || -n "$SPARKLE_PUBLIC_ED_KEY" ]]; then
  if [[ -z "$SPARKLE_FEED_URL" || -z "$SPARKLE_PUBLIC_ED_KEY" ]]; then
    echo "error: set both SPARKLE_FEED_URL and SPARKLE_PUBLIC_ED_KEY, or neither." >&2
    exit 1
  fi
  if [[ "$SPARKLE_FEED_URL" != https://* ]]; then
    echo "error: SPARKLE_FEED_URL must be an https URL." >&2
    exit 1
  fi
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) CONFIGURATION="debug" ;;
    --no-sign) SIGN=0 ;;
    --output) shift; OUTPUT="$1" ;;
    -h|--help)
      sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

if [[ ! -x "$ROOT/_tools/verify-tools.sh" ]]; then
  echo "error: _tools/verify-tools.sh is missing or not executable" >&2
  exit 1
fi

echo "▸ Verifying pinned tools"
"$ROOT/_tools/verify-tools.sh"

echo "▸ Building Penguin ($CONFIGURATION, arm64)"
swift build -c "$CONFIGURATION" --arch arm64

BIN_PATH="$(swift build -c "$CONFIGURATION" --arch arm64 --show-bin-path)"
APP="$OUTPUT/Penguin.app"
CONTENTS="$APP/Contents"

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources/Tools/bin" "$CONTENTS/Frameworks"

cp "$BIN_PATH/Penguin" "$CONTENTS/MacOS/Penguin"
chmod 755 "$CONTENTS/MacOS/Penguin"

if [[ -d "$BIN_PATH/Sparkle.framework" ]]; then
  cp -R "$BIN_PATH/Sparkle.framework" "$CONTENTS/Frameworks/Sparkle.framework"
else
  echo "error: Sparkle.framework missing from $BIN_PATH" >&2
  exit 1
fi

# SwiftPM resources (used by Bundle.module if the app adds any).
if [[ -d "$BIN_PATH/Penguin_Penguin.bundle" ]]; then
  cp -R "$BIN_PATH/Penguin_Penguin.bundle" "$CONTENTS/Resources/"
fi

cp "$ROOT/Sources/Penguin/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"

# Pinned helpers. They live under Resources, not Helpers: codesign treats every
# item in Contents/Helpers as a nested code object, and the PyInstaller onedir
# contains plain data files that cannot be signed as code. Resources are sealed
# as data, so the app-level signature is valid.
cp -R "$ROOT/Tools/yt-dlp" "$CONTENTS/Resources/Tools/yt-dlp"

# PyInstaller's onedir ZIP flattens the Python.framework version symlinks into
# copies, which makes the framework unsealable. Restore the standard layout.
PYTHON_FRAMEWORK="$CONTENTS/Resources/Tools/yt-dlp/_internal/Python.framework"
if [[ -d "$PYTHON_FRAMEWORK/Versions" ]]; then
  framework_version="$(find "$PYTHON_FRAMEWORK/Versions" -maxdepth 1 -mindepth 1 -type d ! -name Current -exec basename {} \; | head -1)"
  if [[ -n "$framework_version" ]]; then
    rm -rf "$PYTHON_FRAMEWORK/Versions/Current" "$PYTHON_FRAMEWORK/Python" "$PYTHON_FRAMEWORK/Resources"
    ln -s "$framework_version" "$PYTHON_FRAMEWORK/Versions/Current"
    ln -s Versions/Current/Python "$PYTHON_FRAMEWORK/Python"
    ln -s Versions/Current/Resources "$PYTHON_FRAMEWORK/Resources"
  fi
fi

cp "$ROOT/Tools/bin/ffmpeg" "$CONTENTS/Resources/Tools/bin/ffmpeg"
cp "$ROOT/Tools/bin/ffprobe" "$CONTENTS/Resources/Tools/bin/ffprobe"
cp "$ROOT/Tools/bin/deno" "$CONTENTS/Resources/Tools/bin/deno"
chmod 755 "$CONTENTS/Resources/Tools/bin/"*

echo "▸ Writing Info.plist"
sed -e "s|__VERSION__|$VERSION|g" \
    -e "s|__BUILD__|$BUILD_NUMBER|g" \
    -e "s|__FEED_URL__|$SPARKLE_FEED_URL|g" \
    -e "s|__PUBLIC_ED_KEY__|$SPARKLE_PUBLIC_ED_KEY|g" \
  "$ROOT/Packaging/Info.plist" > "$CONTENTS/Info.plist"

printf 'APPL????' > "$CONTENTS/PkgInfo"

echo "▸ Writing third-party notices"
python3 "$ROOT/_tools/make-notices.py" > "$CONTENTS/Resources/THIRD_PARTY_NOTICES.txt"
cp "$ROOT/LICENSE" "$CONTENTS/Resources/LICENSE.txt" 2>/dev/null || true

if [[ "$SIGN" -eq 1 ]]; then
  echo "▸ Ad-hoc signing nested code and the app"
  "$ROOT/_tools/sign-adhoc.sh" "$APP"
fi

echo "▸ Verifying bundle"
"$ROOT/_tools/verify-bundle.sh" "$APP"

echo
echo "✓ Built $APP"
echo "  Version: $VERSION ($BUILD_NUMBER)"
echo "  Open:    open \"$APP\""
if [[ "$SIGN" -eq 0 ]]; then
  echo "  Note:    unsigned; macOS may require a local ad-hoc signature to launch."
fi
