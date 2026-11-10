import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveForesightTracksTests {
    @Test func sourceSixSegmentsWaitFiveCallbacksThenAdvanceEightUpdates() throws {
        #expect(HGSSMoveForesightTracks.frame(at: 4)?.offset == .zero)
        #expect(HGSSMoveForesightTracks.frame(at: 5)?.offset == CGPoint(x: 10, y: 10))
        #expect(HGSSMoveForesightTracks.frame(at: 12)?.offset == CGPoint(x: 80, y: 80))
        #expect(HGSSMoveForesightTracks.frame(at: 18)?.offset == CGPoint(x: 80, y: 80))
        #expect(HGSSMoveForesightTracks.frame(at: 26)?.offset == CGPoint(x: 80, y: -80))
        #expect(HGSSMoveForesightTracks.frame(at: 82)?.offset == CGPoint(x: 0, y: 0))
    }
    @Test func sourceWhitePaletteEndpointsAreSeparateFromIndependentObjectBlend() throws {
        #expect(HGSSMoveForesightTracks.frame(at: 83)?.targetWhite == 0)
        #expect(HGSSMoveForesightTracks.frame(at: 85)?.targetWhite == 1)
        #expect(HGSSMoveForesightTracks.frame(at: 93)?.targetWhite == 9)
        #expect(HGSSMoveForesightTracks.frame(at: 94)?.targetWhite == 10)
        #expect(HGSSMoveForesightTracks.frame(at: 96)?.targetWhite == 9)
        #expect(HGSSMoveForesightTracks.frame(at: 105)?.targetWhite == 0)
        let end = try #require(HGSSMoveForesightTracks.frame(at: 100))
        #expect(!end.spriteVisible && end.alphaA == 0 && end.alphaB == 16)
        #expect(HGSSMoveForesightTracks.frame(at: 107) == nil)
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 8, arguments: [], duration: 107, sprite: true)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 94).targetTint?.amount == 10.0 / 16)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 105).targetTint == nil)
    }
}
