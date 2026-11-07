import Foundation
import PetDomain

/// Shares the existing battle timeline's faint choreography with local receipts.
enum LocalFaintFeedback {
    static func frame(player: GamePokemon, opponent: GamePokemon, message: String,
                      isPlayer: Bool, tick: Int, reducedMotion: Bool) -> BattleAnimationFrame {
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.message = message
        let progress = reducedMotion ? 1 : min(1, max(0, Double(tick) / 30))
        if isPlayer { frame.playerOpacity = 1 - progress; frame.playerY = floor(12 * progress) * 2 }
        else { frame.opponentOpacity = 1 - progress; frame.opponentY = floor(12 * progress) * 2 }
        return frame
    }
}
