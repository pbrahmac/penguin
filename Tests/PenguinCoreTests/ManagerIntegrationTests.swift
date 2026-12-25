import Foundation
import Testing
@testable import PenguinCore

/// End-to-end tests for the queue against a scripted yt-dlp stand-in. They
/// exercise the real ProcessRunner, probe decoding, persistence, progress
/// parsing, cancellation, and collection aggregation.
@Suite("Download manager integration", .serialized)
struct DownloadManagerIntegrationTests {

    // MARK: - Single download

    @Test func downloadsSingleItemFromPreviewToHistory() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()

        _ = try await manager.enqueue(
            url: "https://example.com/watch?v=abc",
            mode: .video,
            preset: .compatible,
            maxHeight: 720,
            audioFormat: .m4a
        )

        let preview = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.state == .awaitingConfirmation && $0.pendingConfirmation == .preview
        }
        #expect(preview.title == "Fake Video")
        #expect(preview.mediaID == "fake1")
        #expect(preview.duration == 125)
        #expect(preview.estimatedBytes != nil)

        await manager.confirm(jobID: preview.id)
        let completed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.state.isTerminal
        }
        #expect(completed.state == .completed, "state was \(completed.state): \(completed.error?.message ?? "")")
        let path = try #require(completed.outputPath)
        #expect(FileManager.default.fileExists(atPath: path))
        #expect(completed.outputFileBytes != nil)

        let history = try await env.waitForHistory(manager) { !$0.isEmpty }
        #expect(history.count == 1)
        #expect(history.first?.outcome == .completed)
        #expect(history.first?.title == "Fake Video")

        let snapshot = await manager.snapshot()
        #expect(snapshot.activeJobID == nil)
    }

    // MARK: - Failure and retry

    @Test func classifiesFailureAndRetryCreatesFreshJob() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()

        _ = try await manager.enqueue(
            url: "https://example.com/fail", mode: .video, preset: .compatible,
            maxHeight: 1080, audioFormat: .m4a
        )
        let preview = try await env.waitForJob(manager) { $0.pendingConfirmation == .preview }
        await manager.confirm(jobID: preview.id)

        let failed = try await env.waitForJob(manager, timeout: .seconds(20)) { $0.state.isTerminal }
        #expect(failed.state == .failed)
        #expect(failed.error?.kind == .unavailable)

        // The partial files survive a failure so a retry can resume them. The
        // summary must include them even while the queue loop is still
        // finishing the failed run.
        let partialDirectory = env.paths.jobTempDirectory(name: failed.tempDirectoryName)
        #expect(FileManager.default.fileExists(atPath: partialDirectory.path))
        let stored = await manager.partialDownloadSummary()
        #expect(stored.count == 1)

        let retryID = await manager.retry(jobID: failed.id)
        let newID = try #require(retryID)
        #expect(newID != failed.id)
        let retried = try await env.waitForJob(manager, timeout: .seconds(10)) {
            $0.id == newID && $0.pendingConfirmation == .preview
        }
        #expect(retried.retryOf == failed.id)
        // A retry resumes the original job's partial files.
        #expect(retried.tempDirectoryName == failed.tempDirectoryName)
    }

    @Test func retryResumesTheOriginalPartialFile() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()

        _ = try await manager.enqueue(
            url: "https://example.com/resume", mode: .video, preset: .compatible,
            maxHeight: 1080, audioFormat: .m4a
        )
        let preview = try await env.waitForJob(manager) { $0.pendingConfirmation == .preview }
        await manager.confirm(jobID: preview.id)

        let failed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == preview.id && $0.state.isTerminal
        }
        #expect(failed.state == .failed)
        let tempDirectory = env.paths.jobTempDirectory(name: failed.tempDirectoryName)
        let partial = tempDirectory.appendingPathComponent("Fake resume.mp4.part")
        #expect(FileManager.default.fileExists(atPath: partial.path))

        let retryID = try #require(await manager.retry(jobID: failed.id))
        let retryPreview = try await env.waitForJob(manager, timeout: .seconds(10)) {
            $0.id == retryID && $0.pendingConfirmation == .preview
        }
        await manager.confirm(jobID: retryPreview.id)

        let completed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == retryID && $0.state.isTerminal
        }
        #expect(completed.state == .completed, "state was \(completed.state): \(completed.error?.message ?? "")")
        let output = try #require(completed.outputPath)
        let bytes = try Data(contentsOf: URL(fileURLWithPath: output))
        #expect(String(decoding: bytes, as: UTF8.self) == "first-half-second-half")
        // A completed download removes its partial directory.
        #expect(!FileManager.default.fileExists(atPath: tempDirectory.path))
    }

    // MARK: - Duplicates and deleted files

    @Test func videoDoesNotCollideWithAnAudioDownloadOfTheSameMedia() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let url = "https://example.com/watch?v=abc"

        let audioID = try await manager.enqueue(
            url: url, mode: .audio, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let audioPreview = try await env.waitForJob(manager) {
            $0.id == audioID && $0.pendingConfirmation == .preview
        }
        await manager.confirm(jobID: audioPreview.id)
        let audio = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == audioID && $0.state.isTerminal
        }
        #expect(audio.state == .completed)

        let videoID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let videoPreview = try await env.waitForJob(manager) {
            $0.id == videoID && $0.pendingConfirmation == .preview
        }
        await manager.confirm(jobID: videoPreview.id)
        let video = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == videoID && $0.state.isTerminal
        }
        #expect(video.state == .completed, "video was blocked by an audio entry")
    }

    @Test func clipIsStoredAndDoesNotCollideWithFullOrOtherClips() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let url = "https://example.com/watch?v=abc"
        let clip = ClipRange(start: 10, end: 20)

        let clipID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080,
            audioFormat: .m4a, clip: clip
        )
        let preview = try await env.waitForJob(manager) {
            $0.id == clipID && $0.pendingConfirmation == .preview
        }
        #expect(preview.clip == clip)
        #expect(preview.estimatedBytes == 344_000) // 10 of 125 seconds of the 1080p estimate
        await manager.confirmPreview(jobID: preview.id, clip: preview.clip)

        let completed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == clipID && $0.state.isTerminal
        }
        #expect(completed.state == .completed, "state was \(completed.state): \(completed.error?.message ?? "")")
        #expect(completed.clip == clip)
        let history = try await env.waitForHistory(manager) { $0.first?.clip == clip }
        #expect(history.first?.clip == clip)

        // A full download of the same media is a different output, so it must
        // reach the normal preview instead of the duplicate prompt.
        let fullID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let fullPreview = try await env.waitForJob(manager) {
            $0.id == fullID && $0.pendingConfirmation != nil
        }
        #expect(fullPreview.pendingConfirmation == .preview)
        #expect(fullPreview.clip == nil)

        // A second, different range is also a distinct output.
        let otherClip = ClipRange(start: 30, end: 40)
        let otherID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080,
            audioFormat: .m4a, clip: otherClip
        )
        let otherPreview = try await env.waitForJob(manager) {
            $0.id == otherID && $0.pendingConfirmation != nil
        }
        #expect(otherPreview.pendingConfirmation == .preview)
        #expect(otherPreview.clip == otherClip)
    }

    @Test func clippedDownloadReportsCutProgress() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let clip = ClipRange(start: 5, end: 15)

        let id = try await manager.enqueue(
            url: "https://example.com/watch?v=abc", mode: .video, preset: .compatible,
            maxHeight: 1080, audioFormat: .m4a, clip: clip
        )
        let preview = try await env.waitForJob(manager) { $0.id == id && $0.pendingConfirmation == .preview }
        await manager.confirmPreview(jobID: preview.id, clip: clip)

        // ffmpeg's stderr status lines must become a determinate cutting stage.
        let cutting = try await env.waitForJob(manager, timeout: .seconds(10)) {
            guard let progress = $0.progress, progress.stage == .cutting,
                  let fraction = progress.fraction else { return false }
            return $0.id == id && fraction > 0 && fraction < 1
        }
        #expect(cutting.progress?.fraction ?? 0 > 0)

        let done = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == id && $0.state.isTerminal
        }
        #expect(done.state == .completed)
    }

    @Test func retryPreservesTheClipRange() async throws {        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let clip = ClipRange(start: 5, end: 15)

        let id = try await manager.enqueue(
            url: "https://example.com/fail", mode: .video, preset: .compatible,
            maxHeight: 1080, audioFormat: .m4a, clip: clip
        )
        let preview = try await env.waitForJob(manager) { $0.id == id && $0.pendingConfirmation == .preview }
        await manager.confirmPreview(jobID: preview.id, clip: clip)

        let failed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == id && $0.state.isTerminal
        }
        #expect(failed.state == .failed)
        #expect(failed.clip == clip)

        let retryID = try #require(await manager.retry(jobID: failed.id))
        let retried = try await env.waitForJob(manager, timeout: .seconds(10)) {
            $0.id == retryID && $0.pendingConfirmation == .preview
        }
        #expect(retried.clip == clip)
        #expect(retried.tempDirectoryName == failed.tempDirectoryName)
    }

    @Test func deletedOutputIsPrunedFromHistoryAndDoesNotBlock() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let url = "https://example.com/watch?v=abc"

        let firstID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let firstPreview = try await env.waitForJob(manager) {
            $0.id == firstID && $0.pendingConfirmation == .preview
        }
        await manager.confirm(jobID: firstPreview.id)
        let first = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == firstID && $0.state.isTerminal
        }
        #expect(first.state == .completed)
        let output = try #require(first.outputPath)
        try FileManager.default.removeItem(atPath: output)

        let secondID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let secondPreview = try await env.waitForJob(manager) {
            $0.id == secondID && $0.pendingConfirmation == .preview
        }
        await manager.confirm(jobID: secondPreview.id)
        let second = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == secondID && $0.state.isTerminal
        }
        #expect(second.state == .completed, "a deleted file still blocked the download")

        let history = try await env.waitForHistory(manager) { $0.count == 1 && $0.first?.jobID == secondID }
        #expect(history.count == 1)
        #expect(history.first?.jobID == secondID)
    }

    @Test func confirmingADuplicateDownloadsAgainInsteadOfRePrompting() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let url = "https://example.com/watch?v=abc"

        let firstID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let firstPreview = try await env.waitForJob(manager) {
            $0.id == firstID && $0.pendingConfirmation == .preview
        }
        await manager.confirm(jobID: firstPreview.id)
        _ = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == firstID && $0.state.isTerminal
        }

        let secondID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let secondPreview = try await env.waitForJob(manager) {
            $0.id == secondID && $0.pendingConfirmation == .preview
        }
        await manager.confirm(jobID: secondPreview.id)

        let duplicate = try await env.waitForJob(manager) {
            $0.id == secondID && $0.pendingConfirmation == .duplicate
        }
        #expect(duplicate.state == .awaitingConfirmation)

        await manager.confirm(jobID: secondID)
        let completed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == secondID && $0.state.isTerminal
        }
        #expect(completed.state == .completed, "Download Again re-prompted or stalled")
    }

    // MARK: - Auto-start (penguin:// auto=1)

    @Test func autoStartDownloadsWithoutPreviewWhenAllowedInSettings() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager(settings: env.settings(allowingAutoDownload: true))

        let jobID = try await manager.enqueue(
            url: "https://example.com/watch?v=abc",
            mode: .video, preset: .compatible, maxHeight: 720, audioFormat: .m4a,
            autoStart: true
        )

        // No confirm call anywhere: the job goes from probing to downloading
        // and completes on its own. (waitForJob polls; a parked preview would
        // time out here instead of completing.)
        let completed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == jobID && $0.state.isTerminal
        }
        #expect(completed.state == .completed, "state was \(completed.state): \(completed.error?.message ?? "")")
        #expect(completed.previewConfirmed)
        #expect(completed.outputPath != nil)
    }

    @Test func autoStartStillShowsPreviewWhenSettingsDisallowIt() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()

        let jobID = try await manager.enqueue(
            url: "https://example.com/watch?v=abc",
            mode: .video, preset: .compatible, maxHeight: 720, audioFormat: .m4a,
            autoStart: true
        )

        let preview = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == jobID && $0.state == .awaitingConfirmation && $0.pendingConfirmation == .preview
        }
        #expect(!preview.previewConfirmed)
    }

    @Test func autoStartDoesNotSkipCollectionConfirmation() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager(settings: env.settings(allowingAutoDownload: true))

        let jobID = try await manager.enqueue(
            url: "https://example.com/playlist?list=PL1",
            mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a,
            autoStart: true
        )

        let pending = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == jobID && $0.state == .awaitingConfirmation && $0.pendingConfirmation == .collection
        }
        #expect(pending.collection?.detectedEntryCount == 3)
    }

    @Test func autoStartDoesNotSkipDuplicateConfirmation() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager(settings: env.settings(allowingAutoDownload: true))
        let url = "https://example.com/watch?v=abc"

        let firstID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a,
            autoStart: true
        )
        _ = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == firstID && $0.state.isTerminal
        }

        let secondID = try await manager.enqueue(
            url: url, mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a,
            autoStart: true
        )
        let duplicate = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == secondID && $0.state == .awaitingConfirmation && $0.pendingConfirmation == .duplicate
        }
        #expect(duplicate.previewConfirmed)
    }

    // MARK: - Link destination

    @Test func downloadsIntoLinkSpecifiedFolderAndRetryKeepsIt() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let custom = env.root.appendingPathComponent("CustomClips", isDirectory: true)

        let jobID = try await manager.enqueue(
            url: "https://example.com/watch?v=abc",
            mode: .video, preset: .compatible, maxHeight: 720, audioFormat: .m4a,
            destinationFolder: custom.path
        )
        let preview = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == jobID && $0.pendingConfirmation == .preview
        }
        #expect(preview.destinationFolder == custom.path)

        await manager.confirm(jobID: preview.id)
        let completed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == jobID && $0.state.isTerminal
        }
        #expect(completed.state == .completed, "state was \(completed.state): \(completed.error?.message ?? "")")
        let output = try #require(completed.outputPath)
        #expect(output.hasPrefix(custom.path + "/"))
        #expect(FileManager.default.fileExists(atPath: output))
        #expect(!output.hasPrefix(env.destination.path + "/"))

        let retryID = try #require(await manager.retry(jobID: jobID))
        let retryPreview = try await env.waitForJob(manager, timeout: .seconds(10)) {
            $0.id == retryID && $0.pendingConfirmation == .preview
        }
        #expect(retryPreview.destinationFolder == custom.path)
    }

    @Test func autoStartDownloadsIntoLinkSpecifiedFolderWithoutPreview() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager(settings: env.settings(allowingAutoDownload: true))
        let custom = env.root.appendingPathComponent("AutoClips", isDirectory: true)

        let jobID = try await manager.enqueue(
            url: "https://example.com/watch?v=abc",
            mode: .video, preset: .compatible, maxHeight: 720, audioFormat: .m4a,
            autoStart: true,
            destinationFolder: custom.path
        )

        let completed = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == jobID && $0.state.isTerminal
        }
        #expect(completed.state == .completed, "state was \(completed.state): \(completed.error?.message ?? "")")
        #expect(completed.previewConfirmed)
        let output = try #require(completed.outputPath)
        #expect(output.hasPrefix(custom.path + "/"))
    }

    @Test func destinationThatIsAFileIsRejectedAtEnqueue() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let file = env.root.appendingPathComponent("not-a-folder")
        try Data("x".utf8).write(to: file)

        do {
            _ = try await manager.enqueue(
                url: "https://example.com/watch?v=abc",
                destinationFolder: file.path
            )
            Issue.record("Expected enqueue to reject a destination that is a file")
        } catch let error as ManagerError {
            #expect(error == .notAllowed("That destination is a file, not a folder."))
        }
    }

    @Test func collectionChildrenKeepLinkSpecifiedFolder() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()
        let custom = env.root.appendingPathComponent("PlaylistClips", isDirectory: true)

        let jobID = try await manager.enqueue(
            url: "https://example.com/playlist?list=PL1",
            mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a,
            destinationFolder: custom.path
        )
        let pending = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.id == jobID && $0.state == .awaitingConfirmation && $0.pendingConfirmation == .collection
        }
        #expect(pending.destinationFolder == custom.path)

        await manager.confirm(jobID: pending.id, collectionLimit: 2)
        let parent = try await env.waitForJob(manager, timeout: .seconds(30)) {
            $0.id == pending.id && $0.state.isTerminal
        }
        #expect(parent.state == .completed)

        let snapshot = await manager.snapshot()
        let children = snapshot.children(of: pending.id)
        #expect(children.count == 2)
        #expect(children.allSatisfy { $0.destinationFolder == custom.path })
        #expect(children.allSatisfy { $0.outputPath?.hasPrefix(custom.path + "/") == true })
    }

    // MARK: - Cancellation

    @Test func cancellationStopsProcessAndMarksJobCancelled() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()

        _ = try await manager.enqueue(
            url: "https://example.com/slow", mode: .video, preset: .compatible,
            maxHeight: 1080, audioFormat: .m4a
        )
        let preview = try await env.waitForJob(manager) { $0.pendingConfirmation == .preview }
        await manager.confirm(jobID: preview.id)

        let downloading = try await env.waitForJob(manager, timeout: .seconds(10)) {
            $0.state == .downloading && $0.id == preview.id
        }
        let started = Date()
        await manager.cancel(jobID: downloading.id)
        let cancelled = try await env.waitForJob(manager, timeout: .seconds(10)) { $0.state.isTerminal }
        #expect(cancelled.state == .cancelled)
        #expect(Date().timeIntervalSince(started) < 8)
        #expect(cancelled.outputPath == nil)
    }

    // MARK: - Collections

    @Test func collectionDownloadsConfirmedItemsAndAggregates() async throws {
        let env = try FakeEnvironment()
        defer { env.cleanup() }
        let manager = await env.openManager()

        _ = try await manager.enqueue(
            url: "https://example.com/playlist?list=PL1",
            mode: .video, preset: .compatible, maxHeight: 1080, audioFormat: .m4a
        )
        let pending = try await env.waitForJob(manager, timeout: .seconds(20)) {
            $0.state == .awaitingConfirmation && $0.pendingConfirmation == .collection
        }
        #expect(pending.collection?.detectedEntryCount == 3)
        let entries = await manager.probeResult(for: pending.id)?.entries ?? []
        #expect(entries.count == 3)
        #expect(entries.allSatisfy { $0.urlString != nil })

        await manager.confirm(jobID: pending.id, collectionLimit: 2)
        let parent = try await env.waitForJob(manager, timeout: .seconds(30)) {
            $0.id == pending.id && $0.state.isTerminal
        }
        #expect(parent.state == .completed)
        #expect(parent.collection?.completedChildren == 2)
        #expect(parent.collection?.failedChildren == 0)

        let snapshot = await manager.snapshot()
        let children = snapshot.children(of: pending.id)
        #expect(children.count == 2)
        #expect(children.allSatisfy { $0.state == .completed })
        #expect(children.allSatisfy { $0.outputPath != nil })

        let history = try await env.waitForHistory(manager) { history in
            history.contains { $0.jobID == pending.id && $0.outcome == .completed }
        }
        #expect(history.first(where: { $0.jobID == pending.id })?.outcome == .completed)
    }
}

// MARK: - Harness

private struct FakeEnvironment {
    let root: URL
    let tools: URL
    let destination: URL
    let paths: PenguinPaths
    let settings: Settings

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("penguin-manager-\(UUID().uuidString)", isDirectory: true)
        destination = root.appendingPathComponent("Downloads", isDirectory: true)
        paths = PenguinPaths.temporary(root: root)
        tools = root.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        // Layout matches DependencyManager.bundledCandidates.
        let ytDlpDirectory = tools.appendingPathComponent("yt-dlp", isDirectory: true)
        let binDirectory = tools.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: ytDlpDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDirectory, withIntermediateDirectories: true)

        let script = Self.fakeToolScript
        for url in [
            ytDlpDirectory.appendingPathComponent("yt-dlp_macos"),
            binDirectory.appendingPathComponent("ffmpeg"),
            binDirectory.appendingPathComponent("ffprobe"),
            binDirectory.appendingPathComponent("deno")
        ] {
            try Data(script.utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        settings = Settings(destinationFolder: destination.path, cookieMode: .none)
    }

    func openManager(settings override: Settings? = nil) async -> DownloadManager {
        let manager = await DownloadManager.open(paths: paths, toolsDirectory: tools)
        await manager.setSettings(override ?? settings)
        return manager
    }

    func settings(allowingAutoDownload allowed: Bool) -> Settings {
        var changed = settings
        changed.allowURLSchemeAutoDownload = allowed
        return changed
    }

    func waitForJob(
        _ manager: DownloadManager,
        timeout: Duration = .seconds(15),
        _ predicate: (Job) -> Bool
    ) async throws -> Job {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let job = await manager.currentJobs().first(where: predicate) {
                return job
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        let jobs = await manager.currentJobs()
        let summary = jobs.map { "\($0.state.rawValue)/\($0.pendingConfirmation?.rawValue ?? "-")" }.joined(separator: ", ")
        throw FakeEnvironmentError.timeout("No job matched within \(timeout). Jobs: [\(summary)]")
    }

    /// History is appended just after a job turns terminal, so tests that read
    /// it immediately must wait for the write rather than race it.
    func waitForHistory(
        _ manager: DownloadManager,
        timeout: Duration = .seconds(5),
        _ predicate: ([HistoryEntry]) -> Bool
    ) async throws -> [HistoryEntry] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            let history = await manager.currentHistory()
            if predicate(history) { return history }
            try await Task.sleep(for: .milliseconds(25))
        }
        let history = await manager.currentHistory()
        throw FakeEnvironmentError.timeout("History did not match within \(timeout). Entries: \(history.count)")
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }

    enum FakeEnvironmentError: Error {
        case timeout(String)
    }

    /// A shell stand-in for yt-dlp. It reports a version, emits probe JSON for
    /// `--dump-single-json`, and otherwise writes a file and reports machine
    /// progress using the nonce from `--print after_move:`.
    private static let fakeToolScript = #"""
    #!/bin/sh
    tool=$(basename "$0")
    case "$tool" in
      ffmpeg|ffprobe|deno)
        echo "$tool version 1.0"
        exit 0
        ;;
    esac

    if [ "$1" = "--version" ]; then
      echo "2026.11.23"
      exit 0
    fi

    url=""
    for arg in "$@"; do url="$arg"; done

    case "$url" in
      *dump-single-json*)
        # never reached; the flag arrives as an argument, checked below
        ;;
    esac

    is_probe=0
    for arg in "$@"; do
      if [ "$arg" = "--dump-single-json" ]; then is_probe=1; fi
    done

    if [ "$is_probe" = "1" ]; then
      case "$url" in
        *playlist*)
          cat <<'JSON'
    {"_type":"playlist","id":"PL1","title":"Fake Collection","playlist_count":3,"entries":[
      {"id":"one","title":"One","webpage_url":"https://example.com/one","duration":61},
      {"id":"two","title":"Two","webpage_url":"https://example.com/two","duration":62},
      {"id":"three","title":"Three","webpage_url":"https://example.com/three","duration":63}
    ]}
    JSON
          exit 0
          ;;
      esac
      cat <<'JSON'
    {"_type":"video","id":"fake1","title":"Fake Video","uploader":"Penguin Tests","webpage_url":"https://example.com/watch?v=abc","duration":125,"extractor_key":"Generic","live_status":"not_live","formats":[
      {"format_id":"137","ext":"mp4","height":1080,"vcodec":"avc1.640028","acodec":"none","filesize":4000000},
      {"format_id":"136","ext":"mp4","height":720,"vcodec":"avc1.4d401f","acodec":"none","filesize":2000000},
      {"format_id":"140","ext":"m4a","vcodec":"none","acodec":"mp4a.40.2","filesize":300000}
    ]}
    JSON
      exit 0
    fi

    case "$url" in
      *resume*)
        nonce=""
        temp=""
        dest=""
        prev=""
        for arg in "$@"; do
          if [ "$prev" = "--print" ]; then
            case "$arg" in
              after_move:*)
                rest="${arg#after_move:}"
                nonce="${rest%%path *}"
                ;;
            esac
          fi
          case "$arg" in
            temp:*) temp="${arg#temp:}" ;;
            home:*) dest="${arg#home:}" ;;
          esac
          prev="$arg"
        done
        mkdir -p "$temp" "$dest"
        if [ ! -f "$temp/resume.marker" ]; then
          printf 'first-half' > "$temp/Fake resume.mp4.part"
          printf 'seen' > "$temp/resume.marker"
          echo "ERROR: [youtube] abc: Video unavailable" >&2
          exit 1
        fi
        printf '%s' '-second-half' >> "$temp/Fake resume.mp4.part"
        mv "$temp/Fake resume.mp4.part" "$dest/Fake resume.mp4"
        echo "${nonce}dl {\"status\":\"finished\",\"downloaded_bytes\":500,\"total_bytes\":500}"
        echo "${nonce}path $dest/Fake resume.mp4"
        exit 0
        ;;
    esac

    case "$url" in
      *fail*)
        for arg in "$@"; do
          case "$arg" in
            temp:*)
              temp="${arg#temp:}"
              mkdir -p "$temp"
              printf 'partial-media-bytes' > "$temp/Fake failed.part"
              ;;
          esac
        done
        echo "ERROR: [youtube] abc: Video unavailable" >&2
        exit 1
        ;;
    esac

    case "$url" in
      *slow*)
        sleep 20
        ;;
    esac

    nonce=""
    dest=""
    prev=""
    for arg in "$@"; do
      if [ "$prev" = "--print" ]; then
        case "$arg" in
          after_move:*)
            rest="${arg#after_move:}"
            nonce="${rest%%path *}"
            ;;
        esac
      fi
      if [ "$prev" = "--paths" ]; then
        case "$arg" in
          home:*) dest="${arg#home:}" ;;
        esac
      fi
      prev="$arg"
    done

    # A ranged download is cut by ffmpeg, which reports media time on stderr
    # with carriage returns. Like yt-dlp, hide that output when --print implies
    # quiet unless --no-quiet is also given.
    is_clip=0
    has_print=0
    has_no_quiet=0
    for arg in "$@"; do
      case "$arg" in
        --download-sections) is_clip=1 ;;
        --print) has_print=1 ;;
        --no-quiet) has_no_quiet=1 ;;
      esac
    done
    if [ "$is_clip" = "1" ] && { [ "$has_print" = "0" ] || [ "$has_no_quiet" = "1" ]; }; then
      i=0
      while [ "$i" -le 10 ]; do
        printf 'frame=%s fps=30 time=00:00:%02d.00 speed=1.0x elapsed=0:00:%02d.00\r' "$i" "$i" "$i"
        i=$((i + 1))
        sleep 0.1
      done
    fi

    mkdir -p "$dest"
    name=$(basename "$url")
    case "$name" in
      *\?*) name="${name%%\?*}" ;;
    esac
    out="$dest/Fake $name.mp4"
    printf 'fake-media-bytes' > "$out"
    total=500
    step=250
    while [ "$step" -le "$total" ]; do
      echo "${nonce}dl {\"status\":\"downloading\",\"downloaded_bytes\":$step,\"total_bytes\":$total,\"speed\":125000.0,\"eta\":2}"
      step=$((step + 250))
      sleep 0.05
    done
    echo "${nonce}pp {\"status\":\"finished\",\"postprocessor\":\"Merger\"}"
    echo "${nonce}path $out"
    exit 0
    """#
}
