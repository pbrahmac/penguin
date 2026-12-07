import Foundation
import Testing
@testable import PenguinCore

@Suite("Partial download storage")
struct PartialDownloadTests {
    private func makePaths() throws -> (PenguinPaths, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("penguin-partials-\(UUID().uuidString)", isDirectory: true)
        let paths = PenguinPaths.temporary(root: root)
        try paths.createDirectories()
        return (paths, root)
    }

    private func write(_ bytes: Int, to directory: URL, name: String = "media.part") throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(name)
        try Data(repeating: 7, count: bytes).write(to: file)
        return file
    }

    @Test func summaryCountsStoredPartialsAndCanExcludeTheActiveJob() throws {
        let (paths, root) = try makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PartialDownloadStore(paths: paths)

        _ = try write(100, to: paths.jobTempDirectory(name: "first"))
        _ = try write(250, to: paths.jobTempDirectory(name: "second"))

        let all = store.summary()
        #expect(all.count == 2)
        #expect(all.bytes == 350)

        let idle = store.summary(excluding: ["second"])
        #expect(idle.count == 1)
        #expect(idle.bytes == 100)
    }

    @Test func flushExpiredUsesTheNewestWriteInTheDirectory() throws {
        let (paths, root) = try makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileManager = FileManager.default
        let store = PartialDownloadStore(paths: paths, retention: 7 * 24 * 60 * 60)
        let now = Date()

        let oldDirectory = paths.jobTempDirectory(name: "old")
        let oldFile = try write(10, to: oldDirectory)
        let stale = now.addingTimeInterval(-8 * 24 * 60 * 60)
        try fileManager.setAttributes([.modificationDate: stale], ofItemAtPath: oldFile.path)
        try fileManager.setAttributes([.modificationDate: stale], ofItemAtPath: oldDirectory.path)

        let freshDirectory = paths.jobTempDirectory(name: "fresh")
        _ = try write(10, to: freshDirectory)

        let removed = store.flushExpired(now: now)
        #expect(removed == 1)
        #expect(!fileManager.fileExists(atPath: oldDirectory.path))
        #expect(fileManager.fileExists(atPath: freshDirectory.path))
    }

    @Test func keepsProtectedDirectoriesAndRemovesUnknownOnes() throws {
        let (paths, root) = try makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileManager = FileManager.default
        let store = PartialDownloadStore(paths: paths)

        let keep = paths.jobTempDirectory(name: "keep")
        let orphan = paths.jobTempDirectory(name: "orphan")
        _ = try write(10, to: keep)
        _ = try write(10, to: orphan)

        #expect(store.removeUnknown(keeping: ["keep"]) == 1)
        #expect(fileManager.fileExists(atPath: keep.path))
        #expect(!fileManager.fileExists(atPath: orphan.path))

        #expect(store.flushAll(except: ["keep"]) == 0)
        #expect(fileManager.fileExists(atPath: keep.path))
    }
}
