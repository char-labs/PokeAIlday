import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveSpiteTracksTests {
    @Test func spite180DistortsOnlyOriginalTargetRowsOnBG2() throws {
        let creation = try #require(HGSSMoveSpiteTracks.sample(taskID: 20, at: 0, targetCenterDS: CGPoint(x: 192, y: 48)))
        // The capture shows the creation frame unshifted (move 180, tick 17).
        #expect(creation.rasterActive && creation.scanlineXDS.allSatisfy { $0 == 0 })
        let frame = try #require(HGSSMoveSpiteTracks.sample(taskID: 20, at: 1, targetCenterDS: CGPoint(x: 192, y: 48)))
        #expect(frame.scanlineXDS.count == 192 && frame.backgroundLayer == 2)
        #expect(frame.scanlineXDS[..<8].allSatisfy { $0 == 0 })
        #expect(frame.scanlineXDS[89...].allSatisfy { $0 == 0 })
        #expect(frame.scanlineXDS[8...88].contains { $0 != 0 })
        #expect(frame.scanlineXDS.allSatisfy { abs($0) <= 5 })
        #expect(frame.paletteBank == 8 && frame.paletteAmount == 8)
    }
    @Test func spiteBlendPreservesFX12EndpointQuantizationAndOriginalCleanupClock() throws {
        func frame(_ age: Int) throws -> HGSSMoveSpiteTracks.Sample { try #require(HGSSMoveSpiteTracks.sample(taskID: 20, at: age, targetCenterDS: CGPoint(x: 192, y: 48))) }
        #expect(try frame(0).alphaA == 0 && frame(0).alphaB == 15)
        #expect(try frame(23).alphaA == 7 && frame(23).alphaB == 8)
        #expect(try frame(57).alphaA == 7 && frame(57).alphaB == 8)
        #expect(try frame(81).alphaA == 0 && frame(81).alphaB == 15)
        #expect(try frame(81).rasterActive && !frame(82).rasterActive)
        #expect(try frame(84).completed)
        #expect(HGSSMoveSpiteTracks.duration(taskID: 20) == 85)
    }
}
