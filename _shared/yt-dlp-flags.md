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
| `--download-sections "*H:MM:SS.mmm-H:MM:SS.mmm"` | Accepted. The `*` prefix makes it a time range rather than chapter names. With this build, ranged input switches to the **ffmpeg downloader**: the debug log shows `Invoking ffmpeg downloader` and `ffmpeg -ss <start> -t <length> -i <url>`, so DASH/HLS sources are seeked and only the requested span is read, not the whole item. A 10 s span produced an exactly 10.000 s file in both video and audio modes. |
| `--force-keyframes-at-cuts` | Accepted. Re-encodes around both cut points; video and audio clips both measured exactly 10.000 s with this flag. |
| Ranged ffmpeg input over HTTPS | **Requires a CA bundle.** The bundled ffmpeg does not use the macOS root store, so the ffmpeg downloader fails with `ffmpeg exited with code 251` (certificate verify failed) unless the child environment sets `SSL_CERT_FILE=/etc/ssl/cert.pem`. Verified against YouTube DASH and archive.org. |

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
7. Ranged downloads do **not** emit incremental `download:` progress: the ffmpeg downloader reports only one final `finished` record, followed by postprocess records. However, **ffmpeg itself writes status lines to stderr** (`frame=… time=… speed=… elapsed=…`, separated by carriage returns) for the whole cut. Penguin parses those `time=` values into a determinate `cutting` stage (fraction of the clip, ETA from `speed=`), and falls back to an indeterminate stage if they are ever absent. Because `ProcessRunner` must see them as they happen, it treats both CR and LF as line terminators.
8. **`--print` implies `--quiet`**, and quiet hides ffmpeg's status lines too. The baseline always needs `--print after_move:` for the output path, so clipped invocations append `--no-quiet` (after the print argument) to expose the cut progress. Without it the cut looks hung.
9. A clipped child process needs `SSL_CERT_FILE=/etc/ssl/cert.pem` because ffmpeg, unlike yt-dlp's native downloaders, does not find the macOS roots on its own.
10. **Ranged downloads cannot resume at byte level.** yt-dlp sends them to `FFmpegFD`, which always runs ffmpeg with `-y` into `<name>.mp4.part` and has no resume path. A retry keeps the job's range and temp directory but re-fetches only that bounded span from the start; it never restarts the whole video. This is a downloader limitation, so Penguin must not promise byte-level resume for clips.

## Re-verification

Run `_tools/verify-yt-dlp-behavior.sh` (added in Phase 2) and the canary test before pinning a new yt-dlp release.

## Refreshing the recorded fixtures

`Tests/PenguinCoreTests/Fixtures/probe/archive-org-big-buck-bunny.json` and
`Tests/PenguinCoreTests/Fixtures/run/*` were captured from the pinned build.
After a version bump, refresh them deliberately:

```bash
./_tools/capture-fixtures.sh
swift test --filter RealOutputFixtures
```

The script performs one real ~46 MB Creative Commons download with the same
templates the app uses. `--newline` is required: without it yt-dlp writes
progress records separated by carriage returns rather than new lines. The
real-download canary re-checks these templates end to end, while the fixture
tests guard the decoders when the network is unavailable.
