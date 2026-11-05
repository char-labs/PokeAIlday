import Foundation
import PetDomain

/// Pure entrance frames. The caller owns the encounter-key playback gate.
struct BattleEntranceTimeline {
    let player: GamePokemon
    let opponent: GamePokemon
    let reducedMotion: Bool
    var mode: HGSSBattleMode = .wild

    var totalFrames: Int { reducedMotion ? 8 : 54 }

    func frame(at requested: Int) -> BattleAnimationFrame {
        let tick = min(totalFrames, max(0, requested))
        var result = BattleAnimationFrame(player: player, opponent: opponent)
        let opponentName = PokemonDisplayName.name(for: opponent.name)
        if let value = opponentName.unicodeScalars.last?.value, (0xAC00...0xD7A3).contains(value) {
            let particle = (value - 0xAC00) % 28 == 0 ? "가" : "이"
            result.message = "\(mode.introductionPrefix) \(opponentName)\(particle) 나타났다!"
        } else {
            result.message = "\(mode.introductionPrefix) \(opponentName) 등장!"
        }
        result.spriteTick = reducedMotion ? 0 : tick
        guard !reducedMotion else { return result }
        let opponentProgress = min(1, Double(tick) / 24)
        let playerProgress = min(1, max(0, Double(tick - 12) / 24))
        result.opponentX = quantize(256 * pow(1 - opponentProgress, 2))
        result.playerX = -quantize(256 * pow(1 - playerProgress, 2))
        if (24..<42).contains(tick) {
            result.opponentY = -quantize(abs(sin(Double(tick - 24) / 18 * .pi * 2)) * 8)
        }
        if (36..<50).contains(tick) {
            result.playerY = -quantize(sin(Double(tick - 36) / 14 * .pi) * 6)
        }
        result.opponentHUDX = -quantize(256 * (1 - min(1, max(0, Double(tick - 18) / 18))))
        result.playerHUDX = quantize(256 * (1 - min(1, max(0, Double(tick - 30) / 18))))
        return result
    }

    private func quantize(_ value: Double) -> CGFloat { CGFloat(floor(value / 2) * 2) }
}
