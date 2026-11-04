import Foundation
import Testing
@testable import PetDomain

struct MoveLearningCodecTests {
    @Test func serverLearningAndMoveMetadataRoundTripWithoutLoss() throws {
        let pokemon = GamePokemon(species: "Bulbasaur", level: 5)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pokemon)) as? [String: Any])
        let move: [String: Any] = ["moveId": 33, "name": "Tackle", "displayName": "몸통박치기", "type": "normal",
            "damageClass": "physical", "power": 35, "pp": 20, "maxPP": 35, "basePP": 35, "ppUps": 0, "supported": true]
        object["moves"] = [move]
        object["learning"] = ["catalogVersion": "hgss-battle-v1", "level": 5, "species": 1, "processed": [33], "pending": [move]]
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(GamePokemon.self, from: data)
        #expect(decoded.moves[0].moveId == 33)
        #expect(decoded.moves[0].power == 35)
        #expect(decoded.learning?.pending.first?.displayName == "몸통박치기")
        #expect(!decoded.needsLearningRefresh)
        let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? NSDictionary)
        #expect(encoded.isEqual(to: object))
    }

    @Test func battleOnlyStagesAndRulesVersionPersistAndLegacyFieldsStayAbsent() throws {
        let wild = GamePokemon(species: "Rattata", level: 5)
        var battle = BattleState(wild: wild, log: "배틀")
        let legacy = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(battle)) as? [String: Any])
        #expect(legacy["playerStages"] == nil)
        battle.rulesVersion = "hgss-battle-v1"
        battle.playerStages = ["attack": 2, "accuracy": -1]
        battle.opponentStages = ["defense": -2]
        battle.playerConditions = ["charge": 1]
        #expect(try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle)) == battle)
    }
}
