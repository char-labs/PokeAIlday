import Testing
@testable import PetPresentation

struct HGSSMoveHyperVoiceTracksTests {
    @Test func hyperVoiceDistortsBattlefieldThroughRawWindowMasksAndReversesCloneAlpha() throws {
        func frame(_ age: Int) throws -> HGSSMoveHyperVoiceTracks.Sample { try #require(HGSSMoveHyperVoiceTracks.sample(taskID: 55, at: age)) }
        #expect(try frame(0).alphaA == 16 && frame(0).alphaB == 0 && !frame(0).windowEnabled)
        #expect(try frame(15).alphaA == 2 && frame(15).alphaB == 16)
        #expect(try !frame(17).rasterActive && frame(18).rasterActive)
        #expect(try frame(135).rasterActive && !frame(136).rasterActive)
        #expect(try frame(152).alphaA == 16 && frame(152).alphaB == 2)
        #expect(try frame(153).actorHidden && !frame(154).actorHidden)
        #expect(try frame(153).windowEnabled && !frame(154).windowEnabled)
        #expect(try frame(0).outsidePlanes == 0x1b && frame(0).insideObjectPlanes == 0x17)
        #expect(try frame(0).backgroundPriority == 3 && frame(0).copiesNormalBattlefield)
        #expect(HGSSMoveHyperVoiceTracks.duration(taskID: 55) == 155)
    }
}
