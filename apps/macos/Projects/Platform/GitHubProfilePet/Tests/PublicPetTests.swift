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
        #expect(!PublicPet.needsPublish(current: PublicPet(game: game([pet]), language: .korean), published: published))
        pet.progression = PetProgression(profile: PetProfile(speciesName: "Pikachu", level: 11, experience: 1100))
        #expect(PublicPet.needsPublish(current: PublicPet(game: game([pet]), language: .korean), published: published))
    }

    /// With nobody in the party nothing is published and the last GIF stays.
    @Test func anEmptyPartyPublishesNothing() {
        let published = PublicPet(appearanceName: "Pikachu", isShiny: false, level: 5, language: "ko")
        #expect(PublicPet(game: TrainerGame(), language: .korean) == nil)
        #expect(!PublicPet.needsPublish(current: nil, published: published))
        #expect(PublicPet.needsPublish(current: published, published: nil))
    }

    /// The first party slot is public even while it is fainted and a healthy Pokémon leads on the desktop.
    @Test func theFirstPartySlotIsPublicEvenWhenFainted() throws {
        var first = GamePokemon(species: "Charmander", level: 12)
        first.hp = 0
        first.shiny = true
        let game = game([first, GamePokemon(species: "Pidgey", level: 8)])
        #expect(game.active?.name == "Pidgey")
        let pet = try #require(PublicPet(game: game, language: .english))
        #expect(pet == PublicPet(appearanceName: "Charmander", isShiny: true, level: 12, language: "en"))
    }
}
