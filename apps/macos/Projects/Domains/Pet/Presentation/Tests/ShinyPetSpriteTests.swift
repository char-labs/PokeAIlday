import AppKit
import Foundation
import PetDomain
import Testing
@testable import PetPresentation

@MainActor
struct ShinyPetSpriteTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }

    /// BATTLE_ANIMATION_SHINY plays SEQ_SE_DP_REAPOKE (1808) at pan −117 (`common-scripts-61` member 11). Audio is
    /// deferred, so only the event and its duration stay in the catalog for the dormant player.
    @Test func shinySparkleKeepsItsOriginalSoundForTheDeferredPlayer() throws {
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 0, battleAnimationID: 11, bundle: bundle))
        #expect(receipt.script.sounds.contains { $0.opcode == 22 && $0.arguments == [1808, -117] })
        let timing = try #require(HGSSMoveTimingCatalog.load(bundle: bundle))
        // 36 display frames, 18 script frames.
        #expect(timing.soundFrames["1808"] == 36 && timing.soundDuration(id: 1808) == 18)
    }

    /// Every species has a shiny first frame. A recoloured one keeps the pet frame's size and shape and turns each
    /// colour into exactly one other colour; the rest are the original shiny frames (`PokemonShinySprites.json`).
    @Test func everyDesktopPetHasAShinyFirstFrame() throws {
        let url = try #require(bundle.url(forResource: "PokemonShinySprites", withExtension: "json"))
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let species = try #require(manifest["species"] as? [String: [String: Any]])
        #expect(species.count == 151)
        #expect(species.values.filter { $0["method"] as? String == "recolour" }.count == 101)
        for entry in KantoSpecies.catalog {
            let shiny = try #require(ShinyPetSprite.image(name: entry.name, bundle: bundle), "\(entry.name)")
            let normal = try firstFrame(entry.dexNumber)
            let shinyPixels = try pixels(shiny)
            #expect(shinyPixels.bytes != normal.bytes, "\(entry.name)")
            guard species[String(entry.dexNumber)]?["method"] as? String == "recolour" else { continue }
            #expect(shinyPixels.width == normal.width && shinyPixels.height == normal.height, "\(entry.name)")
            var map: [UInt32: UInt32] = [:]
            for i in stride(from: 0, to: normal.bytes.count, by: 4) {
                #expect(normal.bytes[i + 3] == shinyPixels.bytes[i + 3], "\(entry.name) alpha")
                guard normal.bytes[i + 3] > 0 else { continue }
                let from = rgb(normal.bytes, i), to = rgb(shinyPixels.bytes, i)
                #expect(map[from, default: to] == to, "\(entry.name) colour \(from)")
                map[from] = to
            }
        }
    }

    private func rgb(_ bytes: [UInt8], _ i: Int) -> UInt32 {
        UInt32(bytes[i]) << 16 | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2])
    }

    /// The first frame `PokemonSpriteLoader` crops from the pet sheet.
    private func firstFrame(_ dex: Int) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        let json = try #require(bundle.url(forResource: String(dex), withExtension: "json"))
        let sheet = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any])
        let frames = ((sheet["textures"] as? [[String: Any]])?.first?["frames"] ?? sheet["frames"]) as? [[String: Any]]
        let rect = try #require(frames?.first?["frame"] as? [String: Int])
        let png = try #require(bundle.url(forResource: String(dex), withExtension: "png"))
        let image = try #require(NSImage(contentsOf: png)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let crop = try #require(image.cropping(to: CGRect(x: rect["x"]!, y: rect["y"]!, width: rect["w"]!, height: rect["h"]!)))
        return try pixels(crop)
    }

    private func pixels(_ image: NSImage) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        try pixels(try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil)))
    }

    /// RGBA bytes; pet alpha is 0 or 255, so premultiplying keeps each colour.
    private func pixels(_ image: CGImage) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (image.width, image.height, bytes)
    }
}
