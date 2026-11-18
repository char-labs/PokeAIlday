import Foundation
import Testing
@testable import PetDomain

struct MachineLearningTests {
    private func fixture(_ species: String, items: [InventoryItem: Int], moves: [GameMove]? = nil) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter(species, seed: 1)
        var pet = try #require(game.active)
        if let moves { pet.moves = moves }
        let data = try JSONEncoder().encode(game)
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: items)))
        fields["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pet]))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    @Test func eligibilityUsesHGSSSpeciesAndSeparatesMissingBattleSupport() {
        #expect(LocalBattleCatalog.machineCompatibility.count == 100)
        #expect(MachineLearning.status(.tm03, for: GamePokemon(species: "Squirtle", level: 5)) == .compatible)
        #expect(MachineLearning.status(.tm03, for: GamePokemon(species: "Charmander", level: 5)) == .incompatible)
        #expect(MachineLearning.status(.tm48, for: GamePokemon(species: "Mewtwo", level: 5)) == .unavailable)
        #expect(MachineLearning.move(.tm06)?.supported == true)
        #expect(MachineLearning.move(.tm50)?.power == 140)
    }

    @Test func newlySupportedRewardMovesExecuteTheirHGSSBattleEffects() throws {
        let cases: [(InventoryItem, String)] = [(.tm06, "Pidgey"), (.tm50, "Blastoise")]
        for (item, target) in cases {
            var user = GamePokemon(species: "Charmander", level: 10)
            user.moves = [try #require(MachineLearning.move(item))]
            var foe = GamePokemon(species: target, level: 40)
            foe.moves = [GameMove(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
            var battle = BattleState(wild: foe, log: "")
            battle.localRandomState = 1
            battle.playerStages = ["accuracy": 6, "speed": 6]
            LocalCombat.turn(player: &user, battle: &battle, slot: 0)
            if item == .tm06 {
                #expect(battle.wild.status == .poison)
                #expect(battle.opponentConditions?["toxic"] != nil)
            } else {
                #expect(battle.playerStages?["special-attack"] == -2)
            }
        }
    }

    @Test func aTMIsConsumedOnSuccessfulLearningAndOnlyOnce() throws {
        var game = try fixture("Squirtle", items: [.tm03: 2])
        let pet = try #require(game.active)
        #expect(game.teachMachine(.tm03, to: pet.id, replacing: -1) == false)
        #expect(game.inventory.quantity(of: .tm03) == 2)
        #expect(game.teachMachine(.tm03, to: pet.id, replacing: pet.moves.count) == true)
        #expect(game.inventory.quantity(of: .tm03) == 1)
        let updated = try #require(game.active)
        #expect(updated.moves.last?.moveId == 352)
        #expect(updated.moves.last?.pp == updated.moves.last?.maxPP)
        #expect(MachineLearning.status(.tm03, for: updated) == .alreadyKnown)
        #expect(game.teachMachine(.tm03, to: pet.id, replacing: 0) == false)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.inventory.quantity(of: .tm03) == 1)
        #expect(restored.active?.moves.last?.moveId == 352)
    }

    @Test func fourSlotsRequireAValidReplacementAndHiddenMachinesStayInTheBag() throws {
        let fall = try #require(MachineLearning.move(.hm07))
        let tame = GameMove(name: "Tackle", power: 35, pp: 35, maxPP: 35, moveId: 33)
        let tail = GameMove(name: "Tail Whip", power: 0, pp: 30, maxPP: 30, moveId: 39)
        let water = GameMove(name: "Water Gun", power: 40, pp: 25, maxPP: 25, moveId: 55)
        var game = try fixture("Squirtle", items: [.tm03: 1, .hm05: 1], moves: [fall, tame, tail, water])
        let id = try #require(game.activeID)
        let before = game
        #expect(game.teachMachine(.tm03, to: id, replacing: 0) == false)
        #expect(game.teachMachine(.tm03, to: id, replacing: 4) == false)
        #expect(game == before)
        #expect(game.teachMachine(.hm05, to: id, replacing: 1) == true)
        #expect(game.inventory.quantity(of: .hm05) == 1)
        #expect(game.active?.moves.map(\.moveId) == [127, 250, 39, 55])
        #expect(game.teachMachine(.tm03, to: id, replacing: 2) == true)
        #expect(game.inventory.quantity(of: .tm03) == 0)
        #expect(game.active?.moves.map(\.moveId) == [127, 250, 352, 55])
    }
}
