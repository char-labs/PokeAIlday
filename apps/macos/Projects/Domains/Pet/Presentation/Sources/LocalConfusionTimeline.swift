import Foundation
import PetDomain

/// Runs the unmodified common animation on the confused battler (actor == target).
@MainActor
struct LocalConfusionTimeline {
    let step: LocalBattleStep
    let feedback: LocalBattleConfusion
    let reducedMotion: Bool
    let playback: HGSSOriginalMovePlayback?
    private let initialFrame: BattleAnimationFrame

    init?(step: LocalBattleStep, reducedMotion: Bool, pendingFaints: Set<UUID> = [], bundle: Bundle = .main) {
        guard let feedback = step.confusion else { return nil }
        self.step = step
        // A foe already withdrawn by its faint page stays off the field (a last Thrash's fatigue after a knockout).
        initialFrame = LocalBattleDialoguePresentation.frame(step: step, completed: false,
            pendingFaints: pendingFaints, reducedMotion: reducedMotion)
        self.feedback = feedback
        self.reducedMotion = reducedMotion
        let pokemon = feedback.isPlayer ? step.player : step.opponent
        let foot = HGSSPokemonPictureMetadata.footDistance(pokemon: pokemon, back: feedback.isPlayer, bundle: bundle)
        let point = HGSSPokemonPictureMetadata.picturePoint(pokemon: pokemon, back: feedback.isPlayer, bundle: bundle)
        let shadow = HGSSPokemonPictureMetadata.shadowHeight(pokemon: pokemon, back: feedback.isPlayer, bundle: bundle)
        let dex = KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber
        playback = feedback.phase == .selfHit ? nil : HGSSOriginalMovePlayback.cached(moveID: 0, battleAnimationID: 6, actorIsPlayer: feedback.isPlayer,
            actorFootDistanceDS: foot, targetFootDistanceDS: foot, actorPicturePoint: point, targetPicturePoint: point,
            actorShadowHeightDS: shadow, targetShadowHeightDS: shadow, actorDex: dex, targetDex: dex, bundle: bundle)
    }

    // WaitButtonABTime30 uses VBlanks; the animation main queue runs at30Hz.
    var leadIn: Int { reducedMotion || feedback.phase == .inflicted ? 0 : 15 }
    static let blinkDuration = 17
    /// ov12_0225FF80 (UpdateHp FlickerMon): six toggles with a two-tick delay; restore on callback16.
    static func flickerOpacity(age: Int) -> Double? {
        (0..<blinkDuration - 1).contains(age) ? ((age / 3) % 2 == 0 ? 0 : 1) : nil
    }
    var duration: Int {
        if reducedMotion { return 8 }
        return leadIn + (feedback.phase == .selfHit ? Self.blinkDuration + 18 : playback?.duration ?? 0)
    }

    func frame(at tick: Int) -> BattleAnimationFrame {
        var frame = initialFrame
        frame.player.hp = step.initialPlayerHP ?? step.player.hp
        frame.opponent.hp = step.initialOpponentHP ?? step.opponent.hp
        // sub0037 animates before the infliction message; sub0038/39 after the active message.
        frame.message = feedback.phase == .inflicted && tick < duration ? "" : step.message
        frame.weatherMotion = !reducedMotion
        if feedback.phase == .selfHit {
            let hpStart = leadIn + Self.blinkDuration
            let progress = reducedMotion ? Double(max(0, min(duration, tick))) / Double(duration)
                : min(1, max(0, Double(tick - hpStart) / 18))
            frame.player.hp += Int(Double(step.player.hp - frame.player.hp) * progress)
            frame.opponent.hp += Int(Double(step.opponent.hp - frame.opponent.hp) * progress)
            if !reducedMotion, let opacity = Self.flickerOpacity(age: tick - leadIn) {
                if feedback.isPlayer { frame.playerOpacity = opacity } else { frame.opponentOpacity = opacity }
            }
        } else if tick >= leadIn, tick < duration, let playback {
            frame.originalBattleAnimationID = 6
            frame.originalPlayerActs = feedback.isPlayer
            frame.originalFrame = reducedMotion ? playback.duration / 2 : max(0, tick - leadIn)
            frame.effectProgress = Double(frame.originalFrame ?? 0) / Double(playback.duration)
            frame.originalVisuals = playback.visualFrame(at: frame.originalFrame ?? 0, reducedMotion: reducedMotion)
        }
        return frame
    }
}
