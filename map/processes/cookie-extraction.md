---
type: process
status: verified
consumes:
  - ../objects/platform/CookiePipeline.md
  - ../objects/platform/ToolResolution.md
produces: []
date: 2026-12-06
branch: 831e7ba
---

# cookie-extraction

An optional, host-filtered cookie jar is prepared for one job and removed when
that job ends.

## Input → Movement → Output

Input: a cookie mode from Settings (None, manual file, browser, Yab) and the
target URL. Movement: read the chosen source into memory, filter to the target
host, serialize a 0600 temp jar, hand a lease to the job, release it at the end.
Output: a jar yt-dlp can use, and no cookie bytes in history, logs or persisted
queue state.

## Why this shape

Copying into a temp jar means the user's file and Yab's database are never
modified, and a lease means cleanup has one owner. Host filtering limits what
leaves the machine; the Yab reader's Chromium-only scope is documented rather
than guessed.

## Steps

1. Mode selection creates a lease — `Sources/PenguinCore/Services/CookieManager.swift:102`, `:125`, `:206`
2. Manual file is parsed, never edited — `:110`, `Sources/PenguinCore/Services/Cookies/NetscapeCookieJar.swift:80`
3. Yab reads Chromium space databases — `Sources/PenguinCore/Services/Cookies/YabCookieSource.swift:103`, `Sources/PenguinCore/Services/Cookies/ChromiumCookieReader.swift:53`
4. Host filter and 0600 serialization — `Sources/PenguinCore/Services/Cookies/NetscapeCookieJar.swift:121`, `Sources/PenguinCore/Services/CookieManager.swift:34`
5. Release removes the temp jar — `Sources/PenguinCore/Services/CookieManager.swift:63-74`

## If you change this

- **Hits:** [CookiePipeline](../objects/platform/CookiePipeline.md), settings UI, `_shared/yab-cookies.md`, the cookie invariant, fixture tests
- **Does not hit:** [download](download.md) state machine itself, [Store](../objects/platform/Store.md), [resume-and-recovery](resume-and-recovery.md)

## Surfaces

| Surface | Role |
|---|---|
| Settings | picks mode, browser, space; Check Access |
| `DownloadManager` | holds and releases the lease |
| Keychain | holds the Yab key |

## See

- Objects: [CookiePipeline](../objects/platform/CookiePipeline.md)
- Source: `Sources/PenguinCore/Services/CookieManager.swift`
