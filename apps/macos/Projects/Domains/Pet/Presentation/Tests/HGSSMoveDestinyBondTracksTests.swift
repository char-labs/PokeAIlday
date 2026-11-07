import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveDestinyBondTracksTests {
    @Test func destinyBond262UsesActorCopyThenTargetCopyWithOriginalAffinePivot() throws {
        func frame(_ age: Int) throws -> [HGSSMoveDestinyBondTracks.SlotPose] { try #require(HGSSMoveDestinyBondTracks.frames(taskID: 32, at: age, actorFootDistanceDS: 22, actorShadowHeightDS: 0)) }
        #expect(try frame(8).allSatisfy { !$0.visible })
        #expect(try frame(9)[0].visible && frame(9)[0].paletteBlackAmount == 8)
        let stretched = try #require(frame(16).first)
        #expect(Int(stretched.scale.height * 256) == 480)
        #expect(try !frame(21)[0].visible)
        #expect(try frame(24)[1].visible && frame(24)[1].offsetDS.y == -8)
        #expect(try frame(24)[1].pivotDS == CGPoint(x: 0, y: 40))
        #expect(try frame(31)[1].offsetDS.y == -64)
        #expect(try Int(frame(39)[1].scale.width * 256) == 256)
        #expect(try frame(48)[1].alphaA == 0 && frame(48)[1].alphaB == 16)
        #expect(try !frame(49)[2].visible && !frame(49)[3].visible)
        #expect(HGSSMoveDestinyBondTracks.duration(taskID: 32) == 51)
    }
}
