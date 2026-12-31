//! macOS `LocalCombat`: turn order, `attack`, the end of turn and the wild opponent's move choice
//! (`planOpponent`, `chooseOpponentSlot`, `forecast`). Gym, link and trainer-switch paths are not ported.

use super::effects::{self as fx, Weather, rnd};
use super::fighter::{BMove, Fighter, Status};
use super::game::{BattleState, Strategy};
use super::held;
use super::support::{self, MultiHit, control, damage as adv};
use super::{Conds, ConfusionPhase, Cx, STATS, StatChange, Step};
use crate::pokemon::Random;
use std::collections::BTreeMap;

/// What one action recorded per log line, for `emitActionSteps`.
#[derive(Default)]
pub struct Rec {
    status: BTreeMap<usize, (bool, Status)>,
    hp: BTreeMap<usize, (bool, i64, i64)>,
    confusion: BTreeMap<usize, (bool, ConfusionPhase)>,
    stat: BTreeMap<usize, StatChange>,
    announce: BTreeMap<usize, (BMove, i64, bool)>,
    anim: BTreeMap<usize, bool>,
    hits: BTreeMap<usize, Vec<Step>>,
}

/// `LocalCombat.executable`.
pub fn executable(cx: &Cx, m: &BMove) -> bool {
    const SUPPORTED: &[&str] = &[
        "trick-room",
        "advanced-support",
        "advanced-control",
        "advanced-damage",
        "escape",
        "ohko",
        "damage",
        "multi",
        "double",
        "stage",
        "ailment",
        "heal",
        "rest",
        "splash",
        "struggle",
        "fixed-20",
        "fixed-40",
        "fixed-level",
        "half-hp",
        "reset-stages",
        "self-faint",
        "minimize",
        "swagger",
        "stockpile",
        "memento",
        "charge",
        "copy-stages",
        "swap-offense",
        "swap-defense",
        "leech-seed",
        "light-screen",
        "reflect",
        "focus-energy",
        "protect",
        "endure",
        "ingrain",
        "aqua-ring",
        "refresh",
        "false-swipe",
        "dream-eater",
        "brine",
        "endeavor",
        "tri-attack",
        "recharge",
        "trap",
        "spit-up",
        "swallow",
        "rain",
        "sun",
        "sandstorm",
        "hail",
        "two-turn",
        "flail",
        "payback",
        "revenge",
        "wake-up-slap",
        "wring-out",
        "punishment",
        "trump-card",
    ];
    cx.d.rule(m.id)
        .is_some_and(|r| SUPPORTED.contains(&r.handler.as_str()))
}

fn stage(value: i64) -> f64 {
    let v = value.clamp(-6, 6);
    if v >= 0 {
        (2 + v) as f64 / 2.0
    } else {
        2.0 / (2 - v) as f64
    }
}

/// Turn-order speed.
fn speed(cx: &Cx, pet: &Fighter, stages: &Conds, conditions: &Conds, weather: Option<&str>) -> f64 {
    let base = pet.stats.as_ref().map_or(pet.level, |s| s.values[5]) as f64;
    base * stage(stages.d("speed"))
        * fx::status_speed_multiplier(pet)
        * fx::speed_multiplier(pet, weather)
        * if conditions.has("tailwind") { 2.0 } else { 1.0 }
        * held::speed_multiplier(cx, pet, conditions)
}

fn enters_first(cx: &Cx, player: &Fighter, opponent: &Fighter, ps: &Conds, os: &Conds) -> bool {
    let empty = Conds::default();
    speed(cx, player, ps, &empty, None) >= speed(cx, opponent, os, &empty, None)
}

fn priority(cx: &Cx, pet: &Fighter, slot: Option<usize>) -> i64 {
    slot.and_then(|i| pet.moves.get(i))
        .and_then(|m| cx.d.rule(m.id))
        .map_or(0, |r| r.priority)
}

fn left_field(c: &Conds) -> bool {
    ["escaped", "baton-pass", "forced-out"]
        .iter()
        .any(|k| c.has(k))
}

/// `pausesTurn`: the rest of the turn waits for a replacement. A U-turn user stays in view until it goes back on the switch.
fn ended(pc: &Conds, oc: &Conds) -> bool {
    left_field(pc) || left_field(oc) || pc.has("u-turn") || oc.has("u-turn")
}

/// Marks a roaming legend's first turn (spec 2026-12-17-johto-generation section 8).
pub const ROAMING_FLEE_KEY: &str = "roaming-flee";

/// `heldInBattle`: the escape check of Teleport (and of a roamer's run): binding, Ingrain, Mean Look or a trapping
/// Ability, unless Run Away.
fn held_in_battle(cx: &Cx, user: &Fighter, target: &Fighter, conditions: &Conds) -> bool {
    let trapped = conditions.has("ingrain")
        || conditions.has("trap")
        || conditions.has("mean-look")
        || fx::trapped(cx, user, target);
    trapped && user.ability_id() != Some("run-away")
}

/// `roamerFlees`: a roamer runs instead of its first action. Held in, it fights, and never tries again.
fn roamer_flees(
    cx: &Cx,
    roamer: &Fighter,
    player: &Fighter,
    conditions: &mut Conds,
    logs: &mut Vec<String>,
) -> bool {
    if conditions.remove(ROAMING_FLEE_KEY).is_none()
        || held_in_battle(cx, roamer, player, conditions)
    {
        return false;
    }
    conditions.set("escaped", 1);
    logs.push(cx.t(
        "{name|은/는} 배틀에서 도망쳤다!",
        &[("name", &fx::side_name(cx, roamer, false, true))],
    ));
    true
}

/// `LocalCombat.enter`: entry abilities without moves, PP or random draws.
pub fn enter(
    cx: &Cx,
    player: &Fighter,
    battle: &mut BattleState,
    starts_battle: bool,
    on_step: &mut dyn FnMut(Step),
) {
    if player.hp <= 0 || battle.wild.hp <= 0 {
        return;
    }
    let mut logs = Vec::new();
    let mut changes = BTreeMap::new();
    let first = enters_first(cx, player, &battle.wild, &battle.ps, &battle.os);
    fx::entries(
        cx,
        player,
        &battle.wild,
        first,
        &mut battle.pc,
        &mut battle.oc,
        &mut battle.ps,
        &mut battle.os,
        &mut battle.weather,
        &mut logs,
        &mut changes,
    );
    for (i, line) in logs.into_iter().enumerate() {
        let mut s = Step::new(player, &battle.wild, line);
        s.stat_change = changes.remove(&i);
        s.starts_battle = starts_battle && i == 0;
        on_step(s);
    }
}

fn copy_abilities(
    cx: &Cx,
    player: &mut Fighter,
    opponent: &mut Fighter,
    pc: &Conds,
    oc: &Conds,
) -> (
    Option<super::fighter::BAbility>,
    Option<super::fighter::BAbility>,
) {
    let originals = (player.ability.clone(), opponent.ability.clone());
    player.ability = fx::copied_ability(cx, player, pc);
    opponent.ability = fx::copied_ability(cx, opponent, oc);
    originals
}

fn restore_abilities(
    player: &mut Fighter,
    opponent: &mut Fighter,
    originals: (
        Option<super::fighter::BAbility>,
        Option<super::fighter::BAbility>,
    ),
) {
    if let Some(f) = player.temporary_form.as_mut() {
        f.ability = originals.0.clone();
    }
    if let Some(f) = opponent.temporary_form.as_mut() {
        f.ability = originals.1.clone();
    }
    player.ability = originals.0;
    opponent.ability = originals.1;
}

fn opponent_slots(
    cx: &Cx,
    opponent: &Fighter,
    player: &Fighter,
    oc: &Conds,
    pc: &Conds,
) -> Vec<usize> {
    (0..opponent.moves.len())
        .filter(|&i| {
            opponent.moves[i].pp > 0
                && executable(cx, &opponent.moves[i])
                && !control::blocked(&opponent.moves[i], oc, pc, player)
        })
        .collect()
}

/// `LocalCombat.turn`: both sides act.
pub fn turn(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    slot: Option<usize>,
    on_step: &mut dyn FnMut(Step),
) {
    let mut random = Random(battle.random);
    let mut opponent = battle.wild.clone();
    let mut weather = battle.weather.clone();
    let (mut pc, mut oc) = (battle.pc.clone(), battle.oc.clone());
    let (mut ps, mut os) = (battle.ps.clone(), battle.os.clone());
    let mut entry_logs = Vec::new();
    let mut entry_changes = BTreeMap::new();
    let first = enters_first(cx, player, &opponent, &ps, &os);
    fx::entries(
        cx,
        player,
        &opponent,
        first,
        &mut pc,
        &mut oc,
        &mut ps,
        &mut os,
        &mut weather,
        &mut entry_logs,
        &mut entry_changes,
    );
    let originals = copy_abilities(cx, player, &mut opponent, &pc, &oc);
    let available = opponent_slots(cx, &opponent, player, &oc, &pc);
    let opponent_slot = choose_opponent_slot(
        cx,
        battle,
        &opponent,
        player,
        &available,
        &oc,
        &pc,
        &os,
        &ps,
        &mut random,
    );
    let player_slot = pc.get("locked-slot").map(|s| s as usize).or(slot);
    let speed_weather = fx::weather_kind(&weather, player, &opponent);
    let (p, o) = (
        priority(cx, player, player_slot),
        priority(cx, &opponent, opponent_slot),
    );
    let pspeed = speed(cx, player, &ps, &pc, speed_weather.as_deref());
    let ospeed = speed(cx, &opponent, &os, &oc, speed_weather.as_deref());
    let reversed = pc.has("trick-room");
    let player_claw = held::quick_claw(cx, player, &pc, &mut random);
    let opponent_claw = held::quick_claw(cx, &opponent, &oc, &mut random);
    // BattleControllerPlayer_CalcExecutionOrder: a chosen move goes before the wild side's run.
    let roamer_runs = oc.has(ROAMING_FLEE_KEY) && !held_in_battle(cx, &opponent, player, &oc);
    let player_first = if roamer_runs {
        true
    } else if p != o {
        p > o
    } else if player_claw != opponent_claw {
        player_claw
    } else if pspeed != ospeed {
        if reversed {
            pspeed < ospeed
        } else {
            pspeed > ospeed
        }
    } else {
        random.next(2) == 0
    };
    fx::prepare(&mut pc);
    fx::prepare(&mut oc);
    support::prepare_round(&mut pc);
    support::prepare_round(&mut oc);
    adv::prepare_round(&mut pc, player_slot.and_then(|i| player.moves.get(i)));
    adv::prepare_round(&mut oc, opponent_slot.and_then(|i| opponent.moves.get(i)));
    pc.put("planned-slot", player_slot.map(|s| s as i64));
    oc.put("planned-slot", opponent_slot.map(|s| s as i64));
    let mut logs = entry_logs.clone();
    for (i, m) in entry_logs.into_iter().enumerate() {
        let mut s = Step::new(player, &opponent, m);
        s.stat_change = entry_changes.remove(&i);
        on_step(s);
    }
    for player_acts in if player_first {
        [true, false]
    } else {
        [false, true]
    } {
        // A roamer still runs after the player's Pokémon fainted from its own move.
        if opponent.hp <= 0 || (player.hp <= 0 && (player_acts || !roamer_runs)) {
            break;
        }
        let start = logs.len();
        let before = Before::of(player, &opponent);
        let mut rec = Rec::default();
        if player_acts {
            attack(
                cx,
                player,
                &mut opponent,
                player_slot,
                &mut ps,
                &mut os,
                &mut pc,
                &mut oc,
                &mut weather,
                &mut random,
                &mut logs,
                &mut rec,
                true,
                battle.gym.is_none(),
                None,
                0,
            );
        } else if !roamer_flees(cx, &opponent, player, &mut oc, &mut logs) {
            if player.hp <= 0 {
                break;
            }
            attack(
                cx,
                &mut opponent,
                player,
                opponent_slot,
                &mut os,
                &mut ps,
                &mut oc,
                &mut pc,
                &mut weather,
                &mut random,
                &mut logs,
                &mut rec,
                false,
                battle.gym.is_none(),
                None,
                0,
            );
        }
        let last = if player_acts {
            pc.get("last-used-move")
        } else {
            oc.get("last-used-move")
        };
        pc.put("last-global-move", last);
        oc.put("last-global-move", last);
        emit_action_steps(
            player,
            &opponent,
            &logs,
            start,
            start,
            &rec,
            &before,
            (left_field(&pc), left_field(&oc)),
            player_acts,
            on_step,
        );
        if ended(&pc, &oc) {
            break;
        }
    }
    if !ended(&pc, &oc) && !defer_end_of_turn(player, &opponent, battle, pspeed >= ospeed, &mut pc)
    {
        end_of_turn(
            cx,
            player,
            &mut opponent,
            &mut pc,
            &mut oc,
            &mut ps,
            &mut os,
            &mut weather,
            &mut random,
            pspeed >= ospeed,
            &mut logs,
            on_step,
        );
    }
    restore_abilities(player, &mut opponent, originals);
    battle.weather = weather;
    battle.pc = pc;
    battle.oc = oc;
    battle.wild = opponent;
    battle.ps = ps;
    battle.os = os;
    battle.random = random.0;
    battle.log = logs.join("\n");
}

/// `LocalCombat.opponentTurn` / `singleActionTurn` with the opponent acting (wild battles only).
pub fn opponent_turn(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    performs_action: bool,
    continuing_turn: bool,
    player_just_switched: bool,
    on_step: &mut dyn FnMut(Step),
) {
    opponent_turn_inner(
        cx,
        player,
        battle,
        performs_action,
        true,
        continuing_turn,
        player_just_switched,
        on_step,
    );
}

#[allow(clippy::too_many_arguments)]
fn opponent_turn_inner(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    performs_action: bool,
    finishes_turn: bool,
    continuing_turn: bool,
    player_just_switched: bool,
    on_step: &mut dyn FnMut(Step),
) {
    single_action(
        cx,
        player,
        battle,
        None,
        (performs_action, finishes_turn, continuing_turn),
        player_just_switched,
        false,
        on_step,
    );
}

/// `LocalCombat.playerTurnWhileOpponentSwitches`: the player's move against the trainer's incoming Pokémon.
pub fn player_turn_while_opponent_switches(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    slot: Option<usize>,
    intercepts: bool,
    on_step: &mut dyn FnMut(Step),
) {
    if intercepts {
        battle.oc.set("switching-out", 1);
    }
    let performs = battle.wild.hp > 0;
    single_action(
        cx,
        player,
        battle,
        slot,
        (performs, !intercepts, false),
        false,
        true,
        on_step,
    );
    battle.oc.remove("switching-out");
}

/// `LocalCombat.singleActionTurn`: one side acts (`actingPlayer`), then the end of the turn.
#[allow(clippy::too_many_arguments)]
fn single_action(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    selected_override: Option<usize>,
    (performs_action, finishes_turn, continuing_turn): (bool, bool, bool),
    player_just_switched: bool,
    acting_player: bool,
    on_step: &mut dyn FnMut(Step),
) {
    let mut random = Random(battle.random);
    let mut opponent = battle.wild.clone();
    let mut weather = battle.weather.clone();
    let (mut pc, mut oc) = (battle.pc.clone(), battle.oc.clone());
    let acted = if acting_player { &pc } else { &oc }.get("acted") == Some(1);
    let alive = if acting_player {
        player.hp
    } else {
        battle.wild.hp
    } > 0;
    let performs = performs_action && alive && (!continuing_turn || !acted);
    let (mut eps, mut eos) = (battle.ps.clone(), battle.os.clone());
    let mut entry_logs = Vec::new();
    let mut entry_changes = BTreeMap::new();
    let first = enters_first(cx, player, &opponent, &eps, &eos);
    fx::entries(
        cx,
        player,
        &opponent,
        first,
        &mut pc,
        &mut oc,
        &mut eps,
        &mut eos,
        &mut weather,
        &mut entry_logs,
        &mut entry_changes,
    );
    let originals = copy_abilities(cx, player, &mut opponent, &pc, &oc);
    let slots = opponent_slots(cx, &opponent, player, &oc, &pc);
    let (mut own_stages, mut target_stages) = (eos, eps);
    let selected = if !performs {
        None
    } else if acting_player {
        selected_override
    } else if let Some(slot) = selected_override {
        Some(slot)
    } else if continuing_turn {
        oc.remove("preselected-slot")
            .or_else(|| oc.get("planned-slot"))
            .map(|s| s as usize)
            .or_else(|| {
                opponent
                    .moves
                    .iter()
                    .position(|m| m.id == oc.get("planned-move"))
            })
    } else {
        match oc.remove("preselected-slot") {
            Some(s) => Some(s as usize),
            None => choose_opponent_slot(
                cx,
                battle,
                &opponent,
                player,
                &slots,
                &oc,
                &pc,
                &own_stages,
                &target_stages,
                &mut random,
            ),
        }
    };
    if !continuing_turn && (performs || acting_player) {
        fx::prepare(&mut pc);
        fx::prepare(&mut oc);
        support::prepare_round(&mut pc);
        support::prepare_round(&mut oc);
        let acting = if acting_player { &*player } else { &opponent };
        let planned = selected.and_then(|i| acting.moves.get(i)).cloned();
        if !player_just_switched {
            adv::prepare_round(
                &mut pc,
                if acting_player {
                    planned.as_ref()
                } else {
                    None
                },
            );
        }
        let slot = selected.map(|s| s as i64);
        pc.put("planned-slot", if acting_player { slot } else { None });
        oc.put("planned-slot", if acting_player { None } else { slot });
        if acting_player {
            oc.set("planned-move", 0);
            oc.set("planned-damaging", 0);
        } else {
            adv::prepare_round(&mut oc, planned.as_ref());
            pc.set("planned-move", 0);
            pc.set("planned-damaging", 0);
        }
    }
    let mut logs = entry_logs.clone();
    if !performs {
        for (i, m) in entry_logs.into_iter().enumerate() {
            let mut s = Step::new(player, &opponent, m);
            s.stat_change = entry_changes.remove(&i);
            on_step(s);
        }
    }
    let before = Before::of(player, &opponent);
    let attack_start = logs.len();
    if performs {
        let mut rec = Rec::default();
        if acting_player {
            attack(
                cx,
                player,
                &mut opponent,
                selected,
                &mut target_stages,
                &mut own_stages,
                &mut pc,
                &mut oc,
                &mut weather,
                &mut random,
                &mut logs,
                &mut rec,
                true,
                battle.gym.is_none(),
                None,
                0,
            );
        } else if !roamer_flees(cx, &opponent, player, &mut oc, &mut logs) {
            attack(
                cx,
                &mut opponent,
                player,
                selected,
                &mut own_stages,
                &mut target_stages,
                &mut oc,
                &mut pc,
                &mut weather,
                &mut random,
                &mut logs,
                &mut rec,
                false,
                battle.gym.is_none(),
                None,
                0,
            );
        }
        let last = if acting_player { &pc } else { &oc }.get("last-used-move");
        pc.put("last-global-move", last);
        oc.put("last-global-move", last);
        emit_action_steps(
            player,
            &opponent,
            &logs,
            0,
            attack_start,
            &rec,
            &before,
            (left_field(&pc), left_field(&oc)),
            acting_player,
            on_step,
        );
    }
    let sw = fx::weather_kind(&weather, player, &opponent);
    let player_first = speed(cx, player, &target_stages, &pc, sw.as_deref())
        >= speed(cx, &opponent, &own_stages, &oc, sw.as_deref());
    if finishes_turn
        && !ended(&pc, &oc)
        && !defer_end_of_turn(player, &opponent, battle, player_first, &mut pc)
    {
        end_of_turn(
            cx,
            player,
            &mut opponent,
            &mut pc,
            &mut oc,
            &mut target_stages,
            &mut own_stages,
            &mut weather,
            &mut random,
            player_first,
            &mut logs,
            on_step,
        );
    }
    restore_abilities(player, &mut opponent, originals);
    battle.weather = weather;
    battle.pc = pc;
    battle.oc = oc;
    battle.wild = opponent;
    battle.random = random.0;
    battle.os = own_stages;
    battle.ps = target_stages;
    battle.log = logs.join("\n");
}

struct Before {
    player_hp: i64,
    opponent_hp: i64,
    player_status: Option<Status>,
    opponent_status: Option<Status>,
    player_sub: Option<bool>,
    opponent_sub: Option<bool>,
    player_vanished: Option<bool>,
    opponent_vanished: Option<bool>,
}

impl Before {
    fn of(player: &Fighter, opponent: &Fighter) -> Before {
        Before {
            player_hp: player.hp,
            opponent_hp: opponent.hp,
            player_status: player.status,
            opponent_status: opponent.status,
            player_sub: player.battle_substitute,
            opponent_sub: opponent.battle_substitute,
            player_vanished: player.battle_vanished,
            opponent_vanished: opponent.battle_vanished,
        }
    }
}

/// `emitActionSteps`.
#[allow(clippy::too_many_arguments)]
fn emit_action_steps(
    player: &Fighter,
    opponent: &Fighter,
    logs: &[String],
    first_index: usize,
    action_start: usize,
    rec: &Rec,
    b: &Before,
    left: (bool, bool),
    player_acts: bool,
    on_step: &mut dyn FnMut(Step),
) {
    let status_page = |side: bool| {
        rec.status
            .iter()
            .filter(|(_, v)| v.0 == side)
            .map(|(k, _)| *k)
            .min()
    };
    let (player_status_page, opponent_status_page) = (status_page(true), status_page(false));
    let last_announce = rec.announce.keys().max().copied();
    let strike_animated = last_announce.is_some_and(|k| rec.anim.get(&k).copied().unwrap_or(false));
    let stays_hidden = !strike_animated
        && (if player_acts {
            b.player_vanished
        } else {
            b.opponent_vanished
        }) == Some(true);
    let pivot = last_announce.unwrap_or(action_start);
    for (index, log) in logs.iter().enumerate().skip(first_index) {
        let (mut dp, mut dop) = (player.clone(), opponent.clone());
        if stays_hidden && index >= action_start {
            if player_acts {
                dp.battle_vanished = Some(true)
            } else {
                dop.battle_vanished = Some(true)
            }
        }
        if index >= pivot {
            if left.0 {
                dp.battle_vanished = Some(true);
            }
            if left.1 {
                dop.battle_vanished = Some(true);
            }
        }
        if index < pivot {
            dp.hp = b.player_hp;
            dop.hp = b.opponent_hp;
            dp.battle_vanished = b.player_vanished;
            dop.battle_vanished = b.opponent_vanished;
        }
        if player_status_page.is_some_and(|p| index < p) {
            dp.status = b.player_status;
        }
        if opponent_status_page.is_some_and(|p| index < p) {
            dop.status = b.opponent_status;
        }
        let scroll_starts = index == pivot;
        if index >= pivot {
            for side in [true, false] {
                let changes: Vec<(&usize, &(bool, i64, i64))> =
                    rec.hp.iter().filter(|(_, v)| v.0 == side).collect();
                let hp = changes
                    .iter()
                    .filter(|(k, _)| **k > index)
                    .min_by_key(|(k, _)| **k)
                    .map(|(_, v)| v.1)
                    .or_else(|| {
                        changes
                            .iter()
                            .filter(|(k, _)| **k <= index)
                            .max_by_key(|(k, _)| **k)
                            .map(|(_, v)| v.2)
                    });
                if let Some(hp) = hp {
                    if side { dp.hp = hp } else { dop.hp = hp }
                }
            }
        }
        let change = rec.hp.get(&index);
        let player_start = change
            .map(|c| if c.0 { c.1 } else { dp.hp })
            .or(scroll_starts.then_some(b.player_hp));
        let opponent_start = change
            .map(|c| if c.0 { dop.hp } else { c.1 })
            .or(scroll_starts.then_some(b.opponent_hp));
        let announced = rec.announce.get(&index);
        let mut s = Step::new(&dp, &dop, log.clone()).hp(player_start, opponent_start);
        s.mv = announced.map(|a| a.0.clone());
        s.player_acts = announced.map_or(player_acts, |a| a.2);
        s.animation_variant = announced.map_or(0, |a| a.1);
        s.stat_change = rec.stat.get(&index).cloned();
        s.initial_player_substitute = announced.and(b.player_sub);
        s.initial_opponent_substitute = announced.and(b.opponent_sub);
        s.plays_move_animation =
            announced.is_none() || rec.anim.get(&index).copied().unwrap_or(false);
        s.hit_steps = rec.hits.get(&index).cloned().unwrap_or_default();
        s.confusion = rec.confusion.get(&index).copied();
        on_step(s);
    }
}

#[allow(clippy::too_many_arguments)]
/// Marks a deferred end of turn: the value is 1 when the player resolves field effects first.
pub const DEFERRED_END_OF_TURN: &str = "deferred-end-turn";

/// `deferEndOfTurn`: HGSS handles a faint, its EXP and the battle-over check before any end-of-turn effect. A
/// knocked-out last opponent skips them; with more trainer Pokémon left they wait for `finish_deferred_end_of_turn`.
/// A knocked-out last player Pokémon ends the battle the same way (`TryFaintMon` runs before weather).
fn defer_end_of_turn(
    player: &Fighter,
    opponent: &Fighter,
    battle: &BattleState,
    player_first: bool,
    pc: &mut Conds,
) -> bool {
    if player.hp == 0 && pc.get("replacement-count") == Some(0) {
        return true;
    }
    if opponent.hp != 0 {
        return false;
    }
    if battle.gym.as_ref().is_some_and(|g| !g.remaining.is_empty()) {
        pc.set(DEFERRED_END_OF_TURN, i64::from(player_first));
    }
    true
}

/// `finishDeferredEndOfTurn`: the end of turn a knockout put off, after the EXP receipt.
pub fn finish_deferred_end_of_turn(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    on_step: &mut dyn FnMut(Step),
) {
    let Some(order) = battle.pc.remove(DEFERRED_END_OF_TURN) else {
        return;
    };
    let mut random = Random(battle.random);
    let mut opponent = battle.wild.clone();
    let mut weather = battle.weather.clone();
    let (mut pc, mut oc) = (battle.pc.clone(), battle.oc.clone());
    let originals = copy_abilities(cx, player, &mut opponent, &pc, &oc);
    let mut logs = Vec::new();
    let (mut ps, mut os) = (battle.ps.clone(), battle.os.clone());
    end_of_turn(
        cx,
        player,
        &mut opponent,
        &mut pc,
        &mut oc,
        &mut ps,
        &mut os,
        &mut weather,
        &mut random,
        order == 1,
        &mut logs,
        on_step,
    );
    restore_abilities(player, &mut opponent, originals);
    battle.weather = weather;
    battle.wild = opponent;
    battle.random = random.0;
    battle.pc = pc;
    battle.oc = oc;
    battle.ps = ps;
    battle.os = os;
}

#[allow(clippy::too_many_arguments)]
fn end_of_turn(
    cx: &Cx,
    player: &mut Fighter,
    opponent: &mut Fighter,
    pc: &mut Conds,
    oc: &mut Conds,
    ps: &mut Conds,
    os: &mut Conds,
    weather: &mut Option<Weather>,
    random: &mut Random,
    player_first: bool,
    logs: &mut Vec<String>,
    on_step: &mut dyn FnMut(Step),
) {
    // UFC_STATE_WISH comes before the weather.
    for side in if player_first {
        [true, false]
    } else {
        [false, true]
    } {
        let start = logs.len();
        let (shown_player, shown_opponent) = (player.clone(), opponent.clone());
        let before = if side {
            support::wish(cx, player, pc, logs)
        } else {
            support::wish(cx, opponent, oc, logs)
        };
        let Some(before) = before else { continue };
        on_step(Step::new(
            &shown_player,
            &shown_opponent,
            logs[start].clone(),
        ));
        for m in &logs[start + 1..] {
            on_step(
                Step::new(player, opponent, m.clone())
                    .hp(side.then_some(before), (!side).then_some(before)),
            );
        }
    }
    fx::weather_residual(cx, player, opponent, weather, player_first, logs, on_step);
    let end_start = logs.len();
    let mut end_changes = BTreeMap::new();
    let w = fx::weather_kind(weather, player, opponent);
    if let Some(i) = fx::ability_end_turn(cx, player, pc, ps, w.as_deref(), random, logs) {
        end_changes.insert(i, (true, "speed"));
    }
    let w = fx::weather_kind(weather, player, opponent);
    if let Some(i) = fx::ability_end_turn(cx, opponent, oc, os, w.as_deref(), random, logs) {
        end_changes.insert(i, (false, "speed"));
    }
    for (i, m) in logs.iter().enumerate().skip(end_start) {
        let mut s = Step::new(player, opponent, m.clone());
        s.stat_change = end_changes.get(&i).map(|&(is_player, stat)| StatChange {
            is_player,
            stat: stat.into(),
            amount: 1,
        });
        on_step(s);
    }
    let order = if player_first {
        [true, false]
    } else {
        [false, true]
    };
    for side in order {
        let before = if side { player.hp } else { opponent.hp };
        let healed = if side {
            held::leftovers(cx, player, pc, logs)
        } else {
            held::leftovers(cx, opponent, oc, logs)
        };
        if healed {
            on_step(
                Step::new(player, opponent, logs.last().cloned().unwrap_or_default())
                    .hp(side.then_some(before), (!side).then_some(before)),
            );
        }
    }
    residual_steps(cx, player, opponent, pc, oc, weather, random, logs, on_step);
    let orb_weather = fx::weather_kind(weather, player, opponent);
    for side in order {
        let status = if side {
            held::orb(cx, player, pc, orb_weather.as_deref(), logs)
        } else {
            held::orb(cx, opponent, oc, orb_weather.as_deref(), logs)
        };
        if status.is_some() {
            on_step(Step::new(
                player,
                opponent,
                logs.last().cloned().unwrap_or_default(),
            ));
        }
    }
    let (php, ohp) = (player.hp, opponent.hp);
    if held::use_item(cx, player, pc, None, logs) {
        on_step(
            Step::new(player, opponent, logs.last().cloned().unwrap_or_default())
                .hp(Some(php), None),
        );
    }
    if held::use_item(cx, opponent, oc, None, logs) {
        on_step(
            Step::new(player, opponent, logs.last().cloned().unwrap_or_default())
                .hp(None, Some(ohp)),
        );
    }
    if let Some(turns) = pc.get("trick-room") {
        pc.put("trick-room", (turns > 1).then_some(turns - 1));
        oc.put("trick-room", pc.get("trick-room"));
        if turns == 1 {
            let line = cx.s("뒤틀린 공간이 원래대로 돌아왔다!");
            logs.push(line.clone());
            on_step(Step::new(player, opponent, line));
        }
    }
    adv::delayed_damage(
        cx,
        player,
        opponent,
        pc,
        oc,
        ps,
        os,
        fx::weather_kind(weather, player, opponent),
        random,
        logs,
        on_step,
    );
}

#[allow(clippy::too_many_arguments)]
fn residual_steps(
    cx: &Cx,
    player: &mut Fighter,
    opponent: &mut Fighter,
    pc: &mut Conds,
    oc: &mut Conds,
    weather: &Option<Weather>,
    random: &mut Random,
    logs: &mut Vec<String>,
    on_step: &mut dyn FnMut(Step),
) {
    let active_weather = fx::weather_kind(weather, player, opponent);
    let uproar = pc.has("uproar-turns") || oc.has("uproar-turns");
    for side in [true, false] {
        let mut pages: Vec<fx::ResidualPage> = Vec::new();
        let start = logs.len();
        let before = (player.hp, opponent.hp);
        let fatigue_line = if side {
            fx::residual(cx, player, opponent, pc, logs, &mut pages);
            let line = adv::end_rampage(cx, player, pc, random, logs).then(|| logs.len() - 1);
            control::end_turn(
                cx,
                player,
                pc,
                random,
                logs,
                active_weather.as_deref(),
                uproar,
                &mut pages,
            );
            support::end_turn(pc);
            line
        } else {
            fx::residual(cx, opponent, player, oc, logs, &mut pages);
            let line = adv::end_rampage(cx, opponent, oc, random, logs).then(|| logs.len() - 1);
            control::end_turn(
                cx,
                opponent,
                oc,
                random,
                logs,
                active_weather.as_deref(),
                uproar,
                &mut pages,
            );
            support::end_turn(oc);
            line
        };
        let mut shown = if side { before } else { (before.1, before.0) };
        let count = logs.len() - start;
        for offset in 0..count {
            let index = start + offset;
            let (mut sp, mut so) = (player.clone(), opponent.clone());
            let mut residual = None;
            let (mut iph, mut ioh) = (None, None);
            if let Some(page) = pages.iter().find(|p| p.log == index) {
                residual = Some((page.animation, side, page.order));
                let drain = page.order == super::ResidualOrder::DrainBeforeMessage;
                let rb = if drain { page.before.1 } else { shown.1 };
                let ra = if drain { page.after.1 } else { shown.1 };
                iph = Some(if side { page.before.0 } else { rb });
                ioh = Some(if side { rb } else { page.before.0 });
                shown = (page.after.0, ra);
            }
            if offset < count - 1 || residual.is_some() {
                sp.hp = if side { shown.0 } else { shown.1 };
                so.hp = if side { shown.1 } else { shown.0 };
            }
            let mut s = Step::new(&sp, &so, logs[index].clone()).hp(iph, ioh);
            s.residual = residual;
            if Some(index) == fatigue_line {
                s.confusion = Some((side, ConfusionPhase::Inflicted));
            }
            on_step(s);
        }
    }
}

fn charge_hits(charging: i64, id: i64) -> bool {
    match charging {
        91 => [89, 222].contains(&id),
        291 => [57, 250].contains(&id),
        19 | 340 => [16, 87, 239, 327].contains(&id),
        _ => true,
    }
}

/// `LocalCombat.attack`. Swift's `defer` blocks run at the end in reverse order: synchronize, stat pages and
/// the move-effect bookkeeping, then the held items.
#[allow(clippy::too_many_arguments)]
pub fn attack(
    cx: &Cx,
    user: &mut Fighter,
    target: &mut Fighter,
    slot: Option<usize>,
    own_stages: &mut Conds,
    target_stages: &mut Conds,
    own: &mut Conds,
    other: &mut Conds,
    weather: &mut Option<Weather>,
    random: &mut Random,
    logs: &mut Vec<String>,
    rec: &mut Rec,
    player_acts: bool,
    can_escape: bool,
    called_move: Option<BMove>,
    called_depth: i64,
) {
    user.ability = fx::copied_ability(cx, user, own);
    let name = fx::side_name(cx, user, player_acts, can_escape);
    let target_name = fx::side_name(cx, target, !player_acts, can_escape);
    let initial_own_stages = own_stages.clone();
    let initial_target_stages = target_stages.clone();
    let mut announced_target: BTreeMap<String, i64> = BTreeMap::new();
    let mut executed: Option<BMove> = None;
    let mut successful_hit = false;
    let mut no_effect = false;
    let mut forwarded = false;
    let mut attempted: Option<usize> = None;
    let mut anim = false;
    let mut hit_steps: Vec<Step> = Vec::new();
    let mut dealt = 0;
    let active_weather = fx::weather_kind(weather, user, target);
    let aw = active_weather.as_deref();
    let initial_user_status = user.status;
    let initial_target_status = target.status;

    'body: {
        if (own.has("uproar-turns") || other.has("uproar-turns"))
            && user.ability_id() != Some("soundproof")
            && user.status == Some(Status::Sleep)
        {
            user.status = None;
            own.remove("sleep");
        }
        let planned = own
            .get("locked-slot")
            .or_else(|| own.get("charging-slot").map(|s| s - 1))
            .or(slot.map(|s| s as i64));
        let sleeping_move = planned.is_some_and(|p| {
            p >= 0
                && user
                    .moves
                    .get(p as usize)
                    .is_some_and(|m| [173, 214].contains(&m.id.unwrap_or(0)))
        });
        // Flame Wheel, Sacred Fire (THAW_AND_BURN_HIT) and Flare Blitz (RECOIL_BURN_HIT) thaw their frozen user.
        let thawing_move = planned
            .filter(|&p| p >= 0)
            .and_then(|p| user.moves.get(p as usize))
            .filter(|m| [172, 221, 394].contains(&m.id.unwrap_or(0)))
            .cloned();
        let before_hp = user.hp;
        let flinching = own.has("flinch") && !own.has("recharge");
        let can_act = called_move.is_some() || {
            let conf = &mut rec.confusion;
            fx::can_act(
                cx,
                user,
                own,
                random,
                logs,
                sleeping_move,
                thawing_move.as_ref(),
                &mut |i| {
                    conf.insert(i, (player_acts, ConfusionPhase::Active));
                },
            )
        };
        if user.hp != before_hp {
            let i = logs.len() - 1;
            rec.hp.insert(i, (player_acts, before_hp, user.hp));
            rec.confusion
                .insert(i, (player_acts, ConfusionPhase::SelfHit));
        }
        if !can_act {
            // subscript_0015_Flinched: Steadfast raises Speed after the flinch message.
            if flinching && user.ability_id() == Some("steadfast") && own_stages.d("speed") < 6 {
                own_stages.set("speed", own_stages.d("speed") + 1);
                rec.stat.insert(
                    logs.len(),
                    StatChange {
                        is_player: player_acts,
                        stat: "speed".into(),
                        amount: 1,
                    },
                );
                logs.push(fx::ability_raised(cx, user, "steadfast", "speed"));
            }
            adv::interrupt(own, user.status == Some(Status::Freeze));
            own.remove("charging-slot");
            own.remove("charging-move");
            user.battle_vanished = None;
            own.set("protection-streak", 0);
            break 'body;
        }
        if initial_user_status == Some(Status::Sleep) && user.status.is_none() {
            logs.push(cx.t("{name|은/는} 잠에서 깨어났다!", &[("name", &name)]));
        }
        let charging_slot = own.get("charging-slot").map(|s| s - 1);
        let locked_slot = own.get("locked-slot");
        let selected: Option<usize> = if called_move.is_none() {
            locked_slot.or(charging_slot).map(|s| s as usize).or(slot)
        } else {
            None
        };
        let is_struggle = selected.is_none() && called_move.is_none();
        let mv: BMove = if let Some(c) = called_move.clone() {
            c
        } else if let Some(sel) = selected.filter(|&s| s < user.moves.len()) {
            if control::blocked(&user.moves[sel], own, other, target) {
                adv::interrupt(own, false);
                logs.push(cx.s("이 기술은 지금 사용할 수 없다!"));
                break 'body;
            }
            let m = user.moves[sel].clone();
            if charging_slot.is_none() && locked_slot.is_none() {
                user.moves[sel].pp = 0.max(user.moves[sel].pp - fx::pp_cost(cx, &m, target));
            }
            m
        } else {
            BMove::struggle()
        };
        if called_move.is_none()
            && !is_struggle
            && !own.has("choice-move")
            && is_choice(held::active(cx, user, own).as_deref())
        {
            own.put("choice-move", mv.id);
        }
        own.remove("destiny-bond");
        own.remove("grudge");
        let locked_on = own.remove("lock-on").is_some();
        let rule = cx.d.rule(mv.id);
        logs.push(cx.t(
            "{name}의 {move}!",
            &[("name", &name), ("move", &cx.move_name(&mv))],
        ));
        let presented = if is_struggle {
            BMove {
                id: Some(165),
                kind: "normal".into(),
                damage_class: "physical".into(),
                ..BMove::struggle()
            }
        } else {
            mv.clone()
        };
        let announce_index = logs.len() - 1;
        attempted = Some(announce_index);
        rec.announce.insert(
            announce_index,
            (
                presented.clone(),
                if charging_slot.is_none() { 0 } else { 1 },
                player_acts,
            ),
        );
        let handler = rule.map_or("struggle", |r| r.handler.as_str());
        let advanced_failure = adv::failure(cx, &mv, user, own, other);
        adv::begin(&mv, selected, own, random);
        executed = Some(mv.clone());
        if advanced_failure {
            logs.push(cx.s("그러나 실패했다!"));
            break 'body;
        }
        // Bide (effect_script_0026, subscript_0035_BideStart/0036_BideEnd): the first turn locks the move and empties
        // the store; the next turn stores (no move line); the third releases twice the damage taken, or fails.
        let mut bide_damage: Option<i64> = None;
        // App choice: a Bide called by another move has no move slot to lock, so it fails.
        if mv.id == Some(117) && called_move.is_some() {
            logs.push(cx.s("그러나 실패했다!"));
            break 'body;
        }
        if mv.id == Some(117) {
            let Some(turns) = own.get("bide-turns") else {
                anim = true;
                own.set("bide-turns", 2);
                own.set("bide-damage", 0);
                own.put("locked-slot", selected.map(|s| s as i64));
                own.set("locked-move", 117);
                break 'body;
            };
            if turns > 1 {
                own.set("bide-turns", turns - 1);
                logs[announce_index] = cx.t("{name|은/는} 참고 있다!", &[("name", &name)]);
                break 'body;
            }
            let stored = own.d("bide-damage");
            for key in ["bide-turns", "bide-damage", "locked-slot", "locked-move"] {
                own.remove(key);
            }
            logs[announce_index] =
                cx.t("{name|은/는} 참았던 에너지를 방출했다!", &[("name", &name)]);
            if stored == 0 {
                logs.push(cx.s("그러나 실패했다!"));
                break 'body;
            }
            bide_damage = Some(stored * 2);
        }
        if handler == "trick-room" {
            let turns = if own.has("trick-room") { None } else { Some(5) };
            own.put("trick-room", turns);
            other.put("trick-room", turns);
            anim = true;
            logs.push(cx.s(if turns.is_none() {
                "뒤틀린 공간이 원래대로 돌아왔다!"
            } else {
                "공간이 뒤틀렸다!"
            }));
            break 'body;
        }
        let mid = mv.id.unwrap_or(0);
        if [118, 119, 214, 382, 383].contains(&mid) {
            let chosen = control::called_move(cx, mid, user, target, own, other, random)
                .or_else(|| support::called_move(cx, mid, own, other));
            let Some(mut chosen) = chosen.filter(|_| called_depth < 4) else {
                logs.push(cx.s("그러나 실패했다!"));
                break 'body;
            };
            anim = true;
            if mid == 382 {
                chosen.power = chosen.power * 3 / 2;
            }
            forwarded = true;
            attack(
                cx,
                user,
                target,
                None,
                own_stages,
                target_stages,
                own,
                other,
                weather,
                random,
                logs,
                rec,
                player_acts,
                can_escape,
                Some(chosen),
                called_depth + 1,
            );
            break 'body;
        }
        let target_ability = if user.ability_id() == Some("mold-breaker") {
            None
        } else {
            fx::effective_ability(cx, target, other)
        };
        let ta = target_ability.as_deref();
        let blocks_secondary = ta == Some("shield-dust") && mv.damage_class != "status";
        if fx::mirrorable(mid) {
            other.put("mirror-move", mv.id);
        }
        if called_depth < 4 && other.has("magic-coat") && fx::reflectable(mid) {
            logs.push(cx.t(
                "{name}의 {move|은/는}\n매직코트로 되받아쳐졌다!",
                &[("name", &name), ("move", &cx.move_name(&mv))],
            ));
            forwarded = true;
            attack(
                cx,
                target,
                user,
                None,
                target_stages,
                own_stages,
                other,
                own,
                weather,
                random,
                logs,
                rec,
                !player_acts,
                can_escape,
                Some(mv.clone()),
                called_depth + 1,
            );
            break 'body;
        }
        // HGSS sSoundMoves leaves out Heal Bell and Howl, which only affect the user's side.
        if ta == Some("soundproof")
            && cx.d.sound_moves.contains(&mv.id.unwrap_or(-1))
            && ![215, 336].contains(&mv.id.unwrap_or(-1))
        {
            logs.push(cx.t(
                "{targetName}의 방음 때문에\n{move|은/는} 통하지 않는다!",
                &[("targetName", &target_name), ("move", &cx.move_name(&mv))],
            ));
            break 'body;
        }
        if handler == "escape" {
            if !can_escape || held_in_battle(cx, user, target, own) {
                logs.push(cx.s("그러나 실패했다!"));
            } else {
                anim = true;
                own.set("escaped", 1);
                logs.push(cx.t("{name|은/는} 배틀에서 도망쳤다!", &[("name", &name)]));
            }
            break 'body;
        }
        if handler != "protect" && handler != "endure" {
            own.set("protection-streak", 0);
        }
        const SELF_IDS: [i64; 36] = [
            54, 118, 164, 174, 187, 191, 194, 195, 214, 215, 219, 226, 229, 286, 288, 390, 144,
            160, 176, 266, 270, 272, 277, 278, 293, 300, 312, 346, 355, 356, 361, 366, 367, 381,
            383, 393,
        ];
        let self_effect = SELF_IDS.contains(&mid)
            || rule.is_some_and(|r| r.self_stats)
            || [
                "heal",
                "rest",
                "reset-stages",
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
            ]
            .contains(&handler);
        if mid == 364 {
            other.remove("protect");
            other.remove("endure");
        }
        let mut crash_miss = false;
        if handler == "self-faint" {
            if user.ability_id() == Some("damp") || ta == Some("damp") {
                logs.push(cx.s("습기 때문에 기술을 사용할 수 없다!"));
                break 'body;
            }
            anim = true;
            user.hp = 0;
        }
        if fx::affected_by_protect(mv.id.unwrap_or(165)) && other.has("protect") {
            logs.push(cx.t(
                "{name|은/는} 공격으로부터 몸을 지켰다!",
                &[("name", &target_name)],
            ));
            if [26, 136].contains(&mid) {
                crash_miss = true;
            } else {
                break 'body;
            }
        }
        if handler == "dream-eater" && target.status != Some(Status::Sleep)
            || handler == "spit-up" && own.d("stockpile") == 0
        {
            logs.push(cx.s("그러나 실패했다!"));
            break 'body;
        }
        if ["rain", "sun", "sandstorm", "hail"].contains(&handler) {
            if weather.as_ref().is_some_and(|w| w.kind == handler) {
                logs.push(cx.s("그러나 실패했다!"));
            } else {
                let rock = match handler {
                    "rain" => "damp-rock",
                    "sun" => "heat-rock",
                    "sandstorm" => "smooth-rock",
                    _ => "icy-rock",
                };
                let extended = user.held_item.as_deref() == Some(rock)
                    && user.ability_id() != Some("klutz")
                    && !own.has("embargo");
                anim = true;
                *weather = Some(Weather {
                    kind: handler.to_owned(),
                    remaining_turns: if extended { 8 } else { 5 },
                    permanent: false,
                });
                logs.push(fx::weather_starts(cx, handler));
            }
            break 'body;
        }
        if handler == "two-turn"
            && charging_slot.is_none()
            && !(mid == 76 && aw == Some("sun"))
            && let Some(sel) = selected
        {
            anim = true;
            if mid == 130 {
                own_stages.set("defense", 6.min(own_stages.d("defense") + 1));
            }
            logs.push(fx::charge_message(cx, mid, &name));
            if !held::skips_charge(cx, user, own, logs) {
                logs[announce_index] = String::new();
                own.set("charging-slot", sel as i64 + 1);
                own.put("charging-move", mv.id);
                if fx::semi_invulnerable(mv.id) {
                    user.battle_vanished = Some(true);
                }
                break 'body;
            }
        }
        own.remove("charging-slot");
        own.remove("charging-move");
        user.battle_vanished = None;
        if !self_effect
            && user.ability_id() != Some("no-guard")
            && ta != Some("no-guard")
            && let Some(charging) = other.get("charging-move")
            && !charge_hits(charging, mv.id.unwrap_or(-1))
        {
            logs.push(cx.t("{name}의 공격은 빗나갔다!", &[("name", &name)]));
            break 'body;
        }
        let eff_speed = |pet: &Fighter, stages: &Conds, conds: &Conds| -> i64 {
            let base = pet.stats.as_ref().map_or(pet.level, |s| s.values[5]) as f64;
            1.max(
                (base
                    * stage(stages.d("speed"))
                    * fx::status_speed_multiplier(pet)
                    * fx::speed_multiplier(pet, aw)
                    * held::speed_multiplier(cx, pet, conds)) as i64,
            )
        };
        let (us, ts) = (
            eff_speed(user, own_stages, own),
            eff_speed(target, target_stages, other),
        );
        let advanced_power =
            adv::power(cx, &mv, user, target, own, other, us, ts, aw, random, logs);
        if mid == 222 {
            let animated = BMove {
                power: advanced_power,
                ..presented.clone()
            };
            rec.announce.insert(
                announce_index,
                (
                    animated,
                    if charging_slot.is_none() { 0 } else { 1 },
                    player_acts,
                ),
            );
        }
        let kind = adv::move_type(cx, &mv, user, aw);
        let launched = if [363, 374].contains(&mid) {
            cx.d.item(user.held_item.as_deref())
        } else {
            None
        };
        if let Some(item) = launched {
            own.set("recycle-item", item.id);
            user.held_item = None;
        }
        let identified = other.has("foresight") || other.has("miracle-eye");
        let evasion = if identified {
            0.min(target_stages.d("evasion"))
        } else {
            target_stages.d("evasion")
        };
        let accuracy_stage = (own_stages.d("accuracy") - evasion).clamp(-6, 6);
        let stage_accuracy = if accuracy_stage >= 0 {
            (3 + accuracy_stage) as f64 / 3.0
        } else {
            3.0 / (3 - accuracy_stage) as f64
        };
        let micle =
            if rule.is_none_or(|r| r.accuracy.is_none()) || own.remove("micle-berry").is_none() {
                1.0
            } else {
                1.2
            };
        let accuracy_multiplier = stage_accuracy
            * micle
            * if own.has("gravity") { 5.0 / 3.0 } else { 1.0 }
            * held::accuracy_multiplier(cx, target, other);
        let weather_hits = mid == 87 && aw == Some("rain") || mid == 59 && aw == Some("hail");
        let accuracy: Option<i64> = if handler == "ohko" {
            Some(30 + user.level - target.level)
        } else if mid == 87 && aw == Some("sun") {
            Some(50)
        } else {
            rule.and_then(|r| r.accuracy)
        };
        let user_ability = user.ability_id().map(str::to_owned);
        let rolls_miss = |random: &mut Random, target_confused: bool| -> bool {
            let Some(accuracy) = accuracy else {
                return false;
            };
            if mid == 248
                || locked_on
                || user_ability.as_deref() == Some("no-guard")
                || ta == Some("no-guard")
                || weather_hits
            {
                return false;
            }
            rnd(random, 100) as f64
                >= accuracy as f64
                    * accuracy_multiplier
                    * if user_ability.as_deref() == Some("compound-eyes") {
                        1.3
                    } else {
                        1.0
                    }
                    * if ta == Some("sand-veil") && aw == Some("sandstorm") {
                        0.8
                    } else {
                        1.0
                    }
                    * if ta == Some("snow-cloak") && aw == Some("hail") {
                        0.8
                    } else {
                        1.0
                    }
                    * if user_ability.as_deref() == Some("hustle") && mv.damage_class == "physical"
                    {
                        0.8
                    } else {
                        1.0
                    }
                    * if ta == Some("tangled-feet") && target_confused {
                        0.5
                    } else {
                        1.0
                    }
        };
        if rolls_miss(random, other.has("confusion")) {
            if handler == "spit-up" {
                fx::clear_stockpile(own, own_stages);
            }
            logs.push(cx.t("{name}의 공격은 빗나갔다!", &[("name", &name)]));
            if [26, 136].contains(&mid) {
                crash_miss = true;
            } else {
                break 'body;
            }
        }
        if mid == 280 {
            other.remove("light-screen");
            other.remove("reflect");
        }
        // BtlCmd_Present after the hit check; the heal (subscript_0112_PresentHeal → 0111_RecoverHp) ignores type immunity.
        let mut present_power: Option<i64> = None;
        if mid == 217 {
            present_power = adv::present_power(rnd(random, 256));
            if present_power.is_none() {
                if other.has("heal-block") {
                    logs.push(cx.t(
                        "{name|은/는} 회복봉인 때문에\n회복할 수 없다!",
                        &[("name", &target_name)],
                    ));
                } else if target.hp >= target.max_hp() {
                    logs.push(cx.t("{name}의 HP가 가득하다!", &[("name", &target_name)]));
                } else {
                    anim = true;
                    let before = target.hp;
                    target.hp = target.max_hp().min(target.hp + 1.max(target.max_hp() / 4));
                    rec.hp.insert(logs.len(), (!player_acts, before, target.hp));
                    logs.push(cx.t("{name}의 HP가 회복되었다!", &[("name", &target_name)]));
                }
                break 'body;
            }
        }
        if mv.id.is_some() {
            if handler != "ailment"
                && !self_effect
                && other.has("substitute-hp")
                && mv.damage_class == "status"
            {
                logs.push(cx.s("분신이 공격을 막았다!"));
                break 'body;
            }
            if mid == 445 && other.has("mist") {
                logs.push(cx.s("그러나 실패했다!"));
                break 'body;
            }
            if mid == 375 {
                // BtlCmd_TryPyschoShift, then subscript_0118_PsychoShift gives the user's status through the usual checks.
                let (None, Some(status)) = (target.status, user.status) else {
                    logs.push(cx.s("그러나 실패했다!"));
                    break 'body;
                };
                if let Some(rejection) =
                    fx::rejection(cx, status.raw(), target, ta, other, own, aw, &target_name)
                {
                    logs.push(rejection);
                    break 'body;
                }
                let toxic = status == Status::Poison && own.has("toxic");
                anim = true;
                target.status = Some(status);
                if status == Status::Sleep {
                    other.set("sleep", 2 + rnd(random, 4));
                }
                if toxic {
                    other.set("toxic", 1);
                }
                rec.status.insert(logs.len(), (!player_acts, status));
                logs.push(fx::inflicted(cx, status.raw(), &target_name, toxic));
                user.status = None;
                own.remove("sleep");
                own.remove("toxic");
                break 'body;
            }
            let mut helper_failed = false;
            if control::apply(
                cx,
                mid,
                user,
                target,
                own,
                other,
                own_stages,
                random,
                logs,
                false,
                (&name, &target_name),
                &mut helper_failed,
            ) {
                anim = !helper_failed;
                break 'body;
            }
            if support::apply(
                cx,
                mid,
                user,
                target,
                own,
                other,
                own_stages,
                target_stages,
                random,
                logs,
                own.d("replacement-count") > 0,
                player_acts || cx.link,
                (&name, &target_name),
                &mut helper_failed,
            ) {
                anim = !helper_failed;
                break 'body;
            }
        }
        let mut local_failed = false;
        if let Some(r) = rule
            && fx::apply(
                cx,
                r,
                user,
                target,
                own,
                other,
                own_stages,
                target_stages,
                random,
                logs,
                (&name, &target_name),
                &mut local_failed,
            )
        {
            anim = !local_failed;
            if ["copy-stages", "swap-offense", "swap-defense"].contains(&handler) {
                anim = *own_stages != initial_own_stages || *target_stages != initial_target_stages;
            }
            break 'body;
        }
        if handler == "rest"
            && (fx::prevents(Status::Sleep, user.ability_id())
                || user.ability_id() == Some("leaf-guard") && aw == Some("sun"))
        {
            logs.push(cx.s("그러나 실패했다!"));
            break 'body;
        }
        if handler == "rest" {
            if user.hp >= user.max_hp()
                || user.status == Some(Status::Sleep)
                || !(user.ability_id() == Some("soundproof")
                    || !own.has("uproar-turns") && !other.has("uproar-turns"))
            {
                logs.push(cx.s("그러나 실패했다!"));
                break 'body;
            }
            anim = true;
            user.hp = user.max_hp();
            user.status = Some(Status::Sleep);
            own.set("sleep", 3);
            own.remove("toxic");
            break 'body;
        }
        if handler == "heal" {
            if user.hp >= user.max_hp() {
                logs.push(cx.t("{name}의 HP가 가득하다!", &[("name", &name)]));
                break 'body;
            }
            anim = true;
            let max = user.max_hp();
            let amount = if [234, 235, 236].contains(&mid) {
                match aw {
                    Some("sun") => max * 2 / 3,
                    None => max / 2,
                    _ => max / 4,
                }
            } else {
                max * rule.map_or(50, |r| r.healing) / 100
            };
            user.hp = max.min(user.hp + 1.max(amount));
            break 'body;
        }
        if handler == "reset-stages" {
            anim = true;
            *own_stages = Conds::default();
            *target_stages = Conds::default();
            break 'body;
        }
        if handler == "splash" {
            anim = true;
            logs.push(cx.s("그러나 아무 일도 일어나지 않았다!"));
            break 'body;
        }
        if fx::absorbs(&kind, ta) && (kind != "water" || mv.power > 0) {
            let ability = cx.d.ability_name(ta.unwrap_or(""), cx.lang);
            if target.hp >= target.max_hp() {
                logs.push(cx.t(
                    "{name}의 {ability|으로/로} {move|은/는} 효과가 없었다!",
                    &[
                        ("name", &target_name),
                        ("ability", &ability),
                        ("move", &cx.move_name(&mv)),
                    ],
                ));
            } else {
                target.hp = target.max_hp().min(target.hp + 1.max(target.max_hp() / 4));
                logs.push(cx.t(
                    "{name|은/는} {ability|으로/로} HP를 회복했다!",
                    &[("name", &target_name), ("ability", &ability)],
                ));
            }
            break 'body;
        }
        if mv.damage_class != "status"
            && kind == "ground"
            && fx::avoids_ground(cx, target, ta, other)
        {
            let ability = cx.d.ability_name(ta.unwrap_or(""), cx.lang);
            logs.push(cx.t(
                "{name}의 {ability|으로/로} {move|은/는} 효과가 없게 되었다!",
                &[
                    ("name", &target_name),
                    ("ability", &ability),
                    ("move", &cx.move_name(&mv)),
                ],
            ));
            break 'body;
        }
        if kind == "fire" && ta == Some("flash-fire") {
            target_stages.set("flash-fire", 1);
            logs.push(cx.t(
                "{name}의 타오르는불꽃으로\n불꽃 타입 기술의 위력이 올라갔다!",
                &[("name", &target_name)],
            ));
            break 'body;
        }
        let future_sight = mid == 248;
        let ignores_chart = mv.damage_class == "status" && mid != 86;
        // Beat Up sets its damage itself with BATTLE_STATUS_IGNORE_TYPE_IMMUNITY: no type chart (BtlCmd_BeatUp).
        let effectiveness = if is_struggle || future_sight || ignores_chart || mid == 251 {
            1.0
        } else {
            fx::effectiveness(cx, &kind, user, target, own, other)
        };
        if handler == "ailment"
            && let Some(ailment) = rule.and_then(|r| r.ailment.clone())
        {
            if effectiveness == 0.0 {
                logs.push(fx::unaffected(cx, &target_name));
                break 'body;
            }
            if let Some(rejection) =
                fx::rejection(cx, &ailment, target, ta, other, own, aw, &target_name)
            {
                logs.push(rejection);
                break 'body;
            }
            anim = true;
            let toxic = rule.is_some_and(|r| r.effect_id == 34 || r.effect_id == 203);
            if ailment == "confusion" {
                other.set("confusion", 2 + rnd(random, 4));
                rec.confusion
                    .insert(logs.len(), (!player_acts, ConfusionPhase::Inflicted));
            } else if let Some(status) = Status::from_raw(&ailment) {
                target.status = Some(status);
                if status == Status::Sleep {
                    other.set("sleep", 2 + rnd(random, 4));
                }
                if toxic {
                    other.set("toxic", 1);
                }
                rec.status.insert(logs.len(), (!player_acts, status));
            }
            logs.push(fx::inflicted(cx, &ailment, &target_name, toxic));
            break 'body;
        }
        if handler == "ohko" {
            if user.level < target.level || ta == Some("sturdy") || effectiveness <= 0.0 {
                logs.push(cx.s("효과가 없다!"));
                break 'body;
            }
            anim = true;
            if other.remove("substitute-hp").is_some() {
                target.battle_substitute = Some(false);
                logs.push(cx.t("{name}의 분신이 사라졌다!", &[("name", &target_name)]));
                break 'body;
            }
            let held_on = if other.has("endure") {
                None
            } else {
                held::endure(cx, target, other, target.hp, random)
            };
            if !other.has("endure") && held_on.is_none() {
                target.hp = 0;
            } else {
                target.hp = target.hp.min(1);
            }
            logs.push(cx.s("일격필살!"));
            if let Some(h) = held_on {
                logs.push(held::endure_message(cx, target, &h));
            }
            break 'body;
        }
        let multi = MultiHit::of(handler, rule.map(|r| r.effect_id));
        let is_multi = multi.is_some();
        let beat_up = if multi == Some(MultiHit::BeatUp) {
            support::beat_up_party(cx, user, own)
        } else {
            Vec::new()
        };
        let mut beat_up_critical: Option<f64> = None;
        let hit_count = match if effectiveness > 0.0 { multi } else { None } {
            Some(MultiHit::Twice) => 2,
            Some(MultiHit::TwoToFive) => {
                if user.ability_id() == Some("skill-link") {
                    5
                } else {
                    [2, 2, 2, 3, 3, 3, 4, 5][rnd(random, 8) as usize]
                }
            }
            Some(MultiHit::TripleKick) => 3,
            Some(MultiHit::BeatUp) => beat_up.len() as i64,
            None => 1,
        };
        let hit_name = cx.t(
            "{name}의 {move}!",
            &[("name", &name), ("move", &cx.move_name(&mv))],
        );
        for hit_index in 0..hit_count {
            if is_multi
                && (user.hp <= 0
                    || target.hp <= 0
                    || hit_index > 0 && user.status == Some(Status::Sleep))
            {
                break;
            }
            if multi == Some(MultiHit::TripleKick)
                && hit_index > 0
                && rolls_miss(random, other.has("confusion"))
            {
                break;
            }
            let (before_user, before_target) = (user.clone(), target.clone());
            let mut contact: Option<bool> = None;
            let returns = 'hit: {
                let mut hit_substitute = false;
                let mut dmg = 0;
                if mv.power > 0
                    || adv::IDS.contains(&mid)
                    || handler.starts_with("fixed")
                    || [
                        "half-hp",
                        "endeavor",
                        "spit-up",
                        "flail",
                        "wring-out",
                        "trump-card",
                    ]
                    .contains(&handler)
                {
                    let special = mv.damage_class == "special";
                    let user_stats = user.stats.as_ref().map(|s| s.values);
                    let target_stats = target.stats.as_ref().map(|s| s.values);
                    let mut attack = user_stats.map_or(10, |v| v[if special { 3 } else { 1 }])
                        as f64
                        * stage(own_stages.d(if special { "special-attack" } else { "attack" }));
                    if user.held_item.as_deref() == Some("light-ball")
                        && user.appearance() == "Pikachu"
                        && user.ability_id() != Some("klutz")
                        && !own.has("embargo")
                    {
                        attack *= 2.0;
                    }
                    // CalcMoveDamage: Huge Power doubles and Hustle adds half to Attack; Solar Power adds half to
                    // Sp. Atk in sun.
                    if !special && user.ability_id() == Some("huge-power") {
                        attack *= 2.0;
                    }
                    if !special && user.ability_id() == Some("hustle") {
                        attack *= 1.5;
                    }
                    if special && aw == Some("sun") && user.ability_id() == Some("solar-power") {
                        attack *= 1.5;
                    }
                    if !special && user.status.is_some() && user.ability_id() == Some("guts") {
                        attack *= 1.5;
                    }
                    attack *= held::attack_multiplier(cx, user, own, special);
                    let mut defense = target_stats.map_or(10, |v| v[if special { 4 } else { 2 }])
                        as f64
                        * stage(target_stages.d(if special {
                            "special-defense"
                        } else {
                            "defense"
                        }));
                    if handler == "self-faint" {
                        defense = 1f64.max((defense / 2.0).floor());
                    }
                    if special
                        && aw == Some("sandstorm")
                        && cx.types(target).iter().any(|t| t == "rock")
                    {
                        defense *= 1.5;
                    }
                    let mut power = if handler == "spit-up" {
                        100 * own.d("stockpile")
                    } else if handler == "brine" && target.hp * 2 <= target.max_hp() {
                        mv.power * 2
                    } else {
                        present_power.unwrap_or(advanced_power)
                    };
                    if multi == Some(MultiHit::TripleKick) {
                        power *= hit_index + 1;
                    }
                    if kind == "electric" && (own.has("mud-sport") || other.has("mud-sport")) {
                        power /= 2;
                    }
                    if kind == "fire" && (own.has("water-sport") || other.has("water-sport")) {
                        power /= 2;
                    }
                    if handler == "flail" {
                        let ratio = 48 * user.hp / user.max_hp().max(1);
                        power = match ratio {
                            ..2 => 200,
                            2..5 => 150,
                            5..10 => 100,
                            10..17 => 80,
                            17..33 => 40,
                            _ => 20,
                        };
                    }
                    if handler == "payback" && other.has("acted") {
                        power *= 2;
                    }
                    if handler == "revenge" && own.d("damage-this-turn") > 0 {
                        power *= 2;
                    }
                    if handler == "wake-up-slap" && target.status == Some(Status::Sleep) {
                        power *= 2;
                    }
                    if handler == "wring-out" {
                        power = 1 + 120 * target.hp / target.max_hp().max(1);
                    }
                    if handler == "punishment" {
                        power = 200.min(
                            60 + STATS.iter().map(|s| 0.max(target_stages.d(s))).sum::<i64>() * 20,
                        );
                    }
                    if handler == "trump-card"
                        && let Some(sel) = selected
                    {
                        power = [200, 80, 60, 50, 40][4.min(user.moves[sel].pp) as usize];
                    }
                    if mid == 76 && aw.is_some_and(|w| w != "sun") {
                        power /= 2;
                    }
                    if mid == 216 {
                        power = 1.max(i64::from(user.friendship(cx.d)) * 10 / 25);
                    }
                    power = held::power(cx, power, user, own, special);
                    power = held::type_power(cx, power, user, own, &kind);
                    if let Some(charging) = other.get("charging-move")
                        && (charging == 91 && [89, 222].contains(&mid)
                            || charging == 291 && [57, 250].contains(&mid)
                            || [19, 340].contains(&charging) && [16, 239].contains(&mid))
                    {
                        power *= 2;
                    }
                    let (ug, tg) = (user.gender(cx.d), target.gender(cx.d));
                    use super::fighter::Sex;
                    let rivalry = if user.ability_id() == Some("rivalry")
                        && ug != Sex::Genderless
                        && tg != Sex::Genderless
                    {
                        if ug == tg { 1.25 } else { 0.75 }
                    } else {
                        1.0
                    };
                    let iron_fist = if user.ability_id() == Some("iron-fist")
                        && cx.d.punch_moves.contains(&mv.id.unwrap_or(-1))
                    {
                        1.2
                    } else {
                        1.0
                    };
                    let reckless = if user.ability_id() == Some("reckless")
                        && (rule.map_or(0, |r| r.drain) < 0 || [26, 136].contains(&mid))
                        && !is_struggle
                    {
                        1.2
                    } else {
                        1.0
                    };
                    let base = rivalry
                        * iron_fist
                        * reckless
                        * (2 * user.level / 5 + 2) as f64
                        * power as f64
                        * if is_struggle {
                            1.0
                        } else {
                            fx::power_multiplier(user, &kind, power)
                        }
                        * if ta == Some("thick-fat") && ["fire", "ice"].contains(&kind.as_str()) {
                            0.5
                        } else {
                            1.0
                        }
                        * attack
                        / 1f64.max(defense)
                        / 50.0
                        + 2.0;
                    let stab = if !future_sight
                        && !is_struggle
                        && support::effective_types(cx, user, own).contains(&kind)
                    {
                        if user.ability_id() == Some("adaptability") {
                            2.0
                        } else {
                            1.5
                        }
                    } else {
                        1.0
                    };
                    let crit_stage =
                        adv::critical_stage(cx, rule.map_or(0, |r| r.crit_stage), user, own);
                    // Bide and Psywave set their damage without CalcCrit; Beat Up runs CalcCrit once for every hit.
                    let critical = match beat_up_critical {
                        Some(c) => c,
                        None if !future_sight
                            && bide_damage.is_none()
                            && mid != 149
                            && !other.has("lucky-chant")
                            && rnd(random, [16, 8, 4, 3, 2][crit_stage.clamp(0, 4) as usize])
                                == 0
                            && !matches!(ta, Some("battle-armor" | "shell-armor")) =>
                        {
                            if user.ability_id() == Some("sniper") {
                                3.0
                            } else {
                                2.0
                            }
                        }
                        None => 1.0,
                    };
                    if multi == Some(MultiHit::BeatUp) {
                        beat_up_critical = Some(critical);
                    }
                    let attack_rank =
                        own_stages.d(if special { "special-attack" } else { "attack" });
                    let defense_rank = target_stages.d(if special {
                        "special-defense"
                    } else {
                        "defense"
                    });
                    let critical_ranks = if critical > 1.0 {
                        (if attack_rank < 0 {
                            1.0 / stage(attack_rank)
                        } else {
                            1.0
                        }) * if defense_rank > 0 {
                            stage(defense_rank)
                        } else {
                            1.0
                        }
                    } else {
                        1.0
                    };
                    let burn = if !special
                        && user.status == Some(Status::Burn)
                        && user.ability_id() != Some("guts")
                    {
                        0.5
                    } else {
                        1.0
                    };
                    let flash = if kind == "fire" && own_stages.get("flash-fire") == Some(1) {
                        1.5
                    } else {
                        1.0
                    };
                    let dry_skin = if kind == "fire" && ta == Some("dry-skin") {
                        1.25
                    } else {
                        1.0
                    };
                    let charge = if kind == "electric" && own.has("charge") {
                        2.0
                    } else {
                        1.0
                    };
                    let screen = if other.has(if special { "light-screen" } else { "reflect" })
                        && critical == 1.0
                    {
                        0.5
                    } else {
                        1.0
                    };
                    let weather_m = match aw {
                        Some("rain") => match kind.as_str() {
                            "water" => 1.5,
                            "fire" => 0.5,
                            _ => 1.0,
                        },
                        Some("sun") => match kind.as_str() {
                            "fire" => 1.5,
                            "water" => 0.5,
                            _ => 1.0,
                        },
                        _ => 1.0,
                    };
                    let filter = if ta == Some("filter") && effectiveness > 1.0 {
                        0.75
                    } else {
                        1.0
                    };
                    let tinted = if user.ability_id() == Some("tinted-lens")
                        && effectiveness > 0.0
                        && effectiveness < 1.0
                    {
                        2.0
                    } else {
                        1.0
                    };
                    let item_m = held::damage_multiplier(cx, user, own, effectiveness);
                    dmg = if effectiveness == 0.0 {
                        0
                    } else {
                        1.max(
                            (((base - 2.0) * critical_ranks + 2.0)
                                * filter
                                * tinted
                                * stab
                                * effectiveness
                                * critical
                                * burn
                                * flash
                                * dry_skin
                                * charge
                                * screen
                                * weather_m
                                * item_m
                                * (85 + rnd(random, 16)) as f64
                                / 100.0) as i64,
                        )
                    };
                    if effectiveness > 0.0 {
                        match handler {
                            "fixed-20" => dmg = 20,
                            "fixed-40" => dmg = 40,
                            "fixed-level" => dmg = user.level,
                            "half-hp" => dmg = 1.max(target.hp / 2),
                            "endeavor" => {
                                dmg = 0.max(target.hp - user.hp);
                                if dmg == 0 {
                                    logs.push(cx.s("그러나 실패했다!"));
                                }
                            }
                            _ => {}
                        }
                    }
                    if let Some(fixed) = adv::fixed_damage(&mv, own, user.level, random) {
                        dmg = if effectiveness == 0.0 { 0 } else { fixed };
                    }
                    if let Some(bide) = bide_damage {
                        dmg = if effectiveness == 0.0 { 0 } else { bide };
                    }
                    if let Some(member) = beat_up.get(hit_index as usize) {
                        dmg = member.damage(cx, mv.power, target, critical, random);
                    }
                    if future_sight {
                        anim = true;
                        other.set("future-turns", 3);
                        other.set("future-damage", dmg);
                        logs.push(cx.t("{name|은/는} 미래의 공격을 예지했다!", &[("name", &name)]));
                        break 'hit true;
                    }
                    if crash_miss {
                        if user.ability_id() != Some("magic-guard") && user.hp > 0 {
                            let before = user.hp;
                            user.hp = 0.max(user.hp - 1.max((dmg / 2).min(target.max_hp() / 2)));
                            rec.hp.insert(logs.len(), (player_acts, before, user.hp));
                            logs.push(cx.t(
                                "{name|은/는} 빗나간 공격의 반동으로 다쳤다!",
                                &[("name", &name)],
                            ));
                        }
                        break 'hit true;
                    }
                    anim = anim || effectiveness > 0.0 && !(handler == "endeavor" && dmg == 0);
                    if !other.has("substitute-hp")
                        && (handler == "false-swipe" || other.has("endure"))
                    {
                        dmg = dmg.min(0.max(target.hp - 1));
                    }
                    let mut held_on = None;
                    if !other.has("substitute-hp")
                        && !other.has("endure")
                        && dmg > 0
                        && let Some(item) = held::endure(cx, target, other, dmg, random)
                    {
                        held_on = Some(item);
                        dmg = target.hp - 1;
                    }
                    dmg = dmg.min(other.get("substitute-hp").unwrap_or(target.hp));
                    if let Some(remaining) = control::substitute_damage(dmg, other) {
                        let line = if remaining == 0 {
                            cx.t("{name}의 분신이 사라졌다!", &[("name", &target_name)])
                        } else {
                            cx.t(
                                "분신이 {name} 대신에 공격을 받았다!",
                                &[("name", &target_name)],
                            )
                        };
                        if effectiveness > 0.0 {
                            logs.push(line);
                        }
                        hit_substitute = true;
                        target.battle_substitute = Some(remaining > 0);
                    }
                    if !hit_substitute {
                        target.hp -= dmg;
                        dealt += dmg;
                        if other.has("bide-turns") {
                            other.set("bide-damage", other.d("bide-damage") + dmg);
                        }
                    }
                    if !hit_substitute && dmg > 0 {
                        other.put("last-hit-move", mv.id);
                        if mid == 229 {
                            control::rapid_spin(own);
                        }
                        if target.hp == 0 {
                            if other.has("destiny-bond") {
                                user.hp = 0;
                                logs.push(cx.t(
                                    "{name|은/는} {other|을/를} 길동무로 삼았다!",
                                    &[("name", &target_name), ("other", &name)],
                                ));
                            }
                            if other.has("grudge")
                                && let Some(sel) = selected
                            {
                                user.moves[sel].pp = 0;
                                let m = cx.move_name(&user.moves[sel]);
                                logs.push(cx.t(
                                    "{name}의 {move|은/는} 원념으로 PP가 없어졌다!",
                                    &[("name", &name), ("move", &m)],
                                ));
                            }
                        }
                    }
                    if !hit_substitute {
                        other.add("damage-this-turn", dmg);
                    }
                    if mid == 229 && dmg > 0 {
                        control::rapid_spin(own);
                    }
                    successful_hit = dmg > 0;
                    let user_was_confused = own.has("confusion");
                    let target_was_confused = other.has("confusion");
                    if !hit_substitute {
                        adv::after_hit(
                            cx,
                            &mv,
                            dmg,
                            user,
                            target,
                            own,
                            other,
                            own_stages,
                            target_stages,
                            random,
                            logs,
                        );
                    } else if mid == 6 && dmg > 0 {
                        own.add("pay-day-money", user.level * 5);
                        logs.push(cx.s("주위에 돈이 흩어졌다!"));
                    }
                    if !hit_substitute
                        && mid == 374
                        && dmg > 0
                        && let Some(item) = launched
                    {
                        adv::consume_item_effect(
                            cx,
                            item,
                            item.fling_effect,
                            target,
                            other,
                            target_stages,
                            random,
                        );
                    }
                    if !user_was_confused && own.has("confusion") {
                        rec.confusion
                            .insert(logs.len(), (player_acts, ConfusionPhase::Inflicted));
                        logs.push(fx::inflicted(cx, "confusion", &name, false));
                    }
                    if !target_was_confused && other.has("confusion") {
                        rec.confusion
                            .insert(logs.len(), (!player_acts, ConfusionPhase::Inflicted));
                        logs.push(fx::inflicted(cx, "confusion", &target_name, false));
                    }
                    contact = (!hit_substitute && dmg > 0).then_some(critical > 1.0);
                    if !hit_substitute
                        && handler == "wake-up-slap"
                        && dmg > 0
                        && target.status == Some(Status::Sleep)
                    {
                        target.status = None;
                        other.remove("sleep");
                    }
                    if critical > 1.0 && effectiveness > 0.0 {
                        logs.push(cx.s("급소에 맞았다!"));
                    }
                    if effectiveness == 0.0 {
                        no_effect = true;
                        logs.push(fx::unaffected(cx, &target_name));
                    } else if is_multi {
                    } else if effectiveness > 1.0 {
                        logs.push(cx.s("효과가 굉장했다!"));
                    } else if effectiveness < 1.0 {
                        logs.push(cx.s("효과가 별로인 듯하다…"));
                    }
                    if let Some(h) = held_on {
                        logs.push(held::endure_message(cx, target, &h));
                    }
                    let drain = rule.map_or(0, |r| r.drain);
                    if drain > 0 && dmg > 0 && user.hp > 0 {
                        let amount = 1.max(dmg * drain / 100);
                        let before = user.hp;
                        if ta == Some("liquid-ooze") {
                            if user.ability_id() != Some("magic-guard") {
                                user.hp = 0.max(user.hp - amount);
                                rec.hp.insert(logs.len(), (player_acts, before, user.hp));
                                logs.push(cx.s("해감액을 빨아들였다!"));
                            }
                        } else if own.has("heal-block") {
                            logs.push(cx.t(
                                "{name|은/는} 회복봉인 때문에\n{move|을/를} 쓸 수 없다!",
                                &[("name", &name), ("move", &cx.move_name(&mv))],
                            ));
                        } else {
                            user.hp = user.max_hp().min(user.hp + amount);
                            if user.hp != before {
                                rec.hp.insert(logs.len(), (player_acts, before, user.hp));
                            }
                            logs.push(cx.t(
                                "{targetName}의 체력을 흡수했다!",
                                &[("targetName", &target_name)],
                            ));
                        }
                    }
                    if drain < 0
                        && dmg > 0
                        && user.hp > 0
                        && !matches!(user.ability_id(), Some("rock-head" | "magic-guard"))
                    {
                        let recoil = match drain {
                            -33 => dmg / 3,
                            -25 => dmg / 4,
                            -50 => dmg / 2,
                            _ => dmg * -drain / 100,
                        };
                        let before = user.hp;
                        user.hp = 0.max(user.hp - 1.max(recoil));
                        rec.hp.insert(logs.len(), (player_acts, before, user.hp));
                        logs.push(cx.t(
                            "{name|은/는}\n공격의 반동으로 데미지를 입었다!",
                            &[("name", &name)],
                        ));
                    }
                    if is_struggle && user.hp > 0 {
                        let before = user.hp;
                        user.hp = 0.max(user.hp - 1.max(user.max_hp() / 4));
                        rec.hp.insert(logs.len(), (player_acts, before, user.hp));
                        logs.push(cx.t(
                            "{name|은/는}\n공격의 반동으로 데미지를 입었다!",
                            &[("name", &name)],
                        ));
                    }
                    if handler == "self-faint" {
                        user.hp = 0;
                    }
                    if (player_acts || cx.link)
                        && !hit_substitute
                        && dmg > 0
                        && [168, 343].contains(&mid)
                        && fx::steal(target, user, user.ability_id() == Some("mold-breaker"))
                    {
                        logs.push(cx.s("상대의 도구를 빼앗았다!"));
                    }
                    if !hit_substitute
                        && dmg > 0
                        && mid == 282
                        && ta != Some("sticky-hold")
                        && let Some(item) = target.held_item.take()
                    {
                        target.knocked_off_item = target.knocked_off_item.take().or(Some(item));
                    }
                    if handler == "recharge" && dmg > 0 {
                        own.set("recharge", 1);
                    }
                    // subscript_0175_PivotMove: CheckBlackOut on the target's side, TryReplaceFaintedMon on the user's.
                    if mid == 369
                        && dmg > 0
                        && user.hp > 0
                        && own.d("replacement-count") > 0
                        && (target.hp > 0 || other.d("replacement-count") > 0)
                    {
                        own.set("u-turn", 1);
                        own.set("baton-opponent-acted", other.d("acted"));
                    }
                    if !hit_substitute
                        && handler == "trap"
                        && dmg > 0
                        && target.hp > 0
                        && !other.has("trap")
                    {
                        other.set("trap", 2 + rnd(random, 4));
                        other.put("trap-move", mv.id);
                    }
                    if handler == "spit-up" {
                        fx::clear_stockpile(own, own_stages);
                    }
                    if kind == "electric" {
                        own.remove("charge");
                    }
                    if !hit_substitute
                        && !blocks_secondary
                        && ta != Some("inner-focus")
                        && dmg > 0
                        && target.hp > 0
                        && !other.has("acted")
                        && rnd(random, 100)
                            < fx::effect_chance(rule.map_or(0, |r| r.flinch_chance), user)
                    {
                        other.set("flinch", 1);
                    }
                    if !hit_substitute
                        && ta != Some("inner-focus")
                        && dmg > 0
                        && target.hp > 0
                        && !other.has("flinch")
                        && held::kings_rock_flinches(cx, user, own, mv.id, random)
                    {
                        other.set("flinch", 1);
                    }
                    if !hit_substitute
                        && !blocks_secondary
                        && handler == "tri-attack"
                        && dmg > 0
                        && target.hp > 0
                        && target.status.is_none()
                        && rnd(random, 100) < fx::effect_chance(20, user)
                    {
                        let status = [Status::Paralysis, Status::Burn, Status::Freeze]
                            [rnd(random, 3) as usize];
                        let types = cx.types(target);
                        let has = |t: &str| types.iter().any(|x| x == t);
                        if fx::can_inflict(cx, status, target, ta, aw)
                            && !(status == Status::Burn && has("fire")
                                || status == Status::Freeze && has("ice"))
                        {
                            target.status = Some(status);
                            rec.status.insert(logs.len(), (!player_acts, status));
                            logs.push(fx::inflicted(cx, status.raw(), &target_name, false));
                        }
                    }
                }
                let Some(r) = rule else { break 'hit true };
                if handler == "swagger"
                    && other.has("confusion")
                    && r.stat_changes.iter().all(|(s, _)| target_stages.d(s) >= 6)
                {
                    logs.push(cx.s("그러나 실패했다!"));
                    break 'hit true;
                }
                if (!blocks_secondary || r.self_stats)
                    && (!hit_substitute || r.self_stats)
                    && !r.stat_changes.is_empty()
                    && rnd(random, 100)
                        < fx::effect_chance(
                            if r.stat_chance == 0 {
                                100
                            } else {
                                r.stat_chance
                            },
                            user,
                        )
                    // MOVE_STATUS_NO_EFFECT is part of MOVE_STATUS_DID_NOT_HIT: no secondary effect follows, the user's own included.
                    && effectiveness > 0.0
                {
                    for (stat, change) in &r.stat_changes {
                        if !r.self_stats && *change < 0 && other.has("mist") {
                            continue;
                        }
                        let before = if r.self_stats {
                            own_stages.d(stat)
                        } else {
                            target_stages.d(stat)
                        };
                        let after = (before + change).clamp(-6, 6);
                        let prevented = !r.self_stats && *change < 0 && fx::prevents_drop(stat, ta);
                        if prevented {
                            if mv.damage_class == "status" {
                                let ability = cx.d.ability_name(ta.unwrap_or(""), cx.lang);
                                logs.push(cx.t(
                                    "{name}의 {ability} 때문에\n능력이 떨어지지 않는다!",
                                    &[("name", &target_name), ("ability", &ability)],
                                ));
                            }
                        } else if r.self_stats || target.hp > 0 && (mv.power == 0 || dmg > 0) {
                            if r.self_stats {
                                own_stages.set(stat, after)
                            } else {
                                target_stages.set(stat, after)
                            }
                            if before == after
                                && mv.damage_class == "status"
                                && handler != "swagger"
                            {
                                let display = cx.name(if r.self_stats { &*user } else { &*target });
                                let s = StatChange::name(cx, stat);
                                let values = [("pokemon", display.as_str()), ("stat", s.as_str())];
                                logs.push(if *change > 0 {
                                    cx.t(
                                        "{pokemon}의 {stat|이/가} 더 이상 올라가지 않는다!",
                                        &values,
                                    )
                                } else {
                                    cx.t(
                                        "{pokemon}의 {stat|이/가} 더 이상 떨어지지 않는다!",
                                        &values,
                                    )
                                });
                            }
                        }
                    }
                }
                if handler == "swagger" {
                    for (stat, _) in &r.stat_changes {
                        let delta = target_stages.d(stat) - initial_target_stages.d(stat);
                        if delta != 0 {
                            let result = StatChange {
                                is_player: !player_acts,
                                stat: stat.clone(),
                                amount: delta,
                            };
                            *announced_target.entry(stat.clone()).or_insert(0) += delta;
                            logs.push(result.message(cx, &target_name));
                            rec.stat.insert(logs.len() - 1, result);
                            anim = true;
                        }
                    }
                    if other.has("confusion") {
                        break 'hit true;
                    }
                    if let Some(rejection) =
                        fx::rejection(cx, "confusion", target, ta, other, own, aw, &target_name)
                    {
                        logs.push(rejection);
                        break 'hit true;
                    }
                }
                if mid == 111 {
                    own.set("defense-curl", 1);
                }
                if handler == "minimize" {
                    own.set("minimize", 1);
                }
                if handler == "charge" {
                    anim = true;
                    own.set("charge", 2);
                }
                if handler == "memento" {
                    user.hp = 0;
                }
                if !hit_substitute
                    && !blocks_secondary
                    && !other.has("safeguard")
                    && ta != Some("own-tempo")
                    && r.ailment.as_deref() == Some("confusion")
                    && target.hp > 0
                    && !other.has("confusion")
                    && rnd(random, 100)
                        < fx::effect_chance(
                            if r.ailment_chance == 0 {
                                100
                            } else {
                                r.ailment_chance
                            },
                            user,
                        )
                    && effectiveness > 0.0
                {
                    anim = true;
                    other.set("confusion", 2 + rnd(random, 4));
                    rec.confusion
                        .insert(logs.len(), (!player_acts, ConfusionPhase::Inflicted));
                    logs.push(fx::inflicted(cx, "confusion", &target_name, false));
                }
                if !hit_substitute
                    && !blocks_secondary
                    && !other.has("safeguard")
                    && target.hp > 0
                    && target.status.is_none()
                    && effectiveness > 0.0
                    && let Some(ailment) = r.ailment.as_deref()
                    && let Some(status) = Status::from_raw(ailment)
                    && (status != Status::Sleep
                        || ta == Some("soundproof")
                        || !own.has("uproar-turns") && !other.has("uproar-turns"))
                    && rnd(random, 100)
                        < fx::effect_chance(
                            if r.ailment_chance == 0 {
                                100
                            } else {
                                r.ailment_chance
                            },
                            user,
                        )
                {
                    let types = cx.types(target);
                    let has = |t: &str| types.iter().any(|x| x == t);
                    let immune = status == Status::Poison && (has("poison") || has("steel"))
                        || status == Status::Burn && has("fire")
                        || status == Status::Freeze && has("ice");
                    if !immune && fx::can_inflict(cx, status, target, ta, aw) {
                        anim = true;
                        target.status = Some(status);
                        if status == Status::Sleep {
                            other.set("sleep", 2 + rnd(random, 4));
                        }
                        let toxic = r.effect_id == 34 || r.effect_id == 203;
                        if toxic {
                            other.set("toxic", 1);
                        }
                        rec.status.insert(logs.len(), (!player_acts, status));
                        logs.push(fx::inflicted(cx, ailment, &target_name, toxic));
                    }
                }
                false
            };
            // The per-hit defer.
            if let Some(critical) = contact {
                let before = user.status;
                let tab = target.ability_id().map(str::to_owned);
                let stat = &mut rec.stat;
                let announced = &mut announced_target;
                fx::ability_after_hit(
                    cx,
                    user,
                    target,
                    &mv,
                    tab.as_deref(),
                    own,
                    target_stages,
                    critical,
                    random,
                    aw,
                    logs,
                    &mut |index, s, delta| {
                        *announced.entry(s.to_owned()).or_insert(0) += delta;
                        stat.insert(
                            index,
                            StatChange {
                                is_player: !player_acts,
                                stat: s.to_owned(),
                                amount: delta,
                            },
                        );
                    },
                );
                if before.is_none()
                    && let (Some(status), Some(ability)) = (user.status, tab.as_deref())
                {
                    let index = logs.len() - 1;
                    let ab = cx.d.ability_name(ability, cx.lang);
                    let st = status.display(cx.lang);
                    logs[index] = cx.t(
                        "{targetName}의 {ability} 때문에\n{name|은/는} {status} 상태가 되었다!",
                        &[
                            ("targetName", &target_name),
                            ("ability", &ab),
                            ("name", &name),
                            ("status", &st),
                        ],
                    );
                    rec.status.insert(index, (player_acts, status));
                }
            }
            if is_multi && effectiveness > 0.0 && anim {
                let (p, o, ip, io, sp, so) = if player_acts {
                    (
                        &*user,
                        &*target,
                        before_user.hp,
                        before_target.hp,
                        before_user.battle_substitute,
                        before_target.battle_substitute,
                    )
                } else {
                    (
                        &*target,
                        &*user,
                        before_target.hp,
                        before_user.hp,
                        before_target.battle_substitute,
                        before_user.battle_substitute,
                    )
                };
                let message = match beat_up.get(hit_index as usize) {
                    Some(member) => cx.t("{name}의 공격!", &[("name", &member.name)]),
                    None => hit_name.clone(),
                };
                let mut s = Step::new(p, o, message).hp(Some(ip), Some(io));
                s.mv = Some(mv.clone());
                s.player_acts = player_acts;
                s.initial_player_substitute = sp;
                s.initial_opponent_substitute = so;
                hit_steps.push(s);
            }
            if returns {
                break;
            }
        }
        // Beat Up sets BATTLE_STATUS_MULTI_HIT_IGNORE_MESSAGE.
        if is_multi && multi != Some(MultiHit::BeatUp) && !hit_steps.is_empty() {
            if effectiveness > 1.0 {
                logs.push(cx.s("효과가 굉장했다!"));
            } else if effectiveness < 1.0 {
                logs.push(cx.s("효과가 별로인 듯하다…"));
            }
            logs.push(cx.t(
                "{count}번 맞았다!",
                &[("count", &hit_steps.len().to_string())],
            ));
        }
    }

    // Synchronize.
    if initial_user_status.is_none()
        && user.ability_id() == Some("synchronize")
        && let Some(status) = user
            .status
            .filter(|s| matches!(s, Status::Burn | Status::Poison | Status::Paralysis))
        && fx::can_inflict(cx, status, target, target.ability_id(), aw)
    {
        target.status = Some(status);
        rec.status.insert(logs.len(), (!player_acts, status));
        logs.push(cx.s("싱크로로 상태 이상이 옮겨졌다!"));
    }
    if initial_target_status.is_none()
        && target.ability_id() == Some("synchronize")
        && let Some(status) = target
            .status
            .filter(|s| matches!(s, Status::Burn | Status::Poison | Status::Paralysis))
        && fx::can_inflict(cx, status, user, user.ability_id(), aw)
    {
        user.status = Some(status);
        rec.status.insert(logs.len(), (player_acts, status));
        logs.push(cx.s("싱크로로 상태 이상이 옮겨졌다!"));
    }
    // Stat pages and move bookkeeping.
    if !forwarded {
        for own_side in [true, false] {
            let (before, after) = if own_side {
                (&initial_own_stages, &*own_stages)
            } else {
                (&initial_target_stages, &*target_stages)
            };
            for stat in STATS {
                let delta = after.d(stat)
                    - before.d(stat)
                    - if own_side {
                        0
                    } else {
                        announced_target.get(stat).copied().unwrap_or(0)
                    };
                if delta == 0 {
                    continue;
                }
                if executed
                    .as_ref()
                    .is_some_and(|m| m.damage_class == "status")
                {
                    anim = true;
                }
                let change = StatChange {
                    is_player: if own_side { player_acts } else { !player_acts },
                    stat: stat.to_owned(),
                    amount: delta,
                };
                let display = cx.name(if own_side { &*user } else { &*target });
                logs.push(change.message(cx, &display));
                rec.stat.insert(logs.len() - 1, change);
            }
        }
    }
    if let Some(m) = &executed {
        adv::finish(m, successful_hit, no_effect, own, random);
    }
    if let Some(i) = attempted {
        rec.anim.insert(i, anim);
        if !hit_steps.is_empty() {
            rec.hits.insert(i, hit_steps);
        }
    }
    // Held items.
    let damaging = executed
        .as_ref()
        .is_some_and(|m| m.damage_class != "status");
    if let Some((before, after)) = held::after_move(cx, user, own, dealt, damaging, logs) {
        rec.hp.insert(logs.len() - 1, (player_acts, before, after));
    }
    let (thp, uhp) = (target.hp, user.hp);
    if held::use_item(cx, target, other, Some(target_stages), logs) {
        rec.hp
            .insert(logs.len() - 1, (!player_acts, thp, target.hp));
    }
    if held::use_item(cx, user, own, Some(own_stages), logs) {
        rec.hp.insert(logs.len() - 1, (player_acts, uhp, user.hp));
    }
    if !is_choice(held::active(cx, user, own).as_deref()) {
        own.remove("choice-move");
    }
    if !is_choice(held::active(cx, target, other).as_deref()) {
        other.remove("choice-move");
    }
}

fn is_choice(item: Option<&str>) -> bool {
    matches!(item, Some("choice-band" | "choice-scarf" | "choice-specs"))
}

#[derive(Default, Clone, Copy)]
struct Tactical {
    damage: f64,
    control: f64,
}

impl Tactical {
    fn score(self, disruption: bool) -> f64 {
        self.damage + self.control * if disruption { 0.85 } else { 0.45 }
    }
}

/// `LocalCombat.planOpponent`: every opponent against the lead (twice the weight) and, in a gym or trainer
/// battle, against each other Pokémon of the party that can fight.
pub fn plan_opponent(
    cx: &Cx,
    battle: &mut BattleState,
    lead: &Fighter,
    party: &[Fighter],
    seed: u64,
) {
    let is_gym = battle.gym.is_some();
    let mut targets = vec![lead.clone()];
    if is_gym {
        targets.extend(
            party
                .iter()
                .filter(|p| p.id != lead.id && p.hp > 0)
                .cloned(),
        );
    }
    let mut opponents = vec![battle.wild.clone()];
    if let Some(gym) = &battle.gym {
        opponents.extend(gym.remaining.iter().cloned());
    }
    let (mut pressure, mut disruption) = (0.0, 0.0);
    for actor in &opponents {
        for target in &targets {
            let mut preview = BattleState::new(actor.clone(), String::new());
            enter(cx, target, &mut preview, false, &mut |_| {});
            let values: Vec<Tactical> = (0..actor.moves.len())
                .filter(|&i| actor.moves[i].pp > 0 && executable(cx, &actor.moves[i]))
                .map(|s| {
                    forecast(
                        cx,
                        s,
                        actor,
                        target,
                        &preview.oc,
                        &preview.pc,
                        &preview.os,
                        &preview.ps,
                        &battle.weather,
                        is_gym,
                    )
                })
                .collect();
            let weight = if target.id == lead.id { 2.0 } else { 1.0 };
            let best = |disrupt: bool| {
                values
                    .iter()
                    .map(|v| v.score(disrupt))
                    .fold(None, |m: Option<f64>, v| Some(m.map_or(v, |m| m.max(v))))
                    .unwrap_or(0.0)
            };
            let (best_pressure, best_disruption) = (best(false), best(true));
            pressure += 0f64.max(best_pressure) * weight;
            disruption += 0f64.max(best_disruption - best_pressure) * weight;
        }
    }
    let mut random = Random(seed ^ 0x3E7A_0B94_5C2D_816F);
    let chance = (100.0 * disruption / 0.01f64.max(pressure + disruption)) as i64;
    let disrupts = rnd(&mut random, 100) < chance;
    battle.strategy = Some(Strategy {
        disruption: disrupts,
        random_state: random.0,
        switch_cooldown: None,
    });
}

#[allow(clippy::too_many_arguments)]
fn choose_opponent_slot(
    cx: &Cx,
    battle: &mut BattleState,
    actor: &Fighter,
    target: &Fighter,
    slots: &[usize],
    own: &Conds,
    other: &Conds,
    own_stages: &Conds,
    other_stages: &Conds,
    random: &mut Random,
) -> Option<usize> {
    if battle.link.is_some() {
        // Nearby battle: forced actions as for the player, otherwise the accepter's received slot.
        match support::forced_action(actor, own) {
            Some(None) => return None,
            Some(Some(slot)) => return Some(slot),
            None => {}
        }
        let Some(super::link::Action::Move { slot }) = battle.link_choice else {
            return None;
        };
        return if slots.contains(&slot) {
            Some(slot)
        } else {
            slots.first().copied()
        };
    }
    let Some(mut strategy) = battle.strategy else {
        return own
            .get("locked-slot")
            .map(|s| s as usize)
            .or_else(|| (!slots.is_empty()).then(|| slots[random.next(slots.len())]));
    };
    match support::forced_action(actor, own) {
        Some(None) => return None,
        Some(Some(slot)) => return Some(slot),
        None => {}
    }
    if slots.len() <= 1 {
        return slots.first().copied();
    }
    let mut ranked: Vec<(usize, f64)> = slots
        .iter()
        .map(|&s| {
            (
                s,
                forecast(
                    cx,
                    s,
                    actor,
                    target,
                    own,
                    other,
                    own_stages,
                    other_stages,
                    &battle.weather,
                    battle.gym.is_some(),
                )
                .score(strategy.disruption),
            )
        })
        .collect();
    ranked.sort_by(|a, b| {
        if a.1 == b.1 {
            a.0.cmp(&b.0)
        } else {
            b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal)
        }
    });
    let best = ranked[0];
    let floor = if best.1 > 0.0 { best.1 * 0.85 } else { best.1 };
    let close: Vec<(usize, f64)> = ranked.into_iter().filter(|v| v.1 >= floor).collect();
    if close.len() <= 1 {
        return Some(best.0);
    }
    let mut tactical = Random(strategy.random_state);
    let draw = tactical.next(close.len() + 1);
    strategy.random_state = tactical.0;
    battle.strategy = Some(strategy);
    Some(close[draw.saturating_sub(1)].0)
}

/// `LocalCombat.opponentReplacementIndex` (spec 2026-12-12-trainer-replacement-after-faint): after a faint, the
/// reserve facing the player's Pokémon best, the weakness weighed first, then its own best matchup, remaining HP and
/// party order. None keeps party order: nearby battles, battles without the adaptive opponent, a fainted player, or
/// every reserve fainting on entry.
pub fn opponent_replacement_index(
    cx: &Cx,
    battle: &BattleState,
    player: &Fighter,
) -> Option<usize> {
    if battle.link.is_some() || battle.strategy.is_none() || player.hp <= 0 {
        return None;
    }
    best_reserve(reserve_matchups(cx, battle, player).1)
}

/// `LocalCombat.opponentSwitchIndex`: a nearby trainer's received switch, or the gym and trainer AI leaving a bad
/// matchup, at most once every three turns.
pub fn opponent_switch_index(cx: &Cx, battle: &mut BattleState, player: &Fighter) -> Option<usize> {
    if battle.link.is_some() {
        let Some(super::link::Action::SwitchTo { _0: id }) = &battle.link_choice else {
            return None;
        };
        return battle
            .gym
            .as_ref()?
            .remaining
            .iter()
            .position(|p| p.id.eq_ignore_ascii_case(id) && p.hp > 0);
    }
    battle.gym.as_ref()?;
    let strategy = battle.strategy.as_mut()?;
    if let Some(cooldown) = strategy.switch_cooldown.filter(|&c| c > 0) {
        strategy.switch_cooldown = Some(cooldown - 1);
        return None;
    }
    let own = &battle.oc;
    let (mut active, mut attacker) = (battle.wild.clone(), player.clone());
    active.ability = fx::copied_ability(cx, &battle.wild, own);
    attacker.ability = fx::copied_ability(cx, player, &battle.pc);
    if ["ingrain", "trap", "mean-look"].iter().any(|k| own.has(k))
        || fx::trapped(cx, &active, &attacker)
        || support::forced_action(&active, own).is_some()
    {
        return None;
    }
    let (active_risk, reserves) = reserve_matchups(cx, battle, player);
    if active_risk <= 1.0 {
        return None;
    }
    best_reserve(
        reserves
            .into_iter()
            .filter(|r| -r.risk < active_risk && r.offense > 0.0)
            .collect(),
    )
}

/// A reserve that survives entering: `risk` is the player's strongest type matchup negated (higher is safer),
/// `offense` its own strongest matchup against the player.
struct Matchup {
    index: usize,
    risk: f64,
    offense: f64,
    health: f64,
}

/// The first of equals wins: party order breaks the tie.
fn best_reserve(reserves: Vec<Matchup>) -> Option<usize> {
    let key = |m: &Matchup| (m.risk, m.offense, m.health);
    let mut best: Option<Matchup> = None;
    for reserve in reserves {
        if best.as_ref().is_none_or(|b| key(&reserve) > key(b)) {
            best = Some(reserve);
        }
    }
    best.map(|b| b.index)
}

/// `reserveMatchups`: the player's strongest type matchup against the active opponent, and each usable reserve's.
fn reserve_matchups(cx: &Cx, battle: &BattleState, player: &Fighter) -> (f64, Vec<Matchup>) {
    let Some(gym) = battle.gym.as_ref() else {
        return (0.0, Vec::new());
    };
    let (own, other) = (&battle.oc, &battle.pc);
    let mut attacker = player.clone();
    attacker.ability = fx::copied_ability(cx, player, other);
    let attack_types =
        |user: &Fighter, target: &Fighter, own: &Conds, other: &Conds| -> Vec<String> {
            user.moves
                .iter()
                .filter(|m| {
                    m.pp > 0
                        && m.power > 0
                        && executable(cx, m)
                        && !control::blocked(m, own, other, target)
                })
                .map(|m| m.kind.clone())
                .collect()
        };
    let strongest =
        |types: &[String], user: &Fighter, target: &Fighter, own: &Conds, other: &Conds| -> f64 {
            let ability = if user.ability_id() == Some("mold-breaker") {
                None
            } else {
                target.ability_id()
            };
            types
                .iter()
                .map(|t| {
                    if fx::absorbs(t, ability)
                        || (t == "ground" && fx::avoids_ground(cx, target, ability, other))
                        || (t == "fire" && ability == Some("flash-fire"))
                    {
                        0.0
                    } else {
                        fx::effectiveness(cx, t, user, target, own, other)
                    }
                })
                .fold(0.0, f64::max)
        };
    let mut active = battle.wild.clone();
    active.ability = fx::copied_ability(cx, &battle.wild, own);
    let threats = attack_types(&attacker, &active, other, own);
    let active_risk = strongest(&threats, &attacker, &active, other, own);
    let bench = control::after_switch(own);
    let mut reserves = Vec::new();
    for (index, reserve) in gym.remaining.iter().enumerate() {
        let (mut pet, mut conditions, mut logs) = (reserve.clone(), bench.clone(), Vec::new());
        if pet.hp <= 0 {
            continue;
        }
        control::enter(cx, &mut pet, &mut conditions, &mut logs);
        if pet.hp <= 0 {
            continue;
        }
        pet.ability = fx::copied_ability(cx, &pet, &conditions);
        let risk = -strongest(&threats, &attacker, &pet, other, &conditions);
        let moves = attack_types(&pet, &attacker, &conditions, other);
        let offense = strongest(&moves, &pet, &attacker, &conditions, other);
        let health = pet.hp as f64 / pet.max_hp().max(1) as f64;
        reserves.push(Matchup {
            index,
            risk,
            offense,
            health,
        });
    }
    (active_risk, reserves)
}

/// `forecast`: eight fixed samples of the move on copies; never touches the real battle's random state.
#[allow(clippy::too_many_arguments)]
fn forecast(
    cx: &Cx,
    slot: usize,
    actor: &Fighter,
    target: &Fighter,
    own: &Conds,
    other: &Conds,
    own_stages: &Conds,
    other_stages: &Conds,
    weather: &Option<Weather>,
    is_gym: bool,
) -> Tactical {
    let rule = cx.d.rule(actor.moves[slot].id);
    if rule.is_some_and(|r| r.handler == "escape") {
        return Tactical {
            damage: -1.0,
            control: 0.0,
        };
    }
    let aw = fx::weather_kind(weather, actor, target);
    let priority = rule.map_or(0, |r| r.priority);
    let actor_speed = speed(cx, actor, own_stages, own, aw.as_deref());
    let target_speed = speed(cx, target, other_stages, other, aw.as_deref());
    let faster = if own.has("trick-room") {
        actor_speed < target_speed
    } else {
        actor_speed > target_speed
    };
    if rule.is_some_and(|r| r.handler == "trick-room") {
        return Tactical {
            damage: 0.0,
            control: if actor_speed != target_speed && !faster {
                1.0
            } else {
                -1.0
            },
        };
    }
    let acts_first = priority > 0 || priority == 0 && faster;
    let mut result = Tactical::default();
    // Forecast text is thrown away: build it in the cheaper language-neutral way.
    for sample in 0..8u64 {
        let (mut user, mut defender) = (actor.clone(), target.clone());
        let (mut us, mut ds) = (own_stages.clone(), other_stages.clone());
        let (mut uc, mut dc) = (own.clone(), other.clone());
        let mut field = weather.clone();
        let mut notes = Vec::new();
        let mut sample_random = Random(sample.wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let mut simulate = |user: &mut Fighter,
                            defender: &mut Fighter,
                            us: &mut Conds,
                            ds: &mut Conds,
                            uc: &mut Conds,
                            dc: &mut Conds| {
            fx::prepare(uc);
            fx::prepare(dc);
            support::prepare_round(uc);
            support::prepare_round(dc);
            adv::prepare_round(uc, Some(&actor.moves[slot]));
            adv::prepare_round(dc, None);
            dc.remove("planned-slot");
            dc.remove("planned-move");
            dc.remove("planned-damaging");
            attack(
                cx,
                user,
                defender,
                Some(slot),
                us,
                ds,
                uc,
                dc,
                &mut field,
                &mut sample_random,
                &mut notes,
                &mut Rec::default(),
                false,
                !is_gym,
                None,
                0,
            );
        };
        simulate(&mut user, &mut defender, &mut us, &mut ds, &mut uc, &mut dc);
        let charges = !own.has("charging-slot") && uc.has("charging-slot");
        if charges {
            simulate(&mut user, &mut defender, &mut us, &mut ds, &mut uc, &mut dc);
        }
        let target_hp = 1.max(target.max_hp()) as f64;
        let self_hp = 1.max(actor.max_hp()) as f64;
        let damage = (target.hp - defender.hp) as f64 / target_hp;
        let self_change = (user.hp - actor.hp) as f64 / self_hp;
        let knock_out = if defender.hp == 0 {
            if acts_first { 1.1 } else { 0.8 }
        } else {
            0.0
        };
        let cost = if user.hp == 0 { 1.4 } else { 0.0 };
        result.damage +=
            (damage + knock_out + self_change.min(0.0) - cost) * if charges { 0.45 } else { 1.0 };
        let status =
            if defender.hp > 0 && defender.status != target.status && defender.status.is_some() {
                0.40
            } else {
                0.0
            };
        let volatile = if defender.hp > 0
            && (!other.has("confusion") && dc.has("confusion")
                || !other.has("leech-seed") && dc.has("leech-seed"))
        {
            0.20
        } else {
            0.0
        };
        let stage_gain: i64 = STATS
            .iter()
            .map(|s| us.d(s) - own_stages.d(s) - ds.d(s) + other_stages.d(s))
            .sum();
        let substitute_damage = 0.max(other.d("substitute-hp") - dc.d("substitute-hp"));
        let remaining = defender.hp as f64 / target_hp;
        let penalty = if user.status != actor.status && user.status.is_some() {
            0.25
        } else {
            0.0
        };
        result.control += (status + volatile + stage_gain as f64 * 0.08) * remaining
            + self_change.max(0.0)
            + substitute_damage as f64 / target_hp
            - penalty;
    }
    result
}

/// `pursuitBeforeSwitch`: the opponent picks its action once; Pursuit hits the Pokémon leaving the field, any other
/// choice waits as `preselected-slot` for the turn after the switch.
pub fn pursuit_before_switch(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    on_step: &mut dyn FnMut(Step),
) -> bool {
    let slots = opponent_slots(cx, &battle.wild, player, &battle.oc, &battle.pc);
    if slots.is_empty() {
        return false;
    }
    let mut random = Random(battle.random);
    let snapshot = battle.clone();
    let mut outgoing = snapshot.pc.clone();
    outgoing.set("switching-out", 1);
    let selected = choose_opponent_slot(
        cx,
        battle,
        &snapshot.wild,
        player,
        &slots,
        &snapshot.oc,
        &outgoing,
        &snapshot.os,
        &snapshot.ps,
        &mut random,
    );
    battle.random = random.0;
    let Some(sel) =
        selected.filter(|&s| battle.wild.moves.get(s).is_some_and(|m| m.id == Some(228)))
    else {
        battle
            .oc
            .put("preselected-slot", selected.map(|s| s as i64));
        return false;
    };
    battle.pc.set("switching-out", 1);
    battle.oc.set("preselected-slot", sel as i64);
    opponent_turn_with(cx, player, battle, on_step);
    battle.pc.remove("switching-out");
    true
}

/// `opponentTurn(selectedSlotOverride:finishesTurn: false)` for Pursuit.
fn opponent_turn_with(
    cx: &Cx,
    player: &mut Fighter,
    battle: &mut BattleState,
    on_step: &mut dyn FnMut(Step),
) {
    // The override travels as `preselected-slot`; the end of turn waits for the switch.
    opponent_turn_inner(cx, player, battle, true, false, false, false, on_step);
}
