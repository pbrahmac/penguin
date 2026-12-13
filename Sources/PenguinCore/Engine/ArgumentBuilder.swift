import Foundation

/// Pure construction of yt-dlp arguments. Every invocation starts from the
/// baseline in PLAN Appendix A, and the URL is always the final argument after
/// a `--` separator.
public enum ArgumentBuilder {
    public static let filenameTemplate = "%(title).150B [%(id)s].%(ext)s"

    /// Clipped names reserve room for the range suffix inside the 150-byte
    /// title budget, so the total length stays in the same envelope as a full
    /// download.
    public static func filenameTemplate(for clip: ClipRange?) -> String {
        guard let clip else { return filenameTemplate }
        let reserved = clip.filenameSuffix.utf8.count
        let titleBudget = max(1, 150 - reserved)
        return "%(title).\(titleBudget)B [%(id)s]\(clip.filenameSuffix).%(ext)s"
    }

    public static func childEnvironment(paths: PenguinPaths, includeSystemCertificates: Bool = false) -> [String: String] {
        var environment: [String: String] = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "LANG": "en_US.UTF-8",
            "LC_ALL": "en_US.UTF-8",
            "TMPDIR": paths.tempDirectory.path
        ]
        // yt-dlp's ffmpeg downloader uses ffmpeg's own TLS stack, which does
        // not find the macOS roots on its own. Clipped downloads are forced
        // through that downloader to seek to the range, so point OpenSSL at
        // the system bundle. Without this, every HTTPS clip fails with
        // "certificate verify failed" in the pinned ffmpeg build.
        if includeSystemCertificates, FileManager.default.fileExists(atPath: systemCertificateFile) {
            environment["SSL_CERT_FILE"] = systemCertificateFile
        }
        return environment
    }

    private static let systemCertificateFile = "/etc/ssl/cert.pem"

    public static func downloadInvocation(
        job: Job,
        settings: Settings,
        tools: ResolvedTools,
        paths: PenguinPaths,
        cookieJar: URL?,
        nonce: String,
        proxy: String?,
        collectionLimit: Int? = nil
    ) -> DownloadInvocation {
        var args = baseline(tools: tools, paths: paths)

        // Downloads never expand a playlist implicitly; collections run as
        // parent/child jobs, one item per invocation.
        args += ["--no-playlist"]
        args += formatArguments(job: job)

        if let clip = job.clip {
            // A "*" prefix makes this a time range instead of chapter names.
            // With the pinned build this is handled by the ffmpeg downloader,
            // which seeks to the range and copies only the requested span.
            args += ["--download-sections", clip.ytDlpSection]
            args += ["--force-keyframes-at-cuts"]
        }

        let jobTemp = paths.jobTempDirectory(name: job.tempDirectoryName)
        args += ["--paths", "temp:\(jobTemp.path)"]
        args += ["--paths", "home:\(job.resolvedDestinationFolder(settings: settings))"]
        args += ["-o", filenameTemplate(for: job.clip)]
        // Partials stay in the job temp directory, so a retry resumes them. The
        // final file is still moved into the destination folder by yt-dlp.
        args += ["--no-overwrites", "--continue"]
        args += ["--progress"]
        args += ["--progress-template", "download:\(nonce)dl %(progress)j"]
        args += ["--progress-template", "postprocess:\(nonce)pp %(progress)j"]
        args += ["--print", "after_move:\(nonce)path %(filepath)s"]
        // `--print` implies `--quiet`, which also hides ffmpeg's status output.
        // A clipped run has no yt-dlp progress records, so ffmpeg's own
        // `time=` updates are the only way to show real progress; turn quiet
        // back off for it.
        if job.clip != nil {
            args += ["--no-quiet"]
        }

        if let cookieJar {
            args += ["--cookies", cookieJar.path]
        }
        if let proxy, !proxy.isEmpty {
            args += ["--proxy", proxy]
        }
        if let rateLimit = settings.rateLimit?.trimmingCharacters(in: .whitespacesAndNewlines), !rateLimit.isEmpty {
            args += ["--limit-rate", rateLimit]
        }
        if let collectionLimit {
            args += ["--playlist-end", String(collectionLimit)]
            args += ["--ignore-errors"]
        }

        args += ["--", job.urlString]

        return DownloadInvocation(
            executable: tools.ytDlp,
            arguments: args,
            environment: childEnvironment(paths: paths, includeSystemCertificates: job.clip != nil),
            workingDirectory: jobTemp
        )
    }

    public static func probeInvocation(
        url: String,
        settings: Settings,
        tools: ResolvedTools,
        paths: PenguinPaths,
        proxy: String?,
        playlist: Bool = false,
        collectionLimit: Int = 50
    ) -> DownloadInvocation {
        var args = baseline(tools: tools, paths: paths)
        args += [playlist ? "--yes-playlist" : "--no-playlist"]
        args += ["--dump-single-json"]
        // Bounded collection probing: a channel with thousands of entries must
        // not stall the UI. `--flat-playlist` keeps this cheap.
        args += ["--flat-playlist", "--lazy-playlist"]
        args += ["--playlist-end", String(collectionLimit)]

        if let proxy, !proxy.isEmpty {
            args += ["--proxy", proxy]
        }
        args += ["--", url]
        return DownloadInvocation(
            executable: tools.ytDlp,
            arguments: args,
            environment: childEnvironment(paths: paths),
            workingDirectory: paths.tempDirectory
        )
    }

    /// Extracts cookies once via yt-dlp and writes a reusable Penguin-owned jar.
    public static func browserCookieExtractionInvocation(
        url: String,
        settings: Settings,
        tools: ResolvedTools,
        paths: PenguinPaths,
        jar: URL,
        proxy: String?
    ) -> DownloadInvocation {
        var args = baseline(tools: tools, paths: paths)
        let browser = settings.browserCookies.browser.rawValue
        let profile = settings.browserCookies.profile?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let browserArgument = profile.isEmpty ? browser : "\(browser):\(profile)"
        args += ["--cookies-from-browser", browserArgument]
        args += ["--cookies", jar.path]
        args += ["--simulate", "--skip-download", "--no-playlist"]
        if let proxy, !proxy.isEmpty {
            args += ["--proxy", proxy]
        }
        args += ["--", url]
        return DownloadInvocation(
            executable: tools.ytDlp,
            arguments: args,
            environment: childEnvironment(paths: paths),
            workingDirectory: paths.tempDirectory
        )
    }

    public static func versionCheckInvocation(
        executable: URL,
        paths: PenguinPaths,
        arguments: [String] = ["--version"]
    ) -> DownloadInvocation {
        DownloadInvocation(
            executable: executable,
            arguments: arguments,
            environment: childEnvironment(paths: paths),
            workingDirectory: paths.tempDirectory
        )
    }

    private static func baseline(tools: ResolvedTools, paths: PenguinPaths) -> [String] {
        var args: [String] = [
            "--ignore-config",
            "--no-update",
            "--no-plugin-dirs",
            "--cache-dir", paths.ytDlpCache.path,
            "--color", "never",
            "--no-mtime",
            "--newline",
            "--socket-timeout", "30",
            "--retries", "5",
            "--fragment-retries", "5"
        ]
        if let ffmpegDirectory = tools.ffmpegDirectory {
            args += ["--ffmpeg-location", ffmpegDirectory.path]
        }
        if let runtime = tools.jsRuntime {
            args += ["--js-runtimes", "\(tools.jsRuntimeName):\(runtime.path)"]
        }
        return args
    }

    private static func formatArguments(job: Job) -> [String] {
        FormatSelector.selection(
            mode: job.mode,
            preset: job.preset,
            maxHeight: job.maxHeight,
            audioFormat: job.audioFormat
        ).arguments
    }
}
