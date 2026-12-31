import Foundation

enum LocalCombat {
    private struct HPChange {
        let isPlayer: Bool
        let before: Int
        let after: Int
    }

    static func executable(_ move: GameMove) -> Bool {
        guard let rule = LocalBattleCatalog.battle.moves.first(where: { $0.id == move.moveId }) else { return false }
        return LocalBattleCatalog.supportedHandlers.contains(rule.handler)
    }

    /// Resolve the entry boundary without selecting moves, spending PP, or advancing RNG.
    /// The persisted per-side marker also makes combat's old-save fallback idempotent.
    static func enter(player: GamePokemon, battle: inout BattleState, startsBattle: Bool = false, onStep: (LocalBattleStep) -> Void) {
        guard player.hp > 0, battle.wild.hp > 0 else { return }
        var own = battle.playerConditions ?? [:], other = battle.opponentConditions ?? [:]
        var ownStages = battle.playerStages ?? [:], otherStages = battle.opponentStages ?? [:]
        var logs: [String] = [], statChanges: [Int: LocalBattleStatChange] = [:]
        var weather = battle.weather
        LocalAbilityLifecycle.entries(player: player, opponent: battle.wild, playerFirst: entersFirst(player, battle.wild, ownStages, otherStages),
            playerConditions: &own, opponentConditions: &other, playerStages: &ownStages, opponentStages: &otherStages, weather: &weather, logs: &logs, statChanges: &statChanges)
        battle.weather = weather
        battle.playerConditions = own; battle.opponentConditions = other
        battle.playerStages = ownStages; battle.opponentStages = otherStages
        for (index, line) in logs.enumerated() {
            onStep(.init(player: player, opponent: battle.wild, message: line, gymID: battle.gym?.gymId, statChange: statChanges[index],
                         startsBattle: startsBattle && index == 0))
        }
    }

    /// Entry abilities resolve in speed order (TryAbilityOnEntry walks ctx->turnOrder); a tie goes to the player.
    private static func entersFirst(_ player: GamePokemon, _ opponent: GamePokemon, _ playerStages: [String: Int], _ opponentStages: [String: Int]) -> Bool {
        speed(player, stages: playerStages, conditions: [:], weather: nil) >= speed(opponent, stages: opponentStages, conditions: [:], weather: nil)
    }

    static func turn(player: inout GamePokemon, battle: inout BattleState, slot: Int?, onStep: (LocalBattleStep) -> Void = { _ in }) {
        var random = LocalBattleRandom(state: battle.localRandomState ?? 0)
        var opponent = battle.wild
        var weather = battle.weather
        var playerConditions = battle.playerConditions ?? [:], opponentConditions = battle.opponentConditions ?? [:]
        var entryPlayerStages = battle.playerStages ?? [:], entryOpponentStages = battle.opponentStages ?? [:]
        var entryLogs: [String] = [], entryStatChanges: [Int: LocalBattleStatChange] = [:]
        LocalAbilityLifecycle.entries(player: player, opponent: opponent, playerFirst: entersFirst(player, opponent, entryPlayerStages, entryOpponentStages),
            playerConditions: &playerConditions, opponentConditions: &opponentConditions, playerStages: &entryPlayerStages, opponentStages: &entryOpponentStages,
            weather: &weather, logs: &entryLogs, statChanges: &entryStatChanges)
        let originalPlayerAbility = player.ability, originalOpponentAbility = opponent.ability
        player.ability = LocalAbilityEffects.copiedAbility(player, conditions: playerConditions)
        opponent.ability = LocalAbilityEffects.copiedAbility(opponent, conditions: opponentConditions)
        var playerStages = entryPlayerStages
        var opponentStages = entryOpponentStages
        let available = opponent.moves.indices.filter { opponent.moves[$0].pp > 0 && executable(opponent.moves[$0]) && !LocalAdvancedControlEffects.blocked(opponent.moves[$0],own:opponentConditions,other:playerConditions,opponent:player) }
        let opponentSlot = chooseOpponentSlot(in: &battle, actor: opponent, target: player, slots: available,
            own: opponentConditions, other: playerConditions, ownStages: opponentStages, otherStages: playerStages, random: &random)
        let playerSlot = playerConditions["locked-slot"] ?? slot
        func priority(_ pet: GamePokemon, _ index: Int?) -> Int {
            guard let index else { return 0 }
            return LocalBattleCatalog.battle.moves.first { $0.id == pet.moves[index].moveId }?.priority ?? 0
        }
        let speedWeather = LocalAbilityEffects.weather(weather, player, opponent)
        let p = priority(player, playerSlot), o = priority(opponent, opponentSlot)
        let ps = speed(player, stages: playerStages, conditions: playerConditions, weather: speedWeather)
        let os = speed(opponent, stages: opponentStages, conditions: opponentConditions, weather: speedWeather)
        let reversed = playerConditions["trick-room"] != nil
        let playerClaw = LocalHeldItems.quickClaw(player, playerConditions, random: &random)
        let opponentClaw = LocalHeldItems.quickClaw(opponent, opponentConditions, random: &random)
        // BattleControllerPlayer_CalcExecutionOrder: a chosen move goes before the wild side's run.
        let roamerRuns = opponentConditions[roamingFleeKey] != nil && !heldInBattle(opponent, by: player, conditions: opponentConditions)
        let playerFirst = roamerRuns || (p != o ? p > o : playerClaw != opponentClaw ? playerClaw
            : ps != os ? (reversed ? ps < os : ps > os) : random.next(2) == 0)
        LocalMoveEffects.prepare(&playerConditions); LocalMoveEffects.prepare(&opponentConditions)
        LocalAdvancedSupportEffects.prepareRound(&playerConditions); LocalAdvancedSupportEffects.prepareRound(&opponentConditions)
        LocalAdvancedDamageEffects.prepareRound(&playerConditions, plannedMove: playerSlot.flatMap { player.moves.indices.contains($0) ? player.moves[$0] : nil })
        LocalAdvancedDamageEffects.prepareRound(&opponentConditions, plannedMove: opponentSlot.flatMap { opponent.moves.indices.contains($0) ? opponent.moves[$0] : nil })
        playerConditions["planned-slot"] = playerSlot
        opponentConditions["planned-slot"] = opponentSlot
        var logs: [String] = entryLogs
        for (index, message) in entryLogs.enumerated() { onStep(.init(player: player, opponent: opponent, message: message, gymID: battle.gym?.gymId, statChange: entryStatChanges[index])) }
        let sides = playerFirst ? [true, false] : [false, true]
        for playerActs in sides {
            // A roamer still runs after the player's Pokémon fainted from its own move (HGSS runs every chosen action).
            guard opponent.hp > 0, player.hp > 0 || (!playerActs && roamerRuns) else { break }
            let start = logs.count
            let initialPlayerHP = player.hp, initialOpponentHP = opponent.hp
            let initialPlayerStatus = player.status, initialOpponentStatus = opponent.status
            let initialPlayerSubstitute = player.battleSubstitute, initialOpponentSubstitute = opponent.battleSubstitute
            let initialVanished = (player: player.battleVanished, opponent: opponent.battleVanished)
            var statusChanges: [Int: (isPlayer: Bool, status: BattleStatus)] = [:]
            var hpChanges: [Int: HPChange] = [:]
            var confusionChanges: [Int: LocalBattleConfusion] = [:]
            var statChanges: [Int: LocalBattleStatChange] = [:]
            var announcements: [Int: (move: GameMove, variant: Int, playerActs: Bool)] = [:]
            var animationAllowed: [Int: Bool] = [:]
            var hitPlayback: [Int: [LocalBattleStep]] = [:]
            let recordAnnouncement: (GameMove, Int, Int, Bool) -> Void = { announcements[$1] = ($0, $2, $3) }
            if playerActs {
                attack(&player, target: &opponent, slot: playerSlot, ownStages: &playerStages, targetStages: &opponentStages, ownConditions: &playerConditions, targetConditions: &opponentConditions, weather: &weather, random: &random, logs: &logs, onMoveAnnouncement: recordAnnouncement, onMoveAnimation: { animationAllowed[$0] = $1 }, onMoveHits: { hitPlayback[$0] = $1 }, playerActs: playerActs, canEscape: battle.gym == nil, isLink: battle.link != nil, onStatChange: { statChanges[$0] = $1 }, onStatusChange: { statusChanges[$0] = ($1, $2) }, onHPChange: { hpChanges[$0] = $1 }, onConfusion: { confusionChanges[$0] = $1 })
            } else if !roamerFlees(opponent, from: player, conditions: &opponentConditions, logs: &logs) {
                guard player.hp > 0 else { break }
                attack(&opponent, target: &player, slot: opponentSlot, ownStages: &opponentStages, targetStages: &playerStages, ownConditions: &opponentConditions, targetConditions: &playerConditions, weather: &weather, random: &random, logs: &logs, onMoveAnnouncement: recordAnnouncement, onMoveAnimation: { animationAllowed[$0] = $1 }, onMoveHits: { hitPlayback[$0] = $1 }, playerActs: playerActs, canEscape: battle.gym == nil, isLink: battle.link != nil, onStatChange: { statChanges[$0] = $1 }, onStatusChange: { statusChanges[$0] = ($1, $2) }, onHPChange: { hpChanges[$0] = $1 }, onConfusion: { confusionChanges[$0] = $1 })
            }
            let lastGlobal = playerActs ? playerConditions["last-used-move"] : opponentConditions["last-used-move"]
            playerConditions["last-global-move"] = lastGlobal; opponentConditions["last-global-move"] = lastGlobal
            emitActionSteps(player: player, opponent: opponent, logs: logs, firstIndex: start,
                actionStart: start, announcements: announcements, animationAllowed: animationAllowed, hitPlayback: hitPlayback, statChanges: statChanges, statusChanges: statusChanges, hpChanges: hpChanges, confusionChanges: confusionChanges, initialPlayerStatus: initialPlayerStatus, initialOpponentStatus: initialOpponentStatus, initialPlayerHP: initialPlayerHP,
                initialOpponentHP: initialOpponentHP, initialPlayerSubstitute:initialPlayerSubstitute, initialOpponentSubstitute:initialOpponentSubstitute, initialVanished: initialVanished, leftField: (leftField(playerConditions), leftField(opponentConditions)), playerActs: playerActs, gymID: battle.gym?.gymId, onStep: onStep)
            if pausesTurn(playerConditions) || pausesTurn(opponentConditions) { break }
        }
        if !pausesTurn(playerConditions) && !pausesTurn(opponentConditions) {
            if !deferEndOfTurn(player: player, opponent: opponent, battle: battle, playerFirst: ps >= os, playerConditions: &playerConditions) {
                endOfTurn(player: &player, opponent: &opponent, playerConditions: &playerConditions, opponentConditions: &opponentConditions, playerStages: &playerStages, opponentStages: &opponentStages, weather: &weather, random: &random, playerFirst: ps >= os, gymID: battle.gym?.gymId, logs: &logs, onStep: onStep)
            }
        }
        player.ability = originalPlayerAbility; opponent.ability = originalOpponentAbility
        player.temporaryBattleForm?.ability = originalPlayerAbility; opponent.temporaryBattleForm?.ability = originalOpponentAbility
        battle.weather = weather
        battle.playerConditions = playerConditions; battle.opponentConditions = opponentConditions
        battle.wild = opponent
        battle.playerStages = playerStages; battle.opponentStages = opponentStages
        battle.localRandomState = random.state
        battle.log = logs.joined(separator: "\n")
    }

    /// Select the opponent's action once. Pursuit hits the departing Pokémon;
    /// other selected actions are retained for the normal switch response.
    static func pursuitBeforeSwitch(player: inout GamePokemon, battle: inout BattleState, onStep: (LocalBattleStep) -> Void = { _ in }) -> Bool {
        let slots = battle.wild.moves.indices.filter { battle.wild.moves[$0].pp > 0 && executable(battle.wild.moves[$0]) && !LocalAdvancedControlEffects.blocked(battle.wild.moves[$0],own:battle.opponentConditions ?? [:],other:battle.playerConditions ?? [:],opponent:player) }
        guard !slots.isEmpty else { return false }
        var random = LocalBattleRandom(state: battle.localRandomState ?? 0)
        let snapshot = battle
        var outgoingConditions = snapshot.playerConditions ?? [:]
        outgoingConditions["switching-out"] = 1
        let selected = chooseOpponentSlot(in: &battle, actor: snapshot.wild, target: player, slots: slots,
            own: snapshot.opponentConditions ?? [:], other: outgoingConditions,
            ownStages: snapshot.opponentStages ?? [:], otherStages: snapshot.playerStages ?? [:], random: &random)
        battle.localRandomState = random.state
        guard let selected, battle.wild.moves.indices.contains(selected), battle.wild.moves[selected].moveId == 228 else {
            if battle.opponentConditions == nil { battle.opponentConditions = [:] }
            battle.opponentConditions?["preselected-slot"] = selected
            return false
        }
        if battle.playerConditions == nil { battle.playerConditions = [:] }
        battle.playerConditions?["switching-out"] = 1
        opponentTurn(player: &player, battle: &battle, selectedSlotOverride: selected, finishesTurn: false, onStep: onStep)
        battle.playerConditions?.removeValue(forKey: "switching-out")
        return true
    }

    static func finishSwitchTurn(player: inout GamePokemon, battle: inout BattleState, onStep: (LocalBattleStep) -> Void = { _ in }) {
        opponentTurn(player: &player, battle: &battle, performsAction: false, continuingTurn: true, onStep: onStep)
    }

    /// A fast opposing Baton Pass pauses the existing round before our chosen action.
    static func playerAfterOpponentSwitch(player: inout GamePokemon, battle: inout BattleState, slot: Int?, onStep: (LocalBattleStep) -> Void = { _ in }) {
        let conditions = battle.playerConditions ?? [:]
        let plannedSlot = slot ?? conditions["planned-slot"] ?? player.moves.firstIndex { $0.moveId == conditions["planned-move"] }
        let unacted = conditions["acted"] != 1 && conditions["planned-move", default: 0] > 0 && player.hp > 0 && battle.wild.hp > 0
        singleActionTurn(player: &player, battle: &battle, selectedSlotOverride: plannedSlot, performsAction: unacted, finishesTurn: true, continuingTurn: true, playerJustSwitched: false, actingPlayer: true, onStep: onStep)
    }

    static func playerTurnWhileOpponentSwitches(player: inout GamePokemon, battle: inout BattleState, slot: Int?, intercepts: Bool = false, onStep: (LocalBattleStep) -> Void) {
        if intercepts { battle.opponentConditions?["switching-out"] = 1 }
        singleActionTurn(player: &player, battle: &battle, selectedSlotOverride: slot,
            performsAction: battle.wild.hp > 0, finishesTurn: !intercepts, continuingTurn: false,
            playerJustSwitched: false, actingPlayer: true, onStep: onStep)
        battle.opponentConditions?.removeValue(forKey: "switching-out")
    }

    static func opponentTurn(player: inout GamePokemon, battle: inout BattleState, selectedSlotOverride: Int? = nil, performsAction: Bool = true, finishesTurn: Bool = true, continuingTurn: Bool = false, playerJustSwitched: Bool = false, onStep: (LocalBattleStep) -> Void = { _ in }) {
        singleActionTurn(player: &player, battle: &battle, selectedSlotOverride: selectedSlotOverride, performsAction: performsAction, finishesTurn: finishesTurn, continuingTurn: continuingTurn, playerJustSwitched: playerJustSwitched, actingPlayer: false, onStep: onStep)
    }

    private static func singleActionTurn(player: inout GamePokemon, battle: inout BattleState, selectedSlotOverride: Int?, performsAction requestedAction: Bool, finishesTurn: Bool, continuingTurn: Bool, playerJustSwitched: Bool, actingPlayer: Bool, onStep: (LocalBattleStep) -> Void) {
        var random = LocalBattleRandom(state: battle.localRandomState ?? 0)
        var opponent = battle.wild
        var weather = battle.weather
        var playerConditions = battle.playerConditions ?? [:], opponentConditions = battle.opponentConditions ?? [:]
        let performsAction = requestedAction && (actingPlayer ? player.hp : opponent.hp) > 0
            && (!continuingTurn || (actingPlayer ? playerConditions : opponentConditions)["acted"] != 1)
        var entryPlayerStages = battle.playerStages ?? [:], entryOpponentStages = battle.opponentStages ?? [:]
        var entryLogs: [String] = [], entryStatChanges: [Int: LocalBattleStatChange] = [:]
        LocalAbilityLifecycle.entries(player: player, opponent: opponent, playerFirst: entersFirst(player, opponent, entryPlayerStages, entryOpponentStages),
            playerConditions: &playerConditions, opponentConditions: &opponentConditions, playerStages: &entryPlayerStages, opponentStages: &entryOpponentStages,
            weather: &weather, logs: &entryLogs, statChanges: &entryStatChanges)
        let originalPlayerAbility = player.ability, originalOpponentAbility = opponent.ability
        player.ability = LocalAbilityEffects.copiedAbility(player, conditions: playerConditions)
        opponent.ability = LocalAbilityEffects.copiedAbility(opponent, conditions: opponentConditions)
        let slots = opponent.moves.indices.filter { opponent.moves[$0].pp > 0 && executable(opponent.moves[$0]) && !LocalAdvancedControlEffects.blocked(opponent.moves[$0],own:opponentConditions,other:playerConditions,opponent:player) }
        var ownStages = entryOpponentStages, targetStages = entryPlayerStages
        let selectedSlot: Int?
        if !performsAction { selectedSlot = nil }
        else if actingPlayer { selectedSlot = selectedSlotOverride }
        else if continuingTurn {
            selectedSlot = selectedSlotOverride ?? opponentConditions.removeValue(forKey: "preselected-slot") ?? opponentConditions["planned-slot"] ?? opponent.moves.firstIndex { $0.moveId == opponentConditions["planned-move"] }
        } else {
            selectedSlot = selectedSlotOverride ?? opponentConditions.removeValue(forKey: "preselected-slot")
                ?? chooseOpponentSlot(in: &battle, actor: opponent, target: player, slots: slots,
                    own: opponentConditions, other: playerConditions, ownStages: ownStages, otherStages: targetStages, random: &random)
        }
        if !continuingTurn && (performsAction || actingPlayer) {
            LocalMoveEffects.prepare(&playerConditions); LocalMoveEffects.prepare(&opponentConditions)
            LocalAdvancedSupportEffects.prepareRound(&playerConditions); LocalAdvancedSupportEffects.prepareRound(&opponentConditions)
            let actingPokemon = actingPlayer ? player : opponent
            let plannedMove = selectedSlot.flatMap { actingPokemon.moves.indices.contains($0) ? actingPokemon.moves[$0] : nil }
            if !playerJustSwitched { LocalAdvancedDamageEffects.prepareRound(&playerConditions, plannedMove: actingPlayer ? plannedMove : nil) }
            playerConditions["planned-slot"] = actingPlayer ? selectedSlot : nil
            opponentConditions["planned-slot"] = actingPlayer ? nil : selectedSlot
            if actingPlayer {
                opponentConditions["planned-move"] = 0; opponentConditions["planned-damaging"] = 0
            } else {
                LocalAdvancedDamageEffects.prepareRound(&opponentConditions, plannedMove: plannedMove)
                playerConditions["planned-move"] = 0; playerConditions["planned-damaging"] = 0
            }
        }
        var logs: [String] = entryLogs
        if !performsAction {
            for (index, message) in entryLogs.enumerated() { onStep(.init(player: player, opponent: opponent, message: message, gymID: battle.gym?.gymId, statChange: entryStatChanges[index])) }
        }
        let initialPlayerHP = player.hp, initialOpponentHP = opponent.hp
        let initialPlayerStatus = player.status, initialOpponentStatus = opponent.status
        let initialPlayerSubstitute = player.battleSubstitute, initialOpponentSubstitute = opponent.battleSubstitute
        let initialVanished = (player: player.battleVanished, opponent: opponent.battleVanished)
        let attackStart = logs.count
        var statusChanges: [Int: (isPlayer: Bool, status: BattleStatus)] = [:]
        var hpChanges: [Int: HPChange] = [:]
        var confusionChanges: [Int: LocalBattleConfusion] = [:]
        var statChanges: [Int: LocalBattleStatChange] = [:]
        var announcements: [Int: (move: GameMove, variant: Int, playerActs: Bool)] = [:]
        var animationAllowed: [Int: Bool] = [:]
        var hitPlayback: [Int: [LocalBattleStep]] = [:]
        if performsAction {
            let announce: (GameMove, Int, Int, Bool) -> Void = { announcements[$1] = ($0, $2, $3) }
            if actingPlayer {
                attack(&player, target: &opponent, slot: selectedSlot, ownStages: &targetStages, targetStages: &ownStages, ownConditions: &playerConditions, targetConditions: &opponentConditions, weather: &weather, random: &random, logs: &logs,
                    onMoveAnnouncement: announce, onMoveAnimation: { animationAllowed[$0] = $1 }, onMoveHits: { hitPlayback[$0] = $1 }, playerActs: true, canEscape: battle.gym == nil, isLink: battle.link != nil, onStatChange: { statChanges[$0] = $1 }, onStatusChange: { statusChanges[$0] = ($1, $2) }, onHPChange: { hpChanges[$0] = $1 }, onConfusion: { confusionChanges[$0] = $1 })
            } else if !roamerFlees(opponent, from: player, conditions: &opponentConditions, logs: &logs) {
                attack(&opponent, target: &player, slot: selectedSlot, ownStages: &ownStages, targetStages: &targetStages, ownConditions: &opponentConditions, targetConditions: &playerConditions, weather: &weather, random: &random, logs: &logs,
                    onMoveAnnouncement: announce, onMoveAnimation: { animationAllowed[$0] = $1 }, onMoveHits: { hitPlayback[$0] = $1 }, playerActs: false, canEscape: battle.gym == nil, isLink: battle.link != nil, onStatChange: { statChanges[$0] = $1 }, onStatusChange: { statusChanges[$0] = ($1, $2) }, onHPChange: { hpChanges[$0] = $1 }, onConfusion: { confusionChanges[$0] = $1 })
            }
            let lastGlobal = actingPlayer ? playerConditions["last-used-move"] : opponentConditions["last-used-move"]
            playerConditions["last-global-move"] = lastGlobal; opponentConditions["last-global-move"] = lastGlobal
            emitActionSteps(player: player, opponent: opponent, logs: logs, firstIndex: 0,
                actionStart: attackStart, announcements: announcements, animationAllowed: animationAllowed, hitPlayback: hitPlayback, statChanges: statChanges, statusChanges: statusChanges, hpChanges: hpChanges, confusionChanges: confusionChanges, initialPlayerStatus: initialPlayerStatus, initialOpponentStatus: initialOpponentStatus, initialPlayerHP: initialPlayerHP,
                initialOpponentHP: initialOpponentHP, initialPlayerSubstitute:initialPlayerSubstitute, initialOpponentSubstitute:initialOpponentSubstitute, initialVanished: initialVanished, leftField: (leftField(playerConditions), leftField(opponentConditions)), playerActs: actingPlayer, gymID: battle.gym?.gymId, onStep: onStep)
        }
        if finishesTurn, !pausesTurn(playerConditions) && !pausesTurn(opponentConditions) {
            let speedWeather = LocalAbilityEffects.weather(weather, player, opponent)
            let playerFirst = speed(player, stages: targetStages, conditions: playerConditions, weather: speedWeather)
                >= speed(opponent, stages: ownStages, conditions: opponentConditions, weather: speedWeather)
            if !deferEndOfTurn(player: player, opponent: opponent, battle: battle, playerFirst: playerFirst, playerConditions: &playerConditions) {
                endOfTurn(player: &player, opponent: &opponent, playerConditions: &playerConditions, opponentConditions: &opponentConditions, playerStages: &targetStages, opponentStages: &ownStages, weather: &weather, random: &random, playerFirst: playerFirst, gymID: battle.gym?.gymId, logs: &logs, onStep: onStep)
            }
        }
        player.ability = originalPlayerAbility; opponent.ability = originalOpponentAbility
        player.temporaryBattleForm?.ability = originalPlayerAbility; opponent.temporaryBattleForm?.ability = originalOpponentAbility
        battle.weather = weather
        battle.playerConditions = playerConditions; battle.opponentConditions = opponentConditions
        battle.wild = opponent; battle.localRandomState = random.state
        battle.opponentStages = ownStages; battle.playerStages = targetStages
        battle.log = logs.joined(separator: "\n")
    }

    /// Marks a roaming legend's first turn (spec 2026-12-17-johto-generation section 8).
    static let roamingFleeKey = "roaming-flee"

    /// The escape check of Teleport (and of a roamer's run): binding, Ingrain, Mean Look or a trapping Ability, unless Run Away.
    static func heldInBattle(_ user: GamePokemon, by target: GamePokemon, conditions: [String: Int]) -> Bool {
        let trapped = conditions["ingrain"] != nil || conditions["trap"] != nil || conditions["mean-look"] != nil || LocalAbilityLifecycle.trapped(user, by: target)
        return trapped && user.ability?.identifier != "run-away"
    }

    /// A roamer runs instead of its first action (HGSS gives a roamer battle the AI flag AI_29 in trainer_ai.c; its
    /// script is not decompiled at the pinned revision). Held in, it fights, and never tries again (spec: first turn only).
    private static func roamerFlees(_ roamer: GamePokemon, from player: GamePokemon, conditions: inout [String: Int], logs: inout [String]) -> Bool {
        guard conditions.removeValue(forKey: roamingFleeKey) != nil, !heldInBattle(roamer, by: player, conditions: conditions) else { return false }
        conditions["escaped"] = 1
        logs.append(L10n.t("{name|은/는} 배틀에서 도망쳤다!", ["name": LocalStatusEffect.name(roamer, isPlayer: false, wild: true)]))
        return true
    }

    /// Teleport and Baton Pass mark their user's conditions, Roar and Whirlwind their target's.
    private static func leftField(_ conditions: [String: Int]) -> Bool {
        ["escaped", "baton-pass", "forced-out"].contains { conditions[$0] != nil }
    }

    /// The rest of the turn waits for a replacement. A U-turn user stays in view until it goes back on the switch.
    private static func pausesTurn(_ conditions: [String: Int]) -> Bool {
        leftField(conditions) || conditions["u-turn"] != nil
    }

    /// Attach animation only to the page actually announcing an executed move.
    /// Wake-up/ability pages before it retain the HP from before that action.
    private static func emitActionSteps(player: GamePokemon, opponent: GamePokemon,
        logs: [String], firstIndex: Int, actionStart: Int, announcements: [Int: (move: GameMove, variant: Int, playerActs: Bool)], animationAllowed: [Int: Bool], hitPlayback: [Int: [LocalBattleStep]], statChanges: [Int: LocalBattleStatChange], statusChanges: [Int: (isPlayer: Bool, status: BattleStatus)], hpChanges: [Int: HPChange], confusionChanges: [Int: LocalBattleConfusion], initialPlayerStatus: BattleStatus?, initialOpponentStatus: BattleStatus?,
        initialPlayerHP: Int, initialOpponentHP: Int, initialPlayerSubstitute:Bool?, initialOpponentSubstitute:Bool?, initialVanished: (player: Bool?, opponent: Bool?), leftField: (player: Bool, opponent: Bool), playerActs: Bool, gymID: String?,
        onStep: (LocalBattleStep) -> Void) {
        let playerStatusPage = statusChanges.keys.filter { statusChanges[$0]?.isPlayer == true }.min()
        let opponentStatusPage = statusChanges.keys.filter { statusChanges[$0]?.isPlayer == false }.min()
        // A charged user whose strike shows no animation (a miss, or it could not move) stays hidden until its action
        // ends, when ov12_0224E130 runs subscript_0287_VanishOff.
        let strikeAnimated = announcements.keys.max().map { animationAllowed[$0] ?? false } ?? false
        let staysHidden = !strikeAnimated && (playerActs ? initialVanished.player : initialVanished.opponent) == true
        for index in firstIndex..<logs.count {
            var displayedPlayer = player, displayedOpponent = opponent
            if staysHidden, index >= actionStart {
                if playerActs { displayedPlayer.battleVanished = true } else { displayedOpponent.battleVanished = true }
            }
            // A battler taken off the field (GameMove.takesUserOffField, takesTargetOffField) is not shown again from
            // its move's page on; the page itself shows it until the animation.
            if index >= (announcements.keys.max() ?? actionStart) {
                if leftField.player { displayedPlayer.battleVanished = true }
                if leftField.opponent { displayedOpponent.battleVanished = true }
            }
            if index < (announcements.keys.max() ?? actionStart) {
                displayedPlayer.hp = initialPlayerHP; displayedOpponent.hp = initialOpponentHP
                // The picture hides or shows with the move's animation, not on the pages before it.
                displayedPlayer.battleVanished = initialVanished.player; displayedOpponent.battleVanished = initialVanished.opponent
            }
            if let page = playerStatusPage, index < page { displayedPlayer.status = initialPlayerStatus }
            if let page = opponentStatusPage, index < page { displayedOpponent.status = initialOpponentStatus }
            let hpScrollStarts = index == (announcements.keys.max() ?? actionStart)
            if index >= (announcements.keys.max() ?? actionStart) {
                for side in [true, false] {
                    let changes = hpChanges.filter { $0.value.isPlayer == side }
                    let hp = changes.filter { $0.key > index }.min(by: { $0.key < $1.key })?.value.before
                        ?? changes.filter { $0.key <= index }.max(by: { $0.key < $1.key })?.value.after
                    if let hp {
                        if side { displayedPlayer.hp = hp } else { displayedOpponent.hp = hp }
                    }
                }
            }
            let change = hpChanges[index]
            let playerHPStart = change.map { $0.isPlayer ? $0.before : displayedPlayer.hp } ?? (hpScrollStarts ? initialPlayerHP : nil)
            let opponentHPStart = change.map { $0.isPlayer ? displayedOpponent.hp : $0.before } ?? (hpScrollStarts ? initialOpponentHP : nil)
            onStep(.init(player: displayedPlayer, opponent: displayedOpponent, message: logs[index], gymID: gymID,
                initialPlayerHP: playerHPStart,
                initialOpponentHP: opponentHPStart,
                move: announcements[index]?.move, playerActs: announcements[index]?.playerActs ?? playerActs,
                animationVariant: announcements[index]?.variant ?? 0, statChange: statChanges[index],initialPlayerSubstitute:announcements[index] == nil ? nil : initialPlayerSubstitute,initialOpponentSubstitute:announcements[index] == nil ? nil : initialOpponentSubstitute, playsMoveAnimation: announcements[index] == nil ? true : animationAllowed[index] ?? false, hitSteps: hitPlayback[index] ?? [], confusion: confusionChanges[index]))
        }
    }

    /// Turn-order speed: stat stage, paralysis, weather abilities and Tailwind.
    private static func speed(_ pet: GamePokemon, stages: [String: Int], conditions: [String: Int], weather: String?) -> Double {
        Double(pet.serverStats?.values.last ?? pet.progression.profile.level) * stage(stages["speed", default: 0]) * LocalAbilityEffects.statusSpeedMultiplier(pet)
            * LocalAbilityEffects.speedMultiplier(pet, weather: weather) * (conditions["tailwind"] == nil ? 1 : 2)
            * LocalHeldItems.speedMultiplier(pet, conditions)
    }

    private static func stage(_ value: Int) -> Double {
        let value = min(6, max(-6, value))
        return value >= 0 ? Double(2 + value) / 2 : 2 / Double(2 - value)
    }
    /// Marks a deferred end of turn: the value is 1 when the player resolves field effects first.
    static let deferredEndOfTurnKey = "deferred-end-turn"

    /// HGSS UpdateFieldCondition/UpdateMonCondition handle a faint, its EXP and the battle-over check before any
    /// end-of-turn effect. A knocked-out last opponent therefore skips them; with more trainer Pokémon left they wait
    /// until `finishDeferredEndOfTurn` runs after the EXP receipt.
    /// A knocked-out last player Pokémon ends the battle the same way (`TryFaintMon` runs before weather), so hail
    /// never hits the opponent after the player's party is out.
    private static func deferEndOfTurn(player: GamePokemon, opponent: GamePokemon, battle: BattleState, playerFirst: Bool, playerConditions: inout [String: Int]) -> Bool {
        if player.hp == 0, playerConditions["replacement-count"] == 0 { return true }
        guard opponent.hp == 0 else { return false }
        if battle.gym?.remainingOpponents.isEmpty == false { playerConditions[deferredEndOfTurnKey] = playerFirst ? 1 : 0 }
        return true
    }

    static func finishDeferredEndOfTurn(player: inout GamePokemon, battle: inout BattleState, onStep: (LocalBattleStep) -> Void) {
        guard let order = battle.playerConditions?.removeValue(forKey: deferredEndOfTurnKey) else { return }
        var random = LocalBattleRandom(state: battle.localRandomState ?? 0)
        var opponent = battle.wild, weather = battle.weather
        var playerConditions = battle.playerConditions ?? [:], opponentConditions = battle.opponentConditions ?? [:]
        let originalPlayerAbility = player.ability, originalOpponentAbility = opponent.ability
        player.ability = LocalAbilityEffects.copiedAbility(player, conditions: playerConditions)
        opponent.ability = LocalAbilityEffects.copiedAbility(opponent, conditions: opponentConditions)
        var logs: [String] = []
        var playerStages = battle.playerStages ?? [:], opponentStages = battle.opponentStages ?? [:]
        endOfTurn(player: &player, opponent: &opponent, playerConditions: &playerConditions, opponentConditions: &opponentConditions,
                  playerStages: &playerStages, opponentStages: &opponentStages, weather: &weather, random: &random,
                  playerFirst: order == 1, gymID: battle.gym?.gymId, logs: &logs, onStep: onStep)
        player.ability = originalPlayerAbility; opponent.ability = originalOpponentAbility
        player.temporaryBattleForm?.ability = originalPlayerAbility; opponent.temporaryBattleForm?.ability = originalOpponentAbility
        battle.weather = weather; battle.wild = opponent; battle.localRandomState = random.state
        battle.playerConditions = playerConditions; battle.opponentConditions = opponentConditions
        battle.playerStages = playerStages; battle.opponentStages = opponentStages
    }

    private static func endOfTurn(player: inout GamePokemon, opponent: inout GamePokemon, playerConditions: inout [String: Int], opponentConditions: inout [String: Int],
                                  playerStages: inout [String: Int], opponentStages: inout [String: Int], weather: inout BattleWeatherState?, random: inout LocalBattleRandom,
                                  playerFirst: Bool, gymID: String?, logs: inout [String], onStep: (LocalBattleStep) -> Void) {
        // UFC_STATE_WISH comes before the weather.
        for playerSide in playerFirst ? [true, false] : [false, true] {
            let start = logs.count, shownPlayer = player, shownOpponent = opponent
            guard let before = playerSide ? LocalAdvancedSupportEffects.wish(&player, conditions: &playerConditions, logs: &logs)
                : LocalAdvancedSupportEffects.wish(&opponent, conditions: &opponentConditions, logs: &logs) else { continue }
            onStep(.init(player: shownPlayer, opponent: shownOpponent, message: logs[start], gymID: gymID))
            for message in logs.dropFirst(start + 1) {
                onStep(.init(player: player, opponent: opponent, message: message, gymID: gymID,
                             initialPlayerHP: playerSide ? before : nil, initialOpponentHP: playerSide ? nil : before))
            }
        }
        // Field conditions (weather) resolve before per-battler conditions, as in the original UFC/UMC order.
        LocalMoveEffects.weatherResidual(player: &player, opponent: &opponent, weather: &weather, gymID: gymID, playerFirst: playerFirst, logs: &logs, onStep: onStep)
        let endStart = logs.count
        var endStatChanges: [Int: LocalBattleStatChange] = [:]
        LocalAbilityLifecycle.endTurn(&player, conditions: &playerConditions, stages: &playerStages, weather: LocalAbilityEffects.weather(weather, player, opponent), random: &random, logs: &logs) { endStatChanges[$0] = .init(isPlayer: true, stat: "speed", amount: 1) }
        LocalAbilityLifecycle.endTurn(&opponent, conditions: &opponentConditions, stages: &opponentStages, weather: LocalAbilityEffects.weather(weather, player, opponent), random: &random, logs: &logs) { endStatChanges[$0] = .init(isPlayer: false, stat: "speed", amount: 1) }
        for (index, message) in logs.enumerated().dropFirst(endStart) { onStep(.init(player: player, opponent: opponent, message: message, gymID: gymID, statChange: endStatChanges[index])) }
        // HGSS UpdateMonCondition: Leftovers before the status damage, the Orbs after it, then any berry that now applies.
        for playerSide in playerFirst ? [true, false] : [false, true] {
            let before = playerSide ? player.hp : opponent.hp
            let healed = playerSide ? LocalHeldItems.leftovers(&player, conditions: playerConditions, logs: &logs)
                : LocalHeldItems.leftovers(&opponent, conditions: opponentConditions, logs: &logs)
            if healed {
                onStep(.init(player: player, opponent: opponent, message: logs.last!, gymID: gymID,
                             initialPlayerHP: playerSide ? before : nil, initialOpponentHP: playerSide ? nil : before))
            }
        }
        residualSteps(player: &player, opponent: &opponent, playerConditions: &playerConditions, opponentConditions: &opponentConditions, weather: weather, random: &random, gymID: gymID, logs: &logs, onStep: onStep)
        let orbWeather = LocalAbilityEffects.weather(weather, player, opponent)
        for playerSide in playerFirst ? [true, false] : [false, true] {
            let status = playerSide ? LocalHeldItems.orb(&player, conditions: &playerConditions, weather: orbWeather, logs: &logs)
                : LocalHeldItems.orb(&opponent, conditions: &opponentConditions, weather: orbWeather, logs: &logs)
            if status != nil { onStep(.init(player: player, opponent: opponent, message: logs.last!, gymID: gymID)) }
        }
        let playerHP = player.hp, opponentHP = opponent.hp
        if LocalHeldItems.use(&player, conditions: &playerConditions, logs: &logs) {
            onStep(.init(player: player, opponent: opponent, message: logs.last!, gymID: gymID, initialPlayerHP: playerHP))
        }
        if LocalHeldItems.use(&opponent, conditions: &opponentConditions, logs: &logs) {
            onStep(.init(player: player, opponent: opponent, message: logs.last!, gymID: gymID, initialOpponentHP: opponentHP))
        }
        if let turns = playerConditions["trick-room"] {
            playerConditions["trick-room"] = turns > 1 ? turns - 1 : nil
            opponentConditions["trick-room"] = playerConditions["trick-room"]
            if turns == 1 {
                let line = L10n.t("뒤틀린 공간이 원래대로 돌아왔다!")
                logs.append(line)
                onStep(.init(player: player, opponent: opponent, message: line, gymID: gymID))
            }
        }
        LocalAdvancedDamageEffects.delayedDamage(player: &player, opponent: &opponent, playerConditions: &playerConditions, opponentConditions: &opponentConditions, playerStages: playerStages, opponentStages: opponentStages, weather: weather, random: &random, gymID: gymID, logs: &logs, onStep: onStep)
    }

    private static func residualSteps(player: inout GamePokemon, opponent: inout GamePokemon, playerConditions: inout [String: Int], opponentConditions: inout [String: Int], weather: BattleWeatherState?, random: inout LocalBattleRandom, gymID: String?, logs: inout [String], onStep: (LocalBattleStep) -> Void) {
        let activeWeather = LocalAbilityEffects.weather(weather,player,opponent)
        let uproar = playerConditions["uproar-turns"] != nil || opponentConditions["uproar-turns"] != nil
        var pages: [LocalResidualPage] = []
        for playerSide in [true, false] {
            let start = logs.count
            let before = (player: player.hp, opponent: opponent.hp)
            if playerSide { LocalMoveEffects.residual(&player, recipient: &opponent, conditions: &playerConditions, logs: &logs) { pages.append($0) } }
            else { LocalMoveEffects.residual(&opponent, recipient: &player, conditions: &opponentConditions, logs: &logs) { pages.append($0) } }
            // UMC_STATE_RAMPAGE follows the binding damage and precedes the Disable/Encore countdowns.
            let fatigued = playerSide ? LocalAdvancedDamageEffects.endRampage(player, conditions: &playerConditions, random: &random, logs: &logs)
                : LocalAdvancedDamageEffects.endRampage(opponent, conditions: &opponentConditions, random: &random, logs: &logs)
            let fatigueLine = fatigued ? logs.count - 1 : nil
            if playerSide {
                LocalAdvancedControlEffects.endTurn(&player,conditions:&playerConditions,random:&random,logs:&logs,weather:activeWeather,uproar:uproar) { pages.append($0) }
                LocalAdvancedSupportEffects.endTurn(&playerConditions)
            } else {
                LocalAdvancedControlEffects.endTurn(&opponent,conditions:&opponentConditions,random:&random,logs:&logs,weather:activeWeather,uproar:uproar) { pages.append($0) }
                LocalAdvancedSupportEffects.endTurn(&opponentConditions)
            }
            // Every page shows the HPs around its own effect; the residual ones also play their original animation.
            var shown = (pet: playerSide ? before.player : before.opponent, recipient: playerSide ? before.opponent : before.player)
            for (offset, message) in logs.dropFirst(start).enumerated() {
                let index = start + offset
                var shownPlayer = player, shownOpponent = opponent
                var residual: LocalBattleResidualFeedback?
                var initialPlayerHP: Int?, initialOpponentHP: Int?
                if let page = pages.first(where: { $0.log == index }) {
                    residual = .init(battleAnimationID: page.battleAnimationID, isPlayer: playerSide, order: page.order)
                    // Curse/Nightmare only touch their own battler; keep the recipient's shown HP.
                    let recipientBefore = page.order == .drainBeforeMessage ? page.before.recipient : shown.recipient
                    let recipientAfter = page.order == .drainBeforeMessage ? page.after.recipient : shown.recipient
                    initialPlayerHP = playerSide ? page.before.pet : recipientBefore
                    initialOpponentHP = playerSide ? recipientBefore : page.before.pet
                    shown = (page.after.pet, recipientAfter)
                }
                if offset < logs.count - start - 1 || residual != nil {
                    shownPlayer.hp = playerSide ? shown.pet : shown.recipient
                    shownOpponent.hp = playerSide ? shown.recipient : shown.pet
                }
                onStep(.init(player: shownPlayer, opponent: shownOpponent, message: message, gymID: gymID,
                             initialPlayerHP: initialPlayerHP, initialOpponentHP: initialOpponentHP,
                             confusion: index == fatigueLine ? .init(isPlayer: playerSide, phase: .inflicted) : nil, residual: residual))
            }
            pages.removeAll()
        }
    }
    private static func attack(_ user: inout GamePokemon, target: inout GamePokemon, slot: Int?, ownStages: inout [String: Int], targetStages: inout [String: Int], ownConditions: inout [String: Int], targetConditions: inout [String: Int], weather: inout BattleWeatherState?, random: inout LocalBattleRandom, logs: inout [String], onMoveAnnouncement: (GameMove, Int, Int, Bool) -> Void = { _, _, _, _ in }, onMoveAnimation: (Int, Bool) -> Void = { _, _ in }, onMoveHits: (Int, [LocalBattleStep]) -> Void = { _, _ in }, playerActs: Bool = true, canEscape: Bool = true, isLink: Bool, onStatChange: (Int, LocalBattleStatChange) -> Void = { _, _ in }, onStatusChange: (Int, Bool, BattleStatus) -> Void = { _, _, _ in }, onHPChange: (Int, HPChange) -> Void = { _, _ in }, onConfusion: (Int, LocalBattleConfusion) -> Void = { _, _ in }, calledMove: GameMove? = nil, calledDepth: Int = 0) {
        user.ability = LocalAbilityEffects.copiedAbility(user,conditions:ownConditions)
        let name = LocalStatusEffect.name(user, isPlayer: playerActs, wild: canEscape)
        let targetName = LocalStatusEffect.name(target, isPlayer: !playerActs, wild: canEscape)
        let initialOwnStages = ownStages, initialTargetStages = targetStages
        var announcedTargetChanges: [String: Int] = [:]
        var executedMove: GameMove?
        var successfulHit = false
        var noEffect = false
        var forwarded = false
        var attemptedMoveIndex: Int?
        var moveAnimationAllowed = false
        var hitSteps: [LocalBattleStep] = []
        var dealtDamage = 0
        defer {
            if let change = LocalHeldItems.afterMove(&user, conditions: ownConditions, damageDealt: dealtDamage,
                                                     damaging: executedMove.map { $0.damageClass != "status" } ?? false, logs: &logs) {
                onHPChange(logs.count - 1, .init(isPlayer: playerActs, before: change.before, after: change.after))
            }
            let targetHP = target.hp, userHP = user.hp
            if LocalHeldItems.use(&target, conditions: &targetConditions, stages: &targetStages, logs: &logs) {
                onHPChange(logs.count - 1, .init(isPlayer: !playerActs, before: targetHP, after: target.hp))
            }
            if LocalHeldItems.use(&user, conditions: &ownConditions, stages: &ownStages, logs: &logs) {
                onHPChange(logs.count - 1, .init(isPlayer: playerActs, before: userHP, after: user.hp))
            }
            // A Choice lock ends once the item is gone (Trick, Knock Off, Thief).
            if !LocalHeldItems.choiceItems.contains(LocalHeldItems.active(user, ownConditions) ?? "") { ownConditions.removeValue(forKey: "choice-move") }
            if !LocalHeldItems.choiceItems.contains(LocalHeldItems.active(target, targetConditions) ?? "") { targetConditions.removeValue(forKey: "choice-move") }
        }
        defer {
            for ownSide in forwarded ? [] : [true, false] {
                let before = ownSide ? initialOwnStages : initialTargetStages
                let after = ownSide ? ownStages : targetStages
                for stat in LocalBattleStatChange.stats {
                    let delta = after[stat, default: 0] - before[stat, default: 0] - (ownSide ? 0 : announcedTargetChanges[stat, default: 0])
                    guard delta != 0 else { continue }
                    if executedMove?.damageClass == "status" { moveAnimationAllowed = true }
                    let change = LocalBattleStatChange(isPlayer: ownSide ? playerActs : !playerActs, stat: stat, amount: delta)
                    let displayName = PokemonDisplayName.name(of: ownSide ? user : target)
                    onStatChange(logs.count, change)
                    logs.append(change.message(pokemon: displayName))
                }
            }
            if let executedMove { LocalAdvancedDamageEffects.finish(move: executedMove, successful: successfulHit, noEffect: noEffect, user: user, own: &ownConditions, random: &random, logs: &logs) }
            if let attemptedMoveIndex {
                onMoveAnimation(attemptedMoveIndex, moveAnimationAllowed)
                if !hitSteps.isEmpty { onMoveHits(attemptedMoveIndex, hitSteps) }
            }
        }
        let activeWeather = LocalAbilityEffects.weather(weather, user, target)
        let initialUserStatus = user.status, initialTargetStatus = target.status
        defer {
            if initialUserStatus == nil, user.ability?.identifier == "synchronize", let status = user.status,
               [.burn, .poison, .paralysis].contains(status), LocalAbilityLifecycle.canInflict(status, on: target, ability: target.ability?.identifier, weather: activeWeather) {
                target.status = status; onStatusChange(logs.count, !playerActs, status); logs.append(L10n.t("싱크로로 상태 이상이 옮겨졌다!"))
            }
            if initialTargetStatus == nil, target.ability?.identifier == "synchronize", let status = target.status,
               [.burn, .poison, .paralysis].contains(status), LocalAbilityLifecycle.canInflict(status, on: user, ability: user.ability?.identifier, weather: activeWeather) {
                user.status = status; onStatusChange(logs.count, playerActs, status); logs.append(L10n.t("싱크로로 상태 이상이 옮겨졌다!"))
            }
        }
        if (ownConditions["uproar-turns"] != nil || targetConditions["uproar-turns"] != nil), user.ability?.identifier != "soundproof", user.status == .sleep { user.status = nil; ownConditions.removeValue(forKey: "sleep") }
        let plannedSlot = ownConditions["locked-slot"] ?? ownConditions["charging-slot"].map { $0 - 1 } ?? slot
        let sleepingMove = plannedSlot.map { user.moves.indices.contains($0) && [173, 214].contains(user.moves[$0].moveId ?? 0) } ?? false
        // Flame Wheel, Sacred Fire (THAW_AND_BURN_HIT) and Flare Blitz (RECOIL_BURN_HIT) thaw their frozen user.
        let thawingMove = plannedSlot.flatMap { slot in
            user.moves.indices.contains(slot) && [172, 221, 394].contains(user.moves[slot].moveId ?? 0) ? user.moves[slot] : nil
        }
        let beforeActionHP = user.hp
        let flinching = ownConditions["flinch"] != nil && ownConditions["recharge"] == nil
        let canAct = calledMove != nil || LocalMoveEffects.canAct(&user, conditions: &ownConditions, random: &random, logs: &logs, sleepingMove: sleepingMove, thawingMove: thawingMove,
            onConfusion: { onConfusion($0, .init(isPlayer: playerActs, phase: .active)) })
        if user.hp != beforeActionHP {
            onHPChange(logs.count - 1, .init(isPlayer: playerActs, before: beforeActionHP, after: user.hp))
            onConfusion(logs.count - 1, .init(isPlayer: playerActs, phase: .selfHit))
        }
        guard canAct else {
            // subscript_0015_Flinched: Steadfast raises Speed after the flinch message.
            if flinching, user.ability?.identifier == "steadfast", ownStages["speed", default: 0] < 6 {
                ownStages["speed"] = ownStages["speed", default: 0] + 1
                onStatChange(logs.count, .init(isPlayer: playerActs, stat: "speed", amount: 1))
                logs.append(LocalAbilityLifecycle.abilityRaised(user, ability: "steadfast", stat: "speed"))
            }
            LocalAdvancedDamageEffects.interrupt(&ownConditions, keepsRampage: user.status == .freeze)
            ownConditions.removeValue(forKey: "charging-slot"); ownConditions.removeValue(forKey: "charging-move")
            // A charged Pokémon that cannot strike shows again at once (subscript_0287_VanishOff).
            user.battleVanished = nil
            ownConditions["protection-streak"] = 0
            return
        }
        if initialUserStatus == .sleep, user.status == nil {
            logs.append(L10n.t("{name|은/는} 잠에서 깨어났다!", ["name": name]))
        }
        let move: GameMove
        let chargingSlot = ownConditions["charging-slot"].map { $0 - 1 }
        let lockedSlot = ownConditions["locked-slot"]
        let selectedSlot = calledMove == nil ? (lockedSlot ?? chargingSlot ?? slot) : nil
        let isStruggle = selectedSlot == nil && calledMove == nil
        if let calledMove { move = calledMove }
        else if let selectedSlot, user.moves.indices.contains(selectedSlot) {
            if LocalAdvancedControlEffects.blocked(user.moves[selectedSlot], own:ownConditions, other:targetConditions, opponent:target) {
                LocalAdvancedDamageEffects.interrupt(&ownConditions)
                logs.append(L10n.t("이 기술은 지금 사용할 수 없다!")); return
            }
            move = user.moves[selectedSlot]
            if chargingSlot == nil && lockedSlot == nil { user.moves[selectedSlot].pp = max(0, user.moves[selectedSlot].pp - LocalAbilityEffects.ppCost(move, target: target)) }
        } else { move = GameMove(name: "Struggle", power: 50, pp: 1, maxPP: 1) }
        if calledMove == nil, !isStruggle, ownConditions["choice-move"] == nil,
           LocalHeldItems.choiceItems.contains(LocalHeldItems.active(user, ownConditions) ?? "") { ownConditions["choice-move"] = move.moveId }
        ownConditions.removeValue(forKey:"destiny-bond")
        ownConditions.removeValue(forKey:"grudge")
        let lockedOn = ownConditions.removeValue(forKey:"lock-on") != nil
        let rule = LocalBattleCatalog.battle.moves.first { $0.id == move.moveId }
        logs.append(L10n.t("{name}의 {move}!", ["name": name, "move": MoveDisplayName.name(for: move)]))
        let presentedMove = isStruggle
            ? GameMove(name: "Struggle", power: 50, pp: 1, maxPP: 1, moveId: 165, type: "normal", damageClass: "physical") : move
        let moveAnnouncementIndex = logs.count - 1
        attemptedMoveIndex = moveAnnouncementIndex
        onMoveAnnouncement(presentedMove, moveAnnouncementIndex, chargingSlot == nil ? 0 : 1, playerActs)
        let handler = rule?.handler ?? "struggle"
        let advancedFailure = LocalAdvancedDamageEffects.failure(move: move, user: user, own: ownConditions, other: targetConditions)
        LocalAdvancedDamageEffects.begin(move: move, slot: selectedSlot, own: &ownConditions, random: &random)
        executedMove = move
        if advancedFailure { logs.append(L10n.t("그러나 실패했다!")); return }
        // Bide (effect_script_0026, subscript_0035_BideStart/0036_BideEnd, battle_controller_player.c case 14): the
        // first turn locks the move and empties the store; the next turn stores ("storing energy", no move line);
        // the third releases twice the damage taken since the start, or fails with none.
        var bideDamage: Int?
        // App choice: a Bide called by another move has no move slot to lock, so it fails.
        if move.moveId == 117, calledMove != nil { logs.append(L10n.t("그러나 실패했다!")); return }
        if move.moveId == 117 {
            guard let turns = ownConditions["bide-turns"] else {
                moveAnimationAllowed = true
                ownConditions["bide-turns"] = 2; ownConditions["bide-damage"] = 0
                ownConditions["locked-slot"] = selectedSlot; ownConditions["locked-move"] = 117
                return
            }
            if turns > 1 {
                ownConditions["bide-turns"] = turns - 1
                logs[moveAnnouncementIndex] = L10n.t("{name|은/는} 참고 있다!", ["name": name])
                return
            }
            let stored = ownConditions["bide-damage", default: 0]
            for key in ["bide-turns", "bide-damage", "locked-slot", "locked-move"] { ownConditions.removeValue(forKey: key) }
            logs[moveAnnouncementIndex] = L10n.t("{name|은/는} 참았던 에너지를 방출했다!", ["name": name])
            if stored == 0 { logs.append(L10n.t("그러나 실패했다!")); return }
            bideDamage = stored * 2
        }
        if handler == "trick-room" {
            let turns: Int? = ownConditions["trick-room"] == nil ? 5 : nil
            ownConditions["trick-room"] = turns
            targetConditions["trick-room"] = turns
            moveAnimationAllowed = true
            logs.append(turns == nil ? L10n.t("뒤틀린 공간이 원래대로 돌아왔다!") : L10n.t("공간이 뒤틀렸다!"))
            return
        }
        if [118,119,214,382,383].contains(move.moveId ?? 0) {
            let chosen = LocalAdvancedControlEffects.calledMove(id:move.moveId ?? 0,user:user,target:target,own:ownConditions,other:targetConditions,random:&random)
                ?? LocalAdvancedSupportEffects.calledMove(id:move.moveId ?? 0,user:user,own:ownConditions,other:targetConditions)
            guard calledDepth < 4, var chosen else { logs.append(L10n.t("그러나 실패했다!")); return }
            moveAnimationAllowed = true
            if move.moveId == 382 { chosen = GameMove(name:chosen.name,power:chosen.power * 3 / 2,pp:chosen.pp,maxPP:chosen.maxPP,moveId:chosen.moveId,type:chosen.type,damageClass:chosen.damageClass) }
            forwarded = true
            attack(&user,target:&target,slot:nil,ownStages:&ownStages,targetStages:&targetStages,ownConditions:&ownConditions,targetConditions:&targetConditions,weather:&weather,random:&random,logs:&logs,onMoveAnnouncement:onMoveAnnouncement,onMoveAnimation:onMoveAnimation,onMoveHits:onMoveHits,playerActs:playerActs,canEscape:canEscape,isLink:isLink,onStatChange:onStatChange,onStatusChange:onStatusChange,onHPChange:onHPChange,onConfusion:onConfusion,calledMove:chosen,calledDepth:calledDepth + 1)
            return
        }

        let targetAbility = user.ability?.identifier == "mold-breaker" ? nil : LocalAbilityEffects.copiedAbility(target,conditions:targetConditions)?.identifier
        let blocksSecondary = targetAbility == "shield-dust" && move.damageClass != "status"
        if LocalBattleMoveFlags.mirrorable(move.moveId ?? 0) { targetConditions["mirror-move"] = move.moveId }
        if calledDepth < 4, targetConditions["magic-coat"] != nil, LocalBattleMoveFlags.reflectable(move.moveId ?? 0) {
            logs.append(L10n.t("{name}의 {move|은/는}\n매직코트로 되받아쳐졌다!", ["name": name, "move": MoveDisplayName.name(for: move)]))
            forwarded = true
            attack(&target,target:&user,slot:nil,ownStages:&targetStages,targetStages:&ownStages,ownConditions:&targetConditions,targetConditions:&ownConditions,weather:&weather,random:&random,logs:&logs,onMoveAnnouncement:onMoveAnnouncement,onMoveAnimation:onMoveAnimation,onMoveHits:onMoveHits,playerActs:!playerActs,canEscape:canEscape,isLink:isLink,onStatChange:onStatChange,onStatusChange:onStatusChange,onHPChange:onHPChange,onConfusion:onConfusion,calledMove:move,calledDepth:calledDepth + 1)
            return
        }
        // HGSS sSoundMoves leaves out Heal Bell and Howl, which only affect the user's side.
        if targetAbility == "soundproof", LocalBattleCatalog.abilities.soundMoves.contains(move.moveId ?? -1), ![215, 336].contains(move.moveId ?? -1) {
            logs.append(L10n.t("{targetName}의 방음 때문에\n{move|은/는} 통하지 않는다!", ["targetName": targetName, "move": MoveDisplayName.name(for: move)])); return
        }
        if handler == "escape" {
            if !canEscape || heldInBattle(user, by: target, conditions: ownConditions) { logs.append(L10n.t("그러나 실패했다!")) }
            else { moveAnimationAllowed = true; ownConditions["escaped"] = 1; logs.append(L10n.t("{name|은/는} 배틀에서 도망쳤다!", ["name": name])) }
            return
        }
        if !["protect", "endure"].contains(handler) { ownConditions["protection-streak"] = 0 }
        let selfEffect = [54,118,164,174,187,191,194,195,214,215,219,226,229,286,288,390,144,160,176,266,270,272,277,278,293,300,312,346,355,356,361,366,367,381,383,393].contains(move.moveId ?? 0) || rule?.selfStats == true || ["heal", "rest", "reset-stages", "splash", "light-screen", "reflect", "focus-energy", "protect", "endure", "ingrain", "aqua-ring", "refresh", "stockpile", "swallow", "charge"].contains(handler)
        if move.moveId == 364 { targetConditions.removeValue(forKey: "protect"); targetConditions.removeValue(forKey: "endure") }
        var crashMiss = false
        if handler == "self-faint" {
            if user.ability?.identifier == "damp" || targetAbility == "damp" { logs.append(L10n.t("습기 때문에 기술을 사용할 수 없다!")); return }
            moveAnimationAllowed = true // HGSS self-destruct animates before accuracy/protection.
            user.hp = 0
        }
        if LocalBattleMoveFlags.affectedByProtect(move.moveId ?? 165), targetConditions["protect"] != nil {
            logs.append(L10n.t("{name|은/는} 공격으로부터 몸을 지켰다!", ["name": targetName]))
            if [26, 136].contains(move.moveId ?? 0) { crashMiss = true } else { return }
        }
        if handler == "dream-eater", target.status != .sleep { logs.append(L10n.t("그러나 실패했다!")); return }
        if handler == "spit-up", ownConditions["stockpile", default: 0] == 0 { logs.append(L10n.t("그러나 실패했다!")); return }
        if ["rain", "sun", "sandstorm", "hail"].contains(handler) {
            if weather?.kind == handler {
                logs.append(L10n.t("그러나 실패했다!"))
            } else {
                let rock = ["rain": "damp-rock", "sun": "heat-rock", "sandstorm": "smooth-rock", "hail": "icy-rock"][handler]
                let extended = user.heldItem == rock && user.ability?.identifier != "klutz" && ownConditions["embargo"] == nil
                moveAnimationAllowed = true
                weather = BattleWeatherState(kind: handler, remainingTurns: extended ? 8 : 5)
                logs.append(WeatherDialogue.starts(handler))
            }
            return
        }
        if handler == "two-turn", chargingSlot == nil, !(move.moveId == 76 && activeWeather == "sun"), let selectedSlot {
            moveAnimationAllowed = true
            if move.moveId == 130 { ownStages["defense"] = min(6, ownStages["defense", default: 0] + 1) }
            logs.append(LocalBattleMoveFlags.chargeMessage(moveID: move.moveId ?? 0, name: name))
            if !LocalHeldItems.skipsCharge(&user, conditions: &ownConditions, logs: &logs) {
                // The charge turn sets BATTLE_STATUS_NO_ATTACK_MESSAGE: the animation plays with no "used" line.
                logs[moveAnnouncementIndex] = ""
                ownConditions["charging-slot"] = selectedSlot + 1
                ownConditions["charging-move"] = move.moveId
                if move.isSemiInvulnerableCharge { user.battleVanished = true }
                return
            }
        }
        ownConditions.removeValue(forKey: "charging-slot"); ownConditions.removeValue(forKey: "charging-move")
        user.battleVanished = nil
        if !selfEffect, user.ability?.identifier != "no-guard", targetAbility != "no-guard", let charging = targetConditions["charging-move"] {
            let canHit = charging == 91 ? [89, 222].contains(move.moveId ?? -1)
                : charging == 291 ? [57, 250].contains(move.moveId ?? -1)
                : [19, 340].contains(charging) ? [16, 87, 239, 327].contains(move.moveId ?? -1) : true
            if !canHit { logs.append(L10n.t("{name}의 공격은 빗나갔다!", ["name": name])); return }
        }
        func effectiveSpeed(_ pet: GamePokemon, _ stages: [String: Int]) -> Int {
            max(1, Int(Double(pet.serverStats?.values.last ?? pet.progression.profile.level) * stage(stages["speed", default: 0]) * LocalAbilityEffects.statusSpeedMultiplier(pet) * LocalAbilityEffects.speedMultiplier(pet, weather: activeWeather)
                * LocalHeldItems.speedMultiplier(pet, pet.id == user.id ? ownConditions : targetConditions)))
        }
        let advancedPower = LocalAdvancedDamageEffects.power(move: move, user: user, target: target, own: ownConditions, other: targetConditions, ownSpeed: effectiveSpeed(user, ownStages), targetSpeed: effectiveSpeed(target, targetStages), weather: activeWeather, random: &random, logs: &logs)
        if move.moveId == 222 {
            let animatedMove = GameMove(name: presentedMove.name, power: advancedPower, pp: presentedMove.pp, maxPP: presentedMove.maxPP, moveId: presentedMove.moveId, type: presentedMove.type, damageClass: presentedMove.damageClass)
            onMoveAnnouncement(animatedMove, moveAnnouncementIndex, chargingSlot == nil ? 0 : 1, playerActs)
        }
        let resolvedType = LocalAdvancedDamageEffects.type(move: move, user: user, weather: activeWeather)
        let launchedItem = [363, 374].contains(move.moveId ?? 0) ? LocalAdvancedDamageEffects.item(user.heldItem) : nil
        if let launchedItem { ownConditions["recycle-item"] = launchedItem.id; user.heldItem = nil }
        let identified = targetConditions["foresight"] != nil || targetConditions["miracle-eye"] != nil
        let evasion = identified ? min(0,targetStages["evasion",default:0]) : targetStages["evasion",default:0]
        let accuracyStage = max(-6,min(6,ownStages["accuracy",default:0] - evasion))
        let stageAccuracy = accuracyStage >= 0 ? Double(3 + accuracyStage) / 3 : 3 / Double(3 - accuracyStage)
        let micle = rule?.accuracy == nil || ownConditions.removeValue(forKey:"micle-berry") == nil ? 1.0 : 1.2
        let accuracyMultiplier = stageAccuracy * micle * (ownConditions["gravity"] == nil ? 1 : 5.0 / 3)
            * LocalHeldItems.accuracyMultiplier(target: target, targetConditions)
        let weatherHits = move.moveId == 87 && activeWeather == "rain" || move.moveId == 59 && activeWeather == "hail"
        let accuracy: Int? = handler == "ohko" ? 30 + user.progression.profile.level - target.progression.profile.level : move.moveId == 87 && activeWeather == "sun" ? 50 : rule?.accuracy
        func rollsMiss() -> Bool {
            guard move.moveId != 248, !lockedOn, user.ability?.identifier != "no-guard", targetAbility != "no-guard", !weatherHits, let accuracy else { return false }
            return Double(random.next(100)) >= Double(accuracy) * accuracyMultiplier * (user.ability?.identifier == "compound-eyes" ? 1.3 : 1) * (targetAbility == "sand-veil" && activeWeather == "sandstorm" ? 0.8 : 1) * (targetAbility == "snow-cloak" && activeWeather == "hail" ? 0.8 : 1)
                * (user.ability?.identifier == "hustle" && move.damageClass == "physical" ? 0.8 : 1) * (targetAbility == "tangled-feet" && targetConditions["confusion"] != nil ? 0.5 : 1)
        }
        if rollsMiss() {
            if handler == "spit-up" { LocalMoveEffects.clearStockpile(conditions: &ownConditions, stages: &ownStages) }
            logs.append(L10n.t("{name}의 공격은 빗나갔다!", ["name": name]))
            if [26, 136].contains(move.moveId ?? 0) { crashMiss = true } else { return }
        }
        if move.moveId == 280 { targetConditions.removeValue(forKey: "light-screen"); targetConditions.removeValue(forKey: "reflect") }
        // BtlCmd_Present after the hit check; the heal (subscript_0112_PresentHeal → 0111_RecoverHp) ignores type immunity.
        var presentPower: Int?
        if move.moveId == 217 {
            presentPower = LocalAdvancedDamageEffects.presentPower(random.next(256))
            if presentPower == nil {
                if targetConditions["heal-block"] != nil {
                    logs.append(L10n.t("{name|은/는} 회복봉인 때문에\n회복할 수 없다!", ["name": targetName]))
                } else if target.hp >= target.maxHP {
                    logs.append(L10n.t("{name}의 HP가 가득하다!", ["name": targetName]))
                } else {
                    moveAnimationAllowed = true
                    let before = target.hp
                    target.hp = min(target.maxHP, target.hp + max(1, target.maxHP / 4))
                    onHPChange(logs.count, .init(isPlayer: !playerActs, before: before, after: target.hp))
                    logs.append(L10n.t("{name}의 HP가 회복되었다!", ["name": targetName]))
                }
                return
            }
        }
        if let id = move.moveId {
            if handler != "ailment", !selfEffect, targetConditions["substitute-hp"] != nil, move.damageClass == "status" {
                logs.append(L10n.t("분신이 공격을 막았다!")); return
            }
            if id == 445, targetConditions["mist"] != nil { logs.append(L10n.t("그러나 실패했다!")); return }
            if id == 375 {
                // BtlCmd_TryPyschoShift, then subscript_0118_PsychoShift gives the user's status through the usual status checks.
                guard target.status == nil, let status = user.status else { logs.append(L10n.t("그러나 실패했다!")); return }
                if let rejection = LocalStatusEffect.rejection(status.rawValue, target: target, ability: targetAbility,
                    conditions: targetConditions, own: ownConditions, weather: activeWeather, name: targetName) {
                    logs.append(rejection); return
                }
                let toxic = status == .poison && ownConditions["toxic"] != nil
                moveAnimationAllowed = true
                target.status = status
                if status == .sleep { targetConditions["sleep"] = 2 + random.next(4) }
                if toxic { targetConditions["toxic"] = 1 }
                onStatusChange(logs.count, !playerActs, status)
                logs.append(LocalStatusEffect.inflicted(status.rawValue, name: targetName, toxic: toxic))
                user.status = nil
                for key in ["sleep", "toxic"] { ownConditions.removeValue(forKey: key) }
                return
            }
            var helperFailed = false
            if LocalAdvancedControlEffects.apply(id:id,user:&user,target:&target,own:&ownConditions,other:&targetConditions,ownStages:&ownStages,otherStages:&targetStages,random:&random,logs:&logs,trainerBattle:!canEscape,names:(name,targetName),onFailure:{ helperFailed = true }) { moveAnimationAllowed = !helperFailed; return }
            if LocalAdvancedSupportEffects.apply(id:id,user:&user,target:&target,own:&ownConditions,other:&targetConditions,ownStages:&ownStages,otherStages:&targetStages,random:&random,logs:&logs,canReplace:ownConditions["replacement-count",default:0] > 0,canSwapItems:playerActs || isLink,names:(name,targetName),onFailure:{ helperFailed = true }) { moveAnimationAllowed = !helperFailed; return }
        }
        var localEffectFailed = false
        if let rule, LocalMoveEffects.apply(rule, user: &user, target: &target, own: &ownConditions, other: &targetConditions,
                                            ownStages: &ownStages, otherStages: &targetStages, random: &random, logs: &logs, names: (name, targetName), onFailure: { localEffectFailed = true }) {
            moveAnimationAllowed = !localEffectFailed
            if ["copy-stages", "swap-offense", "swap-defense"].contains(handler) { moveAnimationAllowed = ownStages != initialOwnStages || targetStages != initialTargetStages }
            return
        }
        if handler == "rest", LocalAbilityEffects.prevents(.sleep, ability: user.ability?.identifier) || user.ability?.identifier == "leaf-guard" && activeWeather == "sun" { logs.append(L10n.t("그러나 실패했다!")); return }
        if handler == "rest" {
            guard user.hp < user.maxHP, user.status != .sleep,
                  user.ability?.identifier == "soundproof" || ownConditions["uproar-turns"] == nil && targetConditions["uproar-turns"] == nil else { logs.append(L10n.t("그러나 실패했다!")); return }
            moveAnimationAllowed = true
            user.hp = user.maxHP; user.status = .sleep; ownConditions["sleep"] = 3; ownConditions.removeValue(forKey: "toxic"); return
        }
        if handler == "heal" {
            guard user.hp < user.maxHP else { logs.append(L10n.t("{name}의 HP가 가득하다!", ["name": name])); return }
            moveAnimationAllowed = true
            let amount = [234, 235, 236].contains(move.moveId ?? -1) ? (activeWeather == "sun" ? user.maxHP * 2 / 3 : activeWeather == nil ? user.maxHP / 2 : user.maxHP / 4) : user.maxHP * (rule?.healing ?? 50) / 100
            user.hp = min(user.maxHP, user.hp + max(1, amount)); return
        }
        if handler == "reset-stages" { moveAnimationAllowed = true; ownStages = [:]; targetStages = [:]; return }
        if handler == "splash" { moveAnimationAllowed = true; logs.append(L10n.t("그러나 아무 일도 일어나지 않았다!")); return }
        let type = resolvedType
        // HGSS ov12 absorb check → subscript_0178_ResoreHpAbility: Water Absorb and Dry Skin take damaging Water
        // moves only; at full HP the ability makes the move useless (msg_0197 635-640).
        if LocalAbilityEffects.absorbs(type, ability: targetAbility), type != "water" || move.power > 0 {
            let ability = LocalStatusEffect.abilityName(targetAbility ?? "")
            if target.hp >= target.maxHP {
                logs.append(L10n.t("{name}의 {ability|으로/로} {move|은/는} 효과가 없었다!",
                                   ["name": targetName, "ability": ability, "move": MoveDisplayName.name(for: move)]))
            } else {
                target.hp = min(target.maxHP, target.hp + max(1, target.maxHP / 4))
                logs.append(L10n.t("{name|은/는} {ability|으로/로} HP를 회복했다!", ["name": targetName, "ability": ability]))
            }
            return
        }
        if move.damageClass != "status", type == "ground", LocalAbilityEffects.avoidsGround(target, ability: targetAbility, conditions: targetConditions) {
            logs.append(L10n.t("{name}의 {ability|으로/로} {move|은/는} 효과가 없게 되었다!", ["name": targetName, "ability": LocalStatusEffect.abilityName(targetAbility ?? ""), "move": MoveDisplayName.name(for: move)])); return
        }
        if type == "fire" && targetAbility == "flash-fire" {
            targetStages["flash-fire"] = 1
            logs.append(L10n.t("{name}의 타오르는불꽃으로\n불꽃 타입 기술의 위력이 올라갔다!", ["name": targetName])); return
        }
        let futureSight = move.moveId == 248
        let ignoresTypeChart = move.damageClass == "status" && move.moveId != 86
        // Beat Up sets its damage itself with BATTLE_STATUS_IGNORE_TYPE_IMMUNITY: no type chart (BtlCmd_BeatUp).
        let effectiveness = isStruggle || futureSight || ignoresTypeChart || move.moveId == 251 ? 1 : LocalAbilityEffects.effectiveness(type:type,user:user,target:target,userConditions:ownConditions,targetConditions:targetConditions)
        if handler == "ailment", let ailment = rule?.ailment {
            if effectiveness == 0 { logs.append(LocalStatusEffect.unaffected(targetName)); return }
            if let rejection = LocalStatusEffect.rejection(ailment, target: target, ability: targetAbility,
                conditions: targetConditions, own: ownConditions, weather: activeWeather, name: targetName) {
                logs.append(rejection); return
            }
            moveAnimationAllowed = true
            if ailment == "confusion" {
                targetConditions["confusion"] = 2 + random.next(4)
                onConfusion(logs.count, .init(isPlayer: !playerActs, phase: .inflicted))
            }
            else if let status = BattleStatus(rawValue: ailment) {
                target.status = status
                if status == .sleep { targetConditions["sleep"] = 2 + random.next(4) }
                if rule?.effectId == 34 || rule?.effectId == 203 { targetConditions["toxic"] = 1 }
                onStatusChange(logs.count, !playerActs, status)
            }
            logs.append(LocalStatusEffect.inflicted(ailment, name: targetName, toxic: rule?.effectId == 34 || rule?.effectId == 203))
            return
        }
        if handler == "ohko" {
            guard user.progression.profile.level >= target.progression.profile.level, targetAbility != "sturdy", effectiveness > 0 else { logs.append(L10n.t("효과가 없다!")); return }
            moveAnimationAllowed = true
            if targetConditions.removeValue(forKey:"substitute-hp") != nil { target.battleSubstitute = false; logs.append(L10n.t("{name}의 분신이 사라졌다!", ["name": targetName])); return }
            let heldOn = targetConditions["endure"] == nil ? LocalHeldItems.endure(&target, conditions: &targetConditions, damage: target.hp, random: &random) : nil
            if targetConditions["endure"] == nil && heldOn == nil { target.hp = 0 } else { target.hp = min(1, target.hp) }
            logs.append(L10n.t("일격필살!"))
            if let heldOn { logs.append(LocalHeldItems.endureMessage(target, item: heldOn)) }
            return
        }
        let multiHit = LocalMultiHit(handler: handler, effectId: rule?.effectId)
        let isMultiHit = multiHit != nil
        let beatUp = multiHit == .beatUp ? LocalMultiHit.beatUpParty(user: user, conditions: ownConditions) : []
        var beatUpCritical: Double?
        let hitCount: Int
        switch effectiveness > 0 ? multiHit : nil {
        case .twice: hitCount = 2
        case .twoToFive: hitCount = user.ability?.identifier == "skill-link" ? 5 : [2, 2, 2, 3, 3, 3, 4, 5][random.next(8)]
        case .tripleKick: hitCount = 3
        case .beatUp: hitCount = beatUp.count
        case nil: hitCount = 1
        }
        // HGSS shows the type-effectiveness line once, after the last hit that landed, and then
        // "Hit N time(s)!" (msg_0197_00046) with the hits actually made, also when a faint or
        // the attacker falling asleep cut the sequence short.
        defer {
            // Beat Up sets BATTLE_STATUS_MULTI_HIT_IGNORE_MESSAGE.
            if isMultiHit, multiHit != .beatUp, !hitSteps.isEmpty {
                if effectiveness > 1 { logs.append(L10n.t("효과가 굉장했다!")) }
                else if effectiveness < 1 { logs.append(L10n.t("효과가 별로인 듯하다…")) }
                logs.append(L10n.t("{count}번 맞았다!", ["count": "\(hitSteps.count)"]))
            }
        }
        for hitIndex in 0..<hitCount {
            // Original controller also interrupts subsequent hits when contact puts the attacker to sleep.
            if isMultiHit && (user.hp <= 0 || target.hp <= 0 || hitIndex > 0 && user.status == .sleep) { break }
            // Triple Kick checks accuracy again before its second and third kicks; a miss just ends the move.
            if multiHit == .tripleKick, hitIndex > 0, rollsMiss() { break }
            let beforeUser = user, beforeTarget = target
            var damage = 0
            var contactReaction: (move: GameMove, critical: Bool)?
            defer {
                if let contactReaction {
                    let before = user.status
                    LocalAbilityLifecycle.afterHit(user: &user, target: &target, move: contactReaction.move, targetAbility: target.ability?.identifier,
                        own: &ownConditions, other: &targetConditions, targetStages: &targetStages, critical: contactReaction.critical,
                        random: &random, weather: activeWeather, logs: &logs, onStageChange: { index, stat, delta in
                            announcedTargetChanges[stat, default: 0] += delta
                            onStatChange(index, .init(isPlayer: !playerActs, stat: stat, amount: delta))
                        })
                    if before == nil, let status = user.status, let ability = target.ability?.identifier {
                        let index = logs.count - 1
                        logs[index] = L10n.t("{targetName}의 {ability} 때문에\n{name|은/는} {status} 상태가 되었다!", ["targetName": targetName, "ability": LocalStatusEffect.abilityName(ability), "name": name, "status": status.displayName])
                        onStatusChange(index, playerActs, status)
                    }
                }
                if isMultiHit && effectiveness > 0 && moveAnimationAllowed {
                    hitSteps.append(.init(player: playerActs ? user : target, opponent: playerActs ? target : user,
                        message: multiHit == .beatUp ? L10n.t("{name}의 공격!", ["name": beatUp[hitIndex].name])
                            : L10n.t("{name}의 {move}!", ["name": name, "move": MoveDisplayName.name(for: move)]),
                        initialPlayerHP: playerActs ? beforeUser.hp : beforeTarget.hp,
                        initialOpponentHP: playerActs ? beforeTarget.hp : beforeUser.hp,
                        move: move, playerActs: playerActs,
                        initialPlayerSubstitute: playerActs ? beforeUser.battleSubstitute : beforeTarget.battleSubstitute,
                        initialOpponentSubstitute: playerActs ? beforeTarget.battleSubstitute : beforeUser.battleSubstitute))
                }
            }
            var hitSubstitute = false
            if move.power > 0 || LocalAdvancedDamageEffects.moveIDs.contains(move.moveId ?? 0) || handler.hasPrefix("fixed") || ["half-hp", "endeavor", "spit-up", "flail", "wring-out", "trump-card"].contains(handler) {
                let special = move.damageClass == "special"
                var attack = Double(user.serverStats?.values[special ? 3 : 1] ?? 10) * stage(ownStages[special ? "special-attack" : "attack", default: 0])
                if user.heldItem == "light-ball", user.battleAppearanceName == "Pikachu", user.ability?.identifier != "klutz", ownConditions["embargo"] == nil {
                    attack *= 2
                }
                // CalcMoveDamage: Huge Power doubles and Hustle adds half to Attack; Solar Power adds half to Sp. Atk in sun.
                if !special, user.ability?.identifier == "huge-power" { attack *= 2 }
                if !special, user.ability?.identifier == "hustle" { attack *= 1.5 }
                if special, activeWeather == "sun", user.ability?.identifier == "solar-power" { attack *= 1.5 }
                if !special, user.status != nil, user.ability?.identifier == "guts" { attack *= 1.5 }
                attack *= LocalHeldItems.attackMultiplier(user, ownConditions, special: special)
                var defense = Double(target.serverStats?.values[special ? 4 : 2] ?? 10) * stage(targetStages[special ? "special-defense" : "defense", default: 0])
                if handler == "self-faint" { defense = max(1, floor(defense / 2)) }
                if special, activeWeather == "sandstorm", LocalBattleCatalog.types(target).contains("rock") { defense *= 1.5 }
                var power = handler == "spit-up" ? 100 * ownConditions["stockpile", default: 0] : handler == "brine" && target.hp * 2 <= target.maxHP ? move.power * 2 : presentPower ?? advancedPower
                if multiHit == .tripleKick { power *= hitIndex + 1 }
                if type == "electric", ownConditions["mud-sport"] != nil || targetConditions["mud-sport"] != nil { power /= 2 }
                if type == "fire", ownConditions["water-sport"] != nil || targetConditions["water-sport"] != nil { power /= 2 }
                if handler == "flail" {
                    let ratio = 48 * user.hp / user.maxHP
                    power = ratio < 2 ? 200 : ratio < 5 ? 150 : ratio < 10 ? 100 : ratio < 17 ? 80 : ratio < 33 ? 40 : 20
                }
                if handler == "payback", targetConditions["acted"] != nil { power *= 2 }
                if handler == "revenge", ownConditions["damage-this-turn", default: 0] > 0 { power *= 2 }
                if handler == "wake-up-slap", target.status == .sleep { power *= 2 }
                if handler == "wring-out" { power = 1 + 120 * target.hp / target.maxHP }
                if handler == "punishment" { power = min(200, 60 + targetStages.filter { ["attack", "defense", "special-attack", "special-defense", "speed", "accuracy", "evasion"].contains($0.key) }.values.reduce(0) { $0 + max(0, $1) } * 20) }
                if handler == "trump-card", let selectedSlot { power = [200, 80, 60, 50, 40][min(4, user.moves[selectedSlot].pp)] }
                if move.moveId == 76, let activeWeather, activeWeather != "sun" { power /= 2 }
                if move.moveId == 216 { power = max(1, user.progression.currentFriendship * 10 / 25) }
                power = LocalHeldItems.power(power, user, ownConditions, special: special)
                power = LocalHeldItems.typePower(power, user, ownConditions, type: type)
                if let charging = targetConditions["charging-move"],
                   charging == 91 && [89, 222].contains(move.moveId ?? -1) || charging == 291 && [57, 250].contains(move.moveId ?? -1) || [19, 340].contains(charging) && [16, 239].contains(move.moveId ?? -1) { power *= 2 }
                let rivalry = user.ability?.identifier == "rivalry" && user.gender != .genderless && target.gender != .genderless ? (user.gender == target.gender ? 1.25 : 0.75) : 1.0
                let ironFist = user.ability?.identifier == "iron-fist" && LocalBattleCatalog.abilityMetadata.punchMoves.contains(move.moveId ?? -1) ? 1.2 : 1.0
                let reckless = user.ability?.identifier == "reckless" && ((rule?.drain ?? 0) < 0 || [26, 136].contains(move.moveId ?? 0)) && !isStruggle ? 1.2 : 1.0
                let base = rivalry * ironFist * reckless * Double(2 * user.progression.profile.level / 5 + 2) * Double(power) * (isStruggle ? 1 : LocalAbilityEffects.powerMultiplier(user, type: type, power: power)) * (targetAbility == "thick-fat" && ["fire", "ice"].contains(type) ? 0.5 : 1) * attack / max(1, defense) / 50 + 2
                let stab = !futureSight && !isStruggle && LocalAdvancedSupportEffects.effectiveTypes(user,conditions:ownConditions).contains(type) ? (user.ability?.identifier == "adaptability" ? 2.0 : 1.5) : 1.0
                let criticalStage = LocalAdvancedDamageEffects.criticalStage(moveStage: rule?.critStage ?? 0, user: user, conditions: ownConditions)
                // Bide and Psywave set their damage without CalcCrit; Beat Up runs CalcCrit once for every hit.
                let critical = beatUpCritical ?? (!futureSight && bideDamage == nil && move.moveId != 149 && targetConditions["lucky-chant"] == nil && random.next([16, 8, 4, 3, 2][criticalStage]) == 0 && !["battle-armor", "shell-armor"].contains(targetAbility ?? "") ? (user.ability?.identifier == "sniper" ? 3.0 : 2.0) : 1.0)
                if multiHit == .beatUp { beatUpCritical = critical }
                // HGSS: a critical hit ignores the attacker's lowered attack rank and the target's raised defence rank.
                // `base` already holds both ranks and ends in the formula's `+ 2`, so the ranks are undone on the part before it.
                let attackRank = ownStages[special ? "special-attack" : "attack", default: 0]
                let defenseRank = targetStages[special ? "special-defense" : "defense", default: 0]
                let criticalRanks = critical > 1 ? (attackRank < 0 ? 1 / stage(attackRank) : 1) * (defenseRank > 0 ? stage(defenseRank) : 1) : 1.0
                let burn = !special && user.status == .burn && user.ability?.identifier != "guts" ? 0.5 : 1.0
                let flash = type == "fire" && ownStages["flash-fire"] == 1 ? 1.5 : 1.0
                let drySkin = type == "fire" && targetAbility == "dry-skin" ? 1.25 : 1.0
                let charge = type == "electric" && ownConditions["charge"] != nil ? 2.0 : 1.0
                let screen = targetConditions[special ? "light-screen" : "reflect"] != nil && critical == 1 ? 0.5 : 1.0
                let weatherMultiplier = activeWeather == "rain" ? (type == "water" ? 1.5 : type == "fire" ? 0.5 : 1) : activeWeather == "sun" ? (type == "fire" ? 1.5 : type == "water" ? 0.5 : 1) : 1
                let filter = targetAbility == "filter" && effectiveness > 1 ? 0.75 : 1.0
                let tintedLens = user.ability?.identifier == "tinted-lens" && effectiveness > 0 && effectiveness < 1 ? 2.0 : 1.0
                let itemMultiplier = LocalHeldItems.damageMultiplier(user, ownConditions, effectiveness: effectiveness)
                damage = effectiveness == 0 ? 0 : max(1, Int(((base - 2) * criticalRanks + 2) * filter * tintedLens * stab * effectiveness * critical * burn * flash * drySkin * charge * screen * weatherMultiplier * itemMultiplier * Double(85 + random.next(16)) / 100))
                if effectiveness > 0 {
                    if handler == "fixed-20" { damage = 20 }
                    if handler == "fixed-40" { damage = 40 }
                    if handler == "fixed-level" { damage = user.progression.profile.level }
                    if handler == "half-hp" { damage = max(1, target.hp / 2) }
                    if handler == "endeavor" { damage = max(0, target.hp - user.hp); if damage == 0 { logs.append(L10n.t("그러나 실패했다!")) } }
                }
                if let fixed = LocalAdvancedDamageEffects.fixedDamage(move, own: ownConditions, level: user.progression.profile.level, random: &random) { damage = effectiveness == 0 ? 0 : fixed }
                if let bideDamage { damage = effectiveness == 0 ? 0 : bideDamage }
                if multiHit == .beatUp { damage = beatUp[hitIndex].damage(power: move.power, target: target, critical: critical, random: &random) }
                if futureSight {
                    moveAnimationAllowed = true
                    targetConditions["future-turns"] = 3; targetConditions["future-damage"] = damage
                    logs.append(L10n.t("{name|은/는} 미래의 공격을 예지했다!", ["name": name]))
                    return
                }
                if crashMiss {
                    if user.ability?.identifier != "magic-guard", user.hp > 0 {
                        let before = user.hp
                        user.hp = max(0, user.hp - max(1, min(damage / 2, target.maxHP / 2)))
                        onHPChange(logs.count, .init(isPlayer: playerActs, before: before, after: user.hp))
                        logs.append(L10n.t("{name|은/는} 빗나간 공격의 반동으로 다쳤다!", ["name": name]))
                    }
                    return
                }
                moveAnimationAllowed = moveAnimationAllowed || effectiveness > 0 && !(handler == "endeavor" && damage == 0)
                if targetConditions["substitute-hp"] == nil, handler == "false-swipe" || targetConditions["endure"] != nil { damage = min(damage, max(0, target.hp - 1)) }
                var heldOn: String?
                if targetConditions["substitute-hp"] == nil, targetConditions["endure"] == nil, damage > 0,
                   let item = LocalHeldItems.endure(&target, conditions: &targetConditions, damage: damage, random: &random) {
                    heldOn = item; damage = target.hp - 1
                }
                damage = min(damage,targetConditions["substitute-hp"] ?? target.hp)
                if let remaining = LocalAdvancedControlEffects.substituteDamage(damage,conditions:&targetConditions) {
                    if effectiveness > 0 { logs.append(remaining == 0 ? L10n.t("{name}의 분신이 사라졌다!", ["name": targetName]) : L10n.t("분신이 {name} 대신에 공격을 받았다!", ["name": targetName])) }
                    hitSubstitute = true
                    target.battleSubstitute = remaining > 0
                }
                if !hitSubstitute {
                    target.hp -= damage; dealtDamage += damage
                    if targetConditions["bide-turns"] != nil { targetConditions["bide-damage", default: 0] += damage }
                }
                if !hitSubstitute, damage > 0 {
                    targetConditions["last-hit-move"] = move.moveId
                    if move.moveId == 229 { LocalAdvancedControlEffects.rapidSpin(conditions:&ownConditions) }
                    if target.hp == 0 {
                        if targetConditions["destiny-bond"] != nil { user.hp = 0; logs.append(L10n.t("{name|은/는} {other|을/를} 길동무로 삼았다!", ["name": targetName, "other": name])) }
                        if targetConditions["grudge"] != nil, let selectedSlot { user.moves[selectedSlot].pp = 0; logs.append(L10n.t("{name}의 {move|은/는} 원념으로 PP가 없어졌다!", ["name": name, "move": MoveDisplayName.name(for: user.moves[selectedSlot])])) }
                    }
                }
                if !hitSubstitute { targetConditions["damage-this-turn", default: 0] += damage }
                if move.moveId == 229, damage > 0 { LocalAdvancedControlEffects.rapidSpin(conditions:&ownConditions) }
                successfulHit = damage > 0
                let userWasConfused = ownConditions["confusion"] != nil
                let targetWasConfused = targetConditions["confusion"] != nil
                if !hitSubstitute { LocalAdvancedDamageEffects.afterHit(move: move, damage: damage, user: &user, target: &target, own: &ownConditions, other: &targetConditions, ownStages: &ownStages, targetStages: &targetStages, random: &random, logs: &logs) }
                else if move.moveId == 6, damage > 0 { ownConditions["pay-day-money",default:0] += user.progression.profile.level * 5; logs.append(L10n.t("주위에 돈이 흩어졌다!")) }
                if !hitSubstitute, move.moveId == 374, damage > 0, let launchedItem { LocalAdvancedDamageEffects.consumeItemEffect(launchedItem, effect: launchedItem.flingEffect, on: &target, conditions: &targetConditions, stages: &targetStages, random: &random) }
                if !userWasConfused, ownConditions["confusion"] != nil {
                    onConfusion(logs.count, .init(isPlayer: playerActs, phase: .inflicted))
                    logs.append(LocalStatusEffect.inflicted("confusion", name: name))
                }
                if !targetWasConfused, targetConditions["confusion"] != nil {
                    onConfusion(logs.count, .init(isPlayer: !playerActs, phase: .inflicted))
                    logs.append(LocalStatusEffect.inflicted("confusion", name: targetName))
                }
                contactReaction = !hitSubstitute && damage > 0 ? (move, critical > 1) : nil
                if !hitSubstitute, handler == "wake-up-slap", damage > 0, target.status == .sleep { target.status = nil; targetConditions.removeValue(forKey: "sleep") }
                if critical > 1, effectiveness > 0 { logs.append(L10n.t("급소에 맞았다!")) }
                if effectiveness == 0 { noEffect = true; logs.append(LocalStatusEffect.unaffected(targetName)) }
                else if isMultiHit {}
                else if effectiveness > 1 { logs.append(L10n.t("효과가 굉장했다!")) }
                else if effectiveness < 1 { logs.append(L10n.t("효과가 별로인 듯하다…")) }
                if let heldOn { logs.append(LocalHeldItems.endureMessage(target, item: heldOn)) }
                let drain = rule?.drain ?? 0
                if drain > 0 && damage > 0 && user.hp > 0 {
                    let amount = max(1, damage * drain / 100)
                    let before = user.hp
                    if targetAbility == "liquid-ooze" {
                        if user.ability?.identifier != "magic-guard" {
                            user.hp = max(0, user.hp - amount)
                            onHPChange(logs.count, .init(isPlayer: playerActs, before: before, after: user.hp))
                            logs.append(L10n.t("해감액을 빨아들였다!"))
                        }
                    } else if ownConditions["heal-block"] != nil {
                        logs.append(L10n.t("{name|은/는} 회복봉인 때문에\n{move|을/를} 쓸 수 없다!", ["name": name, "move": MoveDisplayName.name(for: move)]))
                    } else {
                        user.hp = min(user.maxHP, user.hp + amount)
                        if user.hp != before { onHPChange(logs.count, .init(isPlayer: playerActs, before: before, after: user.hp)) }
                        logs.append(L10n.t("{targetName}의 체력을 흡수했다!", ["targetName": targetName]))
                    }
                }
                if drain < 0 && damage > 0 && user.hp > 0 && !["rock-head", "magic-guard"].contains(user.ability?.identifier ?? "") {
                    let recoil = drain == -33 ? damage / 3 : drain == -25 ? damage / 4 : drain == -50 ? damage / 2 : damage * -drain / 100
                    let before = user.hp
                    user.hp = max(0, user.hp - max(1, recoil))
                    onHPChange(logs.count, .init(isPlayer: playerActs, before: before, after: user.hp))
                    logs.append(L10n.t("{name|은/는}\n공격의 반동으로 데미지를 입었다!", ["name": name]))
                }
                if isStruggle && user.hp > 0 {
                    let before = user.hp
                    user.hp = max(0, user.hp - max(1, user.maxHP / 4))
                    onHPChange(logs.count, .init(isPlayer: playerActs, before: before, after: user.hp))
                    logs.append(L10n.t("{name|은/는}\n공격의 반동으로 데미지를 입었다!", ["name": name]))
                }
                if handler == "self-faint" { user.hp = 0 }
                // HGSS BtlCmd_TryStealItem / TrySwapItems: the enemy side only succeeds in link battles.
                if playerActs || isLink, !hitSubstitute, damage > 0, [168, 343].contains(move.moveId ?? -1) {
                    if LocalAbilityLifecycle.steal(from: &target, to: &user, ignoringAbility: user.ability?.identifier == "mold-breaker") { logs.append(L10n.t("상대의 도구를 빼앗았다!")) }
                }
                if !hitSubstitute, damage > 0, move.moveId == 282, targetAbility != "sticky-hold", let item = target.heldItem {
                    target.knockedOffItem = target.knockedOffItem ?? item; target.heldItem = nil
                }
                if handler == "recharge", damage > 0 { ownConditions["recharge"] = 1 }
                // subscript_0175_PivotMove: CheckBlackOut on the target's side, TryReplaceFaintedMon on the user's.
                if move.moveId == 369, damage > 0, user.hp > 0, ownConditions["replacement-count", default: 0] > 0,
                   target.hp > 0 || targetConditions["replacement-count", default: 0] > 0 {
                    ownConditions["u-turn"] = 1
                    ownConditions["baton-opponent-acted"] = targetConditions["acted", default: 0]
                }
                if !hitSubstitute, handler == "trap", damage > 0, target.hp > 0, targetConditions["trap"] == nil { targetConditions["trap"] = 2 + random.next(4); targetConditions["trap-move"] = move.moveId }
                if handler == "spit-up" { LocalMoveEffects.clearStockpile(conditions: &ownConditions, stages: &ownStages) }
                if type == "electric" { ownConditions.removeValue(forKey: "charge") }
                if !hitSubstitute, !blocksSecondary, targetAbility != "inner-focus", damage > 0, target.hp > 0, targetConditions["acted"] == nil, random.next(100) < LocalAbilityEffects.effectChance(rule?.flinchChance ?? 0, user: user) { targetConditions["flinch"] = 1 }
                if !hitSubstitute, targetAbility != "inner-focus", damage > 0, target.hp > 0, targetConditions["flinch"] == nil,
                   LocalHeldItems.kingsRockFlinches(user, ownConditions, moveID: move.moveId, random: &random) { targetConditions["flinch"] = 1 }
                if !hitSubstitute, !blocksSecondary, handler == "tri-attack", damage > 0, target.hp > 0, target.status == nil, random.next(100) < LocalAbilityEffects.effectChance(20, user: user) {
                    let status: BattleStatus = [.paralysis, .burn, .freeze][random.next(3)]
                    let types = LocalBattleCatalog.types(target)
                    if LocalAbilityLifecycle.canInflict(status, on: target, ability: targetAbility, weather: activeWeather), !(status == .burn && types.contains("fire") || status == .freeze && types.contains("ice")) {
                        target.status = status
                        onStatusChange(logs.count, !playerActs, status)
                        logs.append(LocalStatusEffect.inflicted(status.rawValue, name: targetName))
                    }
                }
            }
            guard let rule else { return }
            if handler == "swagger", targetConditions["confusion"] != nil,
               rule.statChanges.allSatisfy({ targetStages[$0.stat, default: 0] >= 6 }) {
                logs.append(L10n.t("그러나 실패했다!")); return
            }
            // MOVE_STATUS_NO_EFFECT is part of MOVE_STATUS_DID_NOT_HIT: no secondary effect follows, the user's own included.
            if (!blocksSecondary || rule.selfStats), (!hitSubstitute || rule.selfStats), !rule.statChanges.isEmpty, random.next(100) < LocalAbilityEffects.effectChance(rule.statChance == 0 ? 100 : rule.statChance, user: user), effectiveness > 0 {
                for change in rule.statChanges {
                    if !rule.selfStats, change.change < 0, targetConditions["mist"] != nil { continue }
                    let before = (rule.selfStats ? ownStages : targetStages)[change.stat, default: 0]
                    let after = min(6, max(-6, before + change.change))
                    let prevented = !rule.selfStats && change.change < 0 && LocalAbilityEffects.preventsDrop(change.stat, ability: targetAbility)
                    if prevented {
                        if move.damageClass == "status" { logs.append(L10n.t("{name}의 {ability} 때문에\n능력이 떨어지지 않는다!", ["name": targetName, "ability": LocalStatusEffect.abilityName(targetAbility ?? "")])) }
                    } else if rule.selfStats || target.hp > 0 && (move.power == 0 || damage > 0) {
                        if rule.selfStats { ownStages[change.stat] = after }
                        else { targetStages[change.stat] = after }
                        if before == after, move.damageClass == "status", handler != "swagger" {
                            let displayName = PokemonDisplayName.name(of: rule.selfStats ? user : target)
                            let values: KeyValuePairs<String, String> = ["pokemon": displayName, "stat": LocalBattleStatChange.name(change.stat)]
                            logs.append(change.change > 0 ? L10n.t("{pokemon}의 {stat|이/가} 더 이상 올라가지 않는다!", values)
                                                          : L10n.t("{pokemon}의 {stat|이/가} 더 이상 떨어지지 않는다!", values))
                        }
                    }
                }
            }
            if handler == "swagger" {
                for change in rule.statChanges {
                    let delta = targetStages[change.stat, default: 0] - initialTargetStages[change.stat, default: 0]
                    if delta != 0 {
                        let result = LocalBattleStatChange(isPlayer: !playerActs, stat: change.stat, amount: delta)
                        announcedTargetChanges[change.stat, default: 0] += delta
                        onStatChange(logs.count, result)
                        logs.append(result.message(pokemon: targetName))
                        moveAnimationAllowed = true
                    }
                }
                if targetConditions["confusion"] != nil { return }
                if let rejection = LocalStatusEffect.rejection("confusion", target: target, ability: targetAbility,
                    conditions: targetConditions, own: ownConditions, weather: activeWeather, name: targetName) {
                    logs.append(rejection); return
                }
            }
            if move.moveId == 111 { ownConditions["defense-curl"] = 1 }
            if handler == "minimize" { ownConditions["minimize"] = 1 }
            if handler == "charge" { moveAnimationAllowed = true; ownConditions["charge"] = 2 }
            if handler == "memento" { user.hp = 0 }
            if !hitSubstitute, !blocksSecondary, targetConditions["safeguard"] == nil, targetAbility != "own-tempo", rule.ailment == "confusion", target.hp > 0, targetConditions["confusion"] == nil,
               random.next(100) < LocalAbilityEffects.effectChance(rule.ailmentChance == 0 ? 100 : rule.ailmentChance, user: user), effectiveness > 0 {
                moveAnimationAllowed = true
                targetConditions["confusion"] = 2 + random.next(4)
                onConfusion(logs.count, .init(isPlayer: !playerActs, phase: .inflicted))
                logs.append(LocalStatusEffect.inflicted("confusion", name: targetName))
            }
            if !hitSubstitute, !blocksSecondary, targetConditions["safeguard"] == nil, target.hp > 0, target.status == nil, effectiveness > 0,
               let ailment = rule.ailment, let status = BattleStatus(rawValue: ailment),
               status != .sleep || targetAbility == "soundproof" || ownConditions["uproar-turns"] == nil && targetConditions["uproar-turns"] == nil,
               random.next(100) < LocalAbilityEffects.effectChance(rule.ailmentChance == 0 ? 100 : rule.ailmentChance, user: user) {
                let types = LocalBattleCatalog.types(target)
                let immune = status == .poison && (types.contains("poison") || types.contains("steel")) || status == .burn && types.contains("fire") || status == .freeze && types.contains("ice")
                if !immune && LocalAbilityLifecycle.canInflict(status, on: target, ability: targetAbility, weather: activeWeather) {
                    moveAnimationAllowed = true
                    target.status = status
                    if status == .sleep { targetConditions["sleep"] = 2 + random.next(4) }
                    if rule.effectId == 34 || rule.effectId == 203 { targetConditions["toxic"] = 1 }
                    onStatusChange(logs.count, !playerActs, status)
                    logs.append(LocalStatusEffect.inflicted(ailment, name: targetName, toxic: rule.effectId == 34 || rule.effectId == 203))
                }
            }
        }
    }
}

extension LocalCombat {
    private struct TacticalValue {
        var damage = 0.0
        var control = 0.0

        func score(_ style: LocalOpponentStrategy.Style) -> Double {
            damage + control * (style == .pressure ? 0.45 : 0.85)
        }
    }

    static func planOpponent(in battle: inout BattleState, lead: GamePokemon, party: [GamePokemon], seed: UInt64) {
        let isGym = battle.gym != nil
        let targets = [lead] + (isGym ? party.filter { $0.id != lead.id && $0.hp > 0 } : [])
        let opponents = [battle.wild] + (battle.gym?.remainingOpponents ?? [])
        var pressure = 0.0, disruption = 0.0
        for actor in opponents {
            for target in targets {
                var preview = BattleState(wild: actor, log: "")
                enter(player: target, battle: &preview) { _ in }
                let candidates = actor.moves.indices.filter { actor.moves[$0].pp > 0 && executable(actor.moves[$0]) }
                let values = candidates.map {
                    forecast(slot: $0, actor: actor, target: target, own: preview.opponentConditions ?? [:],
                        other: preview.playerConditions ?? [:], ownStages: preview.opponentStages ?? [:],
                        otherStages: preview.playerStages ?? [:], weather: battle.weather, isGym: isGym)
                }
                let weight = target.id == lead.id ? 2.0 : 1.0
                let bestPressure = values.map { $0.score(.pressure) }.max() ?? 0
                let bestDisruption = values.map { $0.score(.disruption) }.max() ?? 0
                pressure += max(0, bestPressure) * weight
                // Reward a second useful tactical option instead of selecting disruption
                // just because it gives the same attacks a larger utility weight.
                disruption += max(0, bestDisruption - bestPressure) * weight
            }
        }
        var random = LocalBattleRandom(state: seed ^ 0x3E7A0B945C2D816F)
        let chance = Int(100 * disruption / (max(0.01, pressure + disruption)))
        let style: LocalOpponentStrategy.Style = random.next(100) < chance ? .disruption : .pressure
        battle.opponentPolicy = "local-adaptive-v1"
        battle.opponentStrategy = .init(style: style, randomState: random.state)
    }

    /// Spec 2026-12-12-trainer-replacement-after-faint: after a faint, the reserve facing the player's Pokémon best,
    /// with the weakness weighed first as the voluntary switch does (original Gen 4 `BattleAI_PostKOSwitchIn` looks at
    /// super-effective moves only). Nil keeps party order: nearby battles, a fainted player, or every reserve fainting on entry.
    static func opponentReplacementIndex(in battle: BattleState, facing player: GamePokemon) -> Int? {
        guard battle.link == nil, battle.opponentPolicy == "local-adaptive-v1", player.hp > 0 else { return nil }
        return reserveMatchups(in: battle, facing: player).candidates.max {
            ($0.risk, $0.offense, $0.health, -$0.index) < ($1.risk, $1.offense, $1.health, -$1.index)
        }?.index
    }

    static func opponentSwitchIndex(in battle: inout BattleState, facing player: GamePokemon) -> Int? {
        if battle.link != nil {
            // Nearby battle: the accepter's received switch, never the AI.
            guard case let .switchTo(id)? = battle.linkOpponentChoice else { return nil }
            return battle.gym?.remainingOpponents.firstIndex { $0.id == id && $0.hp > 0 }
        }
        guard battle.opponentPolicy == "local-adaptive-v1", battle.gym != nil,
              let strategy = battle.opponentStrategy else { return nil }
        if let cooldown = strategy.switchCooldown, cooldown > 0 {
            battle.opponentStrategy?.switchCooldown = cooldown - 1
            return nil
        }
        let own = battle.opponentConditions ?? [:], other = battle.playerConditions ?? [:]
        var active = battle.wild, attacker = player
        active.ability = LocalAbilityEffects.copiedAbility(active, conditions: own)
        attacker.ability = LocalAbilityEffects.copiedAbility(attacker, conditions: other)
        guard !["ingrain", "trap", "mean-look"].contains(where: { own[$0] != nil }),
              !LocalAbilityLifecycle.trapped(active, by: attacker),
              LocalBattleMoveAvailability.forcedAction(pokemon: active, conditions: own) == nil else { return nil }
        let matchups = reserveMatchups(in: battle, facing: player)
        guard matchups.activeRisk > 1 else { return nil }
        return matchups.candidates.filter { -$0.risk < matchups.activeRisk && $0.offense > 0 }.max {
            ($0.risk, $0.offense, $0.health, -$0.index) < ($1.risk, $1.offense, $1.health, -$1.index)
        }?.index
    }

    /// The player's strongest type matchup against the active opponent, and each reserve that survives entering:
    /// risk is that matchup negated (higher is safer), offense its own strongest matchup against the player.
    private static func reserveMatchups(in battle: BattleState, facing player: GamePokemon)
        -> (activeRisk: Double, candidates: [(index: Int, risk: Double, offense: Double, health: Double)]) {
        guard let gym = battle.gym else { return (0, []) }
        let own = battle.opponentConditions ?? [:], other = battle.playerConditions ?? [:]
        var active = battle.wild, attacker = player
        active.ability = LocalAbilityEffects.copiedAbility(active, conditions: own)
        attacker.ability = LocalAbilityEffects.copiedAbility(attacker, conditions: other)

        func attackTypes(_ user: GamePokemon, against target: GamePokemon, own: [String: Int], other: [String: Int]) -> [String] {
            user.moves.compactMap { move in
                guard move.pp > 0, move.power > 0, executable(move),
                      !LocalAdvancedControlEffects.blocked(move, own: own, other: other, opponent: target) else { return nil }
                return move.type
            }
        }
        let threats = attackTypes(attacker, against: active, own: other, other: own)
        func strongestMatchup(_ types: [String], from user: GamePokemon, to target: GamePokemon, own: [String: Int], other: [String: Int]) -> Double {
            let ability = user.ability?.identifier == "mold-breaker" ? nil : target.ability?.identifier
            return types.map { type -> Double in
                if LocalAbilityEffects.absorbs(type, ability: ability)
                    || (type == "ground" && LocalAbilityEffects.avoidsGround(target, ability: ability, conditions: other))
                    || (type == "fire" && ability == "flash-fire") { return 0 }
                return LocalAbilityEffects.effectiveness(type: type, user: user, target: target, userConditions: own, targetConditions: other)
            }.max() ?? 0
        }
        let activeRisk = strongestMatchup(threats, from: attacker, to: active, own: other, other: own)

        let benchConditions = LocalMoveEffects.afterSwitch(own)
        let candidates = gym.remainingOpponents.enumerated().compactMap { index, reserve -> (index: Int, risk: Double, offense: Double, health: Double)? in
            var pet = reserve, conditions = benchConditions, entryLogs: [String] = []
            guard pet.hp > 0 else { return nil }
            LocalAdvancedControlEffects.enter(&pet, side: &conditions, logs: &entryLogs)
            guard pet.hp > 0 else { return nil }
            pet.ability = LocalAbilityEffects.copiedAbility(pet, conditions: conditions)
            let incoming = strongestMatchup(threats, from: attacker, to: pet, own: other, other: conditions)
            let moves = attackTypes(pet, against: attacker, own: conditions, other: other)
            let outgoing = strongestMatchup(moves, from: pet, to: attacker, own: conditions, other: other)
            return (index, -incoming, outgoing, Double(pet.hp) / Double(max(1, pet.maxHP)))
        }
        return (activeRisk, candidates)
    }

    private static func chooseOpponentSlot(in battle: inout BattleState, actor: GamePokemon, target: GamePokemon, slots: [Int],
        own: [String: Int], other: [String: Int], ownStages: [String: Int], otherStages: [String: Int],
        random: inout LocalBattleRandom) -> Int? {
        if battle.link != nil {
            // Nearby battle: forced actions as for the player, otherwise the accepter's received slot.
            switch LocalBattleMoveAvailability.forcedAction(pokemon: actor, conditions: own) {
            case .recharge: return nil
            case let .move(slot): return slot
            case nil: break
            }
            guard case let .move(slot)? = battle.linkOpponentChoice else { return nil }
            return slots.contains(slot) ? slot : slots.first
        }
        guard var strategy = battle.opponentStrategy, battle.opponentPolicy == "local-adaptive-v1" else {
            return own["locked-slot"] ?? (slots.isEmpty ? nil : slots[random.next(slots.count)])
        }
        switch LocalBattleMoveAvailability.forcedAction(pokemon: actor, conditions: own) {
        case .recharge: return nil
        case let .move(slot): return slot
        case nil: break
        }
        guard slots.count > 1 else { return slots.first }
        let values: [(slot: Int, value: Double)] = slots.map { slot in
            let forecast = forecast(slot: slot, actor: actor, target: target, own: own, other: other,
                ownStages: ownStages, otherStages: otherStages, weather: battle.weather, isGym: battle.gym != nil)
            return (slot, forecast.score(strategy.style))
        }
        let ranked = values.sorted { $0.value == $1.value ? $0.slot < $1.slot : $0.value > $1.value }
        let best = ranked[0]
        let close = ranked.filter { $0.value >= (best.value > 0 ? best.value * 0.85 : best.value) }
        guard close.count > 1 else { return best.slot }
        var tactical = LocalBattleRandom(state: strategy.randomState)
        // Give the leading option two shares, and other close alternatives one each.
        let draw = tactical.next(close.count + 1)
        strategy.randomState = tactical.state
        battle.opponentStrategy = strategy
        return close[max(0, draw - 1)].slot
    }

    /// Evaluate legal candidates on copies with fixed, independent samples. No action
    /// from this forecast is queued, and the actual battle never uses its sample rolls.
    private static func forecast(slot: Int, actor: GamePokemon, target: GamePokemon, own: [String: Int],
        other: [String: Int], ownStages: [String: Int], otherStages: [String: Int],
        weather: BattleWeatherState?, isGym: Bool) -> TacticalValue {
        let rule = LocalBattleCatalog.battle.moves.first { $0.id == actor.moves[slot].moveId }
        if rule?.handler == "escape" { return .init(damage: -1) }
        let activeWeather = LocalAbilityEffects.weather(weather, actor, target)
        let priority = rule?.priority ?? 0
        let actorSpeed = speed(actor, stages: ownStages, conditions: own, weather: activeWeather)
        let targetSpeed = speed(target, stages: otherStages, conditions: other, weather: activeWeather)
        let faster = own["trick-room"] == nil ? actorSpeed > targetSpeed : actorSpeed < targetSpeed
        if rule?.handler == "trick-room" {
            return .init(control: actorSpeed != targetSpeed && !faster ? 1 : -1)
        }
        let actsFirst = priority > 0 || priority == 0 && faster
        var result = TacticalValue()
        for sample in 0..<8 {
            var user = actor, defender = target
            var userStages = ownStages, defenderStages = otherStages
            var userConditions = own, defenderConditions = other
            var field = weather, notes: [String] = []
            var sampleRandom = LocalBattleRandom(state: UInt64(sample) &* 0x9E3779B97F4A7C15)
            func simulateAttack() {
                LocalMoveEffects.prepare(&userConditions)
                LocalMoveEffects.prepare(&defenderConditions)
                LocalAdvancedSupportEffects.prepareRound(&userConditions)
                LocalAdvancedSupportEffects.prepareRound(&defenderConditions)
                LocalAdvancedDamageEffects.prepareRound(&userConditions, plannedMove: actor.moves[slot])
                LocalAdvancedDamageEffects.prepareRound(&defenderConditions, plannedMove: nil)
                defenderConditions.removeValue(forKey: "planned-slot")
                defenderConditions.removeValue(forKey: "planned-move")
                defenderConditions.removeValue(forKey: "planned-damaging")
                attack(&user, target: &defender, slot: slot, ownStages: &userStages, targetStages: &defenderStages,
                    ownConditions: &userConditions, targetConditions: &defenderConditions, weather: &field,
                    random: &sampleRandom, logs: &notes, playerActs: false, canEscape: !isGym, isLink: false)
            }
            simulateAttack()
            let charges = own["charging-slot"] == nil && userConditions["charging-slot"] != nil
            if charges { simulateAttack() }

            let targetHP = Double(max(1, target.maxHP))
            let selfHP = Double(max(1, actor.maxHP))
            let damage = Double(target.hp - defender.hp) / targetHP
            let selfChange = Double(user.hp - actor.hp) / selfHP
            let knockOut = defender.hp == 0 ? (actsFirst ? 1.1 : 0.8) : 0
            let cost = user.hp == 0 ? 1.4 : 0
            result.damage += (damage + knockOut + min(0, selfChange) - cost) * (charges ? 0.45 : 1)
            let status = defender.hp > 0 && defender.status != target.status && defender.status != nil ? 0.40 : 0
            let volatile = defender.hp > 0 && (other["confusion"] == nil && defenderConditions["confusion"] != nil
                || other["leech-seed"] == nil && defenderConditions["leech-seed"] != nil) ? 0.20 : 0
            let stats = ["attack", "defense", "special-attack", "special-defense", "speed", "accuracy", "evasion"]
            let stageGain = stats.reduce(0) { total, stat in
                total + userStages[stat, default: 0] - ownStages[stat, default: 0]
                    - defenderStages[stat, default: 0] + otherStages[stat, default: 0]
            }
            let substituteDamage = max(0, other["substitute-hp", default: 0] - defenderConditions["substitute-hp", default: 0])
            let remainingHP = Double(defender.hp) / targetHP
            let penalty = user.status != actor.status && user.status != nil ? 0.25 : 0
            result.control += (status + volatile + Double(stageGain) * 0.08) * remainingHP
                + max(0, selfChange) + Double(substituteDamage) / targetHP - penalty
        }
        return result
    }
}
