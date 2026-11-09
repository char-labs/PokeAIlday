import Foundation
import PetDomain

/// Shares the existing battle timeline's faint choreography with local receipts.
enum LocalFaintFeedback {
    static func duration(reducedMotion: Bool) -> Int { reducedMotion ? 1 : 48 }

    static func frame(player: GamePokemon, opponent: GamePokemon, message: String,
                      isPlayer: Bool, tick: Int, reducedMotion: Bool) -> BattleAnimationFrame {
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.message = message
        let progress = reducedMotion ? 1 : min(1, max(0, Double(tick) / 30))
        if isPlayer { frame.playerOpacity = 1 - progress; frame.playerY = floor(12 * progress) * 2 }
        else { frame.opponentOpacity = 1 - progress; frame.opponentY = floor(12 * progress) * 2 }
        let hud = reducedMotion ? 1 : min(1, max(0, Double(tick - 30) / 18))
        if isPlayer {
            frame.playerHUDX = floor(256 * hud / 2) * 2
            if opponent.hp == 0 { frame.opponentOpacity = 0; frame.opponentHUDX = -256 }
        } else {
            frame.opponentHUDX = -floor(256 * hud / 2) * 2
            if player.hp == 0 { frame.playerOpacity = 0; frame.playerHUDX = 256 }
        }
        return frame
    }
}
