import Foundation

/// Offline legacy games have no verified gym victories. Use the published zero-badge pool.
public enum LocalWildEncounterPolicy {
    private static let common = [10, 13, 16, 19, 21, 41, 74, 129]
    private static let uncommon = [29, 32, 43, 69]
    public static let totalWeight = 400

    public static func species(for roll: Int) -> KantoSpecies {
        precondition((0..<totalWeight).contains(roll))
        let dex = roll < 360 ? common[roll / 45] : uncommon[(roll - 360) / 10]
        return KantoSpecies.species(dexNumber: dex)!
    }
}
