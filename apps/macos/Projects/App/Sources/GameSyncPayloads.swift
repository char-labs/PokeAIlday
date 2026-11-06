import Foundation
import PetPresentation

struct DeviceSessionPayload: Decodable {
    let token: String
    let expiresAt: Date
    let userId: UUID
}

struct GameSavePayload: Codable {
    let version: Int64
    let schemaVersion: Int
    let state: JSONValue
    let updatedAt: Date
    let presentation: BattlePresentation?
    private enum CodingKeys: String, CodingKey { case version, schemaVersion, state, updatedAt, presentation }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int64.self, forKey: .version)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        state = try values.decode(JSONValue.self, forKey: .state)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        presentation = try? values.decodeIfPresent(BattlePresentation.self, forKey: .presentation)
    }
}

struct DeviceInfoPayload: Decodable {
    let deviceId: UUID
    let deviceName: String
    let createdAt: Date
    let lastSeenAt: Date
}

struct GamePolicyPayload: Decodable {
    struct Roster: Decodable {
        let maximumPokemonCount: Int
    }

    let policyVersion: Int
    let roster: Roster
}

struct WildCatalogPayload: Decodable {
    struct Rules: Decodable {
        let balls: [Offer]
        let items: [Offer]
        let encounterXP: Int
        let cooldownSeconds: Int
        let encounterCooldownSeconds: Int?
    }
    struct Offer: Decodable {
        let id: String
        let name: String
        let price: Int
        let requiredBadges: Int
        let requiredLevel: Int
    }
    let version: String
    let rules: Rules
}
