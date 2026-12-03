# FFmpeg build and licensing

## Development build (currently fetched)

`Tools/manifest.json` pins a static `ffmpeg`/`ffprobe` 9.1 arm64 build from
`ffmpeg.martin-riedl.de`. Its configuration enables `--enable-gpl`, `libx264`,
`libx265`, `libmp3lame`, `libopus`, and many other libraries.

This is convenient for development and exercises real remux/merge/audio paths,
but it is a **GPL** build. It must not ship in a public release without the
corresponding GPL obligations (source availability, license text, notices).

## Release build target

For a public release, `scripts/build-ffmpeg.sh` documents an LGPL-only build
from source with a narrow configuration:

- demux/mux + remux to MP4/M4A/MKV/WebM
- native AAC encoder/decoder
- `libmp3lame`, `libopus`, FLAC
- image codecs needed for thumbnail embedding
- no `x264`/`x265`, no `--enable-gpl`

The script is a documented recipe; producing it requires network access and a
toolchain. Penguin invokes FFmpeg as a separate executable, so FFmpeg's license
does not become Penguin's license, but distribution obligations remain for
FFmpeg itself.

## Runtime use

- `--ffmpeg-location` points at the directory containing both binaries.
- `ffmpeg` and `ffprobe` are treated as a pair.
- Downloads that do not need merging/conversion should still work if ffmpeg is
  unavailable; the UI explains which features need it.
- After a download, `ffprobe` inspects the actual container and codecs. Penguin
  never renames a file to `.mp4` unless the container is actually MP4.
