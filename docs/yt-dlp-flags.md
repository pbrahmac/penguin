# yt-dlp flags verified against the pinned build

Pinned version: **2026.11.23** (`Tools/yt-dlp/yt-dlp_macos`, onedir build).
Verified on macOS 27.2.1 / arm64.
Test media: `https://archive.org/details/BigBuckBunny_124` (Creative Commons, 46 MB combined OGV format).

## Results

| Item | Result |
| --- | --- |
| `--ignore-config` | Accepted; no user config is read. |
| `--no-update` | Accepted (default; explicit is fine). |
| `--no-plugin-dirs` | Accepted. Clears plugin directories. |
| `--cache-dir <dir>` | Accepted. |
| `--color never` | Accepted. No ANSI escapes in captured output. |
| `--no-mtime` | Accepted. |
| `--newline` | Accepted. |
| `--js-runtimes deno:<path>` | Accepted. Used for the spike probe; no error with the bundled Deno 2.9.8. |
| `--ffmpeg-location <dir>` | Accepted with the directory containing `ffmpeg`/`ffprobe`. |
| `--paths temp:<abs>` + `--paths home:<abs>` | Works with **absolute** paths. All `.part`/intermediate files stay in the temp directory; the final file is moved to home. Relative paths are resolved unexpectedly (temp relative to home), so Penguin always passes absolutes. |
| `-o '%(title).150B [%(id)s].%(ext)s'` | Accepted; byte truncation works. |
| `--no-overwrites --continue` | Accepted. Partials in the job temp directory are resumed instead of restarted; the final file still moves to the destination. |
| `--progress` | Accepted. |
| `--progress-template 'download:<nonce>dl %(progress)j'` | Emits `<nonce>dl {json}` on **stdout**. The `download:` prefix is a selector and is stripped. |
| `--progress-template 'postprocess:<nonce>pp %(progress)j'` | Emits `<nonce>pp {json}` on **stderr**. Contains `status` and `postprocessor`. |
| `--print 'after_move:<nonce>path %(filepath)s'` | Emits `<nonce>path <absolute path>` on stdout after the final move. **Does not imply simulate**; the download proceeded normally. |
| `--no-playlist` | Accepted. |
| `--flat-playlist --lazy-playlist --playlist-end N` | Accepted for bounded collection probing. |
| `--dump-single-json` | Accepted; single JSON object on stdout, warnings/errors on stderr. |
| `--socket-timeout`, `--retries`, `--fragment-retries` | Accepted. |
| `--cookies <jar>` | Accepted (per-job temp jar). |
| `--embed-metadata`, `--embed-thumbnail` | Accepted for audio (requires ffmpeg). |
| `--extract-audio`, `--audio-format` | Accepted; `best` means keep the source codec/container where possible. |
| `--merge-output-format mp4` | Accepted; a merge preference only. |

## Progress JSON shape

Download records contain (when available): `status`, `downloaded_bytes`, `total_bytes`/`total_bytes_estimate`, `speed`, `eta`, `elapsed`, `filename`, `tmpfilename`, `_percent`, plus display strings. `status` is `downloading` or `finished`.

Postprocess records contain `status` (`started`/`finished`), `postprocessor`, and `_default_template`.

## Consequences for Penguin

1. Machine records are `<nonce>dl <json>`, `<nonce>pp <json>`, and `<nonce>path <path>`. The parser requires the exact per-run nonce and tag; unprefixed lines are untrusted text.
2. Progress records arrive on both stdout and stderr, so **both pipes must be parsed**.
3. `--print after_move:` can be used in a real download; no `--no-simulate` workaround is needed with this version. We still keep `--no-simulate` out of the baseline unless a future pinned version changes behavior.
4. `--paths` must always receive absolute paths.
5. The probe JSON for a single archive.org item includes `formats` with video-only fields; format selection must tolerate missing `vcodec`/`acodec`.
6. `--ffmpeg-location` should be the directory containing both ffmpeg and ffprobe.

## Re-verification

Run `scripts/verify-yt-dlp-behavior.sh` (added in Phase 2) and the canary test before pinning a new yt-dlp release.

## Refreshing the recorded fixtures

`Tests/PenguinCoreTests/Fixtures/probe/archive-org-big-buck-bunny.json` and
`Tests/PenguinCoreTests/Fixtures/run/*` were captured from the pinned build.
After a version bump, refresh them deliberately:

```bash
./scripts/capture-fixtures.sh
swift test --filter RealOutputFixtures
```

The script performs one real ~46 MB Creative Commons download with the same
templates the app uses. `--newline` is required: without it yt-dlp writes
progress records separated by carriage returns rather than new lines. The
real-download canary re-checks these templates end to end, while the fixture
tests guard the decoders when the network is unavailable.
