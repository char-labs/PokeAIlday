//! macOS `LocalAdvancedSupportEffects` (this module), `LocalAdvancedDamageEffects` (`damage`),
//! `LocalAdvancedControlEffects` (`control`), `LocalMultiHit` and `LocalBattleMoveAvailability`.

use super::effects::rnd;
use super::fighter::{BAbility, BMove, Fighter, Sex};
use super::{Conds, Cx, STATS};
use crate::pokemon::Random;

pub const SUPPORT_IDS: [i64; 35] = [
    144, 160, 166, 176, 215, 220, 273, 373, 377, 379, 266, 270, 271, 272, 277, 278, 285, 293, 300,
    312, 346, 355, 356, 357, 361, 366, 367, 380, 381, 382, 383, 388, 393, 415, 445,
];
const TYPES: [&str; 17] = [
    "normal", "fighting", "flying", "poison", "ground", "rock", "bug", "ghost", "steel", "fire",
    "water", "grass", "electric", "psychic", "ice", "dragon", "dark",
];

/// Power Trick, also on the Pokémon that receives it by Baton Pass (overlay_12_0224E4FC.c:1853).
pub fn swap_attack_and_defense(pet: &mut Fighter) {
    if pet.stats.is_none() {
        return;
    }
    pet.begin_temporary_form(false);
    if let Some(stats) = pet.stats.as_mut() {
        stats.values.swap(1, 2);
    }
}

/// UFC_STATE_WISH (battle_controller_player.c:984) and subscript_0136_WishHeal. Returns the HP before the heal
/// when the wish came true this turn.
pub fn wish(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &mut Conds,
    logs: &mut Vec<String>,
) -> Option<i64> {
    let turns = conditions.get("wish")?;
    if turns > 1 {
        conditions.set("wish", turns - 1);
        return None;
    }
    conditions.remove("wish");
    if pet.hp <= 0 {
        return None;
    }
    let (name, before) = (cx.name(pet), pet.hp);
    logs.push(cx.s("희망사항이 이루어졌다!"));
    if conditions.has("heal-block") {
        logs.push(cx.t(
            "{name|은/는} 회복봉인 때문에\n회복할 수 없다!",
            &[("name", &name)],
        ));
    } else if pet.hp >= pet.max_hp() {
        logs.push(cx.t("{name}의 HP가 가득하다!", &[("name", &name)]));
    } else {
        pet.hp = pet.max_hp().min(pet.hp + 1.max(pet.max_hp() / 2));
        logs.push(cx.t("{name}의 HP가 회복되었다!", &[("name", &name)]));
    }
    Some(before)
}

pub fn grounded(cx: &Cx, pokemon: &Fighter, conditions: &Conds) -> bool {
    if conditions.has("gravity") || conditions.has("ingrain") {
        return true;
    }
    if pokemon.held_item.as_deref() == Some("iron-ball")
        && pokemon.ability_id() != Some("klutz")
        && !conditions.has("embargo")
    {
        return true;
    }
    if conditions.has("magnet-rise") || pokemon.ability_id() == Some("levitate") {
        return false;
    }
    !effective_types(cx, pokemon, conditions)
        .iter()
        .any(|t| t == "flying")
}

pub fn effective_types(cx: &Cx, pokemon: &Fighter, conditions: &Conds) -> Vec<String> {
    let current = cx.types(pokemon);
    if !conditions.has("roost") || !current.iter().any(|t| t == "flying") {
        return current;
    }
    let grounded: Vec<String> = current.into_iter().filter(|t| t != "flying").collect();
    if grounded.is_empty() {
        vec!["normal".into()]
    } else {
        grounded
    }
}

pub fn prepare_round(conditions: &mut Conds) {
    for key in ["roost", "magic-coat", "follow-me"] {
        conditions.remove(key);
    }
}

pub fn end_turn(conditions: &mut Conds) {
    for key in ["gravity", "tailwind", "lucky-chant", "magnet-rise"] {
        if let Some(turns) = conditions.get(key) {
            conditions.put(key, (turns > 1).then_some(turns - 1));
        }
    }
    conditions.remove("roost");
}

pub fn called_move(cx: &Cx, id: i64, own: &Conds, other: &Conds) -> Option<BMove> {
    let move_id = match id {
        382 => {
            if other.has("acted") || other.get("planned-damaging") != Some(1) {
                return None;
            }
            other.get("encore").or_else(|| other.get("planned-move"))
        }
        383 => own
            .get("last-global-move")
            .or_else(|| other.get("last-used-move")),
        _ => return None,
    }?;
    let m = cx.d.callable(move_id)?;
    if [102, 118, 119, 144, 165, 166, 214, 274, 382, 383, 448].contains(&move_id) {
        return None;
    }
    if id == 382 && (m.damage_class == "status" || [68, 168, 243, 264, 343, 448].contains(&move_id))
    {
        return None;
    }
    Some(m.clone())
}

fn ability_entry(cx: &Cx, id: i64) -> Option<BAbility> {
    cx.d.ability_by_id(id).map(|e| BAbility {
        id: i64::from(e.id),
        identifier: e.identifier.clone(),
        slot: 0,
    })
}

/// `LocalAdvancedSupportEffects.apply`: true when this helper owns the move.
#[allow(clippy::too_many_arguments)]
pub fn apply(
    cx: &Cx,
    id: i64,
    user: &mut Fighter,
    target: &mut Fighter,
    own: &mut Conds,
    other: &mut Conds,
    own_stages: &mut Conds,
    other_stages: &mut Conds,
    random: &mut Random,
    logs: &mut Vec<String>,
    can_replace: bool,
    can_swap_items: bool,
    names: (&str, &str),
    failed_flag: &mut bool,
) -> bool {
    if !SUPPORT_IDS.contains(&id) {
        return false;
    }
    let (user_name, target_name) = names;
    let mut failed = |logs: &mut Vec<String>| {
        *failed_flag = true;
        logs.push(cx.s("그러나 실패했다!"));
    };
    let un = [("userName", user_name)];
    match id {
        144 => {
            if own.has("transformed") || other.has("transformed") || other.has("substitute-hp") {
                failed(logs);
                return true;
            }
            let hp_max = user.max_hp();
            let old = user.stats.clone();
            let mut values = target
                .stats
                .as_ref()
                .map_or([target.max_hp(), 10, 10, 10, 10, target.level], |s| {
                    s.values
                });
            values[0] = hp_max;
            user.begin_temporary_form(true);
            user.stats = Some(super::fighter::Stats {
                dex: target
                    .stats
                    .as_ref()
                    .map(|s| s.dex)
                    .or_else(|| cx.d.dex(&target.species))
                    .unwrap_or(0),
                ivs: old.as_ref().map_or([0; 6], |o| o.ivs),
                nature: old
                    .as_ref()
                    .map_or_else(|| "hardy".into(), |o| o.nature.clone()),
                values,
                capture_rate: target.base_catch_rate(cx.d),
            });
            user.battle_types = Some(cx.types(target));
            user.battle_species = Some(target.appearance().to_owned());
            user.battle_gender = Some(target.appearance_gender(cx.d));
            user.moves = target
                .moves
                .iter()
                .map(|m| BMove {
                    pp: 5.min(m.max_pp),
                    ..m.clone()
                })
                .collect();
            user.ability = if own.has("ability-suppressed") {
                None
            } else {
                target.ability.clone()
            };
            *own_stages = other_stages.clone();
            own.set("transformed", 1);
            if let Some(copied) = &target.ability {
                own.set("ability-override", copied.id);
            }
            logs.push(cx.t(
                "{userName|은/는} {targetName}의 모습으로 변신했다!",
                &[("userName", user_name), ("targetName", target_name)],
            ));
        }
        160 | 176 | 293 => {
            if user.ability_id() == Some("multitype") {
                failed(logs);
                return true;
            }
            let current = cx.types(user);
            let candidates: Vec<String> = if id == 160 {
                user.moves
                    .iter()
                    .filter(|m| m.id != Some(160))
                    .map(|m| m.kind.clone())
                    .filter(|t| !t.is_empty() && !current.contains(t))
                    .collect()
            } else if id == 176 {
                let Some(kind) = own
                    .get("last-hit-move")
                    .and_then(|l| cx.d.callable(l))
                    .map(|m| m.kind.clone())
                else {
                    failed(logs);
                    return true;
                };
                TYPES
                    .iter()
                    .filter(|d| !current.iter().any(|c| c == *d) && cx.d.factor(&kind, d) < 100)
                    .map(|s| (*s).to_owned())
                    .collect()
            } else if current.iter().any(|t| t == "grass") {
                Vec::new()
            } else {
                vec!["grass".into()]
            };
            if candidates.is_empty() {
                failed(logs);
                return true;
            }
            user.begin_temporary_form(false);
            user.battle_types = Some(vec![
                candidates[rnd(random, candidates.len() as i64) as usize].clone(),
            ]);
            logs.push(cx.t("{userName}의 타입이 바뀌었다!", &un));
        }
        166 => {
            // BtlCmd_TrySketch: the sketched move replaces Sketch for good, with its full base PP.
            let last = other.get("last-used-move");
            let index = user.moves.iter().position(|m| m.id == Some(166));
            let sketched = last.and_then(|l| cx.d.callable(l)).cloned();
            let (Some(last), Some(index), Some(sketched)) = (last, index, sketched) else {
                failed(logs);
                return true;
            };
            if own.has("transformed")
                || [0, 165, 166, 448].contains(&last)
                || user.moves.iter().any(|m| m.id == Some(last))
            {
                failed(logs);
                return true;
            }
            user.moves[index] = sketched.clone();
            if let Some(form) = user.temporary_form.as_mut()
                && form.moves.get(index).is_some_and(|m| m.id == Some(166))
            {
                form.moves[index] = sketched.clone();
            }
            logs.push(cx.t(
                "{userName|은/는} {move|을/를} 스케치했다!",
                &[("userName", user_name), ("move", &cx.move_name(&sketched))],
            ));
        }
        220 => {
            // subscript_0077_PainSplit: both HPs become their average.
            let average = (user.hp + target.hp) / 2;
            user.hp = user.max_hp().min(average);
            target.hp = target.max_hp().min(average);
            logs.push(cx.s("서로의 아픔을 나누어 가졌다!"));
        }
        273 => {
            // BtlCmd_TryWish: heals whoever is in the user's place at the end of the next turn.
            if own.has("wish") {
                failed(logs);
                return true;
            }
            own.set("wish", 2);
        }
        373 => {
            // subscript_0218_EmbargoStart.
            if other.has("embargo")
                || target.ability_id() == Some("multitype")
                || target.held_item.as_deref() == Some("griseous-orb")
            {
                failed(logs);
                return true;
            }
            other.set("embargo", 5);
            logs.push(cx.t(
                "{targetName|은/는} 도구를 사용할 수 없게 되었다!",
                &[("targetName", target_name)],
            ));
        }
        377 => {
            // subscript_0173_HealBlockStart.
            if other.has("heal-block") {
                failed(logs);
                logs.pop();
                logs.push(cx.t(
                    "{targetName}에게는 통하지 않았다!",
                    &[("targetName", target_name)],
                ));
                return true;
            }
            other.set("heal-block", 5);
            logs.push(cx.t(
                "{targetName|은/는} 회복할 수 없게 되었다!",
                &[("targetName", target_name)],
            ));
        }
        379 => {
            // subscript_0162_PowerTrick: using it again swaps the stats back.
            swap_attack_and_defense(user);
            if own.remove("power-trick").is_none() {
                own.set("power-trick", 1);
            }
            logs.push(cx.t("{userName|은/는} 공격과 방어를 바꿨다!", &un));
        }
        215 => {
            // BtlCmd_TryPartyStatusRefresh: a Soundproof user keeps its status; party-cure 2 also spares Soundproof
            // party members unless the user has Mold Breaker (BattleIOCmd_RefreshPartyStatus).
            if user.status.is_none() && own.d("party-status") <= 0 {
                failed(logs);
                return true;
            }
            own.set(
                "party-cure",
                if user.ability_id() == Some("mold-breaker") {
                    1
                } else {
                    2
                },
            );
            if user.ability_id() == Some("soundproof") {
                logs.push(cx.t(
                    "{targetName}의 방음 때문에\n{move|은/는} 통하지 않는다!",
                    &[
                        ("targetName", user_name),
                        ("move", &cx.d.move_name(Some(215), "", cx.lang)),
                    ],
                ));
            } else {
                user.status = None;
                own.remove("sleep");
                own.remove("toxic-turns");
                logs.push(cx.t("{userName}의 상태 이상이 회복되었다!", &un));
            }
        }
        266 => {
            own.set("follow-me", 1);
            logs.push(cx.t("{userName|은/는} 중심이 되었다!", &un));
        }
        270 => failed(logs),
        271 | 415 => {
            let exp_share = |f: &Fighter| f.held_item.as_deref() == Some("exp-share");
            if !can_swap_items
                || user.knocked_off_item.is_some()
                || target.knocked_off_item.is_some()
                || exp_share(user)
                || exp_share(target)
                || (user.held_item.is_none() && target.held_item.is_none())
                || target.ability_id() == Some("sticky-hold")
                || user.ability_id() == Some("multitype")
                || target.ability_id() == Some("multitype")
                || other.has("substitute-hp")
            {
                failed(logs);
                return true;
            }
            std::mem::swap(&mut user.held_item, &mut target.held_item);
            logs.push(cx.s("서로의 도구를 교환했다!"));
        }
        272 => {
            let Some(copied) = target.ability.clone() else {
                failed(logs);
                return true;
            };
            if user.ability.as_ref().map(|a| a.id) == Some(copied.id)
                || ["wonder-guard", "multitype"].contains(&copied.identifier.as_str())
                || user.ability_id() == Some("multitype")
            {
                failed(logs);
                return true;
            }
            user.begin_temporary_form(false);
            user.ability = if own.has("ability-suppressed") {
                None
            } else {
                Some(copied.clone())
            };
            own.set("ability-override", copied.id);
            let n = cx.d.ability_name(&copied.identifier, cx.lang);
            logs.push(cx.t(
                "{userName|은/는} {copied} 특성을 복사했다!",
                &[("userName", user_name), ("copied", &n)],
            ));
        }
        285 => {
            let mine = own
                .get("ability-override")
                .and_then(|i| ability_entry(cx, i))
                .or_else(|| user.ability.clone());
            let theirs = other
                .get("ability-override")
                .and_then(|i| ability_entry(cx, i))
                .or_else(|| target.ability.clone());
            let blocked = |a: &Option<BAbility>| {
                a.as_ref()
                    .is_some_and(|a| a.identifier == "wonder-guard" || a.identifier == "multitype")
            };
            if blocked(&mine)
                || blocked(&theirs)
                || user.held_item.as_deref() == Some("griseous-orb")
                || target.held_item.as_deref() == Some("griseous-orb")
                || (mine.is_none() && theirs.is_none())
            {
                failed(logs);
                return true;
            }
            user.begin_temporary_form(false);
            target.begin_temporary_form(false);
            user.ability = if own.has("ability-suppressed") {
                None
            } else {
                theirs.clone()
            };
            target.ability = if other.has("ability-suppressed") {
                None
            } else {
                mine.clone()
            };
            own.put("ability-override", theirs.map(|a| a.id));
            other.put("ability-override", mine.map(|a| a.id));
            logs.push(cx.t("{userName|은/는} 서로의 특성을 바꿨다!", &un));
        }
        277 => {
            own.set("magic-coat", 1);
            logs.push(cx.t("{userName|은/는} 매직코트를 둘렀다!", &un));
        }
        278 => {
            let identifier = own
                .get("recycle-item")
                .and_then(|i| cx.d.item_identifier(i));
            match identifier {
                Some(identifier) if user.held_item.is_none() => {
                    user.held_item = Some(identifier);
                    own.remove("recycle-item");
                    logs.push(cx.t("{userName|은/는} 도구를 되찾았다!", &un));
                }
                _ => {
                    failed(logs);
                    return true;
                }
            }
        }
        300 | 346 => {
            let key = if id == 300 {
                "mud-sport"
            } else {
                "water-sport"
            };
            if own.has(key) {
                failed(logs);
                return true;
            }
            own.set(key, 1);
            logs.push(cx.s(if id == 300 {
                "전기의 위력이 약해졌다!"
            } else {
                "불꽃의 위력이 약해졌다!"
            }));
        }
        312 => {
            if user.status.is_none() && own.d("party-status") <= 0 {
                failed(logs);
                return true;
            }
            user.status = None;
            own.set("party-cure", 1);
            own.remove("sleep");
            own.remove("toxic-turns");
            logs.push(cx.t("{userName}의 상태 이상이 회복되었다!", &un));
        }
        355 => {
            if user.hp >= user.max_hp() {
                failed(logs);
                return true;
            }
            user.hp = user.max_hp().min(user.hp + 1.max(user.max_hp() / 2));
            own.set("roost", 1);
            logs.push(cx.t("{userName|은/는} 체력을 회복했다!", &un));
        }
        356 => {
            if own.has("gravity") || other.has("gravity") {
                failed(logs);
                return true;
            }
            own.set("gravity", 5);
            other.set("gravity", 5);
            own.remove("magnet-rise");
            other.remove("magnet-rise");
            logs.push(cx.s("중력이 강해졌다!"));
        }
        357 => {
            if other.has("miracle-eye") {
                failed(logs);
                return true;
            }
            other.set("miracle-eye", 1);
            logs.push(cx.t(
                "{user|은/는} {name|을/를} 꿰뚫어봤다!",
                &[("user", user_name), ("name", target_name)],
            ));
        }
        361 => {
            if !can_replace {
                failed(logs);
                return true;
            }
            own.set("healing-wish", 1);
            user.hp = 0;
            logs.push(cx.t("{userName|은/는} 치유의소원을 남겼다!", &un));
        }
        366 | 381 => {
            let key = if id == 366 { "tailwind" } else { "lucky-chant" };
            if own.has(key) {
                failed(logs);
                return true;
            }
            own.set(key, if id == 366 { 3 } else { 5 });
            logs.push(cx.s(if id == 366 {
                "아군에게 순풍이 불기 시작했다!"
            } else {
                "아군은 급소를 보호받게 되었다!"
            }));
        }
        367 => {
            let eligible: Vec<&str> = STATS
                .iter()
                .copied()
                .filter(|s| own_stages.d(s) < 6)
                .collect();
            if eligible.is_empty() {
                failed(logs);
                return true;
            }
            let stat = eligible[rnd(random, eligible.len() as i64) as usize];
            let old = own_stages.d(stat);
            own_stages.set(stat, 6.min(old + 2));
        }
        380 => {
            if other.has("ability-suppressed")
                || target.ability_id() == Some("multitype")
                || target.ability.is_none()
            {
                failed(logs);
                return true;
            }
            target.begin_temporary_form(false);
            target.ability = None;
            other.set("ability-suppressed", 1);
            logs.push(cx.t(
                "{targetName}의 특성이 없어졌다!",
                &[("targetName", target_name)],
            ));
        }
        382 | 383 => failed(logs),
        388 => {
            let insomnia = ability_entry(cx, 15);
            if ["insomnia", "truant", "multitype"].contains(&target.ability_id().unwrap_or(""))
                || other.has("substitute-hp")
                || insomnia.is_none()
            {
                failed(logs);
                return true;
            }
            target.begin_temporary_form(false);
            target.ability = if other.has("ability-suppressed") {
                None
            } else {
                insomnia
            };
            other.set("ability-override", 15);
            if !other.has("ability-suppressed")
                && target.status == Some(super::fighter::Status::Sleep)
            {
                target.status = None;
                other.remove("sleep");
            }
            logs.push(cx.t(
                "{targetName}의 특성이 불면으로 바뀌었다!",
                &[("targetName", target_name)],
            ));
        }
        393 => {
            if own.has("magnet-rise") || own.has("gravity") || other.has("gravity") {
                failed(logs);
                return true;
            }
            own.set("magnet-rise", 5);
            logs.push(cx.t("{userName|은/는} 자력으로 떠올랐다!", &un));
        }
        445 => {
            let (ug, tg) = (user.gender(cx.d), target.gender(cx.d));
            if ug == Sex::Genderless
                || tg == Sex::Genderless
                || ug == tg
                || other_stages.d("special-attack") <= -6
                || (["clear-body", "white-smoke"].contains(&target.ability_id().unwrap_or(""))
                    && user.ability_id() != Some("mold-breaker"))
            {
                failed(logs);
                return true;
            }
            let old = other_stages.d("special-attack");
            other_stages.set("special-attack", (-6).max(old - 2));
        }
        _ => {}
    }
    true
}

/// `LocalMultiHit`.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum MultiHit {
    Twice,
    TwoToFive,
    TripleKick,
    BeatUp,
}

impl MultiHit {
    pub fn of(handler: &str, effect_id: Option<i64>) -> Option<MultiHit> {
        match (handler, effect_id) {
            ("double", _) | (_, Some(45 | 78)) => Some(MultiHit::Twice),
            ("multi", _) | (_, Some(30)) => Some(MultiHit::TwoToFive),
            (_, Some(105)) => Some(MultiHit::TripleKick),
            (_, Some(155)) => Some(MultiHit::BeatUp),
            _ => None,
        }
    }
}

/// One Beat Up striker: `prepare_context` stores each as `beat-up-<n>` = dex × 1000 + level in party order,
/// and `beat-up-user` = the user's place among them.
pub struct BeatUpMember {
    pub dex: u32,
    pub level: i64,
    pub name: String,
}

impl BeatUpMember {
    /// BtlCmd_BeatUp: base Attack × power × (level × 2 / 5 + 2) / the target's base Defense / 50 + 2, then the
    /// critical multiplier and ApplyDamageRange (85–100%); no type chart, STAB, ability or item.
    pub fn damage(
        &self,
        cx: &Cx,
        power: i64,
        target: &Fighter,
        critical: f64,
        random: &mut Random,
    ) -> i64 {
        let base = |dex: Option<u32>, stat: usize| -> i64 {
            dex.and_then(|d| cx.d.catalog.species.iter().find(|s| s.dex == d))
                .map_or(1, |s| i64::from(s.base[stat]))
        };
        let defense = base(cx.d.dex(target.appearance()), 2).max(1);
        let raw = base(Some(self.dex), 1) * power * (self.level * 2 / 5 + 2) / defense / 50 + 2;
        1.max(((raw as f64 * critical) as i64) * (100 - rnd(random, 16)) / 100)
    }
}

/// HGSS counts every party member with HP, no status and no egg, and always the user. Without a stored party
/// (a wild Pokémon) the user strikes alone.
pub fn beat_up_party(cx: &Cx, user: &Fighter, conditions: &Conds) -> Vec<BeatUpMember> {
    let stored: Vec<i64> = (0..6)
        .filter_map(|i| conditions.get(&format!("beat-up-{i}")))
        .collect();
    let user_entry = || BeatUpMember {
        dex: cx.d.dex(&user.species).unwrap_or(0),
        level: user.level,
        name: cx.name(user),
    };
    if stored.is_empty() {
        return vec![user_entry()];
    }
    stored
        .iter()
        .enumerate()
        .map(|(i, &value)| {
            if conditions.get("beat-up-user") == Some(i as i64) {
                return user_entry();
            }
            let dex = (value / 1000) as u32;
            let species = cx.d.species_name(dex).unwrap_or("");
            BeatUpMember {
                dex,
                level: value % 1000,
                name: cx.d.species_display(species, cx.lang),
            }
        })
        .collect()
}

/// `LocalBattleMoveAvailability.forcedAction`: None, or Some(None) to recharge, Some(Some(slot)) for a locked move.
pub fn forced_action(pokemon: &Fighter, conditions: &Conds) -> Option<Option<usize>> {
    if conditions.d("recharge") > 0 {
        return Some(None);
    }
    let locked = ["rampage-turns", "rollout-count", "uproar-turns"]
        .iter()
        .any(|k| conditions.d(k) > 0);
    if locked
        && let (Some(slot), Some(id)) =
            (conditions.get("locked-slot"), conditions.get("locked-move"))
        && slot >= 0
        && pokemon
            .moves
            .get(slot as usize)
            .is_some_and(|m| m.id == Some(id))
    {
        return Some(Some(slot as usize));
    }
    if let (Some(stored), Some(id)) = (
        conditions.get("charging-slot"),
        conditions.get("charging-move"),
    ) && stored > 0
        && pokemon
            .moves
            .get(stored as usize - 1)
            .is_some_and(|m| m.id == Some(id))
    {
        return Some(Some(stored as usize - 1));
    }
    None
}

pub mod damage {
    //! `LocalAdvancedDamageEffects`.
    use super::super::effects::rnd;
    use super::super::fighter::{BMove, Fighter, Status};
    use super::super::{Conds, Cx, STATS};
    use super::control;
    use crate::battle::data::HeldItemData;
    use crate::battle::effects::can_inflict;
    use crate::pokemon::Random;

    pub const IDS: [i64; 40] = [
        6, 26, 37, 67, 68, 80, 99, 117, 136, 149, 167, 173, 200, 205, 210, 217, 222, 228, 233, 237,
        239, 243, 248, 250, 251, 252, 253, 280, 284, 311, 360, 363, 364, 365, 369, 372, 374, 387,
        389, 450,
    ];
    const RAMPAGE: [i64; 3] = [37, 80, 200];

    pub fn critical_stage(cx: &Cx, move_stage: i64, user: &Fighter, conditions: &Conds) -> i64 {
        let held = if user.ability_id() == Some("klutz") || conditions.has("embargo") {
            None
        } else {
            user.held_item.as_deref()
        };
        let dex = cx.d.dex(user.appearance());
        let item_stage = match held {
            Some("scope-lens" | "razor-claw") => 1,
            Some("lucky-punch") if dex == Some(113) => 2,
            Some("stick") if dex == Some(83) => 2,
            _ => 0,
        };
        let super_luck = i64::from(user.ability_id() == Some("super-luck"));
        4.min(move_stage + conditions.d("focus-energy") + item_stage + super_luck)
    }

    pub fn prepare_round(conditions: &mut Conds, planned: Option<&BMove>) {
        conditions.remove("last-direct-physical");
        conditions.remove("last-direct-special");
        conditions.add("active-turns", 1);
        conditions.set("planned-move", planned.and_then(|m| m.id).unwrap_or(165));
        conditions.set(
            "planned-damaging",
            if planned.is_some_and(|m| m.damage_class == "status") {
                0
            } else {
                1
            },
        );
    }

    pub fn interrupt(conditions: &mut Conds, keeps_rampage: bool) {
        let rampage = keeps_rampage && conditions.has("rampage-turns");
        for key in [
            "locked-slot",
            "locked-move",
            "rampage-turns",
            "rollout-count",
            "uproar-turns",
            "fury-cutter-chain",
            "bide-turns",
            "bide-damage",
        ] {
            if !rampage || !["locked-slot", "locked-move", "rampage-turns"].contains(&key) {
                conditions.remove(key);
            }
        }
    }

    pub fn failure(cx: &Cx, mv: &BMove, user: &Fighter, own: &Conds, other: &Conds) -> bool {
        let item = cx.d.item(user.held_item.as_deref());
        match mv.id {
            Some(68) => own.d("last-direct-physical") == 0,
            Some(243) => own.d("last-direct-special") == 0,
            Some(173) => user.status != Some(Status::Sleep),
            Some(248) => other.has("future-turns"),
            Some(252) => own.get("active-turns").unwrap_or(1) > 1,
            Some(363) => {
                item.map_or(0, |i| i.natural_gift_power) == 0
                    || user.ability_id() == Some("klutz")
                    || own.has("embargo")
            }
            Some(364) => !other.has("protect"),
            Some(374) => {
                item.map_or(0, |i| i.fling_power) == 0
                    || user.held_item.as_deref() == Some("exp-share")
                    || user.ability_id() == Some("klutz")
                    || own.has("embargo")
            }
            Some(387) => {
                let others: Vec<i64> = user
                    .moves
                    .iter()
                    .filter_map(|m| m.id)
                    .filter(|&i| i != 387)
                    .collect();
                others.is_empty() || others.iter().any(|i| !own.has(&format!("used-move-{i}")))
            }
            Some(389) => other.has("acted") || other.d("planned-damaging") == 0,
            _ => false,
        }
    }

    pub fn begin(mv: &BMove, slot: Option<usize>, own: &mut Conds, random: &mut Random) {
        let id = mv.id.unwrap_or(165);
        if id != 99 {
            own.remove("rage");
        }
        if id != 210 {
            own.remove("fury-cutter-chain");
        }
        own.set("last-used-move", id);
        own.put("last-used-slot", slot.map(|s| s as i64));
        own.set(&format!("used-move-{id}"), 1);
        if id == 99 {
            own.set("rage", 1);
        }
        if id == 253 && !own.has("uproar-turns") {
            own.set("uproar-turns", 2 + rnd(random, 4));
        }
        if id == 205 {
            own.add("rollout-count", 1);
        }
        if id == 210 {
            own.set("fury-cutter-chain", 5.min(own.d("fury-cutter-chain") + 1));
        }
        if id == 205 || id == 253 {
            own.put("locked-slot", slot.map(|s| s as i64));
            own.set("locked-move", id);
        }
    }

    pub fn finish(
        mv: &BMove,
        successful: bool,
        no_effect: bool,
        own: &mut Conds,
        random: &mut Random,
    ) {
        let id = mv.id.unwrap_or(0);
        if !successful && id == 210 {
            own.remove("fury-cutter-chain");
        }
        if id == 205 && (!successful || own.d("rollout-count") >= 5) {
            interrupt(own, false);
        }
        if RAMPAGE.contains(&id) {
            if no_effect {
                for key in ["rampage-turns", "locked-slot", "locked-move"] {
                    own.remove(key);
                }
            } else if successful && !own.has("rampage-turns") {
                own.set("rampage-turns", 2 + rnd(random, 2));
                own.put("locked-slot", own.get("last-used-slot"));
                own.set("locked-move", id);
            }
        }
        if own.has("uproar-turns") {
            own.add("uproar-turns", -1);
            if own.d("uproar-turns") <= 0 {
                for key in ["uproar-turns", "locked-slot", "locked-move"] {
                    own.remove(key);
                }
            }
        }
    }

    /// `endRampage` (HGSS UMC_STATE_RAMPAGE).
    pub fn end_rampage(
        cx: &Cx,
        pet: &Fighter,
        conditions: &mut Conds,
        random: &mut Random,
        logs: &mut Vec<String>,
    ) -> bool {
        let Some(turns) = conditions.get("rampage-turns") else {
            return false;
        };
        if pet.hp <= 0 {
            return false;
        }
        if turns > 1 {
            conditions.set("rampage-turns", turns - 1);
            return false;
        }
        for key in ["rampage-turns", "locked-slot", "locked-move"] {
            conditions.remove(key);
        }
        if conditions.has("confusion") || pet.ability_id() == Some("own-tempo") {
            return false;
        }
        conditions.set("confusion", 2 + rnd(random, 4));
        logs.push(cx.t(
            "{pokemon|은/는} 지쳐서 혼란에 빠졌다!",
            &[("pokemon", &cx.name(pet))],
        ));
        true
    }

    /// `weather` is the active weather after Cloud Nine (`weather_kind`).
    pub fn move_type(cx: &Cx, mv: &BMove, user: &Fighter, weather: Option<&str>) -> String {
        match mv.id {
            Some(363) => {
                return cx
                    .d
                    .natural_gift_type(user.held_item.as_deref())
                    .unwrap_or("normal")
                    .to_owned();
            }
            Some(237) => return hidden_power(user).1.to_owned(),
            // BtlCmd_CalcWeatherBallParams
            Some(311) => {
                return match weather {
                    Some("rain") => "water",
                    Some("sandstorm") => "rock",
                    Some("sun") => "fire",
                    Some("hail") => "ice",
                    _ => "normal",
                }
                .to_owned();
            }
            _ => {}
        }
        if mv.kind.is_empty() {
            "normal".into()
        } else {
            mv.kind.clone()
        }
    }

    /// BtlCmd_CalcHiddenPowerParams. HGSS reads the IV bits as HP, Attack, Defense, Speed, Sp. Atk, Sp. Def;
    /// the app stores IVs as HP, Attack, Defense, Sp. Atk, Sp. Def, Speed. Type 9 (the mystery type) is skipped.
    pub fn hidden_power(user: &Fighter) -> (i64, &'static str) {
        let Some(ivs) = user.stats.as_ref().map(|s| s.ivs) else {
            return (30, "fighting");
        };
        let order = [ivs[0], ivs[1], ivs[2], ivs[5], ivs[3], ivs[4]];
        let bits = |bit: i64| {
            order
                .iter()
                .enumerate()
                .fold(0, |acc, (i, v)| acc | (((v >> bit) & 1) << i))
        };
        const TYPES: [&str; 16] = [
            "fighting", "flying", "poison", "ground", "rock", "bug", "ghost", "steel", "fire",
            "water", "grass", "electric", "psychic", "ice", "dragon", "dark",
        ];
        (bits(1) * 40 / 63 + 30, TYPES[(bits(0) * 15 / 63) as usize])
    }

    /// BtlCmd_Present: None means the move heals the target by a quarter of its maximum HP instead.
    pub fn present_power(roll: i64) -> Option<i64> {
        match roll {
            ..102 => Some(40),
            102..178 => Some(80),
            178..204 => Some(120),
            _ => None,
        }
    }

    fn magnitude(roll: i64) -> (i64, i64) {
        let index = [5, 15, 35, 65, 85, 95, 100]
            .iter()
            .position(|&b| roll < b)
            .unwrap_or(6);
        (index as i64 + 4, [10, 30, 50, 70, 90, 110, 150][index])
    }

    #[allow(clippy::too_many_arguments)]
    pub fn power(
        cx: &Cx,
        mv: &BMove,
        user: &Fighter,
        target: &Fighter,
        own: &Conds,
        other: &Conds,
        own_speed: i64,
        target_speed: i64,
        weather: Option<&str>,
        random: &mut Random,
        logs: &mut Vec<String>,
    ) -> i64 {
        match mv.id {
            Some(67) => {
                let dex = cx.d.dex(target.appearance()).unwrap_or(0) as usize;
                let weight = cx.d.weights.get(dex).copied().unwrap_or(0);
                match weight {
                    ..100 => 20,
                    100..250 => 40,
                    250..500 => 60,
                    500..1000 => 80,
                    1000..2000 => 100,
                    _ => 120,
                }
            }
            Some(68 | 243) => 1,
            Some(205) => {
                30 * (1 << 4.min(0.max(own.get("rollout-count").unwrap_or(1) - 1)))
                    * if own.has("defense-curl") { 2 } else { 1 }
            }
            Some(210) => 10 * (1 << 4.min(0.max(own.get("fury-cutter-chain").unwrap_or(1) - 1))),
            Some(222) => {
                let (level, power) = magnitude(rnd(random, 100));
                logs.push(cx.t("매그니튜드 {level}!", &[("level", &level.to_string())]));
                power
            }
            Some(228) => {
                if other.has("switching-out") {
                    mv.power * 2
                } else {
                    mv.power
                }
            }
            Some(237) => hidden_power(user).0,
            Some(311) => {
                if weather.is_none() {
                    mv.power
                } else {
                    mv.power * 2
                }
            }
            // BtlCmd_CalcHPFalloffPower
            Some(284) => 1.max(mv.power * user.hp / user.max_hp().max(1)),
            Some(360) => 150.min(1 + 25 * target_speed / own_speed.max(1)),
            Some(363) => {
                cx.d.item(user.held_item.as_deref())
                    .map_or(0, |i| i.natural_gift_power)
            }
            Some(372) => {
                if other.d("damage-this-turn") > 0 {
                    mv.power * 2
                } else {
                    mv.power
                }
            }
            Some(374) => {
                cx.d.item(user.held_item.as_deref())
                    .map_or(0, |i| i.fling_power)
            }
            _ => mv.power,
        }
    }

    pub fn fixed_damage(mv: &BMove, own: &Conds, level: i64, random: &mut Random) -> Option<i64> {
        match mv.id {
            Some(68) => Some(own.d("last-direct-physical") * 2),
            Some(243) => Some(own.d("last-direct-special") * 2),
            // effect_script_0088: level × (Random 10, 5 → 5…15) / 10, at least 1.
            Some(149) => Some(1.max(level * (rnd(random, 11) + 5) / 10)),
            _ => None,
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn after_hit(
        cx: &Cx,
        mv: &BMove,
        damage: i64,
        user: &mut Fighter,
        target: &mut Fighter,
        own: &mut Conds,
        other: &mut Conds,
        own_stages: &mut Conds,
        target_stages: &mut Conds,
        random: &mut Random,
        logs: &mut Vec<String>,
    ) {
        if damage <= 0 {
            return;
        }
        other.set(
            if mv.damage_class == "special" {
                "last-direct-special"
            } else {
                "last-direct-physical"
            },
            damage,
        );
        if other.has("rage") && target.hp > 0 {
            target_stages.set("attack", 6.min(target_stages.d("attack") + 1));
        }
        if mv.id == Some(6) {
            own.add("pay-day-money", user.level * 5);
            logs.push(cx.s("주위에 돈이 흩어졌다!"));
        }
        if mv.id == Some(252) && target.hp > 0 && target.ability_id() != Some("inner-focus") {
            other.set("flinch", 1);
        }
        if mv.id == Some(250) && target.hp > 0 && !other.has("trap") {
            other.set("trap", 2 + rnd(random, 4));
            other.set("trap-move", 250);
        }
        if matches!(mv.id, Some(365 | 450))
            && let Some(berry) = cx.d.item(target.held_item.as_deref())
            && berry.berry
            && (target.ability_id() != Some("sticky-hold")
                || user.ability_id() == Some("mold-breaker"))
        {
            target.held_item = None;
            if user.ability_id() != Some("klutz") && !own.has("embargo") {
                consume_item_effect(cx, berry, berry.pluck_effect, user, own, own_stages, random);
            }
            logs.push(cx.s("상대의 나무열매를 먹었다!"));
        }
    }

    pub fn consume_item_effect(
        cx: &Cx,
        item: HeldItemData,
        effect: i64,
        pet: &mut Fighter,
        conditions: &mut Conds,
        stages: &mut Conds,
        random: &mut Random,
    ) {
        if pet.hp <= 0 {
            return;
        }
        let cured = match effect {
            1 => Some(Status::Paralysis),
            2 => Some(Status::Sleep),
            3 => Some(Status::Poison),
            4 => Some(Status::Burn),
            5 => Some(Status::Freeze),
            _ => None,
        };
        if let Some(status) = cured
            && pet.status == Some(status)
        {
            pet.status = None;
            conditions.remove(if status == Status::Poison {
                "toxic"
            } else {
                "sleep"
            });
        }
        match effect {
            6 => {
                let mut best: Option<usize> = None;
                for i in 0..pet.moves.len() {
                    let gap = |j: usize| pet.moves[j].max_pp - pet.moves[j].pp;
                    if best.is_none_or(|b| gap(b) < gap(i)) {
                        best = Some(i);
                    }
                }
                if let Some(slot) = best {
                    pet.moves[slot].pp =
                        pet.moves[slot].max_pp.min(pet.moves[slot].pp + item.param);
                }
            }
            7 => pet.hp = pet.max_hp().min(pet.hp + item.param),
            8 => {
                conditions.remove("confusion");
            }
            9 => {
                pet.status = None;
                for key in ["sleep", "toxic", "confusion"] {
                    conditions.remove(key);
                }
            }
            10 => {
                pet.hp = pet
                    .max_hp()
                    .min(pet.hp + 1.max(pet.max_hp() * item.param / 100))
            }
            11..=15 => {
                pet.hp = pet
                    .max_hp()
                    .min(pet.hp + 1.max(pet.max_hp() / item.param.max(1)));
                let disliked: &[&str] = match effect {
                    11 => &["bold", "timid", "modest", "calm"],
                    12 => &["adamant", "impish", "jolly", "careful"],
                    13 => &["brave", "relaxed", "quiet", "sassy"],
                    14 => &["naughty", "lax", "naive", "rash"],
                    _ => &["lonely", "hasty", "mild", "gentle"],
                };
                let nature = pet.stats.as_ref().map_or("hardy", |s| s.nature.as_str());
                if disliked.contains(&nature) {
                    conditions.set("confusion", 2 + rnd(random, 4));
                }
            }
            16..=20 => {
                let key = [
                    "attack",
                    "defense",
                    "speed",
                    "special-attack",
                    "special-defense",
                ][(effect - 16) as usize];
                stages.set(key, 6.min(stages.d(key) + 1));
            }
            21 => conditions.set("focus-energy", 2),
            22 => {
                let choices: Vec<&str> = [
                    "attack",
                    "defense",
                    "speed",
                    "special-attack",
                    "special-defense",
                ]
                .into_iter()
                .filter(|k| stages.d(k) < 6)
                .collect();
                if !choices.is_empty() {
                    let key = choices[rnd(random, choices.len() as i64) as usize];
                    stages.set(key, 6.min(stages.d(key) + 2));
                }
            }
            23 => conditions.set("micle-berry", 1),
            24 => {
                for key in STATS {
                    if stages.d(key) < 0 {
                        stages.set(key, 0);
                    }
                }
            }
            25 => {
                conditions.remove("infatuation");
            }
            26 => {
                if !conditions.has("acted") && pet.ability_id() != Some("inner-focus") {
                    conditions.set("flinch", 1);
                }
            }
            27..=30 => {
                let status = match effect {
                    27 => Status::Paralysis,
                    30 => Status::Burn,
                    _ => Status::Poison,
                };
                let ability = pet.ability_id().map(str::to_owned);
                if can_inflict(cx, status, pet, ability.as_deref(), None) {
                    pet.status = Some(status);
                    if effect == 29 {
                        conditions.set("toxic", 1);
                    }
                }
            }
            _ => {}
        }
    }

    /// `delayedDamage` (Future Sight).
    #[allow(clippy::too_many_arguments)]
    pub fn delayed_damage(
        cx: &Cx,
        player: &mut Fighter,
        opponent: &mut Fighter,
        pc: &mut Conds,
        oc: &mut Conds,
        ps: &Conds,
        os: &Conds,
        weather: Option<String>,
        random: &mut Random,
        logs: &mut Vec<String>,
        on_step: &mut dyn FnMut(super::super::Step),
    ) {
        for player_side in [true, false] {
            let (attacker_ability, attacker_stages, defender_stages) = if player_side {
                (opponent.ability_id().map(str::to_owned), os, ps)
            } else {
                (player.ability_id().map(str::to_owned), ps, os)
            };
            let hit = |pet: &mut Fighter, conditions: &mut Conds, random: &mut Random| -> i64 {
                let Some(turns) = conditions.get("future-turns") else {
                    return 0;
                };
                if turns > 1 {
                    conditions.set("future-turns", turns - 1);
                    return 0;
                }
                let damage = conditions.remove("future-damage").unwrap_or(0);
                conditions.remove("future-turns");
                if pet.hp <= 0 {
                    return 0;
                }
                let stage =
                    (attacker_stages.d("accuracy") - defender_stages.d("evasion")).clamp(-6, 6);
                let multiplier = if stage >= 0 {
                    (3 + stage) as f64 / 3.0
                } else {
                    3.0 / (3 - stage) as f64
                };
                let compound = if attacker_ability.as_deref() == Some("compound-eyes") {
                    1.3
                } else {
                    1.0
                };
                let evasion = if pet.ability_id() == Some("sand-veil")
                    && weather.as_deref() == Some("sandstorm")
                {
                    0.8
                } else {
                    1.0
                };
                if attacker_ability.as_deref() != Some("no-guard")
                    && pet.ability_id() != Some("no-guard")
                    && rnd(random, 100) as f64 >= 90.0 * multiplier * compound * evasion
                {
                    return 2;
                }
                if control::substitute_damage(damage, conditions).is_none() {
                    pet.hp = 0.max(pet.hp - damage);
                }
                pet.battle_substitute = Some(conditions.has("substitute-hp"));
                1
            };
            let (old_player, old_opponent) = (player.hp, opponent.hp);
            let (old_ps, old_os) = (player.battle_substitute, opponent.battle_substitute);
            let hit_target = if player_side {
                hit(player, pc, random)
            } else {
                hit(opponent, oc, random)
            };
            if hit_target != 0 {
                let name = cx.name(if player_side { player } else { opponent });
                let message = if hit_target == 1 {
                    cx.t("{name|은/는} 미래예지의 공격을 받았다!", &[("name", &name)])
                } else {
                    cx.s("미래예지의 공격은 빗나갔다!")
                };
                logs.push(message.clone());
                let mut s = super::super::Step::new(player, opponent, message)
                    .hp(Some(old_player), Some(old_opponent));
                s.mv = if hit_target == 1 {
                    cx.d.callable(248).cloned()
                } else {
                    None
                };
                s.player_acts = !player_side;
                s.animation_variant = 1;
                s.initial_player_substitute = old_ps;
                s.initial_opponent_substitute = old_os;
                on_step(s);
            }
        }
    }

    pub fn pay_day_money(pc: &Conds, oc: &Conds) -> i64 {
        65_535.min(pc.d("pay-day-money") + oc.d("pay-day-money"))
    }
}

pub mod control {
    //! `LocalAdvancedControlEffects`.
    use super::super::effects::{ResidualPage, can_inflict, rnd};
    use super::super::fighter::{BMove, Fighter, Status};
    use super::super::{Conds, Cx, ResidualOrder};
    use crate::battle::held;
    use crate::pokemon::Random;

    /// `apply`: true when this helper owns the move.
    #[allow(clippy::too_many_arguments)]
    pub fn apply(
        cx: &Cx,
        id: i64,
        user: &mut Fighter,
        target: &mut Fighter,
        own: &mut Conds,
        other: &mut Conds,
        own_stages: &mut Conds,
        random: &mut Random,
        logs: &mut Vec<String>,
        trainer_battle: bool,
        names: (&str, &str),
        failed_flag: &mut bool,
    ) -> bool {
        let (user_name, name) = names;
        let mut failed = |logs: &mut Vec<String>| {
            *failed_flag = true;
            logs.push(cx.s("그러나 실패했다!"));
        };
        match id {
            18 | 46 => {
                if other.has("ingrain")
                    || (target.ability_id() == Some("suction-cups")
                        && user.ability_id() != Some("mold-breaker"))
                    || (trainer_battle && other.d("replacement-count") <= 0)
                {
                    failed(logs);
                    return true;
                }
                let (level, target_level) = (user.level, target.level);
                if !(level >= target_level
                    || ((rnd(random, 256) * (level + target_level)) >> 8) + 1 > target_level / 4)
                {
                    failed(logs);
                    return true;
                }
                other.set("forced-out", 1);
                logs.push(cx.t("{name|은/는} 날려졌다!", &[("name", name)]));
            }
            102 => {
                if own.has("transformed") || other.has("substitute-hp") {
                    failed(logs);
                    return true;
                }
                if mimic(cx, user, target, other.get("last-used-move")) {
                    let m = cx.d.move_name(other.get("last-used-move"), "", cx.lang);
                    logs.push(cx.t(
                        "{name|은/는} {move|을/를} 배웠다!",
                        &[("name", user_name), ("move", &m)],
                    ));
                } else {
                    failed(logs);
                }
            }
            226 => {
                if own.d("replacement-count") <= 0 {
                    failed(logs);
                    return true;
                }
                own.set("baton-pass", 1);
                own.set("baton-opponent-acted", other.d("acted"));
                logs.push(cx.s("능력 변화를 이어 줄 포켓몬을 선택해 주세요."));
            }
            50 | 227 => {
                let key = if id == 50 { "disable" } else { "encore" };
                let last = other.get("last-used-move");
                let mv =
                    last.and_then(|l| target.moves.iter().find(|m| m.id == Some(l) && m.pp > 0));
                let blocked =
                    id == 227 && last.is_some_and(|l| [102, 119, 144, 165, 166, 227].contains(&l));
                let (Some(last), Some(mv)) = (last, mv) else {
                    failed(logs);
                    return true;
                };
                if other.has(key) || blocked {
                    failed(logs);
                    return true;
                }
                let move_name = cx.move_name(mv);
                other.set(key, last);
                let turns = if id == 50 {
                    3 + rnd(random, 4)
                } else {
                    3 + rnd(random, 5)
                };
                other.set(&format!("{key}-turns"), turns);
                logs.push(if id == 50 {
                    cx.t(
                        "{pokemon}의 {move} 기술을 사용할 수 없게 되었다!",
                        &[("pokemon", name), ("move", &move_name)],
                    )
                } else {
                    cx.t("{pokemon|은/는} 앵콜을 받았다!", &[("pokemon", name)])
                });
            }
            54 | 219 => {
                let key = if id == 54 { "mist" } else { "safeguard" };
                if own.has(key) {
                    failed(logs);
                    return true;
                }
                own.set(key, 5);
                logs.push(cx.s(if id == 54 {
                    "흰안개가 능력치 하락을 막는다!"
                } else {
                    "신비한 힘이 상태 이상을 막는다!"
                }));
            }
            164 => {
                let cost = 1.max(user.max_hp() / 4);
                if own.has("substitute-hp") || user.hp <= cost {
                    failed(logs);
                    return true;
                }
                user.hp -= cost;
                own.set("substitute-hp", cost);
                user.battle_substitute = Some(true);
                own.remove("trap");
                logs.push(cx.t(
                    "{pokemon|은/는} 분신을 만들었다!",
                    &[("pokemon", user_name)],
                ));
            }
            170 | 199 => {
                if own.has("lock-on") {
                    failed(logs);
                    return true;
                }
                own.set("lock-on", 2);
                logs.push(cx.t(
                    "{user|은/는} {name|을/를} 조준했다!",
                    &[("user", user_name), ("name", name)],
                ));
            }
            171 => {
                if target.status != Some(Status::Sleep) || other.has("nightmare") {
                    failed(logs);
                    return true;
                }
                other.set("nightmare", 1);
                logs.push(cx.t("{name|은/는} 악몽을 꾸기 시작했다!", &[("name", name)]));
            }
            174 => {
                if cx.types(user).iter().any(|t| t == "ghost") {
                    if other.has("curse") {
                        failed(logs);
                        return true;
                    }
                    user.hp = 0.max(user.hp - 1.max(user.max_hp() / 2));
                    other.set("curse", 1);
                    logs.push(cx.t(
                        "{user|은/는} 자신의 HP를 깎아서\n{name}에게 저주를 걸었다!",
                        &[("user", user_name), ("name", name)],
                    ));
                } else {
                    if !(own_stages.d("attack") < 6
                        || own_stages.d("defense") < 6
                        || own_stages.d("speed") > -6)
                    {
                        failed(logs);
                        return true;
                    }
                    own_stages.set("attack", 6.min(own_stages.d("attack") + 1));
                    own_stages.set("defense", 6.min(own_stages.d("defense") + 1));
                    own_stages.set("speed", (-6).max(own_stages.d("speed") - 1));
                }
            }
            180 => {
                let slot = other.get("last-used-move").and_then(|l| {
                    target
                        .moves
                        .iter()
                        .position(|m| m.id == Some(l) && m.pp > 0)
                });
                let Some(slot) = slot else {
                    failed(logs);
                    return true;
                };
                let loss = 4.min(target.moves[slot].pp);
                target.moves[slot].pp -= loss;
                let move_name = cx.move_name(&target.moves[slot]);
                logs.push(cx.t(
                    "{name}의 {move} PP가 {loss} 줄었다!",
                    &[
                        ("name", name),
                        ("move", &move_name),
                        ("loss", &loss.to_string()),
                    ],
                ));
            }
            187 => {
                let cost = 1.max(user.max_hp() / 2);
                if user.hp <= cost || own_stages.d("attack") >= 6 {
                    failed(logs);
                    return true;
                }
                user.hp -= cost;
                own_stages.set("attack", 6);
            }
            191 | 390 => {
                let (key, maximum) = if id == 191 {
                    ("spikes", 3)
                } else {
                    ("toxic-spikes", 2)
                };
                if other.d(key) >= maximum {
                    failed(logs);
                    return true;
                }
                other.add(key, 1);
                logs.push(cx.s(if id == 191 {
                    "상대 발밑에 압정을 뿌렸다!"
                } else {
                    "상대 발밑에 독압정을 뿌렸다!"
                }));
            }
            193 | 316 => {
                if other.has("foresight") {
                    failed(logs);
                    return true;
                }
                other.set("foresight", 1);
                logs.push(cx.t(
                    "{user|은/는} {name|을/를} 꿰뚫어봤다!",
                    &[("user", user_name), ("name", name)],
                ));
            }
            194 => {
                own.set("destiny-bond", 1);
                logs.push(cx.t(
                    "{name|은/는} 상대를 길동무로 삼으려 하고 있다!",
                    &[("name", user_name)],
                ));
            }
            195 => {
                let mut affected = false;
                if user.ability_id() != Some("soundproof") && !own.has("perish") {
                    own.set("perish", 4);
                    affected = true;
                }
                if target.ability_id() != Some("soundproof") && !other.has("perish") {
                    other.set("perish", 4);
                    affected = true;
                }
                if affected {
                    logs.push(cx.s("노래를 들은 포켓몬은 3턴 뒤에 쓰러진다!"));
                } else {
                    failed(logs);
                }
            }
            169 | 212 | 335 => {
                if other.has("mean-look") {
                    failed(logs);
                    return true;
                }
                other.set("mean-look", 1);
                logs.push(cx.t("{name|은/는} 도망칠 수 없게 되었다!", &[("name", name)]));
            }
            269 => {
                if other.has("taunt") {
                    failed(logs);
                    return true;
                }
                other.set("taunt", 3 + rnd(random, 3));
                logs.push(cx.t("{name|은/는} 도발에 넘어갔다!", &[("name", name)]));
            }
            281 => {
                if target.status.is_some()
                    || other.has("yawn")
                    || other.has("safeguard")
                    || matches!(target.ability_id(), Some("insomnia" | "vital-spirit"))
                {
                    failed(logs);
                    return true;
                }
                other.set("yawn", 2);
                logs.push(cx.t(
                    "{user|은/는} {name|을/를} 졸리게 만들었다!",
                    &[("user", user_name), ("name", name)],
                ));
            }
            286 => {
                if own.has("imprison")
                    || !user
                        .moves
                        .iter()
                        .any(|a| target.moves.iter().any(|b| b.id == a.id))
                {
                    failed(logs);
                    return true;
                }
                own.set("imprison", 1);
                logs.push(cx.t(
                    "{name|은/는} 상대의 기술을 봉인했다!",
                    &[("name", user_name)],
                ));
            }
            288 => {
                own.set("grudge", 1);
                logs.push(cx.t(
                    "{name|은/는} 상대에게 원념을 품었다!",
                    &[("name", user_name)],
                ));
            }
            _ => return false,
        }
        true
    }

    pub fn field_blocked(id: i64, own: &Conds) -> bool {
        own.has("gravity") && [19, 26, 136, 150, 340, 393].contains(&id)
            || own.has("heal-block")
                && [
                    105, 135, 156, 208, 234, 235, 236, 256, 273, 303, 355, 361, 456, 461,
                ]
                .contains(&id)
    }

    pub fn blocked(mv: &BMove, own: &Conds, other: &Conds, opponent: &Fighter) -> bool {
        let Some(id) = mv.id else { return false };
        own.get("disable") == Some(id)
            || own.get("encore").is_some_and(|e| e != id)
            || own.get("choice-move").is_some_and(|c| c != id)
            || own.has("taunt") && mv.damage_class == "status"
            || other.has("imprison") && opponent.moves.iter().any(|m| m.id == Some(id))
            || field_blocked(id, own)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn end_turn(
        cx: &Cx,
        pet: &mut Fighter,
        conditions: &mut Conds,
        random: &mut Random,
        logs: &mut Vec<String>,
        weather: Option<&str>,
        uproar: bool,
        pages: &mut Vec<ResidualPage>,
    ) {
        let name = cx.name(pet);
        let n = [("name", name.as_str())];
        if pet.status != Some(Status::Sleep) {
            conditions.remove("nightmare");
        }
        if pet.hp > 0 && pet.ability_id() != Some("magic-guard") {
            for key in ["nightmare", "curse"] {
                if !conditions.has(key) {
                    continue;
                }
                let before = pet.hp;
                pet.hp = 0.max(pet.hp - 1.max(pet.max_hp() / 4));
                pages.push(ResidualPage {
                    log: logs.len(),
                    animation: if key == "nightmare" { 31 } else { 30 },
                    order: ResidualOrder::AnimationFirst,
                    before: (before, 0),
                    after: (pet.hp, 0),
                });
                logs.push(cx.t(
                    if key == "nightmare" {
                        "{name|은/는} 악몽 때문에 상처를 입었다!"
                    } else {
                        "{name|은/는} 저주 때문에 상처를 입었다!"
                    },
                    &n,
                ));
            }
        }
        if let Some(count) = conditions.get("perish")
            && pet.hp > 0
        {
            conditions.set("perish", count - 1);
            logs.push(cx.t(
                "{name}의 멸망의노래 카운트가 {count|이/가} 되었다!",
                &[("name", &name), ("count", &(count - 1).to_string())],
            ));
            if count <= 1 {
                pet.hp = 0;
                conditions.remove("perish");
            }
        }
        if let Some(count) = conditions.get("yawn") {
            if count > 1 {
                conditions.set("yawn", count - 1);
            } else {
                conditions.remove("yawn");
                let ability = pet.ability_id().map(str::to_owned);
                if pet.hp > 0
                    && pet.status.is_none()
                    && !conditions.has("safeguard")
                    && (!uproar || pet.ability_id() == Some("soundproof"))
                    && can_inflict(cx, Status::Sleep, pet, ability.as_deref(), weather)
                {
                    pet.status = Some(Status::Sleep);
                    conditions.set("sleep", 2 + rnd(random, 4));
                    logs.push(cx.t("{name|은/는} 잠들어 버렸다!", &n));
                }
            }
        }
        for key in [
            "mist",
            "safeguard",
            "taunt",
            "lock-on",
            "disable-turns",
            "encore-turns",
        ] {
            let Some(count) = conditions.get(key) else {
                continue;
            };
            if count > 1 {
                conditions.set(key, count - 1);
            } else {
                conditions.remove(key);
                if key == "disable-turns" {
                    conditions.remove("disable");
                }
                if key == "encore-turns" {
                    conditions.remove("encore");
                }
            }
        }
        // UMC_STATE_HEAL_BLOCK / UMC_STATE_EMBARGO: subscript_0243_HealBlockEnd, subscript_0244_EmbargoEnd.
        for key in ["heal-block", "embargo"] {
            let Some(count) = conditions.get(key) else {
                continue;
            };
            if count > 1 {
                conditions.set(key, count - 1);
                continue;
            }
            conditions.remove(key);
            logs.push(if key == "heal-block" {
                cx.t("{name}의 회복봉인 효과가 풀렸다!", &n)
            } else {
                cx.t("{name|은/는} 다시 도구를 사용할 수 있게 되었다!", &n)
            });
        }
    }

    /// `enter`: Spikes and Toxic Spikes, then any held item that applies.
    pub fn enter(cx: &Cx, pet: &mut Fighter, side: &mut Conds, logs: &mut Vec<String>) {
        enter_hazards(cx, pet, side, logs);
        held::use_item(cx, pet, side, None, logs);
    }

    fn enter_hazards(cx: &Cx, pet: &mut Fighter, side: &mut Conds, logs: &mut Vec<String>) {
        if !super::grounded(cx, pet, side) {
            return;
        }
        let name = cx.name(pet);
        if let Some(layers) = side.get("spikes")
            && pet.ability_id() != Some("magic-guard")
        {
            let divisor = match layers {
                3.. => 4,
                2 => 6,
                _ => 8,
            };
            pet.hp = 0.max(pet.hp - 1.max(pet.max_hp() / divisor));
            logs.push(cx.t("{name|은/는} 압정에 찔렸다!", &[("name", &name)]));
        }
        let Some(layers) = side.get("toxic-spikes") else {
            return;
        };
        if pet.hp <= 0 {
            return;
        }
        let types = cx.types(pet);
        let ability = pet.ability_id().map(str::to_owned);
        if types.iter().any(|t| t == "poison") {
            side.remove("toxic-spikes");
            logs.push(cx.t("{name|은/는} 독압정을 없앴다!", &[("name", &name)]));
        } else if pet.status.is_none()
            && !types.iter().any(|t| t == "steel")
            && !side.has("safeguard")
            && can_inflict(cx, Status::Poison, pet, ability.as_deref(), None)
        {
            pet.status = Some(Status::Poison);
            if layers >= 2 {
                side.set("toxic", 1);
            }
            logs.push(cx.t(
                "{name|은/는} 독압정 때문에 독에 걸렸다!",
                &[("name", &name)],
            ));
        }
    }

    pub const SIDE_KEYS: [&str; 15] = [
        "wish",
        "light-screen",
        "reflect",
        "mist",
        "safeguard",
        "spikes",
        "toxic-spikes",
        "future-turns",
        "future-damage",
        "future-move",
        "pay-day-money",
        "tailwind",
        "lucky-chant",
        "gravity",
        "trick-room",
    ];

    pub fn after_switch(conditions: &Conds) -> Conds {
        Conds(
            conditions
                .0
                .iter()
                .filter(|(k, _)| SIDE_KEYS.contains(&k.as_str()))
                .map(|(k, v)| (k.clone(), *v))
                .collect(),
        )
    }

    const UNCALLABLE: [i64; 25] = [
        118, 165, 166, 102, 448, 214, 274, 119, 68, 243, 182, 197, 203, 194, 168, 266, 289, 270,
        343, 271, 264, 364, 383, 382, 415,
    ];

    pub fn called_move(
        cx: &Cx,
        id: i64,
        user: &Fighter,
        target: &Fighter,
        own: &Conds,
        other: &Conds,
        random: &mut Random,
    ) -> Option<BMove> {
        let executable = |m: &BMove| super::super::combat::executable(cx, m);
        match id {
            118 => {
                let choices: Vec<&BMove> =
                    cx.d.callable
                        .iter()
                        .filter(|m| {
                            !UNCALLABLE.contains(&m.id.unwrap_or(-1))
                                && !field_blocked(m.id.unwrap_or(0), own)
                                && executable(m)
                        })
                        .collect();
                if choices.is_empty() {
                    None
                } else {
                    Some(choices[rnd(random, choices.len() as i64) as usize].clone())
                }
            }
            119 => {
                let last = own.get("mirror-move")?;
                if !super::super::effects::mirrorable(last)
                    || [144, 102, 166, 119, 227, 165].contains(&last)
                {
                    return None;
                }
                cx.d.callable(last).filter(|m| executable(m)).cloned()
            }
            214 => {
                if user.status != Some(Status::Sleep) {
                    return None;
                }
                let excluded = [
                    0, 13, 19, 76, 91, 117, 118, 119, 130, 143, 214, 253, 264, 274, 291, 340, 382,
                    383, 448, 467,
                ];
                let choices: Vec<&BMove> = user
                    .moves
                    .iter()
                    .filter(|m| {
                        !excluded.contains(&m.id.unwrap_or(-1))
                            && !blocked(m, own, other, target)
                            && executable(m)
                    })
                    .collect();
                if choices.is_empty() {
                    None
                } else {
                    Some(choices[rnd(random, choices.len() as i64) as usize].clone())
                }
            }
            _ => None,
        }
    }

    fn mimic(cx: &Cx, user: &mut Fighter, target: &Fighter, last: Option<i64>) -> bool {
        let Some(last) = last else { return false };
        if [102, 118, 165, 166, 448].contains(&last)
            || !target.moves.iter().any(|m| m.id == Some(last))
            || user.moves.iter().any(|m| m.id == Some(last))
        {
            return false;
        }
        let (Some(index), Some(copied)) = (
            user.moves.iter().position(|m| m.id == Some(102)),
            cx.d.callable(last),
        ) else {
            return false;
        };
        let mut copied = copied.clone();
        user.begin_temporary_form(false);
        copied.pp = 5.min(copied.max_pp);
        user.moves[index] = copied;
        true
    }

    pub fn rapid_spin(conditions: &mut Conds) {
        for key in [
            "leech-seed",
            "trap",
            "trap-move",
            "spikes",
            "toxic-spikes",
            "stealth-rock",
        ] {
            conditions.remove(key);
        }
    }

    pub fn substitute_damage(amount: i64, conditions: &mut Conds) -> Option<i64> {
        let hp = conditions.get("substitute-hp")?;
        let remaining = 0.max(hp - amount);
        conditions.put("substitute-hp", (remaining != 0).then_some(remaining));
        Some(remaining)
    }

    pub fn after_baton_pass(conditions: &Conds) -> Conds {
        let transferred = [
            "confusion",
            "focus-energy",
            "leech-seed",
            "curse",
            "perish",
            "mean-look",
            "substitute-hp",
            "ingrain",
            "aqua-ring",
            "stockpile",
            "stockpile-defense",
            "stockpile-special-defense",
            "lock-on",
            "power-trick",
            "ability-suppressed",
            "mud-sport",
            "water-sport",
            "heal-block",
            "embargo",
            "magnet-rise",
        ];
        Conds(
            conditions
                .0
                .iter()
                .filter(|(k, _)| {
                    SIDE_KEYS.contains(&k.as_str()) || transferred.contains(&k.as_str())
                })
                .map(|(k, v)| (k.clone(), *v))
                .collect(),
        )
    }
}
