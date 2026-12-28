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
const STONE_OR_TRADE_LEVEL: i64 = 40;
const KEPT_RARE: [u32; 2] = [59, 130];
const ROLL_SCALE: usize = 1_000_000;
/// `LocalWildEncounterPolicy.babies`: Johto rares from the third badge, drawn at the bottom of the window.
const BABIES: [u32; 8] = [172, 173, 174, 175, 236, 238, 239, 240];
/// `localWildRedraws` and `recentWildSpeciesLimit` (spec 2026-12-15-wild-first-stage-variety item 2).
const WILD_REDRAWS: u64 = 20;
const RECENT_WILD_SPECIES_LIMIT: usize = 5;
/// `roamingLegendMinimumLevel`, and the chances out of 10,000 before and after the first meeting.
const ROAMING_MINIMUM_LEVEL: i64 = 40;
const ROAMING_CHANCE_UNMET: i64 = 30;
const ROAMING_CHANCE_MET: i64 = 50;

/// `LocalBattleCatalog.isOpen`: whether a tier draw can pick `entry` with (Kanto, Johto) `badges`. A Johto rare or
/// extra-rare row waits for all eight Kanto badges, then opens at its `minimum_badges` in Johto badges
/// (spec 2026-12-20-johto-rare-by-johto-badges).
fn is_open(entry: &EncounterEntry, (kanto, johto): (i64, i64)) -> bool {
    let needed = i64::from(entry.minimum_badges);
    if needed > kanto {
        return false;
    }
    if entry.dex <= 151 || !matches!(entry.category.as_str(), "R" | "E") {
        return true;
    }
    kanto >= 8 && needed <= johto
}

/// `LocalWildEvolution.evolveShare(badges:)`.
fn evolve_share(badges: i64) -> f64 {
    0.8 + 0.02 * badges.clamp(0, 8) as f64
}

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

/// `LocalBattleCatalog.fieldEncounterBias(johto: true, maximumLevel:, night:, badges:, johtoBadges:)[favoredType]`:
/// rows above the window's top level drop out, and a tier with nothing open is drawn from common.
fn field_bias(
    cx: &Cx,
    badges: (i64, i64),
    favored: &str,
    maximum: i64,
    night: Option<bool>,
) -> Bias {
    let Some(tier_basis) =
        cx.d.tiers
            .iter()
            .find(|t| i64::from(t.0) == badges.0)
            .map(|t| &t.1)
    else {
        return Bias::default();
    };
    if tier_basis.get("E").copied().unwrap_or(0) <= 0 {
        return Bias::default();
    }
    let top = maximum.clamp(2, 100);
    let species: Vec<EncounterEntry> =
        cx.d.encounter_species(night)
            .into_iter()
            .filter(|e| e.minimum_level <= top && is_open(e, badges))
            .collect();
    let mut basis = tier_basis.clone();
    for c in ["U", "R", "E"] {
        if !species.iter().any(|e| e.category == c) {
            let v = basis.get(c).copied().unwrap_or(0);
            *basis.entry("C".into()).or_insert(0) += v;
            basis.insert(c.into(), 0);
        }
    }
    let b = |c: &str| basis.get(c).copied().unwrap_or(0);
    let has_type = |dex: u32| cx.d.species_types(dex).iter().any(|t| t == favored);
    let odds = |category: &str| -> Vec<Odds> {
        let group: Vec<&EncounterEntry> =
            species.iter().filter(|e| e.category == category).collect();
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
/// With Johto, friendship and held-item trade evolutions join the stone and trade ones at Lv.40.
fn next_forms(cx: &Cx, dex: u32) -> Vec<(u32, i64)> {
    let floor = |d: u32| {
        cx.d.all_encounters()
            .find(|e| e.dex == d)
            .map_or(0, |e| e.minimum_level)
    };
    let mut steps: Vec<(u32, i64)> = Vec::new();
    if let Some((target, level)) = cx.d.extra(dex).and_then(|e| e.evolution) {
        steps.push((target, level));
    }
    for (source, target) in other_evolutions(cx) {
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

/// Stone, trade, held-item trade and friendship evolutions: (source, target).
fn other_evolutions<'a>(cx: &'a Cx) -> impl Iterator<Item = (u32, u32)> + 'a {
    cx.d.other_evolutions
        .iter()
        .copied()
        .chain(
            crate::pokemon::HELD_ITEM_TRADE_EVOLUTIONS
                .iter()
                .map(|e| (e.0, e.2)),
        )
        .chain(crate::pokemon::FRIENDSHIP_EVOLUTIONS)
}

/// `LocalWildEvolution.restsAfterAppearing`: a common or uncommon first stage that evolves.
fn rests_after_appearing(cx: &Cx, dex: u32) -> bool {
    let evolved =
        cx.d.species
            .iter()
            .any(|s| s.evolution.is_some_and(|e| e.0 == dex))
            || other_evolutions(cx).any(|e| e.1 == dex);
    matches!(category_of(cx, dex), Some("C" | "U")) && !next_forms(cx, dex).is_empty() && !evolved
}

fn is_unlocked(cx: &Cx, dex: u32, badges: (i64, i64)) -> bool {
    cx.d.all_encounters()
        .find(|e| e.dex == dex)
        .is_some_and(|e| is_open(e, badges))
}

fn category_of<'a>(cx: &Cx<'a>, dex: u32) -> Option<&'a str> {
    cx.d.all_encounters()
        .find(|e| e.dex == dex)
        .map(|e| e.category.as_str())
}

/// `LocalWildEvolution.distribution`.
fn distribution(
    cx: &Cx,
    dex: u32,
    level: i64,
    badges: (i64, i64),
    acceptance: &HashMap<u32, f64>,
) -> BTreeMap<u64, (Outcome, f64)> {
    let mut result: BTreeMap<u64, (Outcome, f64)> = BTreeMap::new();
    let mut add = |o: Outcome, v: f64| {
        result.entry(outcome_order(o)).or_insert((o, 0.0)).1 += v;
    };
    let rate = evolve_share(badges.0);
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
                add(None, share * rate);
                add(Some(current), share * (1.0 - rate));
            } else {
                add(Some(current), share);
            }
            continue;
        }
        add(Some(current), share * (1.0 - rate));
        for step in &open {
            let each = share * rate / open.len() as f64;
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
    badges: (i64, i64),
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

    /// `localUniqueEncounter(for:in:)`: each legend owns fixed slots at the top of the 10,000-point roll.
    pub(super) fn unique_encounter<'a>(
        &self,
        cx: &Cx,
        roll: i64,
        entries: &'a [EncounterEntry],
    ) -> Option<&'a EncounterEntry> {
        let mut lower = 10_000;
        for entry in entries.iter().filter(|e| e.category == "L") {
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
            let special_victories = super::johto::SpecialTrainer::ALL
                .iter()
                .all(|t| self.has_defeated(t.raw()));
            if i64::from(entry.minimum_badges) > self.badges
                || entry.minimum_johto_badges > self.johto_badge_tier() as i64
                || entry.minimum_level > self.wild_level_range().1
                || entry.minimum_median_level > self.level_center()
                || (entry.requires_special_victories && !special_victories)
                || self.wild_caught_unique.contains(&entry.dex)
                || held
            {
                return None;
            }
            return Some(entry);
        }
        None
    }

    /// (Kanto, Johto) badge counts.
    fn badge_tiers(&self) -> (i64, i64) {
        (self.badges, self.johto_badge_tier() as i64)
    }

    /// `localOpenEncounters`: the rows a tier draw can pick now (`is_open`).
    fn open_encounters(&self, cx: &Cx, night: Option<bool>) -> Vec<EncounterEntry> {
        let badges = self.badge_tiers();
        let mut rows = cx.d.encounter_species(night);
        rows.retain(|e| is_open(e, badges));
        rows
    }

    /// `localFavoredType`: the type the lead's field ability prefers in wild draws.
    fn favored_type(&self) -> Option<&'static str> {
        match self.party.first().and_then(|p| p.ability_id()) {
            Some("static") => Some("electric"),
            Some("magnet-pull") => Some("steel"),
            _ => None,
        }
    }

    /// `localEncounterSpecies(random:seed:johto:night:)`.
    fn encounter_species(
        &self,
        cx: &Cx,
        random: &mut Random,
        seed: u64,
        night: Option<bool>,
    ) -> Option<EncounterEntry> {
        let tier = self.badges;
        let groups = &cx.d.tiers.iter().find(|t| i64::from(t.0) == tier)?.1;
        let g = |k: &str| groups.get(k).copied().unwrap_or(0);
        let mut roll = random.next(10_000) as i64;
        if roll >= 10_000 - g("L")
            && let Some(unique) = self.unique_encounter(cx, roll, &cx.d.encounters)
        {
            return Some(unique.clone());
        }
        // Lugia, Ho-Oh and Celebi: the same slots on a stream of their own, checked only when no Kanto legend came.
        let mut johto = Random(seed ^ 0x4A4F_4854_4F4C_4547);
        if let Some(unique) =
            self.unique_encounter(cx, johto.next(10_000) as i64, &cx.d.johto_encounters)
        {
            return Some(unique.clone());
        }
        let mut category = "C";
        for key in ["C", "U", "R", "E"] {
            roll -= g(key);
            if roll < 0 {
                category = key;
                break;
            }
        }
        let favored = self.favored_type();
        let maximum = self.wild_level_range().1;
        let bias = field_bias(
            cx,
            self.badge_tiers(),
            favored.unwrap_or(""),
            maximum,
            night,
        );
        let species = self.open_encounters(cx, night);
        let select = |category: &str, random: &mut Random| -> Option<EncounterEntry> {
            let pick = |category: &str| -> Vec<&EncounterEntry> {
                species
                    .iter()
                    .filter(|e| e.category == category && e.minimum_level <= maximum)
                    .collect()
            };
            let mut category = category;
            let mut candidates = pick(category);
            if candidates.is_empty() && category != "C" {
                category = "C";
                candidates = pick(category);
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
            candidates
                .into_iter()
                .find(|e| {
                    choice -= e.weight;
                    choice < 0
                })
                .cloned()
        };
        let selected = select(category, random);
        if category == "E"
            && let Some(s) = &selected
            && let Some(&keep) = bias.extra_rare_acceptance.get(&s.dex)
            && random.next(ACCEPTANCE_SCALE as usize) as i64 >= keep
        {
            return select("C", random);
        }
        selected
    }

    /// `localDrawShares`: each open row's chance to be drawn, the way `encounter_species` draws it (legends left out).
    fn draw_shares(&self, cx: &Cx, night: Option<bool>) -> HashMap<u32, f64> {
        let tier = self.badges;
        let top = self.wild_level_range().1;
        let scale = ACCEPTANCE_SCALE as f64;
        let Some(basis) =
            cx.d.tiers
                .iter()
                .find(|t| i64::from(t.0) == tier)
                .map(|t| &t.1)
        else {
            return HashMap::new();
        };
        let open: Vec<EncounterEntry> = self
            .open_encounters(cx, night)
            .into_iter()
            .filter(|e| e.minimum_level <= top && e.category != "L")
            .collect();
        let favored = self.favored_type();
        let bias = field_bias(cx, self.badge_tiers(), favored.unwrap_or(""), top, night);
        let pick = |category: &str| -> Vec<(u32, f64)> {
            let group: Vec<&EncounterEntry> =
                open.iter().filter(|e| e.category == category).collect();
            let total = group.iter().map(|e| e.weight).sum::<i64>() as f64;
            let matches = |e: &EncounterEntry| {
                favored.is_some_and(|t| cx.d.species_types(e.dex).iter().any(|x| x == t))
            };
            let favored_total = group
                .iter()
                .filter(|e| matches(e))
                .map(|e| e.weight)
                .sum::<i64>() as f64;
            let strength = if group.iter().any(|e| matches(e)) {
                *bias
                    .preference
                    .get(category)
                    .unwrap_or(&(ACCEPTANCE_SCALE / 2)) as f64
                    / scale
            } else {
                0.0
            };
            group
                .iter()
                .map(|e| {
                    let preferred = if matches(e) {
                        e.weight as f64 / favored_total
                    } else {
                        0.0
                    };
                    (
                        e.dex,
                        (1.0 - strength) * e.weight as f64 / total + strength * preferred,
                    )
                })
                .collect()
        };
        fn draw(
            category: &str,
            mass: f64,
            open: &[EncounterEntry],
            pick: &dyn Fn(&str) -> Vec<(u32, f64)>,
            bias: &Bias,
            shares: &mut HashMap<u32, f64>,
        ) {
            let drawn = if open.iter().any(|e| e.category == category) {
                category
            } else {
                "C"
            };
            for (dex, share) in pick(drawn) {
                let kept = if drawn == "E" {
                    *bias
                        .extra_rare_acceptance
                        .get(&dex)
                        .unwrap_or(&ACCEPTANCE_SCALE) as f64
                        / ACCEPTANCE_SCALE as f64
                } else {
                    1.0
                };
                *shares.entry(dex).or_insert(0.0) += mass * share * kept;
                if kept < 1.0 {
                    draw("C", mass * share * (1.0 - kept), open, pick, bias, shares);
                }
            }
        }
        let mut shares = HashMap::new();
        for category in ["C", "U", "R", "E"] {
            let mass = basis.get(category).copied().unwrap_or(0) as f64 / 10_000.0;
            draw(category, mass, &open, &pick, &bias, &mut shares);
        }
        shares
    }

    /// `localWildShares`: (all shares, evolved extra-rare shares).
    /// `draws`: each row's chance to be drawn (`draw_shares`).
    fn wild_shares(
        &self,
        cx: &Cx,
        acceptance: &HashMap<u32, f64>,
        draws: &HashMap<u32, f64>,
        night: Option<bool>,
    ) -> (HashMap<u32, f64>, HashMap<u32, f64>) {
        let tier = self.badges;
        let (low, high) = self.wild_level_range();
        let mut all: HashMap<u32, f64> = HashMap::new();
        let mut evolved_extra: HashMap<u32, f64> = HashMap::new();
        if !cx.d.tiers.iter().any(|t| i64::from(t.0) == tier) {
            return (all, evolved_extra);
        }
        let badges = self.badge_tiers();
        let species = self.open_encounters(cx, night);
        let candidates = |c: &str| -> Vec<&EncounterEntry> {
            species
                .iter()
                .filter(|e| e.category == c && e.minimum_level <= high)
                .collect()
        };
        let mut add = |dex: u32, share: f64, evolved: bool| {
            *all.entry(dex).or_insert(0.0) += share;
            if evolved && category_of(cx, dex) == Some("E") {
                *evolved_extra.entry(dex).or_insert(0.0) += share;
            }
        };
        let count = (high - low + 1) as f64;
        for category in ["C", "U", "R", "E"] {
            let group = candidates(category);
            for entry in &group {
                let entry_share = draws.get(&entry.dex).copied().unwrap_or(0.0) / count;
                for drawn in low..=high {
                    let level = entry.minimum_level.max(drawn);
                    if category != "C" && category != "U" {
                        add(entry.dex, entry_share, false);
                        continue;
                    }
                    for (_, (outcome, share)) in
                        distribution(cx, entry.dex, level, badges, acceptance)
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
                                    distribution(cx, other.dex, other_level, badges, acceptance)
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

    /// `localExtraRareAcceptance(johto: true, night:)`: the ceiling is the rarest common, uncommon or rare species
    /// as actually drawn.
    fn extra_rare_acceptance(&self, cx: &Cx, night: Option<bool>) -> HashMap<u32, f64> {
        let draws = self.draw_shares(cx, night);
        let (all, evolved) = self.wild_shares(cx, &HashMap::new(), &draws, night);
        let Some(ceiling) = all
            .iter()
            .filter(|(d, _)| matches!(category_of(cx, **d), Some("C" | "U" | "R")))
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
        night: Option<bool>,
    ) -> u32 {
        if selected.category != "C" && selected.category != "U" {
            return selected.dex;
        }
        let mut random = Random(seed ^ 0x4556_4F4C_5645_5749);
        let badges = self.badge_tiers();
        let acceptance = self.extra_rare_acceptance(cx, night);
        match evolve(cx, selected.dex, *level, badges, &acceptance, &mut random) {
            Some(dex) => dex,
            None => {
                let maximum = self.wild_level_range().1;
                let species = self.open_encounters(cx, night);
                let others: Vec<&EncounterEntry> = species
                    .iter()
                    .filter(|e| {
                        e.category == selected.category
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
                evolve(cx, other.dex, *level, badges, &acceptance, &mut random).unwrap_or(other.dex)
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

    /// `createLocalEncounter`, at the local hour.
    pub fn create_encounter(&mut self, cx: &Cx, now: i64, seed: u64) -> bool {
        let night = crate::ui::transition::is_night(crate::pokemon::local_hour());
        self.create_encounter_at(cx, now, seed, night)
    }

    /// `roamingLegendChance(of:)`: out of 10,000, 0 while it cannot appear.
    fn roaming_chance(&self, cx: &Cx, dex: u32) -> i64 {
        let Some(name) = cx.d.species_name(dex) else {
            return 0;
        };
        if self.badges < 8
            || self.wild_caught_unique.contains(&dex)
            || self
                .party
                .iter()
                .chain(self.storage.all())
                .any(|p| p.species == name)
        {
            return 0;
        }
        if self.roaming_legends.iter().any(|r| r.species == name) {
            return ROAMING_CHANCE_MET;
        }
        // Like the Kanto legends, an unmet roamer waits until the party's window reaches its level.
        if self.wild_level_range().1 >= ROAMING_MINIMUM_LEVEL {
            ROAMING_CHANCE_UNMET
        } else {
            0
        }
    }

    /// `drawRoamingLegend`: on its own stream, before the tier roll. A first meeting creates it and saves it as met.
    fn draw_roaming_legend(&mut self, cx: &Cx, seed: u64) -> Option<Fighter> {
        let mut random = Random(seed ^ 0x524F_414D_4552_5331);
        let mut roll = random.next(10_000) as i64;
        for dex in super::data::ROAMING_LEGEND_DEX {
            roll -= self.roaming_chance(cx, dex);
            if roll >= 0 {
                continue;
            }
            let name = cx.d.species_name(dex)?;
            if let Some(met) = self.roaming_legends.iter().find(|r| r.species == name) {
                return Some(met.clone());
            }
            let (low, high) = self.wild_level_range();
            let level =
                ROAMING_MINIMUM_LEVEL.max(low + random.next((high - low + 1) as usize) as i64);
            let mut roamer = Fighter::new(cx.d, name, level, id_from_seed(seed ^ dex as u64));
            let ivs = self.wild_ivs(&mut random);
            roamer.refresh_stats(cx.d, &mut random, Some(ivs), None);
            if Random(seed ^ 0xD953_924D_746C_A979).next(8_192) == 0 {
                roamer.shiny = true;
            }
            self.roaming_legends.push(roamer.clone());
            return Some(roamer);
        }
        None
    }

    /// `settleRoamingLegend(after:)`: a caught or fainted roamer is gone (an unmet one can come again); otherwise
    /// it keeps the HP and status it left with.
    pub(super) fn settle_roaming_legend(&mut self, ended: &super::BattleState) {
        if ended.gym.is_some() {
            return;
        }
        let Some(index) = self
            .roaming_legends
            .iter()
            .position(|r| r.id == ended.wild.id)
        else {
            return;
        };
        let caught = ended
            .wild
            .stats
            .as_ref()
            .is_some_and(|s| self.wild_caught_unique.contains(&s.dex));
        if caught || ended.wild.hp == 0 {
            self.roaming_legends.remove(index);
            return;
        }
        self.roaming_legends[index].hp = ended.wild.hp;
        self.roaming_legends[index].status = ended.wild.status;
    }

    /// `createLocalEncounter(now:seed:)` with Johto on; `night` weighs the hour's species.
    pub fn create_encounter_at(&mut self, cx: &Cx, now: i64, seed: u64, night: bool) -> bool {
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
        let night = Some(night);
        if let Some(roamer) = self.draw_roaming_legend(cx, seed) {
            self.announce(cx, roamer);
            return true;
        }
        // A first stage seen in the last five wilds is drawn again; the first attempt uses the seed as before.
        let mut random = Random(seed);
        let (mut level, mut dex) = (0, 0);
        for attempt in 0..=WILD_REDRAWS {
            let attempt_seed = seed.wrapping_add(attempt.wrapping_mul(0x9E37_79B9_7F4A_7C15));
            random = Random(attempt_seed);
            let Some(selected) = self.encounter_species(cx, &mut random, attempt_seed, night)
            else {
                return false;
            };
            let (low, high) = self.wild_level_range();
            level = selected
                .minimum_level
                .max(low + random.next((high - low + 1) as usize) as i64);
            // A baby comes at the bottom of the window.
            if BABIES.contains(&selected.dex) {
                level = selected.minimum_level.max(low);
            }
            if selected.fixed_level {
                level = selected.minimum_level;
            }
            dex = self.wild_evolution(cx, &selected, &mut level, attempt_seed, night);
            if !self.recent_wild_species.contains(&dex) || !rests_after_appearing(cx, dex) {
                break;
            }
        }
        self.recent_wild_species.push(dex);
        let excess = self
            .recent_wild_species
            .len()
            .saturating_sub(RECENT_WILD_SPECIES_LIMIT);
        self.recent_wild_species.drain(..excess);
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
        if dex == super::unown::DEX {
            wild.unown_form = Some(self.draw_unown_form(seed));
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
        self.announce(cx, wild);
        true
    }

    fn announce(&mut self, cx: &Cx, wild: Fighter) {
        self.message = cx.t(
            "야생 {pokemon|이/가} 나타났다!",
            &[("pokemon", &cx.name(&wild))],
        );
        self.pending = Some(wild);
        self.reset_gauge();
        self.wild_since_trainer += 1;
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
