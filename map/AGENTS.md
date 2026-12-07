# Penguin map — L0

A read-only audit of the Penguin tree: what the load-bearing nouns are, how
they move, and what a change hits. The map cites the subject; it is never a
second spec. Code and docs stay where they are.

## Where things live

| Folder | What it holds |
|---|---|
| [CONTEXT.md](CONTEXT.md) | how to walk; universes; status rule |
| [_meta/schema.md](_meta/schema.md) | closed node types and required frontmatter |
| [_templates/](_templates/) | blank object and process cards |
| [objects/](objects/) | noun cards by cluster, with a generated `_index.md` each |
| [processes/](processes/) | verb cards: movements that actually run |
| [effects/CONTEXT.md](effects/CONTEXT.md) | "if you are changing X, open these" |

## Route by question

| If you ask | Go to |
|---|---|
| what does a change hit | [effects/CONTEXT.md](effects/CONTEXT.md) |
| what is X | the cluster `objects/<cluster>/_index.md`, then one card |
| how does a download / release / cookie check run | [processes/](processes/) — one card |
| is this in force, leftover, or unwired | the `universe:` and `status:` fields on the card |

## Name collisions

- **Job** = the `Job` struct in `Sources/PenguinCore/Models/Job.swift`. A *child
  job* is a collection item, not a different type.
- **Store** = the persistence actor in `Sources/PenguinCore/Services/Persistence/Store.swift`. Queue
  and history are envelopes it writes, not the Store itself.
- **Progress** = `ProgressSnapshot` (UI-facing state) versus
  `DownloadProgressRecord` (a parsed machine record). Not the same thing.
- **Tools** = the `Tools/` folder of pinned binaries; `ToolStatus` is resolution
  state, not a binary.
- **Check** = a named stop for a step, not a test assertion.

## The one rule

One card, one source. `verified` needs a date, a branch or commit, and a
`path:line` citation. `stub` means not filled yet — do not implement against it.
