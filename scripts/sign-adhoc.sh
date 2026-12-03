#!/bin/bash
# Ad-hoc sign a development Penguin.app inside-out. This does not replace the
# Developer ID signing pipeline in scripts/sign-and-notarize.sh; it only makes a
# locally built bundle launch predictably and keeps nested helpers consistent.
set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "usage: $0 /path/to/Penguin.app" >&2
  exit 2
fi

echo "  signing nested executables and libraries"
while IFS= read -r -d '' file; do
  # Framework contents are signed as a bundle below.
  case "$file" in
    *.framework/*) continue ;;
  esac
  if /usr/bin/file -b "$file" | grep -q 'Mach-O'; then
    /usr/bin/codesign --force --sign - --timestamp=none "$file" >/dev/null 2>&1 || true
  fi
done < <(find "$APP/Contents/Helpers" -type f -print0)

echo "  signing nested frameworks"
while IFS= read -r -d '' framework; do
  # PyInstaller's Python.framework uses copied version directories rather than
  # symlinks, which codesign reports as "ambiguous". Its binary already carries
  # an ad-hoc signature; the app-level signature seals the bundle.
  /usr/bin/codesign --force --sign - --timestamp=none "$framework" >/dev/null 2>&1     || echo "  (kept existing signature: ${framework#$APP/})"
done < <(find "$APP/Contents/Helpers" -type d -name '*.framework' -print0)

echo "  signing app"
/usr/bin/codesign --force --sign - --timestamp=none "$APP" >/dev/null

echo "  verifying"
/usr/bin/codesign --verify --deep --strict "$APP"
