import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class DialogueTestResources: NSObject {}

@MainActor
struct LocalBattleDialoguePresentationTests {
    /// subscript_0012: the stat-stage animation plays before its line; a blocked change has no animation and shows at once.
    @Test func aStatStageLineWaitsForItsAnimation() {
        let player = GamePokemon(species: "Squirtle"), opponent = GamePokemon(species: "Gyarados")
        let drop = LocalBattleStep(player: player, opponent: opponent, message: "공격이 떨어졌다!",
                                   statChange: .init(isPlayer: true, stat: "attack", amount: -1))
        let blocked = LocalBattleStep(player: player, opponent: opponent, message: "더 이상 떨어지지 않는다!")
        #expect(LocalBattleDialoguePresentation.holdsStatStageMessage(drop))
        #expect(!LocalBattleDialoguePresentation.holdsStatStageMessage(blocked))
    }

    @Test func aSecondClickCannotSkipTheNextRampageAnimation() {
        let player = GamePokemon(species: "Gyarados"), opponent = GamePokemon(species: "Snorlax")
        let move = GameMove(name: "Thrash", power: 90, pp: 9, maxPP: 10, moveId: 37)
        let previous = LocalBattleStep(player: player, opponent: opponent, message: "First turn")
        let attack = LocalBattleStep(player: player, opponent: opponent, message: "Continued attack", move: move, playerActs: true)
        #expect(!LocalBattleDialoguePresentation.acceptsInput(for: attack, displayedStepID: previous.id, completedStepID: attack.id))
        #expect(!LocalBattleDialoguePresentation.acceptsInput(for: attack, displayedStepID: attack.id, completedStepID: previous.id))
        #expect(LocalBattleDialoguePresentation.acceptsInput(for: attack, displayedStepID: attack.id, completedStepID: attack.id))
    }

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
    /// A battler a move takes off the field shows until that move's animation, then stays hidden: the user of
    /// Teleport (subscript_0122) and Baton Pass (subscript_0114), the target of Roar and Whirlwind (subscript_0091).
    @Test(arguments: [100, 226, 46, 18])
    func aBattlerTakenOffTheFieldShowsUntilTheAnimationThenStaysHidden(moveID: Int) {
        let move = GameMove(name: "", power: 0, pp: 20, maxPP: 20, moveId: moveID)
        for playerActs in [true, false] {
            let leavingPlayer = playerActs == move.takesUserOffField
            var player = GamePokemon(species: "Pidgey"), abra = GamePokemon(species: "Abra")
            if leavingPlayer { player.battleVanished = true } else { abra.battleVanished = true }
            let page = LocalBattleStep(player: player, opponent: abra, message: "", move: move, playerActs: playerActs)
            let next = LocalBattleStep(player: player, opponent: abra, message: "", playerActs: playerActs)
            func vanished(_ step: LocalBattleStep, _ completed: Bool) -> Bool? {
                let frame = LocalBattleDialoguePresentation.frame(step: step, completed: completed, pendingFaints: [], reducedMotion: false)
                #expect((leavingPlayer ? frame.opponent : frame.player).battleVanished == nil)
                return (leavingPlayer ? frame.player : frame.opponent).battleVanished
            }
            #expect(vanished(page, false) == nil)
            #expect(vanished(page, true) == true && vanished(next, false) == true && vanished(next, true) == true)
        }
    }
    /// While the player picks who receives the Baton Pass, the passer and its HUD are gone (subscript_0114_BatonPass).
    @Test func aBatonPasserIsGoneWhileTheReceiverIsChosen() {
        let player = GamePokemon(species: "Ninjask"), foe = GamePokemon(species: "Abra")
        var battle = BattleState(wild: foe, log: "")
        #expect(LocalBattleIdlePresentation.frame(player: player, opponent: foe, battle: battle).playerOpacity == 1)
        battle.pendingPlayerSwitch = "baton-pass"
        let frame = LocalBattleIdlePresentation.frame(player: player, opponent: foe, battle: battle)
        #expect(frame.playerOpacity == 0 && frame.playerHUDX == 256 && frame.opponentOpacity == 1)
        battle.pendingPlayerSwitch = nil; battle.pendingOpponentSwitch = "baton-pass"
        let foeFrame = LocalBattleIdlePresentation.frame(player: player, opponent: foe, battle: battle)
        #expect(foeFrame.opponentOpacity == 0 && foeFrame.opponentHUDX == -256 && foeFrame.playerOpacity == 1)
    }
    @Test func aFaintCountsAsSeenOnlyOnceItsPageIsOnScreen() {
        var player = GamePokemon(species: "Pidgeotto"); player.hp = 0
        let foe = GamePokemon(species: "Koffing")
        let attack = LocalBattleStep(player: player, opponent: foe, message: "피죤의 전광석화!")
        let hit = LocalBattleStep(player: player, opponent: foe, message: "또가스의 오물공격!", initialPlayerHP: 33)
        let faint = LocalBattleStep(player: player, opponent: foe, message: "피죤은 쓰러졌다!", faintedSideIsPlayer: true)
        #expect(LocalBattleDialoguePresentation.unseenFaints(in: [attack, hit, faint]) == [player.id])
        #expect(LocalBattleDialoguePresentation.unseenFaints(in: [hit, faint]) == [player.id])
        #expect(LocalBattleDialoguePresentation.unseenFaints(in: [faint]).isEmpty)
        #expect(LocalBattleDialoguePresentation.unseenFaints(in: []).isEmpty)
        // 2026-11-28 audit: the desktop pet reads this too (walking, alerts, accessibility label), not the saved HP alone.
        #expect(!LocalBattleDialoguePresentation.showsFainted(player, in: [attack, hit, faint]))
        #expect(LocalBattleDialoguePresentation.showsFainted(player, in: [faint]))
        #expect(LocalBattleDialoguePresentation.showsFainted(player, in: []))
        #expect(!LocalBattleDialoguePresentation.showsFainted(foe, in: []))
    }
    /// Report 2026-11-29 (release app): a defeat heals the party and restores the lead when it is saved, so the desktop
    /// pet showed the healthy lead while the battle still read "송이부기는 쓰러졌다!". It now follows the battle until
    /// the "체력이 모두 회복되었다!" page is on screen.
    @Test func defeatKeepsTheDesktopPetOnTheBattleUntilTheRecoveryPage() {
        var fainted = GamePokemon(species: "Ivysaur"); fainted.hp = 0
        let lead = GamePokemon(species: "Gengar")
        let foe = GamePokemon(species: "Alakazam")
        let faint = LocalBattleStep(player: fainted, opponent: foe, message: "송이부기는 쓰러졌다!", faintedSideIsPlayer: true)
        let blackout = LocalBattleStep(player: fainted, opponent: foe, message: "눈앞이 깜깜해졌다!", defeatStage: .blackout)
        let recovered = LocalBattleStep(player: lead, opponent: foe, message: "포켓몬의 체력이\n모두 회복되었다!", defeatStage: .recovered)
        let shown = LocalBattleDialoguePresentation.desktopPokemon(lead, in: [faint, blackout, recovered])
        #expect(shown?.id == fainted.id && shown?.hp == 0)
        #expect(LocalBattleDialoguePresentation.showsFainted(fainted, in: [faint, blackout, recovered]))
        #expect(LocalBattleDialoguePresentation.desktopPokemon(lead, in: [blackout, recovered])?.id == fainted.id)
        #expect(LocalBattleDialoguePresentation.desktopPokemon(lead, in: [recovered])?.id == lead.id)
        #expect(LocalBattleDialoguePresentation.desktopPokemon(lead, in: [])?.id == lead.id)
        // Other battle dialogue keeps showing the saved active Pokémon as before.
        let attack = LocalBattleStep(player: fainted, opponent: foe, message: "후딘의 사이코키네시스!")
        #expect(LocalBattleDialoguePresentation.desktopPokemon(lead, in: [attack])?.id == lead.id)
    }

    @Test func experienceIsHeldUntilItsPageIsOnScreen() {
        let player = GamePokemon(species: "Pidgeotto")
        let foe = GamePokemon(species: "Koffing")
        let award = BattleExperienceAward(pokemonID: player.id, rawExperience: 120, initialNormalizedExperience: 2_440,
                                          finalNormalizedExperience: 2_510, initialLevel: 24, finalLevel: 25)
        let faint = LocalBattleStep(player: player, opponent: foe, message: "또가스는 쓰러졌다!", faintedSideIsPlayer: false)
        let xp = LocalBattleStep(player: player, opponent: foe, message: "경험치를 얻었다!", experienceAward: award)
        #expect(LocalBattleDialoguePresentation.heldExperience(of: player.id, in: [faint, xp]) == 2_440)
        #expect(LocalBattleDialoguePresentation.heldExperience(of: player.id, in: [xp]) == nil)
        #expect(LocalBattleDialoguePresentation.heldExperience(of: foe.id, in: [faint, xp]) == nil)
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
