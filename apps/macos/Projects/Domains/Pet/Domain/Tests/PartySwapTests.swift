import Foundation
import Testing
@testable import PetDomain

struct PartySwapTests {
    private func game(_ party: [GamePokemon], active: Int = 0, battle: BattleState? = nil) throws -> TrainerGame {
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[active].id.uuidString
        if let battle { json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle)) }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func swappingLaterSlotsKeepsTheRepresentative() throws {
        let party = ["Bulbasaur", "Squirtle", "Charmander"].map { GamePokemon(species: $0) }
        var trainer = try game(party)
        trainer.swapPokemon(party[1].id, party[2].id)
        #expect(trainer.pokemon.map(\.id) == [party[0].id, party[2].id, party[1].id])
        #expect(trainer.activeID == party[0].id)
    }

    @Test func aHealthyPokemonMovedIntoTheFirstSlotBecomesTheRepresentative() throws {
        let party = ["Bulbasaur", "Squirtle", "Charmander"].map { GamePokemon(species: $0) }
        var trainer = try game(party, active: 1)
        trainer.swapPokemon(party[2].id, party[0].id)
        #expect(trainer.pokemon.map(\.id) == [party[2].id, party[1].id, party[0].id])
        #expect(trainer.activeID == party[2].id)
    }

    @Test func aFaintedPokemonMovesButDoesNotBecomeTheRepresentative() throws {
        var party = ["Bulbasaur", "Squirtle"].map { GamePokemon(species: $0) }
        party[1].hp = 0
        var trainer = try game(party)
        trainer.swapPokemon(party[0].id, party[1].id)
        #expect(trainer.pokemon.map(\.id) == [party[1].id, party[0].id])
        #expect(trainer.activeID == party[0].id)
    }

    @Test func sameSlotUnknownPokemonAndBattleLeaveTheOrder() throws {
        let party = ["Bulbasaur", "Squirtle"].map { GamePokemon(species: $0) }
        var trainer = try game(party)
        let before = trainer
        trainer.swapPokemon(party[0].id, party[0].id)
        trainer.swapPokemon(party[0].id, UUID())
        #expect(trainer == before)
        var fighting = try game(party, battle: BattleState(wild: GamePokemon(species: "Pidgey"), log: ""))
        fighting.swapPokemon(party[0].id, party[1].id)
        #expect(fighting.pokemon.map(\.id) == party.map(\.id))
    }
}
