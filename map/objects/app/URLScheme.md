---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Support/URLScheme.swift
date: 2026-12-13
branch: main
---

# URL scheme

Product: `penguin://download` links. Code: `URLSchemeRequest`, the tested
grammar for one link, plus the app-side entry that turns a link into an ordinary
preview job.

## Why this shape

Any local app can open a custom scheme, so a link is untrusted input. Parsing
therefore lives in `PenguinCore` (no AppKit, covered by unit tests) and a link
previews before it downloads, like Paste. There is no shell. Two parameters
bend the default flow, both consent-gated. `auto=1` asks to skip the preview,
and `DownloadManager.enqueue` honors it only when the person enabled
`Settings.allowURLSchemeAutoDownload` (off by default) — the gate lives in the
manager, not the parser, so no caller can bypass it. Even then only the
preview is skipped; collections, duplicates, and low-disk warnings still
confirm. `destination=` names the download folder instead of the Settings
one: the parser tilde-expands and standardizes it, the preview card shows the
exact path as the consent step, and unattended use rides on the same auto
opt-in. Unknown parameters are ignored so older Penguin versions keep working
with newer links; a known parameter with an invalid value fails loudly instead
of silently choosing a different quality.

## Shape

- Request fields, clip range, `autoStart`, and `destinationFolder`: `Sources/PenguinCore/Support/URLScheme.swift:6`, `:16`, `:21`
- 8 KB cap, allowed heights, destination length cap: `:45`, `:49`, `:54`
- Parser, action check, unknown-vs-known parameters, `destination` and `auto` grammar: `:59-216` (`destination` at `:163`, `auto` at `:190`)
- Fingerprint (excludes `autoStart`, includes resolved destination) and live-job match: `:225`, `:244`
- Failure cases and user-facing messages: `:273`, `:286`
- The auto-start gate itself: `Sources/PenguinCore/Services/DownloadManager.swift:343`
  (`previewConfirmed: autoStart && settings.allowURLSchemeAutoDownload`); the
  per-job destination is resolved through `Job.resolvedDestinationFolder`
  (`Sources/PenguinCore/Models/Job.swift:304`)

## The path of one link

1. `Info.plist` registers `CFBundleURLTypes` with the `penguin` scheme
   (`Packaging/Info.plist:55`); `_tools/verify-bundle.sh` checks it.
2. macOS delivers the URL to `application(_:open:)`
   (`Sources/Penguin/App/AppDelegate.swift:29`). If another copy already owns
   the queue, the link is forwarded on
   `com.penguin.Penguin.forwardedURL` and this copy quits
   (`:12-54`, `:82`).
3. `AppState.handleURLScheme` rate-limits, suppresses an immediate repeat,
   parses, and finds an identical live job (`AppState.swift:330`, `:382`).
   Identical live job → the window shows it instead of queueing twice — unless
   the repeat carries `auto=1` (and Settings allows it), which confirms a
   parked preview or lets `reconcileIncomingLink` confirm it when it parks.
4. A new request is enqueued with `mode`, `preset`, `maxHeight`,
   `audioFormat`, `clip`, `autoStart`, and `destinationFolder` (stored on the
   job; collection children and retries inherit it); the manager probes and
   parks it at `awaitingConfirmation` — except an allowed auto-start job,
   whose `previewConfirmed` is set at enqueue so it flows straight past the
   preview (but not past the collection/duplicate/low-disk gates that follow
   it).
5. `URLSchemeWindowController` opens `IncomingLinkView`, which hosts the same
   `PendingCard` the popover uses (`WindowControllers.swift:69`,
   `IncomingLinkView.swift:7`, `JobViews.swift:8`). Confirming or cancelling
   closes the window; the queue carries on. An auto-start job opens no window
   for its skipped preview; the window still appears for a gate it cannot skip
   or for a probing/download failure.

## Connected to

- **owns:** link grammar, known-parameter validation, link fingerprint
- **owned-by:** `AppDelegate` (delivery) and `AppState` (acceptance)
- **joins:** [AppState](AppState.md), [DownloadManager](DownloadManager.md), [Job](Job.md), [ClipRange](ClipRange.md), `URLValidation`
- **looks-like-but-is-not:** the clipboard suggestion — same "one link" shape, but a pasteboard read rather than an external request

## If you change this

- **Hits:** README automation examples, `CFBundleURLTypes`, `verify-bundle.sh`,
  the link review window, de-duplication against queued jobs, `URLSchemeTests`
- **Does not hit:** probe JSON decoding, argument building, progress parsing,
  history persistence (a link stores exactly the same job as Paste)

## Surfaces

| Surface | Role |
|---|---|
| `penguin://download` | one link per invocation; `url` required |
| `auto=1` | skip the preview, only when the Settings opt-in is on; never skips collection/duplicate/low-disk gates |
| `destination=` | absolute or `~/…` folder for this job (created if missing); shown in the preview; unattended only under the auto opt-in |
| Review window | same preview card; the consent gate for an untrusted scheme |
| Queue | receives a normal job, so retry/duplicates/history behave identically |

## See

- Source: `Sources/PenguinCore/Support/URLScheme.swift`
- Tests: `Tests/PenguinCoreTests/CoreTests.swift` (`URL scheme`)
- Product text: `README.md` → “Sending links from scripts and Shortcuts”
