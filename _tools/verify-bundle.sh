#!/bin/bash
# Check the assembled Penguin.app for the files, architectures, and metadata the
# app needs at runtime.
set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "usage: $0 /path/to/Penguin.app" >&2
  exit 2
fi

fail=0
note() { printf '  ✓ %s\n' "$1"; }
problem() { printf '  ✗ %s\n' "$1" >&2; fail=1; }

check_file() {
  if [[ -f "$1" && -x "$1" ]]; then note "${1#$APP/}"; else problem "missing or not executable: ${1#$APP/}"; fi
}

check_arch() {
  local archs
  archs=$(/usr/bin/lipo -archs "$1" 2>/dev/null || true)
  if [[ "$archs" == *arm64* ]]; then note "arm64: ${1#$APP/}"; else problem "not arm64: ${1#$APP/} (${archs:-unknown})"; fi
}

echo "Verifying $APP"
check_file "$APP/Contents/MacOS/Penguin"
check_arch "$APP/Contents/MacOS/Penguin"
check_file "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
check_arch "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
check_file "$APP/Contents/Resources/Tools/yt-dlp/yt-dlp_macos"
check_file "$APP/Contents/Resources/Tools/bin/ffmpeg"
check_file "$APP/Contents/Resources/Tools/bin/ffprobe"
check_file "$APP/Contents/Resources/Tools/bin/deno"
check_arch "$APP/Contents/Resources/Tools/bin/ffmpeg"
check_arch "$APP/Contents/Resources/Tools/bin/ffprobe"
check_arch "$APP/Contents/Resources/Tools/bin/deno"

for key in CFBundleIdentifier LSUIElement CFBundleShortVersionString CFBundleVersion SUFeedURL PenguinGitHubRepository; do
  if /usr/libexec/PlistBuddy -c "Print :$key" "$APP/Contents/Info.plist" >/dev/null 2>&1; then
    note "Info.plist $key = $(/usr/libexec/PlistBuddy -c "Print :$key" "$APP/Contents/Info.plist")"
  else
    problem "Info.plist missing $key"
  fi
done

if [[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleURLTypes:0:CFBundleURLSchemes:0" "$APP/Contents/Info.plist" 2>/dev/null)" == "penguin" ]]; then
  note "Info.plist registers the penguin URL scheme"
else
  problem "Info.plist does not register the penguin URL scheme"
fi

sparkle_feed=$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$APP/Contents/Info.plist" 2>/dev/null || true)
sparkle_key=$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$APP/Contents/Info.plist" 2>/dev/null || true)
if [[ -n "$sparkle_feed" && -n "$sparkle_key" && "$sparkle_feed" != *"__"* && "$sparkle_key" != *"__"* ]]; then
  note "Info.plist Sparkle feed and EdDSA public key"
else
  problem "Info.plist is missing SUFeedURL or SUPublicEDKey; in-app updates would be disabled"
fi

if [[ -f "$APP/Contents/Resources/AppIcon.icns" ]]; then
  note "app icon"
else
  problem "missing AppIcon.icns"
fi

if [[ -f "$APP/Contents/Resources/THIRD_PARTY_NOTICES.txt" ]]; then
  note "third-party notices"
else
  problem "missing THIRD_PARTY_NOTICES.txt"
fi

if /usr/bin/codesign --verify --strict "$APP" >/dev/null 2>&1; then
  note "app signature verifies"
elif [[ -f "$APP/Contents/MacOS/Penguin" ]] && /usr/bin/codesign -dv "$APP/Contents/MacOS/Penguin" >/dev/null 2>&1; then
  note "development signature: executable and nested Mach-O signed, app seal missing"
else
  note "unsigned (fine for --no-sign development builds)"
fi

if [[ $fail -ne 0 ]]; then
  echo "Bundle verification failed." >&2
  exit 1
fi
echo "Bundle OK."
