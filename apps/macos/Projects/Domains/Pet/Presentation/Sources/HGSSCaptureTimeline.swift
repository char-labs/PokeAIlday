import Foundation
import PetDomain

/// Source state order: GetPokemonTask in battle_command.c. Pixel art comes from NARC8.
/// Travel/affine motion is reconstructed; it is not the original overlay07 task interpreter.
struct HGSSCaptureTimeline {
    enum Phase: Equatable { case throwing, opening, absorbing, closing, falling, shaking, outcome, finished }
    struct Visual {
        var phase: Phase
        var ball: InventoryItem
        var cell = 0
        var point = CGPoint(x: 384, y: 168)
        var angle = 0.0
        var ballOpacity = 1.0
        var opponentScale = 1.0
        var opponentOpacity = 1.0
        var whiteTint = 0.0
        var flash = 0.0
        var sparkle = 0.0
        var locked = false
    }
    let attempt: LocalCaptureAttempt
    var reducedMotion = false
    var visibleShakes: Int { attempt.result.success ? 3 : min(3, max(0, attempt.result.shakes)) }
    private var throwFrames: Int { reducedMotion ? 6 : 24 }
    private var openFrames: Int {
        if reducedMotion { return 4 }
        // Master Ball NANR sequence 1 holds cells 0/8/9 for 10/10/50 ticks.
        // The absorption phase also displays cell 9.
        return attempt.ball == .masterBall ? 70 - absorbFrames : 23
    }
    private var absorbFrames: Int { reducedMotion ? 6 : 24 }
    private var closeFrames: Int { reducedMotion ? 4 : 10 }
    private var fallFrames: Int { reducedMotion ? 4 : 36 }
    private var shakeFrames: Int { reducedMotion ? 6 : 36 } // Motion then original12-frame pause.
    var shakeStart: Int { throwFrames + openFrames + absorbFrames + closeFrames + fallFrames }
    var outcomeStart: Int { shakeStart + visibleShakes * shakeFrames }
    var duration: Int {
        if attempt.deflected { return throwFrames + (reducedMotion ? 4 : 10) }
        return outcomeStart + (reducedMotion ? 12 : 40)
    }

    func visual(at tick: Int) -> Visual {
        let tick = max(0, tick)
        var v = Visual(phase: .throwing, ball: attempt.ball)
        if tick < throwFrames {
            let t = Double(tick) / Double(throwFrames)
            v.point = reducedMotion ? .init(x: 384, y: 120) : .init(x: 32 + 352 * t, y: 242 - 122 * t - sin(t * .pi) * 100)
            let spin = [0, 1, 2, 3, 4, 5, 6, 7]
            let timing = [2, 2, 6, 2, 2, 2, 6, 2]
            var index = tick % 24
            for (cell, frames) in zip(spin, timing) {
                if index < frames { v.cell = reducedMotion ? 0 : cell; break }
                index -= frames
            }
            return v
        }
        var local = tick - throwFrames
        v.point.y = 120
        if attempt.deflected {
            let t = min(1, Double(local) / Double(duration - throwFrames))
            if !reducedMotion {
                // ov07_0223308C targets DS (60, 180) over ten ticks with a 12-pixel arc.
                v.point.x += (120 - v.point.x) * t
                v.point.y += (360 - v.point.y) * t - 24 * sin(.pi * t)
                v.cell = (local / 2) % 8
            }
            v.ballOpacity = tick >= duration ? 0 : 1
            return v
        }
        if local < openFrames {
            v.phase = .opening
            v.cell = reducedMotion ? 9 : (local < 10 ? 0 : local < 20 ? 8 : 9)
            v.flash = reducedMotion ? 0 : sin(Double(local) / Double(openFrames) * .pi) * 0.5
            return v
        }
        local -= openFrames
        if local < absorbFrames {
            let t = Double(local) / Double(absorbFrames)
            v.phase = .absorbing; v.cell = 9
            v.opponentScale = reducedMotion ? 1 : max(0.02, 1 - t)
            v.opponentOpacity = 1 - t
            v.whiteTint = min(1, t * 3)
            return v
        }
        v.opponentScale = 0.02; v.opponentOpacity = 0
        local -= absorbFrames
        if local < closeFrames {
            v.phase = .closing; v.cell = local < closeFrames / 2 ? 8 : 0
            return v
        }
        local -= closeFrames
        if local < fallFrames {
            let t = Double(local) / Double(fallFrames)
            v.phase = .falling
            // Drop, contact, two diminishing bounces; all coordinates snap to DS pixels.
            if reducedMotion { v.point.y = 168 }
            else if t < 0.5 { v.point.y = 120 + 48 * pow(t * 2, 2) }
            else { v.point.y = 168 - abs(sin((t - 0.5) * 4 * .pi)) * 28 * (1 - t) }
            return v
        }
        v.point.y = 168
        if tick < outcomeStart {
            v.phase = .shaking
            let offset = (tick - shakeStart) % shakeFrames
            if !reducedMotion, offset < 24 {
                let angle = sin(Double(offset) / 24 * 2 * .pi)
                v.angle = angle * 24
                v.point.x += floor(angle * 3) * 2
            }
            return v
        }
        v.phase = tick >= duration ? .finished : .outcome
        let t = min(1, Double(tick - outcomeStart) / Double(duration - outcomeStart))
        if attempt.result.success {
            v.locked = t >= 0.3
            v.sparkle = reducedMotion ? 0 : max(0, 1 - abs(t - 0.55) * 3)
            v.ballOpacity = tick >= duration ? 0 : 1
        } else {
            v.cell = t < 0.5 ? 9 : 0
            v.ballOpacity = max(0, 1 - t * 2)
            v.opponentScale = reducedMotion ? 1 : max(0.02, t)
            v.opponentOpacity = min(1, t * 2)
            v.whiteTint = max(0, 1 - t * 2)
            v.flash = reducedMotion ? 0 : sin(t * .pi) * 0.65
        }
        return v
    }

    func frame(player: GamePokemon, opponent: GamePokemon, message: String, at tick: Int) -> BattleAnimationFrame {
        let visual = visual(at: tick)
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.message = message
        frame.capture = visual
        frame.opponentOpacity = visual.opponentOpacity
        return frame
    }
}
