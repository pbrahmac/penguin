import Foundation

public struct CookieLease: Sendable, Equatable {
    public var url: URL
    public var mode: CookieMode

    public init(url: URL, mode: CookieMode) {
        self.url = url
        self.mode = mode
    }
}

public struct YabAccessCheck: Sendable, Equatable {
    public var succeeded: Bool
    public var message: String

    public init(succeeded: Bool, message: String) {
        self.succeeded = succeeded
        self.message = message
    }
}

public enum CookiePreparationError: Error, Sendable, Equatable {
    case failed(DownloadError)

    public var error: DownloadError {
        switch self {
        case .failed(let error): return error
        }
    }
}

/// Creates a per-job temporary cookie jar for each mode. The user's original
/// file and Yab's database are never modified; every jar is 0600 and removed
/// when the job ends.
public actor CookieManager {
    private let paths: PenguinPaths
    private var browserJar: URL?
    private var browserJarKey: String?

    public init(paths: PenguinPaths) {
        self.paths = paths
    }

    public func prepare(
        settings: Settings,
        url: URL,
        tools: ResolvedTools,
        proxy: String?
    ) async throws -> CookieLease? {
        switch settings.cookieMode {
        case .none:
            return nil
        case .manualFile:
            return try prepareManual(settings: settings)
        case .browser:
            return try await prepareBrowser(settings: settings, url: url, tools: tools, proxy: proxy)
        case .yab:
            return try prepareYab(settings: settings, url: url)
        }
    }

    public func release(_ lease: CookieLease?) {
        guard let lease else { return }
        // Only delete files Penguin created in its own cookie directory.
        guard lease.url.deletingLastPathComponent().standardizedFileURL == paths.cookieDirectory.standardizedFileURL else {
            return
        }
        try? FileManager.default.removeItem(at: lease.url)
    }

    public func invalidateBrowserCache() {
        if let browserJar {
            try? FileManager.default.removeItem(at: browserJar)
        }
        browserJar = nil
        browserJarKey = nil
    }

    public func availableYabSpaces() -> [YabSpace] {
        (try? YabCookieSource().spaces()) ?? []
    }

    /// User-initiated check so the Keychain prompt happens in Settings rather
    /// than partway through a download.
    public func checkYabAccess(spaceID: String?) -> YabAccessCheck {
        do {
            let result = try YabCookieSource().validateAccess(spaceID: spaceID)
            return YabAccessCheck(
                succeeded: true,
                message: "Keychain access works. Decrypted \(result.cookiesChecked) sampled cookies from “\(result.space.name)”."
            )
        } catch let error as YabCookieError {
            return YabAccessCheck(succeeded: false, message: error.message)
        } catch {
            return YabAccessCheck(succeeded: false, message: "Yab’s cookies couldn’t be read.")
        }
    }

    // MARK: - Manual file

    private func prepareManual(settings: Settings) throws -> CookieLease {
        guard let path = settings.manualCookieFile, !path.isEmpty else {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: "Choose a cookie file in Settings first."))
        }
        let source = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: source) else {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: "The cookie file couldn’t be read. Check that it still exists and is readable."))
        }
        guard let text = String(data: data, encoding: .utf8), (try? NetscapeCookieJar.parse(text)) != nil else {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: CookieFileError.malformed.message))
        }
        let destination = try makeLeaseURL()
        do {
            try data.write(to: destination, options: [])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        } catch {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: "Penguin couldn’t create a temporary cookie copy."))
        }
        return CookieLease(url: destination, mode: .manualFile)
    }

    // MARK: - Browser

    private func prepareBrowser(settings: Settings, url: URL, tools: ResolvedTools, proxy: String?) async throws -> CookieLease {
        let key = "\(settings.browserCookies.browser.rawValue):\(settings.browserCookies.profile ?? "")"
        if browserJar == nil || browserJarKey != key {
            try await extractBrowserJar(settings: settings, url: url, tools: tools, proxy: proxy, key: key)
        }
        guard let master = browserJar, let text = try? String(contentsOf: master, encoding: .utf8),
              let jar = try? NetscapeCookieJar.parse(text), !jar.isEmpty else {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: "The browser cookie jar is empty or unreadable."))
        }
        let destination = try makeLeaseURL()
        do {
            try FileManager.default.copyItem(at: master, to: destination)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        } catch {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: "Penguin couldn’t create a temporary cookie copy."))
        }
        return CookieLease(url: destination, mode: .browser)
    }

    private func extractBrowserJar(
        settings: Settings,
        url: URL,
        tools: ResolvedTools,
        proxy: String?,
        key: String
    ) async throws {
        let master = paths.cookieDirectory.appendingPathComponent("browser-\(UUID().uuidString.lowercased()).txt")
        let invocation = ArgumentBuilder.browserCookieExtractionInvocation(
            url: url.absoluteString,
            settings: settings,
            tools: tools,
            paths: paths,
            jar: master,
            proxy: proxy
        )
        let collector = LineCollector()
        let runner = ProcessRunner()
        do {
            let exit = try await runner.run(
                ProcessSpec(
                    executable: invocation.executable,
                    arguments: invocation.arguments,
                    environment: invocation.environment,
                    workingDirectory: invocation.workingDirectory
                ),
                timeout: .seconds(90)
            ) { event in
                if case .stderrLine(let line) = event { collector.append(line) }
            }
            guard exit.succeeded, FileManager.default.fileExists(atPath: master.path) else {
                let detail = collector.joined()
                let message: String
                if detail.lowercased().contains("keychain") || detail.lowercased().contains("decrypt") {
                    message = "macOS didn’t allow Penguin to read the browser’s cookies. Unlock the keychain or choose “Always Allow”, then try again."
                } else if detail.lowercased().contains("full disk access") || detail.lowercased().contains("operation not permitted") {
                    message = "Safari cookies require Full Disk Access. Grant it in System Settings, then try again."
                } else {
                    message = "Penguin couldn’t read cookies from \(settings.browserCookies.browser.title). Sign in in that browser, or choose another cookie mode."
                }
                throw CookiePreparationError.failed(.make(.cookieExtraction, detail: detail, message: message))
            }
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: master.path)
            // Validate the resulting jar before caching it.
            guard let text = try? String(contentsOf: master, encoding: .utf8),
                  (try? NetscapeCookieJar.parse(text)) != nil else {
                try? FileManager.default.removeItem(at: master)
                throw CookiePreparationError.failed(.make(.cookieExtraction, message: "The browser returned an unreadable cookie jar."))
            }
            browserJar = master
            browserJarKey = key
        } catch let error as ProcessError {
            try? FileManager.default.removeItem(at: master)
            if error == .timeout {
                throw CookiePreparationError.failed(.make(.cookieExtraction, message: "Reading cookies from the browser took too long."))
            }
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: "Penguin couldn’t launch yt-dlp to read browser cookies."))
        }
    }

    // MARK: - Yab

    private func prepareYab(settings: Settings, url: URL) throws -> CookieLease {
        let source = YabCookieSource()
        do {
            let jar = try source.jar(for: url, spaceID: settings.yabSpaceID)
            guard !jar.isEmpty else {
                throw CookiePreparationError.failed(.make(.cookieExtraction, message: YabCookieError.noCookiesForSite.message))
            }
            let destination = try makeLeaseURL()
            try jar.write(to: destination)
            return CookieLease(url: destination, mode: .yab)
        } catch let error as YabCookieError {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: error.message))
        } catch {
            throw CookiePreparationError.failed(.make(.cookieExtraction, message: "Yab’s cookies couldn’t be read."))
        }
    }

    // MARK: - Paths

    private func makeLeaseURL() throws -> URL {
        try FileManager.default.createDirectory(at: paths.cookieDirectory, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.cookieDirectory.path)
        return paths.cookieDirectory.appendingPathComponent("job-\(UUID().uuidString.lowercased()).txt")
    }
}
