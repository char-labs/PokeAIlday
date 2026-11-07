import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class ClonePictureSnapshotResources: NSObject {}
@MainActor
struct HGSSClonePictureSnapshotTests {
    @Test func transformSecondCopyUsesPushedTargetPictureAndFirstCopyStaysOriginal() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        let player = GamePokemon(species: "Charizard", level: 42), opponent = GamePokemon(species: "Venusaur", level: 100)
        for playerActs in [true, false] {
            let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 144, actorIsPlayer: playerActs, bundle: bundle))
            let push = try #require(receipt.script.pictures.first { $0.opcode == 68 })
            let firstCreation = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 0 })
            let secondCreation = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 1 })
            #expect(firstCreation.frame < push.frame && secondCreation.frame >= push.frame)
            let scene = HGSSBattleScene(frame: .init(player: player, opponent: opponent), sprite: { _ in nil }, bundle: bundle)
            func sample(at creation: HGSSMoveCloneTracks.Event) -> HGSSMoveCloneTracks.Sample {
                .init(slot: creation.args[2], source: .actor, snapshotFrame: creation.frame,
                    snapshotPose: .init(center: .zero, back: playerActs), resourceIndex: creation.args[3], center: .zero, visible: true)
            }
            let original = try #require(scene.clonePictureImage(sample(at: firstCreation), receipt: receipt))
            let transformed = try #require(scene.clonePictureImage(sample(at: secondCreation), receipt: receipt))
            let originalName = playerActs ? player.name : opponent.name, targetName = playerActs ? opponent.name : player.name
            let expectedOriginal = try #require(HGSSBattleSpriteStore.image(name: originalName, back: playerActs, tick: 0, bundle: bundle))
            let expectedTarget = try #require(HGSSBattleSpriteStore.image(name: targetName, back: playerActs, tick: 0, bundle: bundle))
            #expect(original.tiffRepresentation == expectedOriginal.tiffRepresentation)
            #expect(transformed.tiffRepresentation == expectedTarget.tiffRepresentation)
            #expect(original.tiffRepresentation != transformed.tiffRepresentation)
        }
    }

    @Test func committedTransformSnapshotDoesNotLeakTargetArtIntoFirstMosaicOrHUDName() throws {
        let bundle = Bundle(for: ClonePictureSnapshotResources.self)
        var player = GamePokemon(species: "Charizard", level: 42)
        let opponent = GamePokemon(species: "Venusaur", level: 100)
        let beforeTransform = player
        player.beginTemporaryBattleForm(copyAllMoves: true)
        player.battleSpeciesName = opponent.name; player.battleGender = opponent.gender
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 144, bundle: bundle))
        let first = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 0 })
        let second = try #require(receipt.script.clones.first { !$0.nativeTask && $0.opcode == 58 && $0.args[2] == 1 })
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.originalMoveID = 144; frame.originalPlayerActs = true
        let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
        func sample(_ event: HGSSMoveCloneTracks.Event) -> HGSSMoveCloneTracks.Sample {
            .init(slot:event.args[2],source:.actor,snapshotFrame:event.frame,
                snapshotPose:.init(center:.zero,back:true),resourceIndex:event.args[3],center:.zero,visible:true)
        }
        let oldArt = try #require(HGSSBattleSpriteStore.image(name:"Charizard",back:true,tick:0,bundle:bundle))
        let targetArt = try #require(HGSSBattleSpriteStore.image(name:"Venusaur",back:true,tick:0,bundle:bundle))
        #expect(scene.clonePictureImage(sample(first),receipt:receipt)?.tiffRepresentation == oldArt.tiffRepresentation)
        #expect(scene.clonePictureImage(sample(second),receipt:receipt)?.tiffRepresentation == targetArt.tiffRepresentation)
        let idle = HGSSBattleScene(frame:.init(player:player,opponent:opponent),sprite:{ _ in nil },bundle:bundle)
        #expect(idle.displayImage(player,back:true,tick:0,bundle:bundle)?.tiffRepresentation == targetArt.tiffRepresentation)
        #expect(player.name == "Charizard")
        let owner = try #require(receipt.script.tasks.first { !$0.sprite && $0.id == 69 })
        frame.originalFrame = owner.frame + 5; frame.originalVisuals = receipt.visualFrame(at: owner.frame + 5)
        var beforeFrame = frame; beforeFrame.player = beforeTransform
        func rendered(_ state: BattleAnimationFrame) throws -> Data {
            let view = HGSSBattleScene(frame:state,sprite:{ _ in nil },bundle:bundle).environment(\.hgssAssetBundle,bundle)
            let cg = try #require(ImageRenderer(content:view).cgImage)
            return try #require(NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]))
        }
        // Committed target NARC height/gender must not move the first copied actor.
        #expect(try rendered(frame) == rendered(beforeFrame))
    }

}
