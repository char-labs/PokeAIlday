import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveBackgroundMotionTests {
    private var catalog: HGSSMoveBackgrounds { .init(version: 1, sourceCommit: "test", resources: [:]) }

    @Test func logicalBlendLayersRetainHardwareBG3IdentityOnReturn() throws {
        let enter = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 16, arguments: [1, 0], variables: [:])
        let exit = HGSSMoveScript.BackgroundEvent(frame: 20, opcode: 18, arguments: [1, 0], variables: [:])
        let entry = try #require(catalog.sample(events: [enter], at: 5, actorIsPlayer: true, targetIsActor: false))
        let returning = try #require(catalog.sample(events: [enter, exit], at: 25, actorIsPlayer: true, targetIsActor: false))
        #expect(entry.foregroundLayer == 3 && entry.underlayLayer == 2)
        #expect(returning.foregroundLayer == 2 && returning.underlayLayer == 3)
    }

    @Test func sourceCompositorAddsChannelsAndSaturatesInsteadOfUsingOpacity() {
        let half = HGSSMoveScreenTracks.AlphaSample(foreground: 8, underlay: 8, complete: false)
        #expect(HGSSMoveScreenTracks.blendRGB555(foreground: 31, underlay: 31 << 10, alpha: half) == (15 | (15 << 10)))
        let full = HGSSMoveScreenTracks.AlphaSample(foreground: 16, underlay: 16, complete: true)
        #expect(HGSSMoveScreenTracks.blendRGB555(foreground: 32767, underlay: 32767, alpha: full) == 32767)
        #expect(HGSSMoveScreenTracks.blendRGB555(foreground: nil, underlay: 123, alpha: half) == 123)
    }

    @Test func alphaTransitionZeroUsesIndependentSourceCoefficientsAndLifecycle() throws {
        let config = try #require(HGSSMoveScreenTracks.background86(args: [1, 0, 0]))
        #expect(HGSSMoveScreenTracks.alpha0(configuration: config, at: 1, returning: false).foreground == 0)
        let first = HGSSMoveScreenTracks.alpha0(configuration: config, at: 2, returning: false)
        #expect(first.foreground == 2 && first.underlay == 16)
        let final = HGSSMoveScreenTracks.alpha0(configuration: config, at: 17, returning: false)
        #expect(final.foreground == 16 && final.underlay == 2 && final.complete)
        let entry = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 16, arguments: [1, 0], variables: [:])
        let exit = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 18, arguments: [1, 0], variables: [:])
        #expect(HGSSMoveBackgrounds.timing(entry, phase: 0) == 18)
        #expect(HGSSMoveBackgrounds.timing(exit, phase: 0) == 20)
        #expect(HGSSMoveBackgrounds.timing(entry, phase: 2) == nil)
    }

    @Test func scrollFlagsUseInitialPositionVelocityAndSourceStop() throws {
        let start = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 16, arguments: [1, (2 << 16) | 2],
            variables: [0: 3, 1: -2, 2: 10, 3: 20])
        let stop = HGSSMoveScript.BackgroundEvent(frame: 4, opcode: 18, arguments: [1, (4 << 16) | 2], variables: [:])
        #expect(catalog.sample(events: [start], at: 1, actorIsPlayer: true, targetIsActor: false)?.scroll == .zero)
        #expect(catalog.sample(events: [start], at: 2, actorIsPlayer: true, targetIsActor: false)?.scroll == CGPoint(x: 26, y: 36))
        let stopped = try #require(catalog.sample(events: [start, stop], at: 8, actorIsPlayer: true, targetIsActor: false))
        #expect(stopped.scroll == CGPoint(x: 38, y: 28))
    }

    @Test func sourceBandFlagsApplyOnlyToFirst128ScanlinesAndCanStop() throws {
        let start = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 86, arguments: [1, (32 << 16) | 2, 0], variables: [:])
        let stop = HGSSMoveScript.BackgroundEvent(frame: 4, opcode: 18, arguments: [1, (64 << 16) | 2], variables: [:])
        let sample = try #require(catalog.sample(events: [start], at: 2, actorIsPlayer: true, targetIsActor: false))
        #expect(sample.scanlineOffsets?[0].x == 64)
        #expect(sample.scanlineOffsets?[128] == .zero)
        #expect(catalog.sample(events: [start, stop], at: 5, actorIsPlayer: true, targetIsActor: false)?.scanlineOffsets == nil)
    }

    @Test func missingPaletteAssetsRemainExplicitForFrozenPalette() {
        let start = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 16, arguments: [52, (128 << 16) | 2], variables: [:])
        let stop = HGSSMoveScript.BackgroundEvent(frame: 4, opcode: 18, arguments: [52, (256 << 16) | 2], variables: [:])
        #expect(catalog.sample(events: [start], at: 2, actorIsPlayer: true, targetIsActor: false)?.diagnostics.isEmpty == false)
        #expect(catalog.sample(events: [start, stop], at: 5, actorIsPlayer: true, targetIsActor: false)?.diagnostics.isEmpty == false)
    }
}
