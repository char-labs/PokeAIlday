import Foundation
import Testing
@testable import PetDomain

struct TokenGrowthPolicyTests {
    @Test func growsWithoutDailyCapAndBatchSizeDoesNotMatter() throws {
        var pet = PetProgression(profile: PetProfile(speciesName: "Pikachu", level: 5, experience: 500))
        var split = pet
        let now = Date(timeIntervalSince1970: 86_400 * 20_000)
        _ = pet.applyTokenDelta(1_000_000, now: now)
        for _ in 0..<1_000 { _ = split.applyTokenDelta(1_000, now: now) }
        #expect(pet.profile.level > 7)
        #expect(pet.profile == split.profile)
        #expect(pet.profile.level < 15)
        pet = try JSONDecoder().decode(PetProgression.self, from: JSONEncoder().encode(pet))
        let previous = pet.profile.experience
        _ = pet.applyTokenDelta(100_000, now: now)
        #expect(pet.profile.experience > previous)
    }

    @Test func resetPreservesSpeciesAndRejectsPastLogs() {
        var game = TrainerGame()
        game.chooseStarter("Charmander")
        let id = game.activeID
        let money = game.money
        game.establishTokenBaseline(1_000_000_000, resetsGrowth: true)
        _ = game.applyTokens(1_000_000_000)
        #expect(game.activeID == id)
        #expect(game.money == money)
        #expect(game.active?.name == "Charmander")
        #expect(game.active?.progression.profile.level == 5)
    }
}
