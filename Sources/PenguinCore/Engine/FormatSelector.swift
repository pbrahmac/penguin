import Foundation

public struct FormatSelection: Sendable, Equatable {
    public var arguments: [String]
    public var requestedMaxHeight: Int?
    public var prefersQuickTime: Bool

    public init(arguments: [String], requestedMaxHeight: Int?, prefersQuickTime: Bool) {
        self.arguments = arguments
        self.requestedMaxHeight = requestedMaxHeight
        self.prefersQuickTime = prefersQuickTime
    }
}

/// Pure format-selector construction. Strict height caps apply to **every**
/// fallback branch: the final combined-format fallback is filtered too, so a
/// "1080p maximum" can never silently select a 2160p combined stream.
public enum FormatSelector {
    public static func selection(
        mode: MediaMode,
        preset: VideoPreset,
        maxHeight: Int?,
        audioFormat: AudioFormat
    ) -> FormatSelection {
        switch mode {
        case .audio:
            return audioSelection(audioFormat: audioFormat)
        case .video:
            return videoSelection(preset: preset, maxHeight: maxHeight)
        }
    }

    private static func videoSelection(preset: VideoPreset, maxHeight: Int?) -> FormatSelection {
        let cap = maxHeight.map { "[height<=\($0)]" } ?? ""
        let fallback = "bv*\(cap)+ba/b\(cap)"
        var arguments: [String] = []

        switch preset {
        case .best:
            arguments += ["-f", fallback]
            if let maxHeight {
                arguments += ["-S", "res:\(maxHeight)"]
            }
        case .compatible:
            // Try a muxed-compatible pair first, then a height-capped pair, then
            // a height-capped combined format. Every branch is filtered.
            let compatible = "bv*\(cap)[vcodec^=avc1]+ba[acodec^=mp4a]"
            arguments += ["-f", "\(compatible)/\(fallback)"]
            if let maxHeight {
                arguments += ["-S", "res:\(maxHeight),vcodec:h264,acodec:m4a"]
            } else {
                arguments += ["-S", "vcodec:h264,acodec:m4a"]
            }
            arguments += ["--merge-output-format", "mp4"]
        }
        return FormatSelection(arguments: arguments, requestedMaxHeight: maxHeight, prefersQuickTime: preset == .compatible)
    }

    private static func audioSelection(audioFormat: AudioFormat) -> FormatSelection {
        var arguments: [String] = ["-f", "ba/b", "-x"]
        arguments += ["--audio-format", audioFormat.ytDlpValue]
        // Embedding metadata/cover art is a default for audio, but a failure is
        // treated as a warning by the manager, never as a job failure.
        arguments += ["--embed-metadata", "--embed-thumbnail"]
        return FormatSelection(arguments: arguments, requestedMaxHeight: nil, prefersQuickTime: true)
    }
}
