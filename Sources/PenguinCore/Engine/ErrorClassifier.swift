import Foundation

public struct ClassificationContext: Sendable {
    public var isProbe: Bool
    public var wasCancelled: Bool
    public var wasInterrupted: Bool

    public init(isProbe: Bool = false, wasCancelled: Bool = false, wasInterrupted: Bool = false) {
        self.isProbe = isProbe
        self.wasCancelled = wasCancelled
        self.wasInterrupted = wasInterrupted
    }
}

/// Conservative pure classifier. Unrecognized output falls back to `.unknown`
/// with sanitized technical detail; it is never reported as a specific cause.
public enum ErrorClassifier {
    public static func classify(
        exitStatus: Int32,
        stderrLines: [String],
        context: ClassificationContext = ClassificationContext()
    ) -> DownloadError? {
        if context.wasCancelled {
            return .make(.cancelled)
        }
        if context.wasInterrupted {
            return .make(.interrupted)
        }
        guard exitStatus != 0 else { return nil }

        let text = stderrLines.joined(separator: "\n").lowercased()
        let detail = sanitizedDetail(stderrLines)

        func contains(_ needles: String...) -> Bool {
            needles.contains { text.contains($0) }
        }

        // Order is deliberate: specific, high-signal causes first.
        if contains("confirm you're not a bot", "confirm you’re not a bot", "not a bot", "bot check", "captcha") {
            return .make(.botCheck, detail: detail)
        }
        if contains("http error 429", "too many requests") {
            return .make(.rateLimited, detail: detail)
        }
        if contains("no space left on device", "disk full", "not enough space") {
            return .make(.diskFull, detail: detail)
        }
        if contains("file name too long", "filename too long", "errno 63") {
            return .make(.filenameTooLong, detail: detail)
        }
        if contains("permission denied", "operation not permitted", "read-only file system", "tcc") {
            return .make(.permissionDenied, detail: detail)
        }
        if contains("ffmpeg not found", "ffprobe not found", "ffmpeg is not installed") {
            return .make(.missingDependency, detail: detail)
        }
        if contains("ffmpeg exited with code", "unable to merge", "merge failed", "conversion failed", "postprocessing failed") {
            return .make(.ffmpegFailure, detail: detail)
        }
        if contains("could not copy chrome cookie database", "failed to decrypt", "cookie database", "cookies are no longer valid", "unable to load cookies") {
            if contains("sign in", "login", "authentication") {
                return .make(.authentication, detail: detail)
            }
            return .make(.cookieExtraction, detail: detail)
        }
        if contains("private video", "this video is private") {
            return .make(.privateVideo, detail: detail)
        }
        if contains("members-only", "members only", "join this channel", "channel membership") {
            return .make(.membersOnly, detail: detail)
        }
        if contains("age-restricted", "age restricted", "confirm your age", "inappropriate for some users") {
            return .make(.ageRestricted, detail: detail)
        }
        if contains("music premium", "premium members", "paid membership", "requires payment") {
            return .make(.premiumOnly, detail: detail)
        }
        if contains("not available in your country", "not available in your region", "geo restricted", "geo-restricted", "blocked in your country") {
            return .make(.geoRestricted, detail: detail)
        }
        if contains("premiere will begin", "premieres in", "not yet started", "is_upcoming", "upcoming premiere") {
            return .make(.upcoming, detail: detail)
        }
        if contains("live stream recording is not available", "still processing", "post_live") {
            return .make(.postLive, detail: detail)
        }
        if contains("live event will begin", "is live", "live stream", "streaming") {
            return .make(.liveStream, detail: detail)
        }
        if contains("requested format is not available", "no video formats found", "no suitable format") {
            return .make(.noMatchingFormat, detail: detail)
        }
        if contains("sign in to confirm", "login required", "sign in to view", "authentication required", "this video requires login", "cookies are needed") {
            return .make(.authentication, detail: detail)
        }
        if contains("http error 403", "forbidden") {
            return .make(.httpForbidden, detail: detail)
        }
        if contains("unable to extract", "failed to parse", "signature extraction", "nsig", "unable to download webpage", "extractor") {
            return .make(.extractorBroken, detail: detail)
        }
        if contains("nodename nor servname", "name or service not known", "getaddrinfo", "dns") {
            return .make(.dns, detail: detail)
        }
        if contains("proxy", "tunnel connection failed") {
            return .make(.proxy, detail: detail)
        }
        if contains("certificate", "ssl", "tls", "certificate verify failed") {
            return .make(.tls, detail: detail)
        }
        if contains("video unavailable", "has been removed", "no longer available", "removed by the uploader", "account has been terminated", "this video is unavailable", "content is not available") {
            return .make(.unavailable, detail: detail)
        }
        if contains("connection reset", "connection refused", "timed out", "timeout", "network is unreachable", "temporary failure", "network error", "connection aborted") {
            return .make(.network, detail: detail)
        }
        if context.isProbe {
            return .make(.probeFailure, detail: detail)
        }
        return .make(.unknown, detail: detail)
    }

    /// Keeps the last lines of stderr with URLs reduced to scheme+host. Cookie
    /// values and headers are never included by yt-dlp in these lines; the
    /// redaction is defense in depth.
    public static func sanitizedDetail(_ lines: [String], limit: Int = 20) -> String {
        let tail = lines.suffix(limit)
        return tail.map { Sanitize.redactLogLine($0) }.joined(separator: "\n")
    }
}
