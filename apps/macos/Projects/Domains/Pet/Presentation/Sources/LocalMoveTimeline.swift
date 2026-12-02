import Foundation
import PetDomain

/// A local move page: the move announcement (the original HGSS animation when there is one, otherwise a short
/// generic effect after a 6-tick windup), then 18 ticks of HP scrolling. Ticks run at 30 Hz.
@MainActor struct LocalMoveTimeline {
    let step: LocalBattleStep
    let move: GameMove?
    let original: HGSSOriginalMovePlayback?
    let reducedMotion: Bool
    let playerHP: Int
    let opponentHP: Int
    let windup: Int
    let effectFrames: Int
    var duration: Int { windup + effectFrames + 18 }

    /// Whether the page has anything to play: an animated move or an HP change.
    static func plays(_ step: LocalBattleStep) -> Bool {
        guard let playerHP = step.initialPlayerHP, let opponentHP = step.initialOpponentHP else { return false }
        return animatedMove(of: step) != nil || playerHP != step.player.hp || opponentHP != step.opponent.hp
    }

    static func animatedMove(of step: LocalBattleStep) -> GameMove? { step.playsMoveAnimation ? step.move : nil }

    init?(step: LocalBattleStep, original: HGSSOriginalMovePlayback?, reducedMotion: Bool) {
        guard Self.plays(step), let playerHP = step.initialPlayerHP, let opponentHP = step.initialOpponentHP else { return nil }
        let move = Self.animatedMove(of: step)
        self.step = step
        self.move = move
        self.original = original
        self.reducedMotion = reducedMotion
        self.playerHP = playerHP
        self.opponentHP = opponentHP
        effectFrames = original.map { $0.duration } ?? (move == nil ? 0 : 24)
        windup = original == nil && move != nil ? 6 : 0
    }

    func frame(at tick: Int) -> BattleAnimationFrame {
        var frame = BattleAnimationFrame(player: step.player, opponent: step.opponent)
        let progress = min(1, max(0, Double(tick - windup - effectFrames) / 18))
        frame.player.hp = playerHP + Int(Double(step.player.hp - playerHP) * progress)
        frame.opponent.hp = opponentHP + Int(Double(step.opponent.hp - opponentHP) * progress)
        frame.message = step.message
        if tick < windup + effectFrames {
            if let before = step.initialPlayerSubstitute { frame.player.battleSubstitute = before }
            if let before = step.initialOpponentSubstitute { frame.opponent.battleSubstitute = before }
        }
        if let move, (windup..<(windup + effectFrames)).contains(tick) {
            frame.target = step.playerActs ? "opponent" : "player"
            frame.move = move.name
            frame.effectProgress = Double(tick - windup) / Double(effectFrames)
            if let original {
                frame.originalMoveID = move.moveId
                frame.originalPlayerActs = step.playerActs
                frame.originalAnimationVariant = step.animationVariant
                frame.originalMovePower = move.power
                frame.originalFrame = reducedMotion ? original.duration / 2 : tick - windup
                let visual = original.visualFrame(at: frame.originalFrame!, reducedMotion: reducedMotion)
                frame.originalVisuals = visual
                if step.playerActs {
                    frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                    frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                } else {
                    frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                    frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                }
            }
            frame.weatherMotion = !reducedMotion
            let effects = ["fire": "flame", "water": "water", "electric": "electric", "grass": "leaf", "ice": "ice", "psychic": "psychic", "ghost": "psychic", "dark": "psychic", "poison": "psychic", "flying": "wing", "dragon": "flame", "bug": "leaf", "ground": "impact", "rock": "impact", "steel": "impact", "fighting": "impact", "normal": "impact"]
            frame.effect = effects[move.type?.lowercased() ?? ""] ?? "impact"
            if move.damageClass == "status" {
                frame.effect = "psychic"
                if ["Recover", "Rest", "Synthesis", "Moonlight", "Morning Sun", "Soft-Boiled", "Milk Drink", "Slack Off"].contains(move.name) {
                    frame.effect = "recovery"
                    frame.target = step.playerActs ? "player" : "opponent"
                }
            }
            if original == nil, !reducedMotion, move.damageClass != "status" {
                let displacement = CGFloat(sin(frame.effectProgress * .pi) * 12)
                if step.playerActs { frame.playerX = displacement }
                else { frame.opponentX = -displacement }
            }
        }
        return frame
    }
}
