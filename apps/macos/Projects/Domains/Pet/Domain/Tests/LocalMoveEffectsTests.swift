import Foundation
import Testing
@testable import PetDomain

struct LocalMoveEffectsTests {
    private func pokemon(_ species: String, move: Int, level: Int = 30) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    @Test func seedDrainsAndHealsAndSurvivesSaveReload() throws {
        var player = try pokemon("Bulbasaur", move: 73)
        player.hp = player.maxHP / 2
        var battle = BattleState(wild: try pokemon("Magikarp", move: 150), log: "")
        battle.localRandomState = 1
        let oldHP = player.hp, targetHP = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.opponentConditions?["leech-seed"] == 1)
        #expect(battle.wild.hp == targetHP - battle.wild.maxHP / 8)
        #expect(player.hp == oldHP + battle.wild.maxHP / 8)
        var replay = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
        var replayPlayer = player
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        LocalCombat.turn(player: &replayPlayer, battle: &replay, slot: 0)
        #expect(replay == battle)
        #expect(replayPlayer == player)
    }

    @Test func seedFailsOnGrassAndDoesNotReviveRecipient() throws {
        var player = try pokemon("Bulbasaur", move: 73)
        var battle = BattleState(wild: try pokemon("Bulbasaur", move: 150), log: "")
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.opponentConditions?["leech-seed"] == nil)
        player.hp = 0
        var conditions = ["leech-seed": 1], logs: [String] = []
        let before = battle.wild.hp
        LocalMoveEffects.residual(&battle.wild, recipient: &player, conditions: &conditions, logs: &logs)
        #expect(player.hp == 0)
        #expect(battle.wild.hp == before)
    }

    @Test func protectBlocksAttackButNotResidualAndExpires() throws {
        var player = try pokemon("Bulbasaur", move: 182)
        var battle = BattleState(wild: try pokemon("Rattata", move: 33), log: "")
        battle.localRandomState = 1
        battle.playerConditions = ["leech-seed": 1]
        let hp = player.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.hp == hp - player.maxHP / 8)
        #expect(battle.log.contains("몸을 지켰다"))
        #expect(battle.playerConditions?["protection-streak"] == 1)
        player.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.playerConditions?["protect"] == nil)
        #expect(battle.playerConditions?["protection-streak"] == 0)
    }

    @Test func priorityMoveActsBeforeFasterOpponent() throws {
        var player = try pokemon("Snorlax", move: 98)
        var battle = BattleState(wild: try pokemon("Electrode", move: 33), log: "")
        battle.localRandomState = 4
        var messages: [String] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { messages.append($0.message) }
        #expect(messages.first?.contains("잠만보의 전광석화") == true)
    }

    @Test(arguments: [63, 307, 308, 338]) func rechargeSkipsNextTurnWithoutUsingPP(moveID: Int) throws {
        var player = try pokemon("Porygon", move: moveID, level: 10)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 80), log: "")
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.playerConditions?["recharge"] == 1)
        let pp = player.moves[0].pp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.moves[0].pp == pp)
        #expect(battle.log.contains("반동"))
        #expect(battle.playerConditions?["recharge"] == nil)
    }

    @Test func falseSwipeCannotKnockOut() throws {
        var player = try pokemon("Scyther", move: 206, level: 100)
        var target = try pokemon("Magikarp", move: 150, level: 2)
        target.hp = 2
        var battle = BattleState(wild: target, log: ""); battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == 1)
    }

    @Test func screensExpireAndSwitchKeepsOnlySideEffects() {
        var conditions = ["reflect": 2, "leech-seed": 1, "confusion": 3, "stockpile": 2]
        #expect(LocalMoveEffects.afterSwitch(conditions) == ["reflect": 2])
        var pet = GamePokemon(species: "Bulbasaur"), other = GamePokemon(species: "Squirtle"), logs: [String] = []
        LocalMoveEffects.residual(&pet, recipient: &other, conditions: &conditions, logs: &logs)
        #expect(conditions["reflect"] == 1)
        LocalMoveEffects.residual(&pet, recipient: &other, conditions: &conditions, logs: &logs)
        #expect(conditions["reflect"] == nil)
    }

    @Test func twoTurnAttackResumesAndConsumesPPOnlyOnce() throws {
        var player = try pokemon("Squirtle", move: 76)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 80), log: "")
        battle.localRandomState = 1
        let pp = player.moves[0].pp, hp = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.moves[0].pp == pp - 1)
        #expect(battle.wild.hp == hp)
        #expect(battle.playerConditions?["charging-move"] == 76)
        battle = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.moves[0].pp == pp - 1)
        #expect(battle.wild.hp < hp)
        #expect(battle.playerConditions?["charging-move"] == nil)
    }

    @Test func sunSkipsSolarChargeAndWeatherExpires() throws {
        var player = try pokemon("Bulbasaur", move: 76)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 80), log: "")
        battle.localRandomState = 1
        battle.weather = .init(kind: "sun", remainingTurns: 1)
        let hp = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp < hp)
        #expect(battle.playerConditions?["charging-slot"] == nil)
        #expect(battle.weather == nil)
    }

    @Test func reflectReducesPhysicalDamageAndRainBoostsWater() throws {
        func damage(move: Int, screen: Bool, rain: Bool) throws -> Int {
            var player = try pokemon("Squirtle", move: move)
            var battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 80), log: "")
            battle.localRandomState = 5
            if screen { battle.opponentConditions = ["reflect": 5] }
            if rain { battle.weather = .init(kind: "rain", remainingTurns: 5) }
            let hp = battle.wild.hp
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            return hp - battle.wild.hp
        }
        #expect(try damage(move: 33, screen: true, rain: false) < damage(move: 33, screen: false, rain: false))
        #expect(try damage(move: 55, screen: false, rain: true) > damage(move: 55, screen: false, rain: false))
    }

    @Test func stockpileTracksActualStageGainAndSwallowRestoresIt() throws {
        var user = try pokemon("Snorlax", move: 254), target = try pokemon("Magikarp", move: 150)
        var own: [String: Int] = [:], other: [String: Int] = [:]
        var stages = ["defense": 6, "special-defense": 0], targetStages: [String: Int] = [:]
        var random = LocalBattleRandom(state: 1), logs: [String] = []
        let stockpile = try #require(LocalBattleCatalog.battle.moves.first { $0.id == 254 })
        for _ in 0..<4 {
            _ = LocalMoveEffects.apply(stockpile, user: &user, target: &target, own: &own, other: &other, ownStages: &stages, otherStages: &targetStages, random: &random, logs: &logs)
        }
        #expect(own["stockpile"] == 3)
        #expect(stages["defense"] == 6 && stages["special-defense"] == 3)
        user.hp = 1
        let swallow = try #require(LocalBattleCatalog.battle.moves.first { $0.id == 256 })
        _ = LocalMoveEffects.apply(swallow, user: &user, target: &target, own: &own, other: &other, ownStages: &stages, otherStages: &targetStages, random: &random, logs: &logs)
        #expect(user.hp == user.maxHP)
        #expect(stages["defense"] == 6 && stages["special-defense"] == 0)
        #expect(own["stockpile"] == nil)
    }

    @Test func dreamEaterFailsOnAwakeTargetWithoutDamage() throws {
        var player = try pokemon("Gastly", move: 138)
        var battle = BattleState(wild: try pokemon("Magikarp", move: 150), log: "")
        battle.localRandomState = 1
        let hp = battle.wild.hp, pp = player.moves[0].pp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == hp)
        #expect(player.moves[0].pp == pp - 1)
        #expect(battle.log.contains("실패"))
    }

    @Test func ringHealingCapsAndPoisonCounterPersists() throws {
        var pet = try pokemon("Squirtle", move: 392), other = try pokemon("Magikarp", move: 150)
        pet.hp -= 1
        var conditions = ["aqua-ring": 1], logs: [String] = []
        LocalMoveEffects.residual(&pet, recipient: &other, conditions: &conditions, logs: &logs)
        #expect(pet.hp == pet.maxHP)
        pet.status = .poison; conditions = ["toxic": 2]
        let hp = pet.hp
        LocalMoveEffects.residual(&pet, recipient: &other, conditions: &conditions, logs: &logs)
        #expect(pet.hp == hp - pet.maxHP * 2 / 16)
        #expect(conditions["toxic"] == 3)
    }

    @Test func newHandlersAreExecutableAndOldFlagsRefresh() throws {
        for id in [73, 98, 113, 115, 116, 182, 197, 203, 275, 392, 287, 206, 138, 362, 283, 161, 63, 416, 20, 35, 83, 128, 328, 255, 256, 244, 254, 260, 268, 384, 385] {
            let move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })
            #expect(LocalCombat.executable(move), "Move \(id)")
        }
        var pet = try pokemon("Bulbasaur", move: 73)
        pet.reconcileLocalMoves()
        #expect(pet.moves.first?.supported == true)
    }
}
