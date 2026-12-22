#!/bin/bash
# Build a Sparkle appcast from release archives in dist/.
#
# Sparkle ships `generate_appcast` and `sign_update` inside its release archive
# (https://github.com/sparkle-project/Sparkle/releases). Point SPARKLE_BIN at
# the extracted `bin/` directory, or put the tools on PATH.
#
# Usage:
#   SPARKLE_BIN=/path/to/Sparkle/bin \
#   DOWNLOAD_URL_PREFIX=https://github.com/pbrahmac/penguin/releases/download/v0.2.1/ \
#   _tools/make-appcast.sh dist/sparkle
#
# The EdDSA private key stays in the login Keychain. `generate_appcast` finds it
# automatically; it never belongs in the repository. In CI, set
# SPARKLE_PRIVATE_KEY to the base64 key exported with `generate_keys -x`; it is
# piped to generate_appcast without writing a key file.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCHIVE_DIR="${1:-$ROOT/dist}"
FEED_NAME="${FEED_NAME:-appcast.xml}"
DOWNLOAD_URL_PREFIX="${DOWNLOAD_URL_PREFIX:-}"

GENERATE="${SPARKLE_BIN:+$SPARKLE_BIN/}generate_appcast"
if ! command -v "$GENERATE" >/dev/null 2>&1; then
  cat >&2 <<'EOF'
error: generate_appcast not found.

Download Sparkle from https://github.com/sparkle-project/Sparkle/releases,
extract it, and run:

  SPARKLE_BIN=/path/to/Sparkle/bin _tools/make-appcast.sh dist

Generate the signing key once with:

  /path/to/Sparkle/bin/generate_keys
EOF
  exit 1
fi

if [[ ! -d "$ARCHIVE_DIR" ]]; then
  echo "error: archive directory not found: $ARCHIVE_DIR" >&2
  exit 1
fi

mkdir -p "$ARCHIVE_DIR"
echo "▸ Updating $ARCHIVE_DIR/$FEED_NAME"
args=(--download-url-prefix "$DOWNLOAD_URL_PREFIX" -o "$ARCHIVE_DIR/$FEED_NAME")
if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
  clean_key="$(printf '%s' "$SPARKLE_PRIVATE_KEY" | tr -d '\r\n')"
  args+=(--ed-key-file -)
  printf '%s\n' "$clean_key" | "$GENERATE" "${args[@]}" "$ARCHIVE_DIR"
else
  "$GENERATE" "${args[@]}" "$ARCHIVE_DIR"
fi

echo "✓ Wrote $ARCHIVE_DIR/$FEED_NAME"
echo "  Host the archive and appcast together, then set SPARKLE_FEED_URL when"
echo "  building: SPARKLE_FEED_URL=https://example.com/appcast.xml ./build.sh"
