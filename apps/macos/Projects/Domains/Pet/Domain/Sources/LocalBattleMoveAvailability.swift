public enum LocalBattleMoveAvailability {
    public static func forcedAction(pokemon: GamePokemon, conditions: [String: Int]) -> LocalBattleForcedAction? {
        if conditions["recharge", default: 0] > 0 { return .recharge }
        let locked = ["rampage-turns", "rollout-count", "uproar-turns"].contains { conditions[$0, default: 0] > 0 }
        if locked, let slot = conditions["locked-slot"], pokemon.moves.indices.contains(slot),
           let moveID = conditions["locked-move"], pokemon.moves[slot].moveId == moveID {
            return .move(slot: slot)
        }
        if let storedSlot = conditions["charging-slot"], storedSlot > 0,
           pokemon.moves.indices.contains(storedSlot - 1), let moveID = conditions["charging-move"],
           pokemon.moves[storedSlot - 1].moveId == moveID {
            return .move(slot: storedSlot - 1)
        }
        return nil
    }

    public static func moves(pokemon: GamePokemon, opponent: GamePokemon?, conditions: [String:Int], opponentConditions: [String:Int]) -> [GameMove] {
        pokemon.moves.map { original in
            var move = original
            let allowed = opponent.map { !LocalAdvancedControlEffects.blocked(move,own:conditions,other:opponentConditions,opponent:$0) } ?? true
            move.applyLocalBattleSupport(allowed)
            return move
        }
    }
}
