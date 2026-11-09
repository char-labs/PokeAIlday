import AppKit

/// Text BG coordinates are nativeDS pixels. HOFS/VOFS add to screen coordinates;
/// wrapping uses the complete BG resource, not the256×192 display viewport.
@MainActor
struct HGSSNativeBackgroundSampler {
    private final class Pixels: NSObject {
        let source: NSImage
        let width: Int, height: Int
        let rgba: [UInt8]
        init?(_ image: NSImage) {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            source = image; width = cg.width; height = cg.height
            let w = cg.width, h = cg.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            let decoded = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info) else { return false }
                context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard decoded else { return nil }
            rgba = bytes
        }
    }
    // Both key and value retain the image. A recycled ObjectIdentifier can never
    // return another resource's decoded bitmap.
    private static let cache: NSCache<NSImage, Pixels> = {
        let value = NSCache<NSImage, Pixels>(); value.countLimit = 16; value.totalCostLimit = 16 * 1024 * 1024; return value
    }()

    private static func pixels(for image: NSImage) -> Pixels? {
        if let hit = cache.object(forKey: image) { return hit }
        guard let decoded = Pixels(image) else { return nil }
        cache.setObject(decoded, forKey: image, cost: decoded.rgba.count)
        return decoded
    }

    static func sample(image: NSImage, scrollDS: CGPoint, rowOffsetsDS: [CGPoint]? = nil) -> NSImage? {
        guard let pixels = pixels(for: image) else { return nil }
        let scrollX = Int(floor(scrollDS.x)), scrollY = Int(floor(scrollDS.y))
        func wrap(_ coordinate: Int, _ size: Int) -> Int { let value = coordinate % size; return value < 0 ? value + size : value }
        var output = [UInt8](repeating: 0, count: 256 * 192 * 4)
        for y in 0..<192 {
            let row = rowOffsetsDS.flatMap { $0.indices.contains(y) ? $0[y] : nil } ?? .zero
            let sourceY = wrap(y + scrollY + Int(floor(row.y)), pixels.height)
            for x in 0..<256 {
                let sourceX = wrap(x + scrollX + Int(floor(row.x)), pixels.width)
                let from = (sourceY * pixels.width + sourceX) * 4, to = (y * 256 + x) * 4
                output[to] = pixels.rgba[from]; output[to + 1] = pixels.rgba[from + 1]
                output[to + 2] = pixels.rgba[from + 2]; output[to + 3] = pixels.rgba[from + 3]
            }
        }
        return outputImage(output)
    }

    /// VM31's original80×80 picture occupies only the top-left of a512×512 BG2
    /// tilemap. Unlike a repeated80px texture, the remaining map is transparent.
    /// Native20 adds its scanline offsets to the same hardware coordinates.
    static func picture(image: NSImage, originDS: CGPoint, rowOffsetsDS: [CGPoint]? = nil) -> NSImage? {
        guard let pixels = pixels(for: image) else { return nil }
        var output = [UInt8](repeating: 0, count: 256 * 192 * 4)
        for y in 0..<192 {
            let row = rowOffsetsDS.flatMap { $0.indices.contains(y) ? $0[y] : nil } ?? .zero
            let sourceY = Int(floor(Double(y) - originDS.y + row.y)) & 511
            guard sourceY < min(80, pixels.height) else { continue }
            for x in 0..<256 {
                let sourceX = Int(floor(Double(x) - originDS.x + row.x)) & 511
                guard sourceX < min(80, pixels.width) else { continue }
                let from = (sourceY * pixels.width + sourceX) * 4, to = (y * 256 + x) * 4
                output[to] = pixels.rgba[from]; output[to + 1] = pixels.rgba[from + 1]
                output[to + 2] = pixels.rgba[from + 2]; output[to + 3] = pixels.rgba[from + 3]
            }
        }
        return outputImage(output)
    }

    /// WIN0/1 bounds are8-bit, inclusive at start and exclusive at end. Reversed
    /// bounds wrap around the screen; equal start/end stays disabled.
    static func rectangleMask(left: Int, right: Int, top: Int, bottom: Int) -> NSImage {
        let left = left & 255, right = right & 255, top = top & 255, bottom = bottom & 255
        func contains(_ point: Int, start: Int, end: Int) -> Bool {
            start < end ? point >= start && point < end : start > end ? point >= start || point < end : false
        }
        var output = [UInt8](repeating: 0, count: 256 * 192 * 4)
        for y in 0..<192 where contains(y, start: top, end: bottom) {
            for x in 0..<256 where contains(x, start: left, end: right) {
                let offset = (y * 256 + x) * 4
                output[offset] = 255; output[offset + 1] = 255; output[offset + 2] = 255; output[offset + 3] = 255
            }
        }
        // Fixed supported RGBA8 dimensions cannot fail provider/image creation.
        return outputImage(output)!
    }

    private static func outputImage(_ bytes: [UInt8]) -> NSImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: 256, height: 192, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: 1024, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: CGSize(width: 512, height: 384))
    }
}
