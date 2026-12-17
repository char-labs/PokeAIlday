import Foundation

/// HGSS single-battle control state. Timers and replacement actions are resolved
/// by the battle orchestrator, never by presentation playback.
enum LocalAdvancedControlEffects {
    static let moveIDs: Set<Int> = [18,46,50,54,102,118,119,164,169,170,171,174,180,187,191,193,194,195,199,212,214,219,226,227,229,269,281,286,288,316,335,390]
    static func apply(id: Int, user: inout GamePokemon, target: inout GamePokemon,
                      own: inout [String:Int], other: inout [String:Int],
                      ownStages: inout [String:Int], otherStages: inout [String:Int],
                      random: inout LocalBattleRandom, logs: inout [String], trainerBattle: Bool = false,
                      names: (user: String, target: String)? = nil, onFailure: () -> Void = {}) -> Bool {
        // `name` is the target; both carry the wild/foe prefix from HGSS msg_0197 when the battle passes them.
        let name = names?.target ?? PokemonDisplayName.name(of: target), userName = names?.user ?? PokemonDisplayName.name(of: user)
        func failed() { onFailure(); logs.append(L10n.t("그러나 실패했다!")) }
        switch id {
        case 18,46:
            guard other["ingrain"] == nil,
                  target.ability?.identifier != "suction-cups" || user.ability?.identifier == "mold-breaker",
                  !trainerBattle || other["replacement-count",default:0] > 0 else { failed(); return true }
            let level = user.progression.profile.level, targetLevel = target.progression.profile.level
            guard level >= targetLevel || (random.next(256) * (level + targetLevel) >> 8) + 1 > targetLevel / 4 else { failed(); return true }
            other["forced-out"] = 1
            logs.append(L10n.t("{name|은/는} 날려졌다!", ["name": name]))
        case 102:
            guard own["transformed"] == nil, other["substitute-hp"] == nil else { failed(); return true }
            if mimic(user:&user,target:target,lastMove:other["last-used-move"]) {
                logs.append(L10n.t("{name|은/는} {move|을/를} 배웠다!", ["name": userName, "move": MoveDisplayName.name(for: "", moveId: other["last-used-move"])]))
            }
            else { failed() }
        case 226:
            guard own["replacement-count",default:0] > 0 else { failed(); return true }
            own["baton-pass"] = 1
            own["baton-opponent-acted"] = other["acted",default:0]
            logs.append(L10n.t("능력 변화를 이어 줄 포켓몬을 선택해 주세요."))
        case 50,227:
            let key = id == 50 ? "disable" : "encore"
            guard other[key] == nil, let last = other["last-used-move"],
                  let move = target.moves.first(where: { $0.moveId == last && $0.pp > 0 }),
                  id != 227 || ![102,119,144,165,166,227].contains(last) else { failed(); return true }
            other[key] = last
            other[key + "-turns"] = id == 50 ? 3 + random.next(4) : 3 + random.next(5)
            let values: KeyValuePairs<String, String> = ["pokemon": name, "move": MoveDisplayName.name(for: move)]
            logs.append(id == 50 ? L10n.t("{pokemon}의 {move} 기술을 사용할 수 없게 되었다!", values)
                                 : L10n.t("{pokemon|은/는} 앵콜을 받았다!", ["pokemon": name]))
        case 54,219:
            let key = id == 54 ? "mist" : "safeguard"
            guard own[key] == nil else { failed(); return true }
            own[key] = 5
            logs.append(id == 54 ? L10n.t("흰안개가 능력치 하락을 막는다!") : L10n.t("신비한 힘이 상태 이상을 막는다!"))
        case 164:
            let cost = max(1,user.maxHP / 4)
            guard own["substitute-hp"] == nil, user.hp > cost else { failed(); return true }
            user.hp -= cost; own["substitute-hp"] = cost; user.battleSubstitute = true
            own.removeValue(forKey: "trap")
            logs.append(L10n.t("{pokemon|은/는} 분신을 만들었다!", ["pokemon": userName]))
        case 170,199:
            guard own["lock-on"] == nil else { failed(); return true }
            own["lock-on"] = 2
            logs.append(L10n.t("{user|은/는} {name|을/를} 조준했다!", ["user": userName, "name": name]))
        case 171:
            guard target.status == .sleep, other["nightmare"] == nil else { failed(); return true }
            other["nightmare"] = 1; logs.append(L10n.t("{name|은/는} 악몽을 꾸기 시작했다!", ["name": name]))
        case 174:
            if LocalBattleCatalog.types(user).contains("ghost") {
                guard other["curse"] == nil else { failed(); return true }
                user.hp = max(0,user.hp - max(1,user.maxHP / 2)); other["curse"] = 1
                logs.append(L10n.t("{user|은/는} 자신의 HP를 깎아서\n{name}에게 저주를 걸었다!", ["user": userName, "name": name]))
            } else {
                guard ownStages["attack",default:0] < 6 || ownStages["defense",default:0] < 6 || ownStages["speed",default:0] > -6 else { failed(); return true }
                ownStages["attack"] = min(6,ownStages["attack",default:0] + 1)
                ownStages["defense"] = min(6,ownStages["defense",default:0] + 1)
                ownStages["speed"] = max(-6,ownStages["speed",default:0] - 1)
            }
        case 180:
            guard let last = other["last-used-move"], let slot = target.moves.firstIndex(where: { $0.moveId == last && $0.pp > 0 }) else { failed(); return true }
            let loss = min(4,target.moves[slot].pp); target.moves[slot].pp -= loss
            logs.append(L10n.t("{name}의 {move} PP가 {loss} 줄었다!", ["name": name, "move": MoveDisplayName.name(for: target.moves[slot]), "loss": "\(loss)"]))
        case 187:
            let cost = max(1,user.maxHP / 2)
            guard user.hp > cost, ownStages["attack",default:0] < 6 else { failed(); return true }
            user.hp -= cost; ownStages["attack"] = 6
        case 191,390:
            let key = id == 191 ? "spikes" : "toxic-spikes", maximum = id == 191 ? 3 : 2
            guard other[key,default:0] < maximum else { failed(); return true }
            other[key,default:0] += 1
            logs.append(id == 191 ? L10n.t("상대 발밑에 압정을 뿌렸다!") : L10n.t("상대 발밑에 독압정을 뿌렸다!"))
        case 193,316:
            guard other["foresight"] == nil else { failed(); return true }
            other["foresight"] = 1; logs.append(L10n.t("{user|은/는} {name|을/를} 꿰뚫어봤다!", ["user": userName, "name": name]))
        case 194:
            own["destiny-bond"] = 1; logs.append(L10n.t("{name|은/는} 상대를 길동무로 삼으려 하고 있다!", ["name": userName]))
        case 195:
            var affected = false
            if user.ability?.identifier != "soundproof", own["perish"] == nil { own["perish"] = 4; affected = true }
            if target.ability?.identifier != "soundproof", other["perish"] == nil { other["perish"] = 4; affected = true }
            if affected { logs.append(L10n.t("노래를 들은 포켓몬은 3턴 뒤에 쓰러진다!")) } else { failed() }
        case 169,212,335:
            guard other["mean-look"] == nil else { failed(); return true }
            other["mean-look"] = 1; logs.append(L10n.t("{name|은/는} 도망칠 수 없게 되었다!", ["name": name]))
        case 269:
            guard other["taunt"] == nil else { failed(); return true }
            other["taunt"] = 3 + random.next(3)
            logs.append(L10n.t("{name|은/는} 도발에 넘어갔다!", ["name": name]))
        case 281:
            guard target.status == nil, other["yawn"] == nil, other["safeguard"] == nil,
                  !["insomnia","vital-spirit"].contains(target.ability?.identifier ?? "") else { failed(); return true }
            other["yawn"] = 2; logs.append(L10n.t("{user|은/는} {name|을/를} 졸리게 만들었다!", ["user": userName, "name": name]))
        case 286:
            guard own["imprison"] == nil, user.moves.contains(where: { a in target.moves.contains { $0.moveId == a.moveId } }) else { failed(); return true }
            own["imprison"] = 1; logs.append(L10n.t("{name|은/는} 상대의 기술을 봉인했다!", ["name": userName]))
        case 288:
            own["grudge"] = 1; logs.append(L10n.t("{name|은/는} 상대에게 원념을 품었다!", ["name": userName]))
        default: return false
        }
        return true
    }
    static func fieldBlocked(_ id: Int, own: [String:Int]) -> Bool {
        own["gravity"] != nil && [19,26,136,150,340,393].contains(id)
            || own["heal-block"] != nil && [105,135,156,208,234,235,236,256,273,303,355,361,456,461].contains(id)
    }
    static func blocked(_ move: GameMove, own: [String:Int], other: [String:Int], opponent: GamePokemon) -> Bool {
        guard let id = move.moveId else { return false }
        // Choice items (`STRUGGLE_CHECK_CHOICED`) lock the holder into its first move until it switches out.
        return own["disable"] == id || own["encore"].map { $0 != id } == true || own["choice-move"].map { $0 != id } == true
            || own["taunt"] != nil && move.damageClass == "status"
            || other["imprison"] != nil && opponent.moves.contains { $0.moveId == id }
            || fieldBlocked(id,own:own)
    }

    static func endTurn(_ pet: inout GamePokemon, conditions: inout [String:Int],
                        random: inout LocalBattleRandom, logs: inout [String], weather: String? = nil, uproar: Bool = false,
                        onPage: (LocalResidualPage) -> Void = { _ in }) {
        let name = PokemonDisplayName.name(of: pet)
        if pet.status != .sleep { conditions.removeValue(forKey: "nightmare") }
        if pet.hp > 0, pet.ability?.identifier != "magic-guard" {
            for key in ["nightmare","curse"] where conditions[key] != nil {
                let before = pet.hp
                pet.hp = max(0,pet.hp - max(1,pet.maxHP / 4))
                // sub0094/0098: BATTLE_ANIMATION_DAMAGE_NIGHTMARE 31 / DAMAGE_CURSE 30 before the message.
                onPage(.init(log: logs.count, battleAnimationID: key == "nightmare" ? 31 : 30, order: .animationFirst,
                             before: (before, 0), after: (pet.hp, 0)))
                logs.append(key == "nightmare" ? L10n.t("{name|은/는} 악몽 때문에 상처를 입었다!", ["name": name])
                                               : L10n.t("{name|은/는} 저주 때문에 상처를 입었다!", ["name": name]))
            }
        }
        if let count = conditions["perish"], pet.hp > 0 {
            conditions["perish"] = count - 1
            logs.append(L10n.t("{name}의 멸망의노래 카운트가 {count|이/가} 되었다!", ["name": name, "count": "\(String(count - 1))"]))
            if count <= 1 { pet.hp = 0; conditions.removeValue(forKey: "perish") }
        }
        if let count = conditions["yawn"] {
            if count > 1 { conditions["yawn"] = count - 1 }
            else {
                conditions.removeValue(forKey: "yawn")
                if pet.hp > 0, pet.status == nil, conditions["safeguard"] == nil, !uproar || pet.ability?.identifier == "soundproof",
                   LocalAbilityLifecycle.canInflict(.sleep,on:pet,ability:pet.ability?.identifier,weather:weather) {
                    pet.status = .sleep; conditions["sleep"] = 2 + random.next(4)
                    logs.append(L10n.t("{name|은/는} 잠들어 버렸다!", ["name": name]))
                }
            }
        }
        for key in ["mist","safeguard","taunt","lock-on","disable-turns","encore-turns"] {
            guard let count = conditions[key] else { continue }
            if count > 1 { conditions[key] = count - 1 }
            else {
                conditions.removeValue(forKey: key)
                if key == "disable-turns" { conditions.removeValue(forKey: "disable") }
                if key == "encore-turns" { conditions.removeValue(forKey: "encore") }
            }
        }
        // UMC_STATE_HEAL_BLOCK / UMC_STATE_EMBARGO: subscript_0243_HealBlockEnd, subscript_0244_EmbargoEnd.
        for key in ["heal-block","embargo"] {
            guard let count = conditions[key] else { continue }
            if count > 1 { conditions[key] = count - 1; continue }
            conditions.removeValue(forKey: key)
            logs.append(key == "heal-block" ? L10n.t("{name}의 회복봉인 효과가 풀렸다!", ["name": name])
                                            : L10n.t("{name|은/는} 다시 도구를 사용할 수 있게 되었다!", ["name": name]))
        }
    }

    static func enter(_ pet: inout GamePokemon, side: inout [String:Int], logs: inout [String]) {
        defer { LocalHeldItems.use(&pet, conditions: &side, logs: &logs) }
        let grounded = LocalAdvancedSupportEffects.grounded(pet,conditions:side)
        guard grounded else { return }
        let name = PokemonDisplayName.name(of: pet)
        if let layers = side["spikes"], pet.ability?.identifier != "magic-guard" {
            let divisor = layers >= 3 ? 4 : layers == 2 ? 6 : 8
            pet.hp = max(0,pet.hp - max(1,pet.maxHP / divisor))
            logs.append(L10n.t("{name|은/는} 압정에 찔렸다!", ["name": name]))
        }
        guard pet.hp > 0, let layers = side["toxic-spikes"] else { return }
        let types = LocalBattleCatalog.types(pet)
        if types.contains("poison") { side.removeValue(forKey: "toxic-spikes"); logs.append(L10n.t("{name|은/는} 독압정을 없앴다!", ["name": name])) }
        else if pet.status == nil, !types.contains("steel"), side["safeguard"] == nil,
                LocalAbilityLifecycle.canInflict(.poison,on:pet,ability:pet.ability?.identifier,weather:nil) {
            pet.status = .poison
            if layers >= 2 { side["toxic"] = 1 }
            logs.append(L10n.t("{name|은/는} 독압정 때문에 독에 걸렸다!", ["name": name]))
        }
    }

    static let sideKeys: Set<String> = ["light-screen","reflect","mist","safeguard","spikes","toxic-spikes","future-turns","future-damage","future-move","pay-day-money","tailwind","lucky-chant","gravity","trick-room","wish"]
    static func afterSwitch(_ conditions: [String:Int]?) -> [String:Int] {
        (conditions ?? [:]).filter { sideKeys.contains($0.key) }
    }

    static let uncallable: Set<Int> = [118,165,166,102,448,214,274,119,68,243,182,197,203,194,168,266,289,270,343,271,264,364,383,382,415]
    static func calledMove(id: Int, user: GamePokemon, target: GamePokemon,
                           own: [String:Int], other: [String:Int], random: inout LocalBattleRandom) -> GameMove? {
        switch id {
        case 118:
            let choices = LocalMoveCatalog.data.moves.filter { !uncallable.contains($0.moveId ?? -1)
                && !fieldBlocked($0.moveId ?? 0,own:own) && LocalCombat.executable($0) }
            return choices.isEmpty ? nil : choices[random.next(choices.count)]
        case 119:
            guard let last = own["mirror-move"], LocalBattleMoveFlags.mirrorable(last),
                  ![144,102,166,119,227,165].contains(last) else { return nil }
            return LocalMoveCatalog.data.moves.first { $0.moveId == last && LocalCombat.executable($0) }
        case 214:
            guard user.status == .sleep else { return nil }
            let excluded: Set<Int> = [0,13,19,76,91,117,118,119,130,143,214,253,264,274,291,340,382,383,448,467]
            // SleepTalk skips PP eligibility, but still honours Disable/Imprison,
            // Gravity and HealBlock (TrySleepTalk's StruggleCheck mask~2).
            let choices = user.moves.filter { !excluded.contains($0.moveId ?? -1)
                && !blocked($0,own:own,other:other,opponent:target) && LocalCombat.executable($0) }
            return choices.isEmpty ? nil : choices[random.next(choices.count)]
        default: return nil
        }
    }

    static func mimic(user: inout GamePokemon, target: GamePokemon, lastMove: Int?) -> Bool {
        guard let lastMove, ![102,118,165,166,448].contains(lastMove),
              target.moves.contains(where: { $0.moveId == lastMove }),
              !user.moves.contains(where: { $0.moveId == lastMove }),
              let index = user.moves.firstIndex(where: { $0.moveId == 102 }),
              var copied = LocalMoveCatalog.data.moves.first(where: { $0.moveId == lastMove }) else { return false }
        user.beginTemporaryBattleForm()
        copied.pp = min(5,copied.maxPP)
        user.moves[index] = copied
        return true
    }

    static func rapidSpin(conditions: inout [String:Int]) {
        for key in ["leech-seed","trap","trap-move","spikes","toxic-spikes","stealth-rock"] { conditions.removeValue(forKey:key) }
    }
    static func substituteDamage(_ amount: Int, conditions: inout [String:Int]) -> Int? {
        guard let hp = conditions["substitute-hp"] else { return nil }
        let remaining = max(0,hp - amount)
        if remaining == 0 { conditions.removeValue(forKey:"substitute-hp") }
        else { conditions["substitute-hp"] = remaining }
        return remaining
    }

    static func afterBatonPass(_ conditions: [String:Int]?) -> [String:Int] {
        let transferred: Set<String> = ["confusion","focus-energy","leech-seed","curse","perish","mean-look","substitute-hp","ingrain","aqua-ring","stockpile","stockpile-defense","stockpile-special-defense","lock-on","power-trick","ability-suppressed","mud-sport","water-sport","heal-block","embargo","magnet-rise"]
        return (conditions ?? [:]).filter { sideKeys.contains($0.key) || transferred.contains($0.key) }
    }

}
