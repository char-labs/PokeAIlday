import PetDomain

/// Animate the field Pokémon's EXP bar. As in HGSS (`Task_GetExp` animates the gauge only for the active battler),
/// a benched participant gets the message alone and the HUD keeps showing the Pokémon on the field.
enum LocalBattleExperiencePresentation {
    static func isBenched(_ step: LocalBattleStep) -> Bool {
        step.experienceRecipient.map { $0.id != step.player.id } ?? false
    }

    static func frame(step: LocalBattleStep, tick: Int) -> BattleAnimationFrame {
        var frame = LocalBattleIdlePresentation.frame(player: step.player, opponent: step.opponent, opponentCaptured: step.opponentCaptured)
        frame.message = step.message
        frame.playerHUDPokemon = step.experienceRecipient ?? step.player
        guard let award = step.experienceAward, !isBenched(step) else {
            if isBenched(step) { frame.playerHUDPokemon = step.player }
            return frame
        }
        let timeline = BattleExperienceTimeline(initial: award.initialNormalizedExperience, final: award.finalNormalizedExperience)
        frame.playerExperienceFraction = timeline.fraction(at: tick)
        frame.playerLevelOverride = timeline.level(initialLevel: award.initialLevel, finalLevel: award.finalLevel, at: tick)
        if frame.playerHUDPokemon?.hp ?? 0 > 0 { frame.playerHUDX = 0 }
        return frame
    }
}
