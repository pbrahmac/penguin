---
type: object
cluster: platform
universe: live
status: verified
entity: Sources/PenguinCore/Services/CookieManager.swift
date: 2026-12-06
branch: 831e7ba
---

# Cookie pipeline

Product: "optional browser sessions". Code: `CookieManager` with
`YabCookieSource`, `ChromiumCookieReader` and `NetscapeCookieJar`.

## Why this shape

The user's cookie file and Yab's database are never modified: each mode produces
a temporary, host-filtered, 0600 jar that is released when the job ends. That is
what makes cookies opt-in secrets rather than persisted state, and it keeps
"Yab Chromium only" an explicit, documented limit rather than a guess.

## Shape

- `CookieManager` actor and lease release: `Sources/PenguinCore/Services/CookieManager.swift:36`, `:63-74`
- Mode preparation: `:102` manual, `:125` browser, `:206` Yab
- Yab source and jar: `Sources/PenguinCore/Services/Cookies/YabCookieSource.swift:57`, `:103`
- Chromium reader, temp copy and decryption: `Sources/PenguinCore/Services/Cookies/ChromiumCookieReader.swift:43`, `:53`, `:67`, `:315`
- Netscape jar and host filter: `Sources/PenguinCore/Services/Cookies/NetscapeCookieJar.swift:39`, `:121`
- Yab evidence: `_shared/yab-cookies.md`

Citations: `Sources/PenguinCore/Services/CookieManager.swift:36,63,206`

## Connected to

- **owns:** per-job `CookieLease`, temp jars, the Yab Keychain key cache
- **owned-by:** [DownloadManager](../app/DownloadManager.md)
- **joins:** cookie settings UI, `YabAccessCheck`, the Yab spike notes
- **looks-like-but-is-not:** `NetworkConfig` — proxy settings, not credentials

## If you change this

- **Hits:** [DownloadManager](../app/DownloadManager.md) lease lifecycle, settings UI, `_shared/yab-cookies.md`, the "cookies never enter logs/history" invariant, fixture tests
- **Does not hit:** [Store](Store.md), [PartialRecovery](PartialRecovery.md), [GitHubRelease](GitHubRelease.md)

## Surfaces

| Surface | Role |
|---|---|
| `DownloadManager` | prepares and releases the lease |
| Settings | chooses mode, browser, space, Check Access |
| Keychain | holds the Yab encryption key |

## See

- Source: `Sources/PenguinCore/Services/CookieManager.swift`
