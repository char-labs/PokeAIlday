import Foundation

/// Pinned copies of the repository's HGSS catalog. No runtime network dependency.
enum LocalBattleCatalog {
    private final class ResourceAnchor {}
    struct Species: Decodable {
        let dexNumber: Int
        let name: String
        let baseStats: [Int]
        let captureRate: Int
    }
    struct Nature: Decodable { let name: String; let increasedStat: Int; let decreasedStat: Int }
    struct Stats: Decodable { let species: [Species]; let natures: [Nature] }
    struct Stage: Decodable { let stat: String; let change: Int }
    struct Move: Decodable {
        let id: Int
        let name: String, displayName: String, type: String, damageClass: String
        let pp: Int, power: Int
        /// Fixed trainer moves outside the app's level-up and machine catalog.
        let trainerMoveDescription: String?
        var gameMove: GameMove {
            var move = GameMove(name: name, power: power, pp: pp, maxPP: pp, moveId: id, type: type, damageClass: damageClass, displayName: displayName)
            move.applyLocalSupport()
            return move
        }
        let accuracy: Int?
        let priority: Int
        let handler: String
        let statChanges: [Stage]
        let statChance: Int
        let selfStats: Bool
        let ailment: String?
        let ailmentChance: Int
        let drain: Int
        let healing: Int
        let critStage: Int
        let flinchChance: Int
        let effectId: Int
    }
    struct Types: Decodable { let dexNumber: Int; let types: [String] }
    struct Matchup: Decodable { let attack: String; let defense: String; let factor: Int }
    struct Battle: Decodable { let species: [Types]; let moves: [Move]; let matchups: [Matchup] }
    struct Encounter: Decodable {
        let dexNumber: Int; let minimumBadges: Int; let category: String; let weight: Int; let minimumLevel: Int
    }
    struct Tier: Decodable { let badgeCount: Int; let basisPoints: [String: Int] }
    struct Encounters: Decodable { let species: [Encounter]; let tiers: [Tier]; let legendaryGuarantee: Int }
    struct Ability: Decodable { let id: Int; let identifier: String; let displayName: String; let effect: String }
    struct AbilitySlot: Decodable { let slot: Int; let abilityId: Int }
    struct Abilities: Decodable { let abilities: [Ability]; let species: [String: [AbilitySlot]]; let soundMoves: [Int] }
    struct AbilityMetadata: Decodable { let contactMoves: [Int]; let punchMoves: [Int]; let genderRates: [String: Int]; let itemNames: [String: String] }
    static let abilityMetadata: AbilityMetadata = load("local-ability-metadata")
    static let stats: Stats = load("local-species-v1")
    static let battle: Battle = load("local-battle-v1")
    static let machineCompatibility: [String: Set<Int>] = load("local-hgss-machine-compatibility")
    static let encounters: Encounters = load("local-encounters-v1")
    static let abilities: Abilities = load("local-abilities-v1")
    static let supportedHandlers: Set<String> = ["trick-room", "advanced-support", "advanced-control", "advanced-damage", "escape", "ohko", "damage", "multi", "double", "stage", "ailment", "heal", "rest", "splash", "struggle", "fixed-20", "fixed-40", "fixed-level", "half-hp", "reset-stages", "self-faint",
        "minimize", "swagger", "stockpile", "memento", "charge", "copy-stages", "swap-offense", "swap-defense",
        "leech-seed", "light-screen", "reflect", "focus-energy", "protect", "endure", "ingrain", "aqua-ring",
        "refresh", "false-swipe", "dream-eater", "brine", "endeavor", "tri-attack", "recharge", "trap", "spit-up", "swallow", "rain", "sun", "sandstorm", "hail", "two-turn", "flail", "payback", "revenge", "wake-up-slap", "wring-out", "punishment", "trump-card"]

    private static func load<T: Decodable>(_ name: String) -> T {
        let url = Bundle(for: ResourceAnchor.self).url(forResource: name, withExtension: "json")!
        return try! JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
    static func types(_ pokemon: GamePokemon) -> [String] {
        if let types = pokemon.battleTypes { return types }
        return battle.species.first { $0.dexNumber == KantoSpecies.species(named: pokemon.name)?.dexNumber }?.types ?? []
    }
    static func effectiveness(type: String, against pokemon: GamePokemon) -> Double {
        types(pokemon).reduce(1) { result, defense in
            result * Double(battle.matchups.first { $0.attack == type && $0.defense == defense }?.factor ?? 100) / 100
        }
    }
}

/// Saved with each battle; replaying a saved turn consumes the same random stream.
struct LocalBattleRandom {
    var state: UInt64
    mutating func next(_ upperBound: Int) -> Int {
        state = state &+ 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return Int((value ^ (value >> 31)) % UInt64(max(1, upperBound)))
    }
}

public extension GamePokemon {
    /// Current species types (battle overrides first), e.g. for the PC info panel.
    var speciesTypes: [String] { LocalBattleCatalog.types(self) }
    /// Stat indices (1 Attack … 5 Speed) the nature raises and lowers; nil for a neutral nature.
    var natureStatEffect: (raised: Int, lowered: Int)? {
        guard let nature = LocalBattleCatalog.stats.natures.first(where: { $0.name == serverStats?.nature }),
              nature.increasedStat != nature.decreasedStat else { return nil }
        return (nature.increasedStat, nature.decreasedStat)
    }
}
