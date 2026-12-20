//! macOS `LocalHeldItems`: HGSS battle effects of held items and berries.

use super::effects::{can_inflict, effective_ability, inflicted, rnd};
use super::fighter::{Fighter, Status};
use super::{Conds, Cx, STATS};
use crate::pokemon::Random;

/// `active`: Klutz and Embargo leave a held item without effect.
pub fn active(cx: &Cx, pet: &Fighter, conditions: &Conds) -> Option<String> {
    if effective_ability(cx, pet, conditions).as_deref() == Some("klutz")
        || conditions.has("embargo")
    {
        return None;
    }
    pet.held_item.clone()
}

fn is(cx: &Cx, pet: &Fighter, conditions: &Conds, item: &str) -> bool {
    active(cx, pet, conditions).as_deref() == Some(item)
}

fn parameter(cx: &Cx, id: &str) -> i64 {
    cx.d.item(Some(id)).map_or(0, |i| i.param)
}

pub fn name(cx: &Cx, id: &str) -> String {
    cx.d.held_item_name(id, cx.lang)
}

pub fn speed_multiplier(cx: &Cx, pet: &Fighter, conditions: &Conds) -> f64 {
    if is(cx, pet, conditions, "choice-scarf") {
        1.5
    } else {
        1.0
    }
}

pub fn attack_multiplier(cx: &Cx, pet: &Fighter, conditions: &Conds, special: bool) -> f64 {
    if is(
        cx,
        pet,
        conditions,
        if special {
            "choice-specs"
        } else {
            "choice-band"
        },
    ) {
        1.5
    } else {
        1.0
    }
}

/// `CalcMoveDamage` `sTypeEnhancingItems`: Metal Coat (`HOLD_EFFECT_STRENGTHEN_STEEL`) adds 20% to Steel moves.
pub fn type_power(cx: &Cx, power: i64, pet: &Fighter, conditions: &Conds, kind: &str) -> i64 {
    if kind == "steel" && is(cx, pet, conditions, "metal-coat") {
        power * (100 + parameter(cx, "metal-coat")) / 100
    } else {
        power
    }
}

/// `HOLD_EFFECT_FLINCH_CHANCE`: King's Rock makes a damaging move flinch 10% of the time when the move has flag
/// bit 5 in `waza_tbl.narc`. Rolls only for a holder, so battles without the item keep their random sequence.
pub fn kings_rock_flinches(
    cx: &Cx,
    pet: &Fighter,
    conditions: &Conds,
    move_id: Option<i64>,
    random: &mut Random,
) -> bool {
    if !is(cx, pet, conditions, "kings-rock") {
        return false;
    }
    rnd(random, 100) < parameter(cx, "kings-rock")
        && KINGS_ROCK_MOVES.contains(&move_id.unwrap_or(0))
}

const KINGS_ROCK_MOVES: [i64; 202] = [
    1, 2, 3, 4, 5, 6, 10, 11, 13, 15, 16, 17, 19, 20, 21, 22, 24, 25, 26, 27, 30, 31, 33, 35, 36,
    37, 38, 42, 49, 55, 56, 57, 63, 64, 65, 66, 67, 69, 70, 75, 76, 80, 82, 83, 88, 89, 91, 98, 99,
    101, 117, 120, 121, 127, 128, 129, 130, 131, 136, 140, 143, 149, 152, 153, 154, 155, 163, 165,
    167, 173, 175, 177, 179, 183, 185, 198, 200, 205, 206, 210, 211, 216, 218, 222, 224, 225, 229,
    233, 237, 238, 239, 245, 250, 251, 253, 255, 279, 280, 283, 284, 291, 292, 301, 307, 308, 309,
    311, 314, 315, 318, 324, 325, 327, 328, 330, 331, 332, 333, 337, 338, 340, 341, 342, 344, 345,
    348, 350, 351, 352, 354, 358, 359, 360, 362, 365, 369, 370, 371, 372, 376, 378, 386, 387, 389,
    395, 396, 398, 399, 400, 401, 402, 403, 404, 406, 407, 408, 409, 410, 413, 414, 416, 418, 419,
    420, 421, 422, 423, 424, 425, 426, 427, 428, 429, 430, 431, 434, 435, 436, 437, 438, 439, 440,
    441, 442, 443, 444, 447, 449, 450, 451, 452, 453, 454, 457, 458, 459, 460, 462, 463, 465, 466,
    467,
];

pub fn power(cx: &Cx, power: i64, pet: &Fighter, conditions: &Conds, special: bool) -> i64 {
    let item = if special {
        "wise-glasses"
    } else {
        "muscle-band"
    };
    if is(cx, pet, conditions, item) {
        power * (100 + parameter(cx, item)) / 100
    } else {
        power
    }
}

pub fn damage_multiplier(cx: &Cx, pet: &Fighter, conditions: &Conds, effectiveness: f64) -> f64 {
    match active(cx, pet, conditions).as_deref() {
        Some("expert-belt") if effectiveness > 1.0 => {
            (100 + parameter(cx, "expert-belt")) as f64 / 100.0
        }
        Some("life-orb") => (100 + parameter(cx, "life-orb")) as f64 / 100.0,
        _ => 1.0,
    }
}

pub fn accuracy_multiplier(cx: &Cx, target: &Fighter, conditions: &Conds) -> f64 {
    if is(cx, target, conditions, "bright-powder") {
        (100 - parameter(cx, "bright-powder")) as f64 / 100.0
    } else {
        1.0
    }
}

/// Rolls only for a holder, so battles without the item keep their random sequence.
pub fn quick_claw(cx: &Cx, pet: &Fighter, conditions: &Conds, random: &mut Random) -> bool {
    is(cx, pet, conditions, "quick-claw")
        && rnd(random, 100 / parameter(cx, "quick-claw").max(1)) == 0
}

/// `endure`: Focus Band or Focus Sash leaves 1 HP; returns the item that held on.
pub fn endure(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &mut Conds,
    damage: i64,
    random: &mut Random,
) -> Option<String> {
    let item = active(cx, pet, conditions);
    let holds = (item.as_deref() == Some("focus-band")
        && rnd(random, 100) < parameter(cx, "focus-band"))
        || (item.as_deref() == Some("focus-sash") && pet.hp == pet.max_hp());
    let item = item?;
    if !holds || damage < pet.hp {
        return None;
    }
    if item == "focus-sash" {
        consume(cx, pet, &item, conditions);
    }
    Some(item)
}

pub fn endure_message(cx: &Cx, pet: &Fighter, item: &str) -> String {
    cx.t(
        "{pokemon|은/는} {item|으로/로} 버텼다!",
        &[("pokemon", &cx.name(pet)), ("item", &name(cx, item))],
    )
}

pub fn skips_charge(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &mut Conds,
    logs: &mut Vec<String>,
) -> bool {
    if !is(cx, pet, conditions, "power-herb") {
        return false;
    }
    consume(cx, pet, "power-herb", conditions);
    logs.push(cx.t(
        "{pokemon|은/는} {item|으로/로}\n힘을 모두 모았다!",
        &[
            ("pokemon", &cx.name(pet)),
            ("item", &name(cx, "power-herb")),
        ],
    ));
    true
}

/// Shell Bell, then Life Orb. Returns HP before and after.
pub fn after_move(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &Conds,
    damage_dealt: i64,
    damaging: bool,
    logs: &mut Vec<String>,
) -> Option<(i64, i64)> {
    if pet.hp <= 0 || damage_dealt <= 0 {
        return None;
    }
    let before = pet.hp;
    match active(cx, pet, conditions).as_deref() {
        Some("shell-bell") => {
            if pet.hp >= pet.max_hp() || conditions.has("heal-block") {
                return None;
            }
            pet.hp = pet
                .max_hp()
                .min(pet.hp + 1.max(damage_dealt / parameter(cx, "shell-bell").max(1)));
            logs.push(little_hp(cx, pet, "shell-bell"));
        }
        Some("life-orb") => {
            if !damaging || effective_ability(cx, pet, conditions).as_deref() == Some("magic-guard")
            {
                return None;
            }
            pet.hp = 0.max(pet.hp - 1.max(pet.max_hp() / 10));
            logs.push(cx.t(
                "{pokemon}의 HP가 조금 줄었다!",
                &[("pokemon", &cx.name(pet))],
            ));
        }
        _ => return None,
    }
    Some((before, pet.hp))
}

pub fn leftovers(cx: &Cx, pet: &mut Fighter, conditions: &Conds, logs: &mut Vec<String>) -> bool {
    if !is(cx, pet, conditions, "leftovers")
        || pet.hp <= 0
        || pet.hp >= pet.max_hp()
        || conditions.has("heal-block")
    {
        return false;
    }
    pet.hp = pet.max_hp().min(pet.hp + 1.max(pet.max_hp() / 16));
    logs.push(little_hp(cx, pet, "leftovers"));
    true
}

pub fn orb(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &mut Conds,
    weather: Option<&str>,
    logs: &mut Vec<String>,
) -> Option<Status> {
    let status = match active(cx, pet, conditions).as_deref() {
        Some("toxic-orb") => Status::Poison,
        Some("flame-orb") => Status::Burn,
        _ => return None,
    };
    let ability = effective_ability(cx, pet, conditions);
    if conditions.has("safeguard") || !can_inflict(cx, status, pet, ability.as_deref(), weather) {
        return None;
    }
    pet.status = Some(status);
    if status == Status::Poison {
        conditions.set("toxic", 1);
    }
    logs.push(inflicted(
        cx,
        status.raw(),
        &cx.name(pet),
        status == Status::Poison,
    ));
    Some(status)
}

/// `use`: berries and herbs that fire as soon as their condition holds. White Herb needs the stages.
pub fn use_item(
    cx: &Cx,
    pet: &mut Fighter,
    conditions: &mut Conds,
    stages: Option<&mut Conds>,
    logs: &mut Vec<String>,
) -> bool {
    if pet.hp <= 0 {
        return false;
    }
    let Some(item) = active(cx, pet, conditions) else {
        return false;
    };
    let pokemon = cx.name(pet);
    let item_name = name(cx, &item);
    let pairs = [("pokemon", pokemon.as_str()), ("item", item_name.as_str())];
    match item.as_str() {
        "oran-berry" | "sitrus-berry" => {
            if pet.hp * 2 > pet.max_hp() || conditions.has("heal-block") {
                return false;
            }
            let amount = if item == "oran-berry" {
                parameter(cx, &item)
            } else {
                pet.max_hp() * parameter(cx, &item) / 100
            };
            pet.hp = pet.max_hp().min(pet.hp + 1.max(amount));
            logs.push(cx.t("{pokemon|은/는} {item|으로/로} HP를 회복했다!", &pairs));
        }
        "leppa-berry" => {
            let Some(slot) = pet.moves.iter().position(|m| m.pp == 0) else {
                return false;
            };
            pet.moves[slot].pp = pet.moves[slot].max_pp.min(parameter(cx, &item));
            let m = cx.move_name(&pet.moves[slot]);
            logs.push(cx.t(
                "{pokemon|은/는} {item|으로/로}\n{move}의 PP를 회복했다!",
                &[("pokemon", &pokemon), ("item", &item_name), ("move", &m)],
            ));
        }
        "lum-berry" => {
            let confused = conditions.has("confusion");
            let status = pet.status;
            if status.is_none() && !confused {
                return false;
            }
            clear_status(pet, conditions);
            conditions.remove("confusion");
            logs.push(match status {
                Some(_) if confused => cx.t(
                    "{pokemon|은/는} {item|으로/로}\n상태 이상이 나았다!",
                    &pairs,
                ),
                Some(s) => cure_message(cx, s, &pairs),
                None => cx.t("{pokemon|은/는} {item|으로/로}\n혼란이 풀렸다!", &pairs),
            });
        }
        "white-herb" => {
            let Some(stages) = stages else { return false };
            let lowered: Vec<&str> = STATS.into_iter().filter(|s| stages.d(s) < 0).collect();
            if lowered.is_empty() {
                return false;
            }
            for s in lowered {
                stages.set(s, 0);
            }
            logs.push(cx.t(
                "{pokemon|은/는} {item|으로/로}\n능력이 원래대로 돌아왔다!",
                &pairs,
            ));
        }
        "mental-herb" => {
            if conditions.remove("infatuation").is_none() {
                return false;
            }
            logs.push(cx.t(
                "{pokemon|은/는} {item|으로/로}\n헤롱헤롱 상태가 나았다!",
                &pairs,
            ));
        }
        other => {
            let cure = match other {
                "cheri-berry" => Status::Paralysis,
                "chesto-berry" => Status::Sleep,
                "pecha-berry" => Status::Poison,
                "rawst-berry" => Status::Burn,
                "aspear-berry" => Status::Freeze,
                _ => return false,
            };
            if pet.status != Some(cure) {
                return false;
            }
            clear_status(pet, conditions);
            logs.push(cure_message(cx, cure, &pairs));
        }
    }
    consume(cx, pet, &item, conditions);
    true
}

fn consume(cx: &Cx, pet: &mut Fighter, item: &str, conditions: &mut Conds) {
    pet.held_item = None;
    conditions.put("recycle-item", cx.d.item(Some(item)).map(|i| i.id));
}

fn clear_status(pet: &mut Fighter, conditions: &mut Conds) {
    pet.status = None;
    conditions.remove("sleep");
    conditions.remove("toxic");
}

fn little_hp(cx: &Cx, pet: &Fighter, item: &str) -> String {
    cx.t(
        "{pokemon|은/는} {item|으로/로}\nHP를 조금 회복했다!",
        &[("pokemon", &cx.name(pet)), ("item", &name(cx, item))],
    )
}

fn cure_message(cx: &Cx, status: Status, pairs: &[(&str, &str)]) -> String {
    cx.t(
        match status {
            Status::Paralysis => "{pokemon|은/는} {item|으로/로}\n마비가 나았다!",
            Status::Sleep => "{pokemon|은/는} {item|으로/로}\n잠에서 깨어났다!",
            Status::Poison => "{pokemon|은/는} {item|으로/로}\n독이 나았다!",
            Status::Burn => "{pokemon|은/는} {item|으로/로}\n화상이 나았다!",
            Status::Freeze => "{pokemon|은/는} {item|으로/로}\n얼음 상태가 나았다!",
        },
        pairs,
    )
}
