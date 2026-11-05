import Foundation
import Testing
@testable import PetDomain

struct BattleWeatherStateTests {
    @Test func legacyBattleDecodesWithoutWeatherAndNewStateRoundTrips() throws {
        var battle = BattleState(wild: GamePokemon(species: "Seel", level: 32), log: "배틀 중")
        let legacy = try JSONEncoder().encode(battle)
        #expect(try JSONDecoder().decode(BattleState.self, from: legacy).weather == nil)
        battle.weather = BattleWeatherState(kind: "hail", remainingTurns: 4)
        let restored = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
        #expect(restored == battle)
        #expect(restored.weather?.displayName == "싸라기눈")
    }

    @Test func unknownWeatherAndInvalidDurationsRemainDecodableButInvisible() throws {
        for (kind, turns) in [("snow", 5), ("hail", 0), ("rain", -1), ("sun", 99)] {
            let value = BattleWeatherState(kind: kind, remainingTurns: turns)
            let decoded = try JSONDecoder().decode(BattleWeatherState.self, from: JSONEncoder().encode(value))
            #expect(!decoded.isVisible)
        }
        for kind in ["sun", "rain", "sandstorm", "hail"] {
            #expect(BattleWeatherState(kind: kind, remainingTurns: 5).isVisible)
        }
    }
}
