import Foundation
import Testing
@testable import PetDomain

struct EvolutionCommandTests {
    /// A local adventure whose Pokémon are replaced by `party`, optionally in a wild battle.
    private func game(party: [GamePokemon], battle: Bool = false) throws -> TrainerGame {
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        if battle {
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
                BattleState(wild: GamePokemon(species: "Rattata", level: 5), log: "")))
        }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func local(_ species: String, level: Int, evolving: Bool) -> GamePokemon {
        var pokemon = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 7)
        pokemon.refreshLocalStats(random: &random)
        if evolving {
            pokemon.progression.applyLocalExperience(100)
            pokemon.refreshLocalStats(random: &random)
        }
        return pokemon
    }

    @Test func waitingEvolutionsAreOfferedInPartyOrderAndEvolveByID() throws {
        let lead = local("Pikachu", level: 20, evolving: false)
        let second = local("Bulbasaur", level: 15, evolving: true)
        let third = local("Charmander", level: 15, evolving: true)
        var game = try game(party: [lead, second, third])
        #expect(game.pendingEvolutionPokemonID == second.id)

        game.acceptEvolution(of: second.id)
        #expect(game.pokemon[1].name == "Ivysaur" && game.pokemon[1].serverStats?.dexNumber == 2)
        #expect(game.pokemon[0].name == "Pikachu")
        #expect(game.pendingEvolutionPokemonID == third.id)

        // Declined: nothing waits until the next level-up offers it again.
        game.cancelEvolution(of: third.id)
        #expect(game.pokemon[2].name == "Charmander" && game.pendingEvolutionPokemonID == nil)
        var declined = game.pokemon[2]
        declined.progression.applyLocalExperience(100)
        #expect(declined.progression.pendingEvolution?.targetSpeciesName == "Charmeleon")
    }

    @Test func localPokemonEvolvesDuringABattleKeepingDamageAndItsBattleOnlyForm() throws {
        var fighter = local("Bulbasaur", level: 15, evolving: true)
        fighter.hp -= 10
        let damaged = fighter.hp, previousMaximum = fighter.maxHP
        // A type change in progress keeps its battle-only fields; the permanent form underneath evolves.
        fighter.beginTemporaryBattleForm()
        fighter.battleTypes = ["water"]
        var game = try game(party: [fighter], battle: true)

        game.acceptEvolution(of: fighter.id)

        let evolved = game.pokemon[0]
        #expect(game.battle != nil && evolved.name == "Ivysaur" && evolved.progression.pendingEvolution == nil)
        #expect(evolved.battleTypes == ["water"])
        #expect(evolved.temporaryBattleForm?.stats?.dexNumber == 2)
        #expect(evolved.maxHP > previousMaximum && evolved.hp == damaged + evolved.maxHP - previousMaximum)
    }

    @Test func nonLocalPokemonStillWaitsUntilTheBattleIsOver() throws {
        var fighter = GamePokemon(species: "Bulbasaur", level: 15)
        fighter.progression.applyLocalExperience(100)
        var game = try game(party: [fighter], battle: true)
        game.acceptEvolution(of: fighter.id)
        #expect(game.pokemon[0].name == "Bulbasaur" && game.pokemon[0].progression.pendingEvolution != nil)
    }

    @Test func queuedDialogueShowsTheEvolvedPokemonWithItsGainedHP() throws {
        var fighter = local("Bulbasaur", level: 15, evolving: true)
        fighter.hp -= 10
        var game = try game(party: [fighter], battle: true)
        let foe = GamePokemon(species: "Onix", level: 14)
        var hurt = fighter; hurt.hp -= 5
        let queued = LocalBattleStep(player: hurt, opponent: foe, message: "이상해씨의 방어가 떨어졌다!", initialPlayerHP: fighter.hp)

        game.acceptEvolution(of: fighter.id)
        let evolved = game.pokemon[0], gained = evolved.maxHP - fighter.maxHP
        let shown = queued.showing(evolved: evolved, from: fighter)

        #expect(shown.id == queued.id && shown.player.name == "Ivysaur")
        #expect(shown.player.hp == hurt.hp + gained && shown.initialPlayerHP == fighter.hp + gained)
        #expect(shown.message == "이상해풀의 방어가 떨어졌다!" && shown.opponent == foe)
    }
}
