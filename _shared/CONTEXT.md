# _shared — factory reference

Stable across runs. These files constrain the work; they are not worked on as
products. One home per fact: link here instead of copying invariants, decisions
or runbook steps into a card or a doc.

| File | Use it when |
|---|---|
| [spec.md](spec.md) | the full product and architecture specification (revision 3) |
| [invariants.md](invariants.md) | touching download state, progress, cookies, atomicity |
| [decisions.md](decisions.md) | asking why the repo is public, unsigned, pinned, etc. |
| [environment.md](environment.md) | machine limits: signing identity, SDK, Yab, network |
| [releasing.md](releasing.md) | cutting a DMG, tags, a GitHub release |
| [signing.md](signing.md) | the ad-hoc seal, Developer ID pipeline, notarization limits |
| [yt-dlp-flags.md](yt-dlp-flags.md) | changing the yt-dlp invocation or fixtures |
| [yab-cookies.md](yab-cookies.md) | changing the Yab Chromium cookie reader |
| [ffmpeg-build.md](ffmpeg-build.md) | switching to the LGPL FFmpeg build |

Do NOT load: every file at once. Pick the single row that matches the task.
`spec.md` is large; open it for scope and architecture questions, not routine fixes.
