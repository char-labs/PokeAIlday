import Foundation
import Testing
@testable import PetDomain

/// HGSS has no separate lead: outside battle the first healthy party member goes out.
struct BattleLeadRestorationTests {
    private func pokemon(_ species: String, move: Int, level: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    /// Magikarp leads, Charmander is benched, a weak wild Caterpie is waiting.
    private func game() throws -> (TrainerGame, lead: GamePokemon, bench: GamePokemon) {
        let lead = try pokemon("Magikarp", move: 150, level: 10)
        let bench = try pokemon("Charmander", move: 52, level: 60)
        let wild = try pokemon("Caterpie", move: 33, level: 2)
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([lead, bench]))
        json["activeID"] = lead.id.uuidString
        json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WildEncounter(pokemon: wild, createdAt: Date())))
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        game.startBattle()
        try #require(game.battle != nil)
        game.performLocalCommand("switchGym", pokemonID: bench.id)
        try #require(game.activeID == bench.id)
        return (game, lead, bench)
    }

    @Test func leadReturnsAfterTheSwitchedInPokemonWins() throws {
        var (game, lead, _) = try game()
        for _ in 0..<10 where game.battle != nil { game.performLocalCommand("strike", item: "0") }
        #expect(game.battle == nil)
        #expect(game.activeID == lead.id)
    }

    @Test func leadReturnsAfterRunningAwayFromASwitchedBattle() throws {
        var (game, lead, _) = try game()
        game.performLocalCommand("runAway")
        #expect(game.battle == nil)
        #expect(game.activeID == lead.id)
    }

    @Test func faintedLeadStandsAsideUntilHealed() throws {
        var (game, lead, bench) = try game()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        var party = try #require(json["pokemon"] as? [[String: Any]])
        party[0]["hp"] = 0
        json["pokemon"] = party
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(game.pokemon.first { $0.id == lead.id }?.hp == 0)
        game.performLocalCommand("runAway")
        #expect(game.activeID == bench.id)
        #expect(game.pokemon.map(\.id) == [lead.id, bench.id])
        game.performLocalCommand("rest")
        #expect(game.activeID == lead.id)
    }

    @Test func makingALeadMovesItToTheFirstSlot() throws {
        var (game, lead, bench) = try game()
        game.performLocalCommand("runAway")
        game.chooseActive(bench.id)
        #expect(game.pokemon.map(\.id) == [bench.id, lead.id])
        #expect(game.activeID == bench.id)
    }

    @Test func oldSavesKeepTheirChosenLeadByMovingItToTheFront() throws {
        let (game, lead, bench) = try game()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json.removeValue(forKey: "battle")
        json["activeID"] = bench.id.uuidString
        let loaded = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded.pokemon.map(\.id) == [bench.id, lead.id])
        #expect(loaded.activeID == bench.id)
    }
}
