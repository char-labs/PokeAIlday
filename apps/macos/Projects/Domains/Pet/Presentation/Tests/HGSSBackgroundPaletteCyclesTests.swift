import AppKit
import Testing
@testable import PetPresentation

private final class BackgroundPaletteResources: NSObject {}

@MainActor
struct HGSSBackgroundPaletteCyclesTests {
    @Test func everyOriginalControllerAndIndexImageLoads() throws {
        let bundle = Bundle(for: BackgroundPaletteResources.self)
        let catalog = try #require(HGSSBackgroundPaletteCycles.load(bundle: bundle))
        #expect(catalog.cycles.count == 19)
        #expect(catalog.cycles["5"]?.controllerID == 0)
        #expect(catalog.cycles["5"]?.paletteID == 1)
        for cycle in catalog.cycles.values {
            #expect(cycle.sequence.count == cycle.durations.count)
            #expect(cycle.palettes.allSatisfy { $0.count == 16 })
            #expect(cycle.indexImages.count == 3)
            for name in cycle.indexImages {
                #expect(HGSSBackgroundImageCache.shared.image(name: name, bundle: bundle) != nil)
            }
        }
    }
    @Test func sourceClockLoadsImmediatelyThenWaitsForNextSequenceDuration() {
        let cycle = HGSSBackgroundPaletteCycles.Cycle(controllerID: 0, paletteID: 1,
            sequence: [0, 1, 2], durations: [50, 3, 5], palettes: [[0], [1], [2]], indexImages: [])
        #expect(cycle.palette(at: 0) == nil)
        #expect(cycle.palette(at: 1) == [0] && cycle.palette(at: 2) == [0])
        #expect(cycle.palette(at: 3) == [1] && cycle.palette(at: 6) == [1])
        #expect(cycle.palette(at: 7) == [2] && cycle.palette(at: 55) == [2])
        #expect(cycle.palette(at: 56) == [0])
    }
    @Test func psychicControllerCyclesBackwardEachCallback() throws {
        let bundle = Bundle(for: BackgroundPaletteResources.self)
        let catalog = try #require(HGSSBackgroundPaletteCycles.load(bundle: bundle))
        let psychic = try #require(catalog.cycles["52"])
        #expect(psychic.controllerID == 8 && psychic.sequence == [6, 5, 4, 3, 2, 1, 0])
        #expect(psychic.palette(at: 1) == psychic.palettes[6])
        #expect(psychic.palette(at: 2) == psychic.palettes[5])
        #expect(psychic.palette(at: 8) == psychic.palettes[6])
    }
    @Test func sourceStopFreezesLastPaletteWithoutInventingResetColours() throws {
        let bundle = Bundle(for: BackgroundPaletteResources.self)
        let cycleCatalog = try #require(HGSSBackgroundPaletteCycles.load(bundle: bundle))
        var catalog = try #require(HGSSMoveBackgrounds.load(bundle: bundle))
        catalog.paletteCatalog = cycleCatalog
        let start = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 16, arguments: [52, (128 << 16) | 2], variables: [:])
        let stop = HGSSMoveScript.BackgroundEvent(frame: 4, opcode: 18, arguments: [52, (256 << 16) | 2], variables: [:])
        // Include the ordinary load before flag-only start (type2 never loads a BG).
        let load = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 21, arguments: [52], variables: [:])
        let before = try #require(catalog.sample(events: [load, start, stop], at: 4, actorIsPlayer: true, targetIsActor: false))
        let after = try #require(catalog.sample(events: [load, start, stop], at: 20, actorIsPlayer: true, targetIsActor: false))
        #expect(before.paletteOverride != nil && before.paletteOverride == after.paletteOverride)
        #expect(after.paletteIndexImage == "bg-indices-52-0")
        #expect(after.diagnostics.isEmpty)
    }
}
