import Foundation
import Testing
@testable import PetDomain

struct LocalAdvancedBattleIntegrationTests {
    private func pokemon(_ species: String = "Mew", moves: [Int]) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
        pet.ability = nil
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        return pet
    }

    private func battle(_ opponent: GamePokemon, own: [String: Int] = [:], other: [String: Int] = [:]) -> BattleState {
        var result = BattleState(wild: opponent, log: "")
        result.localRandomState = 1
        result.playerConditions = own; result.opponentConditions = other
        return result
    }

    private func game(_ party: [GamePokemon], battle: BattleState) throws -> TrainerGame {
        let encoder = JSONEncoder()
        var json = try #require(JSONSerialization.jsonObject(with: encoder.encode(TrainerGame())) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: encoder.encode(party))
        json["activeID"] = try #require(party.first).id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: encoder.encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func substituteAbsorbsDirectDamageAndBlocksStatusWithoutDamagingOwner() throws {
        for move in [33, 86] {
            var player = try pokemon(moves: [move])
            let opponent = try pokemon("Snorlax", moves: [150])
            var current = battle(opponent, other: ["substitute-hp": 100])
            LocalCombat.turn(player: &player, battle: &current, slot: 0)
            #expect(current.wild.hp == opponent.hp)
            #expect(current.wild.status == nil)
            if move == 33 { #expect((current.opponentConditions?["substitute-hp"] ?? 0) < 100) }
            else { #expect(current.opponentConditions?["substitute-hp"] == 100) }
            #expect(player.moves[0].pp == player.moves[0].maxPP - 1)
        }
    }

    @Test func disableEncoreAndTauntRejectActionsBeforeConsumingPP() throws {
        for conditions in [["disable": 33, "disable-turns": 4], ["encore": 150, "encore-turns": 4], ["taunt": 4]] {
            let id = conditions["taunt"] == nil ? 33 : 150
            var player = try pokemon(moves: [id])
            var current = battle(try pokemon("Snorlax", moves: [150]), own: conditions)
            var pages: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &current, slot: 0) { pages.append($0) }
            #expect(player.moves[0].pp == player.moves[0].maxPP)
            #expect(!pages.contains { $0.playerActs && $0.move?.moveId == id })
        }
    }

    @Test func foresightAllowsNormalAttackToHitGhost() throws {
        var ordinary = try pokemon(moves: [33])
        var identified = ordinary
        let ghost = try pokemon("Gengar", moves: [150])
        var immune = battle(ghost)
        var visible = battle(ghost, other: ["foresight": 1])
        LocalCombat.turn(player: &ordinary, battle: &immune, slot: 0)
        LocalCombat.turn(player: &identified, battle: &visible, slot: 0)
        #expect(immune.wild.hp == ghost.hp)
        #expect(visible.wild.hp < ghost.hp)
    }

    @Test func magicCoatReflectsActualStatusOntoOriginalAttacker() throws {
        var player = try pokemon(moves: [277])
        var current = battle(try pokemon("Snorlax", moves: [86]))
        var pages: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &current, slot: 0) { pages.append($0) }
        #expect(player.status == nil)
        #expect(current.wild.status != nil)
        #expect(pages.contains { $0.message.contains("되받아쳤다") })
        #expect(current.wild.moves[0].pp == current.wild.moves[0].maxPP - 1)
    }

    @Test func sleepTalkCallsMoveWithOnePPChargeAndSeparateMovePages() throws {
        var player = try pokemon(moves: [214, 33])
        player.status = .sleep
        var current = battle(try pokemon("Snorlax", moves: [150]), own: ["sleep": 4])
        var pages: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &current, slot: 0) { pages.append($0) }
        #expect(player.moves[0].pp == player.moves[0].maxPP - 1)
        #expect(player.moves[1].pp == player.moves[1].maxPP)
        #expect(pages.filter { $0.playerActs && $0.move != nil }.map { $0.move!.moveId } == [214, 33])
        #expect(current.wild.hp < current.wild.maxHP)
    }

    @Test func mimicTemporaryMoveRestoresWhenBattleEnds() throws {
        let player = try pokemon(moves: [102])
        let current = battle(try pokemon("Snorlax", moves: [33]), other: ["last-used-move": 33])
        var trainer = try game([player], battle: current)
        trainer.performLocalCommand("strike", item: "0")
        #expect(trainer.active?.moves[0].moveId == 33)
        trainer.performLocalCommand("runAway")
        #expect(trainer.active?.moves[0].moveId == 102)
        #expect(trainer.active?.temporaryBattleForm == nil)
    }

    @Test func transformCopiesBattleAppearanceAndStatsButRetainsProgressionIdentity() throws {
        let player = try pokemon(moves: [144])
        let opponent = try pokemon("Snorlax", moves: [150])
        var trainer = try game([player], battle: battle(opponent))
        trainer.performLocalCommand("strike", item: "0")
        let transformed = try #require(trainer.active)
        #expect(transformed.name == player.name)
        #expect(transformed.progression.profile.experience == player.progression.profile.experience)
        #expect(transformed.battleAppearanceName == opponent.name)
        #expect(transformed.serverStats?.values.dropFirst() == opponent.serverStats?.values.dropFirst())
        trainer.performLocalCommand("runAway")
        #expect(trainer.active?.battleAppearanceName == player.name)
        #expect(trainer.active?.serverStats == player.serverStats)
        #expect(trainer.active?.moves[0].moveId == 144)
    }

    @Test func batonPassDefersReplacementUntilUserChoosesAndPreservesStages() throws {
        let player = try pokemon(moves: [226])
        let bench = try pokemon("Bulbasaur", moves: [150])
        var current = battle(try pokemon("Snorlax", moves: [150]), own: ["substitute-hp": 20])
        current.playerStages = ["attack": 2]
        var trainer = try game([player, bench], battle: current)
        trainer.performLocalCommand("strike", item: "0")
        #expect(trainer.activeID == player.id)
        #expect(trainer.battle?.pendingPlayerSwitch == "baton-pass")
        trainer.performLocalCommand("switchGym", pokemonID: bench.id)
        #expect(trainer.activeID == bench.id)
        #expect(trainer.battle?.pendingPlayerSwitch == nil)
        #expect(trainer.battle?.playerStages?["attack"] == 2)
        #expect(trainer.battle?.playerConditions?["substitute-hp"] == 20)
    }

    @Test func entryHazardsApplyBeforeHealingWishAndWishCuresEntrant() throws {
        let player = try pokemon(moves: [150])
        var bench = try pokemon("Bulbasaur", moves: [150])
        bench.hp /= 2; bench.status = .paralysis
        var trainer = try game([player, bench], battle: battle(try pokemon("Snorlax", moves: [150]), own: ["spikes": 1, "healing-wish": 1]))
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("switchGym", pokemonID: bench.id) { pages.append($0) }
        #expect(trainer.active?.hp == bench.maxHP)
        #expect(trainer.active?.status == nil)
        #expect(trainer.battle?.playerConditions?["healing-wish"] == nil)
        let wish = try #require(pages.firstIndex { $0.message.contains("치유소원") })
        #expect(wish > 0)
        #expect(pages[wish - 1].player.hp < bench.hp)
    }

    @Test func roarEndsWildBattleWithoutOpeningPlayerReplacement() throws {
        let player = try pokemon(moves: [46])
        var trainer = try game([player], battle: battle(try pokemon("Snorlax", moves: [150])))
        trainer.performLocalCommand("strike", item: "0")
        #expect(trainer.battle == nil)
        #expect(trainer.activeID == player.id)
    }

    @Test func aromatherapyCuresBenchedPokemonThroughTrainerGame() throws {
        let player = try pokemon(moves: [312])
        var bench = try pokemon("Bulbasaur", moves: [150])
        bench.status = .paralysis
        var trainer = try game([player, bench], battle: battle(try pokemon("Snorlax", moves: [150])))
        trainer.performLocalCommand("strike", item: "0")
        #expect(trainer.pokemon.allSatisfy { $0.status == nil })
        #expect(trainer.active?.moves[0].pp == player.moves[0].maxPP - 1)
    }
}
