import Foundation
import Testing
@testable import PenguinCore

/// Opt-in canary that exercises the real bundled yt-dlp, FFmpeg, and a small
/// Creative Commons item. Run with:
///   PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary
/// It is skipped in the ordinary suite because it uses the network.
@Suite("Real download canary")
struct RealDownloadCanary {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PENGUIN_REAL_DOWNLOAD"] == "1"))
    func downloadsCreativeCommonsItemEndToEnd() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("penguin-real-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let tools = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // PenguinCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repository root
            .appendingPathComponent("Tools", isDirectory: true)
        let destination = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let paths = PenguinPaths.temporary(root: root)

        let manager = await DownloadManager.open(paths: paths, toolsDirectory: tools)
        let settings = Settings(destinationFolder: destination.path, cookieMode: .none)
        await manager.setSettings(settings)

        _ = try await manager.enqueue(
            url: "https://archive.org/details/BigBuckBunny_124",
            mode: .video,
            preset: .compatible,
            maxHeight: 360,
            audioFormat: .m4a
        )

        let preview = try await wait(manager, timeout: 90) {
            $0.pendingConfirmation == .preview
        }
        #expect(preview.title?.contains("Big Buck Bunny") == true)
        #expect(preview.mediaID != nil)

        await manager.confirm(jobID: preview.id)
        let finished = try await wait(manager, timeout: 600) { $0.state.isTerminal }

        #expect(finished.state == .completed, "state: \(finished.state), error: \(finished.error?.message ?? "none")")
        let path = try #require(finished.outputPath)
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
        #expect(size > 100_000)
        #expect(FileManager.default.fileExists(atPath: path))

        let history = await manager.currentHistory()
        #expect(history.first(where: { $0.jobID == preview.id })?.outcome == .completed)
    }

    private func wait(
        _ manager: DownloadManager,
        timeout: TimeInterval,
        _ predicate: (Job) -> Bool
    ) async throws -> Job {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let job = await manager.currentJobs().first(where: predicate) {
                return job
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        let jobs = await manager.currentJobs()
        throw CanaryError.timeout(jobs.map { "\($0.state.rawValue):\($0.error?.message ?? "-")" }.joined(separator: " | "))
    }

    enum CanaryError: Error {
        case timeout(String)
    }
}
