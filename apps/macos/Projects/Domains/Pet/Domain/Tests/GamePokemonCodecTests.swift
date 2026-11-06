import Foundation
import Testing
@testable import PetDomain

struct GamePokemonCodecTests {
    @Test func legacyOptionalFieldsAndRequiredFieldsKeepTheirDecodingContract() throws {
        let original = GamePokemon(species: "Bulbasaur")
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        for key in ["status", "serverStats", "learning", "ability"] { fields.removeValue(forKey: key) }
        let decoded = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(decoded.id == original.id && decoded.moves == original.moves)
        #expect(decoded.status == nil && decoded.serverStats == nil && decoded.learning == nil && decoded.ability == nil)
        fields.removeValue(forKey: "hp")
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: fields))
        }
    }
}
