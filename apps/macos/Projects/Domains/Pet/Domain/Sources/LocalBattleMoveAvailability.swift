public enum LocalBattleMoveAvailability {
    public static func moves(pokemon: GamePokemon, opponent: GamePokemon?, conditions: [String:Int], opponentConditions: [String:Int]) -> [GameMove] {
        pokemon.moves.map { original in
            var move = original
            let allowed = opponent.map { !LocalAdvancedControlEffects.blocked(move,own:conditions,other:opponentConditions,opponent:$0) } ?? true
            move.applyLocalBattleSupport(allowed)
            return move
        }
    }
}
