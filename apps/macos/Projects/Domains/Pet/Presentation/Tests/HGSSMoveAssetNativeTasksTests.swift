import CoreGraphics
import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveAssetNativeTasksTests {
    @Test func native49UsesAssetSlotsAndOriginalSinglesCoordinates() throws {
        let player = HGSSMoveAssetNativeTasks.frames(taskID: 49, args: [], at: 0, attackerIsPlayer: true)
        #expect(player.count == 2)
        #expect(player[0].visible && !player[1].visible)
        #expect(player[0].position == CGPoint(x: 152, y: 286))
        #expect(player[0].sequence == 0 && player[0].bgPriorityOffset == 1)
        let opponent = HGSSMoveAssetNativeTasks.frames(taskID: 49, args: [], at: 0, attackerIsPlayer: false)
        #expect(!opponent[0].visible && opponent[1].visible)
        #expect(opponent[1].position == CGPoint(x: 288, y: 174))
        #expect(opponent[1].sequence == 1 && opponent[1].bgPriorityOffset == nil)
    }
    @Test func native49HasTwoTwelveUpdatePhasesWithFourCallbackPause() {
        func pose(_ age: Int) -> HGSSMoveAssetNativeTasks.SlotPose {
            HGSSMoveAssetNativeTasks.frames(taskID: 49, args: [], at: age, attackerIsPlayer: true)[0]
        }
        #expect(pose(0).scale == CGSize(width: 1, height: 12.0 / 256))
        #expect(pose(0).alphaA == 1 && pose(0).alphaB == 30)
        #expect(pose(12).alphaA == 12 && pose(12).alphaB == 19)
        #expect(pose(12).scale == pose(17).scale)
        #expect(pose(18).scale != pose(17).scale)
        #expect(pose(29).alphaA == 0 && pose(29).alphaB == 31)
        #expect(pose(30).visible && !pose(31).visible)
        #expect(HGSSMoveAssetNativeTasks.duration(taskID: 49, args: []) == 33)
        #expect(HGSSMoveAssetNativeTasks.duration(taskID: 48, args: []) == nil)
    }
}
