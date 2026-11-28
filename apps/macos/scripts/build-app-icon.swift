import AppKit
import Foundation

// Package the existing item sprite as a macOS icon, preserving its pixels, on a light rounded plate.
// `--debug` adds a "Debug" sash for the Debug build's AppIcon-Debug.icns.
let debug = CommandLine.arguments.count == 4 && CommandLine.arguments[3] == "--debug"
guard CommandLine.arguments.count == 3 || debug,
      let source = NSImage(contentsOfFile: CommandLine.arguments[1]),
      let image = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Usage: swift build-app-icon.swift <sprite.png> <AppIcon.icns> [--debug]")
}
let bitmap = NSBitmapImageRep(cgImage: image)
var left = image.width, top = image.height, right = 0, bottom = 0
for y in 0..<image.height {
    for x in 0..<image.width where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
        left = min(left, x); right = max(right, x + 1)
        top = min(top, y); bottom = max(bottom, y + 1)
    }
}
guard let cropped = image.cropping(to: CGRect(x: left, y: top, width: right - left, height: bottom - top)) else {
    fatalError("Empty icon sprite")
}
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("pokeailday-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ size in [(size, 1), (size, 2)] }) {
    let size = points * scale
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Draw the plate ourselves: macOS 26+ puts a bare sprite on a grey plate, macOS 15 and older show it bare.
    // Apple's macOS grid: an 824/1024 body with a 185/1024 corner radius.
    let inset = Double(size) * 100 / 1024, radius = Double(size) * 185 / 1024
    let plate = CGPath(roundedRect: CGRect(x: inset, y: inset, width: Double(size) - inset * 2, height: Double(size) - inset * 2),
                       cornerWidth: radius, cornerHeight: radius, transform: nil)
    context.addPath(plate); context.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        CGColor(red: 1, green: 1, blue: 1, alpha: 1), CGColor(red: 0.84, green: 0.85, blue: 0.87, alpha: 1)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: Double(size) - inset), end: CGPoint(x: 0, y: inset), options: [])
    context.resetClip()
    context.interpolationQuality = .none
    let ratio = Double(size) * 0.56 / Double(max(cropped.width, cropped.height))
    let width = floor(Double(cropped.width) * ratio), height = floor(Double(cropped.height) * ratio)
    context.draw(cropped, in: CGRect(x: floor((Double(size) - width) / 2), y: floor((Double(size) - height) / 2), width: width, height: height))
    if debug {
        // "Debug" sash across the plate's bottom-right corner, clipped to the plate.
        let unit = Double(size) / 1024
        context.saveGState()
        context.addPath(plate); context.clip()
        context.translateBy(x: (924 - 170) * unit, y: (100 + 170) * unit)
        context.rotate(by: .pi / 4)
        context.setFillColor(CGColor(red: 0.85, green: 0.16, blue: 0.16, alpha: 1))
        context.fill(CGRect(x: -400 * unit, y: -70 * unit, width: 800 * unit, height: 140 * unit))
        let text = NSAttributedString(string: "Debug", attributes: [
            .font: NSFont.systemFont(ofSize: 96 * unit, weight: .heavy), .foregroundColor: NSColor.white])
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let bounds = text.size()
        text.draw(at: NSPoint(x: -bounds.width / 2, y: -bounds.height / 2))
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }
    let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    let suffix = scale == 2 ? "@2x" : ""
    try png.write(to: iconset.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
}
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else { fatalError("iconutil failed") }
