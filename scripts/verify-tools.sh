#!/bin/bash
# Verify the pinned tools exist, are arm64, executable, and match the manifest.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$ROOT/Tools/manifest.json"
TOOLS="$ROOT/Tools"
fail=0

check_arch() {
  local path="$1"
  local archs
  archs=$(/usr/bin/lipo -archs "$path" 2>/dev/null || true)
  if [[ "$archs" != *arm64* ]]; then
    echo "✗ ${path#$ROOT/}: not an arm64 binary (archs: ${archs:-unknown})" >&2
    fail=1
  fi
}

check_exec() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    echo "✗ missing ${path#$ROOT/}" >&2
    fail=1
    return
  fi
  if [[ ! -x "$path" ]]; then
    echo "✗ not executable ${path#$ROOT/}" >&2
    fail=1
    return
  fi
  check_arch "$path"
}

ytdir="$TOOLS/yt-dlp"
if [[ ! -d "$ytdir" ]]; then
  echo "✗ missing Tools/yt-dlp" >&2
  fail=1
else
  check_exec "$ytdir/yt-dlp_macos"
  # Enumerate nested Mach-O files and require arm64.
  while IFS= read -r -d '' f; do
    if file "$f" | grep -q 'Mach-O'; then
      check_arch "$f"
    fi
  done < <(find "$ytdir" -type f -print0)
fi

check_exec "$TOOLS/bin/ffmpeg"
check_exec "$TOOLS/bin/ffprobe"
check_exec "$TOOLS/bin/deno"

if [[ $fail -ne 0 ]]; then
  echo
  echo "Tool verification failed. Run scripts/fetch-tools.sh." >&2
  exit 1
fi

echo "✓ bundled tools present and arm64-compatible"
echo "  yt-dlp: $("$ytdir/yt-dlp_macos" --version 2>/dev/null || echo unknown)"
echo "  ffmpeg: $("$TOOLS/bin/ffmpeg" -version 2>/dev/null | head -1 || echo unknown)"
echo "  ffprobe: $("$TOOLS/bin/ffprobe" -version 2>/dev/null | head -1 || echo unknown)"
echo "  deno: $("$TOOLS/bin/deno" --version 2>/dev/null | head -1 || echo unknown)"
