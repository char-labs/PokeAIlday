import AppKit
import PetDomain
import SwiftUI

extension PetView {
    /// Identifies a visible battle phase that advances without input; nil while waiting for the user.
    var battleStallKey: String? {
        guard showsStatus, usesBattleCanvas,
              localPlayback.isBusy || frames.live.remote || frames.live.entrance else { return nil }
        return battleSteps.first?.id.uuidString ?? "entrance"
    }

    var battleStallPhase: AnalyticsBattlePhase {
        if frames.live.entrance { return .entrance }
        if frames.live.remote { return .remote }
        return battleSteps.first.map(AnalyticsBattlePhase.init(step:)) ?? .entrance
    }

    var battlePlaybackKey: String {
        "\(updateState.visible)-\(updateState.blocksGameplay)-\(store.online?.battlePresentation?.id.uuidString ?? "none")-\(showsStatus)-\(destination.rawValue)-\(showsMainMenu)-\(selectedRecoveryItem != nil)-\(battleSurfaceAvailable)-\(reduceMotion)"
    }

    private var blocksBattleEntrance: Bool {
        if showsConnectionPanel || updateState.visible || updateState.blocksGameplay || routeMessage != nil || !learnedMoveNotice.isEmpty { return true }
        // The evolution scene comes right after the level-up dialogue, before the next opponent enters.
        if evolutionPlayback != nil || waitingEvolutionID != nil { return true }
        // A nearby battle that ended without a result stops its opening too.
        if case .ended = linkBattle?.session?.phase { return true }
        return learningPanelPokemon != nil
    }

    var battleEntranceKey: String {
        let opponent = battleGame.pendingEncounter?.pokemon.id ?? battleGame.battle?.wild.id
        let readyAfterOpening = store.gymEntranceOpponentID != nil && battleSteps.isEmpty
        return "\(blocksBattleEntrance)-\(readyAfterOpening)-" +
            "\(store.gameCommandInFlight)-\(store.gymEntranceOpponentID?.uuidString ?? "none")-\(opponent?.uuidString ?? "none")-\(showsStatus)-\(usesBattleCanvas)-\(battleSurfaceAvailable)-\(store.online?.battlePresentation?.id.uuidString ?? "none")-\(reduceMotion)"
    }

    @MainActor
    func playBattleEntrance(beforeLocalDialogue: Bool = false) async {
        guard showsStatus, usesBattleCanvas, battleSurfaceAvailable, !blocksBattleEntrance, !store.gameCommandInFlight,
              (battleSteps.isEmpty || beforeLocalDialogue), store.online?.battlePresentation == nil,
              let player = battleGame.active, player.hp > 0,
              battleGame.battle?.awaitsPlayerSwitch != true,
              let opponent = battleGame.pendingEncounter?.pokemon ?? battleGame.battle?.wild else { return }
        guard enteredOpponents.insert(enteredOpponentKey(opponent)).inserted else { return }
        let appearance = store.game.trainer?.appearance ?? .male
        var timeline = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: reduceMotion,
            mode: isGymBattle ? .trainer : .wild, appearance: appearance)
        if !reduceMotion {
            timeline.opponentSparkle = BattleEntranceTimeline.shinySparkle(opponent, isPlayer: false, bundle: environmentAssetBundle)
            timeline.playerSparkle = BattleEntranceTimeline.shinySparkle(player, isPlayer: true, bundle: environmentAssetBundle)
        }
        let playbackID = UUID()
        entrancePlaybackID = playbackID
        entranceConfirmation = .inactive
        defer {
            if entrancePlaybackID == playbackID {
                entranceFrame = nil; gymLeaderFrame = nil; gymCutIn = nil
                entrancePlaybackID = nil
                entranceConfirmation = .inactive
                // Closing the panel cancels an unfinished trainer entrance; it plays again from the start when the panel
                // reopens. A wild Pokémon still waits without a second entrance.
                if Task.isCancelled, store.gymEntranceOpponentID == opponent.id { enteredOpponents.remove(enteredOpponentKey(opponent)) }
                else { store.acknowledgeGymEntrance(opponent.id) }
            }
        }
        if let peer = linkBattle?.session?.peer, let battle = battleGame.battle {
            // A nearby battle: the other trainer's picture (no intro sequence), their party gauge and send-out,
            // without a Gym cut-in.
            let gym = BattleEntranceTimeline.Gym(gymId: LinkBattlePresentation.trainerArt(peer), leaderName: peer.name, intro: nil,
                opponentBalls: HGSSPartyGauge.balls(for: [battle.wild] + (battle.gym?.remainingOpponents ?? [])),
                playerBalls: HGSSPartyGauge.balls(for: battleGame.pokemon))
            var link = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: reduceMotion,
                mode: .trainer, appearance: appearance, gym: gym)
            link.playerSparkle = timeline.playerSparkle
            try? await playEntranceFrames(link)
            return
        }
        if store.gymEntranceOpponentID == opponent.id, let challenge = store.game.battle?.gym, let trainer = LocalTrainerClass.with(gymID: challenge.gymId) {
            // A gauge trainer: HGSS's ordinary trainer start, with no Gym cut-in (spec 2026-12-04-local-trainer-battles).
            let intro = HGSSGymLeaderArtwork.load(bundle: environmentAssetBundle)?.leaders[challenge.gymId]?.front.sequences
            let gym = BattleEntranceTimeline.Gym(gymId: challenge.gymId, leaderName: trainer.name,
                intro: intro.flatMap { $0.count > 1 ? $0[1] : $0.first },
                opponentBalls: HGSSPartyGauge.balls(for: [], count: challenge.opponentCount),
                playerBalls: HGSSPartyGauge.balls(for: store.game.pokemon))
            var sendOut = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: reduceMotion,
                mode: .trainer, appearance: appearance, gym: gym)
            sendOut.playerSparkle = timeline.playerSparkle
            try? await playEntranceFrames(sendOut)
            return
        }
        if store.gymEntranceOpponentID == opponent.id, let challenge = store.game.battle?.gym, let name = challenge.badge?.leaderName ?? challenge.johtoBadge?.leaderName ?? SpecialTrainer(rawValue: challenge.gymId)?.name
            ?? JohtoBoss(rawValue: challenge.gymId)?.name {
            // HGSS: the leader's cut-in, then the trainer battle start (docs/specs/2026-11-23-hgss-gym-leader-battle-start.md).
            let cutIn = HGSSGymCutInTimeline(reducedMotion: reduceMotion, red: challenge.gymId == SpecialTrainer.red.rawValue)
            let intro = HGSSGymLeaderArtwork.load(bundle: environmentAssetBundle)?.leaders[challenge.gymId]?.front.sequences
            let gym = BattleEntranceTimeline.Gym(gymId: challenge.gymId, leaderName: name,
                intro: intro.flatMap { $0.count > 1 ? $0[1] : $0.first },
                opponentBalls: HGSSPartyGauge.balls(for: [], count: challenge.opponentCount),
                playerBalls: HGSSPartyGauge.balls(for: store.game.pokemon))
            var sendOut = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: reduceMotion,
                mode: .trainer, appearance: appearance, gym: gym)
            sendOut.playerSparkle = timeline.playerSparkle
            // Silver, the Elite Four and Lance have no HGSS cut-in picture and start like any trainer.
            if HGSSGymLeaderArtwork.load(bundle: environmentAssetBundle)?.hasCutIn(challenge.gymId) == true {
                do {
                    let clock = ContinuousClock(), start = clock.now
                    for tick in 0...cutIn.totalFrames {
                        try Task.checkCancellation()
                        if FramePacing.passed(tick, last: cutIn.totalFrames, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                        entranceFrame = sendOut.frame(at: 0)
                        gymCutIn = (cutIn.frame(at: tick), challenge.gymId, name)
                        try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667)))
                    }
                } catch { return }
            }
            gymCutIn = nil
            try? await playEntranceFrames(sendOut)
            return
        }
        try? await playEntranceFrames(timeline)
    }

    func confirmEntranceAnnouncement() {
        if entranceConfirmation == .available { entranceConfirmation = .requested }
    }

    @MainActor
    private func playEntranceFrames(_ entrance: BattleEntranceTimeline) async throws {
        var timeline = entrance
        let clock = ContinuousClock(), start = clock.now
        var tick = 0
        var last = timeline.totalFrames
        while tick <= last {
            try Task.checkCancellation()
            if entranceConfirmation == .requested {
                timeline.confirmAnnouncement(at: tick)
                entranceConfirmation = .inactive
                last = timeline.totalFrames
            }
            if !FramePacing.passed(tick, last: last, clock: clock, start: start, nanoseconds: 16_666_667) {
                var value = timeline.frame(at: tick)
                value.weather = battleGame.battle?.weather
                value.weatherMotion = !reduceMotion
                entranceFrame = value
                entranceConfirmation = timeline.canConfirmAnnouncement(at: tick) ? .available : .inactive
                try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667)))
            }
            tick += 1
        }
    }

    @MainActor
    func playBattlePresentation() async {
        entranceFrame = nil
        gymLeaderFrame = nil
        guard let presentation = store.online?.battlePresentation else { return }
        guard showsStatus, !updateState.visible, !updateState.blocksGameplay, destination == .battle, !showsMainMenu, selectedRecoveryItem == nil,
              battleSurfaceAvailable, battlePlaybackGate.claim(presentation.id) else {
            store.online?.acknowledgeBattlePresentation(presentation.id)
            return
        }
        battlePlayingID = presentation.id
        battleMenu = "main"
        defer {
            if battlePlayingID == presentation.id { battleFrame = nil; gymLeaderFrame = nil; battlePlayingID = nil }
            store.online?.acknowledgeBattlePresentation(presentation.id)
        }
        let timeline = BattleTimeline(presentation, catalog: BattleAnimationCatalog.load(), reducedMotion: reduceMotion)
        do {
            let clock = ContinuousClock(), start = clock.now
            for frame in 0...timeline.totalFrames {
                try Task.checkCancellation()
                if FramePacing.passed(frame, last: timeline.totalFrames, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                battleFrame = timeline.frame(at: frame)
                try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(frame + 1) * 16_666_667)))
            }
            if let gymId = presentation.gymId, let badge = GymBadge(rawValue: gymId), store.game.battle == nil {
                let won = store.game.gymProgress?.clearedBadges.contains(gymId) == true
                let result = GymLeaderTimeline(gymId: gymId, leaderName: badge.leaderName,
                    reducedMotion: reduceMotion, result: won)
                let clock = ContinuousClock(), start = clock.now
                for tick in 0..<result.totalFrames {
                    try Task.checkCancellation()
                    if FramePacing.passed(tick, last: result.totalFrames - 1, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                    gymLeaderFrame = result.frame(at: tick)
                    try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667)))
                }
            }
        } catch { /* Cancellation reconciles to the already committed server state. */ }
    }

    func permanentLearningPokemon(_ pokemon: GamePokemon) -> GamePokemon {
        var result = pokemon
        result.restoreTemporaryBattleForm()
        return result
    }

    func canonicalBattleFrame(player: GamePokemon, opponent: GamePokemon) -> BattleAnimationFrame {
        var frame = LocalBattleIdlePresentation.frame(player: player, opponent: opponent, battle: battleGame.battle)
        frame.weather = battleGame.battle?.weather
        frame.weatherMotion = !reduceMotion
        return frame
    }

    @MainActor func playLocalDamage() async {
        localPlayback.clear()
        guard let step = battleSteps.first, !evolutionHoldsBattleDialogue else { return }
        // Start receipts may already contain entry abilities. Finish the initial send-out
        // before showing them; commands and dialogue advance stay blocked throughout.
        if step.startsBattle {
            localPlayback.isBusy = true
            await playBattleEntrance(beforeLocalDialogue: true)
            guard !Task.isCancelled else { localPlayback.isBusy = false; return }
            localPlayback.isBusy = false
        }
        if linkBattle == nil, let mismatch = frames.shownHP.takeMismatch(at: step) {
            store.recordBattleHPDisplayMismatch(shownHP: mismatch.shownHP, startHP: mismatch.startHP,
                                                maxHP: mismatch.maxHP, shownFrom: mismatch.source.rawValue)
        }
        localPlayback.begin(step.id)
        defer {
            if !Task.isCancelled, battleSteps.first?.id == step.id {
                localPlayback.complete(step.id)
                if step.capture == nil, step.pokemonTransition == nil, step.defeatStage == nil, !step.fadesBattleOut {
                    localPlayback.frame = LocalBattleDialoguePresentation.frame(step: step, completed: true,
                        pendingFaints: pendingLocalFaintIDs, reducedMotion: reduceMotion)
                }
            }
        }
        if !step.hitSteps.isEmpty {
            localPlayback.isBusy = true
            defer { localPlayback.frame = nil; localPlayback.isBusy = false }
            for hit in step.hitSteps {
                guard !Task.isCancelled else { return }
                await playLocalDamageStep(hit, keepBusyBetweenHits: true)
            }
            return
        }
        await playLocalDamageStep(step)
    }

    /// Play page timelines at their source cadence (30 Hz by default).
    @MainActor private func playLocalTicks(_ duration: Int, keepBusyBetweenHits: Bool, nanosecondsPerTick: Int64 = 33_333_333, frame: (Int) -> BattleAnimationFrame) async {
        localPlayback.isBusy = true
        defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
        _ = await FramePacing.play(last: duration, nanoseconds: nanosecondsPerTick) { localPlayback.frame = frame($0) }
    }

    @MainActor private func playLocalDamageStep(_ step: LocalBattleStep, keepBusyBetweenHits: Bool = false) async {
        if step.trainerAppearance?.slidesIn == true, !reduceMotion {
            return await playLocalTicks(LocalTrainerVictoryPresentation.slideFrames, keepBusyBetweenHits: keepBusyBetweenHits,
                nanosecondsPerTick: 16_666_667) { LocalTrainerVictoryPresentation.frame(step: step, tick: $0) }
        }
        if step.trainerAppearance == .leaving {
            defer { if !Task.isCancelled, battleSteps.first?.id == step.id { advanceBattleDialogue() } }
            guard !reduceMotion else { return }
            return await playLocalTicks(LocalTrainerVictoryPresentation.exitFrames, keepBusyBetweenHits: keepBusyBetweenHits,
                nanosecondsPerTick: 16_666_667) { LocalTrainerVictoryPresentation.frame(step: step, tick: $0) }
        }
        if let timeline = LocalWeatherTimeline(step: step, reducedMotion: reduceMotion, pendingFaints: pendingLocalFaintIDs) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if let timeline = LocalConfusionTimeline(step: step, reducedMotion: reduceMotion, pendingFaints: pendingLocalFaintIDs) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if let timeline = LocalResidualTimeline(step: step, reducedMotion: reduceMotion, pendingFaints: pendingLocalFaintIDs) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if step.fadesBattleOut {
            localPlayback.isBusy = true
            defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
            let timeline = LocalBattleExitTimeline(reducedMotion: reduceMotion)
            guard await FramePacing.play(last: timeline.duration, nanoseconds: 16_666_667, draw: { tick in
                localPlayback.frame = timeline.frame(step: step, at: tick)
            }) else { return }
            if battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        if let stage = step.defeatStage {
            localPlayback.isBusy = true
            defer { localPlayback.isBusy = keepBusyBetweenHits }
            let timeline = HGSSDefeatTimeline(stage: stage, reducedMotion: reduceMotion)
            guard await FramePacing.play(last: timeline.duration, nanoseconds: 16_666_667, draw: { tick in
                localPlayback.frame = timeline.frame(step: step, at: tick)
            }) else { return }
            if stage.advancesAutomatically, battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        if let transition = step.pokemonTransition {
            localPlayback.isBusy = true
            defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
            if !transition.isPlayer { enteredOpponents.insert(enteredOpponentKey(step.opponent)) }
            let timeline = HGSSSwitchTimeline(transition: transition, reducedMotion: reduceMotion,
                entryDuration: HGSSPokemonEntry.shared?.duration(pokemon: transition.isPlayer ? step.player : step.opponent, back: transition.isPlayer) ?? 0)
            guard await FramePacing.play(last: timeline.duration, nanoseconds: 16_666_667, draw: { tick in
                localPlayback.frame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
            }) else { return }
            if battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        if let capture = step.capture {
            localPlayback.isBusy = true
            defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
            let timeline = HGSSCaptureTimeline(attempt: capture, reducedMotion: reduceMotion)
            guard await FramePacing.play(last: timeline.duration, nanoseconds: 16_666_667, draw: { tick in
                localPlayback.frame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
            }) else { return }
            if battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        if let isPlayer = step.faintedSideIsPlayer {
            localPlayback.isBusy = true
            defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
            _ = await FramePacing.play(last: LocalFaintFeedback.duration(reducedMotion: reduceMotion), nanoseconds: 16_666_667) { tick in
                localPlayback.frame = LocalFaintFeedback.frame(player: step.player, opponent: step.opponent,
                    message: step.message, isPlayer: isPlayer, tick: tick, reducedMotion: reduceMotion)
            }
            return
        }
        if let change = step.statChange, change.amount != 0 {
            localPlayback.isBusy = true
            defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
            let direction: HGSSStatStageEffects.Direction = change.amount > 0 ? .increase : .decrease
            let timeline = HGSSStatStageEffects.timeline(direction: direction)
            _ = await FramePacing.play(last: timeline.duration - 1, nanoseconds: 16_666_667) { tick in
                var frame = BattleAnimationFrame(player: step.player, opponent: step.opponent)
                frame.message = step.message
                frame.statStage = .init(isPlayer: change.isPlayer, direction: direction, frame: reduceMotion ? 18 : tick)
                frame.weatherMotion = !reduceMotion
                localPlayback.frame = frame
            }
            return
        }
        if let award = step.experienceAward {
            // A page without text only fills the rest of the bar; it moves on by itself, as in HGSS.
            defer {
                if step.message.isEmpty, !Task.isCancelled, battleSteps.first?.id == step.id { advanceBattleDialogue() }
            }
            guard !reduceMotion, !LocalBattleExperiencePresentation.isBenched(step),
                  award.finalNormalizedExperience > award.initialNormalizedExperience else { return }
            localPlayback.isBusy = true
            defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
            let timeline = BattleExperienceTimeline(initial: award.initialNormalizedExperience, final: award.finalNormalizedExperience)
            _ = await FramePacing.play(last: timeline.duration, nanoseconds: 16_666_667) {
                localPlayback.frame = LocalBattleExperiencePresentation.frame(step: step, tick: $0)
            }
            return
        }
        guard LocalMoveTimeline.plays(step) else { return }
        // A charge turn's animation page has no line (BATTLE_STATUS_NO_ATTACK_MESSAGE); its line follows by itself.
        defer {
            if step.message.isEmpty, !Task.isCancelled, battleSteps.first?.id == step.id { advanceBattleDialogue() }
        }
        localPlayback.isBusy = true
        defer { localPlayback.frame = nil; localPlayback.isBusy = keepBusyBetweenHits }
        // Announce the move first, then scroll HP. This never changes the committed battle result.
        let animatedMove = LocalMoveTimeline.animatedMove(of: step)
        let original = animatedMove?.moveId.flatMap {
            HGSSOriginalMovePlayback.cached(moveID: $0, actorIsPlayer: step.playerActs, animationVariant: step.animationVariant,
                actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: step.playerActs ? step.player : step.opponent, back: step.playerActs),
                targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: step.playerActs ? step.opponent : step.player, back: !step.playerActs),
                movePower: animatedMove?.power,
                actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: step.playerActs ? step.player : step.opponent, back: step.playerActs),
                targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: step.playerActs ? step.opponent : step.player, back: !step.playerActs),
                actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: step.playerActs ? step.player : step.opponent, back: step.playerActs),
                targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: step.playerActs ? step.opponent : step.player, back: !step.playerActs),
                actorDex: KantoSpecies.species(named:(step.playerActs ? step.player : step.opponent).battleAppearanceName)?.dexNumber,
                targetDex: KantoSpecies.species(named:(step.playerActs ? step.opponent : step.player).battleAppearanceName)?.dexNumber)
        }
        if let original {
            let candidates = [original.motion.frames.firstIndex(where: { !$0.isEmpty }), original.motion.frames.indices.max(by: { original.motion.frames[$0].count < original.motion.frames[$1].count })].compactMap { $0 }
            for tick in Set(candidates) {
                HGSSParticleCompositor.prewarm(samples: original.samples(at: tick), programs: original.programs,
                    projection: { original.projection(for: $0, at: tick) }, bundle: .main)
            }
        }
        guard let timeline = LocalMoveTimeline(step: step, original: original, reducedMotion: reduceMotion) else { return }
        // Original main-loop tasks advance every two DS VBlanks (nominal30Hz).
        // Reference Role Play palette callbacks confirm four display frames per delay1 step.
        _ = await FramePacing.play(last: timeline.duration, nanoseconds: 33_333_333) { localPlayback.frame = timeline.frame(at: $0) }
    }

    var displayedBattlePartyCount: Int {
        battleSteps.first?.capture?.initialPartyCount ?? battleGame.pokemon.count
    }

    func showsFainted(_ pet: GamePokemon) -> Bool { LocalBattleDialoguePresentation.showsFainted(pet, in: battleSteps) }

    var currentLocalPlaybackFrame: BattleAnimationFrame? {
        localPlayback.frame(for: battleSteps.first?.id)
    }

    private var pendingLocalFaintIDs: Set<UUID> {
        Set(battleSteps.compactMap { page -> UUID? in
            guard let side = page.faintedSideIsPlayer else { return nil }
            return side ? page.player.id : page.opponent.id
        })
    }

    var localDialogueFrame: BattleAnimationFrame? {
        guard let step = battleSteps.first else { return nil }
        if let stage = step.defeatStage {
            return HGSSDefeatTimeline(stage: stage, reducedMotion: reduceMotion).frame(step: step, at: 0)
        }
        if let transition = step.pokemonTransition {
            return HGSSSwitchTimeline(transition: transition, reducedMotion: reduceMotion,
                entryDuration: HGSSPokemonEntry.shared?.duration(pokemon: transition.isPlayer ? step.player : step.opponent, back: transition.isPlayer) ?? 0)
                .frame(player: step.player, opponent: step.opponent, message: step.message, at: 0)
        }
        if let capture = step.capture {
            let timeline = HGSSCaptureTimeline(attempt: capture, reducedMotion: reduceMotion)
            return timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: timeline.duration)
        }
        return LocalBattleDialoguePresentation.frame(step: step, completed: localPlayback.completedStepID == step.id,
            pendingFaints: pendingLocalFaintIDs, reducedMotion: reduceMotion)
    }

    var isBattlePlaying: Bool {
        !battleSteps.isEmpty || frames.live.remote || frames.live.entrance || awaitsTrainerEntrance || store.online?.battlePresentation != nil || linkBattleHoldsCommands
    }
}
