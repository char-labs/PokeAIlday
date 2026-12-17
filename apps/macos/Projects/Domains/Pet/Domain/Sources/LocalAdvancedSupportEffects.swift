import Foundation

/// HGSS single-battle support effects. Battle-local flags are persisted with the
/// encounter; field timers and called moves are consumed by LocalCombat.
enum LocalAdvancedSupportEffects {
    static let moveIDs: Set<Int> = [144,160,166,176,215,220,273,373,377,379,266,270,271,272,277,278,285,293,300,312,346,355,356,357,361,366,367,380,381,382,383,388,393,415,445]
    static let types = ["normal","fighting","flying","poison","ground","rock","bug","ghost","steel","fire","water","grass","electric","psychic","ice","dragon","dark"]

    static func calledMove(id: Int, user: GamePokemon, own: [String:Int], other: [String:Int]) -> GameMove? {
        let moveID: Int?
        if id == 382 {
            guard other["acted"] == nil, other["planned-damaging"] == 1 else { return nil }
            moveID = other["encore"] ?? other["planned-move"]
        } else if id == 383 {
            moveID = own["last-global-move"] ?? other["last-used-move"]
        } else { return nil }
        guard let moveID,
              let move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == moveID }),
              ![102,118,119,144,165,166,214,274,382,383,448].contains(moveID),
              id != 382 || (move.damageClass != "status" && ![68,168,243,264,343,448].contains(moveID)) else { return nil }
        return move
    }

    /// Return true when this helper owns the move, including its source failure case.
    static func apply(id: Int, user: inout GamePokemon, target: inout GamePokemon,
                      own: inout [String:Int], other: inout [String:Int],
                      ownStages: inout [String:Int], otherStages: inout [String:Int],
                      random: inout LocalBattleRandom, logs: inout [String], canReplace: Bool = true, canSwapItems: Bool = true,
                      names: (user: String, target: String)? = nil, onFailure: () -> Void = {}) -> Bool {
        guard moveIDs.contains(id) else { return false }
        let userName = names?.user ?? PokemonDisplayName.name(of: user), targetName = names?.target ?? PokemonDisplayName.name(of: target)
        func failed() { onFailure(); logs.append(L10n.t("그러나 실패했다!")) }
        func ability(_ id: Int, pokemon: GamePokemon) -> GameAbility? {
            guard let entry = LocalBattleCatalog.abilities.abilities.first(where: { $0.id == id }) else { return nil }
            return GameAbility(catalogVersion:"local-abilities-v1",dexNumber:pokemon.serverStats?.dexNumber ?? 0,slot:0,
                abilityId:id,identifier:entry.identifier,displayName:entry.displayName,supported:LocalAbilityEffects.supported.contains(entry.identifier))
        }
        switch id {
        case 144:
            guard own["transformed"] == nil, other["transformed"] == nil, other["substitute-hp"] == nil else { failed(); return true }
            let hpMaximum = user.maxHP, old = user.serverStats
            var values = target.serverStats?.values ?? [target.maxHP,10,10,10,10,target.progression.profile.level]
            values[0] = hpMaximum
            user.beginTemporaryBattleForm(copyAllMoves:true)
            user.serverStats = .init(catalogVersion:old?.catalogVersion ?? "local-v1",
                dexNumber:target.serverStats?.dexNumber ?? KantoSpecies.species(named:target.name)?.dexNumber ?? 0,
                ivs:old?.ivs ?? [0,0,0,0,0,0],nature:old?.nature ?? "hardy",values:values,captureRate:target.baseCatchRate)
            user.battleTypes = LocalBattleCatalog.types(target); user.battleSpeciesName = target.battleAppearanceName; user.battleGender = target.battleAppearanceGender
            user.moves = target.moves.map { original in var move = original; move.pp = min(5,move.maxPP); return move }
            user.ability = own["ability-suppressed"] == nil ? target.ability : nil; ownStages = otherStages; own["transformed"] = 1
            if let copied = target.ability { own["ability-override"] = copied.abilityId }
            logs.append(L10n.t("{userName|은/는} {targetName}의 모습으로 변신했다!", ["userName": userName, "targetName": targetName]))
        case 160,176,293:
            guard user.ability?.identifier != "multitype" else { failed(); return true }
            let current = LocalBattleCatalog.types(user)
            let candidates: [String]
            if id == 160 {
                candidates = user.moves.filter { $0.moveId != 160 }.compactMap(\.type).filter { !current.contains($0) }
            } else if id == 176 {
                guard let last = own["last-hit-move"], let type = LocalMoveCatalog.data.moves.first(where: { $0.moveId == last })?.type else { failed(); return true }
                candidates = types.filter { defense in !current.contains(defense) && (LocalBattleCatalog.battle.matchups.first { $0.attack == type && $0.defense == defense }?.factor ?? 100) < 100 }
            } else { candidates = current.contains("grass") ? [] : ["grass"] } // Current fixed GRASS terrain2.
            guard !candidates.isEmpty else { failed(); return true }
            user.beginTemporaryBattleForm(); user.battleTypes = [candidates[random.next(candidates.count)]]
            logs.append(L10n.t("{userName}의 타입이 바뀌었다!", ["userName": userName]))
        case 166:
            // BtlCmd_TrySketch: the sketched move replaces Sketch for good, with its full base PP.
            guard own["transformed"] == nil, let last = other["last-used-move"], ![0,165,166,448].contains(last),
                  !user.moves.contains(where: { $0.moveId == last }),
                  let index = user.moves.firstIndex(where: { $0.moveId == 166 }),
                  var sketched = LocalMoveCatalog.data.moves.first(where: { $0.moveId == last }) else { failed(); return true }
            sketched.applyLocalSupport()
            user.moves[index] = sketched
            if user.temporaryBattleForm?.moves.indices.contains(index) == true, user.temporaryBattleForm?.moves[index].moveId == 166 {
                user.temporaryBattleForm?.moves[index] = sketched
            }
            logs.append(L10n.t("{userName|은/는} {move|을/를} 스케치했다!", ["userName": userName, "move": MoveDisplayName.name(for: sketched)]))
        case 220:
            // subscript_0077_PainSplit: both HPs become their average.
            let average = (user.hp + target.hp) / 2
            user.hp = min(user.maxHP, average); target.hp = min(target.maxHP, average)
            logs.append(L10n.t("서로의 아픔을 나누어 가졌다!"))
        case 273:
            // BtlCmd_TryWish: heals whoever is in the user's place at the end of the next turn.
            guard own["wish"] == nil else { failed(); return true }
            own["wish"] = 2
        case 373:
            // subscript_0218_EmbargoStart.
            guard other["embargo"] == nil, target.ability?.identifier != "multitype", target.heldItem != "griseous-orb" else { failed(); return true }
            other["embargo"] = 5
            logs.append(L10n.t("{targetName|은/는} 도구를 사용할 수 없게 되었다!", ["targetName": targetName]))
        case 377:
            // subscript_0173_HealBlockStart.
            guard other["heal-block"] == nil else {
                onFailure(); logs.append(L10n.t("{targetName}에게는 통하지 않았다!", ["targetName": targetName])); return true
            }
            other["heal-block"] = 5
            logs.append(L10n.t("{targetName|은/는} 회복할 수 없게 되었다!", ["targetName": targetName]))
        case 379:
            // subscript_0162_PowerTrick: using it again swaps the stats back.
            swapAttackAndDefense(&user)
            if own.removeValue(forKey: "power-trick") == nil { own["power-trick"] = 1 }
            logs.append(L10n.t("{userName|은/는} 공격과 방어를 바꿨다!", ["userName": userName]))
        case 266: own["follow-me"] = 1; logs.append(L10n.t("{userName|은/는} 중심이 되었다!", ["userName": userName]))
        case 270: failed() // Source TryHelpingHand requires a live doubles partner.
        case 271,415:
            guard canSwapItems, user.knockedOffItem == nil, target.knockedOffItem == nil, !user.holdsExpShare, !target.holdsExpShare,
                  (user.heldItem != nil || target.heldItem != nil), target.ability?.identifier != "sticky-hold",
                  user.ability?.identifier != "multitype", target.ability?.identifier != "multitype", other["substitute-hp"] == nil else { failed(); return true }
            swap(&user.heldItem,&target.heldItem); logs.append(L10n.t("서로의 도구를 교환했다!"))
        case 272:
            guard let copied = target.ability, user.ability?.abilityId != copied.abilityId,
                  !["wonder-guard","multitype"].contains(copied.identifier), user.ability?.identifier != "multitype" else { failed(); return true }
            user.beginTemporaryBattleForm(); user.ability = own["ability-suppressed"] == nil ? copied : nil; own["ability-override"] = copied.abilityId
            logs.append(L10n.t("{userName|은/는} {copied} 특성을 복사했다!", ["userName": userName, "copied": copied.localizedName]))
        case 285:
            // subscript_0143_SwapAbility: Wonder Guard, Multitype or a Griseous Orb on either side, or no ability on both, fails.
            // ponytail: under Gastro Acid the pet's ability field is nil, so only an override records what it swaps.
            let mine = own["ability-override"].flatMap { ability($0, pokemon: user) } ?? user.ability
            let theirs = other["ability-override"].flatMap { ability($0, pokemon: target) } ?? target.ability
            let blocked = ["wonder-guard", "multitype"]
            guard !blocked.contains(mine?.identifier ?? ""), !blocked.contains(theirs?.identifier ?? ""),
                  user.heldItem != "griseous-orb", target.heldItem != "griseous-orb", mine != nil || theirs != nil else { failed(); return true }
            user.beginTemporaryBattleForm(); target.beginTemporaryBattleForm()
            user.ability = own["ability-suppressed"] == nil ? theirs : nil
            target.ability = other["ability-suppressed"] == nil ? mine : nil
            if let theirs { own["ability-override"] = theirs.abilityId } else { own.removeValue(forKey: "ability-override") }
            if let mine { other["ability-override"] = mine.abilityId } else { other.removeValue(forKey: "ability-override") }
            logs.append(L10n.t("{userName|은/는} 서로의 특성을 바꿨다!", ["userName": userName]))
        case 277: own["magic-coat"] = 1; logs.append(L10n.t("{userName|은/는} 매직코트를 둘렀다!", ["userName": userName]))
        case 278:
            guard user.heldItem == nil, let item = own["recycle-item"], let identifier = LocalAdvancedDamageEffects.itemIdentifier(item) else { failed(); return true }
            user.heldItem = identifier; own.removeValue(forKey:"recycle-item"); logs.append(L10n.t("{userName|은/는} 도구를 되찾았다!", ["userName": userName]))
        case 300,346:
            let key = id == 300 ? "mud-sport" : "water-sport"
            guard own[key] == nil else { failed(); return true }
            own[key] = 1; logs.append(id == 300 ? L10n.t("전기의 위력이 약해졌다!") : L10n.t("불꽃의 위력이 약해졌다!"))
        case 215:
            // BtlCmd_TryPartyStatusRefresh: a Soundproof user keeps its status; party-cure 2 also spares Soundproof
            // party members unless the user has Mold Breaker (BattleIOCmd_RefreshPartyStatus).
            guard user.status != nil || own["party-status",default:0] > 0 else { failed(); return true }
            own["party-cure"] = user.ability?.identifier == "mold-breaker" ? 1 : 2
            if user.ability?.identifier == "soundproof" {
                logs.append(L10n.t("{targetName}의 방음 때문에\n{move|은/는} 통하지 않는다!", ["targetName": userName, "move": MoveDisplayName.name(for: "", moveId: 215)]))
            } else {
                user.status = nil
                own.removeValue(forKey:"sleep"); own.removeValue(forKey:"toxic-turns")
                logs.append(L10n.t("{userName}의 상태 이상이 회복되었다!", ["userName": userName]))
            }
        case 312:
            guard user.status != nil || own["party-status",default:0] > 0 else { failed(); return true }
            user.status = nil; own["party-cure"] = 1
            own.removeValue(forKey:"sleep"); own.removeValue(forKey:"toxic-turns")
            logs.append(L10n.t("{userName}의 상태 이상이 회복되었다!", ["userName": userName]))
        case 355:
            guard user.hp < user.maxHP else { failed(); return true }
            user.hp = min(user.maxHP,user.hp + max(1,user.maxHP / 2))
            own["roost"] = 1
            logs.append(L10n.t("{userName|은/는} 체력을 회복했다!", ["userName": userName]))
        case 356:
            guard own["gravity"] == nil && other["gravity"] == nil else { failed(); return true }
            own["gravity"] = 5; other["gravity"] = 5
            own.removeValue(forKey:"magnet-rise"); other.removeValue(forKey:"magnet-rise")
            logs.append(L10n.t("중력이 강해졌다!"))
        case 357:
            guard other["miracle-eye"] == nil else { failed(); return true }
            other["miracle-eye"] = 1; logs.append(L10n.t("{user|은/는} {name|을/를} 꿰뚫어봤다!", ["user": userName, "name": targetName]))
        case 361:
            guard canReplace else { failed(); return true }
            own["healing-wish"] = 1; user.hp = 0
            logs.append(L10n.t("{userName|은/는} 치유의소원을 남겼다!", ["userName": userName]))
        case 366,381:
            let key = id == 366 ? "tailwind" : "lucky-chant"
            guard own[key] == nil else { failed(); return true }
            own[key] = id == 366 ? 3 : 5
            logs.append(id == 366 ? L10n.t("아군에게 순풍이 불기 시작했다!") : L10n.t("아군은 급소를 보호받게 되었다!"))
        case 367:
            let eligible = LocalBattleStatChange.stats.filter { ownStages[$0,default:0] < 6 }
            guard !eligible.isEmpty else { failed(); return true }
            let stat = eligible[random.next(eligible.count)], old = ownStages[stat,default:0]
            ownStages[stat] = min(6,old + 2)
        case 380:
            guard other["ability-suppressed"] == nil, target.ability?.identifier != "multitype", target.ability != nil else { failed(); return true }
            target.beginTemporaryBattleForm(); target.ability = nil; other["ability-suppressed"] = 1
            logs.append(L10n.t("{targetName}의 특성이 없어졌다!", ["targetName": targetName]))
        case 382,383: failed() // Called-move selection is executed by the orchestrator before this branch.
        case 388:
            guard !["insomnia","truant","multitype"].contains(target.ability?.identifier ?? ""), other["substitute-hp"] == nil,
                  let insomnia = ability(15,pokemon:target) else { failed(); return true }
            target.beginTemporaryBattleForm(); target.ability = other["ability-suppressed"] == nil ? insomnia : nil; other["ability-override"] = 15
            if other["ability-suppressed"] == nil, target.status == .sleep { target.status = nil; other.removeValue(forKey:"sleep") }
            logs.append(L10n.t("{targetName}의 특성이 불면으로 바뀌었다!", ["targetName": targetName]))
        case 393:
            guard own["magnet-rise"] == nil, own["gravity"] == nil, other["gravity"] == nil else { failed(); return true }
            own["magnet-rise"] = 5; logs.append(L10n.t("{userName|은/는} 자력으로 떠올랐다!", ["userName": userName]))
        case 445:
            guard user.gender != .genderless, target.gender != .genderless, user.gender != target.gender,
                  otherStages["special-attack",default:0] > -6,
                  !["clear-body","white-smoke"].contains(target.ability?.identifier ?? "") || user.ability?.identifier == "mold-breaker" else { failed(); return true }
            let old = otherStages["special-attack",default:0]; otherStages["special-attack"] = max(-6,old - 2)
        default: break
        }
        return true
    }

    /// Power Trick, also on the Pokémon that receives it by Baton Pass (overlay_12_0224E4FC.c:1853).
    static func swapAttackAndDefense(_ pet: inout GamePokemon) {
        guard let stats = pet.serverStats, stats.values.count > 2 else { return }
        var values = stats.values
        values.swapAt(1, 2)
        pet.beginTemporaryBattleForm()
        pet.serverStats = .init(catalogVersion: stats.catalogVersion, dexNumber: stats.dexNumber, ivs: stats.ivs,
                                nature: stats.nature, values: values, captureRate: stats.captureRate)
    }

    /// UFC_STATE_WISH (battle_controller_player.c:984) and subscript_0136_WishHeal. Returns the HP before the heal
    /// when the wish came true this turn.
    static func wish(_ pet: inout GamePokemon, conditions: inout [String:Int], logs: inout [String]) -> Int? {
        guard let turns = conditions["wish"] else { return nil }
        if turns > 1 { conditions["wish"] = turns - 1; return nil }
        conditions.removeValue(forKey: "wish")
        guard pet.hp > 0 else { return nil }
        let name = PokemonDisplayName.name(of: pet), before = pet.hp
        logs.append(L10n.t("희망사항이 이루어졌다!"))
        if conditions["heal-block"] != nil {
            logs.append(L10n.t("{name|은/는} 회복봉인 때문에\n회복할 수 없다!", ["name": name]))
        } else if pet.hp >= pet.maxHP {
            logs.append(L10n.t("{name}의 HP가 가득하다!", ["name": name]))
        } else {
            pet.hp = min(pet.maxHP, pet.hp + max(1, pet.maxHP / 2))
            logs.append(L10n.t("{name}의 HP가 회복되었다!", ["name": name]))
        }
        return before
    }

    static func grounded(_ pokemon: GamePokemon, conditions: [String:Int]) -> Bool {
        if conditions["gravity"] != nil || conditions["ingrain"] != nil { return true }
        if pokemon.heldItem == "iron-ball", pokemon.ability?.identifier != "klutz", conditions["embargo"] == nil { return true }
        if conditions["magnet-rise"] != nil || pokemon.ability?.identifier == "levitate" { return false }
        return !effectiveTypes(pokemon,conditions:conditions).contains("flying")
    }
    static func effectiveTypes(_ pokemon: GamePokemon, conditions: [String:Int]) -> [String] {
        let current = LocalBattleCatalog.types(pokemon)
        guard conditions["roost"] != nil, current.contains("flying") else { return current }
        let grounded = current.filter { $0 != "flying" }
        return grounded.isEmpty ? ["normal"] : grounded
    }
    static func prepareRound(_ conditions: inout [String:Int]) {
        for key in ["roost","magic-coat","follow-me"] { conditions.removeValue(forKey:key) }
    }
    static func endTurn(_ conditions: inout [String:Int]) {
        for key in ["gravity","tailwind","lucky-chant","magnet-rise"] {
            if let turns = conditions[key] { if turns <= 1 { conditions.removeValue(forKey:key) } else { conditions[key] = turns - 1 } }
        }
        conditions.removeValue(forKey:"roost")
    }
}
