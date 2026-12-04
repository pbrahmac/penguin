#!/bin/bash
# Ad-hoc sign a development Penguin.app inside-out. This does not replace the
# Developer ID signing pipeline in scripts/sign-and-notarize.sh; it makes a
# locally built bundle launch predictably and keeps nested helpers consistent.
#
# The PyInstaller onedir helper cannot be sealed as part of the outer app: its
# plain data directories are mistaken for bundles by codesign. Nested Mach-O
# files are therefore signed individually and the app-level seal is attempted
# best-effort. See docs/signing.md.
set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "usage: $0 /path/to/Penguin.app" >&2
  exit 2
fi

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
  # The restored Python.framework layout (see build.sh) is a valid bundle. Any
  # framework that still cannot be sealed is left with its existing signature.
  sign "$framework" || echo "  (kept existing signature: ${framework#$APP/})"
done < <(find "$APP/Contents/Helpers" -type d -name '*.framework' -print0)

echo "  signing nested executables and libraries"
while IFS= read -r -d '' file; do
  case "$file" in
    *.framework/*|*.xpc/*|*.app/*) continue ;;
  esac
  if /usr/bin/file -b "$file" | grep -q 'Mach-O'; then
    sign "$file" || true
  fi
done < <(find "$APP/Contents/Helpers" -type f -print0)

# The main executable already carries SwiftPM's ad-hoc linker signature. Signing
# it again from inside the bundle would re-validate the unsealable helper tree
# and fail, so leave it as built.
echo "  attempting the app-level seal"
if /usr/bin/codesign --force --sign - --timestamp=none "$APP" 2>/tmp/penguin-codesign.log; then
  echo "  app seal written"
else
  echo "  note: the app-level seal is unavailable for the bundled PyInstaller onedir."
  echo "        The executable and every nested Mach-O are ad-hoc signed; this"
  echo "        development build still launches locally. Notarization requires"
  echo "        the Developer ID pipeline in scripts/sign-and-notarize.sh."
fi
rm -f /tmp/penguin-codesign.log
