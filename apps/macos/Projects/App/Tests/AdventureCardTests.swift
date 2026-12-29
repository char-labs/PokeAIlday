import AppKit
@testable import PetDomain
import PetPresentation
import Testing

@MainActor
struct AdventureCardTests {
    @Test func cardNeedsAPartnerAndUsesSpeciesInsteadOfNickname() throws {
        var game = TrainerGame()
        #expect(AdventureCard(game: game) == nil)
        #expect(!PetMenuItem.adventureCard.isShown(hasPokemon: false))
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        var pet = try #require(game.lead)
        pet.nickname = "PRIVATE"
        game.pokemon = [pet]
        let card = try #require(AdventureCard(game: game))
        #expect(card.opponents.allSatisfy { $0.name == nil })
        #expect(card.eliteFour == 0)
        #expect(card.species == PokemonDisplayName.name(for: pet.name))
        #expect(card.level == pet.progression.profile.level)
        #expect(PetMenuItem.adventureCard.isShown(hasPokemon: true))
        let png = try #require(card.png(sprite: NSImage(size: NSSize(width: 80, height: 80))))
        let image = try #require(NSBitmapImageRep(data: png))
        #expect(image.pixelsWide == 1200 && image.pixelsHigh == 630)
    }

    @Test func countsUniqueAchievementsAndSeparatesLanceFromTheEliteFour() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        let badge = EarnedGymBadge(badge: .boulder, earnedAt: .distantPast)
        game.earnedGymBadges = [badge, badge]
        game.defeatedSpecialTrainers = ["will", "will", "bruno", "lance", "green"]
        game.metSpecialTrainers = ["silver"]
        let card = try #require(AdventureCard(game: game))
        #expect(card.kanto == [.boulder])
        #expect(card.johto.isEmpty)
        #expect(card.eliteFour == 2)
        #expect(card.opponents.map(\.cleared) == [true, false, true, false])
        #expect(card.opponents.map(\.name) == [JohtoBoss.lance.name, JohtoBoss.silver.name, SpecialTrainer.green.name, nil])
    }
}
