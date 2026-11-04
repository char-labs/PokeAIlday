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

    @Test func legacyPokemonRemainsReadableWithoutInventingIVs() throws {
        let legacy = GamePokemon(species: "Squirtle")
        let restored = try JSONDecoder().decode(GamePokemon.self, from: JSONEncoder().encode(legacy))
        #expect(restored.serverStats == nil)
        #expect(restored.hp == legacy.hp)
    }
}
