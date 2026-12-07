import Foundation
import PetDomain

/// End-of-turn residual page: the original common animation, the message and a NO_BLINK HP scroll in subscript order.
@MainActor
struct LocalResidualTimeline {
    let step: LocalBattleStep
    let feedback: LocalBattleResidualFeedback
    let reducedMotion: Bool
    let playback: HGSSOriginalMovePlayback?
    private let initialFrame: BattleAnimationFrame

    init?(step: LocalBattleStep, reducedMotion: Bool, pendingFaints: Set<UUID> = [], bundle: Bundle = .main) {
        guard let feedback = step.residual else { return nil }
        self.step = step
        self.feedback = feedback
        self.reducedMotion = reducedMotion
        initialFrame = LocalBattleDialoguePresentation.frame(step: step, completed: false,
            pendingFaints: pendingFaints, reducedMotion: reducedMotion)
        // sub0069 animates from the seeder to the seeded battler; the others play on their own battler (actor == target).
        let actorIsPlayer = feedback.drains ? !feedback.isPlayer : feedback.isPlayer
        func place(_ isPlayer: Bool) -> (pokemon: GamePokemon, foot: Double?, point: CGPoint?, shadow: Int?, dex: Int?) {
            let pokemon = isPlayer ? step.player : step.opponent
            return (pokemon, HGSSPokemonPictureMetadata.footDistance(pokemon: pokemon, back: isPlayer, bundle: bundle),
                    HGSSPokemonPictureMetadata.picturePoint(pokemon: pokemon, back: isPlayer, bundle: bundle),
                    HGSSPokemonPictureMetadata.shadowHeight(pokemon: pokemon, back: isPlayer, bundle: bundle),
                    KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber)
        }
        let actor = place(actorIsPlayer), target = place(feedback.isPlayer)
        playback = HGSSOriginalMovePlayback.cached(moveID: 0, battleAnimationID: feedback.battleAnimationID, actorIsPlayer: actorIsPlayer,
            actorFootDistanceDS: actor.foot, targetFootDistanceDS: target.foot, actorPicturePoint: actor.point, targetPicturePoint: target.point,
            actorShadowHeightDS: actor.shadow, targetShadowHeightDS: target.shadow, actorDex: actor.dex, targetDex: target.dex, bundle: bundle)
    }

    /// PrintMessage + WaitButtonABTime 30 on the 30Hz main queue, as in the weather and confusion pages.
    static let messageWait = LocalWeatherTimeline.leadIn
    static let hpDuration = LocalWeatherTimeline.hpDuration
    private var animationDuration: Int { playback?.duration ?? 0 }

    private var animationStart: Int { feedback.order == .messageFirst ? Self.messageWait : 0 }
    private var hpStart: Int {
        switch feedback.order {
        case .messageFirst, .drainBeforeMessage: animationDuration + animationStart
        case .animationFirst: animationDuration + Self.messageWait
        }
    }
    /// The message appears before the animation, after it, or (Leech Seed) after both HP bars have moved.
    private var messageStart: Int {
        switch feedback.order {
        case .messageFirst: 0
        case .animationFirst: animationDuration
        case .drainBeforeMessage: hpStart + Self.hpDuration
        }
    }

    var duration: Int {
        if reducedMotion { return 8 }
        return hpStart + Self.hpDuration + (feedback.order == .drainBeforeMessage ? Self.messageWait : 0)
    }

    func frame(at tick: Int) -> BattleAnimationFrame {
        var frame = initialFrame
        frame.weatherMotion = !reducedMotion
        let progress = reducedMotion ? Double(max(0, min(duration, tick))) / Double(duration)
            : min(1, max(0, Double(tick - hpStart) / Double(Self.hpDuration)))
        // BATTLE_STATUS_NO_BLINK: the bar scrolls without FlickerMon.
        frame.player.hp += Int(Double(step.player.hp - frame.player.hp) * progress)
        frame.opponent.hp += Int(Double(step.opponent.hp - frame.opponent.hp) * progress)
        frame.message = reducedMotion || tick >= messageStart ? step.message : ""
        let age = tick - animationStart
        guard !reducedMotion, let playback, age >= 0, age < playback.duration else { return frame }
        frame.originalBattleAnimationID = feedback.battleAnimationID
        frame.originalPlayerActs = feedback.drains ? !feedback.isPlayer : feedback.isPlayer
        frame.originalFrame = age
        frame.effectProgress = Double(age) / Double(playback.duration)
        frame.originalVisuals = playback.visualFrame(at: age, reducedMotion: false)
        return frame
    }
}
