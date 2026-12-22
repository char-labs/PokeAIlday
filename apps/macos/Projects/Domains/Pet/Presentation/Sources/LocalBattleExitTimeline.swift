import Foundation
import PetDomain

enum LocalTrainerVictoryPresentation {
    // HGSS ov12_0225D990: solo enemy starts at (336, 50) and slides left 5 DS pixels per VBlank to x=224 (ov07_022377DC, enemy row, posIn=1).
    static let slideFrames = 23
    // ov12_0225D890: the enemy leaves right 5 DS pixels per VBlank and is gone at x >= 296.
    static let exitFrames = 15

    static func frame(step: LocalBattleStep, tick: Int) -> BattleAnimationFrame {
        var frame = LocalBattleIdlePresentation.frame(player: step.player, opponent: step.opponent, opponentCaptured: step.opponentCaptured)
        frame.message = step.message
        if let id = step.gymID, let appearance = step.trainerAppearance {
            if appearance == .fieldDialogue || appearance == .wonBattle || appearance == .wonStanding {
                frame.opponentOpacity = 0
                frame.opponentHUDX = -256
                frame.playerOpacity = 0
                frame.playerHUDX = 256
            }
            if appearance == .leaving {
                let x = CGFloat(224 + 5 * max(0, tick))
                if x < 296 { frame.opponentTrainer = (id, 0, x, 50) }
                return frame
            }
            let slideTick = appearance.slidesIn ? min(slideFrames, max(0, tick)) : slideFrames
            // The pre-battle lines stand on the platform like a leader's intro; 224 is the victory position.
            let x = appearance == .fieldDialogue ? BattleEntranceTimeline.leaderX : max(224, CGFloat(336 - 5 * slideTick))
            frame.opponentTrainer = (id, 0, x, 50)
            if slideTick < slideFrames { frame.message = "" }
        }
        return frame
    }
}

struct LocalBattleExitTimeline {
    var reducedMotion = false
    var duration: Int { reducedMotion ? 1 : 24 }
    func frame(step: LocalBattleStep, at tick: Int) -> BattleAnimationFrame {
        var frame = LocalTrainerVictoryPresentation.frame(step: step, tick: LocalTrainerVictoryPresentation.slideFrames)
        frame.battleExitOpacity = min(1, max(0, Double(tick) / Double(duration)))
        return frame
    }
}
