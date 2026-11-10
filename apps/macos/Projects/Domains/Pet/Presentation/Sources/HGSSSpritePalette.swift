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
    // NSBitmapImageRep.colorAt reinterprets tagged RGB channels through NSColor.
    // Read normalized sRGB samples directly before the native five-bit operation.
    private static func rgb555(_ source: NSBitmapImageRep, x: Int, y: Int) -> (Int, UInt) {
        var pixel = [UInt](repeating: 0, count: source.samplesPerPixel)
        source.getPixel(&pixel, atX: x, y: y)
        let first = source.hasAlpha && source.bitmapFormat.contains(.alphaFirst) ? 1 : 0
        let alpha = source.hasAlpha ? pixel[first == 1 ? 0 : 3] : 255
        let divisor = source.hasAlpha && !source.bitmapFormat.contains(.alphaNonpremultiplied) ? max(1, alpha) : 255
        let value = (0..<3).reduce(0) { result, channel in
            let component = min(31, Int((Double(pixel[first + channel]) * 31 / Double(divisor)).rounded()))
            return result | (component << (channel * 5))
        }
        return (value, alpha)
    }
    /// TintPalette_CustomTone with one tone for all channels.
    static func tone(_ image: NSImage, tone: Int) -> NSImage {
        let key = "tone:\(ObjectIdentifier(image)):\(tone)" as NSString
        if let cached = cache.object(forKey: key) { return cached.tinted }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        guard let source = NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default) else { return image }
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bitmapFormat: .alphaNonpremultiplied, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        for y in 0..<cg.height { for x in 0..<cg.width {
            let (raw, alpha) = rgb555(source, x: x, y: y)
            let gray = (76 * (raw & 31) + 151 * ((raw >> 5) & 31) + 29 * ((raw >> 10) & 31)) >> 8
            let value = UInt((Double(min(31, (gray * tone) >> 8)) * 255 / 31).rounded())
            var pixel = [value, value, value, alpha]
            output.setPixel(&pixel, atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output.retagging(with: .sRGB) ?? output)
        cache.setObject(Entry(source: image, tinted: result), forKey: key, cost: cg.width * cg.height * 4)
        return result
    }
    static func grayscale(_ image: NSImage) -> NSImage {
        let key = "grayscale:\(ObjectIdentifier(image))" as NSString
        if let cached = cache.object(forKey: key) { return cached.tinted }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        guard let source = NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default) else { return image }
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bitmapFormat: .alphaNonpremultiplied, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        for y in 0..<cg.height { for x in 0..<cg.width {
            let (raw, alpha) = rgb555(source, x: x, y: y)
            let gray = CGFloat(HGSSMovePaletteTracks.grayscaleRGB555(raw) & 31) / 31
            var pixel = [UInt((gray * 255).rounded()), UInt((gray * 255).rounded()), UInt((gray * 255).rounded()), alpha]
            output.setPixel(&pixel, atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output.retagging(with: .sRGB) ?? output)
        cache.setObject(Entry(source: image, tinted: result), forKey: key, cost: cg.width * cg.height * 4)
        return result
    }

    static func image(_ image: NSImage, tint: Int, amount: Double) -> NSImage {
        let coefficient = max(0, min(16, Int((amount * 16).rounded())))
        guard coefficient > 0 else { return image }
        let key = "\(ObjectIdentifier(image)):\(tint):\(coefficient)" as NSString
        if let cached = cache.object(forKey: key) { return cached.tinted }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        guard let source = NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default) else { return image }
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bitmapFormat: .alphaNonpremultiplied, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        for y in 0..<cg.height { for x in 0..<cg.width {
            let (raw, alpha) = rgb555(source, x: x, y: y)
            let value = blend(raw, with: tint, coefficient: coefficient)
            var pixel = [0, 5, 10].map { UInt((Double((value >> $0) & 31) * 255 / 31).rounded()) }
            pixel.append(alpha)
            output.setPixel(&pixel, atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output.retagging(with: .sRGB) ?? output)
        cache.setObject(Entry(source: image, tinted: result), forKey: key, cost: cg.width * cg.height * 4)
        return result
    }
}
