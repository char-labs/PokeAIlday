import Foundation

enum LocalCombat {
    static func executable(_ move: GameMove) -> Bool {
        guard let rule = LocalBattleCatalog.battle.moves.first(where: { $0.id == move.moveId }) else { return false }
        return LocalBattleCatalog.supportedHandlers.contains(rule.handler)
    }

    static func turn(player: inout GamePokemon, battle: inout BattleState, slot: Int?, onStep: (LocalBattleStep) -> Void = { _ in }) {
        var random = LocalBattleRandom(state: battle.localRandomState ?? 0)
        var opponent = battle.wild
        var weather = battle.weather
        var playerConditions = battle.playerConditions ?? [:], opponentConditions = battle.opponentConditions ?? [:]
        var entryPlayerStages = battle.playerStages ?? [:], entryOpponentStages = battle.opponentStages ?? [:]
        var entryLogs: [String] = []
        LocalAbilityLifecycle.entry(player, target: opponent, own: &playerConditions, otherStages: &entryOpponentStages, ownStages: &entryPlayerStages, logs: &entryLogs)
        LocalAbilityLifecycle.entry(opponent, target: player, own: &opponentConditions, otherStages: &entryPlayerStages, ownStages: &entryOpponentStages, logs: &entryLogs)
        let originalPlayerAbility = player.ability, originalOpponentAbility = opponent.ability
        player.ability = LocalAbilityEffects.copiedAbility(player, conditions: playerConditions)
        opponent.ability = LocalAbilityEffects.copiedAbility(opponent, conditions: opponentConditions)
        var playerStages = entryPlayerStages
        var opponentStages = entryOpponentStages
        let available = opponent.moves.indices.filter { opponent.moves[$0].pp > 0 && executable(opponent.moves[$0]) }
        let opponentSlot = available.isEmpty ? nil : available[random.next(available.count)]
        func priority(_ pet: GamePokemon, _ index: Int?) -> Int {
            guard let index else { return 0 }
            return LocalBattleCatalog.battle.moves.first { $0.id == pet.moves[index].moveId }?.priority ?? 0
        }
        func speed(_ pet: GamePokemon, _ stages: [String: Int]) -> Double {
            Double(pet.serverStats?.values.last ?? pet.progression.profile.level) * stage(stages["speed", default: 0]) * (pet.status == .paralysis ? 0.25 : 1) * LocalAbilityEffects.speedMultiplier(pet, weather: LocalAbilityEffects.weather(weather, player, opponent))
        }
        let p = priority(player, slot), o = priority(opponent, opponentSlot)
        let ps = speed(player, playerStages), os = speed(opponent, opponentStages)
        let playerFirst = p != o ? p > o : ps != os ? ps > os : random.next(2) == 0
        LocalMoveEffects.prepare(&playerConditions); LocalMoveEffects.prepare(&opponentConditions)
        var logs: [String] = entryLogs
        for message in entryLogs { onStep(.init(player: player, opponent: opponent, message: message, gymID: battle.gym?.gymId)) }
        let sides = playerFirst ? [true, false] : [false, true]
        for playerActs in sides {
            guard player.hp > 0 && opponent.hp > 0 else { break }
            let start = logs.count
            let initialPlayerHP = player.hp, initialOpponentHP = opponent.hp
            if playerActs {
                attack(&player, target: &opponent, slot: slot, ownStages: &playerStages, targetStages: &opponentStages, ownConditions: &playerConditions, targetConditions: &opponentConditions, weather: &weather, random: &random, logs: &logs)
            } else {
                attack(&opponent, target: &player, slot: opponentSlot, ownStages: &opponentStages, targetStages: &playerStages, ownConditions: &opponentConditions, targetConditions: &playerConditions, weather: &weather, random: &random, logs: &logs)
            }
            for (index, message) in logs.dropFirst(start).enumerated() {
                onStep(.init(player: player, opponent: opponent, message: message, gymID: battle.gym?.gymId,
                    initialPlayerHP: index == 0 ? initialPlayerHP : nil, initialOpponentHP: index == 0 ? initialOpponentHP : nil,
                    move: index == 0 ? (playerActs ? slot.map { player.moves[$0] } : opponentSlot.map { opponent.moves[$0] }) : nil, playerActs: playerActs))
            }
        }
        let endStart = logs.count
        LocalAbilityLifecycle.endTurn(&player, conditions: &playerConditions, weather: LocalAbilityEffects.weather(weather, player, opponent), random: &random, logs: &logs)
        LocalAbilityLifecycle.endTurn(&opponent, conditions: &opponentConditions, weather: LocalAbilityEffects.weather(weather, player, opponent), random: &random, logs: &logs)
        for message in logs.dropFirst(endStart) { onStep(.init(player: player, opponent: opponent, message: message, gymID: battle.gym?.gymId)) }
        residualSteps(player: &player, opponent: &opponent, playerConditions: &playerConditions, opponentConditions: &opponentConditions, gymID: battle.gym?.gymId, logs: &logs, onStep: onStep)
        LocalMoveEffects.weatherResidual(player: &player, opponent: &opponent, weather: &weather, gymID: battle.gym?.gymId, logs: &logs, onStep: onStep)
        player.ability = originalPlayerAbility; opponent.ability = originalOpponentAbility
        battle.weather = weather
        battle.playerConditions = playerConditions; battle.opponentConditions = opponentConditions
        battle.wild = opponent
        battle.playerStages = playerStages; battle.opponentStages = opponentStages
        battle.localRandomState = random.state
        battle.log = logs.joined(separator: "\n")
    }

    static func opponentTurn(player: inout GamePokemon, battle: inout BattleState, onStep: (LocalBattleStep) -> Void = { _ in }) {
        var random = LocalBattleRandom(state: battle.localRandomState ?? 0)
        var opponent = battle.wild
        var weather = battle.weather
        var playerConditions = battle.playerConditions ?? [:], opponentConditions = battle.opponentConditions ?? [:]
        var entryPlayerStages = battle.playerStages ?? [:], entryOpponentStages = battle.opponentStages ?? [:]
        var entryLogs: [String] = []
        LocalAbilityLifecycle.entry(player, target: opponent, own: &playerConditions, otherStages: &entryOpponentStages, ownStages: &entryPlayerStages, logs: &entryLogs)
        LocalAbilityLifecycle.entry(opponent, target: player, own: &opponentConditions, otherStages: &entryPlayerStages, ownStages: &entryOpponentStages, logs: &entryLogs)
        let originalPlayerAbility = player.ability, originalOpponentAbility = opponent.ability
        player.ability = LocalAbilityEffects.copiedAbility(player, conditions: playerConditions)
        opponent.ability = LocalAbilityEffects.copiedAbility(opponent, conditions: opponentConditions)
        let slots = opponent.moves.indices.filter { opponent.moves[$0].pp > 0 && executable(opponent.moves[$0]) }
        var ownStages = entryOpponentStages, targetStages = entryPlayerStages
        LocalMoveEffects.prepare(&playerConditions); LocalMoveEffects.prepare(&opponentConditions)
        var logs: [String] = entryLogs
        if !battle.log.isEmpty { onStep(.init(player: player, opponent: opponent, message: battle.log, gymID: battle.gym?.gymId)) }
        let initialPlayerHP = player.hp, initialOpponentHP = opponent.hp
        let attackStart = logs.count
        let selectedSlot = slots.isEmpty ? nil : slots[random.next(slots.count)]
        attack(&opponent, target: &player, slot: selectedSlot, ownStages: &ownStages, targetStages: &targetStages, ownConditions: &opponentConditions, targetConditions: &playerConditions, weather: &weather, random: &random, logs: &logs)
        for (index, message) in logs.enumerated() {
            onStep(.init(player: player, opponent: opponent, message: message, gymID: battle.gym?.gymId,
                initialPlayerHP: index == attackStart ? initialPlayerHP : nil, initialOpponentHP: index == attackStart ? initialOpponentHP : nil,
                move: index == attackStart ? selectedSlot.map { opponent.moves[$0] } : nil, playerActs: false))
        }
        let endStart = logs.count
        LocalAbilityLifecycle.endTurn(&player, conditions: &playerConditions, weather: LocalAbilityEffects.weather(weather, player, opponent), random: &random, logs: &logs)
        LocalAbilityLifecycle.endTurn(&opponent, conditions: &opponentConditions, weather: LocalAbilityEffects.weather(weather, player, opponent), random: &random, logs: &logs)
        for message in logs.dropFirst(endStart) { onStep(.init(player: player, opponent: opponent, message: message, gymID: battle.gym?.gymId)) }
        residualSteps(player: &player, opponent: &opponent, playerConditions: &playerConditions, opponentConditions: &opponentConditions, gymID: battle.gym?.gymId, logs: &logs, onStep: onStep)
        LocalMoveEffects.weatherResidual(player: &player, opponent: &opponent, weather: &weather, gymID: battle.gym?.gymId, logs: &logs, onStep: onStep)
        player.ability = originalPlayerAbility; opponent.ability = originalOpponentAbility
        battle.weather = weather
        battle.playerConditions = playerConditions; battle.opponentConditions = opponentConditions
        battle.wild = opponent; battle.localRandomState = random.state
        battle.opponentStages = ownStages; battle.playerStages = targetStages
        battle.log = logs.joined(separator: "\n")
    }

    private static func stage(_ value: Int) -> Double {
        let value = min(6, max(-6, value))
        return value >= 0 ? Double(2 + value) / 2 : 2 / Double(2 - value)
    }
    private static func residualSteps(player: inout GamePokemon, opponent: inout GamePokemon, playerConditions: inout [String: Int], opponentConditions: inout [String: Int], gymID: String?, logs: inout [String], onStep: (LocalBattleStep) -> Void) {
        for playerSide in [true, false] {
            let start = logs.count
            if playerSide { LocalMoveEffects.residual(&player, recipient: &opponent, conditions: &playerConditions, logs: &logs) }
            else { LocalMoveEffects.residual(&opponent, recipient: &player, conditions: &opponentConditions, logs: &logs) }
            for message in logs.dropFirst(start) { onStep(.init(player: player, opponent: opponent, message: message, gymID: gymID)) }
        }
    }
    private static func attack(_ user: inout GamePokemon, target: inout GamePokemon, slot: Int?, ownStages: inout [String: Int], targetStages: inout [String: Int], ownConditions: inout [String: Int], targetConditions: inout [String: Int], weather: inout BattleWeatherState?, random: inout LocalBattleRandom, logs: inout [String]) {
        let name = PokemonDisplayName.name(for: user.name)
        let activeWeather = LocalAbilityEffects.weather(weather, user, target)
        let initialUserStatus = user.status, initialTargetStatus = target.status
        defer {
            if initialUserStatus == nil, user.ability?.identifier == "synchronize", let status = user.status,
               [.burn, .poison, .paralysis].contains(status), LocalAbilityLifecycle.canInflict(status, on: target, ability: target.ability?.identifier, weather: activeWeather) {
                target.status = status; logs.append("싱크로로 상태 이상이 옮겨졌다!")
            }
            if initialTargetStatus == nil, target.ability?.identifier == "synchronize", let status = target.status,
               [.burn, .poison, .paralysis].contains(status), LocalAbilityLifecycle.canInflict(status, on: user, ability: user.ability?.identifier, weather: activeWeather) {
                user.status = status; logs.append("싱크로로 상태 이상이 옮겨졌다!")
            }
        }
        guard LocalMoveEffects.canAct(&user, conditions: &ownConditions, random: &random, logs: &logs) else {
            ownConditions.removeValue(forKey: "charging-slot"); ownConditions.removeValue(forKey: "charging-move")
            ownConditions["protection-streak"] = 0
            return
        }
        let move: GameMove
        let chargingSlot = ownConditions["charging-slot"].map { $0 - 1 }
        let selectedSlot = chargingSlot ?? slot
        if let selectedSlot, user.moves.indices.contains(selectedSlot) {
            move = user.moves[selectedSlot]
            if chargingSlot == nil { user.moves[selectedSlot].pp = max(0, user.moves[selectedSlot].pp - LocalAbilityEffects.ppCost(move, target: target)) }
        } else { move = GameMove(name: "Struggle", power: 50, pp: 1, maxPP: 1) }
        let rule = LocalBattleCatalog.battle.moves.first { $0.id == move.moveId }
        logs.append("\(name)의 \(move.displayName ?? MoveDisplayName.name(for: move.name))!")
        let handler = rule?.handler ?? "struggle"
        let targetAbility = user.ability?.identifier == "mold-breaker" ? nil : target.ability?.identifier
        let blocksSecondary = targetAbility == "shield-dust" && move.damageClass != "status"
        if !["protect", "endure"].contains(handler) { ownConditions["protection-streak"] = 0 }
        let selfEffect = rule?.selfStats == true || ["heal", "rest", "reset-stages", "splash", "light-screen", "reflect", "focus-energy", "protect", "endure", "ingrain", "aqua-ring", "refresh", "stockpile", "swallow", "charge"].contains(handler)
        if !selfEffect, targetConditions["protect"] != nil { logs.append("상대는 공격으로부터 몸을 지켰다!"); return }
        if handler == "self-faint", user.ability?.identifier == "damp" || targetAbility == "damp" { logs.append("습기 때문에 기술을 사용할 수 없다!"); return }
        if handler == "dream-eater", target.status != .sleep { logs.append("그러나 실패했다!"); return }
        if handler == "spit-up", ownConditions["stockpile", default: 0] == 0 { logs.append("그러나 실패했다!"); return }
        if ["rain", "sun", "sandstorm", "hail"].contains(handler) {
            if activeWeather == handler { logs.append("그러나 실패했다!") }
            else { weather = BattleWeatherState(kind: handler, remainingTurns: 5); logs.append("날씨가 바뀌었다!") }
            return
        }
        if handler == "two-turn", chargingSlot == nil, !(move.moveId == 76 && activeWeather == "sun"), let selectedSlot {
            ownConditions["charging-slot"] = selectedSlot + 1
            ownConditions["charging-move"] = move.moveId
            if move.moveId == 130 { ownStages["defense"] = min(6, ownStages["defense", default: 0] + 1) }
            logs.append("\(name)은 다음 공격을 준비하고 있다!"); return
        }
        ownConditions.removeValue(forKey: "charging-slot"); ownConditions.removeValue(forKey: "charging-move")
        if !selfEffect, user.ability?.identifier != "no-guard", targetAbility != "no-guard", let charging = targetConditions["charging-move"] {
            let canHit = charging == 91 ? [89, 222].contains(move.moveId ?? -1)
                : charging == 291 ? [57, 250].contains(move.moveId ?? -1)
                : charging == 340 ? [16, 87, 239, 327].contains(move.moveId ?? -1) : true
            if !canHit { logs.append("공격은 빗나갔다!"); return }
        }
        let accuracyStage = max(-6, min(6, ownStages["accuracy", default: 0] - targetStages["evasion", default: 0]))
        let accuracyMultiplier = accuracyStage >= 0 ? Double(3 + accuracyStage) / 3 : 3 / Double(3 - accuracyStage)
        let weatherHits = move.moveId == 87 && activeWeather == "rain" || move.moveId == 59 && activeWeather == "hail"
        let accuracy: Int? = handler == "ohko" ? 30 + user.progression.profile.level - target.progression.profile.level : move.moveId == 87 && activeWeather == "sun" ? 50 : rule?.accuracy
        if user.ability?.identifier != "no-guard", targetAbility != "no-guard", !weatherHits, let accuracy, Double(random.next(100)) >= Double(accuracy) * accuracyMultiplier * (user.ability?.identifier == "compound-eyes" ? 1.3 : 1) * (targetAbility == "sand-veil" && activeWeather == "sandstorm" ? 0.8 : 1) * (targetAbility == "tangled-feet" && targetConditions["confusion"] != nil ? 0.5 : 1) {
            if handler == "spit-up" { LocalMoveEffects.clearStockpile(conditions: &ownConditions, stages: &ownStages) }
            logs.append("공격은 빗나갔다!"); return
        }
        if let rule, LocalMoveEffects.apply(rule, user: &user, target: &target, own: &ownConditions, other: &targetConditions,
                                            ownStages: &ownStages, otherStages: &targetStages, random: &random, logs: &logs) { return }
        if handler == "rest", LocalAbilityEffects.prevents(.sleep, ability: user.ability?.identifier) || user.ability?.identifier == "leaf-guard" && activeWeather == "sun" { logs.append("그러나 실패했다!"); return }
        if handler == "rest" { user.hp = user.maxHP; user.status = .sleep; ownConditions["sleep"] = 3; ownConditions.removeValue(forKey: "toxic"); return }
        if handler == "heal" {
            let amount = [234, 235, 236].contains(move.moveId ?? -1) ? (activeWeather == "sun" ? user.maxHP * 2 / 3 : activeWeather == nil ? user.maxHP / 2 : user.maxHP / 4) : user.maxHP * (rule?.healing ?? 50) / 100
            user.hp = min(user.maxHP, user.hp + max(1, amount)); return
        }
        if handler == "reset-stages" { ownStages = [:]; targetStages = [:]; return }
        if handler == "splash" { logs.append("그러나 아무 일도 일어나지 않았다!"); return }
        let type = move.type ?? "normal"
        let absorbs = (type == "water" && ["water-absorb", "dry-skin"].contains(targetAbility ?? "")) || (type == "electric" && targetAbility == "volt-absorb")
        if absorbs {
            target.hp = min(target.maxHP, target.hp + max(1, target.maxHP / 4))
            logs.append("상대의 특성으로 HP가 회복되었다!"); return
        }
        if (type == "ground" && targetAbility == "levitate") || (targetAbility == "soundproof" && LocalBattleCatalog.abilities.soundMoves.contains(move.moveId ?? -1)) {
            logs.append("상대의 특성으로 효과가 없다!"); return
        }
        if type == "fire" && targetAbility == "flash-fire" {
            targetStages["flash-fire"] = 1
            logs.append("상대의 타오르는불꽃이 발동했다!"); return
        }
        let effectiveness = slot == nil ? 1 : LocalAbilityEffects.effectiveness(type: type, user: user, target: target)
        if handler == "ohko" {
            guard user.progression.profile.level >= target.progression.profile.level, targetAbility != "sturdy", effectiveness > 0 else { logs.append("효과가 없다!"); return }
            if targetConditions["endure"] == nil { target.hp = 0 } else { target.hp = min(1, target.hp) }
            logs.append("일격필살!"); return
        }
        var damage = 0
        if move.power > 0 || handler.hasPrefix("fixed") || ["half-hp", "endeavor", "spit-up", "flail", "wring-out", "trump-card"].contains(handler) {
            let special = move.damageClass == "special"
            var attack = Double(user.serverStats?.values[special ? 3 : 1] ?? 10) * stage(ownStages[special ? "special-attack" : "attack", default: 0])
            if !special, user.status != nil, user.ability?.identifier == "guts" { attack *= 1.5 }
            var defense = Double(target.serverStats?.values[special ? 4 : 2] ?? 10) * stage(targetStages[special ? "special-defense" : "defense", default: 0])
            if special, activeWeather == "sandstorm", LocalBattleCatalog.types(target).contains("rock") { defense *= 1.5 }
            var power = handler == "spit-up" ? 100 * ownConditions["stockpile", default: 0] : handler == "brine" && target.hp * 2 <= target.maxHP ? move.power * 2 : move.power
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
            if let charging = targetConditions["charging-move"],
               charging == 91 && [89, 222].contains(move.moveId ?? -1) || charging == 291 && [57, 250].contains(move.moveId ?? -1) || charging == 340 && [16, 239].contains(move.moveId ?? -1) { power *= 2 }
            let rivalry = user.ability?.identifier == "rivalry" && user.gender != .genderless && target.gender != .genderless ? (user.gender == target.gender ? 1.25 : 0.75) : 1.0
            let ironFist = user.ability?.identifier == "iron-fist" && LocalBattleCatalog.abilityMetadata.punchMoves.contains(move.moveId ?? -1) ? 1.2 : 1.0
            let reckless = user.ability?.identifier == "reckless" && (rule?.drain ?? 0) < 0 && slot != nil ? 1.2 : 1.0
            let base = rivalry * ironFist * reckless * Double(2 * user.progression.profile.level / 5 + 2) * Double(power) * (slot == nil ? 1 : LocalAbilityEffects.powerMultiplier(user, type: type, power: power)) * (targetAbility == "thick-fat" && ["fire", "ice"].contains(type) ? 0.5 : 1) * attack / max(1, defense) / 50 + 2
            let stab = slot != nil && LocalBattleCatalog.types(user).contains(type) ? (user.ability?.identifier == "adaptability" ? 2.0 : 1.5) : 1.0
            let criticalStage = min(4, (rule?.critStage ?? 0) + ownConditions["focus-energy", default: 0])
            let critical = random.next([16, 8, 4, 3, 2][criticalStage]) == 0 && !["battle-armor", "shell-armor"].contains(targetAbility ?? "") ? (user.ability?.identifier == "sniper" ? 3.0 : 2.0) : 1.0
            let burn = !special && user.status == .burn && user.ability?.identifier != "guts" ? 0.5 : 1.0
            let flash = type == "fire" && ownStages["flash-fire"] == 1 ? 1.5 : 1.0
            let drySkin = type == "fire" && targetAbility == "dry-skin" ? 1.25 : 1.0
            let charge = type == "electric" && ownConditions["charge"] != nil ? 2.0 : 1.0
            let screen = targetConditions[special ? "light-screen" : "reflect"] != nil && critical == 1 ? 0.5 : 1.0
            let weatherMultiplier = activeWeather == "rain" ? (type == "water" ? 1.5 : type == "fire" ? 0.5 : 1) : activeWeather == "sun" ? (type == "fire" ? 1.5 : type == "water" ? 0.5 : 1) : 1
            let filter = targetAbility == "filter" && effectiveness > 1 ? 0.75 : 1.0
            let tintedLens = user.ability?.identifier == "tinted-lens" && effectiveness > 0 && effectiveness < 1 ? 2.0 : 1.0
            damage = effectiveness == 0 ? 0 : max(1, Int(base * filter * tintedLens * stab * effectiveness * critical * burn * flash * drySkin * charge * screen * weatherMultiplier * Double(85 + random.next(16)) / 100))
            if effectiveness > 0 {
                if handler == "fixed-20" { damage = 20 }
                if handler == "fixed-40" { damage = 40 }
                if handler == "fixed-level" { damage = user.progression.profile.level }
                if handler == "half-hp" { damage = max(1, target.hp / 2) }
                if handler == "endeavor" { damage = max(0, target.hp - user.hp); if damage == 0 { logs.append("그러나 실패했다!") } }
                if handler == "double" { damage *= 2 }
                if handler == "multi" { damage *= user.ability?.identifier == "skill-link" ? 5 : [2, 2, 2, 3, 3, 3, 4, 5][random.next(8)] }
            }
            if handler == "false-swipe" || targetConditions["endure"] != nil { damage = min(damage, max(0, target.hp - 1)) }
            damage = min(damage, target.hp)
            target.hp -= damage
            targetConditions["damage-this-turn", default: 0] += damage
            if damage > 0 {
                LocalAbilityLifecycle.afterHit(user: &user, target: &target, move: move, targetAbility: target.ability?.identifier,
                    own: &ownConditions, other: &targetConditions, targetStages: &targetStages, critical: critical > 1,
                    random: &random, weather: activeWeather, logs: &logs)
            }
            if handler == "wake-up-slap", damage > 0, target.status == .sleep { target.status = nil; targetConditions.removeValue(forKey: "sleep") }
            if effectiveness == 0 { logs.append("효과가 없는 것 같다…") }
            else if effectiveness > 1 { logs.append("효과가 굉장했다!") }
            else if effectiveness < 1 { logs.append("효과가 별로인 듯하다…") }
            let drain = rule?.drain ?? 0
            if drain > 0 && damage > 0 {
                let amount = max(1, damage * drain / 100)
                user.hp = targetAbility == "liquid-ooze" ? max(0, user.hp - amount) : min(user.maxHP, user.hp + amount)
            }
            if drain < 0 && damage > 0 && !["rock-head", "magic-guard"].contains(user.ability?.identifier ?? "") { user.hp = max(0, user.hp - max(1, damage * -drain / 100)) }
            if slot == nil { user.hp = max(0, user.hp - max(1, user.maxHP / 4)) }
            if handler == "self-faint" { user.hp = 0 }
            if damage > 0, [168, 343].contains(move.moveId ?? -1) {
                if LocalAbilityLifecycle.steal(from: &target, to: &user, ignoringAbility: user.ability?.identifier == "mold-breaker") { logs.append("상대의 도구를 빼앗았다!") }
            }
            if damage > 0, move.moveId == 282, targetAbility != "sticky-hold" { target.heldItem = nil }
            if handler == "recharge", damage > 0 { ownConditions["recharge"] = 1 }
            if handler == "trap", damage > 0, target.hp > 0, targetConditions["trap"] == nil { targetConditions["trap"] = 2 + random.next(4) }
            if handler == "spit-up" { LocalMoveEffects.clearStockpile(conditions: &ownConditions, stages: &ownStages) }
            if type == "electric" { ownConditions.removeValue(forKey: "charge") }
            if !blocksSecondary, targetAbility != "inner-focus", damage > 0, target.hp > 0, targetConditions["acted"] == nil, random.next(100) < LocalAbilityEffects.effectChance(rule?.flinchChance ?? 0, user: user) { targetConditions["flinch"] = 1 }
            if !blocksSecondary, handler == "tri-attack", damage > 0, target.hp > 0, target.status == nil, random.next(100) < LocalAbilityEffects.effectChance(20, user: user) {
                let status: BattleStatus = [.paralysis, .burn, .freeze][random.next(3)]
                let types = LocalBattleCatalog.types(target)
                if LocalAbilityLifecycle.canInflict(status, on: target, ability: targetAbility, weather: activeWeather), !(status == .burn && types.contains("fire") || status == .freeze && types.contains("ice")) { target.status = status }
            }
        }
        guard let rule else { return }
        if (!blocksSecondary || rule.selfStats), !rule.statChanges.isEmpty, random.next(100) < LocalAbilityEffects.effectChance(rule.statChance == 0 ? 100 : rule.statChance, user: user), rule.selfStats || effectiveness > 0 {
            for change in rule.statChanges {
                if rule.selfStats { ownStages[change.stat] = min(6, max(-6, ownStages[change.stat, default: 0] + change.change)) }
                else if change.change >= 0 || !LocalAbilityEffects.preventsDrop(change.stat, ability: targetAbility) { targetStages[change.stat] = min(6, max(-6, targetStages[change.stat, default: 0] + change.change)) }
            }
        }
        if handler == "minimize" { ownConditions["minimize"] = 1 }
        if handler == "charge" { ownConditions["charge"] = 2 }
        if handler == "memento" { user.hp = 0 }
        if !blocksSecondary, targetAbility != "own-tempo", rule.ailment == "confusion", target.hp > 0, targetConditions["confusion"] == nil,
           random.next(100) < LocalAbilityEffects.effectChance(rule.ailmentChance == 0 ? 100 : rule.ailmentChance, user: user) {
            targetConditions["confusion"] = 2 + random.next(4); logs.append("상대는 혼란에 빠졌다!")
        }
        if !blocksSecondary, target.hp > 0, target.status == nil, effectiveness > 0,
           let ailment = rule.ailment, let status = BattleStatus(rawValue: ailment),
           random.next(100) < LocalAbilityEffects.effectChance(rule.ailmentChance == 0 ? 100 : rule.ailmentChance, user: user) {
            let types = LocalBattleCatalog.types(target)
            let immune = status == .poison && (types.contains("poison") || types.contains("steel")) || status == .burn && types.contains("fire") || status == .freeze && types.contains("ice")
            if !immune && LocalAbilityLifecycle.canInflict(status, on: target, ability: targetAbility, weather: activeWeather) {
                target.status = status
                if targetAbility == "synchronize", [.poison, .burn, .paralysis].contains(status), LocalAbilityLifecycle.canInflict(status, on: user, ability: user.ability?.identifier, weather: activeWeather) {
                    user.status = status; logs.append("싱크로로 상태 이상이 옮겨졌다!")
                }
                if status == .sleep { targetConditions["sleep"] = 2 + random.next(4) }
                if rule.effectId == 34 || rule.effectId == 203 { targetConditions["toxic"] = 1 }
            }
        }
    }
}
