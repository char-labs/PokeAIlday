import PetDomain

/// DF0/DF1 use palette coefficients0...16; field blackout uses eight-frame fades.
struct HGSSDefeatTimeline {
    let stage: LocalDefeatStage
    var reducedMotion = false
    var duration: Int {
        if reducedMotion { return 1 }
        switch stage {
        case .sceneFade, .exitFade: return 16
        case .rescue, .rescueExit, .recovered: return 8
        case .blackout: return 0
        }
    }
    /// The page's frame; a trainer who won stays where their Pokémon stood (BattleLose has no TrainerSlideOut).
    func frame(step: LocalBattleStep, at requested: Int) -> BattleAnimationFrame {
        var frame = frame(player: step.player, opponent: step.opponent, message: step.message, at: requested)
        guard step.trainerAppearance == .wonStanding, step.defeatStage?.isRecoveryScreen == false else { return frame }
        let trainer = LocalTrainerVictoryPresentation.frame(step: step, tick: LocalTrainerVictoryPresentation.slideFrames)
        frame.opponentOpacity = trainer.opponentOpacity
        frame.opponentHUDX = trainer.opponentHUDX
        frame.playerHUDX = trainer.playerHUDX
        frame.opponentTrainer = trainer.opponentTrainer
        return frame
    }
    func frame(player: GamePokemon, opponent: GamePokemon, message: String, at requested: Int) -> BattleAnimationFrame {
        let tick = min(duration, max(0, requested))
        let progress = duration == 0 ? 1 : Double(tick) / Double(duration)
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.message = message
        frame.playerOpacity = 0
        if opponent.hp == 0 { frame.opponentOpacity = 0 }
        switch stage {
        case .sceneFade: frame.defeatSceneWhite = progress
        case .blackout: frame.defeatSceneWhite = 1
        case .exitFade: frame.defeatSceneWhite = 1; frame.defeatDialogueWhite = progress
        case .rescue, .recovered: frame.defeatBlack = 1 - progress
        case .rescueExit: frame.defeatBlack = progress
        }
        return frame
    }
}
