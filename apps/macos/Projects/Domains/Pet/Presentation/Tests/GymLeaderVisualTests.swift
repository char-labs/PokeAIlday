import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class GymLeaderFixtureResources: NSObject {}

@MainActor
@Suite(.serialized)
struct GymLeaderVisualTests {
    @Test func entranceHasOneBoundedVSIntroductionAndThrowBeforePokemonAppears() {
        let timeline = GymLeaderTimeline(gymId: "boulder", leaderName: "웅", reducedMotion: false)
        #expect(timeline.frame(at: -10).phase == .vs)
        #expect(timeline.frame(at: 36).phase == .introduction)
        #expect(timeline.frame(at: 78).phase == .throwBall)
        #expect(!timeline.frame(at: 110).pokemonVisible)
        #expect(timeline.frame(at: 117).pokemonVisible)
        #expect(timeline.frame(at: timeline.totalFrames).phase == .finished)
        #expect(timeline.frame(at: Int.max) == timeline.frame(at: timeline.totalFrames))
        #expect(timeline.frame(at: 36).message.contains("웅"))
    }

    @Test func reducedMotionUsesAStaticShortIntroductionAndBothResultsRemainTruthful() {
        let timeline = GymLeaderTimeline(gymId: "soul", leaderName: "독수", reducedMotion: true)
        #expect(timeline.totalFrames == 12)
        for tick in 0..<timeline.totalFrames {
            let frame = timeline.frame(at: tick)
            #expect(frame.phase == .introduction)
            #expect(frame.progress == 1)
            #expect(!frame.pokemonVisible)
        }
        for won in [true, false] {
            let result = GymLeaderTimeline(gymId: "earth", leaderName: "비주기", reducedMotion: true, result: won)
            #expect(result.frame(at: 0).phase == .result)
            #expect(result.frame(at: 0).playerWon == won)
            #expect(result.frame(at: 0).message.contains(won ? "이겼다" : "패배했다"))
            #expect(result.frame(at: result.totalFrames).phase == .finished)
        }
    }

    @Test func allEightTrainerSpritesLoadAtNativeResolutionAndCutinsFitStage() throws {
        let bundle = Bundle(for: GymLeaderFixtureResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let expectedSizes: [String: CGSize] = [
            "boulder": CGSize(width: 46, height: 52),
            "cascade": CGSize(width: 52, height: 74),
            "thunder": CGSize(width: 68, height: 80),
            "rainbow": CGSize(width: 48, height: 78),
            "soul": CGSize(width: 76, height: 68),
            "marsh": CGSize(width: 54, height: 78),
            "volcano": CGSize(width: 36, height: 80),
            "earth": CGSize(width: 42, height: 80)
        ]
        for gymId in ["boulder", "cascade", "thunder", "rainbow", "soul", "marsh", "volcano", "earth"] {
            let image = try #require(HGSSGymLeaderSpriteStore.image(gymId: gymId, bundle: bundle))
            #expect(image.size == expectedSizes[gymId])
            #expect(HGSSGymLeaderSpriteStore.image(gymId: gymId, tick: 80, bundle: bundle) != nil)
        }
        #expect(HGSSGymLeaderSpriteStore.image(gymId: "../boulder", bundle: bundle) == nil)
        let timeline = GymLeaderTimeline(gymId: "boulder", leaderName: "웅", reducedMotion: false)
        for (tick, name) in [(18, "gym-leader-vs"), (60, "gym-leader-intro"), (96, "gym-leader-throw")] {
            try capture(HGSSGymLeaderOverlay(frame: timeline.frame(at: tick), bundle: bundle), name: name)
        }
        for won in [true, false] {
            let result = GymLeaderTimeline(gymId: "earth", leaderName: "비주기", reducedMotion: false, result: won)
            try capture(HGSSGymLeaderOverlay(frame: result.frame(at: 20), bundle: bundle),
                name: won ? "gym-leader-result-win" : "gym-leader-result-loss")
        }
        let reduced = GymLeaderTimeline(gymId: "soul", leaderName: "독수", reducedMotion: true)
        try capture(HGSSGymLeaderOverlay(frame: reduced.frame(at: 6), bundle: bundle), name: "gym-leader-reduced-motion")
        let leaders = [("boulder", "웅"), ("cascade", "이슬"), ("thunder", "마티스"), ("rainbow", "민화"),
            ("soul", "독수"), ("marsh", "초련"), ("volcano", "강연"), ("earth", "비주기")]
        let sheet = VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<2, id: \.self) { column in
                        let leader = leaders[row * 2 + column]
                        VStack(spacing: 4) {
                            if let image = HGSSGymLeaderSpriteStore.image(gymId: leader.0, bundle: bundle) {
                                Image(nsImage: image).resizable().interpolation(.none)
                                    .frame(width: image.size.width * 2, height: image.size.height * 2)
                            }
                            Text(leader.1).font(HGSS.text()).foregroundStyle(HGSS.ink)
                        }
                        .frame(width: 256, height: 192, alignment: .bottom)
                    }
                }
            }
        }
        try capture(sheet, name: "gym-leader-eight-sheet", expectedSize: CGSize(width: 512, height: 768))
    }

    @Test func leaderOverlayUsesTheActualBattleStageAndKeepsCommandsWaiting() throws {
        let bundle = Bundle(for: GymLeaderFixtureResources.self)
        let player = try HGSSBattleFixture.pokemon("Bulbasaur", level: 16, moves: ["Vine Whip"])
        let opponent = try HGSSBattleFixture.pokemon("Geodude", level: 12, moves: ["Rock Throw"])
        let timeline = GymLeaderTimeline(gymId: "boulder", leaderName: "웅", reducedMotion: false)
        for (tick, name) in [(18, "gym-integrated-vs"), (96, "gym-integrated-throw")] {
            let leader = timeline.frame(at: tick)
            let scene = VStack(spacing: 0) {
                HGSSBattleScene(frame: BattleAnimationFrame(player: player, opponent: opponent),
                    sprite: { _ in nil }, message: leader.message, mode: .trainer,
                    partyCount: 1, bundle: bundle, leaderFrame: leader)
                HGSSBattleCommandScreen(mode: .waiting, moves: player.moves, partyCount: 1,
                    opponentPartyCount: 2, canAct: false, canRun: false, runTitle: "포기", message: "잠시 기다려 주세요")
            }.environment(\.hgssAssetBundle, bundle)
            try capture(scene, name: name, expectedSize: CGSize(width: 512, height: 768))
        }
    }

    @Test func defeatedTrainersRenderOnTheOpponentPlatformDuringTheirDialogue() throws {
        let bundle = Bundle(for: GymLeaderFixtureResources.self)
        let player = GamePokemon(species: "Charmeleon", level: 25)
        var foe = GamePokemon(species: "Raichu", level: 24)
        foe.hp = 0
        for id in GymBadge.allCases.map(\.rawValue) + SpecialTrainer.allCases.map(\.rawValue) {
            let text = GymBadge(rawValue: id)?.victoryDialogue ?? id
            let step = LocalBattleStep(player: player, opponent: foe, message: text, gymID: id, trainerAppearance: .entering)
            let entry = LocalTrainerVictoryPresentation.frame(step: step, tick: 0)
            let moving = LocalTrainerVictoryPresentation.frame(step: step, tick: 10)
            let frame = LocalBattleDialoguePresentation.frame(step: step, completed: true, pendingFaints: [], reducedMotion: false)
            let reduced = LocalBattleDialoguePresentation.frame(step: step, completed: false, pendingFaints: [], reducedMotion: true)
            #expect(entry.opponentTrainer?.x == 336 && moving.opponentTrainer?.x == 286 && moving.message.isEmpty)
            #expect(frame.opponentTrainer?.gymId == id && frame.opponentTrainer?.x == 224 && frame.message == text)
            #expect(reduced.opponentTrainer?.x == 224 && reduced.message == text)
            func scene(_ value: BattleAnimationFrame) -> HGSSBattleScene {
                HGSSBattleScene(frame: value, sprite: { _ in nil }, mode: .trainer, bundle: bundle)
            }
            var without = frame
            without.opponentTrainer = nil
            let baseline = try #require(ImageRenderer(content: scene(without)).cgImage)
            let rendered = try capture(scene(frame), name: "local-victory-\(id)", expectedSize: CGSize(width: 512, height: 384))
            let empty = PixelMeasure(baseline), shown = PixelMeasure(rendered)
            var differences = 0
            for y in stride(from: 30, to: 182, by: 4) {
                for x in stride(from: 368, to: 512, by: 4) where empty.color(x: x, y: y) != shown.color(x: x, y: y) {
                    differences += 1
                }
            }
            #expect(differences > 50)
        }
    }

    /// ov12_0225D890: the enemy trainer leaves 5 px per frame and is gone at x >= 296; the line stays in the window.
    @Test func aTrainerSlidesOutAfterAMidBattleLine() {
        let player = GamePokemon(species: "Charmeleon", level: 25), foe = GamePokemon(species: "Xatu", level: 65)
        func step(_ appearance: LocalBattleStep.TrainerAppearance) -> LocalBattleStep {
            LocalBattleStep(player: player, opponent: foe, message: "대사", gymID: "will", trainerAppearance: appearance)
        }
        func waiting(_ step: LocalBattleStep, completed: Bool) -> BattleAnimationFrame {
            LocalBattleDialoguePresentation.frame(step: step, completed: completed, pendingFaints: [], reducedMotion: false)
        }
        // From page to page the trainer never moves, before or after the new page's playback has begun.
        #expect(waiting(step(.entering), completed: true).opponentTrainer?.x == 224)
        #expect(waiting(step(.standing), completed: false).opponentTrainer?.x == 224)
        #expect(waiting(step(.leaving), completed: false).opponentTrainer?.x == 224)
        let xs = (0...LocalTrainerVictoryPresentation.exitFrames).map {
            LocalTrainerVictoryPresentation.frame(step: step(.leaving), tick: $0)
        }
        #expect(xs[1].opponentTrainer?.x == 229 && xs[14].opponentTrainer?.x == 294 && xs[15].opponentTrainer == nil)
        #expect(xs.allSatisfy { $0.message == "대사" && $0.opponentOpacity == 1 })
        #expect(waiting(step(.leaving), completed: true).opponentTrainer == nil)
    }

    @Test func fieldDialogueShowsTheSpeakerBeforeEitherPokemonAppears() throws {
        let player = GamePokemon(species: "Blastoise", level: 80)
        let opponent = GamePokemon(species: "Pikachu", level: 88)
        for (trainer, text) in [("green", "그린: 여어 왔구나"), ("red", "...... ...... ......\n...... ...... ......")] {
            let step = LocalBattleStep(player: player, opponent: opponent, message: text, gymID: trainer, trainerAppearance: .fieldDialogue)
            let frame = LocalBattleDialoguePresentation.frame(step: step, completed: false, pendingFaints: [], reducedMotion: false)
            #expect(frame.opponentTrainer?.gymId == trainer && frame.message == text)
            // On the platform like a leader's intro, not at the victory position (2026-12-09 user report).
            #expect(frame.opponentTrainer?.x == BattleEntranceTimeline.leaderX)
            #expect(frame.playerOpacity == 0 && frame.opponentOpacity == 0)
            #expect(frame.playerHUDX == 256 && frame.opponentHUDX == -256)
            let bundle = Bundle(for: GymLeaderFixtureResources.self)
            let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, message: text, mode: .trainer,
                                        battlefieldResource: HGSSBattleBackdrop.resource(trainerID: trainer, palette: 0), bundle: bundle)
            try capture(scene, name: "special-trainer-opening-\(trainer)", expectedSize: CGSize(width: 512, height: 384))
        }
    }

    /// HGSS has cut-in mugshots for the 16 leaders only (a/1/0/9 0x3F + 4 × leader); Silver, the Elite Four and Lance
    /// start like any trainer. Red keeps his own wipe; Green and the leaders keep the VS cut-in.
    @Test func onlyTrainersWithACutInPictureGetTheVSCutIn() throws {
        let artwork = try #require(HGSSGymLeaderArtwork.load(bundle: Bundle(for: GymLeaderFixtureResources.self)))
        for boss in JohtoBoss.allCases { #expect(!artwork.hasCutIn(boss.rawValue), "\(boss)") }
        for id in GymBadge.allCases.map(\.rawValue) + JohtoGymBadge.allCases.map(\.rawValue) + ["green", "red"] {
            #expect(artwork.hasCutIn(id), "\(id)")
        }
    }

    @Test func specialTrainerEntrancesUseTheirOwnArtworkAndLocation() throws {
        let bundle = Bundle(for: GymLeaderFixtureResources.self)
        let artwork = try #require(HGSSGymLeaderArtwork.load(bundle: bundle))
        let player = GamePokemon(species: "Blastoise", level: 80)
        for (id, name, species, level) in [("green", "그린", "Exeggutor", 55), ("red", "레드", "Pikachu", 88)] {
            let leader = try #require(artwork.leaders[id])
            let intro = try #require(leader.front.sequences.dropFirst().first)
            #expect(!intro.frames.isEmpty)
            #expect((leader.mugshot != nil) == (id == "green"))
            let location = HGSSBattleBackdrop.resource(trainerID: id, palette: 0)
            #expect(location == (id == "green" ? "battlefield-building-0" : "battlefield-snow-0"))
            #expect(HGSSBattleBackdrop.texture(bundle: bundle, resource: location) != nil)
            let entrance = BattleEntranceTimeline(player: player, opponent: .init(species: species, level: level),
                reducedMotion: false, mode: .trainer, gym: .init(gymId: id, leaderName: name, intro: intro,
                opponentBalls: Array(repeating: .healthy, count: 6), playerBalls: [.healthy]))
            let trainerFrame = entrance.frame(at: BattleEntranceTimeline.gymChallengeFrame * 2)
            #expect(trainerFrame.opponentTrainer?.gymId == id)
            #expect(trainerFrame.message.contains(name))
            let cutIn = HGSSGymCutInTimeline(reducedMotion: false, red: id == "red", seed: 7)
            if id == "red" {
                #expect(cutIn.frame(at: 0).redTiles?.isEmpty == true)
                #expect(Set(cutIn.frame(at: cutIn.totalFrames).redTiles ?? []) == Set(0..<48))
                #expect(artwork.redTransition?.cells.first?.image == "red-transition-0")
            }
            let size = CGSize(width: 512, height: 384)
            try capture(HGSSBattleScene(frame: trainerFrame, sprite: { _ in nil }, mode: .trainer,
                battlefieldResource: location, bundle: bundle), name: "special-\(id)-trainer", expectedSize: size)
            try capture(HGSSBattleScene(frame: entrance.frame(at: 0), sprite: { _ in nil }, mode: .trainer,
                battlefieldResource: location, bundle: bundle,
                cutIn: (cutIn.frame(at: id == "red" ? 70 : 150), id, name)), name: "special-\(id)-cutin", expectedSize: size)
        }
    }

    @discardableResult private func capture<V: View>(_ view: V, name: String, expectedSize: CGSize = CGSize(width: 512, height: 288)) throws -> CGImage {
        let renderer = ImageRenderer(content: view.background(HGSS.paper).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(expectedSize.width) && image.height == Int(expectedSize.height))
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
        return image
    }
}
