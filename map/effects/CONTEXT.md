# Change-impact index

Routing only. "If you are changing X, open these cards." It does not copy
waterfalls; if this index and a card disagree, fix the card.

| If you are changing… | Open | Does not hit |
|---|---|---|
| download state, queue, transitions | [DownloadManager](../objects/app/DownloadManager.md), [Job](../objects/app/Job.md), [AppState](../objects/app/AppState.md), [download](../processes/download.md) | theme, DMG scripts |
| yt-dlp invocation, flags, fixtures | [ArgumentBuilder](../objects/engine/ArgumentBuilder.md), [FormatSelector](../objects/engine/FormatSelector.md), [ProcessRunner](../objects/engine/ProcessRunner.md), [ProgressParser](../objects/engine/ProgressParser.md), `_shared/yt-dlp-flags.md` | probe JSON decode, persistence |
| range/clip downloads, cutting, section progress | [Job](../objects/app/Job.md), [ArgumentBuilder](../objects/engine/ArgumentBuilder.md), [DownloadManager](../objects/app/DownloadManager.md), [ProgressParser](../objects/engine/ProgressParser.md), [ProcessRunner](../objects/engine/ProcessRunner.md), [download](../processes/download.md), `_shared/yt-dlp-flags.md` | probe JSON decode, cookies |
| presets, quality, codec reporting | [FormatSelector](../objects/engine/FormatSelector.md), [MediaInspector](../objects/engine/MediaInspector.md), [AppState](../objects/app/AppState.md) | cancellation, cookies |
| cookies, Yab, browser sessions | [CookiePipeline](../objects/platform/CookiePipeline.md), [cookie-extraction](../processes/cookie-extraction.md), `_shared/yab-cookies.md` | `Store`, partials, releases |
| cancel, retry, resume, quit | [PartialRecovery](../objects/platform/PartialRecovery.md), [resume-and-recovery](../processes/resume-and-recovery.md), [DownloadManager](../objects/app/DownloadManager.md), [Job](../objects/app/Job.md) | cookie jar format, release |
| settings/queue/history persistence | [Store](../objects/platform/Store.md), [Job](../objects/app/Job.md) | partial bytes, cookie jars |
| pinned tools, overrides, scheduled bump | [ToolResolution](../objects/platform/ToolResolution.md), [release](../processes/release.md), `_tools/CONTEXT.md` | format selection, progress parsing |
| build, DMG, tags, GitHub release | [release](../processes/release.md), [ToolResolution](../objects/platform/ToolResolution.md), `_shared/releasing.md`, `_shared/signing.md` | download engine |
| updates, Sparkle, appcast, Check Now | [update-check](../processes/update-check.md), [UpdateController](../objects/app/UpdateController.md), [GitHubRelease](../objects/platform/GitHubRelease.md), `_shared/releasing.md` | download engine, signing identity |
| probe, preview, collections, live links | [ProbeService](../objects/engine/ProbeService.md), [ProbeJSON](../objects/engine/ProbeJSON.md), [Job](../objects/app/Job.md) | progress parser, partials |
| error classification, retry decision | [ErrorClassifier](../objects/engine/ErrorClassifier.md), [ProgressParser](../objects/engine/ProgressParser.md), [DownloadManager](../objects/app/DownloadManager.md) | probe decode, format presets |
| UI, views, theme, menu bar | [AppState](../objects/app/AppState.md), [Job](../objects/app/Job.md), [PenguinApp](../objects/app/PenguinApp.md), [NotificationService](../objects/app/NotificationService.md) | engine internals |
| `penguin://` links, URL scheme, link review | [URLScheme](../objects/app/URLScheme.md), [AppDelegate](../objects/app/AppDelegate.md), [AppState](../objects/app/AppState.md), [Job](../objects/app/Job.md) | download engine, probe JSON decode, history persistence |
| entry points, clipboard, single instance | [AppDelegate](../objects/app/AppDelegate.md), [AppState](../objects/app/AppState.md), [URLScheme](../objects/app/URLScheme.md) | format selection, partials |

## Outside the tree

Owner confirmed 2026-12-06: there are **no out-of-tree consumers** that hardcode
a path into `Sources/`, `Tools/`, `build.sh`, or `_tools/` — no local scripts, no
scheduled jobs, and no agent configs other than those in this repo and in
OpenCode. The parent checkout at `/Users/parjanya/Documents/dev/yt-dlp-gui` is
the same repo, not a separate consumer. GitHub Actions live inside the tree
(`.github/workflows/`).

If a consumer is added later, record its absolute path on the card it lands on —
out-of-tree consumers break silently because nothing in the tree names them.
