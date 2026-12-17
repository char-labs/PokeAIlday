import Foundation

/// HGSS single-battle damage effects. Conditions are saved with the battle.
enum LocalAdvancedDamageEffects {
    static let moveIDs: Set<Int> = [6, 26, 37, 67, 68, 80, 99, 117, 136, 149, 167, 173, 200, 205, 210, 217, 222, 228, 233, 237, 239, 243, 248, 250, 251, 252, 253, 280, 284, 311, 360, 363, 364, 365, 369, 372, 374, 387, 389, 450]
    private static let rampage: Set<Int> = [37, 80, 200]

    struct Item: Decodable {
        let id: Int
        let holdEffectParam: Int
        let pluckEffect: Int
        let flingEffect: Int
        let flingPower: Int
        let naturalGiftPower: Int
        let naturalGiftType: String
        let berry: Bool
    }
    struct Definition: Decodable { let weights: [Int]; let items: [String: Item] }
    static let file = BattleCatalogFile<Definition>("local-advanced-damage-v1")
    static let data = try! file.read()
    static func item(_ identifier: String?) -> Item? { identifier.flatMap { data.items[$0] } }
    static func itemIdentifier(_ id: Int) -> String? { data.items.first { $0.value.id == id }?.key }

    /// HGSS `TryCriticalHit`: the move's stage, Focus Energy (+2), Scope Lens or Razor Claw (+1), Super Luck (+1),
    /// Lucky Punch on Chansey and Stick on Farfetch'd (+2), capped at four. Klutz and Embargo disable the held item.
    static func criticalStage(moveStage: Int, user: GamePokemon, conditions: [String: Int]) -> Int {
        let heldItem = user.ability?.identifier == "klutz" || conditions["embargo"] != nil ? nil : user.heldItem
        let dexNumber = KantoSpecies.species(named: user.battleAppearanceName)?.dexNumber
        let itemStage = ["scope-lens", "razor-claw"].contains(heldItem ?? "") ? 1
            : heldItem == "lucky-punch" && dexNumber == 113 || heldItem == "stick" && dexNumber == 83 ? 2 : 0
        let superLuck = user.ability?.identifier == "super-luck" ? 1 : 0
        return min(4, moveStage + conditions["focus-energy", default: 0] + itemStage + superLuck)
    }

    static func prepareRound(_ conditions: inout [String: Int], plannedMove: GameMove?) {
        conditions.removeValue(forKey: "last-direct-physical")
        conditions.removeValue(forKey: "last-direct-special")
        conditions["active-turns", default: 0] += 1
        conditions["planned-move"] = plannedMove?.moveId ?? 165
        conditions["planned-damaging"] = plannedMove?.damageClass == "status" ? 0 : 1
    }

    /// A frozen Pokémon keeps its rampage: ov12_02252218 has no freeze case, so the counter still runs out.
    static func interrupt(_ conditions: inout [String: Int], keepsRampage: Bool = false) {
        let rampage = keepsRampage && conditions["rampage-turns"] != nil
        for key in ["locked-slot", "locked-move", "rampage-turns", "rollout-count", "uproar-turns", "fury-cutter-chain", "bide-turns", "bide-damage"]
            where !rampage || !["locked-slot", "locked-move", "rampage-turns"].contains(key) { conditions.removeValue(forKey: key) }
    }

    static func failure(move: GameMove, user: GamePokemon, own: [String: Int], other: [String: Int]) -> Bool {
        switch move.moveId {
        case 68: return own["last-direct-physical", default: 0] == 0
        case 243: return own["last-direct-special", default: 0] == 0
        case 173: return user.status != .sleep
        case 248: return other["future-turns"] != nil
        case 252: return own["active-turns", default: 1] > 1
        case 363: return (item(user.heldItem)?.naturalGiftPower ?? 0) == 0 || user.ability?.identifier == "klutz" || own["embargo"] != nil
        case 364: return other["protect"] == nil
        case 374: return (item(user.heldItem)?.flingPower ?? 0) == 0 || user.holdsExpShare || user.ability?.identifier == "klutz" || own["embargo"] != nil
        case 387:
            let others = user.moves.compactMap(\.moveId).filter { $0 != 387 }
            return others.isEmpty || others.contains { own["used-move-\($0)"] == nil }
        case 389: return other["acted"] != nil || other["planned-damaging", default: 0] == 0
        default: return false
        }
    }

    static func begin(move: GameMove, slot: Int?, own: inout [String: Int], random: inout LocalBattleRandom) {
        let id = move.moveId ?? 165
        if id != 99 { own.removeValue(forKey: "rage") }
        if id != 210 { own.removeValue(forKey: "fury-cutter-chain") }
        own["last-used-move"] = id; own["last-used-slot"] = slot
        own["used-move-\(id)"] = 1
        if id == 99 { own["rage"] = 1 }
        if id == 253, own["uproar-turns"] == nil { own["uproar-turns"] = 2 + random.next(4) }
        if id == 205 { own["rollout-count", default: 0] += 1 }
        if id == 210 { own["fury-cutter-chain"] = min(5, own["fury-cutter-chain", default: 0] + 1) }
        if id == 205 || id == 253 { own["locked-slot"] = slot; own["locked-move"] = id }
    }

    static func finish(move: GameMove, successful: Bool, noEffect: Bool = false, user: GamePokemon, own: inout [String: Int], random: inout LocalBattleRandom, logs: inout [String]) {
        let id = move.moveId ?? 0
        if !successful, id == 210 { own.removeValue(forKey: "fury-cutter-chain") }
        if id == 205, !successful || own["rollout-count", default: 0] >= 5 { interrupt(&own) }
        if rampage.contains(id) {
            // effect_script_0027: the rampage starts only on a hit (subscript_0044_Rampage, 2–3 turns). A move without
            // effect ends it without fatigue (ov12_02252218); a miss keeps it going.
            if noEffect { for key in ["rampage-turns", "locked-slot", "locked-move"] { own.removeValue(forKey: key) } }
            else if successful, own["rampage-turns"] == nil {
                own["rampage-turns"] = 2 + random.next(2); own["locked-slot"] = own["last-used-slot"]; own["locked-move"] = id
            }
        }
        if own["uproar-turns"] != nil {
            own["uproar-turns", default: 0] -= 1
            if own["uproar-turns", default: 0] <= 0 {
                for key in ["uproar-turns", "locked-slot", "locked-move"] { own.removeValue(forKey: key) }
            }
        }
    }

    /// HGSS UMC_STATE_RAMPAGE: at the end of each turn the counter drops; at zero subscript_0051_RampageEnd confuses
    /// the Pokémon for 2–5 turns unless it is already confused (Own Tempo prevents it silently). Returns whether it did.
    static func endRampage(_ pet: GamePokemon, conditions: inout [String: Int], random: inout LocalBattleRandom, logs: inout [String]) -> Bool {
        guard pet.hp > 0, let turns = conditions["rampage-turns"] else { return false }
        guard turns <= 1 else { conditions["rampage-turns"] = turns - 1; return false }
        for key in ["rampage-turns", "locked-slot", "locked-move"] { conditions.removeValue(forKey: key) }
        guard conditions["confusion"] == nil, pet.ability?.identifier != "own-tempo" else { return false }
        conditions["confusion"] = 2 + random.next(4)
        logs.append(L10n.t("{pokemon|은/는} 지쳐서 혼란에 빠졌다!", ["pokemon": PokemonDisplayName.name(of: pet)]))
        return true
    }

    /// `weather` is the active weather after Cloud Nine (`LocalAbilityEffects.weather`).
    static func type(move: GameMove, user: GamePokemon, weather: String? = nil) -> String {
        switch move.moveId {
        case 363: return item(user.heldItem)?.naturalGiftType ?? "normal"
        case 237: return hiddenPower(ivs: user.serverStats?.ivs ?? []).type
        // BtlCmd_CalcWeatherBallParams
        case 311: return ["rain": "water", "sandstorm": "rock", "sun": "fire", "hail": "ice"][weather ?? ""] ?? "normal"
        default: return move.type ?? "normal"
        }
    }

    /// BtlCmd_CalcHiddenPowerParams. HGSS reads the IV bits as HP, Attack, Defense, Speed, Sp. Atk, Sp. Def;
    /// the app stores IVs as HP, Attack, Defense, Sp. Atk, Sp. Def, Speed. Type 9 (the mystery type) is skipped.
    static func hiddenPower(ivs: [Int]) -> (power: Int, type: String) {
        guard ivs.count == 6 else { return (30, "fighting") }
        let order = [ivs[0], ivs[1], ivs[2], ivs[5], ivs[3], ivs[4]]
        let bits = { (bit: Int) in order.enumerated().reduce(0) { $0 | (($1.element >> bit) & 1) << $1.offset } }
        let types = ["fighting", "flying", "poison", "ground", "rock", "bug", "ghost", "steel",
                     "fire", "water", "grass", "electric", "psychic", "ice", "dragon", "dark"]
        return (bits(1) * 40 / 63 + 30, types[bits(0) * 15 / 63])
    }

    /// BtlCmd_Present: nil means the move heals the target by a quarter of its maximum HP instead.
    static func presentPower(_ roll: Int) -> Int? {
        roll < 102 ? 40 : roll < 178 ? 80 : roll < 204 ? 120 : nil
    }

    static func magnitude(_ roll: Int) -> (level: Int, power: Int) {
        let index = [5, 15, 35, 65, 85, 95, 100].firstIndex { roll < $0 }!
        return (index + 4, [10, 30, 50, 70, 90, 110, 150][index])
    }

    static func power(move: GameMove, user: GamePokemon, target: GamePokemon, own: [String: Int], other: [String: Int], ownSpeed: Int, targetSpeed: Int, weather: String? = nil, random: inout LocalBattleRandom, logs: inout [String]) -> Int {
        switch move.moveId {
        case 67:
            let dex = KantoSpecies.species(named: target.battleAppearanceName)?.dexNumber ?? 0
            let weight = data.weights.indices.contains(dex) ? data.weights[dex] : 0
            return weight < 100 ? 20 : weight < 250 ? 40 : weight < 500 ? 60 : weight < 1_000 ? 80 : weight < 2_000 ? 100 : 120
        case 68, 243: return 1
        case 205: return 30 * (1 << min(4, max(0, own["rollout-count", default: 1] - 1))) * (own["defense-curl"] == nil ? 1 : 2)
        case 210: return 10 * (1 << min(4, max(0, own["fury-cutter-chain", default: 1] - 1)))
        case 222:
            let result = magnitude(random.next(100))
            logs.append(L10n.t("매그니튜드 {level}!", ["level": "\(result.level)"]))
            return result.power
        case 228: return other["switching-out"] == nil ? move.power : move.power * 2
        case 237: return hiddenPower(ivs: user.serverStats?.ivs ?? []).power
        case 311: return weather == nil ? move.power : move.power * 2
        case 284: return max(1, move.power * user.hp / max(1, user.maxHP)) // BtlCmd_CalcHPFalloffPower
        case 360: return min(150, 1 + 25 * targetSpeed / max(1, ownSpeed))
        case 363: return item(user.heldItem)?.naturalGiftPower ?? 0
        case 372: return other["damage-this-turn", default: 0] > 0 ? move.power * 2 : move.power
        case 374: return item(user.heldItem)?.flingPower ?? 0
        default: return move.power
        }
    }

    static func fixedDamage(_ move: GameMove, own: [String: Int], level: Int, random: inout LocalBattleRandom) -> Int? {
        if move.moveId == 68 { return own["last-direct-physical", default: 0] * 2 }
        if move.moveId == 243 { return own["last-direct-special", default: 0] * 2 }
        // effect_script_0088: level × (Random 10, 5 → 5…15) / 10, at least 1.
        if move.moveId == 149 { return max(1, level * (random.next(11) + 5) / 10) }
        return nil
    }

    static func afterHit(move: GameMove, damage: Int, user: inout GamePokemon, target: inout GamePokemon, own: inout [String: Int], other: inout [String: Int], ownStages: inout [String: Int], targetStages: inout [String: Int], random: inout LocalBattleRandom, logs: inout [String]) {
        guard damage > 0 else { return }
        other[move.damageClass == "special" ? "last-direct-special" : "last-direct-physical"] = damage
        if other["rage"] != nil, target.hp > 0 { targetStages["attack"] = min(6, targetStages["attack", default: 0] + 1) }
        if move.moveId == 6 { own["pay-day-money", default: 0] += user.progression.profile.level * 5; logs.append(L10n.t("주위에 돈이 흩어졌다!")) }
        if move.moveId == 252, target.hp > 0, target.ability?.identifier != "inner-focus" { other["flinch"] = 1 }
        if move.moveId == 250, target.hp > 0, other["trap"] == nil { other["trap"] = 2 + random.next(4); other["trap-move"] = 250 }
        if [365, 450].contains(move.moveId ?? 0), let identifier = target.heldItem, let berry = item(identifier), berry.berry, target.ability?.identifier != "sticky-hold" || user.ability?.identifier == "mold-breaker" {
            target.heldItem = nil
            if user.ability?.identifier != "klutz", own["embargo"] == nil {
                consumeItemEffect(berry, effect: berry.pluckEffect, on: &user, conditions: &own, stages: &ownStages, random: &random)
            }
            logs.append(L10n.t("상대의 나무열매를 먹었다!"))
        }
    }

    static func consumeItemEffect(_ item: Item, effect: Int, on pet: inout GamePokemon, conditions: inout [String: Int], stages: inout [String: Int], random: inout LocalBattleRandom) {
        guard pet.hp > 0 else { return }
        let statuses: [Int: BattleStatus] = [1: .paralysis, 2: .sleep, 3: .poison, 4: .burn, 5: .freeze]
        if let status = statuses[effect], pet.status == status { pet.status = nil; conditions.removeValue(forKey: status == .poison ? "toxic" : "sleep") }
        switch effect {
        case 6:
            if let slot = pet.moves.indices.max(by: { pet.moves[$0].maxPP - pet.moves[$0].pp < pet.moves[$1].maxPP - pet.moves[$1].pp }) { pet.moves[slot].pp = min(pet.moves[slot].maxPP, pet.moves[slot].pp + item.holdEffectParam) }
        case 7: pet.hp = min(pet.maxHP, pet.hp + item.holdEffectParam)
        case 8: conditions.removeValue(forKey: "confusion")
        case 9: pet.status = nil; for key in ["sleep", "toxic", "confusion"] { conditions.removeValue(forKey: key) }
        case 10: pet.hp = min(pet.maxHP, pet.hp + max(1, pet.maxHP * item.holdEffectParam / 100))
        case 11...15:
            pet.hp = min(pet.maxHP, pet.hp + max(1, pet.maxHP / max(1, item.holdEffectParam)))
            let disliked: [Int: Set<String>] = [11: ["bold", "timid", "modest", "calm"], 12: ["adamant", "impish", "jolly", "careful"], 13: ["brave", "relaxed", "quiet", "sassy"], 14: ["naughty", "lax", "naive", "rash"], 15: ["lonely", "hasty", "mild", "gentle"]]
            if disliked[effect]?.contains(pet.serverStats?.nature ?? "hardy") == true { conditions["confusion"] = 2 + random.next(4) }
        case 16...20:
            let key = ["attack", "defense", "speed", "special-attack", "special-defense"][effect - 16]
            stages[key] = min(6, stages[key, default: 0] + 1)
        case 21: conditions["focus-energy"] = 2
        case 22:
            let choices = ["attack", "defense", "speed", "special-attack", "special-defense"].filter { stages[$0, default: 0] < 6 }
            if !choices.isEmpty { let key = choices[random.next(choices.count)]; stages[key] = min(6, stages[key, default: 0] + 2) }
        case 23: conditions["micle-berry"] = 1
        case 24: for key in LocalBattleStatChange.stats where stages[key, default: 0] < 0 { stages[key] = 0 }
        case 25: conditions.removeValue(forKey: "infatuation")
        case 26: if conditions["acted"] == nil, pet.ability?.identifier != "inner-focus" { conditions["flinch"] = 1 }
        case 27...30:
            let status: BattleStatus = effect == 27 ? .paralysis : effect == 30 ? .burn : .poison
            if LocalAbilityLifecycle.canInflict(status, on: pet, ability: pet.ability?.identifier, weather: nil) {
                pet.status = status; if effect == 29 { conditions["toxic"] = 1 }
            }
        default: break
        }
    }

    static func delayedDamage(player: inout GamePokemon, opponent: inout GamePokemon, playerConditions: inout [String: Int], opponentConditions: inout [String: Int], playerStages: [String: Int], opponentStages: [String: Int], weather: BattleWeatherState?, random: inout LocalBattleRandom, gymID: String?, logs: inout [String], onStep: (LocalBattleStep) -> Void) {
        let activeWeather = LocalAbilityEffects.weather(weather, player, opponent)
        for playerSide in [true, false] {
            let attacker = playerSide ? opponent : player
            let attackerStages = playerSide ? opponentStages : playerStages
            let defenderStages = playerSide ? playerStages : opponentStages
            func hit(_ pet: inout GamePokemon, _ conditions: inout [String: Int]) -> Int {
                guard let turns = conditions["future-turns"] else { return 0 }
                if turns > 1 { conditions["future-turns"] = turns - 1; return 0 }
                let damage = conditions.removeValue(forKey: "future-damage") ?? 0
                conditions.removeValue(forKey: "future-turns")
                guard pet.hp > 0 else { return 0 }
                let stage = max(-6, min(6, attackerStages["accuracy", default: 0] - defenderStages["evasion", default: 0]))
                let multiplier = stage >= 0 ? Double(3 + stage) / 3 : 3 / Double(3 - stage)
                let compound = attacker.ability?.identifier == "compound-eyes" ? 1.3 : 1.0
                let evasion = pet.ability?.identifier == "sand-veil" && activeWeather == "sandstorm" ? 0.8 : 1.0
                if attacker.ability?.identifier != "no-guard", pet.ability?.identifier != "no-guard", Double(random.next(100)) >= 90 * multiplier * compound * evasion { return 2 }
                if LocalAdvancedControlEffects.substituteDamage(damage, conditions: &conditions) == nil { pet.hp = max(0, pet.hp - damage) }
                pet.battleSubstitute = conditions["substitute-hp"] != nil
                return 1
            }
            let oldPlayer = player.hp, oldOpponent = opponent.hp
            let oldPlayerSubstitute = player.battleSubstitute, oldOpponentSubstitute = opponent.battleSubstitute
            let hitTarget = playerSide ? hit(&player, &playerConditions) : hit(&opponent, &opponentConditions)
            if hitTarget != 0 {
                let name = PokemonDisplayName.name(of: playerSide ? player : opponent)
                let message = hitTarget == 1 ? L10n.t("{name|은/는} 미래예지의 공격을 받았다!", ["name": name]) : L10n.t("미래예지의 공격은 빗나갔다!")
                logs.append(message)
                let move = hitTarget == 1 ? LocalMoveCatalog.data.moves.first { $0.moveId == 248 } : nil
                onStep(.init(player: player, opponent: opponent, message: message, gymID: gymID, initialPlayerHP: oldPlayer, initialOpponentHP: oldOpponent, move: move, playerActs: !playerSide, animationVariant: 1, initialPlayerSubstitute:oldPlayerSubstitute, initialOpponentSubstitute:oldOpponentSubstitute))
            }
        }
    }

    static func payDayMoney(_ battle: BattleState) -> Int {
        min(65_535, (battle.playerConditions?["pay-day-money"] ?? 0) + (battle.opponentConditions?["pay-day-money"] ?? 0))
    }
}
