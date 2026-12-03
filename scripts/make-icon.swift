#!/usr/bin/env swift
// Generates Penguin.icns from a drawn app icon. Run from the repository root:
//   swift scripts/make-icon.swift
// Produces Sources/Penguin/Resources/AppIcon.icns and removes its temp iconset.

import AppKit
import Foundation

let accent = NSColor(srgbRed: 0.08, green: 0.45, blue: 0.52, alpha: 1)
let deep = NSColor(srgbRed: 0.04, green: 0.22, blue: 0.31, alpha: 1)
let warm = NSColor(srgbRed: 0.96, green: 0.62, blue: 0.24, alpha: 1)

func drawIcon(size: Int) -> NSImage {
    let dimension = CGFloat(size)
    let image = NSImage(size: NSSize(width: dimension, height: dimension))
    image.lockFocus()
    defer { image.unlockFocus() }

    NSGraphicsContext.current?.imageInterpolation = .high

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

    let navy = NSColor(srgbRed: 0.035, green: 0.10, blue: 0.17, alpha: 1)
    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(
            x: dimension * x, y: dimension * y,
            width: dimension * w, height: dimension * h
        ))
    }

    // Feet.
    warm.setFill()
    oval(0.34, 0.14, 0.12, 0.055).fill()
    oval(0.54, 0.14, 0.12, 0.055).fill()

    // Body.
    NSColor.white.setFill()
    oval(0.27, 0.18, 0.46, 0.52).fill()

    // Head cap.
    navy.setFill()
    oval(0.335, 0.53, 0.33, 0.31).fill()

    // White face patch.
    NSColor.white.setFill()
    oval(0.375, 0.585, 0.25, 0.18).fill()

    // Eyes.
    navy.setFill()
    oval(0.415, 0.675, 0.035, 0.045).fill()
    oval(0.55, 0.675, 0.035, 0.045).fill()

    // Beak.
    warm.setFill()
    let beak = NSBezierPath()
    beak.move(to: NSPoint(x: dimension * 0.50, y: dimension * 0.645))
    beak.line(to: NSPoint(x: dimension * 0.585, y: dimension * 0.625))
    beak.line(to: NSPoint(x: dimension * 0.50, y: dimension * 0.605))
    beak.close()
    beak.fill()

    // Belly highlight.
    NSColor.white.setFill()
    oval(0.345, 0.235, 0.31, 0.26).fill()

    return image
}

func pngData(_ image: NSImage, size: Int) -> Data? {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff) else { return nil }
    rep.size = NSSize(width: size, height: size)
    return rep.representation(using: .png, properties: [:])
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024)
]

for variant in variants {
    let image = drawIcon(size: variant.pixels)
    guard let data = pngData(image, size: variant.pixels) else {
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
