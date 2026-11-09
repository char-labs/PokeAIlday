import Foundation
import PetDomain

/// Pure entrance frames. The caller owns the encounter-key playback gate.
struct BattleEntranceTimeline {
    let player: GamePokemon
    let opponent: GamePokemon
    let reducedMotion: Bool
    var mode: HGSSBattleMode = .wild

    var entryCatalog: HGSSPokemonEntry? = .shared
    var totalFrames: Int {
        reducedMotion ? 8 : max(54, max(24 + (entryCatalog?.duration(pokemon: opponent, back: false) ?? 0),
            36 + (entryCatalog?.duration(pokemon: player, back: true) ?? 0)))
    }

    func frame(at requested: Int) -> BattleAnimationFrame {
        let tick = min(totalFrames, max(0, requested))
        var result = LocalBattleIdlePresentation.frame(player: player, opponent: opponent)
        let opponentName = PokemonDisplayName.name(for: opponent.name)
        result.message = "\(mode.introductionPrefix) \(LearningText.nominative(opponentName)) 나타났다!"
        result.spriteTick = reducedMotion ? 0 : tick
        guard !reducedMotion else { return result }
        let opponentProgress = min(1, Double(tick) / 24)
        let playerProgress = min(1, max(0, Double(tick - 12) / 24))
        result.opponentX = quantize(256 * pow(1 - opponentProgress, 2))
        result.playerX = -quantize(256 * pow(1 - playerProgress, 2))
        result.opponentEntryTick = tick >= 24 ? tick - 24 : nil
        result.playerEntryTick = tick >= 36 ? tick - 36 : nil
        result.opponentHUDX = opponent.hp == 0 ? -256 : -quantize(256 * (1 - min(1, max(0, Double(tick - 18) / 18))))
        result.playerHUDX = player.hp == 0 ? 256 : quantize(256 * (1 - min(1, max(0, Double(tick - 30) / 18))))
        return result
    }

    private func quantize(_ value: Double) -> CGFloat { CGFloat(floor(value / 2) * 2) }
}
