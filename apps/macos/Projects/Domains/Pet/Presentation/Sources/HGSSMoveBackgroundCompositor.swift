import AppKit

/// Original BG colour targets have independent EVA/EVB coefficients; opacity is not equivalent.
@MainActor enum HGSSMoveBackgroundCompositor {
    private final class Pixels: NSObject {
        let width: Int
        let height: Int
        let colors: [Int?]
        let palette5: Bool
        // Keep ObjectIdentifier-based base cache keys alive with their image.
        private let retainedImage: NSImage
        init?(_ image: NSImage, indices: Bool = false, palette5: Bool = true) {
            self.palette5 = palette5
            retainedImage = image
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let width = cg.width, height = cg.height
            self.width = width; self.height = height
            var rgba = [UInt8](repeating: 0, count: width * height * 4)
            let ok = rgba.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .none
                context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height)); return true
            }
            guard ok else { return nil }
            if indices {
                let bitmap = NSBitmapImageRep(cgImage: cg)
                var values: [Int?] = []; values.reserveCapacity(width * height)
                for y in 0..<height { for x in 0..<width {
                    var pixel = [UInt](repeating: 0, count: 4); bitmap.getPixel(&pixel, atX: x, y: y)
                    values.append(pixel[3] == 0 ? nil : Int(pixel[0]))
                } }
                colors = values; return
            }
            colors = stride(from: 0, to: rgba.count, by: 4).map { i in
                guard rgba[i + 3] > 0 else { return nil }
                let maximum = palette5 ? 31 : 63
                func channel(_ offset: Int) -> Int { (Int(rgba[i + offset]) * maximum + 127) / 255 }
                let shift = palette5 ? 5 : 6
                return channel(0) | channel(1) << shift | channel(2) << (shift * 2)
            }
        }
        func at(x: Int, y: Int) -> Int? { colors[((y % height + height) % height) * width + ((x % width + width) % width)] }
    }
    private static let cache: NSCache<NSString, Pixels> = {
        let cache = NSCache<NSString, Pixels>(); cache.countLimit = 32; cache.totalCostLimit = 16 * 1024 * 1024; return cache
    }()
    static func expandRGB555(_ value: Int) -> Int {
        ((value & 31) << 1) | (((value >> 5) & 31) << 7) | (((value >> 10) & 31) << 13)
    }
    static func blendRGB6(foreground: Int?, underlay: Int?, alpha: HGSSMoveScreenTracks.AlphaSample) -> Int? {
        guard let foreground else { return underlay }
        guard let underlay else { return foreground }
        var result = 0
        for shift in [0, 6, 12] {
            result |= HGSSSpritePlaneCompositor.blend(source: (foreground >> shift) & 63,
                destination: (underlay >> shift) & 63, alphaA: alpha.foreground, alphaB: alpha.underlay) << shift
        }
        return result
    }
    /// OBJ priority3 wins ties with BG3/BG2 priority3. Returning E0B4 instead
    /// promotes BG2 to priority1, but OBJ is not in BLDALPHA's second-target mask8.
    static func compositePixel(foreground: Int?, underlay: Int?, platform: Int?,
                               sample: HGSSMoveBackgrounds.Sample) -> Int? {
        guard let platform else {
            return sample.alpha.map { blendRGB6(foreground:foreground,underlay:underlay,alpha:$0) } ?? foreground
        }
        if sample.alpha != nil && sample.foregroundLayer == 2 {
            return foreground ?? platform
        }
        return platform
    }
    static func render(sample: HGSSMoveBackgrounds.Sample, base: NSImage, bundle: Bundle,
                       raster: [CGPoint]? = nil, platforms: NSImage? = nil, foregroundFade: HGSSMovePaletteTracks.Sample? = nil,
                       underlayFade: HGSSMovePaletteTracks.Sample? = nil, foregroundGrayscale: Bool = false, underlayGrayscale: Bool = false) -> NSImage? {
        func pixels(_ resource: HGSSMoveBackgrounds.Resource?, variant: Int, indexImage: String? = nil) -> Pixels? {
            if let indexImage {
                let key = "indices:\(bundle.bundlePath):\(indexImage)" as NSString
                if let hit = cache.object(forKey: key) { return hit }
                guard let image = HGSSBackgroundImageCache.shared.image(name: indexImage, bundle: bundle), let value = Pixels(image, indices: true) else { return nil }
                cache.setObject(value, forKey: key, cost: value.width * value.height * 8); return value
            }
            guard let resource, resource.variants.indices.contains(variant) else {
                let key = "base:\(ObjectIdentifier(base))" as NSString
                if let hit = cache.object(forKey: key) { return hit }
                guard let result = Pixels(base, palette5: false) else { return nil }
                cache.setObject(result, forKey: key, cost: result.width * result.height * 8); return result
            }
            let name = resource.variants[variant].image, key = "\(bundle.bundlePath):\(name)" as NSString
            if let hit = cache.object(forKey: key) { return hit }
            guard let image = HGSSBackgroundImageCache.shared.image(name: name, bundle: bundle), let result = Pixels(image) else { return nil }
            cache.setObject(result, forKey: key, cost: result.width * result.height * 8); return result
        }
        guard let foreground = pixels(sample.resource, variant: sample.variant, indexImage: sample.paletteOverride == nil ? nil : sample.paletteIndexImage), let underlay = pixels(sample.underlayResource, variant: sample.underlayVariant, indexImage: sample.underlayPaletteOverride == nil ? nil : sample.underlayPaletteIndexImage) else { return nil }
        let platformPixels: Pixels? = platforms.flatMap { image in
            let key = "platform:\(ObjectIdentifier(image))" as NSString
            if let hit = cache.object(forKey:key) { return hit }
            guard let value = Pixels(image) else { return nil }
            cache.setObject(value,forKey:key,cost:value.width * value.height * 8)
            return value
        }
        let width = 256, height = 192
        var output = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let scan = sample.scanlineOffsets.flatMap { $0.indices.contains(y) ? $0[y] : nil } ?? .zero
            let distortion = raster.flatMap { $0.indices.contains(y) ? $0[y] : nil } ?? .zero
            func offset(layer: Int) -> (Int, Int) {
                guard layer == 3 else { return (0, 0) }
                return (Int(floor((sample.scroll.x + scan.x + distortion.x) / 2)), Int(floor((sample.scroll.y + scan.y + distortion.y) / 2)))
            }
            let foregroundOffset = offset(layer: sample.foregroundLayer), underlayOffset = offset(layer: sample.underlayLayer)
            for x in 0..<width {
                func color(_ pixels: Pixels, offset: (Int, Int), palette: [Int]?, fade: HGSSMovePaletteTracks.Sample?, grayscale: Bool) -> Int? {
                    guard let value = pixels.at(x: x + offset.0, y: y + offset.1) else { return nil }
                    let rgb5: Int?
                    if let palette { rgb5 = palette.indices.contains(value) ? palette[value] : nil }
                    else { rgb5 = pixels.palette5 ? value : nil }
                    if rgb5 != nil || fade != nil || grayscale {
                        let red5: Int = (value & 63) >> 1
                        let green5: Int = ((value >> 6) & 63) >> 1
                        let blue5: Int = ((value >> 12) & 63) >> 1
                        let packedRGB5: Int = red5 | (green5 << 5) | (blue5 << 10)
                        var raw: Int = rgb5 ?? packedRGB5
                        if grayscale { raw = HGSSMovePaletteTracks.grayscaleRGB555(raw) }
                        if let fade { raw = HGSSSpritePalette.blend(raw,with:fade.rgb555,coefficient:fade.amount) }
                        let rgb5 = raw
                        let faded = sample.tintAmount > 0 ? HGSSSpritePalette.blend(rgb5, with: sample.tint,
                            coefficient: Int((sample.tintAmount * 16).rounded())) : rgb5
                        return expandRGB555(faded)
                    }
                    if palette != nil { return nil }
                    if sample.tintAmount > 0 {
                        let target = expandRGB555(sample.tint), coefficient = min(16, max(0, Int((sample.tintAmount * 16).rounded())))
                        var faded = 0
                        for shift in [0, 6, 12] {
                            let source = (value >> shift) & 63, to = (target >> shift) & 63
                            faded |= (source + ((to - source) * coefficient >> 4)) << shift
                        }
                        return faded
                    }
                    return value
                }
                let a = color(foreground, offset: foregroundOffset, palette: sample.paletteOverride,fade:foregroundFade,grayscale:foregroundGrayscale)
                let b = color(underlay, offset: underlayOffset, palette: sample.underlayPaletteOverride,fade:underlayFade,grayscale:underlayGrayscale)
                let platform = platformPixels.flatMap { pixels in
                    pixels.at(x:x * pixels.width / width,y:y * pixels.height / height).map { expandRGB555($0) }
                }
                guard let color = compositePixel(foreground:a,underlay:b,platform:platform,sample:sample) else { continue }
                let i = (y * width + x) * 4
                output[i] = UInt8(((color & 63) * 255 + 31) / 63); output[i + 1] = UInt8((((color >> 6) & 63) * 255 + 31) / 63)
                output[i + 2] = UInt8((((color >> 12) & 63) * 255 + 31) / 63); output[i + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(output) as CFData), let cg = CGImage(width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: CGSize(width: 512, height: 384))
    }
}
