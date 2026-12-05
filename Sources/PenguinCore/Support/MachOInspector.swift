import Foundation

/// Minimal Mach-O architecture inspection. Penguin rejects an x86_64-only
/// helper instead of silently running it under Rosetta.
public enum MachOInspector {
    public static let cpuTypeARM64: UInt32 = 0x0100_000C
    public static let cpuTypeX8664: UInt32 = 0x0100_0007

    public struct Info: Sendable, Equatable {
        public var architectures: Set<String>
        public var isMachO: Bool
    }

    public static func inspect(_ url: URL) -> Info {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return Info(architectures: [], isMachO: false)
        }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 8), header.count >= 8 else {
            return Info(architectures: [], isMachO: false)
        }
        let bytes = [UInt8](header)
        let beMagic = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
        let leMagic = UInt32(bytes[3]) << 24 | UInt32(bytes[2]) << 16 | UInt32(bytes[1]) << 8 | UInt32(bytes[0])

        // Thin Mach-O, little endian (the normal case on arm64 macOS).
        if leMagic == 0xFEED_FACF || leMagic == 0xFEED_FACE {
            let cpu = littleEndianUInt32(bytes, 4)
            return Info(architectures: architectureSet(for: cpu), isMachO: true)
        }
        // Thin Mach-O, big endian.
        if beMagic == 0xFEED_FACF || beMagic == 0xFEED_FACE {
            let cpu = bigEndianUInt32(bytes, 4)
            return Info(architectures: architectureSet(for: cpu), isMachO: true)
        }
        // Fat binary (big endian header).
        if beMagic == 0xCAFE_BABE || beMagic == 0xCAFE_BABF {
            let is64 = beMagic == 0xCAFE_BABF
            guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else {
                return Info(architectures: [], isMachO: true)
            }
            let count = Int(bigEndianUInt32(Array(data.prefix(8)), 4))
            var architectures: Set<String> = []
            let entrySize = is64 ? 32 : 20
            for index in 0..<count {
                let offset = 8 + index * entrySize
                guard offset + 4 <= data.count else { break }
                let slice = Array(data[offset..<min(offset + 4, data.count)])
                let cpu = bigEndianUInt32(slice, 0)
                if let name = name(of: cpu) { architectures.insert(name) }
            }
            return Info(architectures: architectures, isMachO: true)
        }
        return Info(architectures: [], isMachO: false)
    }

    public static func isARM64(_ url: URL) -> Bool {
        inspect(url).architectures.contains("arm64")
    }

    private static func name(of cpu: UInt32) -> String? {
        switch cpu {
        case cpuTypeARM64: return "arm64"
        case cpuTypeX8664: return "x86_64"
        default: return nil
        }
    }

    private static func architectureSet(for cpu: UInt32) -> Set<String> {
        name(of: cpu).map { [$0] } ?? []
    }

    private static func bigEndianUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
    }

    private static func littleEndianUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset + 3]) << 24 | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset])
    }
}
