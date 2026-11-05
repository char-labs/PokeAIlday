import AppKit
import Foundation

// Package the existing item sprite as a macOS icon, preserving its pixels and transparency.
guard CommandLine.arguments.count == 3,
      let source = NSImage(contentsOfFile: CommandLine.arguments[1]),
      let image = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Usage: swift build-app-icon.swift <sprite.png> <AppIcon.icns>")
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
    context.interpolationQuality = .none
    let ratio = Double(size) * 0.8 / Double(max(cropped.width, cropped.height))
    let width = floor(Double(cropped.width) * ratio), height = floor(Double(cropped.height) * ratio)
    context.draw(cropped, in: CGRect(x: floor((Double(size) - width) / 2), y: floor((Double(size) - height) / 2), width: width, height: height))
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
