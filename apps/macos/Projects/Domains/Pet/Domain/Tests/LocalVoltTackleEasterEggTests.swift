import Foundation
import Testing
@testable import PetDomain

/// Spec 2026-12-07-wild-pikachu-volt-tackle: an app easter egg, not an HGSS rule.
struct LocalVoltTackleEasterEggTests {
    private func wild(_ species: String, level: Int) -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 7)
        pet.refreshLocalStats(random: &random)
        return pet
    }

    @Test func aLevelTwentyPikachuKnowsVoltTackleOneTimeInAHundredInPlaceOfOneMove() throws {
        let original = wild("Pikachu", level: 20)
        #expect(original.moves.count == 4)
        var hits = 0
        var slots = Set<Int>()
        for seed in UInt64(0)..<20_000 {
            var pet = original
            LocalWildEncounterPolicy.teachVoltTackle(to: &pet, seed: seed)
            guard pet.moves != original.moves else { continue }
            hits += 1
            let slot = try #require(pet.moves.firstIndex { $0.moveId == LocalWildEncounterPolicy.voltTackleMoveID })
            slots.insert(slot)
            #expect(pet.moves[slot].supported == true && pet.moves[slot].pp == pet.moves[slot].maxPP)
            for index in pet.moves.indices where index != slot { #expect(pet.moves[index] == original.moves[index]) }
        }
        #expect((160...240).contains(hits))
        #expect(slots == [0, 1, 2, 3])
    }

    @Test func belowLevelTwentyOrAnotherSpeciesNeverLearnsIt() {
        for (species, level) in [("Pikachu", 19), ("Raichu", 40), ("Rattata", 30)] {
            let original = wild(species, level: level)
            for seed in UInt64(0)..<2_000 {
                var pet = original
                LocalWildEncounterPolicy.teachVoltTackle(to: &pet, seed: seed)
                #expect(pet.moves == original.moves)
            }
        }
    }

    @Test func voltTackleIsLegalInATradeForPikachuAndTheRaichuItBecomes() throws {
        let move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == LocalWildEncounterPolicy.voltTackleMoveID })
        for (species, level, legal) in [("Pikachu", 20, true), ("Raichu", 30, true), ("Pikachu", 19, false), ("Rattata", 30, false)] {
            var pet = wild(species, level: level)
            pet.moves[0] = move
            #expect(pet.followsGameRules == legal, "\(species) Lv.\(level)")
        }
    }

    private func readyGame(levels: [Int]) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        let party = levels.map { GamePokemon(species: "Bulbasaur", level: $0) }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        json["encounterXP"] = TrainerGame.localEncounterCredits
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func aGeneratedWildPikachuCanCarryVoltTackle() throws {
        var ready = try readyGame(levels: [22, 22, 22])
        // Pikachu joins the local pool at one badge.
        ready.applyGymBattleResult(.init(badge: GymBadge.allCases[0], outcome: .victory))
        var found = false
        for seed in UInt64(0)..<400_000 where !found {
            // Same stream as the egg: skip seeds whose roll misses before generating the encounter.
            var roll = LocalBattleRandom(state: seed ^ 0x564F_4C54_5441_434B)
            guard roll.next(100) == 0 else { continue }
            var game = ready
            guard game.createLocalEncounter(now: Date(), seed: seed), let pet = game.pendingEncounter?.pokemon,
                  pet.name == "Pikachu", pet.progression.profile.level >= 20 else { continue }
            #expect(pet.moves.contains { $0.moveId == LocalWildEncounterPolicy.voltTackleMoveID })
            found = true
        }
        #expect(found)
    }
}
