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

    /// Battler_CanSelectAction: a recharge, rampage, Uproar or two-turn lock skips the command menu and the turn goes on
    /// by itself. Struggle is not a lock, so it still waits for FIGHT.
    static func skipsCommandMenu(player: GamePokemon, battle: BattleState?) -> Bool {
        guard let battle, forcedAction(player: player, battle: battle) != nil else { return false }
        return LocalBattleMoveAvailability.forcedAction(pokemon: player, conditions: battle.playerConditions ?? [:]) != nil
    }
}
