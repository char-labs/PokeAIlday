import Foundation

private final class BattleResourceAnchor {}

struct BattleCatalogFile<Value: Decodable> {
    let name: String

    init(_ name: String) { self.name = name }

    func read() throws -> Value {
        guard let url = Bundle(for: BattleResourceAnchor.self).url(forResource: name, withExtension: "json")
        else { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name + ".json"]) }
        do { return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url)) }
        catch { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path, NSUnderlyingErrorKey: error]) }
    }
}

/// Pinned copies of the repository's HGSS catalog. No runtime network dependency.
enum LocalBattleCatalog {
    struct Species: Decodable {
        let dexNumber: Int
        let name: String
        let baseStats: [Int]
        let captureRate: Int
        /// PokeAPI `evolves_from_species_id`, omitted above #251. `PokemonLegality.lineage` (trade checks, Heart Scales) follows it.
        let evolvesFrom: Int?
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
    struct Types: Decodable { let dexNumber: Int; let types: [String]; let learnset: [LocalMoveCatalog.Entry] }
    struct Matchup: Decodable { let attack: String; let defense: String; let factor: Int }
    struct Battle: Decodable { let species: [Types]; let moves: [Move]; let matchups: [Matchup] }
    struct Encounter: Decodable {
        let dexNumber: Int; let minimumBadges: Int; let category: String; let weight: Int; let minimumLevel: Int
        let requiresSpecialVictories: Bool?
        /// Legendary rows only; other Johto rows use `isOpen`.
        let minimumJohtoBadges: Int?
        /// Legendary rows only: the party's median level that opens the row, on top of `minimumLevel` in the window.
        let minimumMedianLevel: Int?
        /// Always appears at `minimumLevel`.
        let fixedLevel: Bool?
    }
    struct Tier: Decodable { let badgeCount: Int; let basisPoints: [String: Int] }
    struct Encounters: Decodable {
        let species: [Encounter]; let tiers: [Tier]
        /// Johto stage 4: #152+ entries, drawn only with `JohtoRelease.isEnabled`.
        let johtoSpecies: [Encounter]
    }
    struct Ability: Decodable { let id: Int; let identifier: String; let displayName: String; let effect: String }
    struct AbilitySlot: Decodable { let slot: Int; let abilityId: Int }
    struct Abilities: Decodable { let abilities: [Ability]; let species: [String: [AbilitySlot]]; let soundMoves: [Int] }
    struct AbilityMetadata: Decodable { let contactMoves: [Int]; let punchMoves: [Int]; let genderRates: [String: Int]; let itemNames: [String: String] }
    static let abilityMetadataFile = BattleCatalogFile<AbilityMetadata>("local-ability-metadata")
    static let abilityMetadata = try! abilityMetadataFile.read()
    static let statsFile = BattleCatalogFile<Stats>("local-species-v1")
    static let stats = try! statsFile.read()
    static let battleFile = BattleCatalogFile<Battle>("local-battle-v1")
    static let battle = try! battleFile.read()
    static let machineCompatibilityFile = BattleCatalogFile<[String: Set<Int>]>("local-hgss-machine-compatibility")
    static let machineCompatibility = try! machineCompatibilityFile.read()
    static let encountersFile = BattleCatalogFile<Encounters>("local-encounters-v1")
    static let encounters = try! encountersFile.read()
    static let johtoEncounterSpecies = encounters.species + encounters.johtoSpecies
    /// `night` (Johto stage 6, plan 2026-12-19): at night (`PetProgression.isNight`) Hoothoot and Sneasel weigh ×2 and
    /// Ledyba ×½; by day the reverse. Tier odds stay; only the shares inside a tier move. nil is the plain table.
    static func encounterSpecies(johto: Bool = JohtoRelease.isEnabled, night: Bool? = nil) -> [Encounter] {
        guard johto else { return encounters.species }
        switch night {
        case nil: return johtoEncounterSpecies
        case true?: return johtoNightSpecies
        case false?: return johtoDaySpecies
        }
    }
    /// Whether a tier draw can pick `entry`. Spec 2026-12-20-johto-rare-by-johto-badges (app choice, not in HGSS): a Johto
    /// rare or extra-rare row waits for all eight Kanto badges, then opens at its `minimumBadges` in Johto badges.
    static func isOpen(_ entry: Encounter, badges: Int, johtoBadges: Int) -> Bool {
        guard entry.minimumBadges <= badges else { return false }
        guard entry.dexNumber > 151, entry.category == "R" || entry.category == "E" else { return true }
        return badges >= GymBadge.allCases.count && entry.minimumBadges <= johtoBadges
    }
    static let nightOwls: Set<Int> = [163, 215], dayBugs: Set<Int> = [165]
    private static let johtoNightSpecies = timed(night: true), johtoDaySpecies = timed(night: false)
    private static func timed(night: Bool) -> [Encounter] {
        johtoEncounterSpecies.map { entry in
            let up = night ? nightOwls : dayBugs, down = night ? dayBugs : nightOwls
            let weight = up.contains(entry.dexNumber) ? entry.weight * 2 : down.contains(entry.dexNumber) ? entry.weight / 2 : entry.weight
            return Encounter(dexNumber: entry.dexNumber, minimumBadges: entry.minimumBadges, category: entry.category, weight: weight,
                             minimumLevel: entry.minimumLevel, requiresSpecialVictories: entry.requiresSpecialVictories,
                             minimumJohtoBadges: entry.minimumJohtoBadges,
                             minimumMedianLevel: entry.minimumMedianLevel, fixedLevel: entry.fixedLevel)
        }
    }
    static let uniqueEncounters = encounters.species.filter { $0.category == "L" }
    static let uniqueSpeciesNames = Set(uniqueEncounters.compactMap { KantoSpecies.species(dexNumber: $0.dexNumber)?.name })
    /// Lugia, Ho-Oh and Celebi own slots in a separate 10,000-point roll, so the tiers' L points stay the Kanto five's.
    static let johtoUniqueEncounters = encounters.johtoSpecies.filter { $0.category == "L" }
    /// User decision 2026-12-18: Raikou, Entei, Suicune, Lugia, Ho-Oh and Celebi follow the same one-per-species rules
    /// as the Kanto five.
    static func uniqueSpeciesNames(johto: Bool) -> Set<String> {
        guard johto else { return uniqueSpeciesNames }
        return uniqueSpeciesNames.union((TrainerGame.roamingLegendDex + johtoUniqueEncounters.map(\.dexNumber))
            .compactMap { KantoSpecies.species(dexNumber: $0)?.name })
    }
    static let abilitiesFile = BattleCatalogFile<Abilities>("local-abilities-v1")
    static let abilities = try! abilitiesFile.read()
    static let supportedHandlers: Set<String> = ["trick-room", "advanced-support", "advanced-control", "advanced-damage", "escape", "ohko", "damage", "multi", "double", "stage", "ailment", "heal", "rest", "splash", "struggle", "fixed-20", "fixed-40", "fixed-level", "half-hp", "reset-stages", "self-faint",
        "minimize", "swagger", "stockpile", "memento", "charge", "copy-stages", "swap-offense", "swap-defense",
        "leech-seed", "light-screen", "reflect", "focus-energy", "protect", "endure", "ingrain", "aqua-ring",
        "refresh", "false-swipe", "dream-eater", "brine", "endeavor", "tri-attack", "recharge", "trap", "spit-up", "swallow", "rain", "sun", "sandstorm", "hail", "two-turn", "flail", "payback", "revenge", "wake-up-slap", "wring-out", "punishment", "trump-card"]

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

/// Preflight the packaged framework with the same Decodable models as gameplay.
public func verifyBundledBattleCatalogs() throws {
    _ = try LocalBattleCatalog.abilityMetadataFile.read()
    let stats = try LocalBattleCatalog.statsFile.read()
    _ = try LocalBattleCatalog.battleFile.read()
    _ = try LocalBattleCatalog.machineCompatibilityFile.read()
    let encounters = try LocalBattleCatalog.encountersFile.read()
    _ = try LocalBattleCatalog.abilitiesFile.read()
    let experience = try BattleExperienceCatalog.file.read()
    _ = try LocalAdvancedDamageEffects.file.read()
    let species = Set(stats.species.map(\.dexNumber))
    guard !stats.natures.isEmpty, stats.species.allSatisfy({ $0.baseStats.count == 6 }),
          KantoSpecies.catalog.allSatisfy({ known in
              stats.species.contains { $0.dexNumber == known.dexNumber && $0.name == known.name }
          })
    else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: LocalBattleCatalog.statsFile.name]) }
    guard encounters.tiers.map(\.badgeCount).sorted() == Array(0...GymBadge.allCases.count),
          // Johto L rows (Lugia, Ho-Oh, Celebi) have their own roll and take none of a tier's L points.
          encounters.tiers.allSatisfy({ tier in
              let unique = encounters.species.filter { $0.category == "L" && $0.minimumBadges <= tier.badgeCount }
              return tier.basisPoints.values.reduce(0, +) == 10_000 && tier.basisPoints["L"] == unique.reduce(0) { $0 + $1.weight }
          }),
          !encounters.species.isEmpty,
          (encounters.species + encounters.johtoSpecies).allSatisfy({ species.contains($0.dexNumber) && ($0.category == "G" ? $0.weight >= 0 : $0.weight > 0) })
    else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: LocalBattleCatalog.encountersFile.name]) }
    guard !experience.species.isEmpty,
          experience.species.allSatisfy({ experience.growthTables[$0.growthRate]?.count == 101 })
    else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: BattleExperienceCatalog.file.name]) }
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
