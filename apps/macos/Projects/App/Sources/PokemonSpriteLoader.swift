import AppKit
import Foundation
import PetDomain
import PetPresentation

@MainActor
final class PokemonSpriteLoader {
    func menuIcon(for name: String) -> NSImage? {
        guard let number = KantoSpecies.species(named: name)?.dexNumber,
              let url = Bundle.main.url(forResource: "menu-\(number)", withExtension: "png", subdirectory: "PokemonMenuIcons")
                ?? Bundle.main.url(forResource: "menu-\(number)", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }
    private var cache: [Int: (image: NSImage, metrics: SpriteDisplayMetrics)] = [:]

    func image(for speciesName: String) -> NSImage? {
        load(speciesName)?.image
    }

    func metrics(for speciesName: String) -> SpriteDisplayMetrics? {
        load(speciesName)?.metrics
    }

    private func load(_ speciesName: String) -> (image: NSImage, metrics: SpriteDisplayMetrics)? {
        guard let dexNumber = KantoSpecies.species(named: speciesName)?.dexNumber else { return nil }
        if let cached = cache[dexNumber] { return cached }
        let name = String(dexNumber)
        guard let png = Bundle.main.url(forResource: name, withExtension: "png"),
              let json = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: json),
              let sheet = try? JSONDecoder().decode(SpriteSheet.self, from: data),
              let frame = sheet.textures?.first?.frames.first?.frame ?? sheet.frames?.first?.frame,
              let source = NSImage(contentsOf: png),
              let sourceCG = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = sourceCG.cropping(to: CGRect(x: frame.x, y: frame.y, width: frame.w, height: frame.h)) else {
            return nil
        }
        let image = NSImage(cgImage: cropped, size: NSSize(width: frame.w, height: frame.h))
        let metrics = SpriteDisplayMetrics(
            size: image.size,
            opaquePixels: opaquePixelCount(in: cropped) ?? frame.w * frame.h
        )
        let loaded = (image: image, metrics: metrics)
        cache[dexNumber] = loaded
        return loaded
    }

    private func opaquePixelCount(in image: CGImage) -> Int? {
        let width = image.width
        let height = image.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let channel = bytes.bindMemory(to: UInt8.self)
            return stride(from: 3, to: channel.count, by: 4).reduce(0) { count, index in
                count + (channel[index] > 0 ? 1 : 0)
            }
        }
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
