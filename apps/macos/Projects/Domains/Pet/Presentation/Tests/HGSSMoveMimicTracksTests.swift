import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveMimicTracksTests {
    @Test func mimic102ShrinksFirstCopyAtNativeFootAndKeepsOtherCopyPoses() throws {
        let poses = try #require(HGSSMoveMimicTracks.frames(taskID: 58, at: 1, attackerIsPlayer: true, targetFootDistanceDS: 18, targetShadowHeightDS: -1))
        #expect(poses.count == 3 && poses[0].scale?.width == poses[0].scale?.height)
        let height = try #require(poses[0].scale?.height)
        #expect(Int(height * 256) == 235)
        #expect(poses[0].yOffsetDS == 0)
        #expect(poses[1].scale == nil && poses[2].yOffsetDS == nil)
        #expect(poses.map(\.drawPriority) == [60, 70, 50])
        #expect(poses.allSatisfy { $0.animationTick == 1 })
    }
    @Test func cleanupPreservesOriginalSlot2AndFacingPriorities() throws {
        let last = try #require(HGSSMoveMimicTracks.frames(taskID: 58, at: 10, attackerIsPlayer: false, targetFootDistanceDS: 22, targetShadowHeightDS: 0))
        #expect(last.allSatisfy { $0.visible == nil } && last[0].animationTick == 10)
        let poses = try #require(HGSSMoveMimicTracks.frames(taskID: 58, at: 11, attackerIsPlayer: false, targetFootDistanceDS: 22, targetShadowHeightDS: 0))
        #expect(poses[0].visible == false && poses[1].visible == false && poses[2].visible == nil)
        #expect(poses.map(\.drawPriority) == [60, 70, 50])
        #expect(poses[0].animationTick == 10)
        #expect(HGSSMoveMimicTracks.duration(taskID: 58) == 11)
        #expect(HGSSMoveMimicTracks.frames(taskID: 58, at: 0, attackerIsPlayer: true, targetFootDistanceDS: nil, targetShadowHeightDS: 0) == nil)
    }
}
