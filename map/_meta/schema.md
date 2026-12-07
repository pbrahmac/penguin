# Map schema

Closed set of node types. A card that does not fit one of these is a note and
does not belong in this map.

| `type:` | Folder | Required frontmatter | Job |
|---|---|---|---|
| `object` | `objects/<cluster>/` | `cluster`, `universe`, `status`, `entity`, `date`, `branch` | one load-bearing noun; first-order Hits / Does not hit |
| `process` | `processes/` | `status`, `consumes`, `produces`, `date`, `branch` | one movement that actually runs or is followed |
| `effect` | `effects/CONTEXT.md` | — | routing only: which cards to open for a change |

## Object card sections

1. One sentence: product name and code/file name if they differ.
2. **Why this shape** — the load-bearing why, not a field tour.
3. **Shape** — keys, constraints, owning files, with `path:line` citations.
4. **Connected to** — owns / owned-by / joins / looks-like-but-is-not.
5. **If you change this** — Hits / Does not hit, first-order only.
6. **Surfaces** — who reads and writes it.
7. **See** — the source file, and at most one as-built page.

## Process card sections

Input → Movement → Output; Why this shape; numbered Steps with citations;
If you change this (Hits / Does not hit); Surfaces; See (object links + source).

## Rules

- `consumes:` and `produces:` carry paths to object cards, or `[]`.
- Clusters are `app`, `engine`, `platform`. Cluster by how an editor asks, not
  by folder layout.
- Stub cards carry frontmatter plus one sentence and a See link; no Hits yet.
- Generated `_index.md` files are never hand-edited.
