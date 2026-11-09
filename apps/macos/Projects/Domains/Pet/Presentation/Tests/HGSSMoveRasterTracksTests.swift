import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveRasterTracksTests {
    @Test func native76RetainsSourceAmplitudePhaseAndLineRange() throws {
        #expect(HGSSMoveRasterTracks.sample(taskID: 76, args: [30], at: 1)?.active == false)
        let first = try #require(HGSSMoveRasterTracks.sample(taskID: 76, args: [30], at: 2))
        #expect(first.layer == 3 && first.active)
        #expect(first.offsets[0] == .zero)
        #expect(first.offsets[49].x == 64) // Nitro sine quantisation reaches4096 near90°.
        #expect(first.offsets[145].x == -64)
        #expect(first.offsets[161] == .zero)
        let next = try #require(HGSSMoveRasterTracks.sample(taskID: 76, args: [30], at: 3))
        #expect(next.offsets[0] == .zero)
        #expect(next.offsets[1] == first.offsets[3])
        #expect(HGSSMoveRasterTracks.duration(taskID: 76, args: [30]) == 31)
        #expect(HGSSMoveRasterTracks.sample(taskID: 76, args: [30], at: 30)?.active == false)
        #expect(HGSSMoveRasterTracks.sample(taskID: 76, args: [30], at: 31) == nil)
    }
    @Test func sourceBandsUseEightScanlineGroupsAndStopAt128() {
        let a = HGSSMoveRasterTracks.bands(at: 0, mirrored: false)
        let b = HGSSMoveRasterTracks.bands(at: 1, mirrored: true)
        #expect(a[0].x == 64 && a[7].x == 64 && a[8].x == 56)
        #expect(a[56].x == 8 && a[64].x == 8 && a[127].x == 64)
        #expect(a[128] == .zero && a[191] == .zero)
        #expect(b[0].x == -128)
    }
}
