import Foundation
import Testing
@testable import PetPresentation

private final class JohtoMovePlaybackResources: NSObject {}

/// The 32 Johto-stage moves play their own HGSS move script from both sides (plan 2026-12-17-johto-stage2-foundation Task 7).
@MainActor
struct JohtoMovePlaybackTests {
    nonisolated static let moveIDs = [169, 177, 178, 186, 190, 204, 208, 211, 215, 221, 234, 284, 320, 336, 413, 425, 466,
                          117, 149, 167, 217, 237, 251, 311, 369, 166, 220, 273, 373, 375, 377, 379]

    @Test(arguments: moveIDs, [true, false])
    func newMovesPlayTheirOriginalScript(moveID: Int, playerActs: Bool) throws {
        let bundle = Bundle(for: JohtoMovePlaybackResources.self)
        let playback = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID, actorIsPlayer: playerActs, animationVariant: 0, bundle: bundle))
        #expect(playback.script.completed)
    }
}
