---
type: object
cluster: app
universe: live
status: verified
entity: Sources/PenguinCore/Support/URLScheme.swift
date: 2026-12-07
branch: feature/url-scheme
---

# URL scheme

Product: `penguin://download` links. Code: `URLSchemeRequest`, the tested
grammar for one link, plus the app-side entry that turns a link into an ordinary
preview job.

## Why this shape

Any local app can open a custom scheme, so a link is untrusted input. Parsing
therefore lives in `PenguinCore` (no AppKit, covered by unit tests) and a link
can only do what Paste can: enqueue a job and show a preview. There is no
destination parameter, no shell, and no auto-start. Unknown parameters are
ignored so older Penguin versions keep working with newer links; a known
parameter with an invalid value fails loudly instead of silently choosing a
different quality.

## Shape

- Request fields and clip range: `Sources/PenguinCore/Support/URLScheme.swift:6`
- 8 KB cap and allowed heights: `:32`, `:36` (uniformly 360–2160)
- Parser, action check, unknown-vs-known parameters: `:41-147`
- Fingerprint and live-job match used for de-duplication: `:150`, `:167`
- Failure cases and user-facing messages: `:194`, `:207`

## The path of one link

1. `Info.plist` registers `CFBundleURLTypes` with the `penguin` scheme
   (`Packaging/Info.plist:55`); `_tools/verify-bundle.sh` checks it.
2. macOS delivers the URL to `application(_:open:)`
   (`Sources/Penguin/App/AppDelegate.swift:29`). If another copy already owns
   the queue, the link is forwarded on
   `com.penguin.Penguin.forwardedURL` and this copy quits
   (`:12-54`, `:82`).
3. `AppState.handleURLScheme` rate-limits, suppresses an immediate repeat,
   parses, and finds an identical live job (`AppState.swift:258`, `:357`).
   Identical live job → the window shows it instead of queueing twice.
4. A new request is enqueued with `mode`, `preset`, `maxHeight`,
   `audioFormat`, and `clip` (`:308-355`); the manager probes and parks it at
   `awaitingConfirmation`.
5. `URLSchemeWindowController` opens `IncomingLinkView`, which hosts the same
   `PendingCard` the popover uses (`WindowControllers.swift:69`,
   `IncomingLinkView.swift:7`, `JobViews.swift:8`). Confirming or cancelling
   closes the window; the queue carries on.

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
| Review window | same preview card; the consent gate for an untrusted scheme |
| Queue | receives a normal job, so retry/duplicates/history behave identically |

## See

- Source: `Sources/PenguinCore/Support/URLScheme.swift`
- Tests: `Tests/PenguinCoreTests/CoreTests.swift` (`URL scheme`)
- Product text: `README.md` → “Sending links from scripts and Shortcuts”
