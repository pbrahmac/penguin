import AppKit

/// Draws the menu-bar item's image. Idle states keep their SF Symbol; an active
/// download becomes a small progress ring with the percentage beside it, which
/// a plain `Image(systemName:)` cannot express.
enum MenuBarStatusIcon {
    static func image(symbol: String, progress: Double?) -> NSImage {
        if let progress {
            return progressImage(progress)
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
    }

    private static func progressImage(_ fraction: Double) -> NSImage {
        let size = NSSize(width: 33, height: 18)
        let clamped = min(max(fraction, 0), 1)
        let image = NSImage(size: size, flipped: false) { _ in
            let ring = NSRect(x: 1, y: 3, width: 12, height: 12)
            let center = NSPoint(x: ring.midX, y: ring.midY)

            let track = NSBezierPath(ovalIn: ring)
            NSColor.black.withAlphaComponent(0.30).setStroke()
            track.lineWidth = 2
            track.stroke()

            if clamped > 0 {
                let arc = NSBezierPath()
                arc.appendArc(
                    withCenter: center,
                    radius: 5,
                    startAngle: 90,
                    endAngle: 90 - 360 * clamped,
                    clockwise: true
                )
                NSColor.black.setStroke()
                arc.lineWidth = 2
                arc.stroke()
            }

            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium),
                .foregroundColor: NSColor.black,
            ]
            let text = NSAttributedString(
                string: "\(Int((clamped * 100).rounded()))%",
                attributes: attributes
            )
            let textSize = text.size()
            text.draw(at: NSPoint(x: 16, y: (size.height - textSize.height) / 2))
            return true
        }
        // A template image follows the menu bar's light/dark appearance.
        image.isTemplate = true
        return image
    }
}
