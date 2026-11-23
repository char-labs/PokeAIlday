import Foundation
import PetDomain

/// Source sub0009 orders recall, HUD out, ball send-out,72-frame wait, HUD in, then hazards.
/// The arc/affine motion is reconstructed; no original-task frame equivalence is asserted.
struct HGSSSwitchTimeline {
    struct Visual {
        let isPlayer: Bool
        let kind: LocalPokemonTransition.Kind
        let ball: InventoryItem
        var point: CGPoint
        var cell = 0
        var ballOpacity = 0.0
        var scale = 1.0
        var tint = 0.0
        var flash = 0.0
        var recallBeam = 0.0
        /// Ball spin in degrees, and its palette fade to white before it opens (battle start).
        var rotation = 0.0
        var ballWhite = 0.0
        /// Picture tint colour; nil keeps white for a send-out.
        var tintRGB555: Int?
    }
    let transition: LocalPokemonTransition
    var reducedMotion = false
    var entryDuration = 0
    var duration: Int {
        if reducedMotion { return transition.kind == .sendOut ? 18 : 12 }
        return transition.kind == .sendOut ? max(90, 64 + entryDuration) : transition.kind == .recall ? 48 : 24
    }

    func frame(player: GamePokemon, opponent: GamePokemon, message: String, at requested: Int) -> BattleAnimationFrame {
        let tick = min(duration, max(0, requested))
        let side = transition.isPlayer
        let center = side ? HGSSBattleLayout.playerTarget : HGSSBattleLayout.opponentTarget
        let direction = side ? -1.0 : 1.0
        var visual = Visual(isPlayer: side, kind: transition.kind, ball: transition.ball, point: center)
        var result = BattleAnimationFrame(player: player, opponent: opponent)
        result.message = message
        if player.hp == 0 { result.playerOpacity = 0 }
        if opponent.hp == 0 { result.opponentOpacity = 0 }
        var opacity = 1.0, hud = 0.0, offset = 0.0
        let progress = Double(tick) / Double(duration)
        switch transition.kind {
        case .recall:
            let shrink = reducedMotion ? progress : min(1, max(0, Double(tick - 8) / 24))
            visual.scale = reducedMotion ? 1 : max(0.02, 1 - shrink)
            visual.tint = reducedMotion ? 0 : min(1, Double(tick) / 12)
            visual.recallBeam = reducedMotion ? 0 : sin(shrink * .pi)
            opacity = tick >= duration ? 0 : 1 - shrink
            hud = reducedMotion ? (tick == duration ? 1 : 0) : min(1, max(0, Double(tick - 36) / 12))
        case .forcedExit:
            opacity = 1 - progress
            offset = reducedMotion ? 0 : direction * 240 * progress
            hud = reducedMotion ? (tick == duration ? 1 : 0) : progress
        case .sendOut:
            let release = reducedMotion ? min(1, max(0, Double(tick - 6) / 6)) : min(1, max(0, Double(tick - 40) / 24))
            opacity = release
            visual.scale = reducedMotion ? 1 : max(0.02, release)
            visual.tint = reducedMotion ? 0 : 1 - release
            if tick < (reducedMotion ? 12 : 56) {
                let flight = reducedMotion ? 1 : min(1, Double(tick) / 24)
                let start = side ? CGPoint(x: -24, y: 268) : CGPoint(x: 536, y: 40)
                visual.point = CGPoint(x: start.x + (center.x - start.x) * flight,
                    y: start.y + (center.y - start.y) * flight - (reducedMotion ? 0 : sin(flight * .pi) * 64))
                if tick < 24 && !reducedMotion {
                    let durations = [2, 2, 6, 2, 2, 2, 6, 2]
                    var local = tick % 24
                    for (cell, frames) in durations.enumerated() {
                        if local < frames { visual.cell = cell; break }
                        local -= frames
                    }
                } else { visual.cell = tick < (reducedMotion ? 6 : 34) ? 8 : 9 }
                visual.ballOpacity = tick < (reducedMotion ? 6 : 40) ? 1 : 1 - release
            }
            visual.flash = reducedMotion ? 0 : sin(release * .pi) * 0.8
            hud = reducedMotion ? (tick < 12 ? 1 : 0) : 1 - min(1, max(0, Double(tick - 72) / 18))
            if !reducedMotion, tick >= 64 {
                if side { result.playerEntryTick = tick - 64 }
                else { result.opponentEntryTick = tick - 64 }
            }
            result.spriteTick = reducedMotion ? 0 : max(0, tick - 40)
        }
        let hudOffset = HGSSBattleLayout.pixel(CGFloat(hud * (side ? 256 : -256)))
        if side {
            result.playerOpacity = opacity
            result.playerHUDX = hudOffset
            result.playerX = HGSSBattleLayout.pixel(CGFloat(offset))
            result.playerY = HGSSBattleLayout.pixel(CGFloat(0))
        } else {
            result.opponentOpacity = opacity
            result.opponentHUDX = hudOffset
            result.opponentX = HGSSBattleLayout.pixel(CGFloat(offset))
            result.opponentY = HGSSBattleLayout.pixel(CGFloat(0))
        }
        result.pokemonTransition = visual
        return result
    }
}
