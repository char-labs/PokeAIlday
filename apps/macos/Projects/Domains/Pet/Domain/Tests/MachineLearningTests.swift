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
        #expect(MachineLearning.status(.tm48, for: GamePokemon(species: "Mewtwo", level: 5)) == .compatible)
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

/// docs/specs/2026-12-02-hm-battle-moves.md: HM moves and Skill Swap run in local battles.
struct HiddenMachineBattleMoveTests {
    private func pokemon(_ species: String, move id: Int, level: Int = 50, ability: String? = nil) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = try ability.map { identifier in
            let entry = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == identifier })
            return GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 0, slot: 0, abilityId: entry.id,
                               identifier: entry.identifier, displayName: entry.displayName, supported: true)
        }
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })]
        return pet
    }

    @Test func everyCompatibleSpeciesCanLearnEveryMachineInTheBag() {
        for item in InventoryItem.allCases where item.technicalMachineMoveID != nil {
            #expect(MachineLearning.move(item) != nil, "\(item.rawValue) runs in local battles")
        }
        #expect(MachineLearning.status(.hm03, for: GamePokemon(species: "Rhydon", level: 42)) == .compatible)
        #expect(MachineLearning.status(.hm03, for: GamePokemon(species: "Rhyhorn", level: 42)) == .incompatible)
    }

    @Test func hiddenMachineMovesUseTheirHGSSValues() throws {
        let rules = Dictionary(uniqueKeysWithValues: LocalBattleCatalog.battle.moves.map { ($0.id, $0) })
        let surf = try #require(rules[57]), rockSmash = try #require(rules[249]), rockClimb = try #require(rules[431])
        #expect(surf.power == 95 && surf.accuracy == 100)
        #expect(rockSmash.statChanges.first?.stat == "defense" && rockSmash.statChanges.first?.change == -1 && rockSmash.statChance == 50)
        #expect(rockClimb.ailment == "confusion" && rockClimb.ailmentChance == 20 && rockClimb.accuracy == 85)
        #expect(rules[19]?.handler == "two-turn")
    }

    /// Effect 156 (Fly) shares Bounce's semi-invulnerable check: only Gust, Whirlwind, Thunder, Twister and Sky Uppercut hit.
    @Test func flyingUserDodgesOrdinaryMovesAndTakesDoubleGust() throws {
        var player = try pokemon("Pidgeot", move: 33)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 100), log: "")
        battle.localRandomState = 1; battle.opponentConditions = ["charging-move": 19]
        var hp = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == hp)

        var losses: [Int] = []
        for charging in [false, true] {
            var gust = try pokemon("Pidgeot", move: 16)
            battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 100), log: "")
            battle.localRandomState = 1
            if charging { battle.opponentConditions = ["charging-move": 19] }
            hp = battle.wild.hp
            LocalCombat.turn(player: &gust, battle: &battle, slot: 0)
            losses.append(hp - battle.wild.hp)
        }
        #expect(losses[0] > 0 && losses[1] > losses[0])
    }

    /// subscript_0143_SwapAbility: the swap lasts for the battle through each side's ability override.
    @Test func skillSwapExchangesAbilitiesAndFailsWhenNeitherHasOne() throws {
        var player = try pokemon("Mew", move: 285, ability: "synchronize")
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150, ability: "thick-fat"), log: "")
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(LocalAbilityEffects.copiedAbility(player, conditions: battle.playerConditions ?? [:])?.identifier == "thick-fat")
        #expect(LocalAbilityEffects.copiedAbility(battle.wild, conditions: battle.opponentConditions ?? [:])?.identifier == "synchronize")
        #expect(battle.log.contains("서로의 특성을 바꿨다!"))

        player = try pokemon("Mew", move: 285)
        battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.playerConditions?["ability-override"] == nil)
        #expect(battle.log.contains("그러나 실패했다!"))
    }
}
