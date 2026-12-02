import PetDomain

/// Only resting/reopened scenes use this policy; hit and faint receipts own their visibility.
enum LocalBattleIdlePresentation {
    static func message(for player: GamePokemon) -> String {
        let name = PokemonDisplayName.name(of: player)
        return player.hp > 0 ? L10n.t("{name|은/는} 무엇을 할까?", ["name": name]) : L10n.t("{name|은/는} 쓰러졌다!", ["name": name])
    }

    static func frame(player: GamePokemon, opponent: GamePokemon, opponentCaptured: Bool = false, battle: BattleState? = nil) -> BattleAnimationFrame {
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.message = message(for: player)
        // subscript_0114_BatonPass deletes the passer and slides its HUD out before the party list opens.
        if player.hp == 0 || battle?.pendingPlayerSwitch == "baton-pass" { frame.playerOpacity = 0; frame.playerHUDX = 256 }
        if opponent.hp == 0 || opponentCaptured || battle?.pendingOpponentSwitch == "baton-pass" { frame.opponentOpacity = 0; frame.opponentHUDX = -256 }
        return frame
    }
}
