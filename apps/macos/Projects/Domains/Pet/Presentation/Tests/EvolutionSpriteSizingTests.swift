import AppKit
import Foundation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class SizingTestResources: NSObject {}

@MainActor
struct EvolutionSpriteSizingTests {
    @Test func everyBundledSpeciesFitsAndEvolutionDoesNotShrink() throws {
        let bundle = Bundle(for: SizingTestResources.self)
        var metrics: [String: SpriteDisplayMetrics] = [:]
        var images: [String: NSImage] = [:]
        for species in KantoSpecies.catalog {
            let json = try #require(bundle.url(forResource: String(species.dexNumber), withExtension: "json"))
            let data = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any])
            let textures = data["textures"] as? [[String: Any]]
            let frames = textures?.first?["frames"] as? [[String: Any]] ?? data["frames"] as? [[String: Any]]
            let frame = try #require(frames?.first?["frame"] as? [String: Int])
            let url = try #require(bundle.url(forResource: String(species.dexNumber), withExtension: "png"))
            let sheet = try #require(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let rect = CGRect(x: frame["x"]!, y: frame["y"]!, width: frame["w"]!, height: frame["h"]!)
            let cg = try #require(sheet.cropping(to: rect))
            let bitmap = NSBitmapImageRep(cgImage: cg)
            var opaque = 0
            for y in 0..<cg.height { for x in 0..<cg.width {
                if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 { opaque += 1 }
            } }
            let size = CGSize(width: cg.width, height: cg.height)
            metrics[species.name] = .init(size: size, opaquePixels: opaque)
            images[species.name] = NSImage(cgImage: cg, size: size)
        }
        #expect(metrics.count == 251)
        let canvas = PetSurfaceMetrics.spriteCanvas
        func area(_ name: String) -> CGFloat {
            let m = metrics[name]!
            let fit = min(canvas.width / m.size.width, canvas.height / m.size.height)
            let scale = EvolutionSpriteSizing.scale(for: name, canvas: canvas) { metrics[$0] }
            return CGFloat(m.opaquePixels) * pow(fit * scale, 2)
        }
        for species in KantoSpecies.catalog {
            let scale = EvolutionSpriteSizing.scale(for: species.name, canvas: canvas) { metrics[$0] }
            #expect(scale.isFinite && scale > 0 && scale <= 1)
            if let evolution = species.evolution, let target = KantoSpecies.species(dexNumber: evolution.targetDexNumber) {
                #expect(area(target.name) >= area(species.name) * 1.09)
            }
        }
        let preview = HStack(alignment: .bottom, spacing: 12) {
            ForEach(["Charmander", "Charmeleon", "Charizard"], id: \.self) { name in
                VStack {
                    Image(nsImage: images[name]!).resizable().interpolation(.none).scaledToFit()
                        .frame(width: canvas.width, height: canvas.height)
                        .scaleEffect(EvolutionSpriteSizing.scale(for: name, canvas: canvas) { metrics[$0] })
                    Text(name).font(.system(size: 11)).foregroundStyle(.black)
                }
            }
        }.padding(12).background(.white)
        let image = try #require(ImageRenderer(content: preview).cgImage)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/poke-size-comparison.png"))
    }

    @Test func evolvedSpriteNeverOccupiesLessAreaAcrossDifferentShapes() {
        let metrics: [String: SpriteDisplayMetrics] = [
            "Charmander": .init(size: .init(width: 40, height: 42), opaquePixels: 820),
            "Charmeleon": .init(size: .init(width: 68, height: 56), opaquePixels: 1_357),
            "Charizard": .init(size: .init(width: 89, height: 91), opaquePixels: 3_666),
            "Zubat": .init(size: .init(width: 53, height: 44), opaquePixels: 956),
            "Golbat": .init(size: .init(width: 111, height: 44), opaquePixels: 2_052)
        ]
        let canvas = PetSurfaceMetrics.spriteCanvas

        func displayedArea(_ name: String, opaque: Bool) -> CGFloat {
            let metric = metrics[name]!
            let size = metric.size
            let fit = min(canvas.width / size.width, canvas.height / size.height)
            let scale = EvolutionSpriteSizing.scale(for: name, canvas: canvas) { metrics[$0] }
            let pixels = opaque ? CGFloat(metric.opaquePixels) : size.width * size.height
            return pixels * fit * fit * scale * scale
        }

        for (from, to) in [("Charmander", "Charmeleon"), ("Charmeleon", "Charizard"), ("Zubat", "Golbat")] {
            #expect(displayedArea(to, opaque: false) >= displayedArea(from, opaque: false) * 1.09)
            #expect(displayedArea(to, opaque: true) >= displayedArea(from, opaque: true) * 1.09)
        }
    }
}
