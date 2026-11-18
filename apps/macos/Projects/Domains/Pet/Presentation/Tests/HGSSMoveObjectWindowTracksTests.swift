import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveObjectWindowTracksTests {
    @Test func native83ScrollsOriginalBG2ThroughCopyWindowThenFadesAndRestores() throws {
        func frame(_ age: Int) throws -> HGSSMoveObjectWindowTracks.Sample { try #require(HGSSMoveObjectWindowTracks.sample(taskID: 83, args: [3, 0], at: age)) }
        // The reference capture still shows the plain picture on the constructor tick.
        #expect(HGSSMoveObjectWindowTracks.sample(taskID: 83, args: [3, 0], at: 0) == nil)
        let start = try frame(1)
        #expect(start.artworkGroup == 3 && start.scrollDS == CGPoint(x: 0, y: -12))
        #expect(start.alphaA == 12 && start.objectWindowSlot == 1 && start.hiddenSinglesCloneSlot == 2)
        #expect(start.outsidePlanes == 0x3b && start.insideObjectPlanes == 0x36)
        #expect(try frame(23).alphaA == 12)
        #expect(try frame(24).alphaA == 11)
        #expect(try frame(34).backgroundVisible)
        #expect(try frame(35).alphaA == 0 && frame(35).alphaB == 16)
        // The clones leave OAM one tick after BG2 is cleared (move 217 variant 1 capture).
        #expect(try !frame(35).backgroundVisible && !frame(35).clonesHidden)
        #expect(try frame(36).clonesHidden)
        #expect(try !frame(36).windowEnabled && frame(36).scrollDS == .zero)
        #expect(HGSSMoveObjectWindowTracks.duration(taskID: 83, args: [3, 0]) == 38)
    }
    @Test func relatedNativeTasksKeepTheirSourceScrollDirections() {
        #expect(HGSSMoveObjectWindowTracks.sample(taskID: 80, args: [0, 0], at: 1)?.scrollDS.y == 6)
        #expect(HGSSMoveObjectWindowTracks.sample(taskID: 81, args: [1, 0], at: 1)?.scrollDS.y == -6)
        #expect(HGSSMoveObjectWindowTracks.sample(taskID: 82, args: [2, 0], at: 1)?.scrollDS.y == 6)
        #expect(HGSSMoveObjectWindowTracks.sample(taskID: 83, args: [4, 0], at: 1) == nil)
    }
}
