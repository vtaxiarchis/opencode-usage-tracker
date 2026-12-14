#!/usr/bin/env swift
// Renders the app icon from the OpenCode mark and packages it as an .icns,
// optionally also writing the full-bleed README logo.
//
//   swift scripts/make-icon.swift Resources/AppIcon.icns docs/logo.png
//
// The artwork mirrors opencode.ai's favicon: a #131010 tile with the white
// square frame and the gray inner block. The favicon fills its whole canvas,
// but a macOS icon needs the rounded tile inset inside the 1024pt grid. The
// README logo is full-bleed with a larger mark so it reads at title size.

import AppKit
import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Resources/AppIcon.icns")
let logoOutput = CommandLine.arguments.count > 2
    ? URL(fileURLWithPath: CommandLine.arguments[2])
    : nil

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16),
    ("icon_16x16@2x", 32),
    ("icon_32x32", 32),
    ("icon_32x32@2x", 64),
    ("icon_128x128", 128),
    ("icon_128x128@2x", 256),
    ("icon_256x256", 256),
    ("icon_256x256@2x", 512),
    ("icon_512x512", 512),
    ("icon_512x512@2x", 1024),
]

let iconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("OpenCodeUsage-\(UUID().uuidString).iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

let background = NSColor(srgbRed: 0x13 / 255, green: 0x10 / 255, blue: 0x10 / 255, alpha: 1)
let frame = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
let block = NSColor(srgbRed: 0x5A / 255, green: 0x58 / 255, blue: 0x58 / 255, alpha: 1)

/// Renders the mark into a square PNG. `tileInset`, `cornerRadius` and
/// `markHeight` are fractions of the canvas size.
func png(pixels: Int, tileInset: Double, cornerRadius: Double, markHeight: Double) -> Data {
    let size = CGFloat(pixels)
    let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    // Draw with a top-left origin, like the SVG artwork.
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: 1, y: -1)
    context.setAllowsAntialiasing(true)

    let inset = CGFloat(tileInset) * size
    let tile = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let path = CGPath(
        roundedRect: tile,
        cornerWidth: CGFloat(cornerRadius) * size,
        cornerHeight: CGFloat(cornerRadius) * size,
        transform: nil
    )
    context.addPath(path)
    context.setFillColor(background.cgColor)
    context.fillPath()

    // Mark: the favicon's 256×320 artwork, centered.
    let markScale = CGFloat(markHeight) * size / 320
    let width = 256 * markScale
    let height = 320 * markScale
    let left = size / 2 - width / 2
    let top = size / 2 - height / 2

    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
        CGRect(
            x: left + (x - 128) * markScale,
            y: top + (y - 96) * markScale,
            width: w * markScale,
            height: h * markScale
        )
    }

    context.setFillColor(block.cgColor)
    context.addRect(rect(192, 224, 128, 128))
    context.fillPath()

    context.addRect(rect(128, 96, 256, 320))
    context.addRect(rect(192, 160, 128, 192))
    context.setFillColor(frame.cgColor)
    context.fillPath(using: .evenOdd)

    let image = context.makeImage()!
    let bitmap = NSBitmapImageRep(cgImage: image)
    return bitmap.representation(using: .png, properties: [:])!
}

func appIcon(pixels: Int) -> Data {
    png(
        pixels: pixels,
        tileInset: 100.0 / 1024.0,
        cornerRadius: 185.0 / 1024.0,
        markHeight: 448.0 / 1024.0
    )
}

/// Full-bleed rounded tile with a larger mark so the visible artwork is about
/// the same height as the 32pt README title text.
func readmeLogo(pixels: Int = 256) -> Data {
    png(
        pixels: pixels,
        tileInset: 0,
        cornerRadius: 185.0 / 824.0,
        markHeight: 0.72
    )
}

for variant in variants {
    try appIcon(pixels: variant.pixels)
        .write(to: iconset.appendingPathComponent("\(variant.name).png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write(Data("iconutil failed\n".utf8))
    exit(iconutil.terminationStatus)
}

print("Wrote \(output.path)")

if let logoOutput {
    try readmeLogo().write(to: logoOutput)
    print("Wrote \(logoOutput.path)")
}
