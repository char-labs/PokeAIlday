import Foundation
import PetDomain

/// A queued KO remains visible until its own faint animation, then stays withdrawn.
enum LocalBattleDialoguePresentation {
    static func frame(step: LocalBattleStep, completed: Bool, pendingFaints: Set<UUID>, reducedMotion: Bool) -> BattleAnimationFrame {
        if step.fadesBattleOut {
            let timeline = LocalBattleExitTimeline(reducedMotion: reducedMotion)
            return timeline.frame(step: step, at: completed ? timeline.duration : 0)
        }
        if let award = step.experienceAward {
            let timeline = BattleExperienceTimeline(initial: award.initialNormalizedExperience, final: award.finalNormalizedExperience)
            return LocalBattleExperiencePresentation.frame(step: step, tick: completed || reducedMotion ? timeline.duration : 0)
        }
        let value = completed ? step.hitSteps.last ?? step : step.hitSteps.first ?? step
        if let side = value.faintedSideIsPlayer {
            return LocalFaintFeedback.frame(player: value.player, opponent: value.opponent, message: step.message,
                isPlayer: side, tick: completed ? LocalFaintFeedback.duration(reducedMotion: reducedMotion) : 0,
                reducedMotion: reducedMotion)
        }
        var player = value.player, opponent = value.opponent
        if !completed {
            player.hp = value.initialPlayerHP ?? player.hp
            opponent.hp = value.initialOpponentHP ?? opponent.hp
        }
        var frame = LocalBattleIdlePresentation.frame(player: player, opponent: opponent)
        frame.message = step.message
        if !LocalBattleExperiencePresentation.isBenched(step) {
            frame.playerHUDPokemon = step.experienceRecipient
            frame.playerLevelOverride = step.experienceDisplayLevel
            if step.experienceDisplayLevel != nil { frame.playerExperienceFraction = 0 }
            if let recipient = step.experienceRecipient, recipient.hp > 0 { frame.playerHUDX = 0 }
        } else if player.hp > 0 { frame.playerHUDX = 0 }
        if pendingFaints.contains(player.id) { frame.playerOpacity = 1; frame.playerHUDX = 0 }
        if pendingFaints.contains(opponent.id) { frame.opponentOpacity = 1; frame.opponentHUDX = 0 }
        if value.opponentCaptured { frame.opponentOpacity = 0 }
        return frame
    }
}
