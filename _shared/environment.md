# Machine and environment constraints

What the development machine can and cannot verify. Moved here from the old
`HANDOFF.md` so status (`PROGRESS.md`) and constraints do not drift apart.
Re-check before promising a verification that depends on this.

- macOS 27.2.1, Xcode 27.2, Swift 6.4.2, macOS 27.2 SDK (deployment target 26.0).
- **No code-signing identity.** Development builds are ad-hoc signed, but the
  app-level seal is valid: the PyInstaller onedir lives in
  `Contents/Resources/Tools` (sealed as data) and every nested Mach-O is signed.
  Developer ID, notarization, and clean-Mac Gatekeeper remain untested. See
  [signing.md](signing.md).
- Network access works; the pinned tools and Sparkle are fetched from GitHub.
- Yab is installed. The cookie reader was verified against the live Yab
  database with its Keychain key; a fresh "Always Allow" prompt was not clicked
  by an agent.

## Check

When a task depends on a certificate, a hosted feed, or a fresh Keychain
decision, stop and report it as externally limited instead of claiming it passed.
