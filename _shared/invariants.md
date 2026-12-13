# Penguin invariants

Load-bearing rules from the implementation. A change that breaks one of these
is a bug, even if the tests pass. The source of truth for *how* is the code;
this file says *what must stay true*. Moved here from the old `HANDOFF.md`.

- `DownloadManager` is the single owner of queue and process state. Views only
  mirror `ManagerSnapshot` and call manager methods.
- Progress records are nonce-authenticated (`<nonce>dl|pp|path`). Never parse an
  unprefixed yt-dlp line as a machine record.
- Downloads are atomic: partial files stay inside the per-job temp directory and
  are never written to the destination. They are kept on cancel/failure/quit so
  a retry can resume, and are removed after completion or 7 days without
  activity. The destination only sees verified files.
- Cookie values never enter logs, history, or persisted queue state.
- Collection items are separate child jobs with their own temp directories and
  a parent aggregate job.
- Format selection applies the height cap to every fallback branch.
- `JobState.canTransition(to:)` is the authority on legal transitions; do not
  assign `state` directly outside `DownloadManager`.
- A `penguin://` link is untrusted input. It may only enqueue a job and show the
  preview. It may name a destination folder (`destination=`), stored on the
  job — but the preview card shows that exact folder, so confirming the
  preview is the consent step for it. The preview is the consent gate —
  except that a link carrying `auto=1` skips the preview when (and only when)
  the person enabled `Settings.allowURLSchemeAutoDownload`, which is also the
  only way a link-named destination is used unattended. Even then it skips
  only the preview: collection, duplicate, and low-disk confirmations still
  park the job (`DownloadManager.enqueue` applies the gate, line
  `previewConfirmed: autoStart && settings.allowURLSchemeAutoDownload`).

## Check

Before calling a change done, name which invariant it touches and cite the line
that still enforces it. If none, say so explicitly.
