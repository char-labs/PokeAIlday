import PetDomain

/// A continuation, recharge, or Struggle bypasses the move grid.
enum LocalBattleFightPolicy {
    static func forcedAction(player: GamePokemon, battle: BattleState?) -> LocalBattleForcedAction? {
        guard let battle, player.hp > 0, battle.wild.hp > 0, !battle.awaitsPlayerSwitch else { return nil }
        let conditions = battle.playerConditions ?? [:]
        if let forced = LocalBattleMoveAvailability.forcedAction(pokemon: player, conditions: conditions) { return forced }
        let moves = LocalBattleMoveAvailability.moves(pokemon: player, opponent: battle.wild, conditions: conditions,
            opponentConditions: battle.opponentConditions ?? [:])
        // The strike command uses slot -1 for Struggle.
        return moves.isEmpty || GymMoveEligibility.canUseStruggle(moves) ? .move(slot: -1) : nil
    }
}
