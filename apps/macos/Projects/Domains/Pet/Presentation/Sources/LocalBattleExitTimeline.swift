import Foundation
import PetDomain

enum LocalTrainerVictoryPresentation {
    // HGSS ov12_0225D990: solo enemy starts at (336, 50) and slides left 5 DS pixels per VBlank to x=224 (ov07_022377DC, enemy row, posIn=1).
    static let slideFrames = 23

    static func frame(step: LocalBattleStep, tick: Int) -> BattleAnimationFrame {
        var frame = LocalBattleIdlePresentation.frame(player: step.player, opponent: step.opponent)
        frame.message = step.message
        if let id = step.gymID, let appearance = step.trainerAppearance {
            if appearance == .fieldDialogue || appearance == .wonBattle {
                frame.opponentOpacity = 0
                frame.opponentHUDX = -256
                frame.playerOpacity = 0
                frame.playerHUDX = 256
            }
            let slideTick = appearance.slidesIn ? min(slideFrames, max(0, tick)) : slideFrames
            frame.opponentTrainer = (id, 0, max(224, CGFloat(336 - 5 * slideTick)), 50)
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
        if step.opponentCaptured { frame.opponentOpacity = 0 }
        frame.battleExitOpacity = min(1, max(0, Double(tick) / Double(duration)))
        return frame
    }
}
