import Foundation
import Testing
@testable import PetDomain

/// What a nearby trade may bring in (spec 2026-11-23-offline-save-and-trade-protection). Normal play first: a check
/// that refuses a Pokémon the game itself produced would break trading for everyone.
struct PokemonLegalityTests {
    private func pokemon(_ species: String, level: Int, seed: UInt64 = 7) -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: seed)
        pet.refreshLocalStats(random: &random)
        return pet
    }

    /// Re-encodes with one JSON field of one move changed: the wire is where a forger works.
    private func forged(_ pet: GamePokemon, move index: Int = 0, _ change: (inout [String: Any]) -> Void) throws -> GamePokemon {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pet)) as? [String: Any])
        var moves = try #require(json["moves"] as? [[String: Any]])
        change(&moves[index])
        json["moves"] = moves
        return try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func definition(_ id: Int) throws -> GameMove {
        var move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })
        move.applyLocalSupport()
        return move
    }

    @Test func everySpeciesAsTheGameMakesItPassesUnchanged() {
        for species in KantoSpecies.catalog {
            for level in [5, 30, 100] {
                let pet = pokemon(species.name, level: level, seed: UInt64(species.dexNumber * 100 + level))
                #expect(PokemonLegality.verified(pet) == pet, "\(species.name) Lv.\(level)")
            }
        }
    }

    /// Lineage follows the catalogue's earlier stages (PokeAPI `evolves_from_species_id`), baby Pokémon included;
    /// `through` leaves out stages an app with fewer species would not know.
    /// Smeargle keeps a sketched move (`BtlCmd_TrySketch`), but never Struggle, and other species gain nothing.
    @Test func onlySmeargleKeepsSketchedMoves() throws {
        var smeargle = pokemon("Smeargle", level: 30)
        smeargle.moves = [try definition(33)]
        #expect(smeargle.followsGameRules)
        smeargle.moves = [try definition(165)]
        #expect(!smeargle.followsGameRules)
        var abra = pokemon("Abra", level: 30)
        abra.moves = [try definition(33)]
        #expect(!abra.followsGameRules)
    }

    @Test func lineageFollowsEveryEarlierStage() {
        let expected: [Int: Set<Int>] = [154: [152, 153, 154], 212: [123, 212], 197: [133, 197], 242: [113, 242],
            26: [172, 25, 26], 36: [173, 35, 36], 40: [174, 39, 40], 106: [236, 106], 237: [236, 237], 124: [238, 124],
            125: [239, 125], 126: [240, 126], 169: [41, 42, 169], 186: [60, 61, 186], 230: [116, 117, 230]]
        for (dex, stages) in expected { #expect(PokemonLegality.lineage(of: dex) == stages, "dex \(dex)") }
        #expect(PokemonLegality.lineage(of: 26, through: 151) == [25, 26])
    }

    @Test func aPokemonKeepsMovesFromEarlierStagesAndFromMachinesButNotFromLaterStages() throws {
        var charmeleon = pokemon("Charmeleon", level: 20)
        let lineage = PokemonLegality.lineage(of: 5)
        #expect(lineage == [4, 5] && PokemonLegality.lineage(of: 68) == [66, 67, 68])
        let raichuLineage = PokemonLegality.lineage(of: 26)
        #expect(raichuLineage == [172, 25, 26])
        var raichu = pokemon("Raichu", level: 20)
        let pikachuMove = try #require(PokemonLegality.levelUpMoves(lineage: raichuLineage, level: 20)
            .subtracting(PokemonLegality.levelUpMoves(lineage: [26], level: 20)).first)
        raichu.moves[0] = try definition(pikachuMove)
        #expect(PokemonLegality.verified(raichu) != nil)
        // Only Charmander learns this by level 20: kept after a late evolution.
        let own = PokemonLegality.levelUpMoves(lineage: [5], level: 20), withEarlier = PokemonLegality.levelUpMoves(lineage: lineage, level: 20)
        if let earlier = withEarlier.subtracting(own).first {
            charmeleon.moves[0] = try definition(earlier)
            #expect(PokemonLegality.verified(charmeleon) != nil)
        }
        // A move Charizard learns later, or Charmeleon itself above this level, is not available yet.
        let later = try #require(PokemonLegality.levelUpMoves(lineage: [4, 5, 6], level: 100)
            .subtracting(withEarlier).subtracting(PokemonLegality.machineMoves(lineage: lineage)).first)
        charmeleon.moves[0] = try definition(later)
        #expect(PokemonLegality.verified(charmeleon) == nil)
        // A TM the species is compatible with is fine; one it is not compatible with is refused.
        let machines = PokemonLegality.machineMoves(lineage: lineage)
        let compatible = try #require(machines.subtracting(withEarlier).first)
        charmeleon.moves[0] = try definition(compatible)
        #expect(PokemonLegality.verified(charmeleon) != nil)
        let everyMachine = Set(InventoryItem.allCases.filter { MachineLearning.move($0) != nil }.compactMap(\.technicalMachineMoveID))
        let incompatible = try #require(everyMachine.subtracting(machines).subtracting(PokemonLegality.levelUpMoves(lineage: lineage, level: 100)).first)
        charmeleon.moves[0] = try definition(incompatible)
        #expect(PokemonLegality.verified(charmeleon) == nil)
    }

    @Test func moveDefinitionsComeFromThisAppAndPPStaysWithinTheGameLimits() throws {
        let squirtle = pokemon("Squirtle", level: 30)
        let original = squirtle.moves[0]
        // A claimed power, type or name does not survive: the move is rebuilt from its ID.
        let boosted = try forged(squirtle) { $0["power"] = 250; $0["type"] = "dragon"; $0["displayName"] = "?" }
        #expect(boosted.moves[0].power == 250)
        #expect(PokemonLegality.verified(boosted)?.moves[0] == original)
        // Remaining PP is the player's: empty and full are both fine, more than full is not.
        #expect(PokemonLegality.verified(try forged(squirtle) { $0["pp"] = 0 })?.moves[0].pp == 0)
        #expect(PokemonLegality.verified(try forged(squirtle) { $0["pp"] = original.maxPP + 1 }) == nil)
        // PP Ups: a base of `basePP` with two PP Ups has exactly basePP + 2 × (basePP / 5).
        let raised = original.basePP + 2 * (original.basePP / 5)
        let twoUps = try forged(squirtle) { $0["ppUps"] = 2; $0["maxPP"] = raised; $0["pp"] = raised }
        #expect(PokemonLegality.verified(twoUps)?.moves[0].maxPP == raised)
        #expect(PokemonLegality.verified(try forged(squirtle) { $0["ppUps"] = 2; $0["maxPP"] = raised + 1; $0["pp"] = raised + 1 }) == nil)
        #expect(PokemonLegality.verified(try forged(squirtle) { $0["ppUps"] = 4 }) == nil)
        #expect(PokemonLegality.verified(try forged(squirtle) { $0["moveId"] = 99_999; $0["name"] = "Nothing" }) == nil)
        // The same move twice, no moves, and more than four are not movesets.
        var twice = squirtle; twice.moves[1] = twice.moves[0]
        var none = squirtle; none.moves = []
        var five = squirtle; five.moves.append(try definition(try #require(PokemonLegality.machineMoves(lineage: [7]).first)))
        #expect(PokemonLegality.verified(twice) == nil && PokemonLegality.verified(none) == nil)
        #expect(five.moves.count < 5 || PokemonLegality.verified(five) == nil)
    }

    @Test func statsAndAbilityAreRecomputedAndImpossibleChoicesAreRefused() throws {
        let machoke = pokemon("Machoke", level: 30)
        func edited(_ change: (inout [String: Any]) -> Void) throws -> GamePokemon {
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(machoke)) as? [String: Any])
            change(&json)
            return try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
        }
        func stats(_ json: [String: Any], _ change: (inout [String: Any]) -> Void) -> [String: Any] {
            var stats = json["serverStats"] as! [String: Any]; change(&stats); return stats
        }
        // Inflated stat values are replaced by what the species, level, IVs and nature give.
        let inflated = try edited { json in json["serverStats"] = stats(json) { $0["values"] = [machoke.maxHP, 999, 999, 999, 999, 999] } }
        #expect(PokemonLegality.verified(inflated) == machoke)
        // HP above the real maximum cannot be carried in behind a claimed one.
        let overfull = try edited { json in
            json["serverStats"] = stats(json) { $0["values"] = [900, 1, 1, 1, 1, 1] }
            json["hp"] = 900
        }
        #expect(PokemonLegality.verified(overfull) == nil)
        #expect(PokemonLegality.verified(try edited { json in json["serverStats"] = stats(json) { $0["ivs"] = [32, 0, 0, 0, 0, 0] } }) == nil)
        #expect(PokemonLegality.verified(try edited { json in json["serverStats"] = stats(json) { $0["nature"] = "mighty" } }) == nil)
        // An ability of another species is refused; a claimed name for a real one is replaced.
        let foreign = try #require(LocalBattleCatalog.abilities.abilities.first { ability in
            !(LocalBattleCatalog.abilities.species["67"] ?? []).contains { $0.abilityId == ability.id } })
        #expect(PokemonLegality.verified(try edited { json in
            var ability = json["ability"] as! [String: Any]; ability["abilityId"] = foreign.id; json["ability"] = ability }) == nil)
        let renamed = try edited { json in var ability = json["ability"] as! [String: Any]; ability["displayName"] = "?"; json["ability"] = ability }
        #expect(PokemonLegality.verified(renamed) == machoke)
        #expect(PokemonLegality.verified(try edited { $0["nickname"] = "12345678901" }) == nil)
        #expect(PokemonLegality.verified(try edited { $0["heldItem"] = "no-such-item" }) == nil)
    }

    @Test func aMoveWaitingToBeLearnedMustAlsoBeOneTheSpeciesLearns() throws {
        var abra = pokemon("Abra", level: 30)
        let learning = try #require(abra.learning)
        let impossible = try definition(try #require(PokemonLegality.levelUpMoves(lineage: [150], level: 100)
            .subtracting(PokemonLegality.levelUpMoves(lineage: [63], level: 100)).first))
        abra.learning = MoveLearningState(catalogVersion: learning.catalogVersion, level: learning.level, species: learning.species,
                                          processed: learning.processed, pending: [impossible])
        #expect(PokemonLegality.verified(abra) == nil)
        abra.learning = MoveLearningState(catalogVersion: learning.catalogVersion, level: 31, species: learning.species,
                                          processed: learning.processed, pending: [])
        #expect(PokemonLegality.verified(abra) == nil)
    }

    /// A Pokémon stored without stats gets them from the receiving app, never from the sender.
    @Test func aPokemonWithoutStoredStatsIsGivenStatsByTheReceiver() throws {
        let bare = GamePokemon(species: "Pidgey", level: 12)
        let first = try #require(PokemonLegality.verified(bare)), second = try #require(PokemonLegality.verified(bare))
        #expect(first == second && first.serverStats != nil && first.moves == bare.moves && first.id == bare.id)
        #expect(LocalGameSaveStore.isLegal(first))
    }
}
