import Foundation
import Testing
@testable import PetDomain

struct TrainerGameForcedActionTests {
    private func fixture(moveID: Int, conditions: [String: Int]) throws -> TrainerGame {
        var player = GamePokemon(species: "Charizard", level: 30), opponent = GamePokemon(species: "Snorlax", level: 100)
        var random = LocalBattleRandom(state: 1)
        player.refreshLocalStats(random: &random); opponent.refreshLocalStats(random: &random)
        player.ability = nil; opponent.ability = nil
        var move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == moveID }); move.pp = 0
        let splash = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })
        player.moves = [splash, move]; opponent.moves = [splash]
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1; battle.playerStages = ["accuracy": 6, "speed": 6]; battle.opponentStages = ["speed": -6]
        battle.playerConditions = conditions.merging(["ability-entered": 1]) { current, _ in current }
        battle.opponentConditions = ["ability-entered": 1]
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["activeID"] = player.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test(arguments: [13, 76, 91, 130, 143, 291, 340])
    func chargedAttackUsesStoredOneBasedSlotAtZeroPPThenClearsIt(moveID: Int) throws {
        var game = try fixture(moveID: moveID, conditions: ["charging-slot": 2, "charging-move": moveID])
        let pp = game.active!.moves.map(\.pp)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "-1") { steps.append($0) }
        #expect(steps.contains { $0.playerActs && $0.move?.moveId == moveID })
        #expect(game.active?.moves.map(\.pp) == pp)
        #expect(game.battle?.wild.moves[0].pp == 39)
        #expect(game.battle?.playerConditions?["charging-slot"] == nil)
        #expect(game.battle?.playerConditions?["charging-move"] == nil)
        #expect(LocalBattleMoveAvailability.forcedAction(pokemon: game.active!, conditions: game.battle!.playerConditions ?? [:]) == nil)
    }

    @Test(arguments: [205, 253])
    func continuingRolloutAndUproarUseLockedMoveAndEndWithoutAnotherPPSpend(moveID: Int) throws {
        let key = moveID == 205 ? "rollout-count" : "uproar-turns"
        var game = try fixture(moveID: moveID, conditions: [key: moveID == 205 ? 4 : 1, "locked-slot": 1, "locked-move": moveID])
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "-1") { steps.append($0) }
        #expect(steps.contains { $0.playerActs && $0.move?.moveId == moveID })
        #expect(game.active?.moves.map(\.pp) == [40, 0])
        #expect(game.battle?.wild.moves[0].pp == 39)
        #expect(game.battle?.playerConditions?["locked-slot"] == nil)
        #expect(LocalBattleMoveAvailability.forcedAction(pokemon: game.active!, conditions: game.battle!.playerConditions ?? [:]) == nil)
    }

    @Test(arguments: [63, 416]) func rechargeSkipsPlayerMoveAndPPButLetsOpponentActOnce(moveID: Int) throws {
        var game = try fixture(moveID: moveID, conditions: ["recharge": 1])
        let hp = game.active!.hp
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "-1") { steps.append($0) }
        #expect(!steps.contains { $0.playerActs && $0.move != nil })
        #expect(steps.contains { $0.message.contains("움직일 수 없다") })
        #expect(game.active?.moves.map(\.pp) == [40, 0] && game.active?.hp == hp)
        #expect(game.battle?.wild.moves[0].pp == 39 && game.battle?.playerConditions?["recharge"] == nil)
        #expect(LocalBattleMoveAvailability.forcedAction(pokemon: game.active!, conditions: game.battle!.playerConditions ?? [:]) == nil)
    }

    @Test func ordinaryZeroPPSelectionIsStillRejectedAndInterruptedChargeReturnsToNormal() throws {
        var game = try fixture(moveID: 91, conditions: [:])
        game.performLocalCommand("strike", item: "1")
        #expect(game.message == "이 기술은 현재 사용할 수 없습니다.")
        #expect(game.battle?.wild.moves[0].pp == 40)
        game = try fixture(moveID: 91, conditions: ["charging-slot": 2, "charging-move": 91, "sleep": 3])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        var party = try #require(json["pokemon"] as? [[String: Any]]); party[0]["status"] = "sleep"; json["pokemon"] = party
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "-1") { steps.append($0) }
        #expect(!steps.contains { $0.playerActs && $0.move != nil })
        #expect(game.battle?.playerConditions?["charging-slot"] == nil)
    }
}
