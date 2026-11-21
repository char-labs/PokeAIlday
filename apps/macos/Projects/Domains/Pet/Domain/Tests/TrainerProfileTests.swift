import Foundation
import Testing
@testable import PetDomain

struct TrainerProfileTests {
    @Test func nameIsTrimmedCutToSevenAndNeverEmpty() {
        var game = TrainerGame()
        #expect(game.setTrainer(name: "   ", appearance: .male) == .invalid)
        #expect(game.trainer == nil)
        #expect(game.setTrainer(name: "  금빛은빛하트골드  ", appearance: .female, id: UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000000")!) == nil)
        #expect(game.trainer?.name == "금빛은빛하트골")
        #expect(game.trainer?.appearance == .female)
        #expect(game.trainer?.idText == "ZZZZZZ")
    }

    @Test func idNumberIsDrawnOnceAndSurvivesRenamingAndRestart() throws {
        var game = TrainerGame()
        let first = UUID(uuidString: "08421084-0000-0000-0000-000000000000")!
        game.setTrainer(name: "Gold", appearance: .male, id: first)
        #expect(game.trainer?.idText == "111111")
        game.setTrainer(name: "Lyra", appearance: .female, id: UUID())
        #expect(game.trainer == TrainerProfile(name: "Lyra", appearance: .female, id: first))
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.trainer == game.trainer)
        // A development save that stored the old numeric ID still loads and draws a new one.
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["trainer"] = ["name": "Lyra", "appearance": "female", "id": 4821]
        let numeric = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(numeric.trainer?.name == "Lyra" && numeric.trainer?.idText.count == 6)
    }

    @Test func adventureStartIsRecordedOnlyWhenTheStarterIsChosen() throws {
        var game = TrainerGame()
        game.setTrainer(name: "Gold", appearance: .male)
        #expect(game.adventureStartedAt == nil)
        let start = Date(timeIntervalSince1970: 1_000_000)
        game.chooseLocalStarter("Squirtle", seed: 1, now: start)
        game.chooseLocalStarter("Charmander", seed: 1, now: start.addingTimeInterval(60))
        #expect(game.adventureStartedAt == start)
        #expect(game.trainer?.name == "Gold")
    }

    @Test func onlyAnAdventureWithoutATrainerIsAskedAndNeverMidBattle() throws {
        var game = TrainerGame()
        #expect(!game.needsTrainerCard)
        game.chooseLocalStarter("Squirtle", seed: 1)
        #expect(game.needsTrainerCard)
        game.setTrainer(name: "Gold", appearance: .male)
        #expect(!game.needsTrainerCard)
        let battling = try JSONDecoder().decode(TrainerGame.self, from: Data(SaveFixture.wildBattle.json.utf8))
        #expect(battling.trainer == nil && !battling.needsTrainerCard)
    }

    /// A release save from before the Trainer Card: four badges, no trainer, no recorded Pokédex.
    @Test func releaseSaveWithFourBadgesGetsACardWithoutLosingProgress() throws {
        var json = try #require(JSONSerialization.jsonObject(with: Data(SaveFixture.starter.json.utf8)) as? [String: Any])
        let earned = [GymBadge.boulder, .cascade, .thunder, .rainbow].enumerated().map {
            EarnedGymBadge(badge: $1, earnedAt: Date(timeIntervalSince1970: 1_790_000_000 + Double($0) * 86_400))
        }
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(earned))
        json["caughtSpecies"] = nil
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(game.trainer == nil && game.needsTrainerCard)
        #expect(game.gymBadgeTier == 4)
        #expect(game.firstBadgeEarnedAt == earned[0].earnedAt)
        #expect(game.allBadgesEarnedAt == nil)
        #expect(game.adventureStartedAt == nil)
        #expect(game.caughtSpecies.isEmpty && game.registeredSpeciesCount == 1)
        let before = game
        #expect(game.setTrainer(name: "Gold", appearance: .male) == nil)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.trainer?.name == "Gold" && !restored.needsTrainerCard)
        #expect(restored.earnedGymBadges == before.earnedGymBadges)
        #expect(restored.pokemon == before.pokemon && restored.money == before.money && restored.inventory == before.inventory)
        #expect(GymBadge.next(after: restored.earnedGymBadges.count) == .soul)
        // The previous release ignores the new keys, so it still opens a save written after the card was made.
        var downgraded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        #expect(downgraded.removeValue(forKey: "trainer") != nil)
        #expect(try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: downgraded)) == before)
    }

    @Test func savesFromBeforeTheCardOpenWithoutATrainer() throws {
        let game = try JSONDecoder().decode(TrainerGame.self, from: Data(SaveFixture.wildBattle.json.utf8))
        #expect(game.trainer == nil)
        #expect(game.adventureStartedAt == nil)
        #expect(game.firstBadgeEarnedAt == nil)
        #expect(game.allBadgesEarnedAt == nil)
    }
}
