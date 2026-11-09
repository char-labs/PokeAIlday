import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class DialogueTestResources: NSObject {}

@MainActor
struct LocalBattleDialoguePresentationTests {
    @Test func KOAttackAndEffectPagesKeepTheActorUntilItsQueuedFaint() {
        let player = GamePokemon(species: "Ivysaur")
        var foe = GamePokemon(species: "Rattata"); foe.hp = 0
        let hit = LocalBattleStep(player: player, opponent: foe, message: "공격!", initialOpponentHP: 30)
        let pending: Set<UUID> = [foe.id]
        let initial = LocalBattleDialoguePresentation.frame(step: hit, completed: false, pendingFaints: pending, reducedMotion: false)
        let final = LocalBattleDialoguePresentation.frame(step: hit, completed: true, pendingFaints: pending, reducedMotion: false)
        #expect(initial.opponent.hp == 30 && final.opponent.hp == 0)
        #expect(initial.opponentOpacity == 1 && final.opponentOpacity == 1)
        #expect(final.opponentHUDX == 0)
        let effect = LocalBattleStep(player: player, opponent: foe, message: "효과가 굉장했다!")
        #expect(LocalBattleDialoguePresentation.frame(step: effect, completed: false, pendingFaints: pending, reducedMotion: false).opponentOpacity == 1)
    }
    @Test func faintStartDoesNotBlinkAndCompletionDoesNotReturnTheHUDOnExperiencePages() {
        let player = GamePokemon(species: "Ivysaur")
        var foe = GamePokemon(species: "Rattata"); foe.hp = 0
        let faint = LocalBattleStep(player: player, opponent: foe, message: "꼬렛은 쓰러졌다!", faintedSideIsPlayer: false)
        let initial = LocalBattleDialoguePresentation.frame(step: faint, completed: false, pendingFaints: [foe.id], reducedMotion: false)
        let final = LocalBattleDialoguePresentation.frame(step: faint, completed: true, pendingFaints: [foe.id], reducedMotion: false)
        #expect(initial.opponentOpacity == 1 && initial.opponentHUDX == 0)
        #expect(final.opponentOpacity == 0 && final.opponentHUDX == -256)
        let xp = LocalBattleStep(player: player, opponent: foe, message: "경험치를 얻었다!")
        for completed in [false, true] {
            let value = LocalBattleDialoguePresentation.frame(step: xp, completed: completed, pendingFaints: [], reducedMotion: false)
            #expect(value.opponentOpacity == final.opponentOpacity && value.opponentHUDX == final.opponentHUDX)
        }
        let reduced = LocalBattleDialoguePresentation.frame(step: faint, completed: false, pendingFaints: [foe.id], reducedMotion: true)
        #expect(reduced.opponentOpacity == 0 && reduced.opponentHUDX == -256)
    }
    @Test func groupedHitsPreviewFirstHPAndSettleLastWithoutRewinding() {
        let player = GamePokemon(species: "Ivysaur")
        var first = GamePokemon(species: "Rattata"); first.hp = 20
        var last = first; last.hp = 5
        let children = [LocalBattleStep(player: player, opponent: first, message: "hit1", initialOpponentHP: 30),
                        LocalBattleStep(player: player, opponent: last, message: "hit2", initialOpponentHP: 20)]
        let page = LocalBattleStep(player: player, opponent: last, message: "연속 공격!", hitSteps: children)
        #expect(LocalBattleDialoguePresentation.frame(step: page, completed: false, pendingFaints: [], reducedMotion: false).opponent.hp == 30)
        #expect(LocalBattleDialoguePresentation.frame(step: page, completed: true, pendingFaints: [], reducedMotion: false).opponent.hp == 5)
    }
    @Test func pendingFaintUsesIdentityRatherThanHidingOrResurrectingBothSides() {
        var player = GamePokemon(species: "Pidgey"); player.hp = 0
        var foe = GamePokemon(species: "Rattata"); foe.hp = 0
        let page = LocalBattleStep(player: player, opponent: foe, message: "")
        let value = LocalBattleDialoguePresentation.frame(step: page, completed: true, pendingFaints: [player.id], reducedMotion: false)
        #expect(value.playerOpacity == 1 && value.playerHUDX == 0)
        #expect(value.opponentOpacity == 0 && value.opponentHUDX == -256)
    }
    @Test func KOAndFaintEntryRenderIdenticalStagesBeforeWithdrawal() throws {
        let bundle = Bundle(for: DialogueTestResources.self)
        let player = GamePokemon(species: "Ivysaur", level: 27)
        var foe = GamePokemon(species: "Rattata", level: 24); foe.hp = 0
        let hit = LocalBattleStep(player: player, opponent: foe, message: "공격!" , initialOpponentHP: 1)
        let faint = LocalBattleStep(player: player, opponent: foe, message: "꼬렛은 쓰러졌다!", faintedSideIsPlayer: false)
        let frames = [LocalBattleDialoguePresentation.frame(step: hit, completed: true, pendingFaints: [foe.id], reducedMotion: false),
                      LocalBattleDialoguePresentation.frame(step: faint, completed: false, pendingFaints: [foe.id], reducedMotion: false),
                      LocalFaintFeedback.frame(player: player, opponent: foe, message: faint.message, isPlayer: false, tick: 15, reducedMotion: false),
                      LocalBattleDialoguePresentation.frame(step: faint, completed: true, pendingFaints: [foe.id], reducedMotion: false)]
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/fainted-idle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var stages: [Data] = []
        for (index, frame) in frames.enumerated() {
            let cg = try #require(ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle)).cgImage)
            let stage = try #require(cg.cropping(to: CGRect(x: 0, y: 0, width: 512, height: 288)))
            stages.append(try #require(stage.dataProvider?.data) as Data)
            try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("render-opponent-faint-\(index).png"))
        }
        #expect(stages[0] == stages[1])
        #expect(stages[1] != stages[2] && stages[2] != stages[3])
    }
}
