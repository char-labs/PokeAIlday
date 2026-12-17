import Foundation
import Testing
@testable import PetDomain

struct ServerPokemonTests {
    @Test func serverIndividualSurvivesSaveRoundTripAndDeterminesMaximumHP() throws {
        let pokemon = GamePokemon(species: "Bulbasaur", level: 50)
        var document = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pokemon)) as? [String: Any])
        document["serverStats"] = [
            "catalogVersion": "hgss-wild-v1", "dexNumber": 1,
            "ivs": [31, 31, 31, 31, 31, 31], "nature": "hardy",
            "values": [120, 69, 69, 85, 85, 65], "captureRate": 45,
        ]
        let decoded = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: document))
        #expect(decoded.maxHP == 120)
        #expect(decoded.baseCatchRate == 45)
        let restored = try JSONDecoder().decode(GamePokemon.self, from: JSONEncoder().encode(decoded))
        #expect(restored.id == pokemon.id)
        #expect(restored.serverStats == decoded.serverStats)
    }

    @Test func missingCaptureRatesUseSpeciesData() throws {
        #expect(KantoSpecies.catalog.count == 151)
        // #152-251 are catalog data only until GamePokemon can resolve them (Johto stage 2).
        for row in LocalBattleCatalog.stats.species where row.dexNumber <= KantoSpecies.catalog.count {
            #expect(GamePokemon(species: row.name).baseCatchRate == row.captureRate)
        }
        let mew = GamePokemon(species: "Mew")
        #expect(mew.baseCatchRate == 45)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(mew)) as? [String: Any])
        var stats: [String: Any] = ["catalogVersion": "local-v1", "dexNumber": 151, "ivs": [0,0,0,0,0,0],
                                   "nature": "hardy", "values": [26,15,15,15,15,15]]
        for savedRate in [nil, 75] as [Int?] {
            stats["captureRate"] = savedRate
            json["serverStats"] = stats
            let restored = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
            #expect(restored.baseCatchRate == (savedRate ?? 45))
            #expect(restored.maxHP == 26)
        }
    }

    @Test func legacyPokemonRemainsReadableWithoutInventingIVs() throws {
        let legacy = GamePokemon(species: "Squirtle")
        let restored = try JSONDecoder().decode(GamePokemon.self, from: JSONEncoder().encode(legacy))
        #expect(restored.serverStats == nil)
        #expect(restored.hp == legacy.hp)
    }
}
