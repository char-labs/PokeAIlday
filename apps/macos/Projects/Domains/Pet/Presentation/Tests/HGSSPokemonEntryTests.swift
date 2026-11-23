import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class EntryTestResources: NSObject {}

@MainActor
struct HGSSPokemonEntryTests {
    private var bundle: Bundle { Bundle(for: EntryTestResources.self) }

    @Test func all151SpeciesHaveFiniteFrontBackTracksThatRestoreBasePose() throws {
        let catalog = try #require(HGSSPokemonEntry.load(bundle: bundle))
        #expect(catalog.records.count == 151)
        for dex in 1...151 {
            let record = try #require(catalog.records[String(dex)])
            for animation in [record.front, record.back] {
                #expect(animation.duration > 0 && animation.duration < 4096)
                #expect(animation.sample(at: nil) == .init())
                #expect(animation.sample(at: -1) == .init())
                #expect(animation.sample(at: animation.duration) == .init())
                #expect(animation.sample(at: animation.duration + 600) == .init())
                #expect(animation.motion.last?.prefix(6) == [0, 0, 0, 0, 256, 256])
                for name in animation.sheets.values {
                    let url = try #require(bundle.url(forResource: name, withExtension: "png"))
                    let image = try #require(NSImage(contentsOf: url))
                    #expect(image.size == NSSize(width: 160, height: 80))
                }
            }
        }
    }

    @Test func mewtwoUsesBothOriginalPosesAndCompletesMotionBeforeSceneEnds() throws {
        let catalog = try #require(HGSSPokemonEntry.load(bundle: bundle))
        let player = GamePokemon(species: "Bulbasaur"), foe = GamePokemon(species: "Mewtwo")
        let animation = try #require(catalog.animation(name: "Mewtwo", back: false))
        #expect(Set(animation.poses.map { $0[0] }) == [0, 1])
        #expect(animation.motion.contains { $0[0] != 0 || $0[1] != 0 || $0[4] != 256 || $0[5] != 256 })
        let timeline = BattleEntranceTimeline(player: player, opponent: foe, reducedMotion: false, entryCatalog: catalog)
        #expect(timeline.totalFrames >= BattleEntranceTimeline.arrival + animation.duration)
        let final = timeline.frame(at: timeline.totalFrames)
        #expect(animation.sample(at: final.opponentEntryTick) == .init())
        let pose1Tick = try #require(animation.poses.firstIndex { $0[0] == 1 })
        let base = try #require(HGSSPokemonEntry.image(pokemon: foe, back: false, tick: nil, bundle: bundle))
        let alternate = try #require(HGSSPokemonEntry.image(pokemon: foe, back: false, tick: pose1Tick, bundle: bundle))
        #expect(base.tiffRepresentation != alternate.tiffRepresentation)
        #expect(HGSSPokemonEntry.image(pokemon: foe, back: false, tick: animation.duration, bundle: bundle)?.tiffRepresentation == base.tiffRepresentation)
    }

    @Test func explicitEntryClockBelongsOnlyToIncomingSideAndReducedMotionStaysStill() throws {
        let catalog = try #require(HGSSPokemonEntry.load(bundle: bundle))
        let player = GamePokemon(species: "Charizard"), foe = GamePokemon(species: "Mewtwo")
        for side in [true, false] {
            let incoming = side ? player : foe
            let duration = catalog.duration(pokemon: incoming, back: side)
            let timeline = HGSSSwitchTimeline(transition: .init(kind: .sendOut, isPlayer: side), entryDuration: duration)
            #expect(timeline.duration >= 64 + duration)
            let moving = timeline.frame(player: player, opponent: foe, message: "", at: 65)
            #expect((side ? moving.playerEntryTick : moving.opponentEntryTick) == 1)
            #expect((side ? moving.opponentEntryTick : moving.playerEntryTick) == nil)
            let reduced = HGSSSwitchTimeline(transition: .init(kind: .sendOut, isPlayer: side), reducedMotion: true, entryDuration: duration)
            for tick in 0...reduced.duration {
                let frame = reduced.frame(player: player, opponent: foe, message: "", at: tick)
                #expect(frame.playerEntryTick == nil && frame.opponentEntryTick == nil)
            }
        }
        let idle = BattleAnimationFrame(player: player, opponent: foe)
        #expect(idle.playerEntryTick == nil && idle.opponentEntryTick == nil)
        let reduced = BattleEntranceTimeline(player: player, opponent: foe, reducedMotion: true, entryCatalog: catalog)
        #expect(reduced.totalFrames == BattleEntranceTimeline.reducedAnnouncement + BattleEntranceTimeline.reducedSendOut)
        #expect(reduced.frame(at: 8).opponentEntryTick == nil && reduced.frame(at: reduced.totalFrames).playerEntryTick == nil)
    }

    @Test func sourceDerivedEntryFramesRenderAtNativeScale() throws {
        let catalog = try #require(HGSSPokemonEntry.load(bundle: bundle))
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/pokemon-entry")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for species in ["Mewtwo", "Bulbasaur", "Charizard", "Magikarp", "Ditto"] {
            let player = GamePokemon(species: species), foe = GamePokemon(species: species)
            let timeline = BattleEntranceTimeline(player: player, opponent: foe, reducedMotion: false, entryCatalog: catalog)
            for tick in [24, 36, 54, timeline.totalFrames] {
                let frame = timeline.frame(at: tick)
                let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle))
                let image = try #require(renderer.cgImage)
                #expect(image.width == 512 && image.height == 384)
                try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    .write(to: folder.appendingPathComponent("\(species)-\(tick).png"))
            }
        }
    }
}
