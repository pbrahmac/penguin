#!/usr/bin/env swift
// Generates Penguin.icns from a drawn app icon. Run from the repository root:
//   swift scripts/make-icon.swift
// Produces Sources/Penguin/Resources/AppIcon.icns and removes its temp iconset.
//
// The mark is the same SF Symbol the menu bar uses ("bird"), white on the app's
// deep teal gradient, so the Dock icon and the menu bar read as one product.

import AppKit
import Foundation

let accent = NSColor(srgbRed: 0.08, green: 0.45, blue: 0.52, alpha: 1)
let deep = NSColor(srgbRed: 0.04, green: 0.22, blue: 0.31, alpha: 1)

/// Draw an SF Symbol filled with white, preserving its alpha.
func whiteSymbol(named name: String, pointSize: CGFloat) -> NSImage? {
    let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(configuration) else { return nil }

    let tinted = NSImage(size: base.size)
    tinted.lockFocus()
    defer { tinted.unlockFocus() }
    base.draw(in: NSRect(origin: .zero, size: base.size))
    NSColor.white.set()
    NSRect(origin: .zero, size: base.size).fill(using: .sourceAtop)
    return tinted
}

func drawIcon(size: Int) -> NSBitmapImageRep? {
    let dimension = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    rep.size = NSSize(width: dimension, height: dimension)

    // Render into an explicit bitmap so lockFocus's Retina backing scale does
    // not silently double the pixel dimensions of the smaller iconset slots.
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    defer { NSGraphicsContext.restoreGraphicsState() }

    // Rounded square with a quiet vertical gradient.
    let inset = dimension * 0.055
    let rect = NSRect(x: inset, y: inset, width: dimension - inset * 2, height: dimension - inset * 2)
    let radius = dimension * 0.22
    let background = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGradient(starting: accent, ending: deep)?.draw(in: background, angle: -75)

    // A soft highlight at the top so the icon reads as a physical tile.
    let highlightRect = NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2)
    let highlight = NSBezierPath(roundedRect: highlightRect, xRadius: radius, yRadius: radius)
    NSGradient(starting: NSColor.white.withAlphaComponent(0.16), ending: .clear)?.draw(in: highlight, angle: -90)

    guard let bird = whiteSymbol(named: "bird.fill", pointSize: dimension * 0.62) else {
        return rep
    }

    // Fit the symbol inside a calm optical square, centred with a hair of
    // extra space below so the mark sits on the icon's baseline.
    let maximumWidth = dimension * 0.58
    let maximumHeight = dimension * 0.50
    let scale = min(maximumWidth / bird.size.width, maximumHeight / bird.size.height)
    let width = bird.size.width * scale
    let height = bird.size.height * scale
    let birdRect = NSRect(
        x: (dimension - width) / 2,
        y: (dimension - height) / 2 - dimension * 0.006,
        width: width,
        height: height
    )

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    shadow.shadowBlurRadius = dimension * 0.035
    shadow.shadowOffset = NSSize(width: 0, height: -dimension * 0.012)
    shadow.set()
    bird.draw(in: birdRect)

    return rep
}

func pngData(_ rep: NSBitmapImageRep, points: Int) -> Data? {
    // iconutil expects each iconset slot to describe its point size, so a
    // 32-pixel @2x image must report 16 points (144 dpi).
    rep.size = NSSize(width: points, height: points)
    return rep.representation(using: .png, properties: [:])
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(name: String, points: Int, scale: Int)] = [
    ("icon_16x16", 16, 1), ("icon_16x16@2x", 16, 2),
    ("icon_32x32", 32, 1), ("icon_32x32@2x", 32, 2),
    ("icon_128x128", 128, 1), ("icon_128x128@2x", 128, 2),
    ("icon_256x256", 256, 1), ("icon_256x256@2x", 256, 2),
    ("icon_512x512", 512, 1), ("icon_512x512@2x", 512, 2)
]

for variant in variants {
    let pixels = variant.points * variant.scale
    guard let rep = drawIcon(size: pixels),
          let data = pngData(rep, points: variant.points) else {
        FileHandle.standardError.write(Data("Could not encode \(variant.name)\n".utf8))
        exit(1)
    }
    try data.write(to: iconset.appendingPathComponent("\(variant.name).png"))
}

let outputDirectory = root.appendingPathComponent("Sources/Penguin/Resources", isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
let output = outputDirectory.appendingPathComponent("AppIcon.icns")

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write(Data("iconutil failed\n".utf8))
    exit(1)
}

try? FileManager.default.removeItem(at: iconset)
print("Wrote \(output.path)")
