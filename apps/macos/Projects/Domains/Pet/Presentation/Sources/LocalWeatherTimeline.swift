import Foundation
import PetDomain

/// WeatherContinue pages: the common weather animation, or a residual hit's UpdateHp flicker and HP scroll.
@MainActor
struct LocalWeatherTimeline {
    let step: LocalBattleStep
    let feedback: LocalBattleWeatherFeedback
    let reducedMotion: Bool
    let playback: HGSSOriginalMovePlayback?
    private let initialFrame: BattleAnimationFrame

    init?(step: LocalBattleStep, reducedMotion: Bool, pendingFaints: Set<UUID> = [], bundle: Bundle = .main) {
        guard let feedback = step.weather, feedback.phase != .ends else { return nil }
        self.step = step
        // A foe already withdrawn by its faint page stays off the field (weather after a trainer Pokémon's knockout).
        initialFrame = LocalBattleDialoguePresentation.frame(step: step, completed: false,
            pendingFaints: pendingFaints, reducedMotion: reducedMotion)
        self.feedback = feedback
        self.reducedMotion = reducedMotion
        guard feedback.phase == .continues || feedback.phase == .overworldStart, let animationID = feedback.battleAnimationID else { playback = nil; return }
        // PlayBattleAnimationFromVar BATTLER_CATEGORY_PLAYER: the player battler is both actor and target.
        let pokemon = step.player
        let foot = HGSSPokemonPictureMetadata.footDistance(pokemon: pokemon, back: true, bundle: bundle)
        let point = HGSSPokemonPictureMetadata.picturePoint(pokemon: pokemon, back: true, bundle: bundle)
        let shadow = HGSSPokemonPictureMetadata.shadowHeight(pokemon: pokemon, back: true, bundle: bundle)
        let dex = KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber
        playback = HGSSOriginalMovePlayback.cached(moveID: 0, battleAnimationID: animationID, actorIsPlayer: true,
            actorFootDistanceDS: foot, targetFootDistanceDS: foot, actorPicturePoint: point, targetPicturePoint: point,
            actorShadowHeightDS: shadow, targetShadowHeightDS: shadow, actorDex: dex, targetDex: dex, bundle: bundle)
    }

    /// ShowPreparedMessage and the damage message both end with WaitButtonABTime 30 (30Hz main queue).
    static let leadIn = 15
    static let hpDuration = 18

    var duration: Int {
        if reducedMotion { return 8 }
        if case .damage = feedback.phase { return Self.leadIn + LocalConfusionTimeline.blinkDuration + Self.hpDuration }
        if case .heal = feedback.phase { return Self.hpDuration + Self.leadIn }
        return Self.leadIn + (playback?.duration ?? 0)
    }

    func frame(at tick: Int) -> BattleAnimationFrame {
        var frame = initialFrame
        frame.message = step.message
        frame.weatherMotion = !reducedMotion
        if case .heal = feedback.phase {
            // sub0104 _076: NO_BLINK UpdateHp, then "restored HP using its {ability}" and the button wait.
            frame.player.hp = step.initialPlayerHP ?? step.player.hp
            frame.opponent.hp = step.initialOpponentHP ?? step.opponent.hp
            let progress = reducedMotion ? Double(max(0, min(duration, tick))) / Double(duration)
                : min(1, max(0, Double(tick) / Double(Self.hpDuration)))
            frame.player.hp += Int(Double(step.player.hp - frame.player.hp) * progress)
            frame.opponent.hp += Int(Double(step.opponent.hp - frame.opponent.hp) * progress)
            frame.message = reducedMotion || tick >= Self.hpDuration ? step.message : ""
            return frame
        }
        if case .damage(let isPlayer) = feedback.phase {
            frame.player.hp = step.initialPlayerHP ?? step.player.hp
            frame.opponent.hp = step.initialOpponentHP ?? step.opponent.hp
            let hpStart = Self.leadIn + LocalConfusionTimeline.blinkDuration
            let progress = reducedMotion ? Double(max(0, min(duration, tick))) / Double(duration)
                : min(1, max(0, Double(tick - hpStart) / Double(Self.hpDuration)))
            frame.player.hp += Int(Double(step.player.hp - frame.player.hp) * progress)
            frame.opponent.hp += Int(Double(step.opponent.hp - frame.opponent.hp) * progress)
            if !reducedMotion, let opacity = LocalConfusionTimeline.flickerOpacity(age: tick - Self.leadIn) {
                if isPlayer { frame.playerOpacity = opacity } else { frame.opponentOpacity = opacity }
            }
            return frame
        }
        let animationStart = feedback.phase == .overworldStart ? 0 : Self.leadIn
        let animationTick = tick - animationStart
        if feedback.phase == .overworldStart, !reducedMotion, tick < (playback?.duration ?? 0) { frame.message = "" }
        guard !reducedMotion, let playback, (0..<playback.duration).contains(animationTick),
              let animationID = feedback.battleAnimationID else { return frame }
        frame.originalBattleAnimationID = animationID
        frame.originalPlayerActs = true
        frame.originalFrame = animationTick
        frame.effectProgress = Double(animationTick) / Double(playback.duration)
        frame.originalVisuals = playback.visualFrame(at: animationTick, reducedMotion: false)
        return frame
    }
}
