#!/bin/bash
# Ad-hoc sign a development Penguin.app inside-out. This does not replace the
# Developer ID signing pipeline in scripts/sign-and-notarize.sh; it makes a
# locally built bundle launch predictably and gives it a valid outer seal.
#
# Pinned helpers live in Contents/Resources/Tools (not Contents/Helpers):
# codesign treats everything under Helpers as nested code, and PyInstaller's
# onedir contains plain data files that cannot be signed as code. Resources are
# sealed as data, so the app-level signature is valid.
set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "usage: $0 /path/to/Penguin.app" >&2
  exit 2
fi

TOOLS="$APP/Contents/Resources/Tools"

sign() {
  /usr/bin/codesign --force --sign - --timestamp=none "$1" >/dev/null 2>&1
}

echo "  signing Sparkle components"
if [[ -d "$APP/Contents/Frameworks/Sparkle.framework" ]]; then
  while IFS= read -r -d '' component; do
    sign "$component"
  done < <(
    find "$APP/Contents/Frameworks/Sparkle.framework" \
      \( -name '*.xpc' -o -name '*.app' -o -name 'Autoupdate' \) -print0
  )
  sign "$APP/Contents/Frameworks/Sparkle.framework"
fi

echo "  signing helper frameworks"
while IFS= read -r -d '' framework; do
  sign "$framework" || echo "  (kept existing signature: ${framework#$APP/})"
done < <(find "$TOOLS" -type d -name '*.framework' -print0)

echo "  signing nested executables and libraries"
while IFS= read -r -d '' file; do
  case "$file" in
    *.framework/*|*.xpc/*|*.app/*) continue ;;
  esac
  if /usr/bin/file -b "$file" | grep -q 'Mach-O'; then
    sign "$file" || true
  fi
done < <(find "$TOOLS" -type f -print0)

echo "  sealing the app"
if ! sign "$APP"; then
  echo "error: the app-level seal failed." >&2
  exit 1
fi
echo "  app seal written"
