import Foundation
import Testing
@testable import PetDomain

struct OpponentPolicyCompatibilityTests {
    @Test func battleRetainsServerPolicyAndLegacyBattleStillDecodes() throws {
        var battle = BattleState(wild: GamePokemon(species: "Seel", level: 32), log: "배틀 중")
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        #expect(try decoder.decode(BattleState.self, from: encoder.encode(battle)).opponentPolicy == nil)
        battle.opponentPolicy = "expected-damage-v1"
        let restored = try decoder.decode(BattleState.self, from: encoder.encode(battle))
        #expect(restored.opponentPolicy == "expected-damage-v1" && restored == battle)
        battle.opponentPolicy = "future-policy"
        #expect(try decoder.decode(BattleState.self, from: encoder.encode(battle)).opponentPolicy == "future-policy")
    }
}
