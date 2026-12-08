# How to walk the map

## Universes

| Universe | Meaning |
|---|---|
| `live` | In force. Implement and cite against these. |
| `leftover` | Still present, no longer the main path. Touch only if that path is in scope. |
| `ghost` | Named or filed, not wired. Do not implement against these. |

## Status rule

`status: verified` requires a date, a branch or commit, and `path:line` citations.
`status: stale` is allowed; a confident wrong date is not. `status: stub` means
frontmatter and a See link only. Re-verify load-bearing claims against source
before calling a slice done. If a card and source disagree, the source wins and
the card is edited.

## Reading protocol

1. Start at [effects/CONTEXT.md](effects/CONTEXT.md) for the change at hand.
2. Open that cluster's `_index.md`, then **one** card. Do not slurp `objects/`.
3. Follow the card's `See` link to source, not to another essay.
4. Re-generate indexes after adding or changing cards:
   `python3 -I _tools/index.py map/objects/app map/objects/engine map/objects/platform map/processes`
5. Check every link: `python3 -I _tools/links.py` must end in `0 broken`.

## Depth policy

Only load-bearing nouns have filled cards (19). Secondary types have stubs.
Files with no card are reachable through their cluster's `See` links. Do not
add cards for every file just to make the shelf look complete — that is a
second spec, not a map.
