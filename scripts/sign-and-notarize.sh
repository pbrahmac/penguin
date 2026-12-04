#!/bin/bash
# Developer ID signing, notarization, and stapling. This is the public-release
# pipeline; development builds use scripts/sign-adhoc.sh instead.
#
# Prerequisites (not available on every machine):
#   - A "Developer ID Application" certificate in the login Keychain.
#   - A notarytool keychain profile created with:
#       xcrun notarytool store-credentials PenguinNotary \
#         --apple-id you@example.com --team-id TEAMID --password app-specific-password
#
# Usage:
#   DEVELOPER_ID_APPLICATION="Developer ID Application: Name (TEAMID)" \
#   NOTARY_PROFILE=PenguinNotary \
#   ./scripts/sign-and-notarize.sh
#
# Environment:
#   APP_PATH          default: dist/Penguin.app
#   DIST_DIR          default: dist
#   SKIP_NOTARIZE=1   sign and verify only
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${APP_PATH:-$ROOT/dist/Penguin.app}"
DIST="${DIST_DIR:-$ROOT/dist}"
IDENTITY="${DEVELOPER_ID_APPLICATION:-}"
PROFILE="${NOTARY_PROFILE:-}"

if [[ -z "$IDENTITY" ]]; then
  echo "error: set DEVELOPER_ID_APPLICATION to your Developer ID Application identity." >&2
  echo "       security find-identity -v -p codesigning" >&2
  exit 1
fi
if [[ ! -d "$APP" ]]; then
  echo "error: $APP not found. Run ./build.sh first." >&2
  exit 1
fi

sign() {
  /usr/bin/codesign --force --timestamp --options runtime \
    --sign "$IDENTITY" "$1"
}

echo "▸ Signing Sparkle components"
while IFS= read -r -d '' component; do
  sign "$component"
done < <(
  find "$APP/Contents/Frameworks/Sparkle.framework" \
    \( -name '*.xpc' -o -name '*.app' -o -name 'Autoupdate' \) -print0
)
sign "$APP/Contents/Frameworks/Sparkle.framework"

echo "▸ Signing helper frameworks"
while IFS= read -r -d '' framework; do
  sign "$framework"
done < <(find "$APP/Contents/Helpers" -type d -name '*.framework' -print0)

echo "▸ Signing nested executables and libraries"
while IFS= read -r -d '' file; do
  case "$file" in
    *.framework/*|*.xpc/*|*.app/*) continue ;;
  esac
  if /usr/bin/file -b "$file" | grep -q 'Mach-O'; then
    sign "$file"
  fi
done < <(find "$APP/Contents/Helpers" -type f -print0)

echo "▸ Signing the app"
if ! sign "$APP"; then
  cat >&2 <<'EOF'
error: the app-level seal failed.

codesign treats directories inside the PyInstaller yt-dlp onedir as bundles.
The development build works around this by signing every nested Mach-O and
leaving the outer seal off. A public release must be assembled differently:
pack the onedir as a signed archive and unpack it on first run, or add a
separate signed helper bundle around it. See docs/signing.md.
EOF
  exit 1
fi

echo "▸ Verifying the signature"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP"

if [[ "${SKIP_NOTARIZE:-0}" == "1" ]]; then
  echo "✓ Signed (notarization skipped)"
  exit 0
fi

if [[ -z "$PROFILE" ]]; then
  echo "error: set NOTARY_PROFILE, or run with SKIP_NOTARIZE=1." >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$DIST/Penguin-$VERSION.dmg"

echo "▸ Creating $DMG"
rm -f "$DMG"
/usr/bin/hdiutil create -volname "Penguin $VERSION" -srcfolder "$APP" \
  -ov -format UDZO "$DMG"
sign "$DMG"

echo "▸ Submitting to the notary service"
/usr/bin/xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait

echo "▸ Stapling"
/usr/bin/xcrun stapler staple "$DMG"
/usr/bin/xcrun stapler validate "$DMG"

echo "▸ Gatekeeper assessment"
/usr/sbin/spctl --assess --type install --verbose=2 "$DMG"

echo "✓ Notarized $DMG"
