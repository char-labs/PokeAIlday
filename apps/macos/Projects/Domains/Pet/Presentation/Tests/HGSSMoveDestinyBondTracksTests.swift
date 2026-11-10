import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveDestinyBondTracksTests {
    @Test func destinyBond262UsesActorCopyThenTargetCopyWithOriginalAffinePivot() throws {
        func frame(_ age: Int) throws -> [HGSSMoveDestinyBondTracks.SlotPose] { try #require(HGSSMoveDestinyBondTracks.frames(taskID: 32, at: age, actorFootDistanceDS: 22, actorShadowHeightDS: 0)) }
        #expect(try frame(8).allSatisfy { !$0.visible })
        #expect(try !frame(9)[0].visible && frame(10)[0].visible && frame(10)[0].paletteBlackAmount == 8)
        let stretched = try #require(frame(17).first)
        #expect(Int(stretched.scale.height * 256) == 480)
        #expect(try frame(21)[0].visible && !frame(22)[0].visible)
        #expect(try !frame(24)[1].visible && frame(25)[1].visible && frame(25)[1].offsetDS.y == -56)
        #expect(try frame(24)[1].pivotDS == CGPoint(x: 0, y: 40))
        #expect(try frame(32)[1].offsetDS.y == 0)
        #expect(try Int(frame(40)[1].scale.width * 256) == 256)
        #expect(try frame(49)[1].alphaA == 0 && frame(49)[1].alphaB == 16)
        #expect(try !frame(49)[2].visible && !frame(49)[3].visible)
        #expect(HGSSMoveDestinyBondTracks.duration(taskID: 32) == 51)
    }
}
