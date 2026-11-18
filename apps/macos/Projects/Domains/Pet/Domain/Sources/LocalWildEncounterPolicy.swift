import Foundation

/// Offline legacy games have no verified gym victories. Use the published zero-badge pool.
public enum LocalWildEncounterPolicy {
    private static let common = [10, 13, 16, 19, 21, 41, 74, 129]
    private static let uncommon = [29, 32, 43, 69]
    public static let totalWeight = 400

    static func rollShiny(seed: UInt64 = UInt64.random(in: .min ... .max)) -> Bool {
        // Keep the rarity roll off the stream that selects the species and its stats.
        var random = LocalBattleRandom(state: seed ^ 0xD953924D746CA979)
        return random.next(8_192) == 0
    }

    public static func species(for roll: Int) -> KantoSpecies {
        precondition((0..<totalWeight).contains(roll))
        let dex = roll < 360 ? common[roll / 45] : uncommon[(roll - 360) / 10]
        return KantoSpecies.species(dexNumber: dex)!
    }
}
