import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class DefeatTestResources: NSObject {}

@MainActor
struct HGSSDefeatTimelineTests {
    private let player = GamePokemon(species: "Bulbasaur"), foe = GamePokemon(species: "Mewtwo")
    @Test func sourceTwoPalettePassesLeaveDialogueReadableUntilAcknowledged() {
        let scene = HGSSDefeatTimeline(stage: .sceneFade)
        #expect(scene.duration == 16)
        let middle = scene.frame(player: player, opponent: foe, message: "…… ……", at: 8)
        #expect(middle.defeatSceneWhite == 0.5 && middle.defeatDialogueWhite == 0)
        let blackout = HGSSDefeatTimeline(stage: .blackout).frame(player: player, opponent: foe, message: "눈앞이 깜깜해졌다!" , at: 0)
        #expect(blackout.defeatSceneWhite == 1 && blackout.defeatDialogueWhite == 0)
        let exit = HGSSDefeatTimeline(stage: .exitFade).frame(player: player, opponent: foe, message: "", at: 16)
        #expect(exit.defeatSceneWhite == 1 && exit.defeatDialogueWhite == 1)
    }
    /// BattleLose: after Red's win line, the payout and fade pages keep Red in place of his Pokémon.
    @Test func theWinningTrainerStaysThroughThePayoutAndTheFade() {
        let payout = LocalBattleStep(player: player, opponent: foe, message: "상금으로 ¥16을 건네주었다!", gymID: "red", trainerAppearance: .wonStanding)
        let pages = [LocalBattleDialoguePresentation.frame(step: payout, completed: false, pendingFaints: [], reducedMotion: false)]
            + [LocalDefeatStage.sceneFade, .blackout, .exitFade].map { stage in
                HGSSDefeatTimeline(stage: stage).frame(step: LocalBattleStep(player: player, opponent: foe, message: "…… ……",
                    gymID: "red", defeatStage: stage, trainerAppearance: .wonStanding), at: 0)
            }
        for frame in pages {
            #expect(frame.opponentTrainer?.gymId == "red" && frame.opponentTrainer?.x == 224)
            #expect(frame.opponentOpacity == 0 && frame.opponentHUDX == -256)
        }
        let rescue = HGSSDefeatTimeline(stage: .rescue).frame(step: LocalBattleStep(player: player, opponent: foe, message: "",
            gymID: "red", defeatStage: .rescue), at: 0)
        #expect(rescue.opponentTrainer == nil)
    }
    @Test func rescueAndRecoveryFadeKeepCommittedStateAndInputSemantics() {
        for reduced in [false, true] {
            for stage in [LocalDefeatStage.sceneFade, .blackout, .exitFade, .rescue, .rescueExit, .recovered] {
                let timeline = HGSSDefeatTimeline(stage: stage, reducedMotion: reduced)
                if reduced { #expect(timeline.duration <= 1) }
                let final = timeline.frame(player: player, opponent: foe, message: "", at: timeline.duration)
                #expect(final.player == player && final.opponent == foe)
                if stage == .rescue || stage == .recovered { #expect(final.defeatBlack == 0) }
                if stage == .rescueExit { #expect(final.defeatBlack == 1) }
                #expect(stage.advancesAutomatically == [LocalDefeatStage.sceneFade, .exitFade, .rescueExit].contains(stage))
            }
        }
    }
    @Test func defeatAndRecoveryScreensRenderAtNativePanelSize() throws {
        let bundle = Bundle(for: DefeatTestResources.self)
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/blackout")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for stage in [LocalDefeatStage.sceneFade, .blackout, .exitFade, .rescue, .rescueExit, .recovered] {
            let timeline = HGSSDefeatTimeline(stage: stage)
            for tick in [0, timeline.duration / 2, timeline.duration] {
                let message = stage.isRecoveryScreen ? "포켓몬의 체력이 모두 회복되었다!" : "눈앞이 깜깜해졌다!"
                let frame = timeline.frame(player: player, opponent: foe, message: message, at: tick)
                let view = Group {
                    if stage.isRecoveryScreen {
                        HGSSDefeatScene(message: "상처 입고 쓰러진\n포켓몬을 보호하며\n포켓몬센터로\n서둘러 돌아왔다…", blackOpacity: frame.defeatBlack)
                    } else { HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle) }
                }.environment(\.hgssAssetBundle, bundle)
                let cg = try #require(ImageRenderer(content: view).cgImage)
                #expect(cg.width == 512 && cg.height == (stage.isRecoveryScreen ? 768 : 384))
                try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("render-\(stage)-\(tick).png"))
            }
        }
    }
}
