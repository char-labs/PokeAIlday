public struct GameMove: Codable, Equatable, Sendable {
    public let moveId: Int?
    public let displayName: String?
    public let type: String?
    public let damageClass: String?
    public private(set) var supported: Bool?
    public let name: String
    public let power: Int
    public var pp: Int
    public private(set) var maxPP: Int
    public let basePP: Int
    public private(set) var ppUps: Int

    public init(name: String, power: Int, pp: Int, maxPP: Int, moveId: Int? = nil, type: String? = nil,
                damageClass: String? = nil, displayName: String? = nil) {
        self.name = name
        self.power = power
        self.pp = pp
        self.maxPP = maxPP
        basePP = maxPP
        ppUps = 0
        self.moveId = moveId; self.displayName = displayName; self.type = type; self.damageClass = damageClass; supported = nil
    }

    private enum CodingKeys: String, CodingKey { case name, power, pp, maxPP, basePP, ppUps, moveId, displayName, type, damageClass, supported }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        power = try values.decode(Int.self, forKey: .power)
        pp = try values.decode(Int.self, forKey: .pp)
        maxPP = try values.decode(Int.self, forKey: .maxPP)
        basePP = try values.decodeIfPresent(Int.self, forKey: .basePP) ?? maxPP
        ppUps = try values.decodeIfPresent(Int.self, forKey: .ppUps) ?? 0
        moveId = try values.decodeIfPresent(Int.self, forKey: .moveId)
        displayName = try values.decodeIfPresent(String.self, forKey: .displayName)
        type = try values.decodeIfPresent(String.self, forKey: .type)
        damageClass = try values.decodeIfPresent(String.self, forKey: .damageClass)
        supported = try values.decodeIfPresent(Bool.self, forKey: .supported)
    }

    mutating func applyLocalBattleSupport(_ allowed: Bool) { supported = allowed && LocalCombat.executable(self) }

    mutating func applyLocalSupport() { supported = LocalCombat.executable(self) }

    public mutating func applyPPUp() -> Bool {
        guard ppUps < 3 else { return false }
        ppUps += 1
        let increasedMax = basePP + (basePP / 5) * ppUps
        pp += max(0, increasedMax - maxPP)
        maxPP = increasedMax
        return true
    }
}
