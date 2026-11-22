import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

let fonts = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let output = URL(fileURLWithPath: CommandLine.arguments[2])
for name in ["Galmuri11", "Galmuri11-Bold"] {
    CTFontManagerRegisterFontsForURL(fonts.appendingPathComponent("\(name).ttf") as CFURL, .process, nil)
}

func color(_ rgb: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

let size = NSSize(width: 640, height: 392)
let image = NSImage(size: size, flipped: true) { bounds in
    func fill(_ rect: CGRect, _ rgb: UInt32) {
        color(rgb).setFill()
        NSBezierPath(rect: rect).fill()
    }

    func text(_ value: String, top: CGFloat, size: CGFloat, bold: Bool = false, ink: UInt32 = 0x293c36) {
        let font = NSFont(name: bold ? "Galmuri11-Bold" : "Galmuri11", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        let line = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color(ink)])
        line.draw(at: CGPoint(x: floor((bounds.width - line.size().width) / 2), y: top))
    }

    fill(bounds, 0xf4f1dd)
    // A quiet field edge beneath the Finder item labels.
    fill(CGRect(x: 0, y: 357, width: 640, height: 35), 0xc8dea5)
    fill(CGRect(x: 0, y: 357, width: 640, height: 2), 0x99b785)
    fill(CGRect(x: 0, y: 382, width: 640, height: 10), 0xb8d39a)
    for (x, y) in [(32, 370), (84, 364), (152, 378), (449, 377), (514, 366), (586, 374)] {
        fill(CGRect(x: x, y: y, width: 12, height: 3), 0x89ad78)
        fill(CGRect(x: x + 4, y: y - 4, width: 4, height: 4), 0x89ad78)
    }

    text("PokeAIlday", top: 34, size: 38, bold: true)
    text("앱을 응용 프로그램 폴더로 끌어 놓으세요", top: 92, size: 19, bold: true)
    text("Drag the app into Applications", top: 122, size: 15, ink: 0x376c53)

    // Icon centers are x=154 and x=486 at y=222 in dmg-layout.py.
    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: 258, y: 213))
    for point in [(341, 213), (341, 195), (352, 195), (352, 205), (365, 205), (365, 215),
                  (378, 215), (378, 229), (365, 229), (365, 239), (352, 239), (352, 249),
                  (341, 249), (341, 231), (258, 231)] {
        arrow.line(to: CGPoint(x: point.0, y: point.1))
    }
    arrow.close()
    color(0x376c53).setFill()
    arrow.fill()

    text("복사한 앱을 열어 시작하세요", top: 304, size: 15, ink: 0x376c53)
    text("Open the copied app to get started", top: 327, size: 13, ink: 0x376c53)
    return true
}
let representations = try [1, 2].map { scale -> NSBitmapImageRep in
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
        pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    image.draw(in: NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    bitmap.size = size
    return bitmap
}
guard let tiff = CGImageDestinationCreateWithURL(output as CFURL, UTType.tiff.identifier as CFString,
                                                 representations.count, nil) else {
    throw CocoaError(.fileWriteUnknown)
}
for (index, representation) in representations.enumerated() {
    guard let frame = representation.cgImage else { throw CocoaError(.fileWriteUnknown) }
    let dpi = 72 * (index + 1)
    CGImageDestinationAddImage(tiff, frame, [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5],
    ] as CFDictionary)
}
guard CGImageDestinationFinalize(tiff) else { throw CocoaError(.fileWriteUnknown) }
