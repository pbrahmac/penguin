#!/usr/bin/env swift
// Draws the disk-image background shown when Penguin.dmg is opened.
// Run from the repository root:
//   swift scripts/make-dmg-background.swift
// Writes Packaging/dmg-background.png (1x) and Packaging/dmg-background@2x.png.

import AppKit
import Foundation

let width: CGFloat = 600
let height: CGFloat = 400
let backgroundTop = NSColor(srgbRed: 0.984, green: 0.988, blue: 0.996, alpha: 1)
let backgroundBottom = NSColor(srgbRed: 0.925, green: 0.941, blue: 0.957, alpha: 1)
let titleColor = NSColor(srgbRed: 0.106, green: 0.157, blue: 0.192, alpha: 1)
let subtitleColor = NSColor(srgbRed: 0.376, green: 0.435, blue: 0.482, alpha: 1)
let arrowColor = NSColor(srgbRed: 0.08, green: 0.45, blue: 0.52, alpha: 0.62)

func drawBackground(scale: Int) -> NSBitmapImageRep? {
    let pixelWidth = Int(width) * scale
    let pixelHeight = Int(height) * scale
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let bitmap = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else { return nil }

    // Draw in points with a bottom-left origin, matching how Finder places
    // icons inside the disk-image window.
    bitmap.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let context = NSGraphicsContext(cgContext: bitmap, flipped: false)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    defer { NSGraphicsContext.restoreGraphicsState() }

    let canvas = NSRect(x: 0, y: 0, width: width, height: height)
    NSGradient(starting: backgroundTop, ending: backgroundBottom)?.draw(in: canvas, angle: -90)

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center

    let title = NSAttributedString(string: "Install Penguin", attributes: [
        .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
        .foregroundColor: titleColor,
        .paragraphStyle: paragraph
    ])
    title.draw(in: NSRect(x: 0, y: 316, width: width, height: 30))

    let subtitle = NSAttributedString(
        string: "Drag the app into your Applications folder",
        attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .regular),
            .foregroundColor: subtitleColor,
            .paragraphStyle: paragraph
        ]
    )
    subtitle.draw(in: NSRect(x: 0, y: 292, width: width, height: 20))

    // Arrow between the app and the Applications alias.
    let shaftStart = NSPoint(x: 262, y: 210)
    let shaftEnd = NSPoint(x: 338, y: 210)
    let shaft = NSBezierPath()
    shaft.move(to: shaftStart)
    shaft.line(to: shaftEnd)
    shaft.lineWidth = 3.5
    shaft.lineCapStyle = .round
    arrowColor.setStroke()
    shaft.stroke()

    let head = NSBezierPath()
    head.move(to: NSPoint(x: 326, y: 222))
    head.line(to: NSPoint(x: 342, y: 210))
    head.line(to: NSPoint(x: 326, y: 198))
    head.lineWidth = 3.5
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    head.stroke()

    guard let image = bitmap.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: width, height: height)
    return rep
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let outputDirectory = root.appendingPathComponent("Packaging", isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

for (scale, name) in [(1, "dmg-background.png"), (2, "dmg-background@2x.png")] {
    guard let rep = drawBackground(scale: scale),
          let data = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write(Data("Could not draw \(name)\n".utf8))
        exit(1)
    }
    let url = outputDirectory.appendingPathComponent(name)
    try data.write(to: url)
    print("Wrote \(url.path)")
}
