import Foundation
import Testing
@testable import PetDomain

struct LocalMoveLearningTests {
    @Test func fifthMoveWaitsAndOnlyChosenSlotChanges() throws {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        game.establishTokenBaseline(0, resetsGrowth: false)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        for day in 0..<5 {
            _ = game.applyTokens((day + 1) * 1_000_000, now: now.addingTimeInterval(Double(day) * 86_400), createsLocalEncounter: false)
        }
        let id = try #require(game.activeID)
        for slot in 2...3 {
            let move = try #require(game.active?.learning?.pending.first?.moveId)
            game.chooseLocalMove(pokemonID: id, moveID: move, slot: slot)
        }
        let before = try #require(game.active?.moves)
        let pending = try #require(game.active?.learning?.pending.first?.moveId)
        #expect(before.count == 4)
        game.chooseLocalMove(pokemonID: id, moveID: pending, slot: 1)
        #expect(game.active?.moves.count == 4)
        #expect(game.active?.moves[0] == before[0])
        #expect(game.active?.moves[2] == before[2])
        #expect(game.active?.moves[3] == before[3])
        #expect(game.active?.moves[1].moveId == pending)
    }
    @Test func levelUpQueuesHGSSMoveAndChoicePersists() throws {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        game.establishTokenBaseline(0, resetsGrowth: false)
        _ = game.applyTokens(244_000)
        #expect(game.active?.progression.profile.level == 7)
        #expect(game.active?.learning?.pending.first?.displayName == "씨뿌리기")
        let id = try #require(game.activeID)
        let moveID = try #require(game.active?.learning?.pending.first?.moveId)
        game.chooseLocalMove(pokemonID: id, moveID: moveID, slot: 2)
        #expect(game.active?.moves.contains(where: { $0.moveId == moveID }) == true)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.active?.learning?.pending.isEmpty == true)
    }
}
