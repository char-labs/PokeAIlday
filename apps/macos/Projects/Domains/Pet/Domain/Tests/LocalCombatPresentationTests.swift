import Foundation
import Testing
@testable import PetDomain

struct LocalCombatPresentationTests {
    private func pokemon(_ species: String, move: Int, speed: Int) throws -> GamePokemon {
        var pokemon = GamePokemon(species: species, level: 30)
        let dex = try #require(KantoSpecies.species(named: species)?.dexNumber)
        pokemon.serverStats = .init(catalogVersion: "local-v1", dexNumber: dex, ivs: Array(repeating: 15, count: 6),
            nature: "hardy", values: [200, 30, 30, 30, 30, speed], captureRate: 120)
        pokemon.hp = 200
        pokemon.ability = nil
        pokemon.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pokemon
    }

    private func battle(_ opponent: GamePokemon, seed: UInt64 = 0) -> BattleState {
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = seed
        return battle
    }

    @Test func twoTurnChargeAndReleaseHaveDistinctPresentationWithoutDoublePP() throws {
        var player = try pokemon("Venusaur", move: 76, speed: 1000)
        var battle = battle(try pokemon("Magikarp", move: 150, speed: 1))
        let pp = player.moves[0].pp
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.first { $0.playerActs && $0.move != nil }?.animationVariant == 0)
        #expect(player.moves[0].pp == pp - 1)
        steps.removeAll()
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.first { $0.playerActs && $0.move != nil }?.animationVariant == 1)
        #expect(player.moves[0].pp == pp - 1)
    }

    @Test func sleepingActorDoesNotAnimateUnexecutedMoveOrConsumePP() throws {
        var player = try pokemon("Electrode", move: 33, speed: 1000)
        player.status = .sleep
        var battle = battle(try pokemon("Magikarp", move: 150, speed: 1))
        battle.playerConditions = ["sleep": 3]
        let pp = player.moves[0].pp
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let playerSteps = steps.filter(\.playerActs)
        #expect(playerSteps.contains { $0.message.contains("잠들어") })
        #expect(playerSteps.allSatisfy { $0.move == nil })
        #expect(player.moves[0].pp == pp)
        #expect(steps.filter { !$0.playerActs }.contains { $0.move?.moveId == 150 })
    }

    @Test func fullParalysisDoesNotAnimateUnexecutedMoveOrConsumePP() throws {
        var player = try pokemon("Electrode", move: 33, speed: 1000)
        player.status = .paralysis
        var battle = battle(try pokemon("Magikarp", move: 150, speed: 1), seed: 0)
        let pp = player.moves[0].pp
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.contains { $0.playerActs && $0.message.contains("몸이 저려") })
        #expect(steps.filter(\.playerActs).allSatisfy { $0.move == nil })
        #expect(player.moves[0].pp == pp)
    }

    @Test func wakingPageRetainsPreviousHPAndAnimationStartsAtActualAnnouncement() throws {
        var player = try pokemon("Electrode", move: 33, speed: 1000)
        player.status = .sleep
        var battle = battle(try pokemon("Magikarp", move: 150, speed: 1))
        battle.playerConditions = ["sleep": 1]
        let pp = player.moves[0].pp
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let playerSteps = steps.filter(\.playerActs)
        let wake = try #require(playerSteps.first)
        #expect(wake.message.contains("잠에서 깨어났다"))
        #expect(wake.move == nil)
        #expect(wake.opponent.hp == 200)
        #expect(wake.initialOpponentHP == nil)
        let announcement = try #require(playerSteps.first { $0.move != nil })
        #expect(announcement.move?.moveId == 33)
        #expect(announcement.initialPlayerHP == 200)
        #expect(announcement.initialOpponentHP == 200)
        #expect(announcement.opponent.hp < 200)
        #expect(playerSteps.filter { $0.move != nil }.count == 1)
        #expect(player.moves[0].pp == pp - 1)
    }

    /// HGSS `ov12_0224B528` case 2: frozen 4/5 → BATTLE_SUBSCRIPT_FROZEN (no move), 1/5 → BATTLE_SUBSCRIPT_THAW_OUT, then the move.
    @Test func frozenOpponentEitherStaysFrozenOrAnnouncesThawBeforeAttacking() throws {
        var sawFrozen = false, sawThaw = false
        for seed: UInt64 in 0..<40 {
            var player = try pokemon("Bulbasaur", move: 150, speed: 1000)
            var opponent = try pokemon("Magikarp", move: 33, speed: 1)
            opponent.status = .freeze
            var battle = battle(opponent, seed: seed)
            var steps: [LocalBattleStep] = []
            LocalCombat.opponentTurn(player: &player, battle: &battle) { steps.append($0) }
            let first = try #require(steps.first)
            if steps.contains(where: { $0.move != nil }) {
                sawThaw = true
                #expect(first.message.contains("얼음이 녹았다") && first.move == nil)
                #expect(battle.wild.status == nil)
            } else {
                sawFrozen = true
                #expect(first.message.contains("얼어붙어 있다"))
                #expect(battle.wild.status == .freeze)
            }
        }
        #expect(sawFrozen && sawThaw)
    }

    @Test func opponentWakeUpAlsoAttachesAnimationToActualAnnouncement() throws {
        var player = try pokemon("Bulbasaur", move: 150, speed: 1000)
        var opponent = try pokemon("Magikarp", move: 33, speed: 1)
        opponent.status = .sleep
        var battle = battle(opponent)
        battle.opponentConditions = ["sleep": 1]
        var steps: [LocalBattleStep] = []
        LocalCombat.opponentTurn(player: &player, battle: &battle) { steps.append($0) }
        let wake = try #require(steps.first)
        #expect(wake.message.contains("잠에서 깨어났다"))
        #expect(wake.move == nil && wake.player.hp == 200)
        let announcement = try #require(steps.first { $0.move != nil })
        #expect(announcement.move?.moveId == 33)
        #expect(announcement.initialPlayerHP == 200)
        #expect(announcement.player.hp < 200)
        #expect(announcement.playerActs == false)
    }

    @Test func rechargeDoesNotAnimateSelectedMove() throws {
        var player = try pokemon("Electrode", move: 33, speed: 1000)
        var battle = battle(try pokemon("Magikarp", move: 150, speed: 1))
        battle.playerConditions = ["recharge": 1]
        let pp = player.moves[0].pp
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.contains { $0.playerActs && $0.message.contains("반동으로") })
        #expect(steps.filter(\.playerActs).allSatisfy { $0.move == nil })
        #expect(player.moves[0].pp == pp)
    }

    @Test func struggleAnimatesForBothSidesAndHitsThroughGhostImmunity() throws {
        var player = try pokemon("Electrode", move: 33, speed: 1000)
        player.moves[0].pp = 0
        var ghost = try pokemon("Gengar", move: 150, speed: 1)
        ghost.moves[0].pp = 0
        var battle = battle(ghost)
        battle.playerStages = ["accuracy": -6]
        battle.opponentStages = ["evasion": 6]
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: nil) { steps.append($0) }
        let moves = steps.filter { $0.playsMoveAnimation && $0.move?.moveId == 165 }
        #expect(moves.map(\.playerActs) == [true, false])
        let announcement = try #require(moves.first)
        #expect(announcement.move?.type == "normal")
        #expect(announcement.move?.damageClass == "physical")
        #expect(announcement.initialOpponentHP == 200)
        #expect(announcement.opponent.hp < 200)
        #expect(player.moves[0].pp == 0 && battle.wild.moves[0].pp == 0)
        let recoil = steps.filter { $0.message.contains("공격의 반동") }
        #expect(recoil.count == 2)
        for page in recoil {
            let user = page.playerActs ? page.player : page.opponent
            let previous = try #require(page.playerActs ? page.initialPlayerHP : page.initialOpponentHP)
            #expect(previous - user.hp == max(1, user.maxHP / 4))
        }
    }
}
