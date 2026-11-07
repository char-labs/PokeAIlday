import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveExtrasensoryTracksTests {
    @Test func extrasensory326UsesThreeEighteenCallbackWarpPhases() throws {
        func frame(_ age: Int) throws -> HGSSMoveExtrasensoryTracks.Sample { try #require(HGSSMoveExtrasensoryTracks.sample(taskID: 37, at: age, targetCenterDS: CGPoint(x: 192, y: 64))) }
        let first = try frame(0)
        #expect(first.targetHidden && first.wrapDS == 512)
        #expect(first.scanlineXDS[0..<15].allSatisfy { $0 == 0 })
        #expect(first.scanlineXDS[112...].allSatisfy { $0 == 0 })
        #expect(try frame(0).scanlineXDS != frame(18).scanlineXDS)
        #expect(try frame(18).scanlineXDS != frame(36).scanlineXDS)
        #expect(try frame(54).completed && !frame(54).targetHidden)
        #expect(try frame(54).scanlineXDS.allSatisfy { $0 == 0 })
        #expect(HGSSMoveExtrasensoryTracks.duration(taskID: 37) == 55)
    }
    @Test func clippedTopRowsWrapHBlankWriteAndSubstituteVisibility() throws {
        let frame = try #require(HGSSMoveExtrasensoryTracks.sample(taskID: 37, at: 0, targetCenterDS: CGPoint(x: 192, y: 32), targetUsesSubstitute: true))
        #expect(!frame.targetHidden)
        #expect(frame.scanlineXDS[191] != 0)
    }
}
