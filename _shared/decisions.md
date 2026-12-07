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

## Check

A proposal that reverses one of these needs the owner's explicit yes first;
record the reversal here with its date rather than silently acting on it.
