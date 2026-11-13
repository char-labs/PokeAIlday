import PetDomain

/// Only resting/reopened scenes use this policy; hit and faint receipts own their visibility.
enum LocalBattleIdlePresentation {
    static func message(for player: GamePokemon) -> String {
        let name = PokemonDisplayName.name(for: player.name)
        return player.hp > 0 ? L10n.t("{name|은/는} 무엇을 할까?", ["name": name]) : L10n.t("{name|은/는} 쓰러졌다!", ["name": name])
    }

    static func frame(player: GamePokemon, opponent: GamePokemon) -> BattleAnimationFrame {
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.message = message(for: player)
        if player.hp == 0 { frame.playerOpacity = 0; frame.playerHUDX = 256 }
        if opponent.hp == 0 { frame.opponentOpacity = 0; frame.opponentHUDX = -256 }
        return frame
    }
}
