import Foundation
import Testing
@testable import PetDomain

struct GameAbilityTests {
    @Test func descriptorRoundTripsAndLegacyPokemonStillDecodes() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let original = GamePokemon(species: "Gengar", level: 30)
        let legacy = try decoder.decode(GamePokemon.self, from: encoder.encode(original))
        #expect(legacy.ability == nil)
        var assigned = original
        assigned.ability = GameAbility(catalogVersion: "hgss-battle-v3", dexNumber: 94, slot: 1,
            abilityId: 26, identifier: "levitate", displayName: "부유", supported: true)
        let restored = try decoder.decode(GamePokemon.self, from: encoder.encode(assigned))
        #expect(restored.ability == assigned.ability)
        #expect(restored.id == original.id && restored.hp == original.hp)
        #expect(restored.ability?.summary == "부유")
        let unsupported = GameAbility(catalogVersion: "hgss-battle-v3", dexNumber: 1, slot: 1,
            abilityId: 65, identifier: "overgrow", displayName: "심록", supported: false)
        #expect(unsupported.summary.contains("미지원"))
    }
}
