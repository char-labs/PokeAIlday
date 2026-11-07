import Foundation
import Testing
@testable import PetDomain

struct LocalTurnContinuationTests {
    private func pokemon(_ species: String, move: Int, level: Int = 30) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    @Test func actualVoluntaryWildSwitchKeepsFakeOutAvailableForFirstAction() throws {
        let outgoing = try pokemon("Bulbasaur", move: 150)
        let incoming = try pokemon("Meowth", move: 252)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([outgoing, incoming]))
        json["activeID"] = outgoing.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        game.performLocalCommand("switchGym", pokemonID: incoming.id)
        #expect(game.activeID == incoming.id)
        #expect(game.battle?.playerConditions?["active-turns"] == nil)
        let hp = try #require(game.battle?.wild.hp)
        game.performLocalCommand("strike", item: "0")
        #expect(try #require(game.battle?.wild.hp) < hp)
        #expect(game.battle?.playerConditions?["active-turns"] == 1)
    }

    @Test func fastOpponentBatonPassResumesOnlyUnactedPlayerThenEndsRoundOnce() throws {
        var player = try pokemon("Snorlax", move: 33)
        player.status = .poison
        let hp = player.hp, pp = player.moves[0].pp
        let replacement = try pokemon("Vaporeon", move: 150)
        var battle = BattleState(wild: try pokemon("Jolteon", move: 226, level: 60), log: "")
        battle.gym = .init(gymId: "boulder", remainingOpponents: [replacement], opponentCount: 2)
        battle.opponentConditions = ["replacement-count": 1]
        battle.weather = .init(kind: "rain", remainingTurns: 5)
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.opponentConditions?["baton-pass"] == 1)
        #expect(battle.playerConditions?["acted"] == nil)
        #expect(player.moves[0].pp == pp)
        #expect(player.hp == hp)
        #expect(battle.weather?.remainingTurns == 5)
        battle.wild = replacement
        battle.opponentConditions = LocalAdvancedControlEffects.afterBatonPass(battle.opponentConditions)
        let targetHP = battle.wild.hp, targetPP = battle.wild.moves[0].pp
        var steps: [LocalBattleStep] = []
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: nil) { steps.append($0) }
        #expect(battle.wild.hp < targetHP)
        #expect(player.moves[0].pp == pp - 1)
        #expect(battle.wild.moves[0].pp == targetPP)
        #expect(player.hp == hp - max(1, player.maxHP / 8))
        #expect(battle.weather?.remainingTurns == 4)
        #expect(battle.playerConditions?["active-turns"] == 1)
        #expect(steps.compactMap(\.move).map(\.moveId) == [33])
    }

    @Test func fastPlayerBatonPassPreservesTheAlreadySelectedOpponentMove() throws {
        var outgoing = try pokemon("Jolteon", move: 226, level: 60)
        var opponent = try pokemon("Snorlax", move: 33)
        opponent.moves.append(try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 55 }))
        var battle = BattleState(wild: opponent, log: "")
        battle.playerConditions = ["replacement-count": 1]
        battle.localRandomState = 1
        LocalCombat.turn(player: &outgoing, battle: &battle, slot: 0)
        #expect(battle.playerConditions?["baton-pass"] == 1)
        let selected = try #require(battle.opponentConditions?["planned-slot"])
        let beforePP = battle.wild.moves.map(\.pp)
        var incoming = try pokemon("Slowbro", move: 150)
        let incomingPP = incoming.moves[0].pp, hp = incoming.hp
        battle.playerConditions = LocalAdvancedControlEffects.afterBatonPass(battle.playerConditions)
        LocalCombat.opponentTurn(player: &incoming, battle: &battle, continuingTurn: true, playerJustSwitched: true)
        for slot in battle.wild.moves.indices { #expect(battle.wild.moves[slot].pp == beforePP[slot] - (slot == selected ? 1 : 0)) }
        #expect(incoming.hp < hp)
        #expect(incoming.moves[0].pp == incomingPP)
        #expect(battle.opponentConditions?["active-turns"] == 1)
        #expect(battle.playerConditions?["active-turns"] == nil)
    }

    @Test func finishingSwitchOrAlreadyActedPlayerNeverRunsAnotherActionOrFreshCounter() throws {
        var player = try pokemon("Snorlax", move: 33)
        var battle = BattleState(wild: try pokemon("Vaporeon", move: 55), log: "")
        battle.playerConditions = ["active-turns": 7, "acted": 1]
        battle.opponentConditions = ["active-turns": 8, "acted": 1]
        battle.weather = .init(kind: "rain", remainingTurns: 5)
        battle.localRandomState = 1
        let hp = player.hp, targetHP = battle.wild.hp
        let pp = player.moves[0].pp, targetPP = battle.wild.moves[0].pp
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: 0)
        #expect(player.hp == hp && battle.wild.hp == targetHP)
        #expect(player.moves[0].pp == pp && battle.wild.moves[0].pp == targetPP)
        #expect(battle.playerConditions?["active-turns"] == 7)
        #expect(battle.opponentConditions?["active-turns"] == 8)
        #expect(battle.weather?.remainingTurns == 4)
        LocalCombat.finishSwitchTurn(player: &player, battle: &battle)
        #expect(player.moves[0].pp == pp && battle.wild.moves[0].pp == targetPP)
        #expect(battle.playerConditions?["active-turns"] == 7)
        #expect(battle.opponentConditions?["active-turns"] == 8)
        LocalCombat.opponentTurn(player: &player, battle: &battle, continuingTurn: true)
        #expect(player.moves[0].pp == pp && battle.wild.moves[0].pp == targetPP)
    }

    @Test func opponentBatonPassAfterItemOrSwitchDoesNotInventPlayerStruggle() throws {
        var player = try pokemon("Snorlax", move: 33)
        var battle = BattleState(wild: try pokemon("Jolteon", move: 226, level: 60), log: "")
        battle.opponentConditions = ["replacement-count": 1]
        battle.playerConditions = ["planned-slot": 0, "planned-move": 33]
        battle.weather = .init(kind: "rain", remainingTurns: 5)
        battle.localRandomState = 1
        let playerHP = player.hp, pp = player.moves[0].pp
        LocalCombat.opponentTurn(player: &player, battle: &battle)
        #expect(battle.opponentConditions?["baton-pass"] == 1)
        #expect(battle.playerConditions?["planned-move"] == 0)
        #expect(battle.playerConditions?["planned-slot"] == nil)
        battle.wild = try pokemon("Vaporeon", move: 150)
        battle.opponentConditions = LocalAdvancedControlEffects.afterBatonPass(battle.opponentConditions)
        let targetHP = battle.wild.hp
        var steps: [LocalBattleStep] = []
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: nil) { steps.append($0) }
        #expect(player.hp == playerHP && battle.wild.hp == targetHP)
        #expect(player.moves[0].pp == pp)
        #expect(steps.allSatisfy { $0.move == nil })
        #expect(battle.weather?.remainingTurns == 4)
    }

    @Test func magnitudeAnimationReceiptCarriesTheSameSingleRolledPowerAsDamage() throws {
        var player = try pokemon("Dugtrio", move: 222)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1
        var oracle = LocalBattleRandom(state: 1)
        _ = oracle.next(1) // Opponent's only available move is selected first.
        let expected = LocalAdvancedDamageEffects.magnitude(oracle.next(100)).power
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let announcements = steps.compactMap(\.move).filter { $0.moveId == 222 }
        #expect(announcements.count == 1)
        #expect(announcements.first?.power == expected)
        #expect(try #require(announcements.first?.power) > 0)
    }
}
