import Foundation

extension GamePokemon {
    /// HP, Attack, Defense, Sp. Atk, Sp. Def and Speed from the HGSS formula (no EVs in this game).
    static func localStats(base: [Int], ivs: [Int], nature: LocalBattleCatalog.Nature, level: Int) -> [Int] {
        base.enumerated().map { index, base -> Int in
            let raw = (2 * base + ivs[index]) * level / 100
            if index == 0 { return raw + level + 10 }
            let factor = nature.increasedStat == nature.decreasedStat ? 100 : nature.increasedStat == index ? 110 : nature.decreasedStat == index ? 90 : 100
            return (raw + 5) * factor / 100
        }
    }

    mutating func refreshLocalStats(random: inout LocalBattleRandom, initialIVs: [Int]? = nil, initialNature: String? = nil, initialAbilitySlot: Int? = nil) {
        guard let entry = LocalBattleCatalog.stats.species.first(where: { $0.name == name }) else { return }
        let old = serverStats
        let ivs = old?.ivs ?? initialIVs ?? (0..<6).map { _ in random.next(32) }
        let nature = LocalBattleCatalog.stats.natures.first { $0.name == (old?.nature ?? initialNature) }
            ?? LocalBattleCatalog.stats.natures[random.next(LocalBattleCatalog.stats.natures.count)]
        let level = progression.profile.level
        let previousMax = maxHP
        let values = Self.localStats(base: entry.baseStats, ivs: ivs, nature: nature, level: level)
        serverStats = ServerStats(catalogVersion: "local-v1", dexNumber: entry.dexNumber, ivs: ivs,
                                  nature: nature.name, values: values, captureRate: entry.captureRate)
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
        if item.revivalHP(maximumHP: maxHP) != nil { return hp == 0 ? nil : "NOT_FAINTED" }
        // HGSS PP items also work on a fainted Pokémon.
        if item.category == .pp {
            guard let slot = moveSlot, moves.indices.contains(slot) else { return "INVALID_MOVE" }
            if item == .ppUp { return moves[slot].ppUps < 3 ? nil : "MAX_PP_UPS" }
            return moves[slot].pp < moves[slot].maxPP ? nil : "FULL_PP"
        }
        if hp <= 0 { return "FAINTED" }
        if item.healingAmount != nil { return hp < maxHP ? nil : "FULL_HP" }
        return status.map { item.cures($0) } == true ? nil : "NO_MATCHING_STATUS"
    }
}
