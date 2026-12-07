---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/FormatSelector.swift
date: 2026-12-06
branch: 831e7ba
---

# FormatSelector

Product: "Compatible / Best" presets. Code: `FormatSelector`, a pure builder of
yt-dlp format selectors.

## Why this shape

The Compatible preset promises Mac-playable output, so the height cap must be
applied to **every** fallback branch. A cap on only the first branch would let a
1080p request silently fall back to a 4K VP9 file QuickTime cannot play.

## Shape

- Enum and purity note: `Sources/PenguinCore/Engine/FormatSelector.swift:15-18`
- Cap used in every branch: `:34-35`, `:45-47`
- Compatible AVC/AAC pair first: `:47`
- Presets and max height: `Sources/PenguinCore/Models/Enums.swift:17`, `Sources/PenguinCore/Models/Settings.swift:9`

Citations: `Sources/PenguinCore/Engine/FormatSelector.swift:15,34,47`

## Connected to

- **owns:** the format-selector string only
- **owned-by:** [ArgumentBuilder](ArgumentBuilder.md)
- **joins:** `VideoPreset`, `Settings.maxHeight`, [MediaInspector](MediaInspector.md) for reporting actual codecs
- **looks-like-but-is-not:** `MediaInspector` — that reports what was actually downloaded

## If you change this

- **Hits:** [ArgumentBuilder](ArgumentBuilder.md), settings UI, preview height list, compatibility hint in the UI
- **Does not hit:** [ProcessRunner](ProcessRunner.md), probe JSON decode, [ProgressParser](ProgressParser.md)

## Surfaces

| Surface | Role |
|---|---|
| `ArgumentBuilder` | consumes the selector |
| Settings / preview | choose preset and cap |

## See

- Source: `Sources/PenguinCore/Engine/FormatSelector.swift`
