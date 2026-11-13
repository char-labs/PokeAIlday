import Foundation
import Testing
@testable import PetDomain

struct LocalWildLevelTests {
    private func readyGame(levels: [Int]) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        let party = levels.map { GamePokemon(species: "Bulbasaur", level: $0) }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        json["encounterXP"] = 100
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func newEncountersUseTheLowerMedianWindowAndKeepSpeciesFloors() throws {
        for levels in [[1], [5], [20], [100], [5, 20, 90], [5, 19, 21, 90]] {
            let sorted = levels.sorted()
            let median = sorted.count.isMultiple(of: 2)
                ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2 : sorted[sorted.count / 2]
            var observed = Set<Int>()
            for seed in UInt64(1)...100 {
                var game = try readyGame(levels: levels)
                let created = game.createLocalEncounter(now: Date(timeIntervalSince1970: 1_000_000), seed: seed)
                #expect(created)
                let wild = try #require(game.pendingEncounter?.pokemon)
                let dex = try #require(KantoSpecies.species(named: wild.name)?.dexNumber)
                let floor = try #require(LocalBattleCatalog.encounters.species.first { $0.dexNumber == dex }?.minimumLevel)
                let level = wild.progression.profile.level
                #expect(level >= max(floor, max(2, median - 4)))
                #expect(level <= max(floor, max(2, median)))
                observed.insert(level)
            }
            if median == 20 { #expect(observed == Set(16...20)) }
        }
    }

    @Test func aPendingEncounterIsNotRegenerated() throws {
        var game = try readyGame(levels: [20])
        let now = Date(timeIntervalSince1970: 1_000_000)
        let created = game.createLocalEncounter(now: now, seed: 1)
        #expect(created)
        let existing = try #require(game.pendingEncounter)
        let recreated = game.createLocalEncounter(now: now.addingTimeInterval(300), seed: 100)
        #expect(!recreated)
        #expect(game.pendingEncounter == existing)
    }
}
