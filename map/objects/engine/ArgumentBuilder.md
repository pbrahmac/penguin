---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/ArgumentBuilder.swift
date: 2026-12-07
branch: fix/clip-progress-quiet
---

# ArgumentBuilder

Product: "how Penguin asks yt-dlp". Code: `ArgumentBuilder`, which builds the
argument array from settings and a job.

## Why this shape

Arguments are an array, never a shell string, so no user input is interpolated.
The progress and print templates prefix every machine record with a per-run
nonce; that is the only reason [ProgressParser](ProgressParser.md) can treat
untrusted output as structured data. `--ignore-config` keeps a personal yt-dlp
config from changing behavior. A clipped job gets its range through
`--download-sections`; the range bytes are reserved inside the same title
budget, so filenames do not grow without bound.

## Shape

- Enum and full-item filename template: `Sources/PenguinCore/Engine/ArgumentBuilder.swift:6`, `:7`
- Clip-aware filename budget: `:12-16`
- Clip arguments and keyframe forcing: `:57-62`
- Output template: `:68`
- Nonce-tagged progress templates: `:73-74`
- `--no-quiet` for clipped runs, so ffmpeg's cut progress is not hidden by `--print`: `:75-82`
- `SSL_CERT_FILE` for the ffmpeg downloader: `:18-35`
- Baseline flags and verification notes: `_shared/spec.md` Appendix A
- Flag evidence, including clip downloader behavior: `_shared/yt-dlp-flags.md`

Citations: `Sources/PenguinCore/Engine/ArgumentBuilder.swift:6,57,73`

## Connected to

- **owns:** the argv and child environment for probe and download
- **owned-by:** [DownloadManager](../app/DownloadManager.md) and `ProbeService`
- **joins:** [ClipRange](../app/ClipRange.md), [FormatSelector](FormatSelector.md), [ProcessRunner](ProcessRunner.md), [ProgressParser](ProgressParser.md)
- **looks-like-but-is-not:** `ResolvedTools` — that decides *which* executable, not what arguments

## If you change this

- **Hits:** [ProgressParser](ProgressParser.md) tags, [ProcessRunner](ProcessRunner.md), fixture corpus, `_shared/yt-dlp-flags.md`, canary tests, clip filename/duplicate behavior
- **Does not hit:** probe JSON decoding, UI views, persistence

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` / `ProbeService` | call it |
| Tests | assert the exact argv |

## See

- Source: `Sources/PenguinCore/Engine/ArgumentBuilder.swift`
