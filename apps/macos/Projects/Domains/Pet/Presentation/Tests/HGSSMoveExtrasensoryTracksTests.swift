import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveExtrasensoryTracksTests {
    @Test func extrasensory326UsesThreeEighteenCallbackWarpPhases() throws {
        func frame(_ age: Int) throws -> HGSSMoveExtrasensoryTracks.Sample { try #require(HGSSMoveExtrasensoryTracks.sample(taskID: 37, at: age, targetCenterDS: CGPoint(x: 192, y: 64))) }
        // The warp reaches the display one frame after its callback.
        #expect(HGSSMoveExtrasensoryTracks.sample(taskID: 37, at: 0, targetCenterDS: CGPoint(x: 192, y: 64)) == nil)
        let first = try frame(1)
        #expect(first.targetHidden && first.wrapDS == 512)
        #expect(first.scanlineXDS[0..<15].allSatisfy { $0 == 0 })
        #expect(first.scanlineXDS[112...].allSatisfy { $0 == 0 })
        #expect(try frame(1).scanlineXDS != frame(19).scanlineXDS)
        #expect(try frame(19).scanlineXDS != frame(37).scanlineXDS)
        #expect(try frame(55).completed && !frame(55).targetHidden)
        #expect(try frame(55).scanlineXDS.allSatisfy { $0 == 0 })
        #expect(HGSSMoveExtrasensoryTracks.duration(taskID: 37) == 56)
    }
    @Test func clippedTopRowsWrapHBlankWriteAndSubstituteVisibility() throws {
        let frame = try #require(HGSSMoveExtrasensoryTracks.sample(taskID: 37, at: 1, targetCenterDS: CGPoint(x: 192, y: 32), targetUsesSubstitute: true))
        #expect(!frame.targetHidden)
        #expect(frame.scanlineXDS[0] != 0 && frame.scanlineXDS[79] != 0)
        #expect(frame.scanlineXDS[80...].allSatisfy { $0 == 0 })
    }
}
