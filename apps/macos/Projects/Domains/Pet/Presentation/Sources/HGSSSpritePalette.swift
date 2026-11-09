import AppKit

/// PaletteData_BlendColor: RGB555 signed-channel interpolation, unchanged alpha.
@MainActor enum HGSSSpritePalette {
    private final class Entry: NSObject {
        let source: NSImage
        let tinted: NSImage
        init(source: NSImage, tinted: NSImage) { self.source = source; self.tinted = tinted }
    }
    private static let cache: NSCache<NSString, Entry> = {
        let result = NSCache<NSString, Entry>(); result.countLimit = 128; result.totalCostLimit = 8 * 1024 * 1024; return result
    }()
    static func blend(_ color: Int, with target: Int, coefficient: Int) -> Int {
        let amount = max(0, min(16, coefficient))
        return [0, 5, 10].reduce(0) { result, shift in
            let base = (color >> shift) & 31, end = (target >> shift) & 31
            return result | ((base + (((end - base) * amount) >> 4)) << shift)
        }
    }
    static func grayscale(_ image: NSImage) -> NSImage {
        let key = "grayscale:\(ObjectIdentifier(image))" as NSString
        if let cached = cache.object(forKey: key) { return cached.tinted }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let source = NSBitmapImageRep(cgImage: cg)
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        for y in 0..<cg.height { for x in 0..<cg.width {
            guard let color = source.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            let raw = Int((color.redComponent * 31).rounded()) | (Int((color.greenComponent * 31).rounded()) << 5) | (Int((color.blueComponent * 31).rounded()) << 10)
            let gray = CGFloat(HGSSMovePaletteTracks.grayscaleRGB555(raw) & 31) / 31
            output.setColor(NSColor(deviceRed: gray, green: gray, blue: gray, alpha: color.alphaComponent), atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output)
        cache.setObject(Entry(source: image, tinted: result), forKey: key, cost: cg.width * cg.height * 4)
        return result
    }

    static func image(_ image: NSImage, tint: Int, amount: Double) -> NSImage {
        let coefficient = max(0, min(16, Int((amount * 16).rounded())))
        guard coefficient > 0 else { return image }
        let key = "\(ObjectIdentifier(image)):\(tint):\(coefficient)" as NSString
        if let cached = cache.object(forKey: key) { return cached.tinted }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let source = NSBitmapImageRep(cgImage: cg)
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        for y in 0..<cg.height { for x in 0..<cg.width {
            guard let c = source.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            let raw = Int((c.redComponent * 31).rounded()) | (Int((c.greenComponent * 31).rounded()) << 5) | (Int((c.blueComponent * 31).rounded()) << 10)
            let value = blend(raw, with: tint, coefficient: coefficient)
            output.setColor(NSColor(deviceRed: CGFloat(value & 31) / 31, green: CGFloat((value >> 5) & 31) / 31,
                blue: CGFloat((value >> 10) & 31) / 31, alpha: c.alphaComponent), atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output)
        cache.setObject(Entry(source: image, tinted: result), forKey: key, cost: cg.width * cg.height * 4)
        return result
    }
}
