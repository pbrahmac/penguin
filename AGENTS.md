# Penguin

A native macOS menu-bar GUI for yt-dlp. This workspace is a Swift package and
a release pipeline: a change is implemented under `Sources/`, checked under
`Tests/`, and leaves as `dist/Penguin.app` / a DMG on GitHub.

## Where things live

| Folder | What it holds |
|---|---|
| [CONTEXT.md](CONTEXT.md) | L1: the decide → locate → implement → check → release flow |
| [README.md](README.md) | public product behavior and scope (external-facing) |
| [PROGRESS.md](PROGRESS.md) | live status: phases, verification snapshot, known gaps |
| [HANDOFF.md](HANDOFF.md) | pointer only — read this file instead |
| [_shared/](./_shared/) | factory: spec, invariants, decisions, machine limits, runbooks |
| [_tools/](./_tools/) | factory: build/verify/package scripts and the link checker |
| [map/](./map/) | system map: load-bearing nouns, verbs, change-impact index |
| `Sources/`, `Tests/` | product: Swift app and its checks (do not move) |
| `Packaging/`, `Tools/` | product: bundle assets and the pinned tool manifest |
| `.github/workflows/` | scheduled CI and yt-dlp bump |

## Route by what just happened

| If | Go to | Then stop at |
|---|---|---|
| taking over cold | [CONTEXT.md](CONTEXT.md), then [PROGRESS.md](PROGRESS.md) | the status on disk |
| "what is X / what would this change hit" | [map/AGENTS.md](map/AGENTS.md) | a card's Hits / Does not hit |
| implementing a change | [_shared/invariants.md](_shared/invariants.md) + [map/effects/CONTEXT.md](map/effects/CONTEXT.md) | `swift test` |
| building or packaging | [_tools/CONTEXT.md](_tools/CONTEXT.md) | that step's Check |
| product behavior or limits | [README.md](README.md) | — |
| why a decision was made | [_shared/decisions.md](_shared/decisions.md) | — |
| signing / machine limits | [_shared/environment.md](_shared/environment.md), [_shared/signing.md](_shared/signing.md) | — |
| full specification | [_shared/spec.md](_shared/spec.md) | — |

## The one rule

Nothing is done until its check passes: `swift test` for code,
`python3 -I _tools/links.py` for docs and map links, and the named check in
`_tools/CONTEXT.md` for build/release steps. A check that isn't a person writes
`check.md` beside the output: first line `pass` or `fail: <why>`.

Agent files for tools that read another name (`CLAUDE.md`, `GEMINI.md`) must
contain only the pointer `@AGENTS.md`, never a second copy of this file.
