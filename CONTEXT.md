# Penguin — how this workspace works

One job: take a change from idea to a verified, releasable app. The catalog
routes; `_shared/` and `_tools/` constrain; `map/` answers "what else moves".
Source files stay where they are.

## The flow

1. **Decide** — [_shared/spec.md](_shared/spec.md) is the full spec;
   [_shared/decisions.md](_shared/decisions.md) says why; [PROGRESS.md](PROGRESS.md)
   says what is done or externally blocked.
2. **Locate impact** — [map/effects/CONTEXT.md](map/effects/CONTEXT.md) names the
   cards to open for a given change; the cards give first-order Hits and
   Does not hit.
3. **Implement** — `Sources/PenguinCore` (engine and services) and
   `Sources/Penguin` (UI). [_shared/invariants.md](_shared/invariants.md) is
   load-bearing, not advisory.
4. **Check** — `swift test` (fake toolchain, no network). Opt-in real canary:
   `PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary`.
5. **Ship** — [_tools/CONTEXT.md](_tools/CONTEXT.md) names each command and its
   check: `./build.sh` → `dist/Penguin.app` → `make-dmg.sh` → tag → GitHub release.

A red test or a failed check stops the run. The stop is the point.

## Factory vs product

- Factory (stable): `_shared/`, `_tools/`, `Tools/manifest.json`, workflows.
- Product (changes): `Sources/`, `Tests/`, `dist/`; map cards are re-verified, not
  copied from source.
- Status lives on disk: [PROGRESS.md](PROGRESS.md) and each card's `status:` line.

## Do NOT load

Do not slurp `map/objects/` — open the catalog, then one card. Do not read the
whole spec for a routine fix; open the invariants and one effects row. Do not
treat old handoffs or other agents' notes as current state.
