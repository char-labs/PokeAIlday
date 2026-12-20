//! Nearby battles (macOS `LinkBattleEngine`, `LinkBattleDigest`; spec 2026-12-14-windows-trade-and-link-battle).
//!
//! Both apps run the same battle from the same seed and choices and compare `digest` every turn: the SHA-256 of
//! the battle written as the macOS app writes it (`JSONEncoder` with sorted keys). So this module also writes this
//! app's battle state in macOS `GamePokemon` / `BattleState` JSON, byte for byte.

use super::fighter::{BAbility, BMove, ExperienceCarry, Fighter, Sex, Stats, Status, TempForm};
use super::game::{BattleState, Trainer};
use super::{Conds, Data};
use crate::l10n::Language;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};

/// `LinkBattleContext`: both apps hold the same value.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Context {
    #[serde(rename = "battleID")]
    pub battle_id: String,
    pub requester: String,
    pub accepter: String,
    /// "single" or "flat".
    pub rule: String,
    /// "three", "six" or "free".
    pub size: String,
}

/// `LinkBattleContext.gymID`, `rulesVersion`.
pub const GYM_ID: &str = "link-battle";
pub const RULES_VERSION: &str = "link-battle-v1";

/// `BattleLinkAction`, as the wire writes it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Action {
    Move { slot: usize },
    SwitchTo { _0: String },
    Replacement { _0: String },
}

impl Action {
    pub fn replacement(&self) -> Option<&str> {
        match self {
            Action::Replacement { _0 } => Some(_0),
            _ => None,
        }
    }
}

/// `LinkBattleSide`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Side {
    Requester,
    Accepter,
}

// MARK: - macOS JSON

fn sex_raw(s: Sex) -> &'static str {
    match s {
        Sex::Male => "male",
        Sex::Female => "female",
        Sex::Genderless => "genderless",
    }
}

fn sex_from(v: &Value) -> Option<Sex> {
    Some(match v.as_str()? {
        "male" => Sex::Male,
        "female" => Sex::Female,
        "genderless" => Sex::Genderless,
        _ => return None,
    })
}

/// `GameMove` after `applyLocalSupport`; Struggle and other unnumbered moves keep only the plain fields.
fn move_json(d: &Data, m: &BMove) -> Value {
    let mut o = Map::new();
    o.insert("name".into(), json!(m.name));
    o.insert("power".into(), json!(m.power));
    o.insert("pp".into(), json!(m.pp));
    o.insert("maxPP".into(), json!(m.max_pp));
    let base =
        m.id.and_then(|id| d.callable(id))
            .map_or(m.max_pp, |c| c.pp);
    o.insert("basePP".into(), json!(base));
    let step = (base / 5).max(1);
    o.insert(
        "ppUps".into(),
        json!(((m.max_pp - base) / step).clamp(0, 3)),
    );
    if let Some(id) = m.id {
        o.insert("moveId".into(), json!(id));
        o.insert(
            "displayName".into(),
            json!(d.move_name(Some(id), &m.name, Language::Korean)),
        );
        o.insert("supported".into(), json!(true));
    }
    if !m.kind.is_empty() {
        o.insert("type".into(), json!(m.kind));
    }
    if !m.damage_class.is_empty() {
        o.insert("damageClass".into(), json!(m.damage_class));
    }
    Value::Object(o)
}

fn move_from(v: &Value) -> BMove {
    BMove {
        id: v["moveId"].as_i64(),
        name: v["name"].as_str().unwrap_or_default().to_owned(),
        power: v["power"].as_i64().unwrap_or(0),
        pp: v["pp"].as_i64().unwrap_or(0),
        max_pp: v["maxPP"].as_i64().unwrap_or(0),
        kind: v["type"].as_str().unwrap_or_default().to_owned(),
        damage_class: v["damageClass"].as_str().unwrap_or_default().to_owned(),
    }
}

fn stats_json(s: &Stats) -> Value {
    json!({"catalogVersion": "local-v1", "dexNumber": s.dex, "ivs": s.ivs, "nature": s.nature,
           "values": s.values, "captureRate": s.capture_rate})
}

fn stats_from(v: &Value) -> Option<Stats> {
    let six = |v: &Value| -> Option<[i64; 6]> {
        let a: Vec<i64> = v.as_array()?.iter().filter_map(Value::as_i64).collect();
        a.try_into().ok()
    };
    Some(Stats {
        dex: u32::try_from(v["dexNumber"].as_i64()?).ok()?,
        ivs: six(&v["ivs"])?,
        nature: v["nature"].as_str()?.to_owned(),
        values: six(&v["values"])?,
        capture_rate: v["captureRate"].as_i64().unwrap_or(0),
    })
}

fn ability_json(d: &Data, a: &BAbility, dex: u32) -> Value {
    json!({"abilityId": a.id, "catalogVersion": "local-abilities-v1", "dexNumber": dex,
           "displayName": d.ability_name(&a.identifier, Language::Korean), "identifier": a.identifier,
           "slot": a.slot, "supported": true})
}

fn ability_from(v: &Value) -> Option<BAbility> {
    Some(BAbility {
        id: v["abilityId"].as_i64()?,
        identifier: v["identifier"].as_str()?.to_owned(),
        slot: v["slot"].as_i64().unwrap_or(1),
    })
}

/// The species' own number: a transformed Pokémon keeps it on its abilities.
fn dex_of(d: &Data, f: &Fighter) -> u32 {
    d.dex(&f.species)
        .or_else(|| f.stats.as_ref().map(|s| s.dex))
        .unwrap_or(0)
}

/// A battle Pokémon as macOS `GamePokemon` encodes it.
pub fn pokemon_json(d: &Data, f: &Fighter) -> Value {
    let dex = dex_of(d, f);
    let mut progression = Map::new();
    progression.insert(
        "profile".into(),
        json!({"experience": f.experience, "level": f.level, "speciesName": f.species}),
    );
    progression.insert("learnedMoves".into(), json!([]));
    progression.insert("processedTokenCount".into(), json!(0));
    progression.insert("queuedLevelUps".into(), json!([]));
    progression.insert("suppressesEvolutionForCurrentBatch".into(), json!(false));
    progression.extend(f.progression_rest.clone().unwrap_or_default());
    if let Some(c) = &f.experience_carry {
        progression.insert(
            "battleExperienceProgress".into(),
            json!({"snapshotNormalizedExperience": c.snapshot, "level": c.level,
                   "rawWithinLevel": c.raw_within_level, "growthRate": c.growth_rate, "levelSpan": c.level_span}),
        );
    }
    let mut o = Map::new();
    o.insert("id".into(), json!(f.id.to_uppercase()));
    o.insert("hp".into(), json!(f.hp));
    o.insert(
        "moves".into(),
        Value::Array(f.moves.iter().map(|m| move_json(d, m)).collect()),
    );
    o.insert("progression".into(), Value::Object(progression));
    let mut put = |key: &str, value: Option<Value>| {
        if let Some(v) = value {
            o.insert(key.into(), v);
        }
    };
    put("nickname", f.nickname.as_ref().map(|n| json!(n)));
    put("status", f.status.map(|s| json!(s.raw())));
    put("serverStats", f.stats.as_ref().map(stats_json));
    put(
        "ability",
        f.ability.as_ref().map(|a| ability_json(d, a, dex)),
    );
    put("heldItem", f.held_item.as_ref().map(|h| json!(h)));
    put(
        "knockedOffItem",
        f.knocked_off_item.as_ref().map(|h| json!(h)),
    );
    put("effortValues", f.effort_values.map(|e| json!(e)));
    put("shiny", f.shiny.then_some(json!(true)));
    put("captureBall", f.capture_ball.as_ref().map(|b| json!(b)));
    put("unownForm", f.unown_form.as_ref().map(|u| json!(u)));
    put(
        "learning",
        f.learning.as_ref().map(|(processed, pending)| {
            json!({"catalogVersion": "hgss-local-v1", "level": f.level, "species": d.dex(&f.species).unwrap_or(dex),
                   "processed": processed,
                   "pending": pending.iter().filter_map(|&id| d.callable(id)).map(|m| move_json(d, m)).collect::<Vec<_>>()})
        }),
    );
    put("battleSubstitute", f.battle_substitute.map(|b| json!(b)));
    put("battleVanished", f.battle_vanished.map(|b| json!(b)));
    put("battleTypes", f.battle_types.as_ref().map(|t| json!(t)));
    put(
        "battleSpeciesName",
        f.battle_species.as_ref().map(|s| json!(s)),
    );
    put("battleGender", f.battle_gender.map(|g| json!(sex_raw(g))));
    put(
        "temporaryBattleForm",
        f.temporary_form.as_ref().map(|t| {
            let mut form = Map::new();
            form.insert(
                "moves".into(),
                Value::Array(t.moves.iter().map(|m| move_json(d, m)).collect()),
            );
            form.insert("restoresAllMovePP".into(), json!(t.restores_all_move_pp));
            if let Some(s) = &t.stats {
                form.insert("stats".into(), stats_json(s));
            }
            if let Some(a) = &t.ability {
                form.insert("ability".into(), ability_json(d, a, dex));
            }
            if let Some(types) = &t.types {
                form.insert("types".into(), json!(types));
            }
            if let Some(s) = &t.species {
                form.insert("speciesName".into(), json!(s));
            }
            if let Some(g) = t.gender {
                form.insert("appearanceGender".into(), json!(sex_raw(g)));
            }
            Value::Object(form)
        }),
    );
    Value::Object(o)
}

/// A macOS `GamePokemon` as a battle Pokémon. Checks nothing: the party comes through `legality` first.
pub fn pokemon_from(d: &Data, v: &Value) -> Option<Fighter> {
    let profile = &v["progression"]["profile"];
    let species = profile["speciesName"].as_str()?;
    let level = profile["level"].as_i64()?;
    let mut f = Fighter::new(d, species, level, v["id"].as_str()?.to_owned());
    f.experience = profile["experience"].as_i64().unwrap_or(level * 100);
    f.hp = v["hp"].as_i64()?;
    f.moves = v["moves"].as_array()?.iter().map(move_from).collect();
    f.status = v["status"].as_str().and_then(Status::from_raw);
    f.stats = stats_from(&v["serverStats"]);
    f.ability = ability_from(&v["ability"]);
    f.nickname = v["nickname"].as_str().map(str::to_owned);
    f.held_item = v["heldItem"].as_str().map(str::to_owned);
    f.knocked_off_item = v["knockedOffItem"].as_str().map(str::to_owned);
    f.effort_values = v["effortValues"].as_array().and_then(|a| {
        let a: Vec<i64> = a.iter().filter_map(Value::as_i64).collect();
        a.try_into().ok()
    });
    f.shiny = v["shiny"].as_bool().unwrap_or(false);
    f.capture_ball = v["captureBall"].as_str().map(str::to_owned);
    f.unown_form = v["unownForm"].as_str().map(str::to_owned);
    f.learning = v["learning"].as_object().map(|l| {
        let ids = |key: &str, moves: bool| -> Vec<i64> {
            l.get(key)
                .and_then(Value::as_array)
                .map(|a| {
                    a.iter()
                        .filter_map(|x| {
                            if moves {
                                x["moveId"].as_i64()
                            } else {
                                x.as_i64()
                            }
                        })
                        .collect()
                })
                .unwrap_or_default()
        };
        (ids("processed", false), ids("pending", true))
    });
    f.progression_rest = v["progression"].as_object().map(|p| {
        let mut rest = p.clone();
        rest.remove("profile");
        rest.remove("battleExperienceProgress");
        rest
    });
    let carry = &v["progression"]["battleExperienceProgress"];
    f.experience_carry = carry.is_object().then(|| ExperienceCarry {
        snapshot: carry["snapshotNormalizedExperience"].as_i64().unwrap_or(0),
        level: carry["level"].as_i64().unwrap_or(0),
        raw_within_level: carry["rawWithinLevel"].as_i64().unwrap_or(0),
        growth_rate: carry["growthRate"].as_str().unwrap_or_default().to_owned(),
        level_span: carry["levelSpan"].as_i64().unwrap_or(0),
    });
    f.battle_substitute = v["battleSubstitute"].as_bool();
    f.battle_vanished = v["battleVanished"].as_bool();
    f.battle_types = v["battleTypes"].as_array().map(|a| {
        a.iter()
            .filter_map(|t| t.as_str().map(str::to_owned))
            .collect()
    });
    f.battle_species = v["battleSpeciesName"].as_str().map(str::to_owned);
    f.battle_gender = sex_from(&v["battleGender"]);
    let form = &v["temporaryBattleForm"];
    f.temporary_form = form.is_object().then(|| {
        Box::new(TempForm {
            stats: stats_from(&form["stats"]),
            moves: form["moves"]
                .as_array()
                .map(|a| a.iter().map(move_from).collect())
                .unwrap_or_default(),
            ability: ability_from(&form["ability"]),
            types: form["types"].as_array().map(|a| {
                a.iter()
                    .filter_map(|t| t.as_str().map(str::to_owned))
                    .collect()
            }),
            species: form["speciesName"].as_str().map(str::to_owned),
            gender: sex_from(&form["appearanceGender"]),
            restores_all_move_pp: form["restoresAllMovePP"].as_bool().unwrap_or(false),
        })
    });
    Some(f)
}

fn conds(c: &Conds) -> Value {
    json!(c.0)
}

fn sorted_ids(ids: &[String]) -> Value {
    let mut v: Vec<String> = ids.iter().map(|i| i.to_uppercase()).collect();
    v.sort();
    v.dedup();
    json!(v)
}

/// `LinkBattleDigest`'s snapshot: the party, the lead and the battle without its log, sets sorted.
pub fn snapshot(d: &Data, t: &Trainer) -> String {
    let mut o = Map::new();
    o.insert(
        "party".into(),
        Value::Array(t.party.iter().map(|f| pokemon_json(d, f)).collect()),
    );
    if !t.active.is_empty() {
        o.insert("activeID".into(), json!(t.active.to_uppercase()));
    }
    if let Some(b) = &t.battle {
        o.insert("battle".into(), battle_json(d, b));
        o.insert("participantIDs".into(), sorted_ids(&b.participants));
        if !b.awarded.is_empty() {
            o.insert("awardedOpponentIDs".into(), sorted_ids(&b.awarded));
        }
        if let Some(by) = &b.participants_by_opponent {
            let mut rows: Vec<Value> = by
                .iter()
                .map(|(id, ids)| json!({"id": id.to_uppercase(), "value": sorted_ids(ids)}))
                .collect();
            rows.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
            o.insert("participantsByOpponent".into(), Value::Array(rows));
        }
    }
    Value::Object(o).to_string()
}

fn battle_json(d: &Data, b: &BattleState) -> Value {
    let mut o = Map::new();
    o.insert("wild".into(), pokemon_json(d, &b.wild));
    o.insert("log".into(), json!(""));
    o.insert("captureAttempts".into(), json!(b.capture_attempts));
    o.insert("localRandomState".into(), json!(b.random));
    o.insert("rulesVersion".into(), json!("local-battle-v1"));
    o.insert("playerStages".into(), conds(&b.ps));
    o.insert("opponentStages".into(), conds(&b.os));
    o.insert("playerConditions".into(), conds(&b.pc));
    o.insert("opponentConditions".into(), conds(&b.oc));
    if let Some(w) = &b.weather {
        let mut weather = json!({"kind": w.kind, "remainingTurns": w.remaining_turns});
        if w.permanent {
            weather["permanent"] = json!(true);
        }
        o.insert("weather".into(), weather);
    }
    if let Some(s) = &b.strategy {
        o.insert("opponentPolicy".into(), json!("local-adaptive-v1"));
        let mut strategy = json!({"style": if s.disruption { "disruption" } else { "pressure" },
                                  "randomState": s.random_state});
        if let Some(c) = s.switch_cooldown {
            strategy["switchCooldown"] = json!(c);
        }
        o.insert("opponentStrategy".into(), strategy);
    }
    if let Some(p) = &b.pending_player_switch {
        o.insert("pendingPlayerSwitch".into(), json!(p));
    }
    if let Some(p) = &b.pending_opponent_switch {
        o.insert("pendingOpponentSwitch".into(), json!(p));
    }
    if let Some(link) = &b.link {
        o.insert(
            "link".into(),
            serde_json::to_value(link).unwrap_or(Value::Null),
        );
    }
    if let Some(g) = &b.gym {
        let mut gym = Map::new();
        gym.insert(
            "gymId".into(),
            json!(if b.link.is_some() {
                GYM_ID.to_owned()
            } else {
                g.id()
            }),
        );
        gym.insert(
            "rulesVersion".into(),
            json!(if b.link.is_some() {
                RULES_VERSION
            } else {
                "kanto-gym-v1"
            }),
        );
        gym.insert(
            "remainingOpponents".into(),
            Value::Array(g.remaining.iter().map(|f| pokemon_json(d, f)).collect()),
        );
        gym.insert("opponentCount".into(), json!(g.count));
        gym.insert("awaitingSwitch".into(), json!(g.awaiting_switch));
        o.insert("gym".into(), Value::Object(gym));
    }
    Value::Object(o)
}

/// SHA-256 of the snapshot, as lowercase hex (`LinkBattleDigest.make`).
pub fn digest(d: &Data, t: &Trainer) -> String {
    sha256(snapshot(d, t).as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

/// FIPS 180-4 SHA-256; a few lines instead of a crypto dependency for one comparison hash.
pub fn sha256(data: &[u8]) -> [u8; 32] {
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
        0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
        0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
        0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
        0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
        0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
        0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2,
    ];
    let mut h: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];
    let mut message = data.to_vec();
    message.push(0x80);
    while message.len() % 64 != 56 {
        message.push(0);
    }
    message.extend_from_slice(&((data.len() as u64) * 8).to_be_bytes());
    for block in message.chunks(64) {
        let mut w = [0u32; 64];
        for (i, word) in block.chunks(4).enumerate() {
            w[i] = u32::from_be_bytes([word[0], word[1], word[2], word[3]]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let mut v = h;
        for i in 0..64 {
            let s1 = v[4].rotate_right(6) ^ v[4].rotate_right(11) ^ v[4].rotate_right(25);
            let ch = (v[4] & v[5]) ^ (!v[4] & v[6]);
            let t1 = v[7]
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = v[0].rotate_right(2) ^ v[0].rotate_right(13) ^ v[0].rotate_right(22);
            let maj = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]);
            let t2 = s0.wrapping_add(maj);
            v = [
                t1.wrapping_add(t2),
                v[0],
                v[1],
                v[2],
                v[3].wrapping_add(t1),
                v[4],
                v[5],
                v[6],
            ];
        }
        for (a, b) in h.iter_mut().zip(v) {
            *a = a.wrapping_add(b);
        }
    }
    let mut out = [0u8; 32];
    for (i, word) in h.iter().enumerate() {
        out[i * 4..i * 4 + 4].copy_from_slice(&word.to_be_bytes());
    }
    out
}

// MARK: - Engine

/// macOS `LinkBattleEngine`: the battle on a scratch `Trainer` that is never saved. Both apps lay it out the same
/// way (the requester is always the player side) so the same seed and choices give the same `digest`.
#[derive(Clone, Debug)]
pub struct Engine {
    pub game: Trainer,
    pub viewer: Side,
    /// The opening steps (entry abilities such as Intimidate).
    pub start_steps: Vec<super::Step>,
    /// The turn being chosen, from 1, and the choice's number within it.
    pub turn: u64,
    pub step: u64,
    opponent_name: String,
    chosen: Vec<(Side, Action)>,
    /// The accepter's party order, and the last state of a fainted Pokémon (a send-out drops it from the battle).
    accepter_party: Vec<Fighter>,
    fallen: std::collections::BTreeMap<String, Fighter>,
}

/// `TrainerGame.linkBattlePoints`: 3 + survivors (up to 3) + one per 5 levels the foe's average is above this
/// party's (0…3). 3…9 BP.
pub fn battle_points(survivors: usize, own: &[i64], foe: &[i64]) -> i64 {
    let average = |l: &[i64]| {
        if l.is_empty() {
            0.0
        } else {
            l.iter().sum::<i64>() as f64 / l.len() as f64
        }
    };
    let gap = ((average(foe) - average(own)) / 5.0).floor() as i64;
    3 + (survivors as i64).min(3) + gap.clamp(0, 3)
}

/// The engine's text side: the accepter's app reads the requester's side as the foe.
fn view<'a>(cx: &super::Cx<'a>, viewer: Side, foe: Option<&'a str>) -> super::Cx<'a> {
    super::Cx {
        d: cx.d,
        lang: cx.lang,
        link: true,
        mirrored: viewer == Side::Accepter,
        foe,
    }
}

impl Engine {
    /// `seed` is the requester's half XOR the accepter's half.
    pub fn new(
        cx: &super::Cx,
        context: Context,
        requester: Vec<Fighter>,
        accepter: Vec<Fighter>,
        seed: u64,
        viewer: Side,
        opponent_name: &str,
    ) -> Engine {
        let mut game = Trainer::new(requester.clone());
        let foe = if viewer == Side::Requester {
            accepter.first()
        } else {
            requester.first()
        };
        let log = foe.map_or_else(String::new, |f| {
            cx.t(
                "{name|이/가} {pokemon|을/를} 내보냈다!",
                &[("name", opponent_name), ("pokemon", &cx.name(f))],
            )
        });
        let mut steps = Vec::new();
        game.begin_link(
            &view(cx, viewer, None),
            context,
            accepter.clone(),
            seed,
            log,
            &mut |s| steps.push(s),
        );
        if viewer == Side::Accepter {
            steps = steps.iter().map(super::Step::mirrored).collect();
        }
        Engine {
            game,
            viewer,
            start_steps: steps,
            turn: 1,
            step: 0,
            opponent_name: opponent_name.to_owned(),
            chosen: Vec::new(),
            accepter_party: accepter,
            fallen: Default::default(),
        }
    }

    /// The battle as the viewer's screen shows it; never fed back into the engine. The accepter sees its own party
    /// (in its order) as the player side and the requester's active Pokémon and bench as the foe.
    pub fn viewer_game(&self) -> Trainer {
        let Some(mut battle) = self.game.battle.clone() else {
            return self.game.clone();
        };
        if self.viewer == Side::Requester {
            return self.game.clone();
        }
        let mut shown = self.game.clone();
        let bench = battle
            .gym
            .as_ref()
            .map(|g| g.remaining.clone())
            .unwrap_or_default();
        shown.party = self
            .accepter_party
            .iter()
            .map(|o| {
                std::iter::once(&battle.wild)
                    .chain(&bench)
                    .find(|p| p.id == o.id)
                    .or_else(|| self.fallen.get(&o.id))
                    .unwrap_or(o)
                    .clone()
            })
            .collect();
        shown.active = battle.wild.id.clone();
        let requester_chooses = Self::mid_turn(&battle).contains(&Side::Requester);
        if let Some(active) = self.game.active() {
            battle.wild = active.clone();
        }
        if let Some(g) = battle.gym.as_mut() {
            g.remaining = self
                .game
                .party
                .iter()
                .filter(|p| p.id != self.game.active && p.hp > 0)
                .cloned()
                .collect();
            g.awaiting_switch = false;
        }
        std::mem::swap(&mut battle.ps, &mut battle.os);
        std::mem::swap(&mut battle.pc, &mut battle.oc);
        let accepter_choice = battle.pending_opponent_switch.take();
        battle.pending_opponent_switch = requester_chooses.then(|| {
            battle
                .pending_player_switch
                .clone()
                .unwrap_or_else(|| "faint".into())
        });
        battle.pending_player_switch = accepter_choice;
        shown.battle = Some(battle);
        shown
    }

    /// BP the viewer earns if it won; levels do not change in a nearby battle.
    pub fn viewer_battle_points(&self) -> i64 {
        let Some(battle) = self.game.battle.as_ref() else {
            return 0;
        };
        let requester: Vec<i64> = self.game.party.iter().map(|p| p.level).collect();
        let accepter: Vec<i64> = self.accepter_party.iter().map(|p| p.level).collect();
        let requester_left = self.game.party.iter().filter(|p| p.hp > 0).count();
        let accepter_left = std::iter::once(&battle.wild)
            .chain(battle.gym.iter().flat_map(|g| &g.remaining))
            .filter(|p| p.hp > 0)
            .count();
        match self.viewer {
            Side::Requester => battle_points(requester_left, &requester, &accepter),
            Side::Accepter => battle_points(accepter_left, &accepter, &requester),
        }
    }

    pub fn digest(&self, d: &Data) -> String {
        digest(d, &self.game)
    }

    /// The requester's result; nil while the battle goes on.
    pub fn outcome(&self) -> Option<&'static str> {
        let battle = self.game.battle.as_ref()?;
        let requester = self.game.party.iter().any(|p| p.hp > 0);
        let accepter = battle.wild.hp > 0
            || battle
                .gym
                .as_ref()
                .is_some_and(|g| g.remaining.iter().any(|p| p.hp > 0));
        match (requester, accepter) {
            (true, true) => None,
            (true, false) => Some("win"),
            (false, true) => Some("loss"),
            (false, false) => Some("draw"),
        }
    }

    fn mid_turn(battle: &BattleState) -> Vec<Side> {
        let mut sides = Vec::new();
        if battle.pending_player_switch.is_some()
            || battle.gym.as_ref().is_some_and(|g| g.awaiting_switch)
        {
            sides.push(Side::Requester);
        }
        if battle.pending_opponent_switch.is_some() {
            sides.push(Side::Accepter);
        }
        sides
    }

    /// A mid-turn choice (a replacement) is awaited.
    pub fn is_mid_turn(&self) -> bool {
        self.game
            .battle
            .as_ref()
            .is_some_and(|b| !Self::mid_turn(b).is_empty())
    }

    /// Who still has to choose: both at the start of a turn, only the paused side(s) mid-turn.
    pub fn awaiting(&self) -> Vec<Side> {
        let Some(battle) = self.game.battle.as_ref() else {
            return Vec::new();
        };
        if self.outcome().is_some() {
            return Vec::new();
        }
        let paused = Self::mid_turn(battle);
        let needed = if paused.is_empty() {
            vec![Side::Requester, Side::Accepter]
        } else {
            paused
        };
        needed
            .into_iter()
            .filter(|s| !self.chosen.iter().any(|(c, _)| c == s))
            .collect()
    }

    /// Records one side's choice; the steps once every awaited choice is in. An invalid action changes nothing.
    pub fn apply(
        &mut self,
        cx: &super::Cx,
        action: Action,
        side: Side,
    ) -> Option<Vec<super::Step>> {
        if !self.awaiting().contains(&side) {
            return None;
        }
        let battle = self.game.battle.clone()?;
        if !self.is_valid(cx, &action, side, &battle) {
            return None;
        }
        self.chosen.push((side, action));
        if !self.awaiting().is_empty() {
            return None;
        }
        let actions = std::mem::take(&mut self.chosen);
        let mid_turn = !Self::mid_turn(&battle).is_empty();
        let mut steps = Vec::new();
        self.fallen
            .insert(battle.wild.id.clone(), battle.wild.clone());
        let name = self.opponent_name.clone();
        let cx = &view(cx, self.viewer, (!name.is_empty()).then_some(name.as_str()));
        self.resolve(cx, &actions, mid_turn, &mut |s| steps.push(s));
        if self.viewer == Side::Accepter {
            steps = steps.iter().map(super::Step::mirrored).collect();
        }
        match self.game.battle.as_ref() {
            Some(next) if self.outcome().is_none() && Self::mid_turn(next).is_empty() => {
                self.turn += 1;
                self.step = 0;
            }
            _ => self.step += 1,
        }
        Some(steps)
    }

    fn is_valid(&self, cx: &super::Cx, action: &Action, side: Side, battle: &BattleState) -> bool {
        let mid_turn = !Self::mid_turn(battle).is_empty();
        let player = side == Side::Requester;
        let (own, other) = if player {
            (&battle.pc, &battle.oc)
        } else {
            (&battle.oc, &battle.pc)
        };
        let (Some(active), Some(foe)) = (
            if player {
                self.game.active().cloned()
            } else {
                Some(battle.wild.clone())
            },
            if player {
                Some(battle.wild.clone())
            } else {
                self.game.active().cloned()
            },
        ) else {
            return false;
        };
        let bench: Vec<&Fighter> = if player {
            self.game
                .party
                .iter()
                .filter(|p| p.id != active.id)
                .collect()
        } else {
            battle
                .gym
                .as_ref()
                .map(|g| g.remaining.iter().collect())
                .unwrap_or_default()
        };
        match action {
            Action::Move { slot } => {
                if mid_turn || active.hp <= 0 || *slot >= active.moves.len() {
                    return false;
                }
                if super::support::forced_action(&active, own).is_some() {
                    return true;
                }
                let available: Vec<usize> = (0..active.moves.len())
                    .filter(|&i| {
                        let m = &active.moves[i];
                        m.pp > 0
                            && !super::support::control::blocked(m, own, other, &foe)
                            && super::combat::executable(cx, m)
                    })
                    .collect();
                available.is_empty() || available.contains(slot)
            }
            Action::SwitchTo { _0: id } => {
                if mid_turn
                    || !bench
                        .iter()
                        .any(|p| p.id.eq_ignore_ascii_case(id) && p.hp > 0)
                {
                    return false;
                }
                !["ingrain", "trap", "mean-look"].iter().any(|k| own.has(k))
                    && !super::effects::trapped(cx, &active, &foe)
            }
            Action::Replacement { _0: id } => {
                mid_turn
                    && bench
                        .iter()
                        .any(|p| p.id.eq_ignore_ascii_case(id) && p.hp > 0)
            }
        }
    }

    /// One draw from `LocalBattleRandom(state: seed ^ turn ^ step << 32)`; the commands take no seed here.
    fn resolve(
        &mut self,
        cx: &super::Cx,
        actions: &[(Side, Action)],
        mid_turn: bool,
        on_step: super::game::OnStep,
    ) {
        let get = |side: Side| {
            actions
                .iter()
                .find(|(s, _)| *s == side)
                .map(|(_, a)| a.clone())
        };
        let now = 0;
        if mid_turn {
            if let Some(id) = get(Side::Accepter).as_ref().and_then(Action::replacement) {
                self.game.choose_link_opponent(cx, id, now, on_step);
            }
            if let Some(id) = get(Side::Requester).as_ref().and_then(Action::replacement) {
                let id = self.find_party_id(id);
                self.game.switch_to(cx, &id, now, on_step);
            }
        } else {
            if let Some(b) = self.game.battle.as_mut() {
                b.link_choice = get(Side::Accepter);
            }
            match get(Side::Requester) {
                Some(Action::Move { slot }) => self.game.strike(cx, slot, now, on_step),
                Some(Action::SwitchTo { _0: id }) => {
                    let id = self.find_party_id(&id);
                    self.game.switch_to(cx, &id, now, on_step)
                }
                _ => {}
            }
        }
        if let Some(b) = self.game.battle.as_mut() {
            b.link_choice = None;
        }
    }

    fn find_party_id(&self, id: &str) -> String {
        self.game
            .party
            .iter()
            .find(|p| p.id.eq_ignore_ascii_case(id))
            .map_or_else(|| id.to_owned(), |p| p.id.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::Cx;

    #[test]
    fn sha256_matches_the_known_answers() {
        let hex = |d: &[u8]| {
            sha256(d)
                .iter()
                .map(|b| format!("{b:02x}"))
                .collect::<String>()
        };
        assert_eq!(
            hex(b""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert_eq!(
            hex(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert_eq!(
            hex(&[b'a'; 1000]),
            "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3"
        );
    }

    /// A real Mac Pokémon keeps its token progress; macOS hashes it, so dropping it voided the 2026-12-14 VM battle.
    #[test]
    fn progression_fields_survive_the_snapshot() {
        let data = Data::load();
        let v = json!({"id": "ACB1896E-07B4-46EA-91CE-8E17C7E4FEB3", "hp": 33, "moves": [],
            "progression": {"profile": {"experience": 1139, "level": 11, "speciesName": "Charmeleon"},
                "remainingTokens": 4704, "processedTokenCount": 7, "learnedMoves": ["Ember"],
                "queuedLevelUps": [], "suppressesEvolutionForCurrentBatch": false}});
        let f = pokemon_from(&data, &v).expect("fighter");
        let p = &pokemon_json(&data, &f)["progression"];
        assert_eq!(p["remainingTokens"], json!(4704));
        assert_eq!(p["processedTokenCount"], json!(7));
        assert_eq!(p["learnedMoves"], json!(["Ember"]));
    }

    fn paths(a: &Value, b: &Value, at: String, out: &mut Vec<String>) {
        match (a, b) {
            (Value::Object(x), Value::Object(y)) => {
                let keys: std::collections::BTreeSet<&String> = x.keys().chain(y.keys()).collect();
                for k in keys {
                    paths(
                        x.get(k).unwrap_or(&Value::Null),
                        y.get(k).unwrap_or(&Value::Null),
                        format!("{at}.{k}"),
                        out,
                    );
                }
            }
            (Value::Array(x), Value::Array(y)) if x.len() == y.len() => {
                for (i, (p, q)) in x.iter().zip(y).enumerate() {
                    paths(p, q, format!("{at}[{i}]"), out);
                }
            }
            _ if a != b => out.push(format!("{at}: ours {a} macOS {b}")),
            _ => {}
        }
    }

    fn first_difference(ours: &str, theirs: &str) -> String {
        if let (Ok(a), Ok(b)) = (
            serde_json::from_str::<Value>(ours),
            serde_json::from_str::<Value>(theirs),
        ) {
            let mut out = Vec::new();
            paths(&a, &b, String::new(), &mut out);
            if !out.is_empty() {
                return out
                    .iter()
                    .take(12)
                    .map(|l| l.chars().take(300).collect::<String>())
                    .collect::<Vec<_>>()
                    .join("\n  ");
            }
        }
        let at = ours
            .bytes()
            .zip(theirs.bytes())
            .position(|(a, b)| a != b)
            .unwrap_or(ours.len().min(theirs.len()));
        let from = at.saturating_sub(160);
        let clip = |s: &str| {
            s.get(from..(at + 120).min(s.len()))
                .unwrap_or("")
                .to_owned()
        };
        format!(
            "at byte {at}\n  macOS: …{}\n  ours:  …{}",
            clip(theirs),
            clip(ours)
        )
    }

    /// macOS `CrossPlatformFixtureTests.linkBattles`: the same parties, seed and choices give the same digest
    /// after every resolution, so a Windows app and a Mac can battle.
    #[test]
    fn link_battles_match_macos_turn_by_turn() {
        let path = format!(
            "{}/data/fixtures/link-battles.json",
            env!("CARGO_MANIFEST_DIR")
        );
        let cases: Value =
            serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json");
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: true,
            mirrored: false,
            foe: None,
        };
        let mut failures = Vec::new();
        for case in cases.as_array().into_iter().flatten() {
            let name = case["name"].as_str().unwrap_or_default();
            let party = |key: &str| -> Vec<Fighter> {
                case[key]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|p| pokemon_from(&data, p))
                    .collect()
            };
            let context: Context =
                serde_json::from_value(case["context"].clone()).expect("context");
            let mut engine = Engine::new(
                &cx,
                context.clone(),
                party("requester"),
                party("accepter"),
                case["seed"].as_u64().unwrap_or(0),
                Side::Requester,
                "Lyra",
            );
            let check =
                |engine: &Engine, turn: &Value, label: &str, failures: &mut Vec<String>| -> bool {
                    let ours = snapshot(&data, &engine.game);
                    let theirs = turn["snapshot"].as_str().unwrap_or_default();
                    if ours != theirs {
                        failures.push(format!(
                            "{name} {label}: {}",
                            first_difference(&ours, theirs)
                        ));
                        return false;
                    }
                    assert_eq!(
                        engine.digest(&data),
                        turn["digest"].as_str().unwrap_or_default()
                    );
                    true
                };
            // The accepter's app runs the same battle with mirrored text: same state, its own view.
            let mut mirror = Engine::new(
                &cx,
                context.clone(),
                party("requester"),
                party("accepter"),
                case["seed"].as_u64().unwrap_or(0),
                Side::Accepter,
                "Ethan",
            );
            if !check(&engine, &case["start"], "start", &mut failures) {
                continue;
            }
            for (k, turn) in case["turns"].as_array().into_iter().flatten().enumerate() {
                for choice in turn["choices"].as_array().into_iter().flatten() {
                    let side: Side = serde_json::from_value(choice["side"].clone()).expect("side");
                    let action: Action =
                        serde_json::from_value(choice["action"].clone()).expect("action");
                    let ours = engine.apply(&cx, action.clone(), side);
                    let theirs = mirror.apply(&cx, action.clone(), side);
                    assert_eq!(ours.map(|s| s.len()), theirs.map(|s| s.len()), "{name}");
                }
                assert_eq!(
                    mirror.digest(&data),
                    engine.digest(&data),
                    "{name} mirrored"
                );
                let shown = mirror.viewer_game();
                assert_eq!(shown.party.len(), mirror.accepter_party.len());
                if let Some(b) = shown.battle.as_ref() {
                    assert_eq!(b.wild.id, engine.game.active, "{name}");
                }
                if !check(
                    &engine,
                    turn,
                    &format!("turn {k} {}", turn["choices"]),
                    &mut failures,
                ) {
                    break;
                }
            }
        }
        assert!(failures.is_empty(), "{}", failures.join("\n\n"));
    }
}
