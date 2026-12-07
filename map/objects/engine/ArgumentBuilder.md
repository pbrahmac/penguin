---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/ArgumentBuilder.swift
date: 2026-12-06
branch: 831e7ba
---

# ArgumentBuilder

Product: "how Penguin asks yt-dlp". Code: `ArgumentBuilder`, which builds the
argument array from settings and a job.

## Why this shape

Arguments are an array, never a shell string, so no user input is interpolated.
The progress and print templates prefix every machine record with a per-run
nonce; that is the only reason [ProgressParser](ProgressParser.md) can treat
untrusted output as structured data. `--ignore-config` keeps a personal yt-dlp
config from changing behavior.

## Shape

- Enum: `Sources/PenguinCore/Engine/ArgumentBuilder.swift:6`
- Nonce-tagged progress templates: `:44-45`
- `after_move` path print: `:46`
- Baseline flags and verification notes: `_shared/spec.md` Appendix A
- Flag evidence: `_shared/yt-dlp-flags.md`

Citations: `Sources/PenguinCore/Engine/ArgumentBuilder.swift:6,44,46`

## Connected to

- **owns:** the argv for probe and download
- **owned-by:** [DownloadManager](../app/DownloadManager.md) and `ProbeService`
- **joins:** [FormatSelector](FormatSelector.md), [ProcessRunner](ProcessRunner.md), [ProgressParser](ProgressParser.md)
- **looks-like-but-is-not:** `ResolvedTools` — that decides *which* executable, not what arguments

## If you change this

- **Hits:** [ProgressParser](ProgressParser.md) tags, [ProcessRunner](ProcessRunner.md), fixture corpus, `_shared/yt-dlp-flags.md`, canary tests
- **Does not hit:** probe JSON decoding, UI views, persistence

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` / `ProbeService` | call it |
| Tests | assert the exact argv |

## See

- Source: `Sources/PenguinCore/Engine/ArgumentBuilder.swift`
