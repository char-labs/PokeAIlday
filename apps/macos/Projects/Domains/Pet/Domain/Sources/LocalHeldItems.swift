import Foundation

/// HGSS battle effects of the held items and berries the Battle Frontier sells (docs/specs/2026-11-30-lounge-frontier-bp.md).
/// Parameters are the original `holdEffectParam`s in `local-advanced-damage-v1.json`; sources are named per function.
enum LocalHeldItems {
    /// `GetBattlerHeldItemEffect`: Klutz and Embargo leave a held item without effect.
    static func active(_ pet: GamePokemon, _ conditions: [String: Int]) -> String? {
        LocalAbilityLifecycle.effective(pet, conditions: conditions) == "klutz" || conditions["embargo"] != nil ? nil : pet.heldItem
    }

    static func parameter(_ id: String) -> Int { LocalAdvancedDamageEffects.item(id)?.holdEffectParam ?? 0 }

    static func name(_ id: String) -> String {
        InventoryItem.allCases.first { $0.heldID == id }?.displayName ?? LocalBattleCatalog.abilityMetadata.itemNames[id] ?? id
    }

    static let choiceItems: Set<String> = ["choice-band", "choice-scarf", "choice-specs"]

    /// `ov12` turn order: Choice Scarf multiplies Speed by 15/10.
    static func speedMultiplier(_ pet: GamePokemon, _ conditions: [String: Int]) -> Double {
        active(pet, conditions) == "choice-scarf" ? 1.5 : 1
    }

    /// `CalcMoveDamage`: Choice Band (Attack) and Choice Specs (Sp. Atk) multiply the stat by 150/100.
    static func attackMultiplier(_ pet: GamePokemon, _ conditions: [String: Int], special: Bool) -> Double {
        let item = active(pet, conditions)
        return item == (special ? "choice-specs" : "choice-band") ? 1.5 : 1
    }

    /// `CalcMoveDamage` `HOLD_EFFECT_POWER_UP_PHYS/SPEC`: Muscle Band and Wise Glasses add 10% to the move's power.
    static func power(_ power: Int, _ pet: GamePokemon, _ conditions: [String: Int], special: Bool) -> Int {
        let item = active(pet, conditions)
        guard let item, item == (special ? "wise-glasses" : "muscle-band") else { return power }
        return power * (100 + parameter(item)) / 100
    }

    /// `CalcMoveDamage` `sTypeEnhancingItems`: Metal Coat (`HOLD_EFFECT_STRENGTHEN_STEEL`) adds 20% to Steel moves.
    static func typePower(_ power: Int, _ pet: GamePokemon, _ conditions: [String: Int], type: String) -> Int {
        guard active(pet, conditions) == "metal-coat", type == "steel" else { return power }
        return power * (100 + parameter("metal-coat")) / 100
    }

    /// `HOLD_EFFECT_FLINCH_CHANCE` (battle_controller_player.c, after the hit): King's Rock makes a damaging move flinch
    /// 10% of the time when the move has flag bit 5 in `waza_tbl.narc` (`unkB & (1 << 5)`, read at e1d5a46).
    /// Rolls only for a holder, so battles without the item keep their random sequence.
    static func kingsRockFlinches(_ pet: GamePokemon, _ conditions: [String: Int], moveID: Int?, random: inout LocalBattleRandom) -> Bool {
        guard active(pet, conditions) == "kings-rock" else { return false }
        return random.next(100) < parameter("kings-rock") && kingsRockMoves.contains(moveID ?? 0)
    }

    static let kingsRockMoves: Set<Int> = [
        1, 2, 3, 4, 5, 6, 10, 11, 13, 15, 16, 17, 19, 20, 21, 22, 24, 25, 26, 27, 30, 31, 33, 35,
        36, 37, 38, 42, 49, 55, 56, 57, 63, 64, 65, 66, 67, 69, 70, 75, 76, 80, 82, 83, 88, 89, 91, 98,
        99, 101, 117, 120, 121, 127, 128, 129, 130, 131, 136, 140, 143, 149, 152, 153, 154, 155, 163, 165, 167, 173, 175, 177,
        179, 183, 185, 198, 200, 205, 206, 210, 211, 216, 218, 222, 224, 225, 229, 233, 237, 238, 239, 245, 250, 251, 253, 255,
        279, 280, 283, 284, 291, 292, 301, 307, 308, 309, 311, 314, 315, 318, 324, 325, 327, 328, 330, 331, 332, 333, 337, 338,
        340, 341, 342, 344, 345, 348, 350, 351, 352, 354, 358, 359, 360, 362, 365, 369, 370, 371, 372, 376, 378, 386, 387, 389,
        395, 396, 398, 399, 400, 401, 402, 403, 404, 406, 407, 408, 409, 410, 413, 414, 416, 418, 419, 420, 421, 422, 423, 424,
        425, 426, 427, 428, 429, 430, 431, 434, 435, 436, 437, 438, 439, 440, 441, 442, 443, 444, 447, 449, 450, 451, 452, 453,
        454, 457, 458, 459, 460, 462, 463, 465, 466, 467,
    ]

    /// Expert Belt (`HOLD_EFFECT_POWER_UP_SE`, super-effective only) and Life Orb (`CalcDamageOverall`) on the final damage.
    static func damageMultiplier(_ pet: GamePokemon, _ conditions: [String: Int], effectiveness: Double) -> Double {
        switch active(pet, conditions) {
        case "expert-belt" where effectiveness > 1: Double(100 + parameter("expert-belt")) / 100
        case "life-orb": Double(100 + parameter("life-orb")) / 100
        default: 1
        }
    }

    /// `ov12` accuracy check `HOLD_EFFECT_ACC_REDUCE`: BrightPowder on the target lowers the hit chance by 10%.
    static func accuracyMultiplier(target: GamePokemon, _ conditions: [String: Int]) -> Double {
        active(target, conditions) == "bright-powder" ? Double(100 - parameter("bright-powder")) / 100 : 1
    }

    /// `HOLD_EFFECT_SOMETIMES_PRIORITY`: Quick Claw moves first within its priority one turn in five.
    /// Rolls only for a holder, so battles without the item keep their random sequence.
    static func quickClaw(_ pet: GamePokemon, _ conditions: [String: Int], random: inout LocalBattleRandom) -> Bool {
        guard active(pet, conditions) == "quick-claw" else { return false }
        return random.next(100 / max(1, parameter("quick-claw"))) == 0
    }

    /// Damage-apply step in `battle_controller_player.c`: Focus Band (10% each hit) or Focus Sash (at full HP) leaves 1 HP.
    /// Returns the item that held on; a Focus Sash is used up.
    static func endure(_ pet: inout GamePokemon, conditions: inout [String: Int], damage: Int, random: inout LocalBattleRandom) -> String? {
        let item = active(pet, conditions)
        let holds = item == "focus-band" && random.next(100) < parameter("focus-band") || item == "focus-sash" && pet.hp == pet.maxHP
        guard let item, holds, damage >= pet.hp else { return nil }
        if item == "focus-sash" { consume(&pet, item, conditions: &conditions) }
        return item
    }

    static func endureMessage(_ pet: GamePokemon, item: String) -> String {
        L10n.t("{pokemon|은/는} {item|으로/로} 버텼다!", ["pokemon": PokemonDisplayName.name(of: pet), "item": name(item)])
    }

    /// `HOLD_EFFECT_CHARGE_SKIP`: Power Herb skips a two-turn move's charging turn once.
    static func skipsCharge(_ pet: inout GamePokemon, conditions: inout [String: Int], logs: inout [String]) -> Bool {
        guard active(pet, conditions) == "power-herb" else { return false }
        consume(&pet, "power-herb", conditions: &conditions)
        logs.append(L10n.t("{pokemon|은/는} {item|으로/로}\n힘을 모두 모았다!", ["pokemon": PokemonDisplayName.name(of: pet), "item": name("power-herb")]))
        return true
    }

    /// `CheckItemEffectOnUTurn`: Shell Bell restores 1/8 of the damage dealt, then Life Orb costs 1/10 of max HP.
    static func afterMove(_ pet: inout GamePokemon, conditions: [String: Int], damageDealt: Int, damaging: Bool, logs: inout [String]) -> (before: Int, after: Int)? {
        guard pet.hp > 0, damageDealt > 0 else { return nil }
        let before = pet.hp
        switch active(pet, conditions) {
        case "shell-bell":
            guard pet.hp < pet.maxHP, conditions["heal-block"] == nil else { return nil }
            pet.hp = min(pet.maxHP, pet.hp + max(1, damageDealt / parameter("shell-bell")))
            logs.append(littleHPMessage(pet, item: "shell-bell"))
        case "life-orb":
            guard damaging, LocalAbilityLifecycle.effective(pet, conditions: conditions) != "magic-guard" else { return nil }
            pet.hp = max(0, pet.hp - max(1, pet.maxHP / 10))
            // shortcut: app wording, the HGSS Life Orb line was not traced; check its battle script if wording matters.
            logs.append(L10n.t("{pokemon}의 HP가 조금 줄었다!", ["pokemon": PokemonDisplayName.name(of: pet)]))
        default: return nil
        }
        return (before, pet.hp)
    }

    /// `CheckItemGradualHPRestore`: Leftovers restore 1/16 of max HP at the end of each turn.
    static func leftovers(_ pet: inout GamePokemon, conditions: [String: Int], logs: inout [String]) -> Bool {
        guard active(pet, conditions) == "leftovers", pet.hp > 0, pet.hp < pet.maxHP, conditions["heal-block"] == nil else { return false }
        pet.hp = min(pet.maxHP, pet.hp + max(1, pet.maxHP / 16))
        logs.append(littleHPMessage(pet, item: "leftovers"))
        return true
    }

    /// `TryHeldItemNegativeEffect`: Toxic Orb badly poisons and Flame Orb burns the holder at the end of the turn.
    static func orb(_ pet: inout GamePokemon, conditions: inout [String: Int], weather: String?, logs: inout [String]) -> BattleStatus? {
        let item = active(pet, conditions)
        let status: BattleStatus? = item == "toxic-orb" ? .poison : item == "flame-orb" ? .burn : nil
        guard let status, conditions["safeguard"] == nil,
              LocalAbilityLifecycle.canInflict(status, on: pet, ability: LocalAbilityLifecycle.effective(pet, conditions: conditions), weather: weather) else { return nil }
        pet.status = status
        if status == .poison { conditions["toxic"] = 1 }
        logs.append(LocalStatusEffect.inflicted(status.rawValue, name: PokemonDisplayName.name(of: pet), toxic: status == .poison))
        return status
    }

    /// `TryUseHeldItem`: berries and herbs that fire as soon as their condition holds. Returns whether one was used.
    @discardableResult
    static func use(_ pet: inout GamePokemon, conditions: inout [String: Int], stages: inout [String: Int], logs: inout [String]) -> Bool {
        var known: [String: Int]? = stages
        defer { stages = known ?? stages }
        return use(&pet, conditions: &conditions, knownStages: &known, logs: &logs)
    }

    /// Where the stat stages are not at hand (switch-in, end of turn) White Herb waits for the next move.
    @discardableResult
    static func use(_ pet: inout GamePokemon, conditions: inout [String: Int], logs: inout [String]) -> Bool {
        var known: [String: Int]?
        return use(&pet, conditions: &conditions, knownStages: &known, logs: &logs)
    }

    private static func use(_ pet: inout GamePokemon, conditions: inout [String: Int], knownStages stages: inout [String: Int]?, logs: inout [String]) -> Bool {
        guard pet.hp > 0, let item = active(pet, conditions) else { return false }
        let pokemon = PokemonDisplayName.name(of: pet), itemName = name(item)
        let cures: [String: BattleStatus] = ["cheri-berry": .paralysis, "chesto-berry": .sleep, "pecha-berry": .poison,
                                              "rawst-berry": .burn, "aspear-berry": .freeze]
        switch item {
        case "oran-berry", "sitrus-berry":
            guard pet.hp * 2 <= pet.maxHP, conditions["heal-block"] == nil else { return false }
            let amount = item == "oran-berry" ? parameter(item) : pet.maxHP * parameter(item) / 100
            pet.hp = min(pet.maxHP, pet.hp + max(1, amount))
            logs.append(L10n.t("{pokemon|은/는} {item|으로/로} HP를 회복했다!", ["pokemon": pokemon, "item": itemName]))
        case "leppa-berry":
            guard let slot = pet.moves.indices.first(where: { pet.moves[$0].pp == 0 }) else { return false }
            pet.moves[slot].pp = min(pet.moves[slot].maxPP, parameter(item))
            logs.append(L10n.t("{pokemon|은/는} {item|으로/로}\n{move}의 PP를 회복했다!",
                               ["pokemon": pokemon, "item": itemName, "move": MoveDisplayName.name(for: pet.moves[slot])]))
        case "lum-berry":
            let confused = conditions["confusion"] != nil
            guard pet.status != nil || confused else { return false }
            let status = pet.status
            clearStatus(&pet, conditions: &conditions)
            conditions.removeValue(forKey: "confusion")
            logs.append(status != nil && confused ? L10n.t("{pokemon|은/는} {item|으로/로}\n상태 이상이 나았다!", ["pokemon": pokemon, "item": itemName])
                        : status.map { cureMessage($0, pokemon, itemName) } ?? L10n.t("{pokemon|은/는} {item|으로/로}\n혼란이 풀렸다!", ["pokemon": pokemon, "item": itemName]))
        case "white-herb":
            guard var current = stages else { return false }
            let lowered = LocalBattleStatChange.stats.filter { current[$0, default: 0] < 0 }
            guard !lowered.isEmpty else { return false }
            for stat in lowered { current[stat] = 0 }
            stages = current
            logs.append(L10n.t("{pokemon|은/는} {item|으로/로}\n능력이 원래대로 돌아왔다!", ["pokemon": pokemon, "item": itemName]))
        case "mental-herb":
            guard conditions.removeValue(forKey: "infatuation") != nil else { return false }
            logs.append(L10n.t("{pokemon|은/는} {item|으로/로}\n헤롱헤롱 상태가 나았다!", ["pokemon": pokemon, "item": itemName]))
        default:
            guard let status = cures[item], pet.status == status else { return false }
            clearStatus(&pet, conditions: &conditions)
            logs.append(cureMessage(status, pokemon, itemName))
        }
        consume(&pet, item, conditions: &conditions)
        return true
    }

    /// A used-up item leaves the holder and can come back with Recycle.
    private static func consume(_ pet: inout GamePokemon, _ item: String, conditions: inout [String: Int]) {
        pet.heldItem = nil
        conditions["recycle-item"] = LocalAdvancedDamageEffects.item(item)?.id
    }

    private static func clearStatus(_ pet: inout GamePokemon, conditions: inout [String: Int]) {
        pet.status = nil
        conditions.removeValue(forKey: "sleep"); conditions.removeValue(forKey: "toxic")
    }

    private static func littleHPMessage(_ pet: GamePokemon, item: String) -> String {
        L10n.t("{pokemon|은/는} {item|으로/로}\nHP를 조금 회복했다!", ["pokemon": PokemonDisplayName.name(of: pet), "item": name(item)])
    }

    private static func cureMessage(_ status: BattleStatus, _ pokemon: String, _ itemName: String) -> String {
        let pairs: KeyValuePairs<String, String> = ["pokemon": pokemon, "item": itemName]
        return switch status {
        case .paralysis: L10n.t("{pokemon|은/는} {item|으로/로}\n마비가 나았다!", pairs)
        case .sleep: L10n.t("{pokemon|은/는} {item|으로/로}\n잠에서 깨어났다!", pairs)
        case .poison: L10n.t("{pokemon|은/는} {item|으로/로}\n독이 나았다!", pairs)
        case .burn: L10n.t("{pokemon|은/는} {item|으로/로}\n화상이 나았다!", pairs)
        case .freeze: L10n.t("{pokemon|은/는} {item|으로/로}\n얼음 상태가 나았다!", pairs)
        }
    }
}
