import AppKit
import PetDomain
import SwiftUI

extension PetView {
    /// Identifies a visible battle phase that advances without input; nil while waiting for the user.
    var battleStallKey: String? {
        guard showsStatus, usesBattleCanvas,
              localPlaybackBusy || battleFrame != nil || entranceFrame != nil else { return nil }
        return battleSteps.first?.id.uuidString ?? "entrance"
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
                store.acknowledgeGymEntrance(opponent.id)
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
        if store.gymEntranceOpponentID == opponent.id, let challenge = store.game.battle?.gym, let name = challenge.badge?.leaderName ?? SpecialTrainer(rawValue: challenge.gymId)?.name {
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
        localPlaybackFrame = nil
        localPlaybackBusy = false
        guard let step = battleSteps.first, !evolutionHoldsBattleDialogue else { return }
        // Start receipts may already contain entry abilities. Finish the initial send-out
        // before showing them; commands and dialogue advance stay blocked throughout.
        if step.startsBattle {
            localPlaybackBusy = true
            await playBattleEntrance(beforeLocalDialogue: true)
            guard !Task.isCancelled else { localPlaybackBusy = false; return }
            localPlaybackBusy = false
        }
        completedLocalBattleStepID = nil
        localPlaybackStepID = step.id
        defer {
            if !Task.isCancelled, battleSteps.first?.id == step.id {
                completedLocalBattleStepID = step.id
                if step.capture == nil, step.pokemonTransition == nil, step.defeatStage == nil, !step.fadesBattleOut {
                    localPlaybackFrame = LocalBattleDialoguePresentation.frame(step: step, completed: true,
                        pendingFaints: pendingLocalFaintIDs, reducedMotion: reduceMotion)
                }
            }
        }
        if !step.hitSteps.isEmpty {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = false }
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
        localPlaybackBusy = true
        defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
        let clock = ContinuousClock()
        let start = clock.now
        for tick in 0...duration {
            guard !Task.isCancelled else { return }
            if FramePacing.passed(tick, last: duration, clock: clock, start: start, nanoseconds: nanosecondsPerTick) { continue }
            localPlaybackFrame = frame(tick)
            do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * nanosecondsPerTick))) } catch { return }
        }
    }

    @MainActor private func playLocalDamageStep(_ step: LocalBattleStep, keepBusyBetweenHits: Bool = false) async {
        if step.trainerAppearance?.slidesIn == true, !reduceMotion {
            return await playLocalTicks(LocalTrainerVictoryPresentation.slideFrames, keepBusyBetweenHits: keepBusyBetweenHits,
                nanosecondsPerTick: 16_666_667) { LocalTrainerVictoryPresentation.frame(step: step, tick: $0) }
        }
        if let timeline = LocalWeatherTimeline(step: step, reducedMotion: reduceMotion) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if let timeline = LocalConfusionTimeline(step: step, reducedMotion: reduceMotion) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if let timeline = LocalResidualTimeline(step: step, reducedMotion: reduceMotion) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if step.fadesBattleOut {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let timeline = LocalBattleExitTimeline(reducedMotion: reduceMotion)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(step: step, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        if let stage = step.defeatStage {
            localPlaybackBusy = true
            defer { localPlaybackBusy = keepBusyBetweenHits }
            let timeline = HGSSDefeatTimeline(stage: stage, reducedMotion: reduceMotion)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if stage.advancesAutomatically, battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        if let transition = step.pokemonTransition {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            if !transition.isPlayer { enteredOpponents.insert(enteredOpponentKey(step.opponent)) }
            let timeline = HGSSSwitchTimeline(transition: transition, reducedMotion: reduceMotion,
                entryDuration: HGSSPokemonEntry.shared?.duration(pokemon: transition.isPlayer ? step.player : step.opponent, back: transition.isPlayer) ?? 0)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        if let capture = step.capture {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let timeline = HGSSCaptureTimeline(attempt: capture, reducedMotion: reduceMotion)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if battleSteps.first?.id == step.id { advanceBattleDialogue() }
            return
        }
        let animatedMove = step.playsMoveAnimation ? step.move : nil
        if let isPlayer = step.faintedSideIsPlayer {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...LocalFaintFeedback.duration(reducedMotion: reduceMotion) {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: LocalFaintFeedback.duration(reducedMotion: reduceMotion), clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = LocalFaintFeedback.frame(player: step.player, opponent: step.opponent,
                    message: step.message, isPlayer: isPlayer, tick: tick, reducedMotion: reduceMotion)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            return
        }
        if let change = step.statChange, change.amount != 0 {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let direction: HGSSStatStageEffects.Direction = change.amount > 0 ? .increase : .decrease
            let timeline = HGSSStatStageEffects.timeline(direction: direction)
            let statClock = ContinuousClock()
            let statStart = statClock.now
            for tick in 0..<timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration - 1, clock: statClock, start: statStart, nanoseconds: 16_666_667) { continue }
                var frame = BattleAnimationFrame(player: step.player, opponent: step.opponent)
                frame.message = step.message
                frame.statStage = .init(isPlayer: change.isPlayer, direction: direction, frame: reduceMotion ? 18 : tick)
                frame.weatherMotion = !reduceMotion
                localPlaybackFrame = frame
                do { try await statClock.sleep(until:statStart.advanced(by:.nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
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
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let timeline = BattleExperienceTimeline(initial: award.initialNormalizedExperience, final: award.finalNormalizedExperience)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = LocalBattleExperiencePresentation.frame(step: step, tick: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            return
        }
        guard let playerHP = step.initialPlayerHP, let opponentHP = step.initialOpponentHP,
              animatedMove != nil || playerHP != step.player.hp || opponentHP != step.opponent.hp else { return }
        // A charge turn's animation page has no line (BATTLE_STATUS_NO_ATTACK_MESSAGE); its line follows by itself.
        defer {
            if step.message.isEmpty, !Task.isCancelled, battleSteps.first?.id == step.id { advanceBattleDialogue() }
        }
        localPlaybackBusy = true
        defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
        // Announce the move first, then scroll HP. This never changes the committed battle result.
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
        let effectFrames = original.map { $0.duration } ?? (animatedMove == nil ? 0 : 24)
        let windup = original == nil && animatedMove != nil ? 6 : 0
        let playbackClock = ContinuousClock()
        let playbackStart = playbackClock.now
        // Original main-loop tasks advance every two DS VBlanks (nominal30Hz).
        // Reference Role Play palette callbacks confirm four display frames per delay1 step.
        let tickNanoseconds: Int64 = 33_333_333
        for tick in 0...(windup + effectFrames + 18) {
            guard !Task.isCancelled else { return }
            if FramePacing.passed(tick, last: (windup + effectFrames + 18), clock: playbackClock, start: playbackStart, nanoseconds: tickNanoseconds) { continue }
            var frame = BattleAnimationFrame(player: step.player, opponent: step.opponent)
            let progress = min(1, max(0, Double(tick - windup - effectFrames) / 18))
            frame.player.hp = playerHP + Int(Double(step.player.hp - playerHP) * progress)
            frame.opponent.hp = opponentHP + Int(Double(step.opponent.hp - opponentHP) * progress)
            frame.message = step.message
            if tick < windup + effectFrames {
                if let before = step.initialPlayerSubstitute { frame.player.battleSubstitute = before }
                if let before = step.initialOpponentSubstitute { frame.opponent.battleSubstitute = before }
            }
            if let move = animatedMove, (windup..<(windup + effectFrames)).contains(tick) {
                frame.target = step.playerActs ? "opponent" : "player"
                frame.move = move.name
                frame.effectProgress = Double(tick - windup) / Double(effectFrames)
                if let original {
                    frame.originalMoveID = move.moveId
                    frame.originalPlayerActs = step.playerActs
                    frame.originalAnimationVariant = step.animationVariant
                    frame.originalMovePower = move.power
                    frame.originalFrame = reduceMotion ? original.duration / 2 : tick - windup
                    let visual = original.visualFrame(at: frame.originalFrame!, reducedMotion: reduceMotion)
                    frame.originalVisuals = visual
                    if step.playerActs {
                        frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                        frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                    } else {
                        frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                        frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                    }
                }
                frame.weatherMotion = !reduceMotion
                let effects = ["fire": "flame", "water": "water", "electric": "electric", "grass": "leaf", "ice": "ice", "psychic": "psychic", "ghost": "psychic", "dark": "psychic", "poison": "psychic", "flying": "wing", "dragon": "flame", "bug": "leaf", "ground": "impact", "rock": "impact", "steel": "impact", "fighting": "impact", "normal": "impact"]
                frame.effect = effects[move.type?.lowercased() ?? ""] ?? "impact"
                if move.damageClass == "status" {
                    frame.effect = "psychic"
                    if ["Recover", "Rest", "Synthesis", "Moonlight", "Morning Sun", "Soft-Boiled", "Milk Drink", "Slack Off"].contains(move.name) {
                        frame.effect = "recovery"
                        frame.target = step.playerActs ? "player" : "opponent"
                    }
                }
                if original == nil, !reduceMotion, move.damageClass != "status" {
                    let displacement = CGFloat(sin(frame.effectProgress * .pi) * 12)
                    if step.playerActs { frame.playerX = displacement }
                    else { frame.opponentX = -displacement }
                }
            }
            localPlaybackFrame = frame
            do { try await playbackClock.sleep(until: playbackStart.advanced(by: .nanoseconds(Int64(tick + 1) * tickNanoseconds))) } catch { return }
        }
    }

    var displayedBattlePartyCount: Int {
        battleSteps.first?.capture?.initialPartyCount ?? battleGame.pokemon.count
    }

    func showsFainted(_ pet: GamePokemon) -> Bool { LocalBattleDialoguePresentation.showsFainted(pet, in: battleSteps) }

    var currentLocalPlaybackFrame: BattleAnimationFrame? {
        localPlaybackStepID == battleSteps.first?.id ? localPlaybackFrame : nil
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
            return HGSSDefeatTimeline(stage: stage, reducedMotion: reduceMotion)
                .frame(player: step.player, opponent: step.opponent, message: step.message, at: 0)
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
        return LocalBattleDialoguePresentation.frame(step: step, completed: completedLocalBattleStepID == step.id,
            pendingFaints: pendingLocalFaintIDs, reducedMotion: reduceMotion)
    }

    var isBattlePlaying: Bool {
        !battleSteps.isEmpty || battleFrame != nil || entranceFrame != nil || store.online?.battlePresentation != nil || linkBattleHoldsCommands
    }
}
