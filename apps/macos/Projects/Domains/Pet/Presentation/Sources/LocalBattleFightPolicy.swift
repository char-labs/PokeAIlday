import PetDomain

/// A committed continuation or recharge bypasses the move grid.
enum LocalBattleFightPolicy {
    static func forcedAction(player: GamePokemon, battle: BattleState?) -> LocalBattleForcedAction? {
        guard let battle, player.hp > 0, battle.wild.hp > 0, !battle.awaitsPlayerSwitch else { return nil }
        return LocalBattleMoveAvailability.forcedAction(pokemon: player, conditions: battle.playerConditions ?? [:])
    }
}
