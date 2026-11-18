import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveCropTracksTests {
    @Test func dig91SinksAtTenCallbackIntervalsThenRestoresCropMode() throws {
        let args = [2, 0, 0, 8, 10]
        #expect(HGSSMoveCropTracks.duration(taskID: 67, args: args, sourceFootDistanceDS: 22) == 81)
        let before = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 9, sourceFootDistanceDS: 22))
        #expect(before.sourceRectDS == CGRect(x: 0, y: 0, width: 80, height: 62))
        let first = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 10, sourceFootDistanceDS: 22))
        #expect(first.bodyYOffsetDS == 8 && first.sourceRectDS?.height == 54 && first.hidesShadow)
        let last = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 79, sourceFootDistanceDS: 22))
        #expect(last.bodyYOffsetDS == 56 && last.sourceRectDS?.height == 6)
        let cleanup = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 81, sourceFootDistanceDS: 22))
        #expect(!cleanup.active && cleanup.sourceRectDS == nil && cleanup.restoresAffine)
    }
    @Test func dig91EmergesAtTwoCallbackIntervalsAndUsesOriginalAlignment() throws {
        let args = [2, 0, 0, -8, 2]
        let start = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 0, sourceFootDistanceDS: 22))
        #expect(start.bodyYOffsetDS == 62 && start.sourceRectDS?.height == 0)
        // Like the sink, each rise step shows one tick after the callback count (move 91 variant 1 capture).
        let held = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 1, sourceFootDistanceDS: 22))
        #expect(held.bodyYOffsetDS == 62 && held.sourceRectDS?.height == 0)
        let first = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 2, sourceFootDistanceDS: 22))
        #expect(first.bodyYOffsetDS == 54 && first.sourceRectDS?.height == 8)
        #expect(HGSSMoveCropTracks.duration(taskID: 67, args: args, sourceFootDistanceDS: 22) == 17)
        #expect(HGSSMoveCropTracks.sample(taskID: 67, args: args, at: 0, sourceFootDistanceDS: nil) == nil)
    }
    @Test func alternateModeChangesTextureRectWithoutMovingBody() throws {
        let frame = try #require(HGSSMoveCropTracks.sample(taskID: 67, args: [8, 0, 0, 8, 1, 1], at: 0, sourceFootDistanceDS: 22))
        #expect(frame.selector == 8 && frame.bodyYOffsetDS == 0)
        #expect(frame.sourceRectDS == CGRect(x: 0, y: 54, width: 80, height: 8))
    }
}
