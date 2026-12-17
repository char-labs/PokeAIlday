import AppKit
import CoreText
import ImageIO
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class HGSSBattleFixtureResources: NSObject {}

@MainActor
@Suite(.serialized)
struct HGSSBattleReproductionTests {
    private func resources() throws -> Bundle {
        let bundle = Bundle(for: HGSSBattleFixtureResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }

    private func participants() throws -> (GamePokemon, GamePokemon) {
        var player = try HGSSBattleFixture.pokemon("Charizard", level: 42, moves: ["Flamethrower", "Wing Attack", "Slash", "Dragon Rage"])
        player.progression = PetProgression(profile: PetProfile(speciesName: "Charizard", level: 42, experience: 4258))
        player.hp = 64
        player.moves[0].pp = 8
        player.moves[1].pp = 22
        player.moves[2].pp = 0
        return (player, try HGSSBattleFixture.pokemon("Blastoise", level: 34, moves: ["Water Gun"]))
    }

    private func screen(_ frame: BattleAnimationFrame, bundle: Bundle,
                        controls: HGSSBattleCommandScreen.Mode = .main, mode: HGSSBattleMode = .wild) -> some View {
        VStack(spacing: 0) {
            HGSSBattleScene(frame: frame, sprite: { _ in nil }, mode: mode, partyCount: 6, bundle: bundle)
            HGSSBattleCommandScreen(mode: controls, moves: frame.player.moves, partyCount: 6,
                opponentPartyCount: mode == .wild ? nil : 3, canRun: mode == .wild)
        }
        .frame(width: 512, height: 768)
        .environment(\.colorScheme, .light)
        .environment(\.hgssAssetBundle, bundle)
    }

    @Test func koreanAndEnglishHUDsRenderLongNamesAtShippingSize() throws {
        let bundle = try resources()
        for language in ["ko", "en"] {
            for species in ["Bulbasaur", "Victreebel", "Aerodactyl", "Nidoran♀"] {
                let pokemon = GamePokemon(species: species, level: 100)
                let image = try capture(HGSSBattleHUD(pokemon: pokemon, isPlayer: true, languageOverride: AppLanguage(rawValue: language)).environment(\.hgssAssetBundle, bundle))
                #expect(image.width == 256 && image.height == 96)
                try write(image, name: "battle-hud-\(language)-\(species)")
                let opponent = try capture(HGSSBattleHUD(pokemon: pokemon, isPlayer: false, languageOverride: AppLanguage(rawValue: language)).environment(\.hgssAssetBundle, bundle))
                #expect(opponent.width == 256 && opponent.height == 64)
                try write(opponent, name: "battle-hud-opponent-\(language)-\(species)")
            }
        }
    }

    @Test func shinyWildEntranceKeepsTheOriginalLineAndHPBox() throws {
        let bundle = try resources()
        let (player, regular) = try participants()
        var data = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(regular)) as? [String: Any])
        data["shiny"] = true
        let shiny = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: data))
        try L10n.with(.korean) {
            for reduced in [false, true] {
                let entrance = BattleEntranceTimeline(player: player, opponent: shiny, reducedMotion: reduced)
                let announced = reduced ? 0 : BattleEntranceTimeline.arrival + BattleEntranceTimeline.opponentHUDStart + BattleEntranceTimeline.hudDuration
                // msg_0197_00965 is the same line for a shiny Pokémon.
                #expect(entrance.frame(at: announced).message == "야생 거북왕이 나타났다!")
            }
            let regularHUD = try capture(HGSSBattleHUD(pokemon: regular, isPlayer: false).environment(\.hgssAssetBundle, bundle))
            let shinyHUD = try capture(HGSSBattleHUD(pokemon: shiny, isPlayer: false).environment(\.hgssAssetBundle, bundle))
            #expect(shinyHUD.width == 256 && shinyHUD.height == 64)
            // battle_hp_bar.c draws no shiny mark: the HP box is the same.
            #expect(regularHUD.dataProvider?.data == shinyHUD.dataProvider?.data)
            try write(shinyHUD, name: "battle-hud-shiny")
        }
    }

    private func shinyCopy(_ pokemon: GamePokemon) throws -> GamePokemon {
        var data = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pokemon)) as? [String: Any])
        data["shiny"] = true
        return try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: data))
    }

    /// Shiny art is the same characters with the shiny palette, on both sides and every species with art.
    @Test func shinyPokemonDrawWithTheShinyPaletteOnBothSides() throws {
        let bundle = try resources()
        for species in KantoSpecies.catalog.map(\.name) {
            for back in [false, true] {
                let regular = try #require(HGSSBattleSpriteStore.image(name: species, back: back, bundle: bundle), "\(species)")
                let shiny = try #require(HGSSBattleSpriteStore.image(name: species, back: back, shiny: true, bundle: bundle), "\(species)")
                let a = try #require(regular.cgImage(forProposedRect: nil, context: nil, hints: nil))
                let b = try #require(shiny.cgImage(forProposedRect: nil, context: nil, hints: nil))
                #expect(a.width == b.width && a.height == b.height)
                // Magikarp-like palettes can share colours, but no species keeps every colour.
                #expect(a.dataProvider?.data != b.dataProvider?.data, "\(species) back: \(back)")
            }
        }
        let (player, regular) = try participants()
        let shiny = try shinyCopy(regular)
        let entry = HGSSPokemonEntry.image(pokemon: shiny, back: false, tick: nil, bundle: bundle)
        // The fixture's gender comes from its random id; a female Blastoise uses the female sheet.
        #expect(entry === HGSSPokemonEntry.image(name: shiny.battleAppearanceName, back: false,
                                                 female: shiny.battleAppearanceGender == .female, shiny: true, bundle: bundle))
        let plain = try capture(screen(LocalBattleIdlePresentation.frame(player: player, opponent: regular), bundle: bundle))
        let sparkling = try capture(screen(LocalBattleIdlePresentation.frame(player: player, opponent: shiny), bundle: bundle))
        #expect(plain.dataProvider?.data != sparkling.dataProvider?.data)
        try write(sparkling, name: "battle-shiny-opponent")
    }

    /// `ov12_0225B494`: after the cry and entry animation, a shiny wild Pokémon plays BATTLE_ANIMATION_SHINY, and the
    /// script's Wait holds "A wild … appeared!" until it ends. `ov12_0225B960` does the same for the player's send-out.
    @Test func shinyBattlersSparkleAfterTheirEntryAnimation() throws {
        let bundle = try resources()
        let (regularPlayer, regular) = try participants()
        let shiny = try shinyCopy(regular), shinyPlayer = try shinyCopy(regularPlayer)
        #expect(BattleEntranceTimeline.shinySparkle(regular, isPlayer: false, bundle: bundle) == nil)
        let sparkle = try #require(BattleEntranceTimeline.shinySparkle(shiny, isPlayer: false, bundle: bundle))
        #expect(sparkle.duration > 0)
        let catalog = HGSSPokemonEntry.cached(bundle: bundle)
        var plain = BattleEntranceTimeline(player: regularPlayer, opponent: shiny, reducedMotion: false)
        plain.entryCatalog = catalog
        var timeline = plain
        timeline.opponentSparkle = sparkle
        let start = BattleEntranceTimeline.arrival + (catalog?.duration(pokemon: shiny, back: false) ?? 0)
        let end = start + sparkle.duration * 2
        #expect(timeline.frame(at: start - 1).originalBattleAnimationID == nil)
        #expect(timeline.frame(at: start).originalBattleAnimationID == BattleEntranceTimeline.shinyAnimationID)
        #expect(timeline.frame(at: start).originalPlayerActs == false)
        #expect(timeline.frame(at: end - 1).originalFrame == sparkle.duration - 1)
        #expect(timeline.frame(at: end).originalBattleAnimationID == nil)
        // The announcement waits for the sparkle.
        #expect(timeline.frame(at: end - 1).message == " ")
        #expect(timeline.frame(at: end).message.contains(PokemonDisplayName.name(of: shiny)))
        #expect(timeline.totalFrames > plain.totalFrames)
        // Mid-sparkle render, through the same pixel-exact particle plane as moves.
        let middle = timeline.frame(at: start + sparkle.duration)
        let image = try capture(screen(middle, bundle: bundle))
        let still = try capture(screen(plain.frame(at: start + sparkle.duration), bundle: bundle))
        #expect(image.dataProvider?.data != still.dataProvider?.data)
        try write(image, name: "battle-shiny-sparkle")
        // The player's shiny send-out sparkles too, on the player's side.
        var player = BattleEntranceTimeline(player: shinyPlayer, opponent: regular, reducedMotion: false)
        player.entryCatalog = catalog
        player.playerSparkle = try #require(BattleEntranceTimeline.shinySparkle(shinyPlayer, isPlayer: true, bundle: bundle))
        let frames = (0...player.totalFrames).map { player.frame(at: $0) }
        #expect(frames.contains { $0.originalBattleAnimationID == BattleEntranceTimeline.shinyAnimationID && $0.originalPlayerActs == true })
        #expect(frames.last?.originalBattleAnimationID == nil)
    }

    @Test func nicknamesOfEveryLengthRenderInTheHUD() throws {
        let bundle = try resources()
        var rows: [AnyView] = []
        for (name, level) in [("이리", 7), ("주인공도마뱀", 12), ("주인공병걸린도마뱀", 34), ("가나다라마바사아자차", 100), ("ABCDEFGHIJ", 100)] {
            var pokemon = GamePokemon(species: "Charmander", level: level)
            pokemon.nickname = name
            rows.append(AnyView(HGSSBattleHUD(pokemon: pokemon, isPlayer: true, languageOverride: .korean)))
            rows.append(AnyView(HGSSBattleHUD(pokemon: pokemon, isPlayer: false, languageOverride: .korean)))
        }
        let view = VStack(spacing: 4) { ForEach(Array(rows.enumerated()), id: \.offset) { $0.element } }
            .environment(\.hgssAssetBundle, bundle)
        let renderer = ImageRenderer(content: view); renderer.scale = 2
        try write(try #require(renderer.cgImage), name: "battle-hud-nicknames")
    }

    /// 2026-12-17 report: at Lv.100 the gender mark touched "Lv". The gap stays the two-digit one on both sides.
    @Test func genderMarkKeepsTheTwoDigitGapFromAThreeDigitLevel() throws {
        let bundle = try resources()
        for isPlayer in [true, false] {
            func gap(level: Int) throws -> Int {
                let pokemon = GamePokemon(species: "Nidoran♂", level: level)
                let image = try capture(HGSSBattleHUD(pokemon: pokemon, isPlayer: isPlayer, languageOverride: .korean).environment(\.hgssAssetBundle, bundle))
                try write(image, name: "battle-hud-gender-gap-\(isPlayer ? "player" : "opponent")-\(level)")
                let measure = PixelMeasure(image)
                let nameRows = isPlayer ? 18..<44 : 14..<40
                let blue = try #require(measure.span(measure.columns(inRows: nameRows) { $0.blueComponent > 0.6 && $0.redComponent < 0.45 }))
                // The level lettering is grey ink right of the mark.
                let level = try #require(measure.columns(inRows: nameRows) { abs($0.redComponent - $0.blueComponent) < 0.05 && $0.redComponent < 0.5 }
                    .filter { $0 > blue.upperBound }.min())
                return level - blue.upperBound
            }
            let twoDigits = try gap(level: 34)
            #expect(twoDigits >= 4)
            #expect(abs(try gap(level: 100) - twoDigits) <= 1, "player: \(isPlayer)")
        }
    }

    @Test func statusPlatesRenderInBattleAndPartyWithoutOverlappingHealth() throws {
        let bundle = try resources()
        for index in 0...6 {
            var pokemon = GamePokemon(species: "Bulbasaur", level: 100)
            pokemon.hp = index == 6 ? 0 : pokemon.maxHP
            pokemon.status = index > 0 && index < 6 ? BattleStatus.allCases[index - 1] : nil
            let view = VStack(spacing: 4) {
                HGSSBattleHUD(pokemon: pokemon, isPlayer: true)
                HGSSBattleHUD(pokemon: pokemon, isPlayer: false)
                HGSSPartyCard(pokemon: pokemon, isSelected: false, isActive: true) { Color.clear.frame(width: 64, height: 64) }
            }.environment(\.hgssAssetBundle, bundle)
            let image = try capture(view)
            #expect(image.width == 256 && image.height == 264)
            try write(image, name: "status-plate-\(index)")
        }
    }

    @Test func impossibleSpeciesAndLevelMoveCombinationsAreRejected() {
        #expect(throws: HGSSBattleFixture.Failure.self) {
            try HGSSBattleFixture.pokemon("Bulbasaur", level: 32, moves: ["Ice Beam"])
        }
        #expect(throws: HGSSBattleFixture.Failure.self) {
            try HGSSBattleFixture.pokemon("Charizard", level: 36, moves: ["Flamethrower"])
        }
    }

    @Test func fourWeathersAndReducedMotionRenderInsideExistingBattlefield() throws {
        let bundle = try resources()
        let (player, opponent) = try participants()
        for kind in ["sun", "rain", "sandstorm", "hail"] {
            var frame = BattleAnimationFrame(player: player, opponent: opponent)
            frame.weather = BattleWeatherState(kind: kind, remainingTurns: 4)
            frame.spriteTick = 36
            frame.message = "\(frame.weather?.displayName ?? "날씨")의 효과가 계속되고 있다."
            let image = try capture(screen(frame, bundle: bundle))
            #expect(image.width == 512 && image.height == 768)
            try write(image, name: "hgss-weather-\(kind)")
            frame.weatherMotion = false
            try write(capture(screen(frame, bundle: bundle)), name: "hgss-weather-\(kind)-reduced")
        }
    }

    @Test func bothScreensRenderActualBackAndFrontAtOriginalPixelScale() throws {
        let bundle = try resources()
        let (player, opponent) = try participants()
        #expect(HGSSBattleSpriteStore.image(name: player.name, back: true, bundle: bundle) != nil)
        #expect(HGSSBattleSpriteStore.image(name: opponent.name, back: false, bundle: bundle) != nil)
        for (name, controls, mode) in [
            ("hgss-battle-main", HGSSBattleCommandScreen.Mode.main, HGSSBattleMode.wild),
            ("hgss-battle-moves", .moves, .wild),
            ("hgss-battle-takeover", .takeover, .wild),
            ("hgss-link-fixture", .linkWaiting, .link),
        ] {
            let view = screen(BattleAnimationFrame(player: player, opponent: opponent), bundle: bundle, controls: controls, mode: mode)
            let image = try capture(view)
            #expect(image.width == 512 && image.height == 768)
            try write(image, name: name)
        }
        let frame = BattleAnimationFrame(player: player, opponent: opponent)
        let shell = HGSSGameShell(onClose: {}, dualScreen: true, displayScale: 0.5) { screen(frame, bundle: bundle) }
        let image = try capture(shell)
        #expect(image.width == 266 && image.height == 408)
        try write(image, name: "hgss-battle-compact-panel")
    }

    @Test func entranceDamageFaintAndCaptureExportAsOffscreenAnimation() throws {
        let bundle = try resources()
        let (player, opponent) = try participants()
        let catalog = try #require(BattleAnimationCatalog.load(bundle: bundle))
        let entrance = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: false)
        let presentation = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: opponent.hp, hpAfter: 34, maxHP: opponent.maxHP, move: "Flamethrower"),
            .init(kind: "move", side: "opponent", hpBefore: player.hp, hpAfter: 28, maxHP: player.maxHP, move: "Water Gun"),
            .init(kind: "capture", side: "opponent", hpBefore: 34, hpAfter: 34, maxHP: opponent.maxHP, move: "pokeBall", shakes: 3, caught: true),
        ])
        let timeline = BattleTimeline(presentation, catalog: catalog, reducedMotion: false)
        let frames = stride(from: 0, through: entrance.totalFrames, by: 4).map { entrance.frame(at: $0) }
            + stride(from: 0, through: timeline.totalFrames, by: 4).map { timeline.frame(at: $0) }
        let url = try directory().appendingPathComponent("hgss-battle-reproduction.gif")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, frames.count, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for frame in frames {
            let image = try capture(screen(frame, bundle: bundle, controls: .waiting))
            CGImageDestinationAddImage(destination, image,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 4.0 / 60]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        let faint = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "faint", side: "opponent", hpBefore: 0, hpAfter: 0, maxHP: opponent.maxHP),
        ])
        let faintFrame = BattleTimeline(faint, catalog: catalog, reducedMotion: false).frame(at: 20)
        try write(try capture(screen(faintFrame, bundle: bundle, controls: .waiting)), name: "hgss-battle-faint")
        let hit = timeline.frame(at: 24)
        try write(try capture(screen(hit, bundle: bundle, controls: .waiting)), name: "hgss-battle-hit")
    }

    @Test func gymCutInAndLeaderSendOutExportAsOffscreenAnimation() throws {
        let bundle = try resources()
        let (player, opponent) = try participants()
        let artwork = try #require(HGSSGymLeaderArtwork.load(bundle: bundle))
        let gym = BattleEntranceTimeline.Gym(gymId: "boulder", leaderName: "웅", intro: artwork.leaders["boulder"]?.front.sequences[1],
            opponentBalls: HGSSPartyGauge.balls(for: [], count: 2), playerBalls: HGSSPartyGauge.balls(for: [player, opponent]))
        let entrance = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: false, mode: .trainer, gym: gym)
        let cutIn = HGSSGymCutInTimeline(reducedMotion: false)
        let url = try directory().appendingPathComponent("hgss-gym-battle-start.gif")
        let ticks = Array(stride(from: 0, through: cutIn.totalFrames, by: 4)).map { (-1 - $0) }
            + Array(stride(from: 0, through: entrance.totalFrames, by: 4))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, ticks.count, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for tick in ticks {
            let frame = entrance.frame(at: max(0, tick))
            let view = VStack(spacing: 0) {
                HGSSBattleScene(frame: frame, sprite: { _ in nil }, mode: .trainer, partyCount: 2, bundle: bundle,
                    cutIn: tick < 0 ? (cutIn.frame(at: -1 - tick), "boulder", "웅") : nil)
            }
            .frame(width: 512, height: 384).environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle)
            CGImageDestinationAddImage(destination, try capture(view),
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 4.0 / 60]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        // Koga has no HGSS cut-in picture; the top of his front picture stands in.
        let koga = HGSSGymCutInOverlay(frame: cutIn.frame(at: 150), gymId: "soul", leaderName: "독수", bundle: bundle)
            .frame(width: 512, height: 288).environment(\.hgssAssetBundle, bundle)
        try write(try capture(koga), name: "hgss-gym-cutin-soul")
    }

    /// While battle text plays HGSS switches the lower screen to BATTLE_MENU_0 (battle_io_command.c:592): no buttons,
    /// no party gauge, no hint, only the bg of a/0/0/7 screen 43 (battle_input.c sBattleMenuTemplates).
    @Test func lowerScreenShowsOnlyTheOriginalBackdropWhileTextPlays() throws {
        let bundle = try resources()
        func pixels(_ view: some View) throws -> Data {
            let image = try capture(view.frame(width: 512, height: 384).environment(\.hgssAssetBundle, bundle))
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        let waiting = try pixels(HGSSBattleCommandScreen(mode: .waiting, partyCount: 3, canAct: false, message: L10n.t("화면 클릭 · Enter 다음")))
        #expect(try waiting == pixels(HGSSBattlePartyArt(name: "command-backdrop")))
        #expect(try waiting != pixels(HGSSBattleCommandScreen(mode: .main, partyCount: 3)))
    }

    private func capture<V: View>(_ view: V) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        return try #require(renderer.cgImage)
    }
    private func write(_ image: CGImage, name: String) throws {
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory().appendingPathComponent("\(name).png"))
    }
    private func directory() throws -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let url = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
