import Foundation

enum LocalAbilityLifecycle {
    static func effective(_ pokemon: GamePokemon, conditions: [String: Int]) -> String? {
        LocalAbilityEffects.copiedAbility(pokemon,conditions:conditions)?.identifier
    }

    /// TryAbilityOnEntry (overlay_12_0224E4FC.c): each kind of entry ability resolves for every battler that just
    /// entered, faster first, before the next kind: Trace, weather (Sand Stream), Intimidate, Download, Forewarn, Frisk,
    /// Mold Breaker, Pressure. (Drizzle, Drought, Snow Warning, Anticipation and Slow Start belong to no species here;
    /// Cloud Nine has no message.)
    /// Intimidate and Download go through UpdateStatStage (subscript_0012): the stat animation, then the message, or
    /// the blocked message when an ability prevents the drop or the stage is already at its limit.
    static func entries(player: GamePokemon, opponent: GamePokemon, playerFirst: Bool,
                        playerConditions: inout [String: Int], opponentConditions: inout [String: Int],
                        playerStages: inout [String: Int], opponentStages: inout [String: Int], weather: inout BattleWeatherState?,
                        logs: inout [String], statChanges: inout [Int: LocalBattleStatChange]) {
        var entering: [Bool] = []
        for isPlayer in playerFirst ? [true, false] : [false, true] {
            if isPlayer, playerConditions["ability-entered"] == nil { playerConditions["ability-entered"] = 1; entering.append(true) }
            if !isPlayer, opponentConditions["ability-entered"] == nil { opponentConditions["ability-entered"] = 1; entering.append(false) }
        }
        guard !entering.isEmpty else { return }
        func pokemon(_ isPlayer: Bool) -> GamePokemon { isPlayer ? player : opponent }
        func name(_ isPlayer: Bool) -> String { PokemonDisplayName.name(of: pokemon(isPlayer)) }
        func ability(_ isPlayer: Bool) -> String? {
            let traced = (isPlayer ? playerConditions : opponentConditions)["traced-ability"] != nil
            return (traced ? pokemon(!isPlayer) : pokemon(isPlayer)).ability?.identifier
        }
        func stage(_ isPlayer: Bool, _ stat: String) -> Int { (isPlayer ? playerStages : opponentStages)[stat, default: 0] }
        func change(_ isPlayer: Bool, _ stat: String, by amount: Int, message: String) {
            let before = stage(isPlayer, stat), after = min(6, max(-6, before + amount))
            if isPlayer { playerStages[stat] = after } else { opponentStages[stat] = after }
            statChanges[logs.count] = .init(isPlayer: isPlayer, stat: stat, amount: after - before)
            logs.append(message)
        }
        for side in entering where pokemon(side).ability?.identifier == "trace" {
            guard let other = pokemon(!side).ability, other.identifier != "trace" else { continue }
            if side { playerConditions["traced-ability"] = other.abilityId } else { opponentConditions["traced-ability"] = other.abilityId }
            logs.append(L10n.t("{pokemon|은/는} {target}의 {other|을/를} 트레이스했다!", ["pokemon": name(side), "target": name(!side), "other": other.localizedName]))
        }
        // Case 2: Sand Stream sets a sandstorm that does not end, unless such a sandstorm is already up
        // (FIELD_CONDITION_SANDSTORM_PERMANENT); a sandstorm from the move becomes the lasting one.
        for side in entering where ability(side) == "sand-stream" && pokemon(side).hp > 0 {
            guard !(weather?.kind == "sandstorm" && weather?.permanent == true) else { continue }
            weather = BattleWeatherState(kind: "sandstorm", remainingTurns: 5, permanent: true)
            logs.append(L10n.t("{pokemon}의 모래날림으로\n모래바람이 불기 시작했다!", ["pokemon": name(side)])) // subscript_0184, msg_0197_00695
        }
        for side in entering where ability(side) == "intimidate" && pokemon(!side).hp > 0 {
            let target = !side, targetAbility = ability(target)
            if LocalAbilityEffects.preventsDrop("attack", ability: targetAbility) {
                logs.append(L10n.t("{name}의 {ability} 때문에\n능력이 떨어지지 않는다!", ["name": name(target), "ability": LocalStatusEffect.abilityName(targetAbility ?? "")]))
            } else if stage(target, "attack") <= -6 {
                logs.append(L10n.t("{pokemon}의 {stat|이/가} 더 이상 떨어지지 않는다!", ["pokemon": name(target), "stat": LocalBattleStatChange.name("attack")]))
            } else {
                change(target, "attack", by: -1, message: L10n.t("{pokemon}의 위협으로\n{target}의 공격이 떨어졌다!", ["pokemon": name(side), "target": name(target)]))
            }
        }
        for side in entering where ability(side) == "download" {
            let values = pokemon(!side).serverStats?.values ?? [10, 10, 10, 10, 10, 10]
            func factor(_ stage: Int) -> Double { stage >= 0 ? Double(2 + stage) / 2 : 2 / Double(2 - stage) }
            let defense = Double(values[2]) * factor(stage(!side, "defense"))
            let specialDefense = Double(values[4]) * factor(stage(!side, "special-defense"))
            let stat = defense < specialDefense ? "attack" : "special-attack"
            if stage(side, stat) >= 6 {
                logs.append(L10n.t("{pokemon}의 {stat|이/가} 더 이상 올라가지 않는다!", ["pokemon": name(side), "stat": LocalBattleStatChange.name(stat)]))
            } else {
                change(side, stat, by: 1, message: L10n.t("다운로드로 능력이 올라갔다!"))
            }
        }
        for side in entering where ability(side) == "forewarn" {
            guard let move = pokemon(!side).moves.max(by: { forewarnPower($0) < forewarnPower($1) }) else { continue }
            logs.append(L10n.t("{pokemon}의 예지몽으로\n{move|을/를} 알아냈다!", ["pokemon": name(side), "move": MoveDisplayName.name(for: move)]))
        }
        for side in entering where ability(side) == "frisk" { // subscript_0253, msg_0197_01118
            guard pokemon(!side).hp > 0, let item = pokemon(!side).heldItem else { continue }
            logs.append(L10n.t("{pokemon|은/는} 상대를 통찰해서\n{item|을/를} 찾아냈다!", ["pokemon": name(side), "item": LocalHeldItems.name(item)]))
        }
        for side in entering where ability(side) == "mold-breaker" { // subscript_0177, msg_0197_01087
            logs.append(L10n.t("{pokemon|은/는} 틀깨기다!", ["pokemon": name(side)]))
        }
        for side in entering where ability(side) == "pressure" { // subscript_0285, msg_0197_01238
            logs.append(L10n.t("{pokemon|은/는} 프레셔를 발산하고 있다!", ["pokemon": name(side)]))
        }
    }

    static func forewarnPower(_ move: GameMove) -> Int {
        if [12, 32, 90, 329].contains(move.moveId ?? -1) { return 160 }
        if [68, 243, 368].contains(move.moveId ?? -1) { return 120 }
        return move.power == 0 && move.damageClass != "status" ? 80 : move.power
    }

    static func canInflict(_ status: BattleStatus, on target: GamePokemon, ability: String?, weather: String?) -> Bool {
        guard target.hp > 0, target.status == nil, !LocalAbilityEffects.prevents(status, ability: ability), !(ability == "leaf-guard" && weather == "sun") else { return false }
        let types = LocalBattleCatalog.types(target)
        return !(status == .poison && (types.contains("poison") || types.contains("steel")) || status == .burn && types.contains("fire") || status == .freeze && types.contains("ice"))
    }

    static func afterHit(user: inout GamePokemon, target: inout GamePokemon, move: GameMove, targetAbility: String?, own: inout [String: Int], other: inout [String: Int], targetStages: inout [String: Int], critical: Bool, random: inout LocalBattleRandom, weather: String?, logs: inout [String], onStageChange: (Int, String, Int) -> Void = { _, _, _ in }) {
        if critical, target.hp > 0, targetAbility == "anger-point" {
            let before = targetStages["attack", default: 0]
            if before < 6 {
                targetStages["attack"] = 6
                onStageChange(logs.count, "attack", 6 - before)
                logs.append(L10n.t("{pokemon|은/는} 분노의경혈로\n공격을 최대로 올렸다!", ["pokemon": PokemonDisplayName.name(of: target)]))
            }
        }
        guard LocalBattleCatalog.abilityMetadata.contactMoves.contains(move.moveId ?? -1), user.hp > 0 else { return }
        if targetAbility == "cute-charm", target.hp > 0, user.gender != .genderless, target.gender != .genderless, user.gender != target.gender,
           user.ability?.identifier != "oblivious", own["infatuation"] == nil, random.next(10) < 3 {
            own["infatuation"] = 1; logs.append(L10n.t("헤롱헤롱바디로 상대에게 반했다!"))
        }
        let status: BattleStatus?
        switch targetAbility {
        case "static": status = random.next(10) < 3 ? .paralysis : nil
        case "poison-point": status = random.next(10) < 3 ? .poison : nil
        case "flame-body": status = random.next(10) < 3 ? .burn : nil
        case "effect-spore":
            let roll = random.next(100)
            status = roll < 10 ? .sleep : roll < 20 ? .paralysis : roll < 30 ? .poison : nil
        default: status = nil
        }
        if let status, canInflict(status, on: user, ability: user.ability?.identifier, weather: weather) {
            user.status = status
            if status == .sleep { own["sleep"] = 2 + random.next(4) }
            logs.append(L10n.t("상대의 특성으로 상태 이상에 걸렸다!"))
        }
    }

    /// Set at the end of each turn and dropped on a switch: the Pokémon has been out for a whole turn.
    static let settledKey = "settled"

    /// "{pokemon}'s {ability} raised its {stat}!" for Speed Boost and Steadfast.
    static func abilityRaised(_ pet: GamePokemon, ability: String, stat: String) -> String {
        L10n.t("{pokemon}의 {ability|으로/로}\n{stat|이/가} 올라갔다!", ["pokemon": PokemonDisplayName.name(of: pet),
            "ability": LocalStatusEffect.abilityName(ability), "stat": LocalBattleStatChange.name(stat)])
    }

    /// ov12_02253068: Speed Boost skips the turn its Pokémon came in (fakeOutCount), Shed Skin may cure a status.
    static func endTurn(_ pet: inout GamePokemon, conditions: inout [String: Int], stages: inout [String: Int], weather: String?,
                        random: inout LocalBattleRandom, logs: inout [String], onSpeedBoost: (Int) -> Void = { _ in }) {
        guard pet.hp > 0 else { return }
        let ability = effective(pet, conditions: conditions)
        let settled = conditions.updateValue(1, forKey: settledKey) != nil
        if ability == "speed-boost", settled, stages["speed", default: 0] < 6 {
            stages["speed"] = stages["speed", default: 0] + 1
            onSpeedBoost(logs.count)
            logs.append(abilityRaised(pet, ability: "speed-boost", stat: "speed"))
        }
        guard pet.status != nil else { return }
        if ability == "hydration" && weather == "rain" || ability == "shed-skin" && random.next(10) < 3 {
            pet.status = nil
            conditions.removeValue(forKey: "sleep"); conditions.removeValue(forKey: "toxic")
            logs.append(L10n.t("{pokemon}의 상태가 회복되었다!", ["pokemon": PokemonDisplayName.name(of: pet)]))
        }
    }

    static func trapped(_ user: GamePokemon, by target: GamePokemon) -> Bool {
        if target.hp == 0 { return false }
        if target.ability?.identifier == "shadow-tag" { return user.ability?.identifier != "shadow-tag" }
        if target.ability?.identifier == "magnet-pull" { return LocalBattleCatalog.types(user).contains("steel") }
        if target.ability?.identifier == "arena-trap" { return !LocalBattleCatalog.types(user).contains("flying") && user.ability?.identifier != "levitate" }
        return false
    }
}

extension LocalAbilityLifecycle {
    static func steal(from target: inout GamePokemon, to user: inout GamePokemon, ignoringAbility: Bool = false) -> Bool {
        guard user.heldItem == nil, user.knockedOffItem == nil, let item = target.heldItem, ignoringAbility || target.ability?.identifier != "sticky-hold" else { return false }
        user.heldItem = item; target.heldItem = nil
        return true
    }
}
