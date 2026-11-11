import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveNightmareTracksTests {
    @Test func originalNightmareAlternatesThinStripsAndExpandsWindowTwiceEachCycle() throws {
        func frame(_ age: Int) throws -> HGSSMoveNightmareTracks.Sample { try #require(HGSSMoveNightmareTracks.sample(taskID: 79, at: age, targetCenterDS: CGPoint(x: 192, y: 48))) }
        #expect(try frame(0).sourceRectDS == nil)
        #expect(try frame(1).sourceRectDS == CGRect(x: 0, y: 76, width: 79, height: 2))
        #expect(try frame(4).sourceRectDS == frame(1).sourceRectDS)
        #expect(try frame(2).windowTop == 87 && frame(2).windowBottom == 89)
        #expect(try frame(3).windowTop == 86 && frame(3).windowBottom == 90)
        #expect(try frame(5).sourceRectDS == CGRect(x: 1, y: 74, width: 79, height: 2))
        #expect(try frame(153).sourceRectDS == CGRect(x: 0, y: 0, width: 79, height: 2))
        #expect(try frame(155).windowTop == 10 && frame(155).windowBottom == 166)
        #expect(try frame(156).sourceRectDS == nil && frame(156).targetAlpha == 8)
        #expect(try frame(157).completed && frame(157).targetAlpha == 31 && !frame(157).windowEnabled)
        #expect(HGSSMoveNightmareTracks.duration(taskID: 79) == 158)
    }
    @Test func hardwareCoordinatesWrapAtEightBits() throws {
        let frame = try #require(HGSSMoveNightmareTracks.sample(taskID: 79, at: 0, targetCenterDS: CGPoint(x: 24, y: 16)))
        #expect(frame.windowLeft == 240 && frame.windowRight == 64)
        #expect(frame.windowTop == frame.windowBottom)
    }
}
