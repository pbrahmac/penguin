import Foundation
import SQLite3
import Testing
@testable import PenguinCore

@Suite("URL validation")
struct URLValidationTests {
    @Test func acceptsHTTPAndHTTPS() {
        #expect(URLValidation.isValid("https://www.youtube.com/watch?v=abc"))
        #expect(URLValidation.isValid("http://example.com/video"))
        #expect(URLValidation.isValid("  https://example.com/x  "))
    }

    @Test func rejectsNonWebSchemes() {
        for raw in ["file:///etc/passwd", "ftp://example.com/x", "javascript:alert(1)", "data:text/html,x"] {
            guard case .failure = URLValidation.validate(raw) else {
                Issue.record("Expected rejection for \(raw)")
                continue
            }
        }
    }

    @Test func rejectsEmptyDashAndMissingHost() {
        if case .failure(let failure) = URLValidation.validate("   ") {
            #expect(failure == .empty)
        } else { Issue.record("empty accepted") }

        if case .failure(let failure) = URLValidation.validate("--version") {
            #expect(failure == .leadingDash)
        } else { Issue.record("leading dash accepted") }

        if case .failure = URLValidation.validate("https:///nohost") {
            // URLComponents treats this as missing host.
        } else { Issue.record("missing host accepted") }
    }

    @Test func rejectsWhitespaceInsideURL() {
        if case .failure(let failure) = URLValidation.validate("https://example.com/a b") {
            #expect(failure == .malformed)
        } else { Issue.record("whitespace accepted") }
    }

    @Test func normalizesForStorage() throws {
        #expect(try URLValidation.normalize("https://example.com/a?b=1").get() == "https://example.com/a?b=1")
    }
}

@Suite("Format selection and arguments")
struct ArgumentTests {
    private func makeTools() -> ResolvedTools {
        ResolvedTools(
            ytDlp: URL(fileURLWithPath: "/tmp/yt-dlp"),
            ffmpeg: URL(fileURLWithPath: "/tmp/ffmpeg"),
            ffprobe: URL(fileURLWithPath: "/tmp/ffprobe"),
            jsRuntime: URL(fileURLWithPath: "/tmp/deno"),
            jsRuntimeName: "deno",
            ytDlpVersion: "2026.11.23"
        )
    }

    @Test func compatiblePresetCapsEveryFallbackBranch() {
        let selection = FormatSelector.selection(mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a)
        let format = try! #require(selection.arguments.firstIndex(of: "-f").map { selection.arguments[$0 + 1] })
        for branch in format.split(separator: "/") {
            #expect(branch.contains("[height<=1080]"), "Branch without cap: \(branch)")
        }
        #expect(selection.arguments.contains("--merge-output-format"))
    }

    @Test func bestPresetWithoutCapDoesNotFilter() {
        let selection = FormatSelector.selection(mode: .video, preset: .best, maxHeight: nil, audioFormat: .m4a)
        let format = try! #require(selection.arguments.firstIndex(of: "-f").map { selection.arguments[$0 + 1] })
        #expect(format == "bv*+ba/b")
    }

    @Test func audioSelectionConvertsAndEmbeds() {
        let selection = FormatSelector.selection(mode: .audio, preset: .compatible, maxHeight: nil, audioFormat: .mp3)
        #expect(selection.arguments.contains("-x"))
        #expect(selection.arguments.contains("--audio-format"))
        #expect(selection.arguments.contains("mp3"))
        #expect(selection.arguments.contains("--embed-metadata"))
    }

    @Test func downloadInvocationEndsWithDoubleDashAndURL() {
        let paths = PenguinPaths.temporary(root: URL(fileURLWithPath: "/tmp/penguin-tests"))
        let job = Job(urlString: "https://example.com/watch?v=1", maxHeight: 720)
        let invocation = ArgumentBuilder.downloadInvocation(
            job: job,
            settings: Settings(destinationFolder: "/tmp/dest"),
            tools: makeTools(),
            paths: paths,
            cookieJar: nil,
            nonce: "n0nce",
            proxy: nil
        )
        #expect(invocation.arguments.suffix(2) == ["--", "https://example.com/watch?v=1"])
        #expect(invocation.arguments.contains("--ignore-config"))
        #expect(invocation.arguments.contains("--no-playlist"))
        #expect(invocation.arguments.contains("--no-update"))
        #expect(invocation.arguments.contains("--no-plugin-dirs"))
        #expect(invocation.arguments.contains("--continue"))
        #expect(invocation.arguments.contains("--no-overwrites"))
        #expect(invocation.arguments.contains("--ffmpeg-location"))
        #expect(invocation.arguments.contains { $0.hasPrefix("deno:") })
        #expect(invocation.arguments.contains("--progress-template"))
        #expect(invocation.arguments.contains(where: { $0.contains("n0ncedl") }))
        #expect(invocation.environment["TMPDIR"] == paths.tempDirectory.path)
        #expect(invocation.arguments.contains("home:/tmp/dest"))

        // A job with an explicit destination (from a penguin:// link)
        // overrides the Settings folder in the home path.
        let linkedJob = Job(urlString: "https://example.com/watch?v=1", destinationFolder: "/tmp/elsewhere")
        let linkedInvocation = ArgumentBuilder.downloadInvocation(
            job: linkedJob,
            settings: Settings(destinationFolder: "/tmp/dest"),
            tools: makeTools(),
            paths: paths,
            cookieJar: nil,
            nonce: "n0nce",
            proxy: nil
        )
        #expect(linkedInvocation.arguments.contains("home:/tmp/elsewhere"))
        #expect(!linkedInvocation.arguments.contains("home:/tmp/dest"))
    }

    @Test func probeInvocationChoosesPlaylistMode() {
        let paths = PenguinPaths.temporary(root: URL(fileURLWithPath: "/tmp/penguin-tests"))
        let settings = Settings()
        let single = ArgumentBuilder.probeInvocation(
            url: "https://example.com/x", settings: settings, tools: makeTools(), paths: paths, proxy: nil
        )
        #expect(single.arguments.contains("--no-playlist"))
        #expect(single.arguments.contains("--dump-single-json"))

        let collection = ArgumentBuilder.probeInvocation(
            url: "https://example.com/x", settings: settings, tools: makeTools(), paths: paths,
            proxy: nil, playlist: true, collectionLimit: 25
        )
        #expect(collection.arguments.contains("--yes-playlist"))
        #expect(collection.arguments.contains("25"))
    }
}

@Suite("URL scheme")
struct URLSchemeTests {
    private let encodedTarget = "https%3A%2F%2Fexample.com%2Fwatch%3Fv%3Dabc"

    @Test func parsesMinimalDownloadLink() throws {
        let request = try URLSchemeRequest.parse("penguin://download?url=\(encodedTarget)").get()
        #expect(request.urlString == "https://example.com/watch?v=abc")
        #expect(request.mode == nil)
        #expect(request.preset == nil)
        #expect(request.maxHeight == nil)
        #expect(request.audioFormat == nil)
        #expect(request.clip == nil)
        #expect(request.autoStart == false)
        #expect(request.destinationFolder == nil)
    }

    @Test func parsesDestinationParameter() throws {
        let absolute = try URLSchemeRequest.parse(
            "penguin://download?url=\(encodedTarget)&destination=%2FUsers%2Fme%2FMovies%20Clips"
        ).get()
        #expect(absolute.destinationFolder == "/Users/me/Movies Clips")

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let tilde = try URLSchemeRequest.parse(
            "penguin://download?url=\(encodedTarget)&destination=%7E%2FDownloads%2FClips%2F"
        ).get()
        #expect(tilde.destinationFolder == home + "/Downloads/Clips")

        // Dot segments resolve visibly instead of hiding the real folder.
        let dotted = try URLSchemeRequest.parse(
            "penguin://download?url=\(encodedTarget)&destination=%2Ftmp%2Fa%2F..%2Fb"
        ).get()
        #expect(dotted.destinationFolder == "/tmp/b")
    }

    @Test func parsesAutoFlagVariants() throws {
        for raw in ["auto=1", "auto=true", "auto=yes", "auto", "auto=", "AUTO=TRUE"] {
            let request = try URLSchemeRequest.parse(
                "penguin://download?url=\(encodedTarget)&\(raw)"
            ).get()
            #expect(request.autoStart, "expected \(raw) to enable autoStart")
        }
        for raw in ["auto=0", "auto=false", "auto=no"] {
            let request = try URLSchemeRequest.parse(
                "penguin://download?url=\(encodedTarget)&\(raw)"
            ).get()
            #expect(!request.autoStart, "expected \(raw) to leave autoStart off")
        }
    }

    @Test func parsesAllKnownOptions() throws {
        let raw = "penguin://download?url=\(encodedTarget)&mode=audio&preset=best&maxHeight=720&audioFormat=flac&start=1:30&end=0:02:00"
        let request = try URLSchemeRequest.parse(raw).get()
        #expect(request.mode == .audio)
        #expect(request.preset == .best)
        #expect(request.maxHeight == 720)
        #expect(request.audioFormat == .flac)
        #expect(request.clip == ClipRange(start: 90, end: 120))
    }

    @Test func acceptsClipFormatsSharedWithThePreview() throws {
        for (start, end) in [("90", "0:02:00"), ("1:30", "2:00"), ("0:01:30", "0:02:00")] {
            let raw = "penguin://download?url=\(encodedTarget)&start=\(start)&end=\(end)"
            let request = try URLSchemeRequest.parse(raw).get()
            #expect(request.clip == ClipRange(start: 90, end: 120), "failed \(start)-\(end)")
        }
    }

    @Test func unknownParametersAreIgnored() throws {
        let raw = "penguin://download?url=\(encodedTarget)&future=1&future=2&dest=%2Ftmp%2Felsewhere"
        let request = try URLSchemeRequest.parse(raw).get()
        #expect(request.urlString == "https://example.com/watch?v=abc")
    }

    @Test func parameterNamesAndEnumValuesAreCaseInsensitive() throws {
        let raw = "penguin://DOWNLOAD?URL=\(encodedTarget)&MODE=AUDIO&PRESET=BEST&AUDIOFORMAT=M4A"
        let request = try URLSchemeRequest.parse(raw).get()
        #expect(request.mode == .audio)
        #expect(request.preset == .best)
        #expect(request.audioFormat == .m4a)
    }

    @Test func rejectsMissingURLAndWrongAction() {
        expectFailure("penguin://download", .missingURL)
        expectFailure("penguin://download?mode=audio", .missingURL)
        expectFailure("penguin://upload?url=\(encodedTarget)", .unsupportedAction("upload"))
        expectFailure("penguin:///upload?url=\(encodedTarget)", .unsupportedAction("upload"))
    }

    @Test func rejectsMalformedOversizedAndNonWebTargets() {
        expectFailure("", .malformed)
        expectFailure("not a url", .malformed)
        expectFailure("https://example.com/watch?v=abc", .malformed)
        expectFailure("penguin://download?url=not-a-url", .unsupportedTarget(.unsupportedScheme(nil)))

        let oversized = "penguin://download?x=" + String(repeating: "a", count: URLSchemeRequest.maximumLength)
        expectFailure(oversized, .tooLong)

        expectFailure("penguin://download?url=file%3A%2F%2F%2Fetc%2Fpasswd", .unsupportedTarget(.unsupportedScheme("file")))
        expectFailure("penguin://download?url=javascript%3Aalert(1)", .unsupportedTarget(.unsupportedScheme("javascript")))
        expectFailure("penguin://download?url=ftp%3A%2F%2Fexample.com%2Fx", .unsupportedTarget(.unsupportedScheme("ftp")))
    }

    @Test func rejectsInvalidKnownValues() {
        expectFailure(
            "penguin://download?url=\(encodedTarget)&mode=360",
            .invalidValue(parameter: "mode", value: "360", allowed: MediaMode.allCases.map(\.rawValue))
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&preset=fast",
            .invalidValue(parameter: "preset", value: "fast", allowed: VideoPreset.allCases.map(\.rawValue))
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&maxHeight=999",
            .invalidValue(
                parameter: "maxHeight", value: "999",
                allowed: URLSchemeRequest.allowedMaxHeights.map(String.init)
            )
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&audioFormat=wav",
            .invalidValue(parameter: "audioFormat", value: "wav", allowed: AudioFormat.allCases.map(\.rawValue))
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&mode=video&mode=audio",
            .duplicateParameter("mode")
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&auto=maybe",
            .invalidValue(
                parameter: "auto", value: "maybe",
                allowed: ["1", "true", "yes", "0", "false", "no"]
            )
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&auto=1&auto=0",
            .duplicateParameter("auto")
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&destination=Movies%2FClips",
            .invalidValue(
                parameter: "destination", value: "Movies/Clips",
                allowed: ["an absolute path or ~/… under 1024 characters"]
            )
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&destination=",
            .invalidValue(
                parameter: "destination", value: "",
                allowed: ["an absolute path or ~/… under 1024 characters"]
            )
        )
        expectFailure(
            "penguin://download?url=\(encodedTarget)&destination=%2Ftmp%2Fa&destination=%2Ftmp%2Fb",
            .duplicateParameter("destination")
        )
    }

    @Test func rejectsIncompleteOrInvalidClips() {
        expectFailure("penguin://download?url=\(encodedTarget)&start=1:30", .incompleteClip)
        expectFailure("penguin://download?url=\(encodedTarget)&end=2:00", .incompleteClip)
        expectFailure("penguin://download?url=\(encodedTarget)&start=abc&end=2:00", .invalidStart)
        expectFailure("penguin://download?url=\(encodedTarget)&start=1:30&end=abc", .invalidEnd)
        expectFailure("penguin://download?url=\(encodedTarget)&start=2:00&end=1:30", .endBeforeStart)
        expectFailure("penguin://download?url=\(encodedTarget)&start=1:30&end=1:30", .endBeforeStart)
    }

    @Test func fingerprintResolvesSettingsAndSeparatesClips() {
        let settings = Settings()
        let full = URLSchemeRequest(urlString: "https://example.com/watch?v=abc")
        let clip = URLSchemeRequest(
            urlString: "https://example.com/watch?v=abc",
            clip: ClipRange(start: 10, end: 20)
        )
        #expect(full.fingerprint(settings: settings) != clip.fingerprint(settings: settings))

        let audio = URLSchemeRequest(urlString: "https://example.com/watch?v=abc", mode: .audio)
        #expect(audio.fingerprint(settings: settings).contains("|none|"))
        #expect(full.fingerprint(settings: settings).contains("|1080|"))
    }

    @Test func decodesPercentEncodedTargetWithItsOwnQuery() throws {
        let target = "https%3A%2F%2Fexample.com%2Fwatch%3Fv%3Da%26list%3Db%26index%3D2"
        let request = try URLSchemeRequest.parse("penguin://download?url=\(target)&mode=video").get()
        #expect(request.urlString == "https://example.com/watch?v=a&list=b&index=2")
        #expect(request.mode == .video)
    }

    @Test func matchesOnlyALiveJobWithTheSameOptions() throws {
        let settings = Settings()
        let request = try URLSchemeRequest.parse("penguin://download?url=\(encodedTarget)").get()
        let job = Job(urlString: "https://example.com/watch?v=abc")
        #expect(request.matches(job: job, settings: settings))

        var finished = job
        finished.state = .completed
        #expect(!request.matches(job: finished, settings: settings))

        var child = job
        child.parentID = UUID()
        #expect(!request.matches(job: child, settings: settings))

        var otherHeight = job
        otherHeight.maxHeight = 720
        #expect(!request.matches(job: otherHeight, settings: settings))

        let clip = try URLSchemeRequest.parse(
            "penguin://download?url=\(encodedTarget)&start=10&end=20"
        ).get()
        #expect(!clip.matches(job: job, settings: settings))
        var clipped = job
        clipped.clip = ClipRange(start: 10, end: 20)
        #expect(clip.matches(job: clipped, settings: settings))

        // Auto-start changes how a job begins, not what it downloads, so an
        // auto link still matches the job a plain link queued (and vice versa).
        let auto = try URLSchemeRequest.parse(
            "penguin://download?url=\(encodedTarget)&auto=1"
        ).get()
        #expect(auto.matches(job: job, settings: settings))
        #expect(request.matches(job: job, settings: settings) == auto.matches(job: job, settings: settings))

        // Destination is part of the request's identity: the same link aimed
        // at another folder is a new request, not a repeat of the queued job.
        let withDestination = try URLSchemeRequest.parse(
            "penguin://download?url=\(encodedTarget)&destination=%2Ftmp%2Fclips"
        ).get()
        #expect(!withDestination.matches(job: job, settings: settings))
        var destinationJob = job
        destinationJob.destinationFolder = "/tmp/clips"
        #expect(withDestination.matches(job: destinationJob, settings: settings))
        #expect(!request.matches(job: destinationJob, settings: settings))
    }

    private func expectFailure(
        _ raw: String,
        _ expected: URLSchemeFailure,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        switch URLSchemeRequest.parse(raw) {
        case .success:
            Issue.record("Expected rejection for \(raw)", sourceLocation: sourceLocation)
        case .failure(let failure):
            #expect(failure == expected, "for \(raw)", sourceLocation: sourceLocation)
        }
    }
}

@Suite("Clip ranges")
struct ClipRangeTests {
    @Test func parsesAcceptedTimeFormats() {
        #expect(ClipTime.parse("90") == 90)
        #expect(ClipTime.parse("1:30") == 90)
        #expect(ClipTime.parse("01:30") == 90)
        #expect(ClipTime.parse("0:01:30") == 90)
        #expect(ClipTime.parse("1:02:03") == 3723)
        #expect(ClipTime.parse("1:02:03.500") == 3723.5)
        #expect(ClipTime.parse("0:00:00.250") == 0.25)
        #expect(ClipTime.parse("  1:30  ") == 90)
    }

    @Test func rejectsMalformedOrOutOfRangeTimes() {
        for raw in ["", "   ", "abc", "-5", "1:-2", "1:60", "1:2:60", "1:2:3:4", "1..2", "::", "1:2a", "99999999999999999999"] {
            #expect(ClipTime.parse(raw) == nil, "accepted \(raw)")
        }
    }

    @Test func formatsCanonicalDisplayAndFileTokens() {
        #expect(ClipTime.format(90) == "1:30")
        #expect(ClipTime.format(3723.5) == "1:02:03.500")
        #expect(ClipTime.format(3723.5, includeMilliseconds: false) == "1:02:03")
        #expect(ClipTime.ytDlpStamp(3723.5) == "1:02:03.500")
        #expect(ClipTime.fileToken(90) == "1m30s")
        #expect(ClipTime.fileToken(3723.5) == "1h02m03.500s")
    }

    @Test func validatesAndClampsAgainstDuration() throws {
        let range = ClipRange(start: 10, end: 20)
        #expect(try ClipRange.resolve(startText: "0:10", endText: "0:20", duration: 125).get() == range)
        let clamped = try ClipRange.resolve(startText: "0:10", endText: "0:20", duration: 15).get()
        #expect(clamped == ClipRange(start: 10, end: 15))
        #expect(clamped.duration == 5)

        #expect(ClipRange.resolve(startText: "abc", endText: "20", duration: 125) == .failure(.invalidStart))
        #expect(ClipRange.resolve(startText: "10", endText: "abc", duration: 125) == .failure(.invalidEnd))
        #expect(ClipRange.resolve(startText: "20", endText: "10", duration: 125) == .failure(.endBeforeStart))
        #expect(ClipRange.resolve(startText: "10", endText: "10", duration: 125) == .failure(.endBeforeStart))
        #expect(ClipRange.resolve(startText: "125", endText: "130", duration: 125) == .failure(.startPastDuration))
    }

    @Test func clipSurvivesJobAndHistoryRoundTrips() throws {
        let clip = ClipRange(start: 10.5, end: 20.25)
        let job = Job(urlString: "https://example.com/watch?v=1", clip: clip)
        let decodedJob = try JSONDecoder().decode(Job.self, from: JSONEncoder().encode(job))
        #expect(decodedJob.clip == clip)

        let entry = HistoryEntry(
            jobID: job.id, title: "Fake", host: "example.com",
            mode: .video, clip: clip, outcome: .completed
        )
        let decodedEntry = try JSONDecoder().decode(HistoryEntry.self, from: JSONEncoder().encode(entry))
        #expect(decodedEntry.clip == clip)

        // History written by an older build has no clip key.
        let legacy = #"{"jobID":"00000000-0000-0000-0000-000000000001","title":"Old","host":"example.com","mode":"video","outcome":"completed"}"#
        let legacyEntry = try JSONDecoder().decode(HistoryEntry.self, from: Data(legacy.utf8))
        #expect(legacyEntry.clip == nil)
    }

    @Test func destinationFolderSurvivesJobRoundTripAndLegacyDecodesNil() throws {
        let job = Job(urlString: "https://example.com/watch?v=1", destinationFolder: "/tmp/clips")
        let decoded = try JSONDecoder().decode(Job.self, from: JSONEncoder().encode(job))
        #expect(decoded.destinationFolder == "/tmp/clips")
        #expect(decoded.resolvedDestinationFolder(settings: Settings(destinationFolder: "/tmp/settings")) == "/tmp/clips")

        // A job persisted by an older build has no destination key: it falls
        // back to the Settings folder at download time.
        let legacy = #"{"urlString":"https://example.com/watch?v=1"}"#
        let legacyJob = try JSONDecoder().decode(Job.self, from: Data(legacy.utf8))
        #expect(legacyJob.destinationFolder == nil)
        #expect(legacyJob.resolvedDestinationFolder(settings: Settings(destinationFolder: "/tmp/settings")) == "/tmp/settings")
    }

    @Test func estimatedSizeScalesByClipFraction() {
        let probe = ProbeResult(
            title: "Fake",
            mediaID: "fake1",
            extractor: "Generic",
            webpageURLString: "https://example.com/watch?v=1",
            duration: 100,
            formats: [
                MediaFormat(formatID: "136", ext: "mp4", height: 720, vcodec: "avc1", acodec: "none", filesize: 1_000_000)
            ]
        )
        let full = probe.estimatedBytes(mode: .video, preset: .compatible, maxHeight: 720, audioFormat: .m4a)
        let clipped = probe.estimatedBytes(
            mode: .video, preset: .compatible, maxHeight: 720, audioFormat: .m4a,
            clip: ClipRange(start: 20, end: 30)
        )
        #expect(full == 1_000_000)
        #expect(clipped == 100_000)
    }

    @Test func clipArgumentsAndEnvironmentAreAddedOnlyForClips() {
        // The range suffix takes its bytes from the title budget.
        let clipTemplate = ArgumentBuilder.filenameTemplate(for: ClipRange(start: 10, end: 20))
        #expect(clipTemplate.contains("[clip 10s-20s]"))
        #expect(clipTemplate.hasPrefix("%(title).135B"))
        #expect(ArgumentBuilder.filenameTemplate(for: nil) == ArgumentBuilder.filenameTemplate)

        let paths = PenguinPaths.temporary(root: URL(fileURLWithPath: "/tmp/penguin-tests"))
        let settings = Settings(destinationFolder: "/tmp/dest")
        let tools = ResolvedTools(
            ytDlp: URL(fileURLWithPath: "/tmp/yt-dlp"),
            ffmpeg: URL(fileURLWithPath: "/tmp/ffmpeg"),
            ffprobe: URL(fileURLWithPath: "/tmp/ffprobe"),
            jsRuntime: URL(fileURLWithPath: "/tmp/deno"),
            jsRuntimeName: "deno",
            ytDlpVersion: "2026.11.23"
        )

        let whole = ArgumentBuilder.downloadInvocation(
            job: Job(urlString: "https://example.com/watch?v=1"),
            settings: settings, tools: tools, paths: paths, cookieJar: nil, nonce: "n0nce", proxy: nil
        )
        #expect(!whole.arguments.contains("--download-sections"))
        #expect(!whole.arguments.contains("--force-keyframes-at-cuts"))
        #expect(!whole.arguments.contains("--no-quiet"))
        #expect(whole.environment["SSL_CERT_FILE"] == nil)

        let clip = ClipRange(start: 10, end: 20)
        let clipped = ArgumentBuilder.downloadInvocation(
            job: Job(urlString: "https://example.com/watch?v=1", clip: clip),
            settings: settings, tools: tools, paths: paths, cookieJar: nil, nonce: "n0nce", proxy: nil
        )
        let sectionIndex = try! #require(clipped.arguments.firstIndex(of: "--download-sections"))
        #expect(clipped.arguments[sectionIndex + 1] == "*0:00:10.000-0:00:20.000")
        #expect(clipped.arguments.contains("--force-keyframes-at-cuts"))
        // --print implies --quiet, which would hide ffmpeg's cut progress.
        #expect(clipped.arguments.contains("--no-quiet"))
        #expect(clipped.arguments.contains { $0.contains("[clip 10s-20s]") })
        // The bundled ffmpeg needs the macOS root store for ranged HTTPS input.
        if FileManager.default.fileExists(atPath: "/etc/ssl/cert.pem") {
            #expect(clipped.environment["SSL_CERT_FILE"] == "/etc/ssl/cert.pem")
        }
        #expect(clipped.arguments.suffix(2) == ["--", "https://example.com/watch?v=1"])
    }
}

@Suite("Progress parsing")
struct ProgressParserTests {
    let nonce = "abc123"

    @Test func parsesDownloadPercent() {
        let parser = ProgressParser(nonce: nonce)
        let record = parser.parse("abc123dl {\"status\":\"downloading\",\"downloaded_bytes\":50,\"total_bytes\":100,\"speed\":10.5,\"eta\":5}")
        guard case .download(let progress) = record else {
            Issue.record("Expected download record")
            return
        }
        #expect(progress.downloadedBytes == 50)
        #expect(progress.totalBytes == 100)
        #expect(progress.fraction == 0.5)
        #expect(progress.speedBytesPerSecond == 10.5)
        #expect(progress.etaSeconds == 5)
    }

    @Test func rejectsSpoofedPrefix() {
        let parser = ProgressParser(nonce: nonce)
        #expect(parser.parse("xabc123dl {\"status\":\"finished\"}") == nil)
        #expect(parser.parse("abc123d {\"status\":\"finished\"}") == nil)
        #expect(parser.parse("random output") == nil)
    }

    @Test func parsesOutputPath() {
        let parser = ProgressParser(nonce: nonce)
        #expect(parser.parse("abc123path /Users/me/Downloads/Video [id].mp4") == .outputPath("/Users/me/Downloads/Video [id].mp4"))
        #expect(parser.parse("abc123path   ") == nil)
    }

    @Test func clampsAndFinishes() {
        let parser = ProgressParser(nonce: nonce)
        guard case .download(let over) = parser.parse("abc123dl {\"status\":\"downloading\",\"downloaded_bytes\":200,\"total_bytes\":100}") else {
            Issue.record("missing"); return
        }
        #expect(over.fraction == 1.0)

        guard case .download(let finished) = parser.parse("abc123dl {\"status\":\"finished\",\"downloaded_bytes\":10,\"total_bytes\":100}") else {
            Issue.record("missing"); return
        }
        #expect(finished.fraction == 1.0)
    }

    @Test func rejectsMalformedJSON() {
        let parser = ProgressParser(nonce: nonce)
        #expect(parser.parse("abc123dl {not json}") == nil)
        #expect(parser.parse("abc123pp nope") == nil)
    }

    @Test func parsesFFmpegStatusLines() {
        let line = "frame=  174 fps= 23 q=29.0 size=    1024KiB time=00:00:05.84 bitrate=1435.2kbits/s speed=0.773x elapsed=0:00:07.56    "
        let progress = FFmpegProgressParser.parse(line)
        #expect(abs((progress?.mediaSeconds ?? 0) - 5.84) < 0.001)
        #expect(abs((progress?.speed ?? 0) - 0.773) < 0.001)
        #expect(abs((progress?.elapsedSeconds ?? 0) - 7.56) < 0.001)
    }

    @Test func rejectsFFmpegMetadataAndUnavailableTime() {
        #expect(FFmpegProgressParser.parse("    creation_time   : 2026-12-07T06:04:08.000000Z") == nil)
        #expect(FFmpegProgressParser.parse("frame=  285 fps= 30 q=29.0 size= 2816KiB time=N/A bitrate=N/A speed=N/A elapsed=0:00:09.57") == nil)
        #expect(FFmpegProgressParser.parse("") == nil)
    }
}

@Suite("Error classification")
struct ErrorClassifierTests {
    private func classify(_ stderr: [String], status: Int32 = 1, isProbe: Bool = false) -> DownloadError? {
        ErrorClassifier.classify(exitStatus: status, stderrLines: stderr, context: ClassificationContext(isProbe: isProbe))
    }

    @Test func recognisesHighSignalCases() {
        #expect(classify(["ERROR: Sign in to confirm you’re not a bot"])?.kind == .botCheck)
        #expect(classify(["ERROR: HTTP Error 429: Too Many Requests"])?.kind == .rateLimited)
        #expect(classify(["ERROR: HTTP Error 403: Forbidden"])?.kind == .httpForbidden)
        #expect(classify(["ERROR: [youtube] x: Private video"])?.kind == .privateVideo)
        #expect(classify(["ERROR: This video is members-only"])?.kind == .membersOnly)
        #expect(classify(["ERROR: Video unavailable"])?.kind == .unavailable)
        #expect(classify(["ERROR: No space left on device"])?.kind == .diskFull)
        #expect(classify(["ERROR: unable to extract player response"])?.kind == .extractorBroken)
        #expect(classify(["ERROR: [youtube] x: Premieres in 2 hours"])?.kind == .upcoming)
        #expect(classify(["ERROR: [youtube] x: This live event will begin in 2 hours", "is_live"])?.kind == .liveStream)
        #expect(classify(["ERROR: unable to download video data: HTTP Error 403"])?.kind == .httpForbidden)
        #expect(classify(["ERROR: Unable to extract signature"])?.kind == .extractorBroken)
        #expect(classify(["ERROR: requested format is not available"])?.kind == .noMatchingFormat)
        #expect(classify(["ERROR: [youtube] x: Video unavailable. This video is not available in your country"])?.kind == .geoRestricted)
    }

    @Test func cancellationAndInterruptionWin() {
        let cancelled = ErrorClassifier.classify(
            exitStatus: 130,
            stderrLines: ["ERROR: HTTP Error 403"],
            context: ClassificationContext(wasCancelled: true)
        )
        #expect(cancelled?.kind == .cancelled)
        let interrupted = ErrorClassifier.classify(
            exitStatus: 1,
            stderrLines: [],
            context: ClassificationContext(wasInterrupted: true)
        )
        #expect(interrupted?.kind == .interrupted)
    }

    @Test func successHasNoError() {
        #expect(classify([], status: 0) == nil)
    }

    @Test func unknownFallsBackWithoutInventingACause() {
        let error = classify(["ERROR: something entirely new happened"])
        #expect(error?.kind == .unknown)
        #expect(error?.isRetryable == true)
    }

    @Test func sanitizesURLsInTechnicalDetail() {
        let error = classify(["ERROR: unable to download https://example.com/secret?token=abc"])
        #expect(error?.technicalDetail?.contains("token=abc") != true)
        #expect(error?.technicalDetail?.contains("example.com") == true)
    }
}

@Suite("Job state machine")
struct JobStateTests {
    @Test func happyPaths() {
        #expect(JobState.queued.canTransition(to: .probing))
        #expect(JobState.queued.canTransition(to: .awaitingConfirmation))
        #expect(JobState.probing.canTransition(to: .downloading))
        #expect(JobState.downloading.canTransition(to: .processing))
        #expect(JobState.processing.canTransition(to: .completed))
        #expect(JobState.downloading.canTransition(to: .cancelling))
        #expect(JobState.cancelling.canTransition(to: .cancelled))
    }

    @Test func terminalStatesNeverRevive() {
        for state in [JobState.completed, .completedWithFailures, .failed, .cancelled, .interrupted] {
            for target in JobState.allCases where target != state {
                #expect(state.canTransition(to: target) == false, "\(state) → \(target) must be invalid")
            }
        }
    }

    @Test func cuttingProgressIsIndeterminateOnlyWithoutAFraction() {
        #expect(!ProgressSnapshot(stage: .cutting, fraction: 0.4).isIndeterminate)
        #expect(ProgressSnapshot(stage: .cutting).isIndeterminate)
        #expect(ProgressSnapshot(stage: .probing, fraction: 0.2).isIndeterminate)
    }

    @Test func cancellationCannotComplete() {
        #expect(JobState.cancelling.canTransition(to: .completed) == false)
        #expect(JobState.cancelled.canTransition(to: .completed) == false)
        #expect(JobState.failed.canTransition(to: .completed) == false)
    }

    @Test func probingOnlyReachesAllowedStates() {
        #expect(JobState.probing.canTransition(to: .failed))
        #expect(JobState.probing.canTransition(to: .awaitingConfirmation))
        #expect(JobState.probing.canTransition(to: .completed) == false)
    }
}

@Suite("Cookies")
struct CookieTests {
    @Test func defaultsToSafariForBrowserCookies() {
        let settings = Settings()
        #expect(settings.browserCookies.browser == .safari)
        #expect(SupportedBrowser.allCases.first == .safari)
        #expect(settings.cookieMode == .none)
    }

    @Test func netscapeRoundTrip() throws {
        let jar = NetscapeCookieJar(cookies: [
            NetscapeCookie(domain: ".example.com", includeSubdomains: true, path: "/", isSecure: true,
                           expires: Date(timeIntervalSince1970: 2_000_000_000), name: "sid", value: "abc", isHTTPOnly: true),
            NetscapeCookie(domain: "other.com", includeSubdomains: false, name: "x", value: "y")
        ])
        let text = jar.serialized()
        // Python's MozillaCookieJar rejects a domain cookie without the dot.
        #expect(text.contains("#HttpOnly_.example.com\tTRUE"))
        #expect(text.contains("other.com\tFALSE"))
        let parsed = try NetscapeCookieJar.parse(text)
        #expect(parsed.cookies.count == 2)
        #expect(parsed.cookies.contains { $0.name == "sid" && $0.isHTTPOnly && $0.isSecure })
        #expect(parsed.cookies.contains { $0.name == "sid" && $0.includeSubdomains })
    }

    @Test func rejectsMalformedFile() {
        #expect(throws: CookieFileError.self) {
            _ = try NetscapeCookieJar.parse("# just a comment\n")
        }
    }

    @Test func filtersToHostAndParents() {
        let jar = NetscapeCookieJar(cookies: [
            NetscapeCookie(domain: ".example.com", includeSubdomains: true, name: "a", value: "1"),
            NetscapeCookie(domain: "sub.example.com", includeSubdomains: false, name: "b", value: "2"),
            NetscapeCookie(domain: ".unrelated.com", includeSubdomains: true, name: "c", value: "3")
        ])
        let filtered = jar.filtered(forHost: "www.example.com")
        #expect(Set(filtered.cookies.map(\.name)) == ["a"])
        #expect(jar.filtered(forHost: "sub.example.com").cookies.count == 2)
    }

    @Test func chromiumCryptoRoundTrip() throws {
        let key = ChromiumCookieReader.deriveKey(password: "correct horse")
        let encrypted = ChromiumCookieReader.encryptedFixtureValue(
            "cookie-value", key: key, hostKey: ".example.com", includeHostHash: true
        )
        let reader = ChromiumCookieReader(keyOverride: key)
        let value = try reader.decryptChromiumValue(encrypted, hostKey: ".example.com", key: key)
        #expect(value == "cookie-value")
    }

    @Test func chromiumReadsEncryptedDatabaseAndChecksAccess() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("chromium-db-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let databaseURL = root.appendingPathComponent("Cookies")

        var database: OpaquePointer?
        #expect(sqlite3_open(databaseURL.path, &database) == SQLITE_OK)
        let schema = """
        CREATE TABLE meta (key TEXT, value TEXT);
        INSERT INTO meta VALUES ('version', '24');
        CREATE TABLE cookies (
            host_key TEXT, name TEXT, value TEXT, encrypted_value BLOB,
            path TEXT, expires_utc INTEGER, is_secure INTEGER,
            is_httponly INTEGER, is_persistent INTEGER, has_expires INTEGER
        );
        """
        #expect(sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK)

        let key = ChromiumCookieReader.deriveKey(password: "correct horse")
        let encrypted = ChromiumCookieReader.encryptedFixtureValue(
            "database-secret", key: key, hostKey: ".example.com", includeHostHash: true
        )
        var insert: OpaquePointer?
        #expect(sqlite3_prepare_v2(
            database,
            "INSERT INTO cookies VALUES ('.example.com', 'sid', '', ?, '/', 0, 0, 1, 1, 0)",
            -1, &insert, nil
        ) == SQLITE_OK)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        encrypted.withUnsafeBytes { bytes in
            _ = sqlite3_bind_blob(insert, 1, bytes.baseAddress, Int32(bytes.count), transient)
        }
        #expect(sqlite3_step(insert) == SQLITE_DONE)
        sqlite3_finalize(insert)
        sqlite3_close(database)

        let reader = ChromiumCookieReader(keyOverride: key)
        let jar = try reader.cookies(databaseURL: databaseURL, for: "www.example.com")
        #expect(jar.cookies.count == 1)
        #expect(jar.cookies.first?.value == "database-secret")
        #expect(jar.cookies.first?.includeSubdomains == true)
        let checked = try reader.validateAccess(databaseURL: databaseURL)
        #expect(checked == 1)
    }

    @Test func chromiumRejectsUnknownScheme() {
        let reader = ChromiumCookieReader(keyOverride: Data(repeating: 0, count: 16))
        #expect(throws: ChromiumCookieError.self) {
            _ = try reader.decryptChromiumValue(Data("v20abcd".utf8), hostKey: ".example.com", key: Data(repeating: 0, count: 16))
        }
    }

    @Test func domainMatching() {
        #expect(ChromiumCookieReader.domainApplies(".example.com", to: "www.example.com"))
        #expect(ChromiumCookieReader.domainApplies("example.com", to: "example.com"))
        #expect(!ChromiumCookieReader.domainApplies(".example.com", to: "notexample.com"))
    }

    @Test func yabSpacesReadProfilesAndNames() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("yab-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let chromium = root.appendingPathComponent("Chromium")
        let physical = "11111111-1111-1111-1111-111111111111"
        let logical = "22222222-2222-2222-2222-222222222222"
        let space = chromium.appendingPathComponent("space-\(physical)")
        try FileManager.default.createDirectory(at: space, withIntermediateDirectories: true)
        try Data("fixture".utf8).write(to: space.appendingPathComponent("Cookies"))

        let profiles = root.appendingPathComponent("ChromiumProfiles")
        try FileManager.default.createDirectory(at: profiles, withIntermediateDirectories: true)
        let profile = ["physical": physical, "logical": logical, "shared": true] as [String: Any]
        try JSONSerialization.data(withJSONObject: profile).write(
            to: profiles.appendingPathComponent("\(physical)-shared.json")
        )
        let spacesJSON = [["id": logical, "name": "Work"]]
        try JSONSerialization.data(withJSONObject: spacesJSON).write(to: root.appendingPathComponent("spaces.json"))

        let source = YabCookieSource(root: root)
        let spaces = try source.spaces()
        #expect(spaces.count == 1)
        #expect(spaces.first?.name == "Work")
        #expect(spaces.first?.isShared == true)
        #expect(spaces.first?.databaseURL != nil)
    }
}

@Suite("Persistence")
struct StoreTests {
    private func makePaths() -> PenguinPaths {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("store-test-\(UUID().uuidString)")
        return PenguinPaths.temporary(root: root)
    }

    @Test func settingsRoundTripAndDefaults() async throws {
        let paths = makePaths()
        defer { try? FileManager.default.removeItem(at: paths.applicationSupport.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = await Store.open(paths: paths)
        var settings = await store.currentSettings()
        #expect(settings.cookieMode == .none)
        #expect(settings.automaticallyInstallUpdates == false)
        #expect(settings.allowURLSchemeAutoDownload == false)
        settings.cookieMode = .yab
        settings.destinationFolder = "/tmp/target"
        settings.automaticallyInstallUpdates = true
        settings.allowURLSchemeAutoDownload = true
        try await store.updateSettings(settings)

        let reopened = await Store.open(paths: paths)
        let loaded = await reopened.currentSettings()
        #expect(loaded.cookieMode == .yab)
        #expect(loaded.destinationFolder == "/tmp/target")
        #expect(loaded.automaticallyInstallUpdates)
        #expect(loaded.allowURLSchemeAutoDownload)
    }

    @Test func legacySettingsWithoutAutomaticInstallDecodeToOff() throws {
        let json = #"{"schemaVersion":1,"settings":{"mediaMode":"audio","automaticUpdateChecks":false}}"#
        let envelope = try JSONDecoder().decode(SettingsEnvelope.self, from: Data(json.utf8))
        #expect(envelope.settings.mediaMode == .audio)
        #expect(envelope.settings.automaticUpdateChecks == false)
        #expect(envelope.settings.automaticallyInstallUpdates == false)
        #expect(envelope.settings.allowURLSchemeAutoDownload == false)
    }

    @Test func corruptQueueIsMovedAside() async throws {
        let paths = makePaths()
        try paths.createDirectories()
        try Data("{ definitely not json".utf8).write(to: paths.queueFile)
        let store = await Store.open(paths: paths)
        let notices = await store.takeNotices()
        #expect(notices.contains { $0.message.contains("queue.json") })
        let queue = await store.currentQueue()
        #expect(queue.jobs.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(atPath: paths.applicationSupport.path)
        #expect(files.contains { $0.hasPrefix("queue.json.corrupt-") })

        try? FileManager.default.removeItem(at: paths.applicationSupport.deletingLastPathComponent().deletingLastPathComponent())
    }

    @Test func newerSchemaIsReadOnly() async throws {
        let paths = makePaths()
        try paths.createDirectories()
        try Data("{\"schemaVersion\": 999, \"settings\": {}}".utf8).write(to: paths.settingsFile)
        let store = await Store.open(paths: paths)
        #expect(await store.isReadOnly("settings.json"))
        do {
            try await store.updateSettings(Settings())
            Issue.record("Expected read-only failure")
        } catch {
            // expected
        }
        try? FileManager.default.removeItem(at: paths.applicationSupport.deletingLastPathComponent().deletingLastPathComponent())
    }

    @Test func historyIsBounded() async throws {
        let paths = makePaths()
        defer { try? FileManager.default.removeItem(at: paths.applicationSupport.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = await Store.open(paths: paths)
        for index in 0..<(Store.historyLimit + 5) {
            try await store.appendHistory(HistoryEntry(
                jobID: UUID(), title: "Item \(index)", host: "example.com", mode: .video, outcome: .completed
            ))
        }
        let history = await store.currentHistory()
        #expect(history.count == Store.historyLimit)
        #expect(history.first?.title == "Item \(Store.historyLimit + 4)")
    }
}

@Suite("Process runner")
struct ProcessRunnerTests {
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String] = []
        func append(_ value: String) { lock.lock(); values.append(value); lock.unlock() }
        func all() -> [String] { lock.lock(); defer { lock.unlock() }; return values }
    }

    @Test func capturesStdoutAndStderr() async throws {
        let collector = Collector()
        let runner = ProcessRunner()
        let exit = try await runner.run(
            ProcessSpec(
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "echo out; echo err >&2; exit 3"],
                environment: ["PATH": "/usr/bin:/bin"]
            )
        ) { event in
            switch event {
            case .stdoutLine(let line): collector.append("out:\(line)")
            case .stderrLine(let line): collector.append("err:\(line)")
            }
        }
        #expect(exit.code == 3)
        #expect(!exit.succeeded)
        #expect(collector.all().contains("out:out"))
        #expect(collector.all().contains("err:err"))
    }

    @Test func cancellationEscalatesAndReports() async throws {
        let runner = ProcessRunner()
        let started = Date()
        let task = Task {
            try await runner.run(
                ProcessSpec(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "sleep 30"], environment: [:]),
                timeout: nil
            ) { _ in }
        }
        try await Task.sleep(for: .milliseconds(300))
        await runner.cancel()
        let exit = try await task.value
        #expect(exit.wasCancelled)
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test func timeoutThrows() async throws {
        let runner = ProcessRunner()
        do {
            _ = try await runner.run(
                ProcessSpec(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "sleep 30"], environment: [:]),
                timeout: .milliseconds(300)
            ) { _ in }
            Issue.record("Expected timeout")
        } catch let error as ProcessError {
            #expect(error == .timeout)
        }
    }

    @Test func capsAbsurdlyLongLines() async throws {
        let collector = Collector()
        let runner = ProcessRunner(maxLineBytes: 64)
        _ = try await runner.run(
            ProcessSpec(
                executable: URL(fileURLWithPath: "/usr/bin/python3"),
                arguments: ["-c", "print('a' * 5000); print('after')"],
                environment: [:]
            )
        ) { event in
            if case .stdoutLine(let line) = event { collector.append(line) }
        }
        let lines = collector.all()
        #expect(lines.contains("after"))
        #expect(lines.allSatisfy { $0.utf8.count <= 128 })
    }

    @Test func missingExecutableFails() async {
        let runner = ProcessRunner()
        do {
            _ = try await runner.run(
                ProcessSpec(executable: URL(fileURLWithPath: "/nonexistent/tool"), arguments: [], environment: [:])
            ) { _ in }
            Issue.record("Expected spawn failure")
        } catch {
            // expected
        }
    }

    @Test func splitsCarriageReturnProgressIntoSeparateLines() async throws {
        let collector = Collector()
        let runner = ProcessRunner()
        _ = try await runner.run(
            ProcessSpec(
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "printf 'frame=1 time=00:00:01.00\\rframe=2 time=00:00:02.00\\r'"],
                environment: [:]
            )
        ) { event in
            if case .stdoutLine(let line) = event { collector.append(line) }
        }
        let lines = collector.all()
        #expect(lines.contains { $0.contains("time=00:00:01.00") })
        #expect(lines.contains { $0.contains("time=00:00:02.00") })
    }
}

@Suite("Probe decoding")
struct ProbeJSONTests {
    @Test func decodesSingleVideo() throws {
        let json = """
        {
          "_type": "video", "id": "abc123", "title": "A Video",
          "webpage_url": "https://example.com/watch?v=abc123",
          "duration": 120, "uploader": "Someone",
          "live_status": "not_live",
          "formats": [
            {"format_id": "137", "ext": "mp4", "height": 1080, "vcodec": "avc1.640028", "acodec": "none", "filesize": 1000},
            {"format_id": "140", "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "filesize": 100}
          ]
        }
        """
        let probe = try ProbeJSON.decode(Data(json.utf8), fallbackURL: "https://example.com/watch?v=abc123")
        #expect(!probe.isCollection)
        #expect(probe.title == "A Video")
        #expect(probe.formats.count == 2)
        #expect(probe.availableHeights == [1080])
        #expect(probe.liveState == .notLive)
    }

    @Test func decodesPlaylistAndTruncation() throws {
        let json = """
        {
          "_type": "playlist", "id": "PL1", "title": "My List",
          "playlist_count": 100,
          "entries": [
            {"id": "vid1", "title": "One", "url": "vid1", "ie_key": "Youtube", "duration": 10},
            {"id": "vid2", "title": "Two", "webpage_url": "https://example.com/vid2"}
          ]
        }
        """
        let probe = try ProbeJSON.decode(Data(json.utf8), fallbackURL: "https://example.com/list")
        #expect(probe.isCollection)
        #expect(probe.entryCount == 100)
        #expect(probe.entriesTruncated)
        #expect(probe.entries.count == 2)
        #expect(probe.entries.first?.urlString == "https://www.youtube.com/watch?v=vid1")
    }

    @Test func detectsWatchURLWithPlaylistContainer() throws {
        let json = """
        {"_type":"video","id":"v1","title":"V","webpage_url":"https://example.com/v1","playlist_id":"PL9","formats":[]}
        """
        let probe = try ProbeJSON.decode(Data(json.utf8), fallbackURL: "https://example.com/v1")
        #expect(!probe.isCollection)
        #expect(probe.hasPlaylistContainer)
    }

    @Test func decodesLiveAndUpcoming() throws {
        let live = try ProbeJSON.decode(Data("""
        {"_type":"video","id":"l","title":"Live","webpage_url":"https://example.com/l","is_live":true,"formats":[]}
        """.utf8), fallbackURL: "https://example.com/l")
        #expect(live.liveState == .live)
        #expect(live.liveState.blocksDownload)

        let upcoming = try ProbeJSON.decode(Data("""
        {"_type":"video","id":"u","title":"Soon","webpage_url":"https://example.com/u","live_status":"is_upcoming",
         "release_timestamp":2000000000,"formats":[]}
        """.utf8), fallbackURL: "https://example.com/u")
        #expect(upcoming.liveState == .upcoming)
        #expect(upcoming.scheduledStartTime != nil)
    }
}

@Suite("Formatting and Mach-O")
struct SupportTests {
    @Test func durationFormatting() {
        #expect(ByteFormat.duration(59) == "0:59")
        #expect(ByteFormat.duration(61) == "1:01")
        #expect(ByteFormat.duration(3661) == "1:01:01")
        #expect(ByteFormat.duration(nil) == nil)
    }

    @Test func filenameBudgetNeverSplitsGraphemes() {
        let stem = String(repeating: "👨‍👩‍👧‍👦", count: 100)
        let name = FilenameBudget.truncatedStem(stem, suffix: ".mp4")
        #expect(FilenameBudget.fits(name))
        #expect(name.hasSuffix(".mp4"))
        #expect(name.unicodeScalars.allSatisfy { $0.isASCII || $0.value > 0x2000 })
    }

    @Test func detectsThinARM64MachO() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("thin-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        var bytes: [UInt8] = [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01]
        bytes.append(contentsOf: [UInt8](repeating: 0, count: 24))
        try Data(bytes).write(to: file)
        let info = MachOInspector.inspect(file)
        #expect(info.isMachO)
        #expect(info.architectures.contains("arm64"))
        #expect(MachOInspector.isARM64(file))
    }

    @Test func detectsFatBinaryArchitectures() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fat-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        var bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x02]
        func entry(_ cpu: UInt32) -> [UInt8] {
            let be = [UInt8((cpu >> 24) & 0xFF), UInt8((cpu >> 16) & 0xFF), UInt8((cpu >> 8) & 0xFF), UInt8(cpu & 0xFF)]
            return be + [0, 0, 0, 0] + [UInt8](repeating: 0, count: 12)
        }
        bytes += entry(0x0100_0007)
        bytes += entry(0x0100_000C)
        try Data(bytes).write(to: file)
        let info = MachOInspector.inspect(file)
        #expect(info.architectures.contains("x86_64"))
        #expect(info.architectures.contains("arm64"))
    }

    @Test func rejectsNonMachO() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("text-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("#!/bin/sh\necho hi\n".utf8).write(to: file)
        #expect(!MachOInspector.inspect(file).isMachO)
    }
}
