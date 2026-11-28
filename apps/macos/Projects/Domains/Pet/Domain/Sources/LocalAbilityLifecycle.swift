import Foundation

enum LocalAbilityLifecycle {
    @discardableResult
    static func consumeSitrusBerry(_ pet: inout GamePokemon, conditions: inout [String: Int], logs: inout [String]) -> Bool {
        guard pet.heldItem == "sitrus-berry", pet.hp > 0, pet.hp * 2 <= pet.maxHP,
              effective(pet, conditions: conditions) != "klutz", conditions["embargo"] == nil,
              conditions["heal-block"] == nil else { return false }
        pet.heldItem = nil
        conditions["recycle-item"] = LocalAdvancedDamageEffects.item("sitrus-berry")?.id
        pet.hp = min(pet.maxHP, pet.hp + max(1, pet.maxHP / 4))
        logs.append(L10n.t("{pokemon|은/는} 자뭉열매로 HP를 회복했다!", ["pokemon": PokemonDisplayName.name(of: pet)]))
        return true
    }
    static func effective(_ pokemon: GamePokemon, conditions: [String: Int]) -> String? {
        LocalAbilityEffects.copiedAbility(pokemon,conditions:conditions)?.identifier
    }

    static func entry(_ user: GamePokemon, target: GamePokemon, own: inout [String: Int], otherStages: inout [String: Int], ownStages: inout [String: Int], logs: inout [String]) {
        guard own["ability-entered"] == nil else { return }
        own["ability-entered"] = 1
        var ability = user.ability?.identifier
        if ability == "trace", let other = target.ability, other.identifier != "trace" {
            own["traced-ability"] = other.abilityId; ability = other.identifier
            logs.append(L10n.t("{pokemon|은/는} {target}의 {other|을/를} 트레이스했다!", ["pokemon": PokemonDisplayName.name(of: user), "target": PokemonDisplayName.name(of: target), "other": other.localizedName]))
        }
        if ability == "intimidate", !LocalAbilityEffects.preventsDrop("attack", ability: target.ability?.identifier) {
            otherStages["attack"] = max(-6, otherStages["attack", default: 0] - 1)
            logs.append(L10n.t("{pokemon}의 위협으로\n{target}의 공격이 떨어졌다!", ["pokemon": PokemonDisplayName.name(of: user), "target": PokemonDisplayName.name(of: target)]))
        }
        if ability == "download" {
            let values = target.serverStats?.values ?? [10, 10, 10, 10, 10, 10]
            func factor(_ stage: Int) -> Double { stage >= 0 ? Double(2 + stage) / 2 : 2 / Double(2 - stage) }
            let defense = Double(values[2]) * factor(otherStages["defense", default: 0])
            let specialDefense = Double(values[4]) * factor(otherStages["special-defense", default: 0])
            let stat = defense < specialDefense ? "attack" : "special-attack"
            ownStages[stat] = min(6, ownStages[stat, default: 0] + 1)
            logs.append(L10n.t("다운로드로 능력이 올라갔다!"))
        }
        if ability == "forewarn", let move = target.moves.max(by: { forewarnPower($0) < forewarnPower($1) }) {
            logs.append(L10n.t("{pokemon}의 예지몽으로\n{move|을/를} 알아냈다!", ["pokemon": PokemonDisplayName.name(of: user), "move": MoveDisplayName.name(for: move)]))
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

    static func endTurn(_ pet: inout GamePokemon, conditions: inout [String: Int], weather: String?, random: inout LocalBattleRandom, logs: inout [String]) {
        guard pet.hp > 0, pet.status != nil else { return }
        let ability = effective(pet, conditions: conditions)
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
    static func pickup(_ pet: inout GamePokemon, random: inout LocalBattleRandom) {
        guard pet.ability?.identifier == "pickup", pet.heldItem == nil, random.next(10) == 0 else { return }
        // HGSS overlay_12_battle_command.s, level bands and cumulative weights.
        let common = ["potion", "antidote", "super-potion", "great-ball", "repel", "escape-rope", "full-heal", "hyper-potion", "ultra-ball", "revive", "rare-candy", "sun-stone", "moon-stone", "heart-scale", "full-restore", "max-revive", "pp-up", "max-elixir"]
        let rare = ["hyper-potion", "nugget", "kings-rock", "full-restore", "ether", "iron-ball", "tm56", "elixir", "tm86", "leftovers", "tm26"]
        let band = min(9, max(0, (pet.progression.profile.level - 1) / 10))
        let roll = random.next(100)
        if roll >= 98 { pet.heldItem = rare[band + 99 - roll] }
        else { pet.heldItem = common[band + ([30, 40, 50, 60, 70, 80, 90, 94, 98].firstIndex { roll < $0 } ?? 8)] }
    }

    static func steal(from target: inout GamePokemon, to user: inout GamePokemon, ignoringAbility: Bool = false) -> Bool {
        guard user.heldItem == nil, let item = target.heldItem, ignoringAbility || target.ability?.identifier != "sticky-hold" else { return false }
        user.heldItem = item; target.heldItem = nil
        return true
    }
}
