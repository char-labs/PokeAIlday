import Foundation

/// Rebuilds a Pokémon from this app's own catalogue, or refuses it (spec 2026-11-23-offline-save-and-trade-protection).
///
/// Used where a Pokémon comes from somewhere this save's encryption does not cover: a nearby trade. What the other
/// Mac says about stats, abilities and moves is not kept; only the choices a player can make are (species, level,
/// IVs, nature, ability slot, which moves, remaining PP and PP Ups), and each must be one the game allows.
enum PokemonLegality {
    /// The processed-move history has no fixed size; this only keeps a crafted one from growing without bound.
    static let historyLimit = 512
    static let nicknameLimit = 10
    /// The last species apps before the Johto species know.
    static let kantoAppsLastDex = 151
    static let smeargleDexNumber = 235
    /// What Smeargle can learn by Sketch: every move but Struggle, Sketch and Chatter (`BtlCmd_TrySketch`).
    static let sketchable = Set(LocalMoveCatalog.data.moves.compactMap(\.moveId)).subtracting([165, 166, 448])

    /// HGSS limits: 255 per stat, 510 in total (`BattleScript_CalcEffortValues`).
    static func isLegalEffort(_ evs: [Int]) -> Bool {
        evs.count == 6 && evs.allSatisfy { (0...GamePokemon.maxEffortPerStat).contains($0) } && evs.reduce(0, +) <= GamePokemon.maxEffortTotal
    }

    /// `lastDex` checks the Pokémon as an app that knows only species up to it would (151: apps before the Johto species).
    static func verified(_ pet: GamePokemon, through lastDex: Int = 251) -> GamePokemon? {
        let profile = pet.progression.profile
        guard LocalGameSaveStore.isLegal(pet), pet.temporaryBattleForm == nil, pet.battleSubstitute == nil, pet.battleVanished == nil,
              let species = KantoSpecies.species(named: pet.name), species.dexNumber <= lastDex,
              let entry = LocalBattleCatalog.stats.species.first(where: { $0.dexNumber == species.dexNumber }),
              (pet.nickname?.count ?? 0) <= nicknameLimit,
              pet.heldItem.map({ LocalBattleCatalog.abilityMetadata.itemNames[$0] != nil }) ?? true,
              pet.effortValues.map(isLegalEffort) ?? true else { return nil }
        var result = pet
        result.battleTypes = nil; result.battleSpeciesName = nil; result.battleGender = nil; result.knockedOffItem = nil
        if let claimed = pet.serverStats {
            guard claimed.ivs.count == 6, claimed.ivs.allSatisfy({ (0...31).contains($0) }),
                  let nature = LocalBattleCatalog.stats.natures.first(where: { $0.name == claimed.nature }) else { return nil }
            result.serverStats = GamePokemon.ServerStats(catalogVersion: "local-v1", dexNumber: entry.dexNumber, ivs: claimed.ivs,
                nature: nature.name, values: GamePokemon.localStats(base: entry.baseStats, ivs: claimed.ivs, evs: pet.effortValues, nature: nature, level: profile.level),
                captureRate: entry.captureRate)
            guard result.hp <= result.maxHP else { return nil }
            let slots = LocalBattleCatalog.abilities.species[String(entry.dexNumber)] ?? []
            if slots.isEmpty {
                result.ability = nil
            } else {
                guard let slot = slots.first(where: { $0.abilityId == pet.ability?.abilityId }),
                      let definition = LocalBattleCatalog.abilities.abilities.first(where: { $0.id == slot.abilityId }) else { return nil }
                result.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: entry.dexNumber, slot: slot.slot,
                    abilityId: definition.id, identifier: definition.identifier, displayName: definition.displayName,
                    supported: LocalAbilityEffects.supported.contains(definition.identifier))
            }
        } else {
            // A Pokémon that carries no stats (a save from before they were stored) gets them here: IVs, nature and
            // ability are drawn by this app from its ID, so nothing the other side claims is taken on trust.
            guard pet.learning != nil else { return nil }
            var random = LocalBattleRandom(state: pet.id.uuidString.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 })
            result.ability = nil
            let fainted = pet.hp == 0
            result.refreshLocalStats(random: &random)
            if fainted { result.hp = 0 }
        }

        let lineage = lineage(of: species.dexNumber, through: lastDex)
        let levelUp = levelUpMoves(lineage: lineage, level: profile.level)
        // A Lv.20+ wild Pikachu can arrive knowing Volt Tackle (`LocalWildEncounterPolicy.teachVoltTackle`).
        let voltTackle: Set<Int> = lineage.contains(LocalWildEncounterPolicy.pikachuDexNumber)
            && profile.level >= LocalWildEncounterPolicy.voltTackleMinimumLevel ? [LocalWildEncounterPolicy.voltTackleMoveID] : []
        let sketched = lineage.contains(smeargleDexNumber) ? sketchable : []
        let teachable = levelUp.union(machineMoves(lineage: lineage)).union(voltTackle).union(sketched)
        guard (1...4).contains(pet.moves.count) else { return nil }
        var moves: [GameMove] = []
        for claimedMove in pet.moves {
            guard let move = rebuilt(claimedMove, allowed: teachable), !moves.contains(where: { $0.moveId == move.moveId }) else { return nil }
            moves.append(move)
        }
        result.moves = moves

        if let learning = pet.learning {
            guard lineage.contains(learning.species), (1...profile.level).contains(learning.level),
                  learning.processed.count <= historyLimit, learning.pending.count <= historyLimit else { return nil }
            var pending: [GameMove] = []
            for claimedMove in learning.pending {
                guard let move = rebuilt(claimedMove, allowed: levelUp, fresh: true) else { return nil }
                pending.append(move)
            }
            result.learning = MoveLearningState(catalogVersion: learning.catalogVersion, level: learning.level, species: learning.species,
                                                processed: learning.processed, pending: pending)
        }
        return result
    }

    /// The move as this app defines it, keeping only the remaining PP and the PP Ups, both within the game's limits.
    private static func rebuilt(_ claimed: GameMove, allowed: Set<Int>, fresh: Bool = false) -> GameMove? {
        guard let id = claimed.moveId ?? MoveDisplayName.moveID(for: claimed.name), allowed.contains(id),
              var move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }),
              (0...3).contains(claimed.ppUps) else { return nil }
        move.applyLocalSupport()
        if fresh { return claimed.ppUps == 0 ? move : nil }
        for _ in 0..<claimed.ppUps { _ = move.applyPPUp() }
        guard (0...move.maxPP).contains(claimed.pp), claimed.maxPP == move.maxPP else { return nil }
        move.pp = claimed.pp
        return move
    }

    /// The species and every earlier stage it can have evolved from in this game, without stages above `lastDex`.
    /// Follows the catalogue's `evolvesFrom` only, so baby Pokémon (Pichu before Pikachu) count as earlier stages.
    static func lineage(of dex: Int, through lastDex: Int = 251) -> Set<Int> {
        var result: Set<Int> = [dex]
        var current = dex
        while let earlier = earlierStage[current], earlier <= lastDex, !result.contains(earlier) {
            result.insert(earlier)
            current = earlier
        }
        return result
    }

    private static let earlierStage = Dictionary(uniqueKeysWithValues: LocalBattleCatalog.stats.species.compactMap { entry in
        entry.evolvesFrom.map { (entry.dexNumber, $0) }
    })

    /// Level-up moves of the species or an earlier stage, up to the current level: a late evolution keeps what the
    /// earlier stage learned, and a later stage's moves are never counted.
    static func levelUpMoves(lineage: Set<Int>, level: Int) -> Set<Int> {
        Set(LocalMoveCatalog.data.species.filter { lineage.contains($0.dexNumber) }
            .flatMap { $0.learnset.filter { $0.level <= level }.map(\.moveId) })
    }

    /// TM and HM moves the game sells or awards that the species, or an earlier stage of it, is compatible with.
    static func machineMoves(lineage: Set<Int>) -> Set<Int> {
        // Only machines the game can actually teach from (`MachineLearning.move`), as its own teaching rule does.
        Set(InventoryItem.allCases.filter { MachineLearning.move($0) != nil }.compactMap(\.technicalMachineMoveID).filter { id in
            guard let compatible = LocalBattleCatalog.machineCompatibility[String(id)] else { return false }
            return !compatible.isDisjoint(with: lineage)
        })
    }
}

public extension GamePokemon {
    /// Whether a trade partner would accept this Pokémon: the check `PokemonLegality` runs on arrival.
    var followsGameRules: Bool { PokemonLegality.verified(self) != nil }
    /// Whether an app from before the Johto species would accept it: #1-151 and what they learn there.
    var isReadableByKantoApps: Bool { PokemonLegality.verified(self, through: PokemonLegality.kantoAppsLastDex) != nil }
}
