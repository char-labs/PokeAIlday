import Foundation
import PetDomain

/// Pure battle-start frames following HGSS `subscript_0000_StartEncounter`: the encounter (a wild Pokémon, or a Gym
/// Leader who sends out a Pokémon), "Go!", the player's throw and the send-out. Original frames run at 30 Hz, so one
/// original frame is two ticks here; DS pixels are two points. The caller owns the encounter-key gate.
/// See docs/specs/2026-11-23-hgss-battle-intro-trainer-send-out.md and 2026-11-23-hgss-gym-leader-battle-start.md.
struct BattleEntranceTimeline {
    let player: GamePokemon
    let opponent: GamePokemon
    let reducedMotion: Bool
    var mode: HGSSBattleMode = .wild
    var appearance: TrainerProfile.Appearance = .male
    /// A Gym Leader battle (after the cut-in): the leader's intro, party gauges and enemy send-out come first.
    var gym: Gym?

    var entryCatalog: HGSSPokemonEntry? = .shared
    /// BATTLE_ANIMATION_SHINY on each side, from `shinySparkle(_:isPlayer:)`; nil when that Pokémon is not shiny.
    var opponentSparkle: Sparkle?
    var playerSparkle: Sparkle?

    /// The sparkle's frames, resolved up front so the timeline stays a plain value.
    struct Sparkle {
        let frames: [HGSSMoveTaskVisuals.Frame]
        var duration: Int { frames.count }
    }

    /// The encounter and send-out tasks (`ov12_0225B494`, `ov12_0225B960`) wait for the cry and the entry animation,
    /// then play BATTLE_ANIMATION_SHINY on a shiny battler (attacker == defender) before clearing their command.
    @MainActor static func shinySparkle(_ pokemon: GamePokemon, isPlayer: Bool, bundle: Bundle = .main) -> Sparkle? {
        guard pokemon.isShiny else { return nil }
        let foot = HGSSPokemonPictureMetadata.footDistance(pokemon: pokemon, back: isPlayer, bundle: bundle)
        let point = HGSSPokemonPictureMetadata.picturePoint(pokemon: pokemon, back: isPlayer, bundle: bundle)
        let shadow = HGSSPokemonPictureMetadata.shadowHeight(pokemon: pokemon, back: isPlayer, bundle: bundle)
        let dex = KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber
        guard let playback = HGSSOriginalMovePlayback.cached(moveID: 0, battleAnimationID: shinyAnimationID, actorIsPlayer: isPlayer,
            actorFootDistanceDS: foot, targetFootDistanceDS: foot, actorPicturePoint: point, targetPicturePoint: point,
            actorShadowHeightDS: shadow, targetShadowHeightDS: shadow, actorDex: dex, targetDex: dex, bundle: bundle) else { return nil }
        return Sparkle(frames: (0..<playback.duration).map { playback.visualFrame(at: $0) })
    }
    static let shinyAnimationID = 11

    static func challengeMessage(gymId: String, name: String) -> String {
        // A nearby battle names the other trainer alone (msg_0197 970).
        if isLinkTrainer(gymId) { return L10n.t("{name|이/가} 승부를 걸어왔다!", names: ["name"], ["name": name]) }
        // A gauge trainer is named by class alone (the app gives them no personal name).
        if LocalTrainerClass.with(gymID: gymId) != nil { return L10n.t("{name|이/가} 승부를 걸어왔다!", ["name": name]) }
        // Green and Red are bosses, not Gym Leaders: both use the Pokémon Trainer class that HGSS gives Red.
        if SpecialTrainer(rawValue: gymId) != nil { return L10n.t("포켓몬 트레이너 {leaderName|이/가} 승부를 걸어왔다!", ["leaderName": name]) }
        // Johto bosses use their HGSS class: Elite Four, Champion, Rival (msg_0730).
        if let boss = JohtoBoss(rawValue: gymId) {
            return L10n.t("{trainerClass} {leaderName|이/가} 승부를 걸어왔다!", ["trainerClass": boss.className, "leaderName": name])
        }
        return L10n.t("체육관 관장 {leaderName|이/가} 승부를 걸어왔다!", ["leaderName": name])
    }

    /// The other trainer's picture in a nearby battle (`LinkBattlePresentation.trainerArt`).
    static func isLinkTrainer(_ gymId: String) -> Bool { gymId.hasPrefix("link-trainer") }

    struct Gym {
        let gymId: String
        let leaderName: String
        /// NANR sequence 1 of the leader's front picture (the intro played on arrival).
        var intro: HGSSGymLeaderArtwork.Sequence?
        var opponentBalls: [HGSSPartyGauge.Ball]
        var playerBalls: [HGSSPartyGauge.Ball]
    }

    /// HGSS `ov12_0225B494` (wild Pokémon) and `ov12_0225CE78` (trainer): after 28 frames the platform OBJs slide
    /// 8 px a frame, the opponent's from x −80 to 192 and the player's from 336 to 64; the Pokémon and the trainer's
    /// back picture follow their platform (user request 2026-12-03: restore the slide with the platforms).
    /// The original 28-frame wait before the slide is cut (user request 2026-12-05: the start felt slow).
    static let slideWait = 0, slideFrames = 34
    /// The wait and slide run 1.1× the original pace, 20/11 ticks a frame (user request 2026-12-03: entry felt slow).
    private static func slideFrame(at tick: Int) -> Int { tick * 11 / 20 }
    static let arrival = ((slideWait + slideFrames) * 20 + 10) / 11
    /// The platforms' x (DS px) on a tick before arrival.
    static func platformX(at tick: Int) -> (opponent: CGFloat, player: CGFloat) {
        let frame = CGFloat(min(slideFrames, max(0, slideFrame(at: tick) - slideWait)))
        return (-80 + 8 * frame, 336 - 8 * frame)
    }
    /// In wild battles the HUD starts as soon as the opponent has brightened in place.
    static let opponentHUDStart = 16
    private var hudStart: Int { mode == .wild ? Self.arrival + Self.opponentHUDStart : (122 - 28 - 34) * 2 }
    static let hudDuration = 18
    /// WaitButtonABTime 30.
    static let announcementHold = 60
    private(set) var holdTicks = Self.announcementHold
    /// "Go!" prints before ThrowPokeball starts.
    static let goLead = 16
    /// Product decision (2026-11-23): the ball leaves the hand when the arm swings forward (throw cell 3, tick 30)
    /// instead of with the wind-up, so the throw reads; (10, 100) is where that hand is by then.
    static let releaseFrame = 15
    // The HUD slides in when the released Pokémon has regained its normal colour.
    static let appearFrame = releaseFrame + 27
    private static let tintHoldFrames = 9, tintFadeFrames = 16
    static let playerHUDDelay = (appearFrame + tintHoldFrames + tintFadeFrames) * 2
    private var playerHUDStart: Int { mode == .wild || gym != nil ? Self.playerHUDDelay : 96 * 2 }
    static let reducedAnnouncement = 60, reducedSendOut = 16

    // Trainer branch (subscript_0000 _118). `ov12_0225CE28` slides the trainer in on the platforms like the wild
    // Pokémon, at the same 1.1× pace and without the half-dark fade (user request 2026-12-05).
    /// WaitTime 96 after SetTrainerEncounter leaves 34 frames after the slide; the app waits 8 (user request
    /// 2026-12-05: the wait before "challenged" felt slow).
    static let gymChallengeFrame = 8
    /// Enemy ball (type 1): shown the frame after the throw starts, opens on 13, whitens from 18, mon on 22.
    static let gymAppearFrame = 22
    /// HealthbarSlideInDelay for the enemy after "sent out", then the player's "Go!".
    static let gymHUDDelay = (gymAppearFrame + tintHoldFrames + tintFadeFrames) * 2
    static let leaderX: CGFloat = 192, leaderY: CGFloat = 50

    private var sendsOut: Bool { player.hp > 0 }
    /// Only the ordinary field has the platform OBJs and the platform-less background; Green, Red and nearby battles
    /// (building and snow backgrounds) keep the trainer standing from the start.
    private var trainerSlides: Bool {
        guard let gym, !reducedMotion, !Self.isLinkTrainer(gym.gymId) else { return false }
        return HGSSBattleIntroPlatforms.variant(HGSSBattleBackdrop.resource(trainerID: gym.gymId, palette: nil)) != nil
    }
    private var slideTicks: Int { trainerSlides ? Self.arrival : 0 }
    private var gymChallenge: Int { reducedMotion ? 0 : slideTicks + Self.gymChallengeFrame * 2 }
    /// The leader's intro starts once the platforms have arrived.
    private var introStart: Int { slideTicks }
    /// "{leader} sent out {mon}!" once the message, gauges and intro have finished, plus WaitButtonABTime 30.
    private var gymReady: Int {
        guard let gym else { return 0 }
        if reducedMotion { return 0 }
        let gauges = gymChallenge + HGSSPartyGauge.settled(isPlayer: false) * 2
        let intro = gym.intro.map(HGSSGymLeaderArtwork.duration) ?? 0
        return max(gauges, introStart + intro)
    }
    private var gymSendOut: Int { gymReady + holdTicks }
    private var gymAppear: Int { gymSendOut + (reducedMotion ? 0 : Self.gymAppearFrame * 2) }
    /// Original frames of the battle animation queue run at 30 Hz: two ticks each.
    private var opponentSparkleStart: Int { Self.arrival + (entryCatalog?.duration(pokemon: opponent, back: false) ?? 0) }
    private var opponentSparkleEnd: Int {
        gym == nil ? opponentSparkle.map { opponentSparkleStart + $0.duration * 2 } ?? 0 : 0
    }
    /// The script's Wait after HealthbarSlideInDelay also waits for the encounter task, so the sparkle delays the message.
    private var announcementStart: Int { reducedMotion ? 0 : max(hudStart + Self.hudDuration, opponentSparkleEnd) }
    private var goStart: Int {
        if gym != nil { return gymSendOut + (reducedMotion ? Self.reducedAnnouncement : Self.gymHUDDelay + Self.hudDuration) }
        return announcementStart + holdTicks
    }

    func canConfirmAnnouncement(at tick: Int) -> Bool {
        guard sendsOut, gym != nil || mode == .wild, holdTicks == Self.announcementHold else { return false }
        return gym != nil ? (gymChallenge..<gymSendOut).contains(tick) : (announcementStart..<goStart).contains(tick)
    }

    mutating func confirmAnnouncement(at tick: Int) {
        guard canConfirmAnnouncement(at: tick) else { return }
        // Keep the animation clock continuous. Only shorten the hold after the required motions.
        holdTicks = max(0, tick - (gym != nil ? gymReady : announcementStart))
    }
    private var throwStart: Int { goStart + (reducedMotion ? 0 : Self.goLead) }
    private var appearTick: Int { throwStart + Self.appearFrame * 2 }
    private var fadeStart: Int { appearTick + 9 * 2 }
    private var playerSparkleStart: Int { fadeStart + (entryCatalog?.duration(pokemon: player, back: true) ?? 0) }

    var totalFrames: Int {
        guard sendsOut else { return reducedMotion && gym == nil ? Self.reducedAnnouncement : goStart }
        if reducedMotion { return goStart + Self.reducedSendOut }
        let hud = throwStart + playerHUDStart + Self.hudDuration
        let playerEntry = playerSparkleStart + (playerSparkle?.duration ?? 0) * 2
        let opponentStart = gym == nil ? Self.arrival : gymAppear + 9 * 2
        let opponentEntry = opponentStart + (entryCatalog?.duration(pokemon: opponent, back: false) ?? 0)
        return max(hud, playerEntry, opponentEntry)
    }

    func frame(at requested: Int) -> BattleAnimationFrame {
        let tick = min(totalFrames, max(0, requested))
        var result = LocalBattleIdlePresentation.frame(player: player, opponent: opponent)
        result.spriteTick = reducedMotion ? 0 : tick
        result.playerOpacity = 0
        result.playerHUDX = 256
        if let gym { gymFrame(&result, gym: gym, tick: tick) }
        else { result.message = tick < announcementStart ? " " : mode.introduction(of: opponent) }
        if sendsOut, tick >= goStart {
            result.message = L10n.t("가랏! {pokemon}!", ["pokemon": PokemonDisplayName.name(of: player)])
        }
        if reducedMotion {
            if gym == nil { result.opponentHUDX = opponent.hp == 0 ? -256 : 0 }
            if sendsOut, tick >= goStart { result.playerOpacity = 1; result.playerHUDX = 0 }
            else if sendsOut { result.playerTrainer = HGSSTrainerBackPose(appearance: appearance) }
            return result
        }
        if gym == nil { encounter(&result, tick: tick) }
        else if sendsOut, tick >= slideTicks { result.playerTrainer = HGSSTrainerBackPose(appearance: appearance) }
        if sendsOut { sendOut(&result, tick: tick - throwStart) }
        if gym == nil, let opponentSparkle { sparkle(&result, opponentSparkle, isPlayer: false, age: tick - opponentSparkleStart) }
        if sendsOut, let playerSparkle { sparkle(&result, playerSparkle, isPlayer: true, age: tick - playerSparkleStart) }
        return result
    }

    private func gymFrame(_ result: inout BattleAnimationFrame, gym: Gym, tick: Int) {
        result.opponentOpacity = 0
        result.opponentHUDX = -256
        result.message = tick < gymChallenge ? " "
            : BattleEntranceTimeline.challengeMessage(gymId: gym.gymId, name: gym.leaderName)
        if tick >= gymSendOut {
            let args: KeyValuePairs<String, String> = ["leaderName": gym.leaderName, "pokemon": PokemonDisplayName.name(of: opponent)]
            result.message = Self.isLinkTrainer(gym.gymId)
                ? L10n.t("{name|이/가} {pokemon|을/를} 내보냈다!", names: ["name"], ["name": gym.leaderName, "pokemon": PokemonDisplayName.name(of: opponent)])
                : LocalTrainerClass.with(gymID: gym.gymId) != nil
                ? L10n.t("{name|이/가} {pokemon|을/를} 내보냈다!", ["name": gym.leaderName, "pokemon": PokemonDisplayName.name(of: opponent)])
                : SpecialTrainer(rawValue: gym.gymId) != nil
                ? L10n.t("포켓몬 트레이너 {leaderName|은/는}\n{pokemon|을/를} 내보냈다!", args)
                : JohtoBoss(rawValue: gym.gymId).map { boss in
                    L10n.t("{trainerClass} {leaderName|은/는}\n{pokemon|을/를} 내보냈다!",
                           ["trainerClass": boss.className, "leaderName": gym.leaderName, "pokemon": PokemonDisplayName.name(of: opponent)]) }
                ?? L10n.t("체육관 관장 {leaderName|은/는}\n{pokemon|을/를} 내보냈다!", args)
        }
        // Party gauges: both appear with the challenge; theirs leaves at "sent out", ours at "Go!".
        if tick >= gymChallenge {
            let shown = reducedMotion ? 1000 : (tick - gymChallenge) / 2
            if tick < gymSendOut { result.partyGauges.append(HGSSPartyGauge.show(gym.opponentBalls, isPlayer: false, frame: shown)) }
            else if !reducedMotion, let side = HGSSPartyGauge.hide(gym.opponentBalls, isPlayer: false, frame: (tick - gymSendOut) / 2) {
                result.partyGauges.append(side)
            }
            if sendsOut {
                if tick < goStart { result.partyGauges.append(HGSSPartyGauge.show(gym.playerBalls, isPlayer: true, frame: shown)) }
                else if !reducedMotion, let side = HGSSPartyGauge.hide(gym.playerBalls, isPlayer: true, frame: (tick - goStart) / 2) {
                    result.partyGauges.append(side)
                }
            }
        }
        if reducedMotion {
            if tick < gymSendOut { result.opponentTrainer = (gym.gymId, gym.intro?.frames.last?.cell ?? 0, Self.leaderX, Self.leaderY) }
            else { result.opponentOpacity = 1; result.opponentHUDX = 0 }
            return
        }
        if tick < slideTicks {
            let platforms = Self.platformX(at: tick)
            result.introPlatforms = platforms
            result.opponentTrainer = (gym.gymId, 0, platforms.opponent, Self.leaderY)
            if sendsOut { result.playerTrainer = HGSSTrainerBackPose(appearance: appearance, x: platforms.player) }
            return
        }
        // The leader plays its intro on arrival, then leaves right at 5 px per frame (gone at x ≥ 296).
        let step = gym.intro.flatMap { HGSSGymLeaderArtwork.step($0, at: tick - introStart) }
        let leaving = tick >= gymSendOut ? CGFloat(5 * ((tick - gymSendOut) / 2)) : 0
        if Self.leaderX + leaving < 296 {
            result.opponentTrainer = (gym.gymId, step?.cell ?? 0, Self.leaderX + leaving + (step?.x ?? 0), Self.leaderY + (step?.y ?? 0))
        }
        guard tick >= gymSendOut else { return }
        // Ball type 1 sits at (192, 86), opens, whitens and releases the Pokémon in the ball colour.
        let frame = (tick - gymSendOut) / 2
        var visual = HGSSSwitchTimeline.Visual(isPlayer: false, kind: .sendOut, ball: .pokeBall, point: .zero)
        visual.tintRGB555 = Self.fadeColor(.pokeBall)
        if frame < Self.gymAppearFrame {
            if frame >= 1 {
                visual.point = CGPoint(x: Self.leaderX * 2, y: 86 * 2)
                visual.cell = frame < 13 ? 0 : frame < 15 ? 8 : 9
                visual.ballWhite = Double(min(14, max(0, 2 * (frame - 17)))) / 16
                visual.ballOpacity = 1
            }
            visual.scale = 0
        } else {
            let grown = frame - Self.gymAppearFrame
            visual.scale = min(1, Double(grown) / 8)
            visual.tint = min(1, max(0, 1 - Double(grown - Self.tintHoldFrames) / Double(Self.tintFadeFrames)))
            visual.flash = grown < 16 ? sin(Double(grown) / 16 * .pi) * 0.8 : 0
            result.opponentOpacity = grown == 0 ? 0 : 1
            if grown >= 9 { result.opponentEntryTick = tick - (gymAppear + 9 * 2) }
        }
        // The player's send-out takes over the transition from "Go!".
        if tick < goStart { result.pokemonTransition = visual }
        let hud = min(1, max(0, Double(tick - gymSendOut - Self.gymHUDDelay) / Double(Self.hudDuration)))
        result.opponentHUDX = -quantize(256 * (1 - hud))
    }

    private func encounter(_ result: inout BattleAnimationFrame, tick: Int) {
        if tick < Self.arrival {
            // StartFade(8, 8) holds the opponent half dark while it slides in.
            let platforms = Self.platformX(at: tick)
            result.introPlatforms = platforms
            result.opponentX = (platforms.opponent - 192) * 2
            result.opponentDarkness = 8.0 / 16
            result.opponentHUDX = -256
            if sendsOut { result.playerTrainer = HGSSTrainerBackPose(appearance: appearance, x: platforms.player) }
            return
        }
        // StartFade(8, 0): from half dark to normal, one level per frame, with the cry and entry animation.
        result.opponentEntryTick = tick - Self.arrival
        result.opponentDarkness = Double(max(0, 8 - (tick - Self.arrival) / 2)) / 16
        let hud = min(1, max(0, Double(tick - hudStart) / Double(Self.hudDuration)))
        result.opponentHUDX = opponent.hp == 0 ? -256 : -quantize(256 * (1 - hud))
        if sendsOut { result.playerTrainer = HGSSTrainerBackPose(appearance: appearance) }
    }

    private func sparkle(_ result: inout BattleAnimationFrame, _ playback: Sparkle, isPlayer: Bool, age: Int) {
        guard age >= 0, age < playback.duration * 2 else { return }
        result.originalBattleAnimationID = Self.shinyAnimationID
        result.originalPlayerActs = isPlayer
        result.originalFrame = age / 2
        result.effectProgress = Double(age / 2) / Double(playback.duration)
        result.originalVisuals = playback.frames[age / 2]
    }

    private func sendOut(_ result: inout BattleAnimationFrame, tick: Int) {
        guard tick >= 0 else { return }
        // Task_ThrowTrainerBall: -5 px per frame, deleted once x <= -40.
        let trainerX = HGSSTrainerBackPose.restX - CGFloat(5 * (tick / 2))
        result.playerTrainer = trainerX > -40
            ? HGSSTrainerBackPose(appearance: appearance, cell: HGSSTrainerBackPose.throwCell(at: tick), x: trainerX) : nil
        let ball = player.captureBall.flatMap { $0.category == .balls ? $0 : nil } ?? .pokeBall
        var visual = HGSSSwitchTimeline.Visual(isPlayer: true, kind: .sendOut, ball: ball, point: .zero)
        visual.tintRGB555 = Self.fadeColor(ball)
        let frame = tick / 2
        if frame < Self.appearFrame {
            let flight = frame - Self.releaseFrame
            if flight >= 0 {
                visual.point = Self.ballPoint(frame: flight)
                visual.rotation = Double(min(flight, 20) + max(0, flight - 20) * 2) * 45
                visual.ballWhite = Double(min(14, max(0, flight - 19) * 2)) / 16
                visual.ballOpacity = 1
            }
            visual.scale = 0
        } else {
            let grown = frame - Self.appearFrame
            visual.scale = min(1, Double(grown) / 8)
            visual.tint = min(1, max(0, 1 - Double(grown - Self.tintHoldFrames) / Double(Self.tintFadeFrames)))
            visual.flash = grown < 16 ? sin(Double(grown) / 16 * .pi) * 0.8 : 0
            result.playerOpacity = grown == 0 ? 0 : 1
        }
        result.pokemonTransition = visual
        if tick + throwStart >= fadeStart { result.playerEntryTick = tick + throwStart - fadeStart }
        let hud = min(1, max(0, Double(tick - playerHUDStart) / Double(Self.hudDuration)))
        result.playerHUDX = quantize(256 * (1 - hud))
    }

    /// Type 6 arc (ov12_02237B14 / ov12_022378A0): (10, 100) to the player's position + 32, 48 px high,
    /// 20 updates, held on updates 11…14, in stage points.
    static func ballPoint(frame: Int) -> CGPoint {
        let held = min(4, max(0, frame - 10))
        let step = Double(min(20, max(0, frame - held)))
        let progress = step / 20
        let x = 10 + (64 - 10) * progress, y = 100 + (144 - 100) * progress - 48 * sin(progress * .pi)
        return CGPoint(x: x.rounded() * 2, y: y.rounded() * 2)
    }

    /// `sFadeColors` indexed by the captured ball.
    static func fadeColor(_ ball: InventoryItem) -> Int {
        func rgb(_ r: Int, _ g: Int, _ b: Int) -> Int { r | g << 5 | b << 10 }
        switch ball {
        case .greatBall: return rgb(16, 23, 30)
        case .ultraBall: return rgb(31, 31, 15)
        case .masterBall: return rgb(25, 19, 31)
        default: return rgb(31, 22, 30)
        }
    }

    private func quantize(_ value: Double) -> CGFloat { CGFloat(floor(value / 2) * 2) }
}
