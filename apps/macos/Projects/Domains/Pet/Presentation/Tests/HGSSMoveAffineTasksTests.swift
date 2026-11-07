import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveAffineTasksTests {
    @Test func splashReplaysThreeSourceSquashStretchCycles() throws {
        #expect(HGSSMoveAffineTasks.duration(id: 19, args: []) == 66)
        let first = try #require(HGSSMoveAffineTasks.sample(id: 19, args: [], at: 0))
        let squash = try #require(HGSSMoveAffineTasks.sample(id: 19, args: [], at: 5))
        let stretch = try #require(HGSSMoveAffineTasks.sample(id: 19, args: [], at: 12))
        #expect(first.scale == CGSize(width: 1, height: 1))
        #expect(squash.scale.width > 1 && squash.scale.height < 1)
        #expect(squash.yOffset == 15) // Originalfx12 truncation, not a rounded16.
        #expect(stretch.scale.height > 1)
        #expect(HGSSMoveAffineTasks.sample(id: 19, args: [], at: 27)?.scale == squash.scale)
        #expect(HGSSMoveAffineTasks.sample(id: 19, args: [], at: 49)?.scale == squash.scale)
        #expect(HGSSMoveAffineTasks.sample(id: 19, args: [], at: 65)?.scale == first.scale)
        #expect(HGSSMoveAffineTasks.sample(id: 19, args: [], at: 66) == nil)
    }

    @Test func affineUsesSourceFirstUpdateAndPackedDurations() throws {
        let args = [258, 100, 120, 100, 80, 100, 1, 327685]
        let first = try #require(HGSSMoveAffineTasks.sample(id: 42, args: args, at: 0))
        #expect(first.scale.width == first.scale.height)
        #expect(first.scale.width == 266.0 / 256)
        #expect(first.anchorsFeet == false)
        let second = try #require(HGSSMoveAffineTasks.sample(id: 42, args: args, at: 1))
        #expect(second.scale.width > 1 && second.scale.height < 1)
        #expect(second.anchorsFeet)
        let duration = try #require(HGSSMoveAffineTasks.duration(id: 42, args: args))
        #expect(duration == 13)
        #expect(HGSSMoveAffineTasks.sample(id: 42, args: args, at: duration - 1)?.scale == CGSize(width: 1, height: 1))
        #expect(HGSSMoveAffineTasks.sample(id: 42, args: args, at: duration) == nil)
    }

    @Test func affineHonorsPackedHoldAndRepeats() throws {
        let once = [264, 100, 70, 100, 100, 100, 1, 327685]
        var held = once; held[6] = (20 << 16) | 1
        var twice = once; twice[6] = 2
        #expect(HGSSMoveAffineTasks.duration(id: 42, args: held) == HGSSMoveAffineTasks.duration(id: 42, args: once)! + 20)
        #expect(HGSSMoveAffineTasks.duration(id: 42, args: twice) == 25)
        #expect(HGSSMoveAffineTasks.duration(id: 42, args: [1]) == nil)
    }

    @Test func vanishIsSynchronousAndDoesNotInventAnAnimationClock() {
        #expect(HGSSMoveAffineTasks.duration(id: 40, args: [2, 1]) == 0)
        #expect(HGSSMoveAffineTasks.sample(id: 40, args: [2, 1], at: 100)?.hidden == true)
        #expect(HGSSMoveAffineTasks.sample(id: 40, args: [8, 0], at: 0)?.hidden == false)
        #expect(HGSSMoveAffineTasks.sample(id: 40, args: [8, 0], at: 0)?.selector == 8)
    }
}
