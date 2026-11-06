import Foundation

/// Server-owned descriptor. The pinned battle rules decide whether effects are active in a battle.
public struct GameAbility: Codable, Equatable, Sendable {
    public let catalogVersion: String
    public let dexNumber: Int
    public let slot: Int
    public let abilityId: Int
    public let identifier: String
    public let displayName: String
    public let supported: Bool
    public init(catalogVersion: String, dexNumber: Int, slot: Int, abilityId: Int, identifier: String, displayName: String, supported: Bool) {
        self.catalogVersion = catalogVersion; self.dexNumber = dexNumber; self.slot = slot; self.abilityId = abilityId
        self.identifier = identifier; self.displayName = displayName; self.supported = supported
    }
    public var summary: String { supported ? displayName : "\(displayName)（효과 미지원）" }
}
