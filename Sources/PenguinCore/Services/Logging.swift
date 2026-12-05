import Foundation
import os

/// Central logging. URLs are redacted to scheme+host and secrets never enter a
/// log message.
public enum PenguinLog {
    public static let subsystem = "dev.penguin.Penguin"

    public static let app = Logger(subsystem: subsystem, category: "app")
    public static let probe = Logger(subsystem: subsystem, category: "probe")
    public static let download = Logger(subsystem: subsystem, category: "download")
    public static let cookies = Logger(subsystem: subsystem, category: "cookies")
    public static let updates = Logger(subsystem: subsystem, category: "updates")
    public static let persistence = Logger(subsystem: subsystem, category: "persistence")

    public static func logURL(_ raw: String) -> String {
        Sanitize.redactedURL(raw)
    }
}

/// Bounded, rotating diagnostics. Only sanitized lines are appended; cookie
/// values and authentication headers are never recorded.
public struct DiagnosticsRecorder: Sendable {
    public static let maxBytes = 512 * 1_024
    public static let maxFiles = 3

    private let paths: PenguinPaths

    public init(paths: PenguinPaths) {
        self.paths = paths
    }

    public func record(_ message: String) {
        let sanitized = Sanitize.redactLogLine(message)
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(sanitized)\n"
        let url = paths.logsDirectory.appendingPathComponent("penguin.log")
        try? FileManager.default.createDirectory(at: paths.logsDirectory, withIntermediateDirectories: true)
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? Int64, size > Int64(Self.maxBytes) {
            rotate(url)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: url, options: [])
        }
    }

    private func rotate(_ url: URL) {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: url.appendingPathExtension("\(Self.maxFiles)"))
        for index in stride(from: Self.maxFiles - 1, through: 1, by: -1) {
            let source = index == 1 ? url : url.appendingPathExtension("\(index)")
            let destination = url.appendingPathExtension("\(index + 1)")
            if fileManager.fileExists(atPath: source.path) {
                try? fileManager.moveItem(at: source, to: destination)
            }
        }
    }

    public func exportBundle(tools: DependencyStatus, settings: Settings) -> String {
        var lines: [String] = []
        lines.append("Penguin diagnostics")
        lines.append("Date: \(Date())")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Destination: \(settings.destinationFolder)")
        lines.append("Cookie mode: \(settings.cookieMode.rawValue)")
        lines.append("")
        for kind in ToolKind.allCases {
            let status = tools.status(kind)
            lines.append("\(kind.title): \(status.version ?? "unknown") [\(status.source.title)] \(status.url?.path ?? "missing")")
        }
        lines.append("")
        if let log = try? String(contentsOf: paths.logsDirectory.appendingPathComponent("penguin.log"), encoding: .utf8) {
            lines.append(log)
        }
        return lines.joined(separator: "\n")
    }
}
