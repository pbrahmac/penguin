import Foundation
import Testing
@testable import PenguinCore

@Suite("History file availability")
struct HistoryAvailabilityTests {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("penguin-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func writeFile(in directory: URL, name: String = "media.mp4") throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try Data("media".utf8).write(to: url)
        return url
    }

    @Test func missingFileRequiresAReachableFolder() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try writeFile(in: root)
        let entry = HistoryEntry(
            jobID: UUID(),
            title: "Media",
            host: "example.com",
            outputPath: file.path,
            mode: .video,
            outcome: .completed
        )

        #expect(entry.outputFileIsMissing == false)
        #expect(entry.fileExists)

        try FileManager.default.removeItem(at: file)
        #expect(entry.outputFileIsMissing)

        let emptyParent = root.appendingPathComponent("Mounted", isDirectory: true)
        let missingParent = root.appendingPathComponent("Ejected", isDirectory: true)
        #expect(OutputFileAvailability.isMissing(emptyParent.appendingPathComponent("a.mp4").path) == false)
        #expect(OutputFileAvailability.isMissing(missingParent.appendingPathComponent("a.mp4").path) == false)
    }

    @Test func storePrunesDeletedFilesAndKeepsUnavailableVolumes() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PenguinPaths.temporary(root: root)
        try paths.createDirectories()
        let store = await Store.open(paths: paths)

        let kept = try writeFile(in: root.appendingPathComponent("Downloads", isDirectory: true), name: "kept.mp4")
        let deleted = try writeFile(in: root.appendingPathComponent("Downloads", isDirectory: true), name: "deleted.mp4")
        let onMissingVolume = root
            .appendingPathComponent("Unmounted", isDirectory: true)
            .appendingPathComponent("elsewhere.mp4")

        for path in [kept.path, deleted.path, onMissingVolume.path] {
            try await store.appendHistory(HistoryEntry(
                jobID: UUID(),
                title: URL(fileURLWithPath: path).lastPathComponent,
                host: "example.com",
                outputPath: path,
                mediaID: UUID().uuidString,
                mode: .video,
                outcome: .completed
            ))
        }
        try FileManager.default.removeItem(at: deleted)

        let removed = try await store.pruneMissingHistoryFiles()
        #expect(removed == 1)
        let remaining = await store.currentHistory()
        #expect(remaining.count == 2)
        #expect(remaining.contains { $0.outputPath == kept.path })
        #expect(remaining.contains { $0.outputPath == onMissingVolume.path })
        #expect(remaining.contains { $0.outputPath == deleted.path } == false)

        #expect(try await store.pruneMissingHistoryFiles() == 0)
    }
}
