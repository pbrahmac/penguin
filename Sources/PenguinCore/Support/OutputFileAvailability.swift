import Foundation

/// Answers whether a previously downloaded file still exists.
///
/// A missing file only counts as deleted when its parent folder is still
/// reachable. If the folder itself is missing (an ejected drive or an
/// unmounted network share), the answer is `false` so a temporarily unavailable
/// volume does not erase history or make Penguin re-download everything.
public enum OutputFileAvailability {
    public static func isMissing(_ path: String?, fileManager: FileManager = .default) -> Bool {
        guard let path, !path.isEmpty else { return false }
        let url = URL(fileURLWithPath: path)
        if fileManager.fileExists(atPath: url.path) { return false }

        var isDirectory: ObjCBool = false
        let parent = url.deletingLastPathComponent()
        guard fileManager.fileExists(atPath: parent.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }
        return true
    }
}
