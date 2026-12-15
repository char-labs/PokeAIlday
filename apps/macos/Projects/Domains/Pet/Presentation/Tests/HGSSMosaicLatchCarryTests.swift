import AppKit
import Foundation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class MosaicResources: NSObject {}

/// The mosaic latch carries on from the previous tick; playing the ticks in order must give the same
/// latch as replaying each tick from the first mosaic tick.
@MainActor
struct HGSSMosaicLatchCarryTests {
    @Test func carriedLatchMatchesAReplayFromTheStart() throws {
        let bundle = Bundle(for: MosaicResources.self)
        // The Transform setup of HGSSClonePictureSnapshotTests: the copies switch from the old to the target art.
        var player = GamePokemon(species: "Charizard", level: 42, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!)
        let opponent = GamePokemon(species: "Venusaur", level: 100, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!)
        player.beginTemporaryBattleForm(copyAllMoves: true)
        player.battleSpeciesName = opponent.name; player.battleGender = opponent.gender
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 144, actorIsPlayer: true, particleSeed: 7, bundle: bundle))
        #expect(receipt.script.tasks.contains { !$0.sprite && $0.id == 69 }, "Transform no longer uses the OBJ mosaic task")
        func latch(_ tick: Int) -> HGSSSpritePlaneCompositor.MosaicLatch? {
            var frame = BattleAnimationFrame(player: player, opponent: opponent)
            frame.originalMoveID = 144; frame.originalPlayerActs = true; frame.originalFrame = tick
            frame.originalVisuals = receipt.visualFrame(at: tick)
            return HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).mosaicLatch
        }
        let mosaicStart = try #require(receipt.script.tasks.filter { !$0.sprite && $0.id == 69 }.map(\.frame).min())
        let ticks = Array(mosaicStart + 1..<receipt.duration)
        #expect(ticks.count > 2)
        let inOrder = ticks.map(latch)
        #expect(inOrder.allSatisfy { $0 != nil })
        #expect(zip(inOrder, inOrder.dropFirst()).contains { $0 != $1 }, "the latch never changes, so this test cannot see a wrong carry")
        // Going backwards, every tick is behind the cached one and replays from the first mosaic tick.
        let replayed = Array(ticks.reversed().map(latch).reversed())
        let differing = ticks.indices.filter { inOrder[$0] != replayed[$0] }.map { ticks[$0] }
        #expect(differing.isEmpty, "ticks with a different latch: \(differing)")
    }
}
