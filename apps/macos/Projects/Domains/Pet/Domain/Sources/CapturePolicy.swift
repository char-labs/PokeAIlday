import Foundation

public struct CaptureResolution: Equatable, Sendable {
    public let success: Bool
    public let shakes: Int
    public let chance: Double
    public let modifiedCatchValue: Int
    public let shakeThreshold: Int
    public let rolls: [UInt16]
}

/// Generation III/IV capture arithmetic with a product-specific deterministic roll source.
/// The arithmetic matches the HGSS ruleset; the seed generator is not HGSS's original PRNG.
public enum CapturePolicy {
    public static func ballMultiplier(for ball: InventoryItem) -> Double {
        switch ball {
        case .pokeBall: 1
        case .greatBall: 1.5
        case .ultraBall: 2
        case .masterBall: .infinity
        default: 0
        }
    }

    /// `a` in the HGSS capture procedure. Each original integer division rounds down.
    public static func modifiedCatchValue(
        currentHP: Int,
        maxHP: Int,
        baseCatchRate: Int,
        ball: InventoryItem,
        status: BattleStatus? = nil
    ) -> Int {
        guard maxHP > 0, currentHP > 0 else { return 0 }
        if ball == .masterBall { return 255 }
        guard baseCatchRate > 0, let ballMultiplier = scaledBallMultiplier(for: ball) else { return 0 }
        let maxHPtimesThree = Int64(maxHP) * 3
        let lostHP = maxHPtimesThree - Int64(currentHP) * 2
        let baseCatchMultiplier = Int64(min(baseCatchRate, 255)) * ballMultiplier
        var value = ((baseCatchMultiplier / 10) * max(0, lostHP)) / maxHPtimesThree
        switch status {
        case .sleep?, .freeze?: value *= 2
        case .paralysis?, .burn?, .poison?: value = value * 15 / 10
        case nil: break
        }
        return Int(value)
    }

    /// `b` in the Generation IV four-shake procedure. `65536` denotes an always-successful roll.
    public static func shakeThreshold(forModifiedCatchValue value: Int) -> Int {
        guard value > 0 else { return 0 }
        guard value < 255 else { return 65_536 }
        let firstRoot = integerSquareRoot(16_711_680 / value)
        guard firstRoot > 0 else { return 0 }
        let fourthRoot = integerSquareRoot(firstRoot)
        guard fourthRoot > 0 else { return 0 }
        return min(65_536, 1_048_560 / fourthRoot)
    }

    /// Display probability is derived from the same four UInt16 comparisons as resolution.
    public static func chance(
        currentHP: Int,
        maxHP: Int,
        baseCatchRate: Int,
        ball: InventoryItem,
        status: BattleStatus? = nil
    ) -> Double {
        let value = modifiedCatchValue(
            currentHP: currentHP,
            maxHP: maxHP,
            baseCatchRate: baseCatchRate,
            ball: ball,
            status: status
        )
        guard value < 255 else { return value > 0 ? 1 : 0 }
        return pow(Double(shakeThreshold(forModifiedCatchValue: value)) / 65_536.0, 4)
    }

    public static func resolve(
        currentHP: Int,
        maxHP: Int,
        baseCatchRate: Int,
        ball: InventoryItem,
        status: BattleStatus? = nil,
        seed: String
    ) -> CaptureResolution {
        let value = modifiedCatchValue(
            currentHP: currentHP,
            maxHP: maxHP,
            baseCatchRate: baseCatchRate,
            ball: ball,
            status: status
        )
        let threshold = shakeThreshold(forModifiedCatchValue: value)
        guard value > 0 else {
            return .init(success: false, shakes: 0, chance: 0, modifiedCatchValue: value, shakeThreshold: threshold, rolls: [])
        }
        guard value < 255 else {
            return .init(success: true, shakes: 4, chance: 1, modifiedCatchValue: value, shakeThreshold: threshold, rolls: [])
        }

        var random = LocalBattleRandom(state: deterministicSeed(seed))
        let rolls = (0..<4).map { _ in UInt16(random.next(65_536)) }
        let shakes = rolls.prefix { Int($0) < threshold }.count
        return .init(
            success: shakes == 4,
            shakes: shakes,
            chance: chance(currentHP: currentHP, maxHP: maxHP, baseCatchRate: baseCatchRate, ball: ball, status: status),
            modifiedCatchValue: value,
            shakeThreshold: threshold,
            rolls: rolls
        )
    }

    /// HGSS stores standard ball rates as tenths: Ultra 20, Great 15, Poké 10.
    private static func scaledBallMultiplier(for ball: InventoryItem) -> Int64? {
        switch ball {
        case .pokeBall: 10
        case .greatBall: 15
        case .ultraBall: 20
        default: nil
        }
    }

    private static func deterministicSeed(_ seed: String) -> UInt64 {
        let hash = seed.utf8.reduce(UInt64(1_469_598_103_934_665_603)) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return hash
    }

    private static func integerSquareRoot(_ value: Int) -> Int {
        guard value > 0 else { return 0 }
        var lower = 1
        var upper = min(value, 65_536)
        var answer = 0
        while lower <= upper {
            let middle = lower + (upper - lower) / 2
            if middle <= value / middle {
                answer = middle
                lower = middle + 1
            } else {
                upper = middle - 1
            }
        }
        return answer
    }
}
