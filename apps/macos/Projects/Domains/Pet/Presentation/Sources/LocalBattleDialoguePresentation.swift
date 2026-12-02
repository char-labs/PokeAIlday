import Foundation
import PetDomain

/// A queued KO remains visible until its own faint animation, then stays withdrawn.
enum LocalBattleDialoguePresentation {
    static func acceptsInput(for step: LocalBattleStep, displayedStepID: UUID?, completedStepID: UUID?) -> Bool {
        step.id == displayedStepID && step.id == completedStepID && step.learningMove == nil
    }

    /// Pokémon whose faint page the player has not reached yet. The page on screen counts as reached, so the desktop
    /// pet shows its fainted badge together with the battle's faint, not when the turn is first resolved.
    /// The EXP a Pokémon had before its first EXP page the player has not reached yet; nil once that page is on screen.
    static func heldExperience(of id: UUID, in steps: [LocalBattleStep]) -> Int? {
        steps.dropFirst().lazy.compactMap(\.experienceAward).first { $0.pokemonID == id }?.initialNormalizedExperience
    }

    /// Fainted as the player has seen it: the saved HP is 0 and the battle has shown its faint page.
    static func showsFainted(_ pet: GamePokemon, in steps: [LocalBattleStep]) -> Bool {
        pet.hp == 0 && !unseenFaints(in: steps).contains(pet.id)
    }

    /// The Pokémon the desktop pet shows. A defeat is saved healed with the lead restored before its pages play, so
    /// until the recovery page is on screen the pet stays the Pokémon on the battle page (fainted on its faint page).
    static func desktopPokemon(_ active: GamePokemon?, in steps: [LocalBattleStep]) -> GamePokemon? {
        guard let page = steps.first, page.defeatStage != .recovered,
              steps.contains(where: { $0.defeatStage == .recovered }) else { return active }
        return page.player
    }

    static func unseenFaints(in steps: [LocalBattleStep]) -> Set<UUID> {
        Set(steps.dropFirst().compactMap { page -> UUID? in
            guard let side = page.faintedSideIsPlayer else { return nil }
            return side ? page.player.id : page.opponent.id
        })
    }

    /// UpdateStatStage (subscript_0012) plays the stat-stage animation before PrintBufferedMessage, so a page that
    /// changes a stage keeps its line until that animation has played (Intimidate, Growl, Swords Dance alike).
    static func holdsStatStageMessage(_ step: LocalBattleStep) -> Bool {
        (step.statChange?.amount ?? 0) != 0
    }

    static func frame(step: LocalBattleStep, completed: Bool, pendingFaints: Set<UUID>, reducedMotion: Bool) -> BattleAnimationFrame {
        if step.fadesBattleOut {
            let timeline = LocalBattleExitTimeline(reducedMotion: reducedMotion)
            return timeline.frame(step: step, at: completed ? timeline.duration : 0)
        }
        if step.trainerAppearance != nil {
            return LocalTrainerVictoryPresentation.frame(step: step, tick: completed || reducedMotion ? LocalTrainerVictoryPresentation.slideFrames : 0)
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
            // Until its animation plays, a charge shows its user and a strike keeps it hidden.
            if step.move?.isSemiInvulnerableCharge == true, step.playsMoveAnimation {
                if step.playerActs { player.battleVanished = step.animationVariant == 1 ? true : nil }
                else { opponent.battleVanished = step.animationVariant == 1 ? true : nil }
            }
            // A battler the move takes off the field is still there until the animation plays.
            if let move = step.move, step.playsMoveAnimation, move.takesUserOffField || move.takesTargetOffField {
                if step.playerActs == move.takesUserOffField { player.battleVanished = nil } else { opponent.battleVanished = nil }
            }
        }
        var frame = LocalBattleIdlePresentation.frame(player: player, opponent: opponent, opponentCaptured: step.opponentCaptured)
        frame.message = step.message
        if !LocalBattleExperiencePresentation.isBenched(step) {
            frame.playerHUDPokemon = step.experienceRecipient
            frame.playerLevelOverride = step.experienceDisplayLevel
            if step.experienceDisplayLevel != nil { frame.playerExperienceFraction = 0 }
            if let recipient = step.experienceRecipient, recipient.hp > 0 { frame.playerHUDX = 0 }
        } else if player.hp > 0 { frame.playerHUDX = 0 }
        if pendingFaints.contains(player.id) { frame.playerOpacity = 1; frame.playerHUDX = 0 }
        if pendingFaints.contains(opponent.id) { frame.opponentOpacity = 1; frame.opponentHUDX = 0 }
        return frame
    }
}
