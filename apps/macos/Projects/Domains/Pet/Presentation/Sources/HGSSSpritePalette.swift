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
    /// The captured display widens a five-bit channel by truncation, green through six bits
    /// with its top bit repeated: 23 shows as 189 red or blue and 190 green.
    static func display(_ value: Int, green: Bool) -> UInt {
        UInt(green ? ((value << 1) | (value >> 4)) * 255 / 63 : value * 255 / 31)
    }
    static func displayPixel(_ rgb555: Int, alpha: UInt) -> [UInt] {
        [display(rgb555 & 31, green: false), display((rgb555 >> 5) & 31, green: true), display((rgb555 >> 10) & 31, green: false), alpha]
    }
    /// Re-encodes artwork exported with rounded five-bit channels to the display levels.
    static func display(_ image: NSImage) -> NSImage {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        guard let source = NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default) else { return image }
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bitmapFormat: .alphaNonpremultiplied, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        for y in 0..<cg.height { for x in 0..<cg.width {
            let (raw, alpha) = rgb555(source, x: x, y: y)
            var pixel = displayPixel(raw, alpha: alpha)
            output.setPixel(&pixel, atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output.retagging(with: .sRGB) ?? output)
        return result
    }
    /// Palette fade of a freshly rastered plane towards one colour; not cached because the plane changes every frame.
    static func fade(_ image: NSImage, to target: Int, coefficient: Int) -> NSImage {
        guard coefficient > 0, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        guard let source = NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default) else { return image }
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bitmapFormat: .alphaNonpremultiplied, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        for y in 0..<cg.height { for x in 0..<cg.width {
            let (raw, alpha) = rgb555(source, x: x, y: y)
            var pixel = displayPixel(blend(raw, with: target, coefficient: coefficient), alpha: alpha)
            output.setPixel(&pixel, atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output.retagging(with: .sRGB) ?? output)
        return result
    }
    /// Master brightness on a 256×192 plane: colour + ((31 − colour) × coefficient >> 4) upwards,
    /// colour − (colour × coefficient >> 4) downwards, as the move 224 and 231 captures show.
    static func brightness(_ image: NSImage, coefficient: Int) -> NSImage {
        guard coefficient != 0, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        guard let source = NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default) else { return image }
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bitmapFormat: .alphaNonpremultiplied, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        let amount = min(16, abs(coefficient))
        for y in 0..<cg.height { for x in 0..<cg.width {
            let (raw, alpha) = rgb555(source, x: x, y: y)
            let value = [0, 5, 10].reduce(0) { result, shift in
                let channel = (raw >> shift) & 31
                return result | ((coefficient > 0 ? channel + (((31 - channel) * amount) >> 4) : channel - ((channel * amount) >> 4)) << shift)
            }
            var pixel = displayPixel(value, alpha: alpha)
            output.setPixel(&pixel, atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output.retagging(with: .sRGB) ?? output)
        return result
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
            let value = min(31, (gray * tone) >> 8)
            var pixel = displayPixel(value | (value << 5) | (value << 10), alpha: alpha)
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
            let gray = HGSSMovePaletteTracks.grayscaleRGB555(raw) & 31
            var pixel = displayPixel(gray | (gray << 5) | (gray << 10), alpha: alpha)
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
            var pixel = displayPixel(value, alpha: alpha)
            output.setPixel(&pixel, atX: x, y: y)
        } }
        let result = NSImage(size: image.size); result.addRepresentation(output.retagging(with: .sRGB) ?? output)
        cache.setObject(Entry(source: image, tinted: result), forKey: key, cost: cg.width * cg.height * 4)
        return result
    }
}
