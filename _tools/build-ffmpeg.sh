#!/bin/bash
# Build an LGPL-only ffmpeg/ffprobe pair for a public Penguin release.
#
# The development manifest pins a GPL build for convenience; that build must
# not ship publicly without GPL compliance. This recipe produces the narrower
# configuration described in _shared/ffmpeg-build.md.
#
# Requires: Xcode command-line tools, pkg-config, lame, and opus.
#   brew install pkg-config lame opus
#
# Usage:
#   ./_tools/build-ffmpeg.sh            # build into Tools/ffmpeg-lgpl
#   FFMPEG_VERSION=9.1 ./_tools/build-ffmpeg.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${FFMPEG_VERSION:-9.1}"
WORK="${WORK_DIR:-$ROOT/build/ffmpeg-src}"
PREFIX="${PREFIX:-$ROOT/Tools/ffmpeg-lgpl}"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"

for tool in curl pkg-config make; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "error: $tool is required" >&2
    exit 1
  }
done

for library in lame opus; do
  if ! pkg-config --exists "$library"; then
    echo "error: $library not found. Install it with: brew install $library" >&2
    exit 1
  fi
done

mkdir -p "$WORK" "$PREFIX"
ARCHIVE="$WORK/ffmpeg-$VERSION.tar.xz"
SOURCE="$WORK/ffmpeg-$VERSION"

if [[ ! -f "$ARCHIVE" ]]; then
  echo "▸ Downloading FFmpeg $VERSION source"
  curl -fL --retry 3 \
    "https://ffmpeg.org/releases/ffmpeg-$VERSION.tar.xz" \
    -o "$ARCHIVE"
fi

if [[ ! -d "$SOURCE" ]]; then
  echo "▸ Extracting"
  tar -xf "$ARCHIVE" -C "$WORK"
fi

cd "$SOURCE"

echo "▸ Configuring LGPL-only build"
./configure \
  --prefix="$PREFIX" \
  --arch=arm64 \
  --target-os=darwin \
  --disable-gpl \
  --disable-nonfree \
  --disable-doc \
  --disable-debug \
  --disable-ffplay \
  --disable-shared \
  --enable-static \
  --enable-libmp3lame \
  --enable-libopus \
  --enable-videotoolbox \
  --enable-audiotoolbox

echo "▸ Building with $JOBS jobs"
make -j"$JOBS"
make install

echo "▸ Verifying"
"$PREFIX/bin/ffmpeg" -version | head -1
"$PREFIX/bin/ffprobe" -version | head -1
if "$PREFIX/bin/ffmpeg" -version | grep -q -- '--enable-gpl'; then
  echo "error: the produced binary reports a GPL configuration" >&2
  exit 1
fi

cat <<EOF

✓ LGPL FFmpeg built in $PREFIX

To package it, replace the URL/sha256 in Tools/manifest.json with a hosted
archive of these two binaries and update _shared/ffmpeg-build.md with the exact
configure line above.
EOF
