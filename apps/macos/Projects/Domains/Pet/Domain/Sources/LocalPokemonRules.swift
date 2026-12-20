import Foundation

extension GamePokemon {
    /// HP, Attack, Defense, Sp. Atk, Sp. Def and Speed from the HGSS formula (no EVs in this game).
    /// `CalcMonLevelAndStats`: (2 × base + IV + EV / 4) × level / 100.
    static func localStats(base: [Int], ivs: [Int], evs: [Int]? = nil, nature: LocalBattleCatalog.Nature, level: Int) -> [Int] {
        base.enumerated().map { index, base -> Int in
            let raw = (2 * base + ivs[index] + (evs?[index] ?? 0) / 4) * level / 100
            if index == 0 { return raw + level + 10 }
            let factor = nature.increasedStat == nature.decreasedStat ? 100 : nature.increasedStat == index ? 110 : nature.decreasedStat == index ? 90 : 100
            return (raw + 5) * factor / 100
        }
    }

    static let maxEffortTotal = 510, maxEffortPerStat = 255, maxVitaminEffort = 100

    /// `TryModEV`: a vitamin adds 10 up to 100 in its stat, keeping the total at most 510; nil when it would fail.
    static func vitaminEffort(_ current: [Int]?, stat: Int, by amount: Int = 10) -> [Int]? {
        var evs = current ?? Array(repeating: 0, count: 6)
        let others = evs.reduce(0, +) - evs[stat]
        guard evs[stat] < maxVitaminEffort, evs[stat] + others < maxEffortTotal else { return nil }
        evs[stat] = min(maxEffortTotal - others, min(maxVitaminEffort, evs[stat] + amount))
        return evs
    }

    /// `BattleScript_CalcEffortValues`: each participant gains the defeated species' yield in HGSS stat order
    /// (HP, Atk, Def, Spe, SpA, SpD), stopping at 510 in total and 255 per stat. Level 100 gains none.
    mutating func gainEffort(_ yield: [Int]) {
        guard yield.count == 6, progression.profile.level < 100 else { return }
        var evs = effortValues ?? Array(repeating: 0, count: 6)
        var total = evs.reduce(0, +)
        for stat in [0, 1, 2, 5, 3, 4] {
            guard total < Self.maxEffortTotal else { break }
            let gain = min(yield[stat], Self.maxEffortTotal - total, Self.maxEffortPerStat - evs[stat])
            evs[stat] += gain; total += gain
        }
        effortValues = evs
    }

    mutating func refreshLocalStats(random: inout LocalBattleRandom, initialIVs: [Int]? = nil, initialNature: String? = nil, initialAbilitySlot: Int? = nil) {
        guard let entry = LocalBattleCatalog.stats.species.first(where: { $0.name == name }) else { return }
        let old = serverStats
        let ivs = old?.ivs ?? initialIVs ?? (0..<6).map { _ in random.next(32) }
        let nature = LocalBattleCatalog.stats.natures.first { $0.name == (old?.nature ?? initialNature) }
            ?? LocalBattleCatalog.stats.natures[random.next(LocalBattleCatalog.stats.natures.count)]
        let level = progression.profile.level
        let previousMax = maxHP
        let values = Self.localStats(base: entry.baseStats, ivs: ivs, evs: effortValues, nature: nature, level: level)
        serverStats = ServerStats(catalogVersion: "local-v1", dexNumber: entry.dexNumber, ivs: ivs,
                                  nature: nature.name, values: values, captureRate: entry.captureRate)
        progression.evolutionStats = .init(ivs: ivs, nature: nature.name, effortValues: effortValues)
        if let slots = LocalBattleCatalog.abilities.species[String(entry.dexNumber)], !slots.isEmpty {
            let chosen = slots.first { $0.slot == (ability?.slot ?? initialAbilitySlot) } ?? slots[random.next(slots.count)]
            if let definition = LocalBattleCatalog.abilities.abilities.first(where: { $0.id == chosen.abilityId }) {
                ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: entry.dexNumber, slot: chosen.slot,
                    abilityId: definition.id, identifier: definition.identifier, displayName: definition.displayName,
                    supported: LocalAbilityEffects.supported.contains(definition.identifier))
            }
        }
        hp = old == nil ? maxHP : hp == 0 ? 0 : min(maxHP, max(1, hp + maxHP - previousMax))
        reconcileLocalMoves()
    }

    public func localRecoveryReason(_ item: InventoryItem, moveSlot: Int? = nil) -> String? {
        if let stat = item.effortStat { return Self.vitaminEffort(effortValues, stat: stat) == nil ? "MAX_EFFORT" : nil }
        if item.revivalHP(maximumHP: maxHP) != nil { return hp == 0 ? nil : "NOT_FAINTED" }
        // HGSS PP items also work on a fainted Pokémon.
        if item.category == .pp {
            guard let slot = moveSlot, moves.indices.contains(slot) else { return "INVALID_MOVE" }
            if item == .ppUp { return moves[slot].ppUps < 3 ? nil : "MAX_PP_UPS" }
            return moves[slot].pp < moves[slot].maxPP ? nil : "FULL_PP"
        }
        if hp <= 0 { return "FAINTED" }
        if item == .fullRestore { return hp < maxHP || status != nil ? nil : "FULL_HP" }
        if item.healingAmount != nil { return hp < maxHP ? nil : "FULL_HP" }
        return status.map { item.cures($0) } == true ? nil : "NO_MATCHING_STATUS"
    }
}
