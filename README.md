# Penguin

**A whimsical, native macOS menu-bar GUI for [yt-dlp](https://github.com/yt-dlp/yt-dlp).**

Penguin makes common media downloads easier to start and monitor without replacing yt-dlp or hiding the capabilities of the tool underneath.

> **Early development:** Penguin is not yet a stable release. Features and setup instructions may change. The initial release is planned for Apple Silicon Macs running macOS 26 (Tahoe) or later.

## Why Penguin?

- Native SwiftUI menu-bar experience.
- Video and audio download options.
- A serial queue with progress and cancellation.
- Recent-download history.
- Optional browser-cookie support for sites where you are authorized to access the content.
- Includes compatible, signed yt-dlp and ffmpeg/ffprobe tools; no separate installation is required.

Penguin is a graphical front end, not a media host or a way to bypass DRM, paywalls, or access controls.

## Requirements

- macOS 26 (Tahoe) or later.
- Apple Silicon Mac (`arm64`).

Penguin bundles compatible, version-pinned builds of [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [FFmpeg](https://ffmpeg.org/), including `ffprobe`. You do not need to install Homebrew, Python, yt-dlp, or FFmpeg separately.

In Settings, you can optionally override the bundled tools by selecting your own `yt-dlp` and `ffmpeg`/`ffprobe` executable paths. Choose **Automatic** to return to Penguin's bundled versions. Existing Homebrew or other user-managed installations can be used by selecting their paths manually, or through automatic discovery when the bundled tools are unavailable.

The bundled tools are updated with Penguin releases rather than silently self-updating as separate executables. FFmpeg build configuration and third-party license notices will be documented with each release.

## Cookies and browser sessions

Cookie support is optional. **The default mode is None**, so public downloads do not require a browser, Yab, or a cookie file.

Planned cookie options:

1. **None** — download without browser cookies.
2. **Manual cookie file** — select a Netscape-format cookies file.
3. **Browser extraction** — use yt-dlp's supported browser-cookie extraction.
4. **Yab** — optional integration for users who use Yab.

Cookie support does not guarantee that a website will accept a session. Cookies can expire or be revoked, and a successful extraction is not proof that the target site will authorize a download. Only use cookies for content you are entitled to access. Penguin does not bypass DRM or other access controls.

## Current status

Penguin is in early development. The implementation plan is being built in phases:

- [x] Product direction and implementation plan
- [ ] Swift package and menu-bar app foundation
- [ ] Bundled dependency validation and manual executable-path overrides
- [ ] Basic public video download without cookies
- [ ] Queue, progress, and cancellation
- [ ] Recent-download history
- [ ] Video quality and audio options
- [ ] Manual and browser cookie support
- [ ] Optional Yab integration
- [ ] Playlist/channel confirmation and finite limits

A checked item indicates project planning or implementation status only; it does not imply a public release is available.

## Building from source

The project uses Swift Package Manager and includes a `build.sh` script to assemble the macOS app bundle.

The build requires a compatible Xcode installation with the macOS 26 SDK. From the repository root:

```bash
chmod +x build.sh
./build.sh
```

The exact build output location and any additional development setup will be documented here as the project structure stabilizes. A development build may be ad-hoc signed and is not equivalent to a Developer ID-signed, notarized release.

## Download behavior and limitations

- The initial input flow is designed around one URL at a time.
- Playlist and channel/collection URLs are detected using yt-dlp metadata, not URL pattern guessing. Penguin will ask for confirmation and require a finite limit when the collection size is unknown or potentially unbounded.
- Quality presets are intended to respect the selected maximum resolution, including fallback formats.
- MP4 is a merge preference, not a guarantee that every source can be losslessly converted to MP4. Penguin should report the actual output file type.
- Downloads run serially. You can enqueue another job while one is active; closing the menu-bar popover does not cancel the active download.
- If the app quits, the running process may be interrupted. Interrupted jobs are not silently retried on relaunch.

## Privacy and security

- Cookie support is opt-in.
- Extracted cookies are treated as secrets, are not written to history or logs, and temporary cookie files are removed after the job ends.
- Diagnostics must redact secrets and avoid recording cookie contents or authentication headers.
- Penguin invokes yt-dlp and helper tools using explicit executable paths and argument arrays rather than shell-interpolated commands.
- Bundled executables remain inside the signed app bundle; custom paths are explicit user overrides.

## Contributing

The project is under active development. Issues and pull requests are welcome, but please check the implementation plan before starting substantial work so that contributions align with the intended MVP and platform requirements.

## License

License information will be added before the first public release.
