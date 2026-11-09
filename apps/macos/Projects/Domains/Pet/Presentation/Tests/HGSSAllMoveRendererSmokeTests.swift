import AppKit
import Foundation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class AllMoveRendererResources: NSObject {}

/// Actual SwiftUI scene rasterization, not domain combat or original-video parity.
@MainActor
struct HGSSAllMoveRendererSmokeTests {
    @Test func all467MovesRenderSourceSelectedFramesForBothActors() throws {
        let bundle = Bundle(for: AllMoveRendererResources.self)
        let folder = URL(fileURLWithPath: "/tmp/hgss-all-move-renderer-smoke", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let player = GamePokemon(species: "Charizard", level: 42, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!)
        let opponent = GamePokemon(species: "Venusaur", level: 100, id: UUID(uuidString: "00000000-0000-0000-0000-0000000001FF")!)
        let baseline = try render(BattleAnimationFrame(player: player, opponent: opponent), bundle: bundle).pixels
        let catalog = try #require(HGSSOriginalMoveEffects.loadCached(bundle: bundle))
        let branchingMoves = Set((catalog.scripts ?? [:]).filter { $0.value.commands.contains { [13, 14].contains($0.opcode) } }.keys)
        var manifest: [[String: Any]] = []
        for id in 1...467 {
            let variants = branchingMoves.contains(String(id)) ? [0, 1] : [0]
            let contexts = [true, false].flatMap { side in variants.map { (side, $0) } }
            for (playerActs, variant) in contexts {
                let actor = playerActs ? player : opponent, target = playerActs ? opponent : player
                let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: id, actorIsPlayer: playerActs, animationVariant: variant,
                    actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: actor, back: playerActs, bundle: bundle),
                    targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: target, back: !playerActs, bundle: bundle),
                    actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: actor, back: playerActs, bundle: bundle),
                    targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: target, back: !playerActs, bundle: bundle),
                    actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: actor, back: playerActs, bundle: bundle),
                    targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: target, back: !playerActs, bundle: bundle), actorDex:KantoSpecies.species(named:actor.name)?.dexNumber,targetDex:KantoSpecies.species(named:target.name)?.dexNumber,bundle: bundle))
                #expect(receipt.script.completed)
                var ticks: [Int] = []
                // Raw population can peak on transparent lifetime endpoints.
                // Rank live projected particles by their actual alpha/scale instead.
                var peakFrame: Int?, peakScore = 0.0
                for tick in receipt.motion.frames.indices {
                    var score = 0.0
                    for sample in receipt.samples(at: tick) where sample.particle.opacity > 0 {
                        let p = sample.particle
                        guard let point = receipt.projection(for: sample, at: tick).project(p.emitterPosition + p.position),
                              (-80...592).contains(point.x), (-80...368).contains(point.y) else { continue }
                        score += p.opacity * abs(p.scale * p.animatedScale)
                    }
                    if score > peakScore { peakScore = score; peakFrame = tick }
                }
                if let peakFrame { ticks.append(peakFrame) }
                let native = receipt.script.tasks.filter { !$0.sprite && $0.duration > 2 && ![0, 1, 2, 3, 78].contains($0.id) }.max { $0.duration < $1.duration }
                if let native {
                    ticks.append(native.frame + max(1, native.duration / 4))
                    ticks.append(native.frame + native.duration / 2)
                }
                if let sprite = receipt.script.tasks.filter({ $0.sprite && $0.duration > 2 }).max(by: { $0.duration < $1.duration }) {
                    ticks.append(sprite.frame + sprite.duration / 2)
                }
                if ticks.isEmpty { ticks = [receipt.duration / 2] }
                var records: [[String: Any]] = []
                for tick in Set(ticks).sorted() {
                    var frame = BattleAnimationFrame(player: player, opponent: opponent)
                    frame.originalMoveID = id; frame.originalPlayerActs = playerActs; frame.originalFrame = tick
                    frame.originalAnimationVariant = variant
                    let visual = receipt.visualFrame(at: tick)
                    frame.originalVisuals = visual
                    if playerActs {
                        frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                        frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                    } else {
                        frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                        frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                    }
                    let result = try render(frame, bundle: bundle)
                    #expect(Set(result.pixels).count > 12, "Blank/flat scene move\(id) player\(playerActs)")
                    var changed = 0
                    for pixel in 0..<(256 * 144) {
                        let offset = pixel * 4
                        if result.pixels[offset..<offset + 4] != baseline[offset..<offset + 4] { changed += 1 }
                    }
                    let suffix = variant == 0 ? "" : "-v\(variant)"
                    let name = "move-\(id)-\(playerActs ? "player" : "opponent")-\(tick)\(suffix).png"
                    try #require(result.bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
                    let live = receipt.samples(at: tick).filter { $0.particle.opacity > 0 }
                    let projected = live.compactMap { sample in receipt.projection(for: sample, at: tick).project(sample.particle.emitterPosition + sample.particle.position) }
                    let inside = projected.filter { (0..<512).contains($0.x) && (0..<288).contains($0.y) }
                    records.append(["tick": tick, "changedStagePixels": changed, "particleCount": receipt.samples(at: tick).count,
                        "positiveAlphaParticles": live.count, "particleCentersInsideStage": inside.count, "file": name])
                }
                manifest.append(["move": id, "playerActs": playerActs, "variant": variant, "duration": receipt.duration,
                    "sourceScriptID": receipt.sourceScriptID,
                    "playerGender": player.gender.rawValue, "opponentGender": opponent.gender.rawValue,
                    "commandFrames": Dictionary(uniqueKeysWithValues: receipt.script.commandFrames.map { (String($0.key), $0.value) }),
                    "renderedFrames": records, "diagnostics": receipt.diagnostics,
                    "evidence": "actual-scene-renderer-smoke; not combat E2E or original-video parity"])
                // Persist after every move so an interruption still leaves reviewable evidence.
                try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
                    .write(to: folder.appendingPathComponent("manifest.json"), options: .atomic)
            }
        }
        #expect(manifest.count == 934 + branchingMoves.count * 2)
    }

    private func render(_ frame: BattleAnimationFrame, bundle: Bundle) throws -> (bitmap: NSBitmapImageRep, pixels: [UInt8]) {
        let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle))
        renderer.scale = 0.5
        let cg = try #require(renderer.cgImage)
        #expect(cg.width == 256 && cg.height == 192)
        var pixels = [UInt8](repeating: 0, count: 256 * 192 * 4)
        let ok = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 256, height: 192, bitsPerComponent: 8, bytesPerRow: 1024,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 256, height: 192)); return true
        }
        #expect(ok)
        return (NSBitmapImageRep(cgImage: cg), pixels)
    }
}
