import Foundation

public struct DiskSpaceCheck: Sendable, Equatable {
    public var requiredBytes: Int64?
    public var availableBytes: Int64?
    public var destinationAvailableBytes: Int64?
    public var tempAvailableBytes: Int64?
    public var isLow: Bool
    public var isCritical: Bool
    public var sameVolume: Bool

    public init(
        requiredBytes: Int64?,
        availableBytes: Int64?,
        destinationAvailableBytes: Int64?,
        tempAvailableBytes: Int64?,
        isLow: Bool,
        isCritical: Bool,
        sameVolume: Bool
    ) {
        self.requiredBytes = requiredBytes
        self.availableBytes = availableBytes
        self.destinationAvailableBytes = destinationAvailableBytes
        self.tempAvailableBytes = tempAvailableBytes
        self.isLow = isLow
        self.isCritical = isCritical
        self.sameVolume = sameVolume
    }

    public var message: String? {
        guard isLow else { return nil }
        if let requiredBytes, let availableBytes = availableBytes {
            let required = ByteFormat.bytes(requiredBytes) ?? "\(requiredBytes) bytes"
            let available = ByteFormat.bytes(availableBytes) ?? "\(availableBytes) bytes"
            return "This download may need about \(required) (including room for merging), but only \(available) is available."
        }
        return "Free disk space is low. The download may not fit."
    }
}

public enum DiskSpaceChecker {
    /// Reserves roughly 2× the estimated download for merging and post-processing.
    public static func check(
        estimatedBytes: Int64?,
        destination: URL,
        temp: URL,
        fileManager: FileManager = .default
    ) -> DiskSpaceCheck {
        let destinationAvailable = availableCapacity(at: destination, fileManager: fileManager)
        let tempAvailable = availableCapacity(at: temp, fileManager: fileManager)
        let available = [destinationAvailable, tempAvailable].compactMap { $0 }.min()
        let required = estimatedBytes.map { $0.multipliedReportingOverflow(by: 2).partialValue }
        let sameVolume = volumeIdentifier(destination, fileManager: fileManager) == volumeIdentifier(temp, fileManager: fileManager)

        var isLow = false
        var isCritical = false
        if let required, let available {
            isLow = required > available
            isCritical = available < required * 2
        } else if let available {
            isLow = available < 500 * 1_024 * 1_024
            isCritical = available < 100 * 1_024 * 1_024
        }
        return DiskSpaceCheck(
            requiredBytes: required,
            availableBytes: available,
            destinationAvailableBytes: destinationAvailable,
            tempAvailableBytes: tempAvailable,
            isLow: isLow,
            isCritical: isCritical,
            sameVolume: sameVolume
        )
    }

    public static func availableCapacity(at url: URL, fileManager: FileManager = .default) -> Int64? {
        var target = url
        while !fileManager.fileExists(atPath: target.path), target.pathComponents.count > 1 {
            target.deleteLastPathComponent()
        }
        guard let values = try? target.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) else {
            return nil
        }
        return values.volumeAvailableCapacityForImportantUsage
    }

    private static func volumeIdentifier(_ url: URL, fileManager: FileManager) -> AnyHashable? {
        let values = try? url.resourceValues(forKeys: [.volumeURLKey])
        return values?.volume?.standardizedFileURL.path.hashValue
    }
}
