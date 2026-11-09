import Testing
@testable import PetPresentation

struct HGSSMoveIrisTracksTests {
    @Test func fakeOutUsesWindowGeometryAndMainBGPaletteInsteadOfFullScreenFlash() throws {
        func frame(_ age: Int) throws -> HGSSMoveIrisTracks.Sample { try #require(HGSSMoveIrisTracks.sample(taskID: 41, at: age)) }
        #expect(try frame(0).left == 0 && frame(0).right == 255)
        #expect(try frame(8).paletteAmount == 0)
        #expect(try frame(9).left == 16 && frame(9).right == 239)
        #expect(try frame(16).left == 127 && frame(16).right == 128)
        #expect(try frame(16).paletteAmount == 14 && frame(17).paletteAmount == 16)
        #expect(try frame(17).windowEnabled && !frame(18).windowEnabled)
        #expect(try frame(19).paletteAmount == 16 && frame(20).paletteAmount == 14)
        #expect(try frame(27).paletteAmount == 0)
        #expect(try frame(28).completed)
        #expect(try frame(0).palettePlanes == 0x0e && frame(0).outsidePlanes == 0x37)
        #expect(HGSSMoveIrisTracks.duration(taskID: 41) == 29)
    }
}
