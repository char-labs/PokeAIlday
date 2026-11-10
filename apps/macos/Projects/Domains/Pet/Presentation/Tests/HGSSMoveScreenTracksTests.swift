import Testing
@testable import PetPresentation

struct HGSSMoveScreenTracksTests {
    @Test func brightnessTaskDoesNotSuspendTheMoveScript() {
        let script = HGSSMoveScript(words: [85, 12, 4], commands: [
            .init(offset: 0, opcode: 85, arguments: [12], callback: [], nextOffset: 2),
            .init(offset: 2, opcode: 4, arguments: [], callback: [], nextOffset: 3),
        ], diagnostics: [], targetRange: nil)
        let playback = script.playback(programs: [:])
        #expect(playback.backgrounds.first?.frame == 0)
        #expect(playback.commandFrames[2] == [0])
    }

    @Test func originalPaletteTaskOrderingControlsSwapAndReleaseFrames() {
        #expect(HGSSMoveScreenTracks.palette1Duration(speed: 0, returning: false) == 20)
        #expect(HGSSMoveScreenTracks.palette1Duration(speed: 0, returning: true) == 20)
        #expect(HGSSMoveScreenTracks.palette1SwapFrame(speed: 0, returning: false) == 10)
        #expect(HGSSMoveScreenTracks.palette1(speed: 0, returning: false, at: 1)?.amount == 0)
        #expect(HGSSMoveScreenTracks.palette1(speed: 0, returning: false, at: 2)?.amount == 2)
        #expect(HGSSMoveScreenTracks.palette1(speed: 0, returning: false, at: 9)?.amount == 16)
        #expect(HGSSMoveScreenTracks.palette1(speed: 0, returning: false, at: 10)?.swapped == true)
        #expect(HGSSMoveScreenTracks.palette1(speed: 0, returning: false, at: 11)?.amount == 14)
        #expect(HGSSMoveScreenTracks.palette1(speed: 0, returning: true, at: 10)?.amount == 16)
        #expect(HGSSMoveScreenTracks.palette1(speed: 0, returning: true, at: 11)?.amount == 14)
        #expect(HGSSMoveScreenTracks.palette1Duration(speed: -2, returning: false) == 12)
        #expect(HGSSMoveScreenTracks.palette1Duration(speed: 2, returning: false) == 48)
    }

    @Test func brightnessUsesSourceIntegerFractionAndBothFrameSteps() throws {
        let first = try #require(HGSSMoveScreenTracks.brightness85(argument: 16, at: 0))
        // Two steps on every frame, including the creation frame; the peak is displayed.
        #expect(first.value == 2)
        #expect(HGSSMoveScreenTracks.brightness85(argument: 16, at: 1)?.value == 4)
        #expect(HGSSMoveScreenTracks.brightness85(argument: 16, at: 7)?.value == 16)
        #expect(HGSSMoveScreenTracks.brightness85(argument: 16, at: 8)?.value == 14)
        #expect(HGSSMoveScreenTracks.duration85(argument: 16) == 16)
        #expect(HGSSMoveScreenTracks.brightness85(argument: 16, at: 15)?.completed == true)
        #expect(HGSSMoveScreenTracks.brightness85(argument: 16, at: 16) == nil)
        // Measured on the move 231 capture (count 6).
        #expect((0..<6).map { HGSSMoveScreenTracks.brightness85(argument: 6, at: $0)?.value } == [5, 10, 16, 11, 6, 0])
        #expect((0..<12).map { HGSSMoveScreenTracks.brightness85(argument: 12, at: $0)?.value } == [2, 5, 8, 10, 13, 16, 14, 11, 8, 6, 3, 0])
    }
    @Test func brightnessAffectsOnlySourceSelectedPlanes() throws {
        let sample = try #require(HGSSMoveScreenTracks.brightness85(argument: 4, at: 0))
        #expect(sample.screenMask == 1 && sample.planeMask == 0x3c)
        #expect(!sample.affects(plane: 1)) // BG0:3D Pokémon/particles.
        #expect(!sample.affects(plane: 2)) // BG1.
        #expect(sample.affects(plane: 4) && sample.affects(plane: 8)) // BG2/3.
        #expect(sample.affects(plane: 16) && sample.affects(plane: 32)) // OBJ/backdrop.
    }
    @Test func brightnessByteDurationAndZeroLifecycleAreBounded() {
        #expect(HGSSMoveScreenTracks.duration85(argument: 0) == 2)
        #expect(HGSSMoveScreenTracks.brightness85(argument: 0, at: 1)?.value == 0)
        #expect(HGSSMoveScreenTracks.duration85(argument: 260) == HGSSMoveScreenTracks.duration85(argument: 4))
        for argument in [0, 1, 3, 4, 10, 16, 255] {
            let last = HGSSMoveScreenTracks.duration85(argument: argument) - 1
            #expect(HGSSMoveScreenTracks.brightness85(argument: argument, at: last)?.completed == true)
        }
    }
    @Test func backgroundPackedDeltaChangesFadeSpeedsWithoutChangingAlphaCoefficients() throws {
        let result = try #require(HGSSMoveScreenTracks.background86(args: [52, (128 << 16) | 1, (3 << 16) | 5]))
        #expect(result.resourceID == 52 && result.transitionType == 1 && result.flags == 128)
        #expect(result.initialAlphaA == 0 && result.initialAlphaB == 31)
        #expect(result.fadeInSpeed == 3 && result.fadeOutSpeed == 3)
        #expect(result.goalAlphaA == 29 && result.goalAlphaB == 2)
        let preset = try #require(HGSSMoveScreenTracks.background86(args: [52, 0, (2 << 16) | 6], variables: [5: 2]))
        #expect(preset.initialAlphaA == 7 && preset.initialAlphaB == 15)
        #expect(preset.fadeInSpeed == -2 && preset.fadeOutSpeed == -2)
        let negative = try #require(HGSSMoveScreenTracks.background86(args: [1, 2, (-4 << 16) | 1]))
        #expect(negative.initialAlphaA == 0 && negative.fadeInSpeed == -4)
        #expect(HGSSMoveScreenTracks.background86(args: [1, 9, 0]) == nil)
    }
}
