import Foundation

public struct CaptureResolution: Equatable, Sendable {
    public let success: Bool
    public let shakes: Int
    public let chance: Double
}

public enum CapturePolicy {
    public static func ballMultiplier(for ball: InventoryItem) -> Double {
        switch ball {
        case .pokeBall: 1
        case .greatBall: 1.5
        case .ultraBall: 2
        default: 0
        }
    }

    public static func chance(
        currentHP: Int,
        maxHP: Int,
        baseCatchRate: Int,
        ball: InventoryItem,
        statusMultiplier: Double = 1,
    ) -> Double {
        guard maxHP > 0, currentHP > 0 else { return 0 }
        let healthFactor = Double(3 * maxHP - 2 * currentHP) / Double(3 * maxHP)
        let modifiedRate = healthFactor * Double(baseCatchRate) * ballMultiplier(for: ball) * statusMultiplier
        return min(0.95, max(0.01, modifiedRate / 255))
    }

    public static func resolve(
        currentHP: Int,
        maxHP: Int,
        baseCatchRate: Int,
        ball: InventoryItem,
        seed: String,
    ) -> CaptureResolution {
        let chance = chance(currentHP: currentHP, maxHP: maxHP, baseCatchRate: baseCatchRate, ball: ball)
        var shakes = 0
        for index in 0..<4 {
            guard deterministicUnit(seed: "\(seed):\(index)") < chance else { break }
            shakes += 1
        }
        return CaptureResolution(success: shakes == 4, shakes: shakes, chance: chance)
    }

    private static func deterministicUnit(seed: String) -> Double {
        let hash = seed.utf8.reduce(UInt64(1_469_598_103_934_665_603)) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return Double(hash % 10_000) / 10_000
    }
}
