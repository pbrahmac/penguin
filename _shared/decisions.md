# Penguin decisions

Decisions already made with the owner, so they are not relitigated each run.
The product decisions D1–D11 live in [spec.md](spec.md) §14; this file holds the
project/operations decisions made during implementation (formerly in
`HANDOFF.md`). One home per fact: add a new decision here, not in a card.

| # | Decision | Consequence |
|---|---|---|
| 1 | Third-party binaries | Commit `Tools/manifest.json` and the scripts; ignore the payload with `.gitignore`; fetch locally with `_tools/fetch-tools.sh`. |
| 2 | Signing | Stop at unsigned/ad-hoc builds. Document the Developer ID and notarization pipeline, but do not attempt it without a certificate. |
| 3 | Scope | Build the full app; document everything externally limited rather than dropping it. |
| 4 | Testing | Real, small, public/Creative-Commons downloads are allowed (opt-in canary). |
| 5 | Git | Commit per phase, split into feature commits when a phase is large. |
| 6 | Repository visibility | Public, so unsigned builds can check GitHub releases anonymously. Making it private again breaks Check Now unless a Sparkle appcast is configured. |
| 7 | `penguin://` review surface | `MenuBarExtra` has no public API to open its popover, so a link opens a dedicated window hosting the same confirmation card. The link only enqueues; the preview stays the consent gate. |
| 8 | Links and single instance | LaunchServices delivers a link to the running copy. If a second copy starts anyway, its app delegate forwards the link with a distributed notification, then quits without opening the queue. |
| 9 | In-app updates | Sparkle appcast hosted as a GitHub release asset (`releases/latest/download/appcast.xml`); the EdDSA private key stays in the release Mac's login Keychain, the public key is committed in `build.sh`; automatic installation is off by default. |

## Check

A proposal that reverses one of these needs the owner's explicit yes first;
record the reversal here with its date rather than silently acting on it.
