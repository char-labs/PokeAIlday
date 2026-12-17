import Foundation

extension KantoSpecies {
    static let stoneEvolutions: [InventoryItem: [Int: Int]] = [
        .fireStone: [37: 38, 58: 59, 133: 136],
        .waterStone: [61: 62, 90: 91, 120: 121, 133: 134],
        .thunderStone: [25: 26, 133: 135],
        .leafStone: [44: 45, 70: 71, 102: 103],
        .moonStone: [30: 31, 33: 34, 35: 36, 39: 40],
        .sunStone: [44: 182, 191: 192],
    ]
}

extension TrainerGame {
    public func evolutionStoneTarget(_ item: InventoryItem, for pokemonID: UUID) -> KantoSpecies? {
        guard !serverAuthority, activitySyncVersion == 0, battle == nil, !requiresRosterCapacityResolution(),
              inventory.quantity(of: item) > 0,
              let pet = pokemon.first(where: { $0.id == pokemonID }),
              pet.progression.pendingEvolution == nil,
              let source = KantoSpecies.species(named: pet.progression.profile.speciesName),
              let targetID = KantoSpecies.stoneEvolutions[item]?[source.dexNumber] else { return nil }
        return KantoSpecies.species(dexNumber: targetID)
    }

    @discardableResult
    public mutating func useEvolutionStone(_ item: InventoryItem, on pokemonID: UUID, expecting targetID: Int) -> Bool {
        guard let target = evolutionStoneTarget(item, for: pokemonID), target.dexNumber == targetID,
              let index = pokemon.firstIndex(where: { $0.id == pokemonID }) else { return false }
        var next = self
        if next.pokemon[index].serverStats?.catalogVersion != "local-v1" {
            let hp = next.pokemon[index].hp, missingHP = max(0, next.pokemon[index].maxHP - hp)
            var random = LocalBattleRandom(state: 0)
            next.pokemon[index].refreshLocalStats(random: &random)
            next.pokemon[index].hp = hp == 0 ? 0 : max(1, next.pokemon[index].maxHP - missingHP)
        }
        next.pokemon[index].progression.prepareStoneEvolution(to: target)
        next.acceptEvolution(of: pokemonID)
        guard next.pokemon[index].name == target.name, next.inventory.consume(item) else { return false }
        self = next
        return true
    }
}
