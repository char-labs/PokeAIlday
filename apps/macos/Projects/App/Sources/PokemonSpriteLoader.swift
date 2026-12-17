import AppKit
import Foundation
import PetDomain
import PetPresentation

@MainActor
final class PokemonSpriteLoader {
    private let bundle: Bundle
    init(bundle: Bundle = .main) { self.bundle = bundle }
    func menuIcon(for name: String) -> NSImage? {
        guard let number = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        if let image = icons[number] { return image }
        guard let url = bundle.url(forResource: "menu-\(number)", withExtension: "png", subdirectory: "PokemonMenuIcons")
                ?? bundle.url(forResource: "menu-\(number)", withExtension: "png") else { return nil }
        guard let image = NSImage(contentsOf: url) else { return nil }
        icons[number] = image
        return image
    }
    private final class Sprite {
        let image: NSImage
        let metrics: SpriteDisplayMetrics
        init(image: NSImage, metrics: SpriteDisplayMetrics) { self.image = image; self.metrics = metrics }
    }
    private let cache: NSCache<NSNumber, Sprite> = {
        let cache = NSCache<NSNumber, Sprite>()
        cache.countLimit = 16
        cache.totalCostLimit = 8 * 1_024 * 1_024
        return cache
    }()
    /// Kept for the app's lifetime: all 251 icons of 32×32 decode to under 1 MB, and views read them while drawing,
    /// so an evicted icon would be read from disk on the main thread again.
    private var icons: [Int: NSImage] = [:]

    func image(for speciesName: String) -> NSImage? {
        load(speciesName)?.image
    }

    func metrics(for speciesName: String) -> SpriteDisplayMetrics? {
        load(speciesName)?.metrics
    }

    private func load(_ speciesName: String) -> Sprite? {
        guard let dexNumber = KantoSpecies.species(named: speciesName)?.dexNumber else { return nil }
        let key = NSNumber(value: dexNumber)
        if let cached = cache.object(forKey: key) { return cached }
        let name = String(dexNumber)
        guard let png = bundle.url(forResource: name, withExtension: "png"),
              let json = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: json),
              let sheet = try? JSONDecoder().decode(SpriteSheet.self, from: data),
              let frame = sheet.textures?.first?.frames.first?.frame ?? sheet.frames?.first?.frame,
              let source = NSImage(contentsOf: png),
              let sourceCG = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = sourceCG.cropping(to: CGRect(x: frame.x, y: frame.y, width: frame.w, height: frame.h)),
              let (pixels, opaquePixels) = copyFrame(cropped) else {
            return nil
        }
        let image = NSImage(cgImage: pixels, size: NSSize(width: frame.w, height: frame.h))
        let metrics = SpriteDisplayMetrics(
            size: image.size,
            opaquePixels: opaquePixels
        )
        let loaded = Sprite(image: image, metrics: metrics)
        cache.setObject(loaded, forKey: key, cost: pixels.bytesPerRow * pixels.height)
        return loaded
    }

    // The cached frame owns only its pixels, independent of the source sheet.
    private func copyFrame(_ image: CGImage) -> (CGImage, Int)? {
        let width = image.width
        let height = image.height
        let bytesPerRow = width * 4
        let colorSpace = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let channel = data.assumingMemoryBound(to: UInt8.self)
        let opaquePixels = stride(from: 3, to: bytesPerRow * height, by: 4).reduce(0) { count, index in
            count + (channel[index] > 0 ? 1 : 0)
        }
        return context.makeImage().map { ($0, opaquePixels) }
    }
}

private struct SpriteSheet: Decodable {
    let textures: [Texture]?
    let frames: [SpriteFrame]?

    struct Texture: Decodable {
        let frames: [SpriteFrame]
    }

    struct SpriteFrame: Decodable {
        let frame: Frame
    }

    struct Frame: Decodable {
        let x: Int
        let y: Int
        let w: Int
        let h: Int
    }
}
