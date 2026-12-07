import Foundation
import Testing
@testable import PenguinCore

/// Guards the parsers against output captured from the pinned yt-dlp build.
/// Refresh these fixtures with the commands in _shared/yt-dlp-flags.md when the
/// pinned version changes; the real-download canary checks the same paths end
/// to end.
@Suite("Real yt-dlp fixtures")
struct RealOutputFixtures {
    private func text(_ relative: String) throws -> String {
        let root = try #require(Bundle.module.resourceURL)
        let url = root.appendingPathComponent("Fixtures").appendingPathComponent(relative)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func data(_ relative: String) throws -> Data {
        let root = try #require(Bundle.module.resourceURL)
        let url = root.appendingPathComponent("Fixtures").appendingPathComponent(relative)
        return try Data(contentsOf: url)
    }

    @Test func decodesArchiveOrgProbeJSON() throws {
        let probe = try ProbeJSON.decode(
            data("probe/archive-org-big-buck-bunny.json"),
            fallbackURL: "https://archive.org/details/BigBuckBunny_124"
        )

        #expect(probe.title == "Big Buck Bunny")
        #expect(probe.mediaID == "BigBuckBunny_124")
        #expect(probe.duration ?? 0 > 500)
        #expect(probe.formats.count >= 3)
        #expect(probe.isCollection == false)
        #expect(probe.liveState.blocksDownload == false)
        #expect(probe.availableHeights.contains(300))
        #expect(probe.availableHeights.contains(720))

        let estimate = probe.estimatedBytes(
            mode: .video,
            preset: .compatible,
            maxHeight: 360,
            audioFormat: .m4a
        )
        #expect((estimate ?? 0) > 50_000_000)
    }

    @Test func parsesCapturedProgressAndPathRecords() throws {
        let sample = try text("run/progress-sample.txt")
        let parser = ProgressParser(nonce: "fx")
        var downloads: [DownloadProgressRecord] = []
        var paths: [String] = []

        for line in sample.split(separator: "\n") {
            switch parser.parse(String(line)) {
            case .download(let record):
                downloads.append(record)
            case .outputPath(let path):
                paths.append(path)
            default:
                Issue.record("Unexpected line in the progress fixture: \(line.prefix(80))")
            }
        }

        #expect(downloads.count >= 5)
        #expect(downloads.allSatisfy { $0.totalBytes == 46_935_223 })
        #expect(downloads.allSatisfy { ($0.fraction ?? -1) >= 0 && ($0.fraction ?? 2) <= 1 })
        #expect(downloads.last?.status == "finished")
        #expect(downloads.last?.fraction == 1)
        #expect(paths.count == 1)
        #expect(paths.first?.hasSuffix(".m4a") == true)

        // Every captured download line must be accepted, not just the sample.
        let full = try text("run/download-stdout.txt")
        let accepted = full.split(separator: "\n").compactMap { parser.parse(String($0)) }
        #expect(accepted.filter { if case .download = $0 { true } else { false } }.count == 30)
    }

    @Test func parsesCapturedPostprocessRecords() throws {
        let stderr = try text("run/download-stderr.txt")
        let parser = ProgressParser(nonce: "fx")
        let records = stderr.split(separator: "\n").compactMap { parser.parse(String($0)) }

        let postprocess = records.compactMap { record -> PostProcessRecord? in
            if case .postprocess(let value) = record { return value }
            return nil
        }
        #expect(postprocess.count == 4)
        #expect(postprocess.compactMap(\.postprocessor) == ["ExtractAudio", "ExtractAudio", "MoveFiles", "MoveFiles"])
        #expect(postprocess.map(\.status) == ["started", "finished", "started", "finished"])
    }

    @Test func classifiesCapturedErrorLines() {
        let cases: [(String, DownloadErrorKind)] = [
            (
                "ERROR: [archive.org] item: Unable to download webpage: HTTP Error 404: Not Found",
                .extractorBroken
            ),
            (
                "ERROR: [youtube] AAAAAAAAAAA: This video is unavailable",
                .unavailable
            ),
            (
                "ERROR: unable to download video data: HTTP Error 403: Forbidden",
                .httpForbidden
            ),
            (
                "ERROR: Postprocessing: Conversion failed!",
                .ffmpegFailure
            ),
            (
                "ERROR: HTTP Error 429: Too Many Requests",
                .rateLimited
            ),
            (
                "ERROR: No space left on device",
                .diskFull
            ),
            (
                "ERROR: unable to download video data: [Errno 63] File name too long",
                .filenameTooLong
            ),
            (
                "ERROR: Sign in to confirm you’re not a bot",
                .botCheck
            ),
        ]

        for (line, expected) in cases {
            let error = ErrorClassifier.classify(exitStatus: 1, stderrLines: [line])
            #expect(error?.kind == expected, "\(line) classified as \(String(describing: error?.kind))")
        }
    }
}
