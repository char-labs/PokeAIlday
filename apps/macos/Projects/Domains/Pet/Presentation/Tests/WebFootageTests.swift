import AppKit
import AVFoundation
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class WebFootageResources: NSObject {}

/// The website's in-game clips, drawn offscreen by the app's own screens and timelines (`make web-footage`).
/// docs/specs/2026-12-25-web-release-notes-and-footage.md: popular Pokémon, never shiny. Not part of the normal run.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["POKEAILDAY_WEB_FOOTAGE"] != nil))
struct WebFootageTests {
    private static let framesPerSecond: Int32 = 30

    @Test(arguments: [AppLanguage.korean, .english])
    func battle(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("battle", language, height: 768) { film in
            let player = try pokemon("Pikachu", level: 50, moves: ["Thunderbolt", "Quick Attack", "Thunder Wave", "Slam"])
            let foe = try pokemon("Gyarados", level: 48, moves: ["Hydro Pump"])
            func screen(_ frame: BattleAnimationFrame, _ mode: HGSSBattleCommandScreen.Mode = .waiting, selected: Int = 0) -> some View {
                VStack(spacing: 0) {
                    HGSSBattleScene(frame: frame, sprite: { _ in nil }, partyCount: 6, bundle: bundle)
                    HGSSBattleCommandScreen(mode: mode, moves: player.moves, selectedIndex: selected, partyCount: 6)
                }
            }
            let idle = LocalBattleIdlePresentation.frame(player: player, opponent: foe)
            try film.hold(screen(idle, .main), frames: 40)
            try film.hold(screen(idle, .moves), frames: 34)
            try film.still()
            var struck = foe
            struck.hp = foe.maxHP / 6
            try play(film, move: player.moves[0], playerActs: true, player: player, foe: struck, before: (player.hp, foe.hp), bundle: bundle) { screen($0) }
            var effective = LocalBattleIdlePresentation.frame(player: player, opponent: struck)
            effective.message = L10n.t("효과가 굉장했다!")
            try film.hold(screen(effective), frames: 36)
            var hurt = player
            hurt.hp = player.maxHP / 3
            try play(film, move: foe.moves[0], playerActs: false, player: hurt, foe: struck, before: (player.hp, struck.hp), bundle: bundle) { screen($0) }
            try film.hold(screen(LocalBattleIdlePresentation.frame(player: hurt, opponent: struck), .main), frames: 40)
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func encounter(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("encounter", language) { film in
            let party = ["Pikachu", "Charizard", "Eevee", "Lapras", "Gengar", "Dragonite"].map { GamePokemon(species: $0, level: 50) }
            let wild = GamePokemon(species: "Snorlax", level: 45)
            let members = HGSSEncounterParty(members: party, maximum: 6, activeID: party[0].id, cursor: 0, icon: menuIcon, onSelect: { _ in }, onBack: {})
            func field(_ tick: Int, progress: Double = 1, asks: Bool = true, transition: HGSSWildEncounterTransition.Frame? = nil) -> some View {
                HGSSEncounterField(lead: party[0], encounterProgress: progress, isWorking: true,
                    question: asks ? .init(wild: wild, cursor: 0, canBattle: true, onBattle: {}, onLater: {}) : nil,
                    party: members, frozenTime: Double(tick) / 30, hour: 12, transition: transition)
            }
            for tick in 0..<45 { try film.add(field(tick, progress: 0.7 + Double(tick) / 150, asks: false)) }
            for tick in 45..<90 { try film.add(field(tick)) }
            try film.still()
            let wipe = HGSSWildEncounterTransition(night: false)
            for tick in 0...HGSSWildEncounterTransition.totalFrames { try film.add(field(90, transition: wipe.frame(at: tick))) }
            let entrance = BattleEntranceTimeline(player: party[0], opponent: wild, reducedMotion: false, entryCatalog: HGSSPokemonEntry.load(bundle: bundle))
            for tick in stride(from: 0, through: entrance.totalFrames, by: 2) { try film.add(scene(entrance.frame(at: tick), bundle)) }
            try film.hold(scene(LocalBattleIdlePresentation.frame(player: party[0], opponent: wild), bundle), frames: 30)
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func evolution(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("evolution", language) { film in
            let from = PokemonDisplayName.name(for: "Eevee"), to = PokemonDisplayName.name(for: "Umbreon")
            let messages = HGSSEvolutionScene.Messages(evolving: L10n.t("오잉..? {pokemon}의 상태가...!", ["pokemon": from]),
                congratulations: L10n.t("축하합니다! {pokemon|으로/로} 진화했습니다!", ["pokemon": to]), stopped: "")
            let timeline = HGSSEvolutionScreen.timeline(sourceName: "Eevee", targetName: "Umbreon", messages: messages, reduced: false, bundle: bundle)
            func view(_ tick: Int) -> some View {
                HGSSEvolutionScene(frame: timeline.frame(at: tick), sourceName: "Eevee", targetName: "Umbreon", messages: messages, showsPrompt: false)
            }
            for tick in 0...timeline.endFrame { try film.add(view(tick)) }
            try film.hold(view(timeline.endFrame), frames: 30)
            try film.still()
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func gym(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("gym", language) { film in
            let player = GamePokemon(species: "Charizard", level: 60), foe = GamePokemon(species: "Gengar", level: 58)
            let badge = JohtoGymBadge.fog
            let art = try #require(HGSSGymLeaderArtwork.load(bundle: bundle))
            let intro = art.leaders[badge.rawValue]?.front.sequences
            let gym = BattleEntranceTimeline.Gym(gymId: badge.rawValue, leaderName: badge.leaderName,
                intro: intro.flatMap { $0.count > 1 ? $0[1] : $0.first },
                opponentBalls: HGSSPartyGauge.balls(for: [], count: 4),
                playerBalls: HGSSPartyGauge.balls(for: Array(repeating: player, count: 6)))
            let entrance = BattleEntranceTimeline(player: player, opponent: foe, reducedMotion: false, mode: .trainer, gym: gym,
                                                  entryCatalog: HGSSPokemonEntry.load(bundle: bundle))
            func view(_ frame: BattleAnimationFrame, cutIn: HGSSGymCutInTimeline.Frame? = nil) -> some View {
                HGSSBattleScene(frame: frame, sprite: { _ in nil }, mode: .trainer, partyCount: 6, bundle: bundle,
                                cutIn: cutIn.map { ($0, badge.rawValue, badge.leaderName) })
            }
            let cutIn = HGSSGymCutInTimeline(reducedMotion: false)
            for tick in stride(from: 0, through: cutIn.totalFrames, by: 2) { try film.add(view(entrance.frame(at: 0), cutIn: cutIn.frame(at: tick))) }
            for tick in stride(from: 0, through: entrance.totalFrames, by: 2) { try film.add(view(entrance.frame(at: tick))) }
            try film.hold(view(LocalBattleIdlePresentation.frame(player: player, opponent: foe)), frames: 30)
            try film.still()
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func hatch(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("hatch", language) { film in
            let baby = GamePokemon(species: "Togepi", level: 1)
            let timeline = try #require(HGSSEggHatchTimeline.load(bundle: bundle))
            #expect(timeline.framesPerSecond == 30)
            for tick in 0...timeline.cry { try film.add(HGSSEggHatchScreen(baby: baby, startTick: tick) { _ in }) }
            try film.hold(HGSSEggHatchScreen(baby: baby, startTick: timeline.cry) { _ in }, frames: 45)
            try film.still()
        }
    }

    // MARK: - Playback

    /// One move page as `PetView.playLocalMove` plays it: the original HGSS animation, then the HP scroll, at 30 Hz.
    private func play<V: View>(_ film: Film, move: GameMove, playerActs: Bool, player: GamePokemon, foe: GamePokemon,
                               before: (player: Int, foe: Int), bundle: Bundle, view: (BattleAnimationFrame) -> V) throws {
        let actor = playerActs ? player : foe, target = playerActs ? foe : player
        let moveID = try #require(move.moveId)
        let original = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID, actorIsPlayer: playerActs,
            actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: actor, back: playerActs, bundle: bundle),
            targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: target, back: !playerActs, bundle: bundle),
            movePower: move.power,
            actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: actor, back: playerActs, bundle: bundle),
            targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: target, back: !playerActs, bundle: bundle),
            actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: actor, back: playerActs, bundle: bundle),
            targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: target, back: !playerActs, bundle: bundle),
            actorDex: KantoSpecies.species(named: actor.battleAppearanceName)?.dexNumber,
            targetDex: KantoSpecies.species(named: target.battleAppearanceName)?.dexNumber, bundle: bundle))
        let name = PokemonDisplayName.name(of: actor)
        let message = L10n.t("{name}의 {move}!", ["name": playerActs ? name : L10n.t("야생 {pokemon}", ["pokemon": name]),
                                                 "move": MoveDisplayName.name(for: move)])
        let step = LocalBattleStep(player: player, opponent: foe, message: message, initialPlayerHP: before.player,
                                   initialOpponentHP: before.foe, move: move, playerActs: playerActs)
        let timeline = try #require(LocalMoveTimeline(step: step, original: original, reducedMotion: false))
        for tick in 0...timeline.duration { try film.add(view(timeline.frame(at: tick))) }
    }

    private func scene(_ frame: BattleAnimationFrame, _ bundle: Bundle) -> some View {
        HGSSBattleScene(frame: frame, sprite: { _ in nil }, partyCount: 6, bundle: bundle)
    }

    private func pokemon(_ species: String, level: Int, moves: [String]) throws -> GamePokemon {
        try HGSSBattleFixture.pokemon(species, level: level, moves: moves)
    }

    private func menuIcon(_ name: String) -> NSImage? {
        let number = KantoSpecies.species(named: name)?.dexNumber ?? 0
        return NSImage(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../App/Resources/PokemonMenuIcons/menu-\(number).png").standardized)
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: WebFootageResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }

    // MARK: - Recording

    private func record(_ name: String, _ language: AppLanguage, height: Int = 384, _ shoot: (Film) throws -> Void) async throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let folder = root.appendingPathComponent("docs/generated/web-footage")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let film = try Film(url: folder.appendingPathComponent("\(name)-\(language.rawValue).mp4"), height: height,
                            framesPerSecond: Self.framesPerSecond, bundle: Bundle(for: WebFootageResources.self))
        try L10n.with(language) { try shoot(film) }
        try await film.finish()
    }

    /// Writes 512-point-wide views as an H.264 film at 2× nearest neighbour, so 4:2:0 colour keeps the pixel edges.
    @MainActor private final class Film {
        private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
        private let width = 1024, height: Int, framesPerSecond: Int32, bundle: Bundle
        private var count: Int64 = 0
        private var last: CGImage?

        init(url: URL, height: Int, framesPerSecond: Int32, bundle: Bundle) throws {
            self.height = height * 2
            self.framesPerSecond = framesPerSecond
            self.bundle = bundle
            try? FileManager.default.removeItem(at: url)
            writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            writer.shouldOptimizeForNetworkUse = true
            input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: self.height,
                AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: height > 384 ? 1_000_000 : 600_000,
                                                  AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                                                  AVVideoMaxKeyFrameIntervalKey: 90],
            ])
            adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: self.height,
            ])
            writer.add(input)
            guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            writer.startSession(atSourceTime: .zero)
        }

        func add(_ view: some View) throws { try hold(view, frames: 1) }

        func hold(_ view: some View, frames: Int) throws {
            try autoreleasepool {
                let renderer = ImageRenderer(content: view.environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light))
                renderer.scale = 1
                let image = try #require(renderer.cgImage)
                try #require(image.width * 2 == width && image.height * 2 == height)
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
                let pixels = try #require(buffer)
                CVPixelBufferLockBaseAddress(pixels, [])
                let context = try #require(CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
                context.setFillColor(.black)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.interpolationQuality = .none
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                last = image
                CVPixelBufferUnlockBaseAddress(pixels, [])
                for _ in 0..<frames {
                    while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
                    guard adaptor.append(pixels, withPresentationTime: CMTime(value: count, timescale: framesPerSecond)) else {
                        throw writer.error ?? CocoaError(.fileWriteUnknown)
                    }
                    count += 1
                }
            }
        }

        /// Keeps the frame just added as the clip's still (before it plays, and under reduced motion).
        func still() throws {
            let image = try #require(last)
            let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: writer.outputURL.deletingPathExtension().appendingPathExtension("png"))
        }

        func finish() async throws {
            input.markAsFinished()
            writer.endSession(atSourceTime: CMTime(value: count, timescale: framesPerSecond))
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        }
    }
}
