import Foundation

/// HGSS single-battle effects implemented by the local runtime.
enum LocalAbilityEffects {
    static let supported: Set<String> = [
        "battle-armor", "shell-armor", "volt-absorb", "water-absorb", "flash-fire", "levitate", "soundproof", "mold-breaker", "dry-skin",
        "overgrow", "blaze", "torrent", "swarm", "guts", "thick-fat", "adaptability", "technician", "tinted-lens", "filter",
        "sniper", "skill-link", "rock-head", "compound-eyes", "swift-swim", "chlorophyll", "limber", "insomnia", "vital-spirit",
        "immunity", "water-veil", "own-tempo", "inner-focus", "clear-body", "keen-eye", "hyper-cutter", "shield-dust",
        "serene-grace", "pressure",
        "stench", "sturdy", "damp", "sand-veil", "static", "oblivious", "cloud-nine", "intimidate", "effect-spore",
        "synchronize", "natural-cure", "lightning-rod", "illuminate", "trace", "poison-point", "magnet-pull",
        "early-bird", "flame-body", "run-away", "pickup", "cute-charm", "sticky-hold", "shed-skin", "liquid-ooze",
        "arena-trap", "tangled-feet", "rivalry", "anger-point", "download", "iron-fist", "hydration", "magic-guard",
        "no-guard", "leaf-guard", "forewarn", "scrappy", "reckless",
        // Johto species (plan 2026-12-17-johto-stage2-foundation Task 6).
        "speed-boost", "suction-cups", "shadow-tag", "huge-power", "magma-armor", "sand-stream", "hustle", "steadfast",
        "snow-cloak", "gluttony", "solar-power", "quick-feet", "super-luck", "frisk"
    ]

    static func weather(_ weather: BattleWeatherState?, _ first: GamePokemon, _ second: GamePokemon) -> String? {
        [first.ability?.identifier, second.ability?.identifier].contains("cloud-nine") ? nil : weather?.kind
    }

    static func copiedAbility(_ pet: GamePokemon, conditions: [String: Int]) -> GameAbility? {
        let ability: GameAbility?
        if let id = conditions["ability-override"] ?? conditions["traced-ability"],
           let entry = LocalBattleCatalog.abilities.abilities.first(where: { $0.id == id }) {
            ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: pet.serverStats?.dexNumber ?? 0, slot: 0,
                abilityId: id, identifier: entry.identifier, displayName: entry.displayName, supported: supported.contains(entry.identifier))
        } else { ability = pet.ability }
        // GetBattlerAbility: GastroAcid never suppresses Multitype; Gravity and
        // Ingrain suppress Levitate independently of the underlying ability field.
        if conditions["ability-suppressed"] != nil, ability?.identifier != "multitype" { return nil }
        if ability?.identifier == "levitate", conditions["gravity"] != nil || conditions["ingrain"] != nil { return nil }
        return ability
    }

    static func effectiveness(type: String, user: GamePokemon, target: GamePokemon, userConditions: [String:Int] = [:], targetConditions: [String:Int] = [:]) -> Double {
        LocalAdvancedSupportEffects.effectiveTypes(target,conditions:targetConditions).reduce(1.0) { value, defense in
            if user.ability?.identifier == "scrappy" || targetConditions["foresight"] != nil, defense == "ghost", ["normal", "fighting"].contains(type) { return value }
            if type == "psychic", defense == "dark", targetConditions["miracle-eye"] != nil { return value }
            if type == "ground", defense == "flying", LocalAdvancedSupportEffects.grounded(target,conditions:targetConditions) { return value }
            let factor = LocalBattleCatalog.battle.matchups.first { $0.attack == type && $0.defense == defense }?.factor ?? 100
            return value * Double(factor) / 100
        }
    }

    static func absorbs(_ type: String, ability: String?) -> Bool {
        (type == "water" && (ability == "water-absorb" || ability == "dry-skin"))
            || (type == "electric" && ability == "volt-absorb")
    }

    static func avoidsGround(_ target: GamePokemon, ability: String?, conditions: [String: Int]) -> Bool {
        (ability == "levitate" || conditions["magnet-rise"] != nil)
            && !LocalAdvancedSupportEffects.grounded(target, conditions: conditions)
    }

    static func ppCost(_ move: GameMove, target: GamePokemon) -> Int {
        guard target.ability?.identifier == "pressure",
              let rule = LocalBattleCatalog.battle.moves.first(where: { $0.id == move.moveId }), !rule.selfStats else { return 1 }
        let selfOrField: Set<String> = ["heal", "rest", "splash", "light-screen", "reflect", "focus-energy", "protect", "endure", "ingrain", "aqua-ring", "refresh", "stockpile", "swallow", "charge", "rain", "sun", "sandstorm", "hail", "reset-stages"]
        // Heal Bell targets the user's side (RANGE_USER_SIDE in ov12_0224B1FC).
        return selfOrField.contains(rule.handler) || rule.id == 215 ? 1 : 2
    }

    static func lowHPBoost(_ user: GamePokemon, type: String) -> Double {
        let boostedType = ["overgrow": "grass", "blaze": "fire", "torrent": "water", "swarm": "bug"][user.ability?.identifier ?? ""]
        return user.hp > 0 && user.hp * 3 <= user.maxHP && boostedType == type ? 1.5 : 1
    }

    static func powerMultiplier(_ user: GamePokemon, type: String, power: Int) -> Double {
        lowHPBoost(user, type: type) * (user.ability?.identifier == "technician" && power <= 60 ? 1.5 : 1)
    }

    static func speedMultiplier(_ user: GamePokemon, weather: String?) -> Double {
        if user.ability?.identifier == "swift-swim" && weather == "rain" { return 2 }
        if user.ability?.identifier == "chlorophyll" && weather == "sun" { return 2 }
        return 1
    }

    /// Paralysis quarters Speed, but Quick Feet raises a Pokémon with any status by half instead (ov12_0224E4FC.c:1056).
    static func statusSpeedMultiplier(_ pet: GamePokemon) -> Double {
        if pet.ability?.identifier == "quick-feet", pet.status != nil { return 1.5 }
        return pet.status == .paralysis ? 0.25 : 1
    }

    static func prevents(_ status: BattleStatus, ability: String?) -> Bool {
        switch status {
        case .paralysis: ability == "limber"
        case .sleep: ability == "insomnia" || ability == "vital-spirit"
        case .poison: ability == "immunity"
        case .burn: ability == "water-veil"
        case .freeze: ability == "magma-armor"
        }
    }

    static func preventsDrop(_ stat: String, ability: String?) -> Bool {
        ability == "clear-body" || ability == "keen-eye" && stat == "accuracy" || ability == "hyper-cutter" && stat == "attack"
    }

    static func effectChance(_ chance: Int, user: GamePokemon) -> Int {
        min(100, chance * (user.ability?.identifier == "serene-grace" ? 2 : 1))
    }
}

extension GamePokemon {
    mutating func refreshLocalAbilitySupport() {
        guard let old = ability, old.catalogVersion == "local-abilities-v1" else { return }
        ability = GameAbility(catalogVersion: old.catalogVersion, dexNumber: old.dexNumber, slot: old.slot,
                              abilityId: old.abilityId, identifier: old.identifier, displayName: old.displayName,
                              supported: LocalAbilityEffects.supported.contains(old.identifier))
    }
}
