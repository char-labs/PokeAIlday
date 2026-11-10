import AppKit
import Foundation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class HGSSRendererCanaryResources: NSObject {}

/// Renderer evidence only: these fixtures do not execute domain battle rules or UI navigation.
@MainActor
struct HGSSNativeRendererCanaryTests {
    private var bundle: Bundle { Bundle(for: HGSSRendererCanaryResources.self) }
    /// The same idle frame rasterizes one channel step apart before and after
    /// the first move frame in a process, so an exact match depends on test order.
    private static let hudRasterNoise = 1

    @Test func sourceFamiliesRenderBothDirectionsAcrossNativePhases() throws {
        let folder = URL(fileURLWithPath: "/tmp/hgss-completion-canaries", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let player = GamePokemon(species: "Charizard", level: 42)
        let opponent = GamePokemon(species: "Venusaur", level: 100)
        let baseline = try render(BattleAnimationFrame(player: player, opponent: opponent))
        let families = [(57, 44), (87, 33), (106, 83), (144, 69), (151, 12), (166, 79),
                        (180, 20), (293, 55), (325, 59), (330, 45), (334, 83), (464, 75)]
        var manifest: [[String: Any]] = []
        for (moveID, ownerID) in families {
            for playerActs in [true, false] {
                let actor = playerActs ? player : opponent
                let target = playerActs ? opponent : player
                let playback = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID, actorIsPlayer: playerActs,
                    actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: actor, back: playerActs, bundle: bundle),
                    targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: target, back: !playerActs, bundle: bundle),
                    actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: actor, back: playerActs, bundle: bundle),
                    targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: target, back: !playerActs, bundle: bundle),
                    actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: actor, back: playerActs, bundle: bundle),
                    targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: target, back: !playerActs, bundle: bundle), bundle: bundle))
                // Dark Void's opcode64 selects a different source presentation
                // by attacker role. Opponent actors have SPL, no native75 copy.
                let selectedOwner: Int
                let ticks: [Int]
                if moveID == 464 && !playerActs {
                    #expect(!playback.script.tasks.contains { !$0.sprite && $0.id == 75 })
                    let firstEmitter = try #require(playback.script.emitters.first)
                    #expect(playback.motion.duration > firstEmitter.frame + 2)
                    selectedOwner = 0 // Explicit SPL-only evidence, not a native75 execution claim.
                    let start = firstEmitter.frame
                    ticks = [start + 1, start + (playback.motion.duration - start) / 2, playback.motion.duration - 1]
                } else {
                    selectedOwner = ownerID
                    let owner = try #require(playback.script.tasks.first { !$0.sprite && $0.id == ownerID && $0.duration > 2 })
                    ticks = [owner.frame + 1, owner.frame + owner.duration / 2, owner.frame + owner.duration - 1]
                }
                var stageSignatures: [[UInt8]] = []
                for (phase, tick) in zip(["start", "middle", "end"], ticks) {
                    let visual = playback.visualFrame(at: tick)
                    let coordinates = [visual.actorOffset.x, visual.actorOffset.y, visual.targetOffset.x, visual.targetOffset.y,
                             visual.actorScale.width, visual.actorScale.height, visual.targetScale.width, visual.targetScale.height]
                    #expect(coordinates.allSatisfy { $0.isFinite })
                    var frame = BattleAnimationFrame(player: player, opponent: opponent)
                    frame.originalMoveID = moveID; frame.originalPlayerActs = playerActs; frame.originalFrame = tick
                    frame.originalVisuals = visual; frame.spriteTick = 0; frame.weatherMotion = true
                    if playerActs {
                        frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                        frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                    } else {
                        frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                        frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                    }
                    let bitmap = try render(frame)
                    let stage = try pixels(bitmap, rect: CGRect(x: 0, y: 0, width: 512, height: 288))
                    #expect(Set(stage).count > 12, "Blank/flat stage: move \(moveID), player \(playerActs), \(phase)")
                    stageSignatures.append(stage)
                    // Thunder intentionally applies main-OBJ brightness. Any other explicit OBJ BLDY is also exempt.
                    if !HGSSMovePresentationFlags.hidesHUD(moveID: moveID, bundle: bundle) && moveID != 87 && !(visual.screenBrightness != 0 && visual.screenBrightnessPlanes & 0x10 != 0) {
                        for rect in [CGRect(x: 30, y: 56, width: 184, height: 36), CGRect(x: 310, y: 212, width: 180, height: 60)] {
                            let difference = zip(try pixels(bitmap, rect: rect), try pixels(baseline, rect: rect))
                                .map { abs(Int($0) - Int($1)) }.max() ?? 0
                            #expect(difference <= Self.hudRasterNoise,
                                    "HUD changed: move \(moveID), player \(playerActs), \(phase)")
                        }
                    }
                    let filename = "move-\(moveID)-\(playerActs ? "player" : "opponent")-\(phase)-\(tick).png"
                    try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(filename))
                    manifest.append(["move": moveID, "playerActs": playerActs, "nativeOwner": selectedOwner,
                                     "phase": phase, "tick": tick, "file": filename, "hudVisible": !HGSSMovePresentationFlags.hidesHUD(moveID: moveID, bundle: bundle), "evidence": "renderer-canary-only"])
                }
                #expect(stageSignatures[0] != stageSignatures[1] || stageSignatures[1] != stageSignatures[2],
                        "No rendered phase change: move \(moveID), player \(playerActs)")
            }
        }
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            .write(to: folder.appendingPathComponent("manifest.json"))
    }

    private func render(_ frame: BattleAnimationFrame) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
            .environment(\.hgssAssetBundle, bundle))
        renderer.scale = 1
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        #expect(bitmap.pixelsWide == 512 && bitmap.pixelsHigh == 384)
        return bitmap
    }

    private func pixels(_ bitmap: NSBitmapImageRep, rect: CGRect) throws -> [UInt8] {
        var result: [UInt8] = []
        for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: 2) {
            for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: 2) {
                let color = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                for value in [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent] {
                    #expect(value.isFinite)
                    result.append(UInt8(clamping: Int((value * 255).rounded())))
                }
            }
        }
        return result
    }
}
