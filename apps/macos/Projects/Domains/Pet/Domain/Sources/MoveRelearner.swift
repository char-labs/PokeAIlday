import Foundation

public extension TrainerGame {
    /// HGSS `MoveRelearner_GetEligibleLevelUpMoves` (src/move_relearner.c): the current species' level-up
    /// moves at or below its level, in learnset order, without moves it knows or repeats.
    /// App choice (2026-11-27): no 20-move cap; HGSS stops the list at 20.
    func relearnableMoves(for pokemonID: UUID) -> [GameMove] {
        guard let pet = pokemon.first(where: { $0.id == pokemonID }),
              let dex = KantoSpecies.species(named: pet.name)?.dexNumber,
              let species = LocalMoveCatalog.data.species.first(where: { $0.dexNumber == dex }) else { return [] }
        let known = Set(pet.moves.compactMap { $0.moveId ?? MoveDisplayName.moveID(for: $0.name) })
        var ids: [Int] = []
        for entry in species.learnset where entry.level <= pet.progression.profile.level
            && !known.contains(entry.moveId) && !ids.contains(entry.moveId) { ids.append(entry.moveId) }
        return ids.compactMap { id in
            guard var move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }) else { return nil }
            move.applyLocalSupport()
            return move
        }
    }

    /// One Heart Scale per remembered move (scr_seq_0948_T30R0601.s), taken only with the move itself.
    /// The move arrives at full PP with no PP Ups; 4 known moves need a forgettable slot.
    @discardableResult
    mutating func relearnMove(_ moveID: Int, to pokemonID: UUID, replacing slot: Int) -> Bool {
        guard !serverAuthority, isLocalCatalog, battle == nil, inventory.quantity(of: .heartScale) > 0,
              let index = pokemon.firstIndex(where: { $0.id == pokemonID }),
              let move = relearnableMoves(for: pokemonID).first(where: { $0.moveId == moveID }) else { return false }
        var pet = pokemon[index]
        if pet.moves.count < 4 {
            guard slot == pet.moves.count else { return false }
            pet.moves.append(move)
        } else {
            guard pet.moves.indices.contains(slot), MachineLearning.canForget(pet.moves[slot]) else { return false }
            pet.moves[slot] = move
        }
        if let state = pet.learning, state.pending.contains(where: { $0.moveId == moveID }) {
            pet.learning = MoveLearningState(catalogVersion: state.catalogVersion, level: state.level, species: state.species,
                processed: state.processed + [moveID], pending: state.pending.filter { $0.moveId != moveID })
        }
        inventory.consume(.heartScale)
        pokemon[index] = pet
        return true
    }
}
