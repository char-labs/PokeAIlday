import Foundation
import Testing
@testable import PetDomain

/// Spec 2026-12-15-wild-first-stage-variety. Not in HGSS: an app choice, so there is no original function to cite.
struct LocalWildVarietyTests {
    @Test func firstStagesSeenInTheLastFiveWildsDoNotAppear() throws {
        let game = try readyGame(level: 5)
        let seen = Set((0..<UInt64(500)).compactMap { encounter(game, seed: $0) })
        let resting = Array(seen.filter { LocalWildEvolution.restsAfterAppearing($0) }.sorted().prefix(5))
        #expect(resting.count == 5)
        var recent = game
        recent.recentWildSpecies = resting
        for seed in 0..<UInt64(2_000) {
            let dex = try #require(encounter(recent, seed: seed))
            #expect(!resting.contains(dex), "seed \(seed)")
        }
    }

    @Test func theRecordKeepsTheLastFiveWildSpeciesAndSurvivesSaving() throws {
        var game = try readyGame(level: 5)
        game.recentWildSpecies = [16, 19, 21, 10, 13]
        let created = game.createLocalEncounter(now: Date(), seed: 7)
        #expect(created)
        let dex = try #require(game.pendingEncounter?.pokemon.serverStats?.dexNumber)
        #expect(game.recentWildSpecies == [19, 21, 10, 13, dex])
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.recentWildSpecies == game.recentWildSpecies)
    }

    @Test func evolvedAndRareSpeciesNeverRest() {
        #expect(LocalWildEvolution.restsAfterAppearing(16))   // Pidgey, common first stage
        #expect(!LocalWildEvolution.restsAfterAppearing(17))  // Pidgeotto, an evolved form
        #expect(!LocalWildEvolution.restsAfterAppearing(1))   // Bulbasaur, rare
        #expect(!LocalWildEvolution.restsAfterAppearing(128)) // Tauros, does not evolve
    }

    private func encounter(_ game: TrainerGame, seed: UInt64) -> Int? {
        var copy = game
        copy.localWildEncountersSinceTrainer = 0
        guard copy.createLocalEncounter(now: Date(), seed: seed) else { return nil }
        return copy.pendingEncounter?.pokemon.serverStats?.dexNumber
    }

    private func readyGame(level: Int) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        let party = [GamePokemon(species: "Bulbasaur", level: level)]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        json["encounterXP"] = TrainerGame.localEncounterCredits
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
