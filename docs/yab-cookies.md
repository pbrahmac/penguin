# Yab cookie storage — spike findings

Observed on 2026-12-02 against the installed Yab on this Mac (Chromium 156.0.8078.48 per `RunningChromeVersion`).

## Locations

- Yab data: `~/Library/Application Support/Yab/`
- Chromium profile roots: `~/Library/Application Support/Yab/Chromium/space-<physical-uuid>/`
- Cookie database: `.../space-<physical-uuid>/Cookies` (SQLite), with `Cookies-journal` / `Cookies-shm` / `Cookies-wal` siblings when present.
- Profile metadata: `~/Library/Application Support/Yab/ChromiumProfiles/<physical-uuid>-shared.json`
  - Observed content: `{"generation":"initial","physical":"00000000-0000-0000-0000-000000000001","version":2,"provenance":"fresh","logical":"00000000-0000-0000-0000-000000000001","shared":true}`
  - `shared: true` means the observed configuration shares one physical Chromium profile. The reader must therefore handle a shared profile as well as one directory per space.
- Space metadata: `~/Library/Application Support/Yab/spaces.json` (array of objects with `id`, `name`, etc.). The space `id` is **not** the physical Chromium directory name in the observed install, so do not assume they match.
- There is also `~/Library/Application Support/Yab/engine-cookies/` containing JSON files. These appear to belong to another engine/session layer and are **not** the Chromium SQLite cookie DB. Penguin's v1 Yab support reads the Chromium DB only.

## Cookie database schema (observed version 24)

```sql
CREATE TABLE cookies(
  creation_utc INTEGER NOT NULL,
  host_key TEXT NOT NULL,
  top_frame_site_key TEXT NOT NULL,
  name TEXT NOT NULL,
  value TEXT NOT NULL,
  encrypted_value BLOB NOT NULL,
  path TEXT NOT NULL,
  expires_utc INTEGER NOT NULL,
  is_secure INTEGER NOT NULL,
  is_httponly INTEGER NOT NULL,
  last_access_utc INTEGER NOT NULL,
  has_expires INTEGER NOT NULL,
  is_persistent INTEGER NOT NULL,
  priority INTEGER NOT NULL,
  samesite INTEGER NOT NULL,
  source_scheme INTEGER NOT NULL,
  source_port INTEGER NOT NULL,
  last_update_utc INTEGER NOT NULL,
  source_type INTEGER NOT NULL,
  has_cross_site_ancestor INTEGER NOT NULL
);
```

`meta` reports `version = 24`, `last_compatible_version = 24`.
All sampled rows had `encrypted_value` populated (`value` empty), with `v10`-style prefixes.
`expires_utc` is microseconds since 1601-01-01.

## Keychain

A generic-password item named **`Yab Safe Storage`** exists in the login keychain. No "Yab Chromium Safe Storage" item was found. The reader uses:
1. service `Yab Safe Storage` (primary), then
2. an optional fallback list (`Chromium Safe Storage`, `Chrome Safe Storage`) only when explicitly allowed.

Key derivation (Chromium on macOS): `PBKDF2-HMAC-SHA1(password, "saltysalt", 1003 iterations, 16-byte key)`; AES-128-CBC with a 16-space IV. Newer Chromium prefixes the plaintext with a 32-byte SHA-256 host hash; detect by database meta version and/or plaintext layout.

The app requests the keychain item at extraction time and treats denial as a
retryable setup error. `ChromiumCookieReader` caches the derived key for the
lifetime of the process, so a queue of downloads prompts at most once per launch.
Settings › Cookies › Yab has a **Check Access** button that performs the prompt
and decryption check before a download. A validly signed app (the development
build now has one) can remember “Always Allow”; an unsigned or broken bundle
cannot.

## Consequences / implementation decisions

- `YabCookieSource` enumerates profile roots, picks the single shared profile or the user-selected space's profile, copies the DB (plus journal/WAL) to a `0600` temp file, reads it read-only, decrypts, filters by target host + parent domains, and writes a Netscape jar.
- Session cookies (`has_expires == 0` / `expires_utc == 0`) exist in the DB but may be flushed late or never persisted. Surface the "may not be on disk yet" message.
- WebKit-tab sign-ins are invisible. Surface the distinct "no cookies found for this site" message.
- If the real keychain path turns out to be unsupported, v1 Yab support degrades to an explicit setup error; manual cookie files and native browser extraction remain.
- Fixture tests generate a known key and both plaintext layouts so decryption is tested without touching the user's keychain or real cookies.
- Netscape serialization keeps the leading dot on domain cookies
  (`.example.com<TAB>TRUE`). Python's `MozillaCookieJar`, which yt-dlp uses,
  asserts that the dot and the TRUE flag agree; omitting the dot made yt-dlp
  reject the entire jar as invalid, which was the cause of Yab downloads
  failing after a successful keychain read.

## Verification against the installed Yab database

On 2026-12-03 the reader was run against the live `space-…0001/Cookies`
database with the real Keychain password:

- 2,939 cookies in the database; 63 matched `www.youtube.com`.
- All sampled `v10` values decrypted, including the 32-byte host-hash prefix.
- The generated jar was accepted by the pinned yt-dlp and resolved a public
  YouTube video in `--simulate` mode.
- The failure was in serialization, not decryption: domain cookies were written
  without the leading dot, so `MozillaCookieJar` raised `AssertionError` and
  yt-dlp reported an invalid Netscape file.
