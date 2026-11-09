import PetDomain

/// Animate the recipient's HUD while retaining the actual battlefield actors.
enum LocalBattleExperiencePresentation {
    static func frame(step: LocalBattleStep, tick: Int) -> BattleAnimationFrame {
        var frame = LocalBattleIdlePresentation.frame(player: step.player, opponent: step.opponent)
        frame.message = step.message
        frame.playerHUDPokemon = step.experienceRecipient ?? step.player
        guard let award = step.experienceAward else { return frame }
        let timeline = BattleExperienceTimeline(initial: award.initialNormalizedExperience, final: award.finalNormalizedExperience)
        frame.playerExperienceFraction = timeline.fraction(at: tick)
        frame.playerLevelOverride = timeline.level(initialLevel: award.initialLevel, finalLevel: award.finalLevel, at: tick)
        if frame.playerHUDPokemon?.hp ?? 0 > 0 { frame.playerHUDX = 0 }
        return frame
    }
}
