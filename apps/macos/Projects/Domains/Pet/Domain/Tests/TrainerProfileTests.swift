import Foundation
import Testing
@testable import PetDomain

struct TrainerProfileTests {
    @Test func nameIsTrimmedCutToSevenAndNeverEmpty() {
        var game = TrainerGame()
        #expect(game.setTrainer(name: "   ", appearance: .male) == .invalid)
        #expect(game.trainer == nil)
        #expect(game.setTrainer(name: "  금빛은빛하트골드  ", appearance: .female, id: 4821) == nil)
        #expect(game.trainer?.name == "금빛은빛하트골")
        #expect(game.trainer?.appearance == .female)
        #expect(game.trainer?.idText == "04821")
    }

    @Test func idNumberIsDrawnOnceAndSurvivesRenamingAndRestart() throws {
        var game = TrainerGame()
        game.setTrainer(name: "Gold", appearance: .male, id: 70_000)
        #expect(game.trainer?.id == 65_535)
        game.setTrainer(name: "Lyra", appearance: .female, id: 12)
        #expect(game.trainer == TrainerProfile(name: "Lyra", appearance: .female, id: 65_535))
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.trainer == game.trainer)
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

    @Test func savesFromBeforeTheCardOpenWithoutATrainer() throws {
        let game = try JSONDecoder().decode(TrainerGame.self, from: Data(SaveFixture.wildBattle.json.utf8))
        #expect(game.trainer == nil)
        #expect(game.adventureStartedAt == nil)
        #expect(game.firstBadgeEarnedAt == nil)
        #expect(game.allBadgesEarnedAt == nil)
    }
}
