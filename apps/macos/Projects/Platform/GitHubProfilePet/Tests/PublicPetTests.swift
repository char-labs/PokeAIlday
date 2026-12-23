import Foundation
import Testing
@testable import GitHubProfilePet
@testable import PetDomain

struct PublicPetTests {
    private func game(_ party: [GamePokemon]) -> TrainerGame {
        var game = TrainerGame()
        game.pokemon = party
        return game
    }

    /// A level-up changes the published picture's nameplate; EXP alone is not shown, so nothing is published.
    @Test func aLevelUpNeedsPublishButExperienceDoesNot() throws {
        var pet = GamePokemon(species: "Pikachu", level: 10)
        let published = try #require(PublicPet(game: game([pet]), language: .korean))
        pet.progression = PetProgression(profile: PetProfile(speciesName: "Pikachu", level: 10, experience: 1030))
        #expect(PublicPet(game: game([pet]), language: .korean) == published)
        pet.progression = PetProgression(profile: PetProfile(speciesName: "Pikachu", level: 11, experience: 1100))
        #expect(PublicPet(game: game([pet]), language: .korean) != published)
    }

    /// With nobody in the party nothing is published and the last GIF stays.
    @Test func anEmptyPartyPublishesNothing() {
        #expect(PublicPet(game: TrainerGame(), language: .korean) == nil)
    }

    /// 2026-12-24 user request: the README shows the Pokémon the app shows, so a fainted first slot gives way to the
    /// next healthy one; with everybody fainted the first slot stays.
    @Test func aFaintedFirstSlotGivesWayToTheNextHealthyPokemon() throws {
        var first = GamePokemon(species: "Charmander", level: 12), second = GamePokemon(species: "Pidgey", level: 8)
        #expect(PublicPet(game: game([first, second]), language: .english)?.appearanceName == "Charmander")
        first.hp = 0
        second.shiny = true
        let party = game([first, second])
        #expect(party.active?.name == "Pidgey")
        #expect(PublicPet(game: party, language: .english)
            == PublicPet(appearanceName: "Pidgey", isShiny: true, isFemale: second.gender == .female, level: 8, language: "en"))
        second.hp = 0
        #expect(PublicPet(game: game([first, second]), language: .english)?.appearanceName == "Charmander")
    }

    /// Sending out another Pokémon in battle changes nothing on the profile.
    @Test func switchingInBattleKeepsTheLead() throws {
        var party = game([GamePokemon(species: "Charmander", level: 12), GamePokemon(species: "Pidgey", level: 8)])
        party.battle = BattleState(wild: GamePokemon(species: "Rattata", level: 3), log: "")
        party.activeID = party.pokemon[1].id
        #expect(party.active?.name == "Pidgey" && party.lead?.name == "Charmander")
    }
}
