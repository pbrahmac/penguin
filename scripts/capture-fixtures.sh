#!/bin/bash
# Refresh the recorded yt-dlp fixtures used by Tests/PenguinCoreTests.
# This performs a real ~46 MB download from archive.org, so run it deliberately
# after changing the pinned yt-dlp version, not in the normal test loop.
#
# Usage:
#   ./scripts/capture-fixtures.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
YTDLP="$ROOT/Tools/yt-dlp/yt-dlp_macos"
FIXTURES="$ROOT/Tests/PenguinCoreTests/Fixtures"
URL="https://archive.org/details/BigBuckBunny_124"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

[[ -x "$YTDLP" ]] || {
  echo "error: run scripts/fetch-tools.sh first" >&2
  exit 1
}

mkdir -p "$FIXTURES/probe" "$FIXTURES/run"

echo "▸ Capturing probe JSON"
"$YTDLP" --ignore-config --no-update --no-plugin-dirs --color never \
  --no-playlist --dump-single-json -- "$URL" \
  > "$FIXTURES/probe/archive-org-big-buck-bunny.json"

echo "▸ Capturing a real download with the app's templates"
"$YTDLP" --ignore-config --no-update --no-plugin-dirs --color never \
  --no-playlist --newline -f 0 \
  --paths "temp:$TMP/temp" --paths "home:$TMP/out" \
  -o '%(title).150B [%(id)s].%(ext)s' \
  --no-overwrites --no-continue --progress \
  --progress-template 'download:fxdl %(progress)j' \
  --progress-template 'postprocess:fxpp %(progress)j' \
  --print 'after_move:fxpath %(filepath)s' \
  --extract-audio --audio-format m4a \
  --ffmpeg-location "$ROOT/Tools/bin" \
  -- "$URL" > "$TMP/stdout.txt" 2> "$TMP/stderr.txt"

python3 - "$TMP" "$FIXTURES/run" <<'PY'
import pathlib
import re
import sys

temp, dest = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])

def normalize(text: str) -> str:
    text = re.sub(rf'{re.escape(str(temp))}/temp', '/tmp/penguin-fixture/temp', text)
    text = re.sub(rf'{re.escape(str(temp))}/out', '/tmp/penguin-fixture/out', text)
    return text

stdout = normalize((temp / "stdout.txt").read_text(encoding="utf-8"))
stderr = normalize((temp / "stderr.txt").read_text(encoding="utf-8"))
(dest / "download-stdout.txt").write_text(stdout, encoding="utf-8")
(dest / "download-stderr.txt").write_text(stderr, encoding="utf-8")

lines = [line for line in stdout.splitlines() if line.startswith("fxdl ")]
sample = lines[:2] + lines[len(lines) // 2:len(lines) // 2 + 2] + lines[-2:]
sample += [line for line in stdout.splitlines() if line.startswith("fxpath ")]
(dest / "progress-sample.txt").write_text("\n".join(sample) + "\n", encoding="utf-8")

if len(lines) < 5:
    raise SystemExit("expected at least five download progress records")
PY

echo "▸ Capturing representative failure output"
{
  "$YTDLP" --ignore-config --no-update --no-plugin-dirs --color never \
    --no-playlist --simulate -- "notaurl" 2>&1 || true
  "$YTDLP" --ignore-config --no-update --no-plugin-dirs --color never \
    --no-playlist --simulate -- \
    "https://archive.org/details/definitely-not-a-real-item-xyz" 2>&1 || true
  "$YTDLP" --ignore-config --no-update --no-plugin-dirs --color never \
    --no-playlist --simulate -- \
    "https://www.youtube.com/watch?v=AAAAAAAAAAA" 2>&1 || true
  echo "ERROR: unable to download video data: HTTP Error 403: Forbidden"
  echo "ERROR: Postprocessing: Conversion failed!"
} > "$FIXTURES/run/error-corpus.txt"

echo "✓ Refreshed $FIXTURES"
echo "  Run: swift test --filter RealOutputFixtures"
