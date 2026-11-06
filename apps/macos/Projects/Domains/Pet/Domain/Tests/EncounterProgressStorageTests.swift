import Foundation
import Testing
@testable import PetDomain

struct EncounterProgressStorageTests {
    @Test func fractionalServerProgressSurvivesLocalSaveAndLegacyStateDefaults() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let original = TrainerGame()
        let legacy = try decoder.decode(TrainerGame.self, from: encoder.encode(original))
        #expect(legacy.encounterProgressRemainder == 0)
        var payload = try #require(JSONSerialization.jsonObject(with: encoder.encode(original)) as? [String: Any])
        payload["encounterXP"] = 12
        payload["encounterProgressRemainder"] = 90
        payload["encounterProgressVersion"] = "hgss-wild-v6"
        let restored = try decoder.decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: payload))
        let saved = try decoder.decode(TrainerGame.self, from: encoder.encode(restored))
        #expect(saved.encounterXP == 12 && saved.encounterProgressRemainder == 90)
        #expect(saved.encounterProgressVersion == "hgss-wild-v6")
    }
}
