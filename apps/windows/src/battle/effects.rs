//! macOS `LocalMoveEffects`, `LocalStatusEffect`, `LocalAbilityEffects`, `LocalAbilityLifecycle`,
//! `LocalBattleMoveFlags` and `WeatherDialogue`.

use super::fighter::{BMove, Fighter, Sex, Status};
use super::support::{effective_types, grounded};
use super::{Conds, Cx, ResidualOrder, StatChange, Step, WeatherPhase};
use crate::pokemon::Random;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

pub fn rnd(random: &mut Random, upper: i64) -> i64 {
    random.next(upper.max(0) as usize) as i64
}

/// `BattleWeatherState`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Weather {
    pub kind: String,
    pub remaining_turns: i64,
    #[serde(default)]
    pub permanent: bool,
}

/// `LocalResidualPage`.
pub struct ResidualPage {
    pub log: usize,
    pub animation: i64,
    pub order: ResidualOrder,
    pub before: (i64, i64),
    pub after: (i64, i64),
}

// ---- WeatherDialogue ----

pub fn weather_display(cx: &Cx, kind: &str) -> String {
    cx.s(match kind {
        "sun" => "쾌청",
        "rain" => "비",
        "sandstorm" => "모래바람",
        "hail" => "싸라기눈",
        _ => "날씨",
    })
}

pub fn weather_starts(cx: &Cx, kind: &str) -> String {
    cx.s(match kind {
        "rain" => "비가 내리기 시작했다!",
        "sun" => "햇살이 강해졌다!",
        "sandstorm" => "모래바람이 불기 시작했다!",
        "hail" => "싸라기눈이 내리기 시작했다!",
        _ => "날씨가 바뀌었다!",
    })
}

fn weather_continues(cx: &Cx, kind: &str) -> String {
    cx.s(match kind {
        "rain" => "비가 계속 내리고 있다!",
        "sun" => "햇살이 강하다!",
        "sandstorm" => "모래바람이 불고 있다!",
        "hail" => "싸라기눈이 내리고 있다!",
        _ => "날씨의 효과가 계속되고 있다.",
    })
}

fn weather_ends(cx: &Cx, kind: &str) -> String {
    cx.s(match kind {
        "rain" => "비가 그쳤다!",
        "sun" => "햇살이 약해졌다!",
        "sandstorm" => "모래바람이 가라앉았다!",
        "hail" => "싸라기눈이 그쳤다!",
        _ => "날씨가 원래대로 돌아왔다!",
    })
}

// ---- LocalBattleMoveFlags ----

pub fn charge_message(cx: &Cx, move_id: i64, name: &str) -> String {
    let source = match move_id {
        13 => "{name}의 주위에서 공기가 소용돌이친다!",
        19 => "{name|은/는} 하늘 높이 날아올랐다!",
        76 => "{name|은/는} 빛을 흡수했다!",
        91 => "{name|은/는} 땅속으로 파고들었다!",
        130 => "{name|은/는} 목을 움츠렸다!",
        143 => "{name|을/를} 격렬한 빛이 감쌌다!",
        291 => "{name|은/는} 물속에 몸을 숨겼다!",
        340 => "{name|은/는} 높이 뛰어올랐다!",
        467 => "{name}의 모습이 순식간에 사라졌다!",
        _ => "{name|은/는} 다음 공격을 준비하고 있다!",
    };
    cx.t(source, &[("name", name)])
}

pub fn semi_invulnerable(id: Option<i64>) -> bool {
    [19, 91, 291, 340, 467].contains(&id.unwrap_or(0))
}

const PROTECT: [u64; 8] = [
    0xffbfffffffffbffe,
    0xff2030ecfffffbef,
    0x77bebfae6f3eff5f,
    0xbee4e3fbf73ef5d3,
    0xfeff6f9c3f90a3fa,
    0x57fe2de5d3f6bffb,
    0xbffdfffdffffdcbf,
    0x000000000007de7f,
];
const COAT: [u64; 8] = [
    0x0001a88010000000,
    0x000030809042e200,
    0x0504020000184a40,
    0x0000004000309000,
    0x8200020002000030,
    0x1000000000008003,
    0x2000000000000010,
    0x0000000000010000,
];
const MIRROR: [u64; 8] = [
    0xffbfffffffffbffe,
    0xff0030acfffffbef,
    0x77bebf8e6f3eff5f,
    0x3ee4e3fbf73ef5d3,
    0xfeff6f9c3f90a2fa,
    0x17ff2de5d3f6bffb,
    0xbffffffdffffdcbf,
    0x00000000000fde7e,
];

fn flag(id: i64, words: &[u64; 8]) -> bool {
    (0..=467).contains(&id) && words[(id / 64) as usize] & (1u64 << (id % 64)) != 0
}
pub fn affected_by_protect(id: i64) -> bool {
    flag(id, &PROTECT)
}
pub fn reflectable(id: i64) -> bool {
    flag(id, &COAT)
}
pub fn mirrorable(id: i64) -> bool {
    flag(id, &MIRROR)
}

// ---- LocalAbilityEffects ----

pub fn weather_kind(
    weather: &Option<Weather>,
    first: &Fighter,
    second: &Fighter,
) -> Option<String> {
    if first.ability_id() == Some("cloud-nine") || second.ability_id() == Some("cloud-nine") {
        return None;
    }
    weather.as_ref().map(|w| w.kind.clone())
}

/// `LocalAbilityEffects.copiedAbility`.
pub fn copied_ability(
    cx: &Cx,
    pet: &Fighter,
    conditions: &Conds,
) -> Option<super::fighter::BAbility> {
    let ability = match conditions
        .get("ability-override")
        .or_else(|| conditions.get("traced-ability"))
        .and_then(|id| cx.d.ability_by_id(id))
    {
        Some(entry) => Some(super::fighter::BAbility {
            id: i64::from(entry.id),
            identifier: entry.identifier.clone(),
            slot: 0,
        }),
        None => pet.ability.clone(),
    };
    let id = ability.as_ref().map(|a| a.identifier.as_str());
    if conditions.has("ability-suppressed") && id != Some("multitype") {
        return None;
    }
    if id == Some("levitate") && (conditions.has("gravity") || conditions.has("ingrain")) {
        return None;
    }
    ability
}

pub fn effective_ability(cx: &Cx, pet: &Fighter, conditions: &Conds) -> Option<String> {
    copied_ability(cx, pet, conditions).map(|a| a.identifier)
}

pub fn effectiveness(
    cx: &Cx,
    kind: &str,
    user: &Fighter,
    target: &Fighter,
    user_conditions: &Conds,
    target_conditions: &Conds,
) -> f64 {
    let _ = user_conditions;
    let mut value = 1.0;
    for defense in effective_types(cx, target, target_conditions) {
        if (user.ability_id() == Some("scrappy") || target_conditions.has("foresight"))
            && defense == "ghost"
            && ["normal", "fighting"].contains(&kind)
        {
            continue;
        }
        if kind == "psychic" && defense == "dark" && target_conditions.has("miracle-eye") {
            continue;
        }
        if kind == "ground" && defense == "flying" && grounded(cx, target, target_conditions) {
            continue;
        }
        value = value * cx.d.factor(kind, &defense) as f64 / 100.0;
    }
    value
}

pub fn absorbs(kind: &str, ability: Option<&str>) -> bool {
    (kind == "water" && matches!(ability, Some("water-absorb" | "dry-skin")))
        || (kind == "electric" && ability == Some("volt-absorb"))
}

pub fn avoids_ground(cx: &Cx, target: &Fighter, ability: Option<&str>, conditions: &Conds) -> bool {
    (ability == Some("levitate") || conditions.has("magnet-rise"))
        && !grounded(cx, target, conditions)
}

pub fn pp_cost(cx: &Cx, mv: &BMove, target: &Fighter) -> i64 {
    if target.ability_id() != Some("pressure") {
        return 1;
    }
    let Some(rule) = cx.d.rule(mv.id) else {
        return 1;
    };
    if rule.self_stats {
        return 1;
    }
    let self_or_field = [
        "heal",
        "rest",
        "splash",
        "light-screen",
        "reflect",
        "focus-energy",
        "protect",
        "endure",
        "ingrain",
        "aqua-ring",
        "refresh",
        "stockpile",
        "swallow",
        "charge",
        "rain",
        "sun",
        "sandstorm",
        "hail",
        "reset-stages",
    ];
    // Heal Bell targets the user's side (RANGE_USER_SIDE in ov12_0224B1FC).
    if self_or_field.contains(&rule.handler.as_str()) || rule.id == 215 {
        1
    } else {
        2
    }
}

fn low_hp_boost(user: &Fighter, kind: &str) -> f64 {
    let boosted = match user.ability_id() {
        Some("overgrow") => "grass",
        Some("blaze") => "fire",
        Some("torrent") => "water",
        Some("swarm") => "bug",
        _ => "",
    };
    if user.hp > 0 && user.hp * 3 <= user.max_hp() && boosted == kind {
        1.5
    } else {
        1.0
    }
}

pub fn power_multiplier(user: &Fighter, kind: &str, power: i64) -> f64 {
    low_hp_boost(user, kind)
        * if user.ability_id() == Some("technician") && power <= 60 {
            1.5
        } else {
            1.0
        }
}

pub fn speed_multiplier(user: &Fighter, weather: Option<&str>) -> f64 {
    match (user.ability_id(), weather) {
        (Some("swift-swim"), Some("rain")) | (Some("chlorophyll"), Some("sun")) => 2.0,
        _ => 1.0,
    }
}

/// Paralysis quarters Speed, but Quick Feet raises a Pokémon with any status by half instead (ov12_0224E4FC.c:1056).
pub fn status_speed_multiplier(pet: &Fighter) -> f64 {
    if pet.ability_id() == Some("quick-feet") && pet.status.is_some() {
        1.5
    } else if pet.status == Some(Status::Paralysis) {
        0.25
    } else {
        1.0
    }
}

pub fn prevents(status: Status, ability: Option<&str>) -> bool {
    match status {
        Status::Paralysis => ability == Some("limber"),
        Status::Sleep => matches!(ability, Some("insomnia" | "vital-spirit")),
        Status::Poison => ability == Some("immunity"),
        Status::Burn => ability == Some("water-veil"),
        Status::Freeze => ability == Some("magma-armor"),
    }
}

pub fn prevents_drop(stat: &str, ability: Option<&str>) -> bool {
    ability == Some("clear-body")
        || ability == Some("keen-eye") && stat == "accuracy"
        || ability == Some("hyper-cutter") && stat == "attack"
}

pub fn effect_chance(chance: i64, user: &Fighter) -> i64 {
    100.min(
        chance
            * if user.ability_id() == Some("serene-grace") {
                2
            } else {
                1
            },
    )
}

// ---- LocalStatusEffect ----

/// `LocalStatusEffect.name(_:isPlayer:wild:)`.
pub fn side_name(cx: &Cx, pokemon: &Fighter, is_player: bool, wild: bool) -> String {
    let name = cx.name(pokemon);
    if is_player != cx.mirrored {
        return name;
    }
    if wild {
        cx.t("야생 {pokemon}", &[("pokemon", &name)])
    } else {
        cx.t("상대 {pokemon}", &[("pokemon", &name)])
    }
}

pub fn condition_name(cx: &Cx, ailment: &str) -> String {
    if ailment == "confusion" {
        return cx.s("혼란");
    }
    Status::from_raw(ailment).map_or_else(|| cx.s("상태이상"), |s| s.display(cx.lang))
}

pub fn unaffected(cx: &Cx, name: &str) -> String {
    cx.t("{name}에게는\n효과가 없는 것 같다…", &[("name", name)])
}

pub fn inflicted(cx: &Cx, ailment: &str, name: &str, toxic: bool) -> String {
    let source = match ailment {
        "poison" if toxic => "{name|은/는}\n맹독에 걸렸다!",
        "poison" => "{name|은/는}\n독에 걸렸다!",
        "sleep" => "{name|은/는}\n잠들어 버렸다!",
        "paralysis" => "{name|은/는} 마비되어\n기술이 나오기 어려워졌다!",
        "burn" => "{name|은/는}\n화상을 입었다!",
        "freeze" => "{name|은/는}\n얼어붙었다!",
        "confusion" => "{name|은/는}\n혼란에 빠졌다!",
        _ => return cx.s("그러나 실패했다!"),
    };
    cx.t(source, &[("name", name)])
}

#[allow(clippy::too_many_arguments)]
pub fn rejection(
    cx: &Cx,
    ailment: &str,
    target: &Fighter,
    ability: Option<&str>,
    conditions: &Conds,
    own: &Conds,
    weather: Option<&str>,
    name: &str,
) -> Option<String> {
    let status = Status::from_raw(ailment);
    let prevented = match status {
        Some(s) => prevents(s, ability),
        None => ailment == "confusion" && ability == Some("own-tempo"),
    };
    if let Some(ability) = ability
        && (prevented
            || (ailment != "confusion" && ability == "leaf-guard" && weather == Some("sun")))
    {
        let ability_name = cx.d.ability_name(ability, cx.lang);
        let condition = condition_name(cx, ailment);
        return Some(cx.t(
            "{name}의 {ability} 때문에\n{ailment} 상태가 되지 않는다!",
            &[
                ("name", name),
                ("ability", &ability_name),
                ("ailment", &condition),
            ],
        ));
    }
    if conditions.has("substitute-hp") {
        return Some(cx.s("그러나 실패했다!"));
    }
    if ailment == "confusion" {
        if conditions.has("confusion") {
            return Some(cx.t("{name|은/는}\n이미 혼란에 빠져 있다!", &[("name", name)]));
        }
    } else {
        if let Some(s) = status
            && target.status == Some(s)
        {
            let source = match s {
                Status::Poison => "{name|은/는}\n이미 독에 걸려 있다!",
                Status::Burn => "{name|은/는}\n이미 화상을 입고 있다!",
                Status::Paralysis => "{name|은/는}\n이미 마비되어 있다!",
                Status::Sleep => "{name|은/는}\n이미 잠들어 있다!",
                Status::Freeze => return Some(cx.s("그러나 실패했다!")),
            };
            return Some(cx.t(source, &[("name", name)]));
        }
        let types = effective_types(cx, target, conditions);
        let has = |t: &str| types.iter().any(|x| x == t);
        if status == Some(Status::Poison) && (has("poison") || has("steel"))
            || status == Some(Status::Burn) && has("fire")
            || status == Some(Status::Freeze) && has("ice")
        {
            return Some(unaffected(cx, name));
        }
        if status == Some(Status::Sleep)
            && target.ability_id() != Some("soundproof")
            && (own.has("uproar-turns") || conditions.has("uproar-turns"))
        {
            return Some(cx.t("{name|은/는}\n소란스러워 잠들 수 없다!", &[("name", name)]));
        }
        if target.status.is_some() {
            return Some(cx.s("그러나 실패했다!"));
        }
    }
    if conditions.has("safeguard") {
        return Some(cx.t(
            "{name|은/는}\n신비의부적으로 보호받고 있다!",
            &[("name", name)],
        ));
    }
    None
}

// ---- LocalAbilityLifecycle ----

pub fn can_inflict(
    cx: &Cx,
    status: Status,
    target: &Fighter,
    ability: Option<&str>,
    weather: Option<&str>,
) -> bool {
    if target.hp <= 0
        || target.status.is_some()
        || prevents(status, ability)
        || (ability == Some("leaf-guard") && weather == Some("sun"))
    {
        return false;
    }
    let types = cx.types(target);
    let has = |t: &str| types.iter().any(|x| x == t);
    !(status == Status::Poison && (has("poison") || has("steel"))
        || status == Status::Burn && has("fire")
        || status == Status::Freeze && has("ice"))
}

fn forewarn_power(m: &BMove) -> i64 {
    let id = m.id.unwrap_or(-1);
    if [12, 32, 90, 329].contains(&id) {
        return 160;
    }
    if [68, 243, 368].contains(&id) {
        return 120;
    }
    if m.power == 0 && m.damage_class != "status" {
        80
    } else {
        m.power
    }
}

/// `LocalAbilityLifecycle.entries` (HGSS `TryAbilityOnEntry`).
#[allow(clippy::too_many_arguments)]
pub fn entries(
    cx: &Cx,
    player: &Fighter,
    opponent: &Fighter,
    player_first: bool,
    pc: &mut Conds,
    oc: &mut Conds,
    ps: &mut Conds,
    os: &mut Conds,
    weather: &mut Option<Weather>,
    logs: &mut Vec<String>,
    stat_changes: &mut BTreeMap<usize, StatChange>,
) {
    let mut entering: Vec<bool> = Vec::new();
    for is_player in if player_first {
        [true, false]
    } else {
        [false, true]
    } {
        if is_player && !pc.has("ability-entered") {
            pc.set("ability-entered", 1);
            entering.push(true);
        }
        if !is_player && !oc.has("ability-entered") {
            oc.set("ability-entered", 1);
            entering.push(false);
        }
    }
    if entering.is_empty() {
        return;
    }
    let pokemon = |p: bool| if p { player } else { opponent };
    let name = |p: bool| cx.name(pokemon(p));
    let ability = |p: bool, pc: &Conds, oc: &Conds| -> Option<String> {
        let traced = if p { pc } else { oc }.has("traced-ability");
        (if traced { pokemon(!p) } else { pokemon(p) })
            .ability_id()
            .map(str::to_owned)
    };
    for &side in &entering {
        if pokemon(side).ability_id() != Some("trace") {
            continue;
        }
        let Some(other) = pokemon(!side).ability.clone() else {
            continue;
        };
        if other.identifier == "trace" {
            continue;
        }
        if side {
            pc.set("traced-ability", other.id)
        } else {
            oc.set("traced-ability", other.id)
        }
        let other_name = cx.d.ability_name(&other.identifier, cx.lang);
        logs.push(cx.t(
            "{pokemon|은/는} {target}의 {other|을/를} 트레이스했다!",
            &[
                ("pokemon", &name(side)),
                ("target", &name(!side)),
                ("other", &other_name),
            ],
        ));
    }
    // Case 2: Sand Stream sets a sandstorm that does not end, unless such a sandstorm is already up
    // (FIELD_CONDITION_SANDSTORM_PERMANENT); a sandstorm from the move becomes the lasting one.
    for &side in &entering {
        if ability(side, pc, oc).as_deref() != Some("sand-stream") || pokemon(side).hp <= 0 {
            continue;
        }
        if weather
            .as_ref()
            .is_some_and(|w| w.kind == "sandstorm" && w.permanent)
        {
            continue;
        }
        *weather = Some(Weather {
            kind: "sandstorm".into(),
            remaining_turns: 5,
            permanent: true,
        });
        logs.push(cx.t(
            "{pokemon}의 모래날림으로\n모래바람이 불기 시작했다!",
            &[("pokemon", &name(side))],
        ));
    }
    for &side in &entering {
        if ability(side, pc, oc).as_deref() != Some("intimidate") || pokemon(!side).hp <= 0 {
            continue;
        }
        let target = !side;
        let target_ability = ability(target, pc, oc);
        let stages = if target { &mut *ps } else { &mut *os };
        if prevents_drop("attack", target_ability.as_deref()) {
            let a =
                cx.d.ability_name(target_ability.as_deref().unwrap_or(""), cx.lang);
            logs.push(cx.t(
                "{name}의 {ability} 때문에\n능력이 떨어지지 않는다!",
                &[("name", &name(target)), ("ability", &a)],
            ));
        } else if stages.d("attack") <= -6 {
            let stat = StatChange::name(cx, "attack");
            logs.push(cx.t(
                "{pokemon}의 {stat|이/가} 더 이상 떨어지지 않는다!",
                &[("pokemon", &name(target)), ("stat", &stat)],
            ));
        } else {
            let before = stages.d("attack");
            let after = (before - 1).clamp(-6, 6);
            stages.set("attack", after);
            stat_changes.insert(
                logs.len(),
                StatChange {
                    is_player: target,
                    stat: "attack".into(),
                    amount: after - before,
                },
            );
            logs.push(cx.t(
                "{pokemon}의 위협으로\n{target}의 공격이 떨어졌다!",
                &[("pokemon", &name(side)), ("target", &name(target))],
            ));
        }
    }
    for &side in &entering {
        if ability(side, pc, oc).as_deref() != Some("download") {
            continue;
        }
        let values = pokemon(!side).stats.as_ref().map_or([10; 6], |s| s.values);
        let factor = |s: i64| {
            if s >= 0 {
                (2 + s) as f64 / 2.0
            } else {
                2.0 / (2 - s) as f64
            }
        };
        let other_stages = if side { &*os } else { &*ps };
        let defense = values[2] as f64 * factor(other_stages.d("defense"));
        let special = values[4] as f64 * factor(other_stages.d("special-defense"));
        let stat = if defense < special {
            "attack"
        } else {
            "special-attack"
        };
        let stages = if side { &mut *ps } else { &mut *os };
        if stages.d(stat) >= 6 {
            let s = StatChange::name(cx, stat);
            logs.push(cx.t(
                "{pokemon}의 {stat|이/가} 더 이상 올라가지 않는다!",
                &[("pokemon", &name(side)), ("stat", &s)],
            ));
        } else {
            let before = stages.d(stat);
            let after = (before + 1).clamp(-6, 6);
            stages.set(stat, after);
            stat_changes.insert(
                logs.len(),
                StatChange {
                    is_player: side,
                    stat: stat.into(),
                    amount: after - before,
                },
            );
            logs.push(cx.s("다운로드로 능력이 올라갔다!"));
        }
    }
    for &side in &entering {
        if ability(side, pc, oc).as_deref() != Some("forewarn") {
            continue;
        }
        let moves = &pokemon(!side).moves;
        let mut best: Option<&BMove> = None;
        for m in moves {
            if best.is_none_or(|b| forewarn_power(b) < forewarn_power(m)) {
                best = Some(m);
            }
        }
        let Some(m) = best else { continue };
        logs.push(cx.t(
            "{pokemon}의 예지몽으로\n{move|을/를} 알아냈다!",
            &[("pokemon", &name(side)), ("move", &cx.move_name(m))],
        ));
    }
    for &side in &entering {
        if ability(side, pc, oc).as_deref() != Some("frisk") || pokemon(!side).hp <= 0 {
            continue;
        }
        let Some(item) = pokemon(!side).held_item.as_deref() else {
            continue;
        };
        logs.push(cx.t(
            "{pokemon|은/는} 상대를 통찰해서\n{item|을/를} 찾아냈다!",
            &[
                ("pokemon", &name(side)),
                ("item", &super::held::name(cx, item)),
            ],
        ));
    }
    for &side in &entering {
        if ability(side, pc, oc).as_deref() == Some("mold-breaker") {
            logs.push(cx.t("{pokemon|은/는} 틀깨기다!", &[("pokemon", &name(side))]));
        }
    }
    for &side in &entering {
        if ability(side, pc, oc).as_deref() == Some("pressure") {
            logs.push(cx.t(
                "{pokemon|은/는} 프레셔를 발산하고 있다!",
                &[("pokemon", &name(side))],
            ));
        }
    }
}

/// `LocalAbilityLifecycle.afterHit`. Returns stage changes as (log index, stat, delta).
#[allow(clippy::too_many_arguments)]
pub fn ability_after_hit(
    cx: &Cx,
    user: &mut Fighter,
    target: &mut Fighter,
    mv: &BMove,
    target_ability: Option<&str>,
    own: &mut Conds,
    target_stages: &mut Conds,
    critical: bool,
    random: &mut Random,
    weather: Option<&str>,
    logs: &mut Vec<String>,
    on_stage: &mut dyn FnMut(usize, &str, i64),
) {
    if critical && target.hp > 0 && target_ability == Some("anger-point") {
        let before = target_stages.d("attack");
        if before < 6 {
            target_stages.set("attack", 6);
            on_stage(logs.len(), "attack", 6 - before);
            logs.push(cx.t(
                "{pokemon|은/는} 분노의경혈로\n공격을 최대로 올렸다!",
                &[("pokemon", &cx.name(target))],
            ));
        }
    }
    if !cx.d.contact_moves.contains(&mv.id.unwrap_or(-1)) || user.hp <= 0 {
        return;
    }
    let (ug, tg) = (user.gender(cx.d), target.gender(cx.d));
    if target_ability == Some("cute-charm")
        && target.hp > 0
        && ug != Sex::Genderless
        && tg != Sex::Genderless
        && ug != tg
        && user.ability_id() != Some("oblivious")
        && !own.has("infatuation")
        && rnd(random, 10) < 3
    {
        own.set("infatuation", 1);
        logs.push(cx.s("헤롱헤롱바디로 상대에게 반했다!"));
    }
    let status = match target_ability {
        Some("static") => (rnd(random, 10) < 3).then_some(Status::Paralysis),
        Some("poison-point") => (rnd(random, 10) < 3).then_some(Status::Poison),
        Some("flame-body") => (rnd(random, 10) < 3).then_some(Status::Burn),
        Some("effect-spore") => match rnd(random, 100) {
            r if r < 10 => Some(Status::Sleep),
            r if r < 20 => Some(Status::Paralysis),
            r if r < 30 => Some(Status::Poison),
            _ => None,
        },
        _ => None,
    };
    if let Some(status) = status
        && can_inflict(cx, status, user, user.ability_id(), weather)
    {
        user.status = Some(status);
        if status == Status::Sleep {
            own.set("sleep", 2 + rnd(random, 4));
        }
        logs.push(cx.s("상대의 특성으로 상태 이상에 걸렸다!"));
    }
}

/// `LocalAbilityLifecycle.endTurn`.
/// Set at the end of each turn and dropped on a switch: the Pokémon has been out for a whole turn.
pub const SETTLED_KEY: &str = "settled";

/// "{pokemon}'s {ability} raised its {stat}!" for Speed Boost and Steadfast.
pub fn ability_raised(cx: &Cx, pet: &Fighter, ability: &str, stat: &str) -> String {
    cx.t(
        "{pokemon}의 {ability|으로/로}\n{stat|이/가} 올라갔다!",
        &[
            ("pokemon", &cx.name(pet)),
            ("ability", &cx.d.ability_name(ability, cx.lang)),
            ("stat", &StatChange::name(cx, stat)),
        ],
    )
}

/// ov12_02253068: Speed Boost skips the turn its Pokémon came in; Shed Skin may cure a status.
/// Returns the log index of a Speed Boost raise.
pub fn ability_end_turn(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &mut Conds,
    stages: &mut Conds,
    weather: Option<&str>,
    random: &mut Random,
    logs: &mut Vec<String>,
) -> Option<usize> {
    if pet.hp <= 0 {
        return None;
    }
    let ability = effective_ability(cx, pet, conditions);
    let ability = ability.as_deref();
    let settled = conditions.has(SETTLED_KEY);
    conditions.set(SETTLED_KEY, 1);
    let mut boosted = None;
    if ability == Some("speed-boost") && settled && stages.d("speed") < 6 {
        stages.set("speed", stages.d("speed") + 1);
        boosted = Some(logs.len());
        logs.push(ability_raised(cx, pet, "speed-boost", "speed"));
    }
    if pet.status.is_none() {
        return boosted;
    }
    if ability == Some("hydration") && weather == Some("rain")
        || ability == Some("shed-skin") && rnd(random, 10) < 3
    {
        pet.status = None;
        conditions.remove("sleep");
        conditions.remove("toxic");
        logs.push(cx.t(
            "{pokemon}의 상태가 회복되었다!",
            &[("pokemon", &cx.name(pet))],
        ));
    }
    boosted
}

pub fn trapped(cx: &Cx, user: &Fighter, target: &Fighter) -> bool {
    if target.hp == 0 {
        return false;
    }
    match target.ability_id() {
        Some("shadow-tag") => user.ability_id() != Some("shadow-tag"),
        Some("magnet-pull") => cx.types(user).iter().any(|t| t == "steel"),
        Some("arena-trap") => {
            !cx.types(user).iter().any(|t| t == "flying") && user.ability_id() != Some("levitate")
        }
        _ => false,
    }
}

pub fn steal(target: &mut Fighter, user: &mut Fighter, ignoring_ability: bool) -> bool {
    if user.held_item.is_some()
        || user.knocked_off_item.is_some()
        || target.held_item.is_none()
        || !(ignoring_ability || target.ability_id() != Some("sticky-hold"))
    {
        return false;
    }
    user.held_item = target.held_item.take();
    true
}

// ---- LocalMoveEffects ----

pub fn prepare(conditions: &mut Conds) {
    for key in ["protect", "endure", "flinch", "acted", "damage-this-turn"] {
        conditions.remove(key);
    }
}

/// `LocalMoveEffects.canAct`. `on_confusion` gets the log index of the confusion page.
#[allow(clippy::too_many_arguments)]
pub fn can_act(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &mut Conds,
    random: &mut Random,
    logs: &mut Vec<String>,
    sleeping_move: bool,
    thawing_move: Option<&BMove>,
    on_confusion: &mut dyn FnMut(usize),
) -> bool {
    let name = cx.name(pet);
    let n = [("name", name.as_str())];
    conditions.set("acted", 1);
    if conditions.remove("recharge").is_some() {
        logs.push(cx.t("{name|은/는} 반동으로 움직일 수 없다!", &n));
        return false;
    }
    if conditions.has("flinch") {
        logs.push(cx.t("{name|은/는} 풀이 죽어서 움직일 수 없다!", &n));
        return false;
    }
    if pet.status == Some(Status::Sleep) {
        let turns = match conditions.get("sleep") {
            Some(t) => t,
            None => 2 + rnd(random, 4),
        };
        let decrement = if pet.ability_id() == Some("early-bird") {
            2
        } else {
            1
        };
        if turns > decrement {
            conditions.set("sleep", turns - decrement);
            if !sleeping_move {
                logs.push(cx.t("{name|은/는} 잠들어 있다!", &n));
                return false;
            }
        } else {
            pet.status = None;
            conditions.remove("sleep");
        }
    } else {
        conditions.remove("sleep");
    }
    // ov12_0224B528 case 2: THAW_AND_BURN_HIT and RECOIL_BURN_HIT moves are never stopped by the freeze;
    // case 15 then defrosts the user (subscript_0030_DefrostedByMove) once the later checks pass.
    let mut defrosts_by_move = false;
    if pet.status == Some(Status::Freeze) {
        if rnd(random, 5) == 0 {
            pet.status = None;
            logs.push(cx.t("{name}의 얼음이 녹았다!", &n));
        } else if thawing_move.is_some() {
            defrosts_by_move = true;
        } else {
            logs.push(cx.t("{name|은/는} 얼어붙어 있다!", &n));
            return false;
        }
    }
    if pet.status == Some(Status::Paralysis)
        && pet.ability_id() != Some("magic-guard")
        && rnd(random, 4) == 0
    {
        logs.push(cx.t("{name|은/는} 몸이 저려서 움직일 수 없다!", &n));
        return false;
    }
    if conditions.has("infatuation") && pet.ability_id() != Some("oblivious") && rnd(random, 2) == 0
    {
        logs.push(cx.t("{name|은/는} 사랑에 빠져 움직일 수 없다!", &n));
        return false;
    }
    if let Some(turns) = conditions.get("confusion") {
        if turns <= 1 {
            conditions.remove("confusion");
            logs.push(cx.t("{name|은/는} 혼란에서 벗어났다!", &n));
        } else {
            on_confusion(logs.len());
            logs.push(cx.t("{name|은/는}\n혼란에 빠져 있다!", &n));
            conditions.set("confusion", turns - 1);
            if rnd(random, 2) == 0 {
                let (attack, defense) = pet
                    .stats
                    .as_ref()
                    .map_or((10, 10), |s| (s.values[1], s.values[2]));
                let base = (2 * pet.level / 5 + 2) * 40 * attack / defense.max(1) / 50 + 2;
                let damage = 1.max(base * (85 + rnd(random, 16)) / 100);
                pet.hp = 0.max(pet.hp - damage);
                logs.push(cx.s("영문도 모른 채\n자신을 공격했다!"));
                return false;
            }
        }
    }
    if defrosts_by_move && let Some(m) = thawing_move {
        pet.status = None;
        logs.push(cx.t(
            "{name}의 얼음이 {move|으로/로} 녹았다!",
            &[("name", &name), ("move", &cx.move_name(m))],
        ));
    }
    true
}

/// `LocalMoveEffects.apply`: true when the effect fully resolves the move.
#[allow(clippy::too_many_arguments)]
pub fn apply(
    cx: &Cx,
    rule: &super::data::Rule,
    user: &mut Fighter,
    target: &mut Fighter,
    own: &mut Conds,
    other: &mut Conds,
    own_stages: &mut Conds,
    other_stages: &mut Conds,
    random: &mut Random,
    logs: &mut Vec<String>,
    names: (&str, &str),
    failed_flag: &mut bool,
) -> bool {
    let (user_name, target_name) = names;
    let mut failed = |logs: &mut Vec<String>| {
        *failed_flag = true;
        logs.push(cx.s("그러나 실패했다!"));
    };
    let un = [("name", user_name)];
    match rule.handler.as_str() {
        "leech-seed" => {
            if cx.types(target).iter().any(|t| t == "grass") || other.has("leech-seed") {
                failed(logs)
            } else {
                other.set("leech-seed", 1);
                logs.push(cx.t("{pokemon}에게 씨가 심어졌다!", &[("pokemon", target_name)]));
            }
        }
        h @ ("light-screen" | "reflect") => {
            if own.has(h) {
                failed(logs)
            } else {
                own.set(h, 5);
                logs.push(cx.s(if h == "reflect" {
                    "리플렉터로 물리 공격에 강해졌다!"
                } else {
                    "빛의장막으로 특수 공격에 강해졌다!"
                }));
            }
        }
        "focus-energy" => {
            if own.has("focus-energy") {
                failed(logs)
            } else {
                own.set("focus-energy", 2);
                logs.push(cx.t("{name|은/는} 급소를 노리기 시작했다!", &un));
            }
        }
        h @ ("ingrain" | "aqua-ring") => {
            if own.has(h) {
                failed(logs)
            } else {
                own.set(h, 1);
                logs.push(cx.t(
                    if h == "ingrain" {
                        "{name|은/는} 뿌리를 박았다!"
                    } else {
                        "{name|은/는} 물의 고리로 몸을 감쌌다!"
                    },
                    &un,
                ));
            }
        }
        h @ ("protect" | "endure") => {
            let streak = 8.min(own.d("protection-streak"));
            if rnd(random, 1 << streak) != 0 {
                own.set("protection-streak", 0);
                failed(logs)
            } else {
                own.set(h, 1);
                own.set("protection-streak", streak + 1);
                logs.push(cx.t(
                    if h == "protect" {
                        "{name|은/는} 방어 태세를 취했다!"
                    } else {
                        "{name|은/는} 공격을 버틸 태세를 취했다!"
                    },
                    &un,
                ));
            }
        }
        "refresh" => {
            if matches!(
                user.status,
                Some(Status::Poison | Status::Burn | Status::Paralysis)
            ) {
                user.status = None;
                own.remove("toxic");
                logs.push(cx.t("{name}의 상태 이상이 원래대로 돌아왔다!", &un));
            } else {
                failed(logs)
            }
        }
        "copy-stages" => {
            *own_stages = other_stages.clone();
            logs.push(cx.t(
                "{name|은/는} {target}의 능력 변화를 복사했다!",
                &[("name", user_name), ("target", target_name)],
            ));
        }
        h @ ("swap-offense" | "swap-defense") => {
            let keys = if h == "swap-offense" {
                ["attack", "special-attack"]
            } else {
                ["defense", "special-defense"]
            };
            for key in keys {
                let previous = own_stages.d(key);
                own_stages.set(key, other_stages.d(key));
                other_stages.set(key, previous);
            }
            logs.push(cx.t(
                if h == "swap-offense" {
                    "{name|은/는} 상대와 공격·특수공격의 능력 변화를 바꿨다!"
                } else {
                    "{name|은/는} 상대와 방어·특수방어의 능력 변화를 바꿨다!"
                },
                &un,
            ));
        }
        "stockpile" => {
            if own.d("stockpile") >= 3 {
                failed(logs);
                return true;
            }
            own.add("stockpile", 1);
            for key in ["defense", "special-defense"] {
                let before = own_stages.d(key);
                own_stages.set(key, 6.min(before + 1));
                own.add(&format!("stockpile-{key}"), own_stages.d(key) - before);
            }
            let count = own.d("stockpile").to_string();
            logs.push(cx.t(
                "{name|은/는} {count}개 비축했다!",
                &[("name", user_name), ("count", &count)],
            ));
        }
        "swallow" => {
            let count = own.d("stockpile");
            if !own.has("stockpile") || count <= 0 || user.hp >= user.max_hp() {
                failed(logs);
                return true;
            }
            let max = user.max_hp();
            user.hp = max.min(
                user.hp
                    + 1.max(
                        max / match count {
                            3 => 1,
                            2 => 2,
                            _ => 4,
                        },
                    ),
            );
            clear_stockpile(own, own_stages);
            logs.push(cx.s("비축한 힘으로 HP를 회복했다!"));
        }
        _ => return false,
    }
    true
}

pub fn clear_stockpile(conditions: &mut Conds, stages: &mut Conds) {
    for key in ["defense", "special-defense"] {
        let removed = conditions.remove(&format!("stockpile-{key}")).unwrap_or(0);
        stages.set(key, (-6).max(stages.d(key) - removed));
    }
    conditions.remove("stockpile");
}

/// `LocalBattleResidualFeedback.bindAnimation`.
fn bind_animation(move_id: Option<i64>) -> i64 {
    match move_id.unwrap_or(0) {
        35 => 34,
        83 => 35,
        463 => 36,
        128 => 37,
        250 => 38,
        328 => 39,
        _ => 33,
    }
}

/// `LocalMoveEffects.residual`.
pub fn residual(
    cx: &Cx,
    pet: &mut Fighter,
    recipient: &mut Fighter,
    conditions: &mut Conds,
    logs: &mut Vec<String>,
    pages: &mut Vec<ResidualPage>,
) {
    let name = cx.name(pet);
    let n = [("name", name.as_str())];
    if pet.status != Some(Status::Poison) {
        conditions.remove("toxic");
    }
    if pet.hp > 0
        && conditions.has("leech-seed")
        && recipient.hp > 0
        && pet.ability_id() != Some("magic-guard")
    {
        let before = (pet.hp, recipient.hp);
        let damage = pet.hp.min(1.max(pet.max_hp() / 8));
        pet.hp -= damage;
        if pet.ability_id() == Some("liquid-ooze") {
            recipient.hp = 0.max(recipient.hp - damage);
        } else {
            recipient.hp = recipient.max_hp().min(recipient.hp + damage);
        }
        pages.push(ResidualPage {
            log: logs.len(),
            animation: 32,
            order: ResidualOrder::DrainBeforeMessage,
            before,
            after: (pet.hp, recipient.hp),
        });
        logs.push(cx.t("{name|은/는} 씨뿌리기로 체력을 빼앗겼다!", &n));
    }
    if pet.hp > 0
        && matches!(pet.status, Some(Status::Poison | Status::Burn))
        && pet.ability_id() != Some("magic-guard")
    {
        let count = conditions.get("toxic");
        let poison = pet.status == Some(Status::Poison);
        let damage = match count {
            Some(c) if poison => 1.max(pet.max_hp() * c / 16),
            _ => 1.max(pet.max_hp() / 8),
        };
        if let Some(c) = count {
            conditions.set("toxic", 15.min(c + 1));
        }
        let before = (pet.hp, recipient.hp);
        pet.hp = 0.max(pet.hp - damage);
        pages.push(ResidualPage {
            log: logs.len(),
            animation: if poison { 2 } else { 3 },
            order: ResidualOrder::MessageFirst,
            before,
            after: (pet.hp, recipient.hp),
        });
        logs.push(cx.t(
            if poison {
                "{name|은/는} 독에 의해 데미지를 입었다!"
            } else {
                "{name|은/는} 화상에 의해 데미지를 입었다!"
            },
            &n,
        ));
    }
    if pet.hp > 0 {
        for key in ["aqua-ring", "ingrain"] {
            if conditions.has(key) && pet.hp < pet.max_hp() {
                let before = (pet.hp, recipient.hp);
                pet.hp = pet.max_hp().min(pet.hp + 1.max(pet.max_hp() / 16));
                let (animation, order) = if key == "ingrain" {
                    (40, ResidualOrder::AnimationFirst)
                } else {
                    (14, ResidualOrder::MessageFirst)
                };
                pages.push(ResidualPage {
                    log: logs.len(),
                    animation,
                    order,
                    before,
                    after: (pet.hp, recipient.hp),
                });
                logs.push(cx.t("{name}의 HP가 회복되었다!", &n));
            }
        }
        if conditions.d("trap") > 0 && recipient.hp > 0 {
            let before = (pet.hp, recipient.hp);
            pet.hp = 0.max(pet.hp - 1.max(pet.max_hp() / 16));
            pages.push(ResidualPage {
                log: logs.len(),
                animation: bind_animation(conditions.get("trap-move")),
                order: ResidualOrder::AnimationFirst,
                before,
                after: (pet.hp, recipient.hp),
            });
            logs.push(cx.t("{name|은/는} 조여 오는 공격에 상처를 입었다!", &n));
        } else {
            conditions.remove("trap");
        }
    }
    for key in ["light-screen", "reflect", "charge", "trap"] {
        if let Some(count) = conditions.get(key) {
            conditions.put(key, (count > 1).then_some(count - 1));
        }
    }
}

/// `LocalMoveEffects.weatherResidual`.
#[allow(clippy::too_many_arguments)]
pub fn weather_residual(
    cx: &Cx,
    player: &mut Fighter,
    opponent: &mut Fighter,
    weather: &mut Option<Weather>,
    player_first: bool,
    logs: &mut Vec<String>,
    on_step: &mut dyn FnMut(Step),
) {
    let Some(current) = weather.clone() else {
        return;
    };
    if current.remaining_turns <= 1 {
        *weather = None;
        let message = weather_ends(cx, &current.kind);
        logs.push(message.clone());
        let mut s = Step::new(player, opponent, message);
        s.weather = Some((current.kind.clone(), WeatherPhase::Ends));
        on_step(s);
        return;
    }
    if !current.permanent {
        *weather = Some(Weather {
            kind: current.kind.clone(),
            remaining_turns: current.remaining_turns - 1,
            permanent: false,
        });
    }
    let message = weather_continues(cx, &current.kind);
    logs.push(message.clone());
    let mut s = Step::new(player, opponent, message);
    s.weather = Some((current.kind.clone(), WeatherPhase::Continues));
    on_step(s);
    if weather_kind(&Some(current.clone()), player, opponent).is_none() {
        return;
    }
    for is_player in if player_first {
        [true, false]
    } else {
        [false, true]
    } {
        let (php, ohp) = (player.hp, opponent.hp);
        let effect = if is_player {
            weather_effect(cx, player, &current.kind)
        } else {
            weather_effect(cx, opponent, &current.kind)
        };
        let Some(effect) = effect else { continue };
        let (now, then) = if is_player {
            (player.hp, php)
        } else {
            (opponent.hp, ohp)
        };
        logs.push(effect.clone());
        let mut s = Step::new(player, opponent, effect).hp(Some(php), Some(ohp));
        s.weather = if now < then {
            Some((current.kind.clone(), WeatherPhase::Damage(is_player)))
        } else if now > then {
            Some((current.kind.clone(), WeatherPhase::Heal(is_player)))
        } else {
            None
        };
        on_step(s);
    }
}

fn weather_effect(cx: &Cx, pet: &mut Fighter, kind: &str) -> Option<String> {
    if pet.hp <= 0 {
        return None;
    }
    let name = cx.name(pet);
    if kind == "rain" || kind == "sun" {
        // battle_command.c:3409: Solar Power costs 1/8 of max HP in sun, like Dry Skin.
        if kind == "sun" && pet.ability_id() == Some("solar-power") {
            pet.hp = 0.max(pet.hp - 1.max(pet.max_hp() / 8));
            return Some(cx.t("{name|은/는} 선파워로 상처를 입었다!", &[("name", &name)]));
        }
        if pet.ability_id() != Some("dry-skin") {
            return None;
        }
        if kind == "rain" {
            if pet.hp >= pet.max_hp() {
                return None;
            }
            pet.hp = pet.max_hp().min(pet.hp + 1.max(pet.max_hp() / 8));
            return Some(cx.t("{name|은/는} 건조피부로 HP를 회복했다!", &[("name", &name)]));
        }
        pet.hp = 0.max(pet.hp - 1.max(pet.max_hp() / 8));
        return Some(cx.t("{name|은/는} 건조피부로 상처를 입었다!", &[("name", &name)]));
    }
    let immune: &[&str] = if kind == "hail" {
        &["ice"]
    } else {
        &["rock", "ground", "steel"]
    };
    if cx.types(pet).iter().any(|t| immune.contains(&t.as_str()))
        || pet.ability_id() == Some("magic-guard")
        || (kind == "sandstorm" && pet.ability_id() == Some("sand-veil"))
        || (kind == "hail" && pet.ability_id() == Some("snow-cloak"))
    {
        return None;
    }
    pet.hp = 0.max(pet.hp - 1.max(pet.max_hp() / 16));
    let w = weather_display(cx, kind);
    Some(cx.t(
        "{weather|이/가} {pokemon|을/를} 덮쳤다!",
        &[("weather", &w), ("pokemon", &name)],
    ))
}
