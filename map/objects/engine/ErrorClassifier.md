---
type: object
cluster: engine
universe: live
status: verified
entity: Sources/PenguinCore/Engine/ErrorClassifier.swift
date: 2026-12-06
branch: 831e7ba
---

# ErrorClassifier

Product: "what the failure means". Code: `ErrorClassifier`, which maps
stderr/exit conditions into `DownloadError` kinds.

## Why this shape

A failed download must distinguish "site changed, check for update" from
"network blip, retry once" from "user cancelled". The classifier keeps that
decision out of views and gives [DownloadManager](../app/DownloadManager.md) a
single input for retry and messaging.

## Shape

- Enum and context: `Sources/PenguinCore/Engine/ErrorClassifier.swift:17`, `:3`
- Keyword rules, e.g. bot checks and unavailable video: `:39`, `:111`
- Error taxonomy: `Sources/PenguinCore/Models/DownloadError.swift:124`
- Retry decision: `Sources/PenguinCore/Services/DownloadManager.swift:1344`

Citations: `Sources/PenguinCore/Engine/ErrorClassifier.swift:17,39,111`

## Connected to

- **owns:** the `DownloadError` kind
- **owned-by:** [DownloadManager](../app/DownloadManager.md)
- **joins:** failure UI, diagnostics recorder, automatic retry
- **looks-like-but-is-not:** [ProgressParser](ProgressParser.md) — structured stdout records, not stderr text

## If you change this

- **Hits:** failure card, retry decision, update suggestion, diagnostic messages, error fixture corpus
- **Does not hit:** [ProgressParser](ProgressParser.md), [FormatSelector](FormatSelector.md), [Store](../platform/Store.md)

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | classifies process failure |
| Views | show the failure message |
| Diagnostics | redact and record it |

## See

- Source: `Sources/PenguinCore/Engine/ErrorClassifier.swift`
