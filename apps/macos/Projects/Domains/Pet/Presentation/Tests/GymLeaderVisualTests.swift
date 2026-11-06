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

    private func capture<V: View>(_ view: V, name: String, expectedSize: CGSize = CGSize(width: 512, height: 288)) throws {
        let renderer = ImageRenderer(content: view.background(HGSS.paper).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(expectedSize.width) && image.height == Int(expectedSize.height))
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = root.appendingPathComponent("docs/generated/hgss-audit", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
