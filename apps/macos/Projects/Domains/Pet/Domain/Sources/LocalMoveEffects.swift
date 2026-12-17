import Foundation

/// Battle-local effects live in Codable BattleState conditions, never in permanent Pokemon stats.
enum LocalMoveEffects {
    static func prepare(_ conditions: inout [String: Int]) {
        for key in ["protect", "endure", "flinch", "acted", "damage-this-turn"] { conditions.removeValue(forKey: key) }
    }

    static func canAct(_ pet: inout GamePokemon, conditions: inout [String: Int], random: inout LocalBattleRandom, logs: inout [String], sleepingMove: Bool = false, thawingMove: GameMove? = nil, onConfusion: (Int) -> Void = { _ in }) -> Bool {
        let name = PokemonDisplayName.name(of: pet)
        conditions["acted"] = 1
        if conditions.removeValue(forKey: "recharge") != nil { logs.append(L10n.t("{name|은/는} 반동으로 움직일 수 없다!", ["name": name])); return false }
        if conditions["flinch"] != nil { logs.append(L10n.t("{name|은/는} 풀이 죽어서 움직일 수 없다!", ["name": name])); return false }
        if pet.status == .sleep {
            let turns = conditions["sleep"] ?? (2 + random.next(4))
            let decrement = pet.ability?.identifier == "early-bird" ? 2 : 1
            if turns > decrement {
                conditions["sleep"] = turns - decrement
                if !sleepingMove { logs.append(L10n.t("{name|은/는} 잠들어 있다!", ["name": name])); return false }
            } else { pet.status = nil; conditions.removeValue(forKey: "sleep") }
        } else { conditions.removeValue(forKey: "sleep") }
        // ov12_0224B528 case 2: THAW_AND_BURN_HIT and RECOIL_BURN_HIT moves are never stopped by the freeze;
        // case 15 then defrosts the user (subscript_0030_DefrostedByMove) once the later checks pass.
        var defrostsByMove = false
        if pet.status == .freeze {
            if random.next(5) == 0 {
                pet.status = nil
                logs.append(L10n.t("{name}의 얼음이 녹았다!", ["name": name])) // HGSS BATTLE_SUBSCRIPT_THAW_OUT
            } else if thawingMove != nil { defrostsByMove = true }
            else { logs.append(L10n.t("{name|은/는} 얼어붙어 있다!", ["name": name])); return false }
        }
        if pet.status == .paralysis && pet.ability?.identifier != "magic-guard" && random.next(4) == 0 { logs.append(L10n.t("{name|은/는} 몸이 저려서 움직일 수 없다!", ["name": name])); return false }
        if conditions["infatuation"] != nil, pet.ability?.identifier != "oblivious", random.next(2) == 0 { logs.append(L10n.t("{name|은/는} 사랑에 빠져 움직일 수 없다!", ["name": name])); return false }
        if let turns = conditions["confusion"] {
            if turns <= 1 {
                conditions.removeValue(forKey: "confusion")
                logs.append(L10n.t("{name|은/는} 혼란에서 벗어났다!", ["name": name]))
            }
            else {
                onConfusion(logs.count)
                logs.append(L10n.t("{name|은/는}\n혼란에 빠져 있다!", ["name": name])) // msg_0197_00150
                conditions["confusion"] = turns - 1
                if random.next(2) == 0 {
                    let attack = pet.serverStats?.values[1] ?? 10, defense = pet.serverStats?.values[2] ?? 10
                    let damage = max(1, ((2 * pet.progression.profile.level / 5 + 2) * 40 * attack / max(1, defense) / 50 + 2) * (85 + random.next(16)) / 100)
                    pet.hp = max(0, pet.hp - damage)
                    logs.append(L10n.t("영문도 모른 채\n자신을 공격했다!")); return false
                }
            }
        }
        if defrostsByMove, let thawingMove {
            pet.status = nil
            logs.append(L10n.t("{name}의 얼음이 {move|으로/로} 녹았다!", ["name": name, "move": MoveDisplayName.name(for: thawingMove)]))
        }
        return true
    }

    /// Returns true when the effect fully resolves the move without the normal damage path.
    static func apply(_ rule: LocalBattleCatalog.Move, user: inout GamePokemon, target: inout GamePokemon,
                      own: inout [String: Int], other: inout [String: Int], ownStages: inout [String: Int], otherStages: inout [String: Int],
                      random: inout LocalBattleRandom, logs: inout [String], names: (user: String, target: String)? = nil, onFailure: () -> Void = {}) -> Bool {
        func failed() { onFailure(); logs.append(L10n.t("그러나 실패했다!")) }
        // Battle text follows HGSS msg_0197, which names the Pokémon (with the wild/foe prefix) in each line.
        let userName = names?.user ?? PokemonDisplayName.name(of: user), targetName = names?.target ?? PokemonDisplayName.name(of: target)
        switch rule.handler {
        case "leech-seed":
            if LocalBattleCatalog.types(target).contains("grass") || other["leech-seed"] != nil { failed() }
            else { other["leech-seed"] = 1; logs.append(L10n.t("{pokemon}에게 씨가 심어졌다!", ["pokemon": targetName])) }
        case "light-screen", "reflect":
            if own[rule.handler] != nil { failed() }
            else { own[rule.handler] = 5; logs.append(rule.handler == "reflect" ? L10n.t("리플렉터로 물리 공격에 강해졌다!") : L10n.t("빛의장막으로 특수 공격에 강해졌다!")) }
        case "focus-energy":
            if own["focus-energy"] != nil { failed() } else { own["focus-energy"] = 2; logs.append(L10n.t("{name|은/는} 급소를 노리기 시작했다!", ["name": userName])) }
        case "ingrain", "aqua-ring":
            if own[rule.handler] != nil { failed() }
            else { own[rule.handler] = 1; logs.append(rule.handler == "ingrain" ? L10n.t("{name|은/는} 뿌리를 박았다!", ["name": userName]) : L10n.t("{name|은/는} 물의 고리로 몸을 감쌌다!", ["name": userName])) }
        case "protect", "endure":
            let streak = min(8, own["protection-streak", default: 0])
            if random.next(1 << streak) != 0 { own["protection-streak"] = 0; failed() }
            else { own[rule.handler] = 1; own["protection-streak"] = streak + 1; logs.append(rule.handler == "protect" ? L10n.t("{name|은/는} 방어 태세를 취했다!", ["name": userName]) : L10n.t("{name|은/는} 공격을 버틸 태세를 취했다!", ["name": userName])) }
        case "refresh":
            if [.poison, .burn, .paralysis].contains(user.status) { user.status = nil; own.removeValue(forKey: "toxic"); logs.append(L10n.t("{name}의 상태 이상이 원래대로 돌아왔다!", ["name": userName])) } else { failed() }
        case "copy-stages": ownStages = otherStages; logs.append(L10n.t("{name|은/는} {target}의 능력 변화를 복사했다!", ["name": userName, "target": targetName]))
        case "swap-offense", "swap-defense":
            for key in rule.handler == "swap-offense" ? ["attack", "special-attack"] : ["defense", "special-defense"] {
                let previous = ownStages[key, default: 0]
                ownStages[key] = otherStages[key, default: 0]; otherStages[key] = previous
            }
            logs.append(rule.handler == "swap-offense" ? L10n.t("{name|은/는} 상대와 공격·특수공격의 능력 변화를 바꿨다!", ["name": userName])
                                                   : L10n.t("{name|은/는} 상대와 방어·특수방어의 능력 변화를 바꿨다!", ["name": userName]))
        case "stockpile":
            guard own["stockpile", default: 0] < 3 else { failed(); return true }
            own["stockpile", default: 0] += 1
            for key in ["defense", "special-defense"] {
                let before = ownStages[key, default: 0]
                ownStages[key] = min(6, before + 1)
                own["stockpile-\(key)", default: 0] += ownStages[key, default: 0] - before
            }
            logs.append(L10n.t("{name|은/는} {count}개 비축했다!", ["name": userName, "count": "\(own["stockpile", default: 0])"]))
        case "swallow":
            guard let count = own["stockpile"], count > 0, user.hp < user.maxHP else { failed(); return true }
            user.hp = min(user.maxHP, user.hp + max(1, user.maxHP / (count == 3 ? 1 : count == 2 ? 2 : 4)))
            clearStockpile(conditions: &own, stages: &ownStages)
            logs.append(L10n.t("비축한 힘으로 HP를 회복했다!"))
        default: return false
        }
        return true
    }

    static func clearStockpile(conditions: inout [String: Int], stages: inout [String: Int]) {
        for key in ["defense", "special-defense"] {
            stages[key] = max(-6, stages[key, default: 0] - conditions.removeValue(forKey: "stockpile-\(key)", default: 0))
        }
        conditions.removeValue(forKey: "stockpile")
    }

    static func residual(_ pet: inout GamePokemon, recipient: inout GamePokemon, conditions: inout [String: Int], logs: inout [String],
                         onPage: (LocalResidualPage) -> Void = { _ in }) {
        let name = PokemonDisplayName.name(of: pet)
        // Each effect prints one line; record the HPs around it so playback can animate it on its own page.
        func page(_ animation: Int, _ order: LocalBattleResidualFeedback.Order, _ message: String, apply: (inout GamePokemon, inout GamePokemon) -> Void) {
            let before = (pet: pet.hp, recipient: recipient.hp)
            apply(&pet, &recipient)
            onPage(.init(log: logs.count, battleAnimationID: animation, order: order, before: before, after: (pet.hp, recipient.hp)))
            logs.append(message)
        }
        if pet.status != .poison { conditions.removeValue(forKey: "toxic") }
        if pet.hp > 0, conditions["leech-seed"] != nil, recipient.hp > 0, pet.ability?.identifier != "magic-guard" {
            page(32, .drainBeforeMessage, L10n.t("{name|은/는} 씨뿌리기로 체력을 빼앗겼다!", ["name": name])) { pet, recipient in
                let damage = min(pet.hp, max(1, pet.maxHP / 8)); pet.hp -= damage
                if pet.ability?.identifier == "liquid-ooze" { recipient.hp = max(0, recipient.hp - damage) }
                else { recipient.hp = min(recipient.maxHP, recipient.hp + damage) }
            }
        }
        if pet.hp > 0, pet.status == .poison || pet.status == .burn, pet.ability?.identifier != "magic-guard" {
            let count = conditions["toxic"]
            let damage = pet.status == .poison && count != nil ? max(1, pet.maxHP * count! / 16) : max(1, pet.maxHP / 8)
            if let count { conditions["toxic"] = min(15, count + 1) }
            page(pet.status == .poison ? 2 : 3, .messageFirst,
                 pet.status == .poison ? L10n.t("{name|은/는} 독에 의해 데미지를 입었다!", ["name": name])
                                       : L10n.t("{name|은/는} 화상에 의해 데미지를 입었다!", ["name": name])) { pet, _ in
                pet.hp = max(0, pet.hp - damage)
            }
        }
        if pet.hp > 0 {
            for key in ["aqua-ring", "ingrain"] where conditions[key] != nil && pet.hp < pet.maxHP {
                page(key == "ingrain" ? 40 : 14, key == "ingrain" ? .animationFirst : .messageFirst,
                     L10n.t("{name}의 HP가 회복되었다!", ["name": name])) { pet, _ in
                    pet.hp = min(pet.maxHP, pet.hp + max(1, pet.maxHP / 16))
                }
            }
            if conditions["trap", default: 0] > 0, recipient.hp > 0 {
                page(LocalBattleResidualFeedback.bindAnimation(moveID: conditions["trap-move"]), .animationFirst,
                     L10n.t("{name|은/는} 조여 오는 공격에 상처를 입었다!", ["name": name])) { pet, _ in
                    pet.hp = max(0, pet.hp - max(1, pet.maxHP / 16))
                }
            } else { conditions.removeValue(forKey: "trap") }
        }
        for key in ["light-screen", "reflect", "charge", "trap"] {
            if let count = conditions[key] {
                if count <= 1 { conditions.removeValue(forKey: key) } else { conditions[key] = count - 1 }
            }
        }
    }

    /// UFC weather state: `--weatherTurns == 0` ends without residual effects; otherwise WeatherContinue
    /// shows its message and animation, then applies effects in speed order (cloud-nine suppresses only effects).
    static func weatherResidual(player: inout GamePokemon, opponent: inout GamePokemon, weather: inout BattleWeatherState?, gymID: String?, playerFirst: Bool = true, logs: inout [String], onStep: (LocalBattleStep) -> Void) {
        guard let current = weather else { return }
        guard current.remainingTurns > 1 else {
            weather = nil
            let message = WeatherDialogue.ends(current.kind)
            logs.append(message)
            onStep(.init(player: player, opponent: opponent, message: message, gymID: gymID, weather: .init(kind: current.kind, phase: .ends)))
            return
        }
        if current.permanent != true {
            weather = BattleWeatherState(kind: current.kind, remainingTurns: current.remainingTurns - 1)
        }
        let message = WeatherDialogue.continues(current.kind)
        logs.append(message)
        onStep(.init(player: player, opponent: opponent, message: message, gymID: gymID, weather: .init(kind: current.kind, phase: .continues)))
        guard LocalAbilityEffects.weather(current, player, opponent) != nil else { return }
        for isPlayer in playerFirst ? [true, false] : [false, true] {
            let playerHP = player.hp, opponentHP = opponent.hp
            let effect = isPlayer ? weatherEffect(&player, kind: current.kind) : weatherEffect(&opponent, kind: current.kind)
            guard let effect else { continue }
            let hurt = isPlayer ? player.hp < playerHP : opponent.hp < opponentHP
            let healed = isPlayer ? player.hp > playerHP : opponent.hp > opponentHP
            logs.append(effect)
            onStep(.init(player: player, opponent: opponent, message: effect, gymID: gymID, initialPlayerHP: playerHP, initialOpponentHP: opponentHP,
                weather: hurt ? .init(kind: current.kind, phase: .damage(isPlayer: isPlayer))
                    : healed ? .init(kind: current.kind, phase: .heal(isPlayer: isPlayer)) : nil))
        }
    }

    private static func weatherEffect(_ pet: inout GamePokemon, kind: String) -> String? {
        guard pet.hp > 0 else { return nil }
        let name = PokemonDisplayName.name(of: pet)
        if ["rain", "sun"].contains(kind) {
            // battle_command.c:3409: Solar Power costs 1/8 of max HP in sun, like Dry Skin.
            if kind == "sun", pet.ability?.identifier == "solar-power" {
                pet.hp = max(0, pet.hp - max(1, pet.maxHP / 8))
                return L10n.t("{name|은/는} 선파워로 상처를 입었다!", ["name": name])
            }
            guard pet.ability?.identifier == "dry-skin" else { return nil }
            if kind == "rain" {
                guard pet.hp < pet.maxHP else { return nil }
                pet.hp = min(pet.maxHP, pet.hp + max(1, pet.maxHP / 8))
                return L10n.t("{name|은/는} 건조피부로 HP를 회복했다!", ["name": name])
            }
            pet.hp = max(0, pet.hp - max(1, pet.maxHP / 8))
            return L10n.t("{name|은/는} 건조피부로 상처를 입었다!", ["name": name])
        }
        let immune = kind == "hail" ? ["ice"] : ["rock", "ground", "steel"]
        guard !LocalBattleCatalog.types(pet).contains(where: immune.contains), pet.ability?.identifier != "magic-guard",
              !(kind == "sandstorm" && pet.ability?.identifier == "sand-veil"),
              !(kind == "hail" && pet.ability?.identifier == "snow-cloak") else { return nil }
        pet.hp = max(0, pet.hp - max(1, pet.maxHP / 16))
        return WeatherDialogue.buffets(kind, pokemon: name)
    }

    /// Screens belong to a side; volatile effects belong to the departing Pokemon.
    static func afterSwitch(_ conditions: [String: Int]?) -> [String: Int] {
        LocalAdvancedControlEffects.afterSwitch(conditions)
    }
}

private extension Dictionary where Key == String, Value == Int {
    mutating func removeValue(forKey key: String, default fallback: Int) -> Int { removeValue(forKey: key) ?? fallback }
}
