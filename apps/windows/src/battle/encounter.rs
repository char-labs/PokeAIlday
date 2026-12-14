//! macOS `TrainerGame+LocalEncounter` (gauge, `createLocalEncounter`, species and level draw, field bias),
//! `LocalWildEvolution` and `LocalWildEncounterPolicy` (shiny roll, Volt Tackle). Gauge trainer encounters are
//! not ported: every gauge encounter on Windows is wild.

use super::Cx;
use super::data::EncounterEntry;
use super::fighter::Fighter;
use super::game::{
    DESKTOP_ENCOUNTER_SECONDS, ENCOUNTER_COOLDOWN_SECONDS, ENCOUNTER_CREDITS, Trainer,
    UNITS_PER_CREDIT,
};
use crate::pokemon::Random;
use std::collections::{BTreeMap, HashMap};

const ACCEPTANCE_SCALE: i64 = 1_000_000;
const EVOLVE_SHARE: f64 = 0.8;
const STONE_OR_TRADE_LEVEL: i64 = 40;
const KEPT_RARE: [u32; 2] = [59, 130];
const ROLL_SCALE: usize = 1_000_000;

#[derive(Default)]
struct Bias {
    preference: HashMap<String, i64>,
    extra_rare_acceptance: HashMap<u32, i64>,
}

impl Bias {
    fn prefers_type(&self, category: &str, random: &mut Random) -> bool {
        match self.preference.get(category) {
            Some(&strength) => (random.next(ACCEPTANCE_SCALE as usize) as i64) < strength,
            None => random.next(2) == 0,
        }
    }
}

struct Odds {
    dex: u32,
    ordinary: f64,
    delta: f64,
}

impl Odds {
    fn at(&self, strength: f64) -> f64 {
        self.ordinary + strength * self.delta
    }
}

/// `LocalBattleCatalog.fieldEncounterBias[tier][favoredType]`.
fn field_bias(cx: &Cx, tier: i64, favored: &str) -> Bias {
    let Some(basis) =
        cx.d.tiers
            .iter()
            .find(|t| i64::from(t.0) == tier)
            .map(|t| &t.1)
    else {
        return Bias::default();
    };
    let b = |c: &str| basis.get(c).copied().unwrap_or(0);
    if b("E") <= 0 {
        return Bias::default();
    }
    let has_type = |dex: u32| cx.d.species_types(dex).iter().any(|t| t == favored);
    let odds = |category: &str| -> Vec<Odds> {
        let group: Vec<&EncounterEntry> =
            cx.d.encounters
                .iter()
                .filter(|e| i64::from(e.minimum_badges) <= tier && e.category == category)
                .collect();
        let total: i64 = group.iter().map(|e| e.weight).sum();
        let favored_total: i64 = group
            .iter()
            .filter(|e| has_type(e.dex))
            .map(|e| e.weight)
            .sum();
        group
            .iter()
            .map(|e| {
                let points = (b(category) * e.weight) as f64;
                let ordinary = points / total as f64;
                let preferred = if has_type(e.dex) {
                    points / favored_total as f64
                } else {
                    0.0
                };
                Odds {
                    dex: e.dex,
                    ordinary,
                    delta: if favored_total == 0 {
                        0.0
                    } else {
                        preferred - ordinary
                    },
                }
            })
            .collect()
    };
    let lower: Vec<(&str, Vec<Odds>)> = ["C", "U", "R"].into_iter().map(|c| (c, odds(c))).collect();
    let extra = odds("E");
    let mut bias = Bias::default();
    if favored == "electric" && extra.iter().any(|e| e.delta > 0.0) {
        let mut strength: f64 = 0.5;
        for rare in &extra {
            for other in lower.iter().flat_map(|g| &g.1) {
                if rare.delta > other.delta {
                    strength =
                        strength.min((other.ordinary - rare.ordinary) / (rare.delta - other.delta));
                }
            }
        }
        if strength < 0.5 {
            let tickets = (strength.max(0.0) * ACCEPTANCE_SCALE as f64) as i64;
            let safe = tickets as f64 / ACCEPTANCE_SCALE as f64;
            let highest = extra.iter().map(|e| e.at(safe)).fold(0.0, f64::max);
            bias.preference.insert("E".into(), tickets);
            for (category, species) in &lower {
                if species.iter().any(|s| s.at(0.5) < highest) {
                    bias.preference.insert((*category).into(), tickets);
                }
            }
        }
    }
    let strength = |c: &str| {
        *bias.preference.get(c).unwrap_or(&(ACCEPTANCE_SCALE / 2)) as f64 / ACCEPTANCE_SCALE as f64
    };
    let ceiling = lower
        .iter()
        .flat_map(|(c, species)| species.iter().map(move |s| (c, s)))
        .map(|(c, s)| s.at(strength(c)))
        .filter(|v| *v > 0.0)
        .fold(f64::INFINITY, f64::min);
    let mut acceptance = HashMap::new();
    for entry in &extra {
        let points = entry.at(strength("E"));
        if points > ceiling {
            acceptance.insert(
                entry.dex,
                (ACCEPTANCE_SCALE as f64 * ceiling / points) as i64,
            );
        }
    }
    bias.extra_rare_acceptance = acceptance;
    bias
}

/// `LocalWildEvolution.Outcome`; `None` is `drawAgain`.
type Outcome = Option<u32>;

fn outcome_order(o: Outcome) -> u64 {
    o.map_or(u64::MAX, u64::from)
}

/// `LocalWildEvolution.nextForms[dex]`.
fn next_forms(cx: &Cx, dex: u32) -> Vec<(u32, i64)> {
    let floor = |d: u32| {
        cx.d.encounters
            .iter()
            .find(|e| e.dex == d)
            .map_or(0, |e| e.minimum_level)
    };
    let mut steps: Vec<(u32, i64)> = Vec::new();
    if let Some((target, level)) = cx.d.extra(dex).and_then(|e| e.evolution) {
        steps.push((target, level));
    }
    for &(source, target) in &cx.d.other_evolutions {
        if source == dex {
            steps.push((target, STONE_OR_TRADE_LEVEL));
        }
    }
    let mut steps: Vec<(u32, i64)> = steps
        .into_iter()
        .map(|(d, l)| (d, l.max(floor(d))))
        .collect();
    steps.sort_by_key(|s| s.0);
    steps
}

fn is_unlocked(cx: &Cx, dex: u32, badges: i64) -> bool {
    cx.d.encounters
        .iter()
        .find(|e| e.dex == dex)
        .is_some_and(|e| i64::from(e.minimum_badges) <= badges)
}

fn category_of<'a>(cx: &Cx<'a>, dex: u32) -> Option<&'a str> {
    cx.d.encounters
        .iter()
        .find(|e| e.dex == dex)
        .map(|e| e.category.as_str())
}

/// `LocalWildEvolution.distribution`.
fn distribution(
    cx: &Cx,
    dex: u32,
    level: i64,
    badges: i64,
    acceptance: &HashMap<u32, f64>,
) -> BTreeMap<u64, (Outcome, f64)> {
    let mut result: BTreeMap<u64, (Outcome, f64)> = BTreeMap::new();
    let mut add = |o: Outcome, v: f64| {
        result.entry(outcome_order(o)).or_insert((o, 0.0)).1 += v;
    };
    let mut pending: Vec<(u32, f64)> = vec![(dex, 1.0)];
    while let Some((current, share)) = pending.pop() {
        let reached: Vec<(u32, i64)> = next_forms(cx, current)
            .into_iter()
            .filter(|s| level >= s.1)
            .collect();
        let open: Vec<&(u32, i64)> = reached
            .iter()
            .filter(|s| !KEPT_RARE.contains(&s.0) && is_unlocked(cx, s.0, badges))
            .collect();
        if open.is_empty() {
            if current == dex && reached.iter().any(|s| KEPT_RARE.contains(&s.0)) {
                add(None, share * EVOLVE_SHARE);
                add(Some(current), share * (1.0 - EVOLVE_SHARE));
            } else {
                add(Some(current), share);
            }
            continue;
        }
        add(Some(current), share * (1.0 - EVOLVE_SHARE));
        for step in &open {
            let each = share * EVOLVE_SHARE / open.len() as f64;
            let kept = acceptance.get(&step.0).copied().unwrap_or(1.0);
            add(Some(current), each * (1.0 - kept));
            pending.push((step.0, each * kept));
        }
    }
    result
}

/// `LocalWildEvolution.evolve`.
fn evolve(
    cx: &Cx,
    dex: u32,
    level: i64,
    badges: i64,
    acceptance: &HashMap<u32, f64>,
    random: &mut Random,
) -> Outcome {
    let outcomes: Vec<(Outcome, f64)> = distribution(cx, dex, level, badges, acceptance)
        .into_values()
        .collect();
    if outcomes.len() <= 1 {
        return outcomes.first().map_or(Some(dex), |o| o.0);
    }
    let mut roll = random.next(ROLL_SCALE) as f64 / ROLL_SCALE as f64;
    for (outcome, share) in &outcomes {
        roll -= share;
        if roll < 0.0 {
            return *outcome;
        }
    }
    outcomes[outcomes.len() - 1].0
}

fn median(values: &[i64]) -> i64 {
    let n = values.len();
    if n.is_multiple_of(2) {
        (values[n / 2 - 1] + values[n / 2]) / 2
    } else {
        values[n / 2]
    }
}

/// A UUID-shaped id from a seed (macOS draws a random UUID; its last byte decides the gender).
pub fn id_from_seed(seed: u64) -> String {
    let mut random = Random(seed ^ 0x5555_4944_5345_4544);
    let mut word = || random.next(usize::MAX) as u64;
    let (a, b) = (word(), word());
    format!(
        "{:08X}-{:04X}-{:04X}-{:04X}-{:012X}",
        a >> 32,
        (a >> 16) & 0xFFFF,
        a & 0xFFFF,
        b >> 48,
        b & 0xFFFF_FFFF_FFFF
    )
}

impl Trainer {
    pub fn highest_owned_level(&self) -> i64 {
        self.party
            .iter()
            .chain(self.storage.all())
            .map(|p| p.level)
            .max()
            .unwrap_or(0)
    }

    /// `localLevelCenter`.
    pub fn level_center(&self) -> i64 {
        let mut levels: Vec<i64> = self.party.iter().map(|p| p.level).collect();
        if levels.is_empty() {
            return 2;
        }
        levels.sort_unstable();
        let m = median(&levels);
        if self.highest_owned_level() >= 25 {
            m
        } else {
            m - 1
        }
    }

    /// `localWildLevelRange` as (lower, upper).
    pub fn wild_level_range(&self) -> (i64, i64) {
        if self.party.is_empty() {
            return (2, 2);
        }
        let center = self.level_center();
        (2.max(center - 2), 100.min(2.max(center + 1)))
    }

    pub(super) fn wild_ivs(&self, random: &mut Random) -> [i64; 6] {
        std::array::from_fn(|stat| {
            let mut known: Vec<i64> = self
                .party
                .iter()
                .filter_map(|p| p.stats.as_ref().map(|s| s.ivs[stat]))
                .collect();
            if known.is_empty() {
                return random.next(32) as i64;
            }
            known.sort_unstable();
            let center = median(&known);
            let (lower, upper) = (0.max(center - 5), 31.min(center + 5));
            lower + random.next((upper - lower + 1) as usize) as i64
        })
    }

    fn unique_encounter<'a>(&self, cx: &'a Cx, roll: i64) -> Option<&'a EncounterEntry> {
        let mut lower = 10_000;
        for entry in cx.d.encounters.iter().filter(|e| e.category == "L") {
            lower -= entry.weight;
            if roll < lower {
                continue;
            }
            let name = cx.d.species_name(entry.dex)?;
            let held = self
                .party
                .iter()
                .chain(self.storage.all())
                .any(|p| p.species == name);
            if i64::from(entry.minimum_badges) > self.badges
                || entry.minimum_level > self.wild_level_range().1
                || entry.requires_special_victories
                || self.wild_caught_unique.contains(&entry.dex)
                || held
            {
                return None;
            }
            return Some(entry);
        }
        None
    }

    /// `localEncounterSpecies`.
    fn encounter_species<'a>(&self, cx: &'a Cx, random: &mut Random) -> Option<&'a EncounterEntry> {
        let tier = self.badges;
        let groups = &cx.d.tiers.iter().find(|t| i64::from(t.0) == tier)?.1;
        let g = |k: &str| groups.get(k).copied().unwrap_or(0);
        let mut roll = random.next(10_000) as i64;
        if roll >= 10_000 - g("L")
            && let Some(unique) = self.unique_encounter(cx, roll)
        {
            return Some(unique);
        }
        let mut category = "C";
        for key in ["C", "U", "R", "E"] {
            roll -= g(key);
            if roll < 0 {
                category = key;
                break;
            }
        }
        let favored = match self.party.first().and_then(|p| p.ability_id()) {
            Some("static") => Some("electric"),
            Some("magnet-pull") => Some("steel"),
            _ => None,
        };
        let bias = field_bias(cx, tier, favored.unwrap_or(""));
        let maximum = self.wild_level_range().1;
        fn select<'a>(
            cx: &'a Cx,
            tier: i64,
            maximum: i64,
            category: &str,
            favored: Option<&str>,
            bias: &Bias,
            random: &mut Random,
        ) -> Option<&'a EncounterEntry> {
            let mut candidates: Vec<&EncounterEntry> =
                cx.d.encounters
                    .iter()
                    .filter(|e| {
                        i64::from(e.minimum_badges) <= tier
                            && e.category == category
                            && e.minimum_level <= maximum
                    })
                    .collect();
            if candidates.is_empty() && category != "C" {
                return select(cx, tier, maximum, "C", favored, bias, random);
            }
            if let Some(favored) = favored
                && bias.prefers_type(category, random)
            {
                let preferred: Vec<&EncounterEntry> = candidates
                    .iter()
                    .copied()
                    .filter(|e| cx.d.species_types(e.dex).iter().any(|t| t == favored))
                    .collect();
                if !preferred.is_empty() {
                    candidates = preferred;
                }
            }
            let total: i64 = candidates.iter().map(|e| e.weight).sum();
            let mut choice = random.next(total.max(0) as usize) as i64;
            candidates.into_iter().find(|e| {
                choice -= e.weight;
                choice < 0
            })
        }
        let selected = select(cx, tier, maximum, category, favored, &bias, random);
        if category == "E"
            && let Some(s) = selected
            && let Some(&keep) = bias.extra_rare_acceptance.get(&s.dex)
            && random.next(ACCEPTANCE_SCALE as usize) as i64 >= keep
        {
            return select(cx, tier, maximum, "C", favored, &bias, random);
        }
        selected
    }

    /// `localWildShares`: (all shares, evolved extra-rare shares).
    fn wild_shares(
        &self,
        cx: &Cx,
        acceptance: &HashMap<u32, f64>,
    ) -> (HashMap<u32, f64>, HashMap<u32, f64>) {
        let tier = self.badges;
        let (low, high) = self.wild_level_range();
        let mut all: HashMap<u32, f64> = HashMap::new();
        let mut evolved_extra: HashMap<u32, f64> = HashMap::new();
        let Some(basis) =
            cx.d.tiers
                .iter()
                .find(|t| i64::from(t.0) == tier)
                .map(|t| &t.1)
        else {
            return (all, evolved_extra);
        };
        let candidates = |c: &str| -> Vec<&EncounterEntry> {
            cx.d.encounters
                .iter()
                .filter(|e| {
                    i64::from(e.minimum_badges) <= tier
                        && e.category == c
                        && e.minimum_level <= high
                })
                .collect()
        };
        let mut add = |dex: u32, share: f64, evolved: bool| {
            *all.entry(dex).or_insert(0.0) += share;
            if evolved && category_of(cx, dex) == Some("E") {
                *evolved_extra.entry(dex).or_insert(0.0) += share;
            }
        };
        let mut points: HashMap<&str, f64> = ["C", "U", "R", "E"]
            .into_iter()
            .map(|c| (c, basis.get(c).copied().unwrap_or(0) as f64 / 10_000.0))
            .collect();
        for c in ["U", "R", "E"] {
            if candidates(c).is_empty() {
                let v = points[c];
                *points.entry("C").or_insert(0.0) += v;
            }
        }
        let count = (high - low + 1) as f64;
        for category in ["C", "U", "R", "E"] {
            let group = candidates(category);
            let total: i64 = group.iter().map(|e| e.weight).sum();
            for entry in &group {
                let entry_share = points[category] * entry.weight as f64 / total as f64 / count;
                for drawn in low..=high {
                    let level = entry.minimum_level.max(drawn);
                    if category != "C" && category != "U" {
                        add(entry.dex, entry_share, false);
                        continue;
                    }
                    for (_, (outcome, share)) in
                        distribution(cx, entry.dex, level, tier, acceptance)
                    {
                        let Some(dex) = outcome else {
                            let others: Vec<&&EncounterEntry> =
                                group.iter().filter(|o| o.dex != entry.dex).collect();
                            let others_total: i64 = others.iter().map(|o| o.weight).sum();
                            for other in others {
                                let other_share =
                                    entry_share * share * other.weight as f64 / others_total as f64;
                                let other_level = other.minimum_level.max(level);
                                for (_, (redrawn, part)) in
                                    distribution(cx, other.dex, other_level, tier, acceptance)
                                {
                                    match redrawn {
                                        Some(f) => add(f, other_share * part, f != other.dex),
                                        None => add(other.dex, other_share * part, false),
                                    }
                                }
                            }
                            continue;
                        };
                        add(dex, entry_share * share, dex != entry.dex);
                    }
                }
            }
        }
        (all, evolved_extra)
    }

    /// `localExtraRareAcceptance`.
    fn extra_rare_acceptance(&self, cx: &Cx) -> HashMap<u32, f64> {
        let (all, evolved) = self.wild_shares(cx, &HashMap::new());
        let Some(ceiling) = all
            .iter()
            .filter(|(d, _)| category_of(cx, **d) == Some("C"))
            .map(|(_, v)| *v)
            .reduce(f64::min)
        else {
            return HashMap::new();
        };
        evolved
            .into_iter()
            .map(|(dex, e)| {
                (
                    dex,
                    ((ceiling - (all.get(&dex).copied().unwrap_or(0.0) - e)) / e).clamp(0.0, 1.0),
                )
            })
            .collect()
    }

    /// `localWildEvolution`.
    fn wild_evolution(
        &self,
        cx: &Cx,
        selected: &EncounterEntry,
        level: &mut i64,
        seed: u64,
    ) -> u32 {
        if selected.category != "C" && selected.category != "U" {
            return selected.dex;
        }
        let mut random = Random(seed ^ 0x4556_4F4C_5645_5749);
        let tier = self.badges;
        let acceptance = self.extra_rare_acceptance(cx);
        match evolve(cx, selected.dex, *level, tier, &acceptance, &mut random) {
            Some(dex) => dex,
            None => {
                let maximum = self.wild_level_range().1;
                let others: Vec<&EncounterEntry> =
                    cx.d.encounters
                        .iter()
                        .filter(|e| {
                            e.category == selected.category
                                && i64::from(e.minimum_badges) <= tier
                                && e.minimum_level <= maximum
                                && e.dex != selected.dex
                        })
                        .collect();
                let total: i64 = others.iter().map(|e| e.weight).sum();
                let mut choice = random.next(total.max(1) as usize) as i64;
                let Some(other) = others.into_iter().find(|e| {
                    choice -= e.weight;
                    choice < 0
                }) else {
                    return selected.dex;
                };
                *level = other.minimum_level.max(*level);
                evolve(cx, other.dex, *level, tier, &acceptance, &mut random).unwrap_or(other.dex)
            }
        }
    }

    fn encounter_units(&self) -> i64 {
        self.encounter_xp * UNITS_PER_CREDIT + self.encounter_remainder
    }

    fn advance_gauge(&mut self, gained_units: i64) {
        let units =
            (ENCOUNTER_CREDITS * UNITS_PER_CREDIT).min(self.encounter_units() + gained_units);
        self.encounter_xp = units / UNITS_PER_CREDIT;
        self.encounter_remainder = units % UNITS_PER_CREDIT;
    }

    fn reset_gauge(&mut self) {
        self.encounter_xp = 0;
        self.encounter_remainder = 0;
    }

    fn encounter_busy(&self) -> bool {
        self.pending.is_some() || self.battle.is_some()
    }

    /// The encounter part of `applyTokens`: `gained` credits of 100 tokens (growth stays in `growth.rs`).
    pub fn apply_token_credits(&mut self, cx: &Cx, gained: i64, now: i64, seed: u64) -> bool {
        if self.encounter_busy() {
            self.reset_gauge();
            return false;
        }
        if gained > 0 {
            let ability = self
                .active()
                .and_then(|a| a.ability_id())
                .map(str::to_owned);
            let units = (ENCOUNTER_CREDITS * 2).min(gained)
                * UNITS_PER_CREDIT
                * if ability.as_deref() == Some("illuminate") {
                    2
                } else {
                    1
                }
                / if ability.as_deref() == Some("stench") {
                    2
                } else {
                    1
                };
            self.advance_gauge(units);
        }
        self.create_encounter(cx, now, seed)
    }

    /// `applyDesktopEncounterActivity`: 1…30 seconds of desktop use.
    pub fn apply_desktop_seconds(&mut self, cx: &Cx, seconds: i64, now: i64, seed: u64) -> bool {
        if self.battle.is_some() || !(1..=30).contains(&seconds) {
            return false;
        }
        if self.pending.is_some() {
            self.reset_gauge();
            return false;
        }
        let ability = self
            .active()
            .and_then(|a| a.ability_id())
            .map(str::to_owned);
        let units = seconds
            * ENCOUNTER_CREDITS
            * UNITS_PER_CREDIT
            * if ability.as_deref() == Some("illuminate") {
                2
            } else {
                1
            }
            / (DESKTOP_ENCOUNTER_SECONDS
                * if ability.as_deref() == Some("stench") {
                    2
                } else {
                    1
                });
        self.advance_gauge(units);
        self.create_encounter(cx, now, seed)
    }

    /// `encounterProgress`: 0…1 toward the next encounter, held back by the cooldown.
    pub fn encounter_progress(&self, now: i64) -> f64 {
        if self.pending.is_some() {
            return 1.0;
        }
        let gauge = (self.encounter_units() as f64 / (ENCOUNTER_CREDITS * UNITS_PER_CREDIT) as f64)
            .min(1.0);
        let cooldown = self.last_resolved_at.map_or(1.0, |t| {
            ((now - t).max(0) as f64 / ENCOUNTER_COOLDOWN_SECONDS as f64).min(1.0)
        });
        gauge.min(cooldown)
    }

    /// `createLocalEncounter`.
    pub fn create_encounter(&mut self, cx: &Cx, now: i64, seed: u64) -> bool {
        if self.encounter_xp < ENCOUNTER_CREDITS
            || self.encounter_busy()
            || self
                .last_resolved_at
                .is_some_and(|t| now - t < ENCOUNTER_COOLDOWN_SECONDS)
            || self.active().is_none()
        {
            return false;
        }
        if self.wild_since_trainer >= super::trainers::WILD_ENCOUNTERS_BEFORE_TRAINER
            && self.create_trainer_encounter(cx, seed)
        {
            return true;
        }
        let mut random = Random(seed);
        let Some(selected) = self.encounter_species(cx, &mut random) else {
            return false;
        };
        let (low, high) = self.wild_level_range();
        let mut level = selected
            .minimum_level
            .max(low + random.next((high - low + 1) as usize) as i64);
        let dex = self.wild_evolution(cx, selected, &mut level, seed);
        let Some(species) = cx.d.species_name(dex).map(str::to_owned) else {
            return false;
        };
        let mut wild = Fighter::new(cx.d, &species, level, id_from_seed(seed));
        let ivs = self.wild_ivs(&mut random);
        let active = self.active();
        let synchronized = if active.is_some_and(|a| a.ability_id() == Some("synchronize"))
            && random.next(2) == 0
        {
            active
                .and_then(|a| a.stats.as_ref())
                .map(|s| s.nature.clone())
        } else {
            None
        };
        wild.refresh_stats(cx.d, &mut random, Some(ivs), synchronized.as_deref());
        if Random(seed ^ 0xD953_924D_746C_A979).next(8_192) == 0 {
            wild.shiny = true;
        }
        if dex == 25 && wild.level >= 20 && !wild.moves.is_empty() {
            let mut volt = Random(seed ^ 0x564F_4C54_5441_434B);
            if volt.next(100) == 0
                && let Some(m) = cx.d.callable(344).cloned()
            {
                let slot = volt.next(wild.moves.len());
                wild.moves[slot] = m;
            }
        }
        self.message = cx.t(
            "야생 {pokemon|이/가} 나타났다!",
            &[("pokemon", &cx.name(&wild))],
        );
        self.pending = Some(wild);
        self.reset_gauge();
        self.wild_since_trainer += 1;
        true
    }

    /// Spec 2026-12-04-local-trainer-battles item 1: the whole party is drawn now so the saved encounter stays.
    fn create_trainer_encounter(&mut self, cx: &Cx, seed: u64) -> bool {
        use super::trainers::{PendingTrainer, TrainerClass};
        // Kept off the wild stream so wild encounters for a seed do not change.
        let mut random = Random(seed ^ 0x5452_4149_4E45_5231);
        let classes = TrainerClass::all();
        if classes.is_empty() {
            return false;
        }
        // Classes whose original Pokémon are all above the party's level wait until it catches up.
        let start = random.next(classes.len());
        let drawn = (0..classes.len()).find_map(|offset| {
            let class = &classes[(start + offset) % classes.len()];
            let party = self.trainer_party(cx, class, &mut random);
            (!party.is_empty()).then_some((class, party))
        });
        let Some((class, mut party)) = drawn else {
            return false;
        };
        let first = party.remove(0);
        self.pending = Some(first);
        self.pending_trainer = Some(PendingTrainer {
            class_id: class.id.clone(),
            remaining: party,
        });
        self.reset_gauge();
        self.wild_since_trainer = 0;
        self.message = cx.t(
            "{name|이/가} 승부를 걸어왔다!",
            &[("name", &class.name(cx.lang))],
        );
        true
    }

    /// `isLocalTrainerNext`: the waiting field says so before the trainer comes.
    pub fn trainer_next(&self) -> bool {
        self.wild_since_trainer >= super::trainers::WILD_ENCOUNTERS_BEFORE_TRAINER
    }
}
