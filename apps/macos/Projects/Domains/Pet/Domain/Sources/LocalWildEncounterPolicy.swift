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

    /// Pichu, Cleffa, Igglybuff, Togepi, Tyrogue, Smoochum, Elekid, Magby: Johto rares from the third badge.
    static let babies: Set<Int> = [172, 173, 174, 175, 236, 238, 239, 240]

    static let pikachuDexNumber = 25
    static let voltTackleMoveID = 344
    static let voltTackleMinimumLevel = 20

    /// Easter egg (spec 2026-12-07-wild-pikachu-volt-tackle, not in HGSS): a wild Pikachu at Lv.20 or higher
    /// knows Volt Tackle 1 time in 100, in place of one of its moves.
    static func teachVoltTackle(to wild: inout GamePokemon, seed: UInt64) {
        guard KantoSpecies.species(named: wild.name)?.dexNumber == pikachuDexNumber,
              wild.progression.profile.level >= voltTackleMinimumLevel, !wild.moves.isEmpty,
              var move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == voltTackleMoveID }) else { return }
        // Own stream, like the shiny roll, so a seed's species, stats and shininess stay the same.
        var random = LocalBattleRandom(state: seed ^ 0x564F_4C54_5441_434B)
        guard random.next(100) == 0 else { return }
        move.applyLocalSupport()
        wild.moves[random.next(wild.moves.count)] = move
    }

    public static func species(for roll: Int) -> KantoSpecies {
        precondition((0..<totalWeight).contains(roll))
        let dex = roll < 360 ? common[roll / 45] : uncommon[(roll - 360) / 10]
        return KantoSpecies.species(dexNumber: dex)!
    }
}

public extension GamePokemon {
    var knowsVoltTackle: Bool { moves.contains { $0.moveId == LocalWildEncounterPolicy.voltTackleMoveID } }
}
