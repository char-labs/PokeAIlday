import Testing
@testable import PetPresentation

struct HGSSMoveMosaicTracksTests {
    @Test func transform144UsesOriginalSynchronousUpdateAndPersistentRegister() throws {
        let grow = [0, 1, 0, 0], shrink = [1, -1, 15, 15]
        #expect(HGSSMoveMosaicTracks.duration(taskID: 69, args: grow) == 16)
        #expect(HGSSMoveMosaicTracks.sample(taskID: 69, args: grow, at: 0)?.width == 2)
        #expect(HGSSMoveMosaicTracks.sample(taskID: 69, args: grow, at: 14)?.width == 16)
        #expect(HGSSMoveMosaicTracks.sample(taskID: 69, args: grow, at: 15)?.active == false)
        #expect(HGSSMoveMosaicTracks.sample(taskID: 69, args: grow, at: 30)?.width == 16)
        let end = try #require(HGSSMoveMosaicTracks.sample(taskID: 69, args: shrink, at: 15))
        #expect(end.slot == 1 && end.width == 1 && end.height == 1 && end.animationTick == 15)
    }
    @Test func completionChecksEitherDimensionAndZeroStepCannotInventCompletion() {
        #expect(HGSSMoveMosaicTracks.duration(taskID: 69, args: [0, 1, 0, 15]) == 1)
        #expect(HGSSMoveMosaicTracks.duration(taskID: 69, args: [0, 0, 0, 0]) == nil)
    }
}
