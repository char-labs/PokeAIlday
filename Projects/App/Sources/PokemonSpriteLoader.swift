import AppKit
import Foundation
import PetDomain

@MainActor
final class PokemonSpriteLoader {
    private var cache: [Int: NSImage] = [:]

    func image(for speciesName: String) -> NSImage? {
        guard let dexNumber = KantoSpecies.species(named: speciesName)?.dexNumber else { return nil }
        if let cached = cache[dexNumber] { return cached }
        let name = String(dexNumber)
        guard let png = Bundle.main.url(forResource: name, withExtension: "png"),
              let json = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: json),
              let sheet = try? JSONDecoder().decode(SpriteSheet.self, from: data),
              let frame = sheet.textures.first?.frames.first?.frame,
              let source = NSImage(contentsOf: png),
              let sourceCG = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = sourceCG.cropping(to: CGRect(x: frame.x, y: frame.y, width: frame.w, height: frame.h)) else {
            return nil
        }
        let image = NSImage(cgImage: cropped, size: NSSize(width: frame.w, height: frame.h))
        cache[dexNumber] = image
        return image
    }
}

private struct SpriteSheet: Decodable {
    let textures: [Texture]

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
