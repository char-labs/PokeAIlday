//! Parity with macOS: fixtures in `testdata/` are trimmed dumps of the `WindowsBattleExport` suite run against
//! macOS `PetDomain` on 2026-12-13 (fixed seeds; see `scripts/gen-battle-data.py` for the catalog side).

use super::fighter::{BAbility, BMove, Fighter, Stats, Status};
use super::{Cx, Data, Step, Trainer};
use crate::l10n::Language;
use serde_json::{Map, Value, json};
use std::sync::OnceLock;

fn data() -> &'static Data {
    static DATA: OnceLock<Data> = OnceLock::new();
    DATA.get_or_init(Data::load)
}

fn i(v: &Value) -> i64 {
    v.as_i64().unwrap_or(0)
}

fn s(v: &Value) -> String {
    v.as_str().unwrap_or("").to_owned()
}

fn six(v: &Value) -> [i64; 6] {
    std::array::from_fn(|k| i(&v[k]))
}

fn ids(v: &Value) -> Vec<i64> {
    v.as_array().map_or_else(Vec::new, |a| {
        a.iter()
            .map(|x| if x.is_object() { i(&x["moveId"]) } else { i(x) })
            .collect()
    })
}

/// A Pokémon from a trimmed macOS `GamePokemon`.
fn mon(v: &Value) -> Fighter {
    let d = data();
    let mut f = Fighter::new(d, &s(&v["species"]), i(&v["level"]), s(&v["id"]));
    f.experience = i(&v["experience"]);
    f.hp = i(&v["hp"]);
    f.status = v["status"].as_str().and_then(Status::from_raw);
    f.nickname = v["nickname"].as_str().map(str::to_owned);
    f.held_item = v["held"].as_str().map(str::to_owned);
    f.shiny = v["shiny"].as_bool().unwrap_or(false);
    f.effort_values = (!v["effort"].is_null()).then(|| six(&v["effort"]));
    f.moves = v["moves"]
        .as_array()
        .map(|a| {
            a.iter()
                .map(|m| BMove {
                    id: m[0].as_i64(),
                    name: s(&m[1]),
                    power: i(&m[2]),
                    pp: i(&m[3]),
                    max_pp: i(&m[4]),
                    kind: s(&m[5]),
                    damage_class: s(&m[6]),
                })
                .collect()
        })
        .unwrap_or_default();
    let st = &v["stats"];
    f.stats = (!st.is_null()).then(|| Stats {
        dex: i(&st[0]) as u32,
        ivs: six(&st[1]),
        nature: s(&st[2]),
        values: six(&st[3]),
        capture_rate: i(&st[4]),
    });
    let ab = &v["ability"];
    f.ability = (!ab.is_null()).then(|| BAbility {
        id: i(&ab[0]),
        identifier: s(&ab[1]),
        slot: i(&ab[2]),
    });
    let l = &v["learning"];
    f.learning = (!l.is_null()).then(|| (ids(&l[0]), ids(&l[1])));
    f
}

fn trainer(g: &Value) -> Trainer {
    let mut t = Trainer::new(
        g["party"]
            .as_array()
            .map(|a| a.iter().map(mon).collect())
            .unwrap_or_default(),
    );
    t.active = s(&g["active"]);
    t.money = i(&g["money"]);
    t.badges = i(&g["badges"]);
    t.caught = g["caught"]
        .as_array()
        .map(|a| a.iter().map(|x| i(x) as u32).collect())
        .unwrap_or_default();
    for (item, count) in g["inventory"].as_object().into_iter().flatten() {
        let have = i64::from(t.inventory.quantity(item));
        if i(count) > have {
            t.inventory.add(item, (i(count) - have) as u8);
        }
    }
    t.pending = (!g["pending"].is_null()).then(|| mon(&g["pending"]));
    t
}

/// The same fields `WindowsBattleExport.step` wrote.
fn dump(st: &Step) -> Value {
    let mut d = Map::new();
    d.insert("message".into(), json!(st.message));
    d.insert("playerHP".into(), json!(st.player.hp));
    d.insert("opponentHP".into(), json!(st.opponent.hp));
    if let Some(v) = st.initial_player_hp {
        d.insert("initialPlayerHP".into(), json!(v));
    }
    if let Some(v) = st.initial_opponent_hp {
        d.insert("initialOpponentHP".into(), json!(v));
    }
    if let Some(v) = st.player.status {
        d.insert("playerStatus".into(), json!(v.raw()));
    }
    if let Some(v) = st.opponent.status {
        d.insert("opponentStatus".into(), json!(v.raw()));
    }
    if let Some(id) = st.mv.as_ref().and_then(|m| m.id) {
        d.insert("move".into(), json!(id));
        d.insert("playerActs".into(), json!(st.player_acts));
        d.insert("animates".into(), json!(st.plays_move_animation));
    }
    if let Some(f) = st.fainted_side_is_player {
        d.insert("fainted".into(), json!(f));
    }
    if let Some(c) = &st.stat_change {
        d.insert("stat".into(), json!([i64::from(c.is_player), c.amount, 0]));
        d.insert("statName".into(), json!(c.stat));
    }
    if let Some(a) = st.experience {
        d.insert(
            "exp".into(),
            json!([
                a.raw,
                a.initial_experience,
                a.final_experience,
                a.initial_level,
                a.final_level
            ]),
        );
    }
    if let Some((values, totals)) = st.level_up {
        d.insert("levelUp".into(), json!(values));
        d.insert("levelUpTotals".into(), json!(totals));
    }
    if let Some(m) = st.learning_move {
        d.insert("learning".into(), json!(m));
    }
    if let Some(c) = &st.capture {
        d.insert("shakes".into(), json!(c.shakes));
        d.insert("caught".into(), json!(c.success));
    }
    if st.opponent_captured {
        d.insert("opponentCaptured".into(), json!(true));
    }
    if !st.hit_steps.is_empty() {
        d.insert("hits".into(), json!(st.hit_steps.len()));
    }
    if st.player.battle_vanished == Some(true) {
        d.insert("playerVanished".into(), json!(true));
    }
    if st.opponent.battle_vanished == Some(true) {
        d.insert("opponentVanished".into(), json!(true));
    }
    Value::Object(d)
}

fn compare(label: &str, expected: &Value, steps: &[Step], failures: &mut Vec<String>) {
    let got: Vec<Value> = steps.iter().map(dump).collect();
    let want = expected.as_array().cloned().unwrap_or_default();
    for k in 0..want.len().max(got.len()) {
        if want.get(k) != got.get(k) {
            failures.push(format!(
                "{label} step {k}\n  macOS: {}\n  Rust:  {}",
                want.get(k).map_or("-".into(), |v| v.to_string()),
                got.get(k).map_or("-".into(), |v| v.to_string())
            ));
            return;
        }
    }
}

/// `seed_factor`: the export started wild battles with `seed &* 77`, scenarios with the seed itself.
fn play(file: &str, lang: Language, seed_factor: u64) -> Vec<String> {
    let cases: Value = serde_json::from_str(file).unwrap_or(Value::Null);
    let cx = Cx {
        d: data(),
        lang,
        link: false,
        mirrored: false,
        foe: None,
    };
    let mut failures = Vec::new();
    let now = 1_000_000;
    for case in cases.as_array().into_iter().flatten() {
        let name = s(&case["name"]);
        let mut t = trainer(&case["game"]);
        let mut steps = Vec::new();
        t.start_battle(
            &cx,
            case["seed"].as_u64().unwrap_or(0).wrapping_mul(seed_factor),
            &mut |st| steps.push(st),
        );
        compare(
            &format!("{name} start"),
            &case["start"]["steps"],
            &steps,
            &mut failures,
        );
        for (k, turn) in case["turns"].as_array().into_iter().flatten().enumerate() {
            let mut steps = Vec::new();
            let mut on = |st| steps.push(st);
            match turn["command"].as_str().unwrap_or("") {
                "run" => t.run_away(&cx, now),
                "ball" => t.capture(&cx, "pokeBall", now, &mut on),
                "great" => t.capture(&cx, "greatBall", now, &mut on),
                "potion" => t.use_item(&cx, "potion", None, None, now, &mut on),
                "switch" => {
                    let next = t
                        .party
                        .iter()
                        .find(|p| p.id != t.active && p.hp > 0)
                        .map(|p| p.id.clone())
                        .unwrap_or_default();
                    t.switch_to(&cx, &next, now, &mut on)
                }
                slot => t.strike(&cx, slot.parse().unwrap_or(0), now, &mut on),
            }
            let before = failures.len();
            compare(
                &format!("{name} turn {k} ({})", s(&turn["command"])),
                &turn["steps"],
                &steps,
                &mut failures,
            );
            if failures.len() == before && t.message != s(&turn["message"]) {
                failures.push(format!(
                    "{name} turn {k} message\n  macOS: {:?}\n  Rust:  {:?}",
                    s(&turn["message"]),
                    t.message
                ));
            }
            if failures.len() > before {
                break;
            }
        }
        if t.money != i(&case["money"]) && !failures.iter().any(|f| f.starts_with(&name)) {
            failures.push(format!(
                "{name} money: macOS {} Rust {}",
                case["money"], t.money
            ));
        }
    }
    failures
}

fn report(failures: &[String], total: usize) {
    assert!(
        failures.is_empty(),
        "{} of {total} battles differ from macOS:\n{}",
        failures.len(),
        failures.join("\n")
    );
}

#[test]
fn scenarios_match_macos() {
    let file = include_str!("testdata/scenarios.json");
    let failures = play(file, Language::Korean, 1);
    report(&failures, 20);
}

#[test]
fn wild_battles_match_macos() {
    let file = include_str!("testdata/wild-battles.json");
    let failures = play(file, Language::Korean, 77);
    report(&failures, 12);
}

#[test]
fn english_battle_matches_macos() {
    let file = include_str!("testdata/english.json");
    let failures = play(file, Language::English, 1);
    report(&failures, 1);
}

#[test]
fn encounters_match_macos() {
    let cases: Value =
        serde_json::from_str(include_str!("testdata/encounters.json")).unwrap_or(Value::Null);
    let cx = Cx {
        d: data(),
        lang: Language::Korean,
        link: false,
        mirrored: false,
        foe: None,
    };
    let mut failures = Vec::new();
    let cases = cases.as_array().cloned().unwrap_or_default();
    for case in &cases {
        let mut t = Trainer::new(
            case["party"]
                .as_array()
                .map(|a| a.iter().map(mon).collect())
                .unwrap_or_default(),
        );
        t.badges = i(&case["badges"]);
        t.encounter_xp = 400;
        let seed = case["seed"].as_u64().unwrap_or(0);
        assert!(t.create_encounter(&cx, 1_000_000, seed));
        let Some(wild) = t.pending.as_ref() else {
            continue;
        };
        let want = &case["wild"];
        let got = json!({
            "species": wild.species, "level": wild.level, "hp": wild.hp, "shiny": wild.shiny,
            "moves": wild.moves.iter().map(|m| (m.id, m.pp)).collect::<Vec<_>>(),
            "stats": wild.stats.as_ref().map(|s| (s.ivs, s.nature.clone(), s.values)),
            "ability": wild.ability.as_ref().map(|a| a.identifier.clone()),
            "message": t.message,
        });
        let expected = json!({
            "species": want["species"], "level": want["level"], "hp": want["hp"], "shiny": want["shiny"],
            "moves": want["moves"].as_array().map(|a| a.iter().map(|m| (m[0].as_i64(), i(&m[3]))).collect::<Vec<_>>()),
            "stats": (six(&want["stats"][1]), s(&want["stats"][2]), six(&want["stats"][3])),
            "ability": want["ability"][1],
            "message": case["message"],
        });
        if got != expected {
            failures.push(format!(
                "badges {} level {} seed {seed}\n  macOS: {expected}\n  Rust:  {got}",
                case["badges"], case["level"]
            ));
        }
    }
    assert!(
        failures.is_empty(),
        "{} of {} encounters differ:\n{}",
        failures.len(),
        cases.len(),
        failures
            .iter()
            .take(8)
            .cloned()
            .collect::<Vec<_>>()
            .join("\n")
    );
}

#[test]
fn capture_policy_matches_hgss_arithmetic() {
    use super::game::{modified_catch_value, shake_threshold};
    // A full-HP Rattata (rate 255) in a Poké Ball: a = 255 * 10 / 10 * (3·m − 2·m) / 3·m = 85.
    assert_eq!(modified_catch_value(20, 20, 255, "pokeBall", None), 85);
    assert_eq!(
        modified_catch_value(1, 20, 45, "greatBall", Some(Status::Sleep)),
        2 * (45 * 15 / 10 * 58 / 60)
    );
    assert_eq!(shake_threshold(255), 65_536);
    assert_eq!(modified_catch_value(5, 20, 3, "masterBall", None), 255);
}

#[test]
fn party_round_trip_keeps_the_save_fields() {
    let d = data();
    let party = crate::pokemon::PartyPokemon::new(
        &d.catalog,
        "Charmander",
        12,
        "00000000-0000-0000-0000-000000000001".into(),
        7,
    );
    let Some(mut party) = party else {
        panic!("Charmander is in the catalog")
    };
    let mut pet = crate::growth::Pet::starter("Charmander");
    pet.level = 12;
    pet.experience = 1250;
    let f = Fighter::from_party(d, &party, &pet);
    assert_eq!(
        f.stats.as_ref().map(|s| s.nature.clone()),
        Some(party.nature.clone())
    );
    assert_eq!(f.moves.len(), party.moves.len());
    let before = party.clone();
    f.write_back(&mut party, &mut pet);
    assert_eq!(party.moves, before.moves);
    assert_eq!((pet.level, pet.experience), (12, 1250));
}
