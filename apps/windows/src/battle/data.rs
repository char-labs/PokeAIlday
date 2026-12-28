//! macOS `LocalBattleCatalog`, `BattleExperienceCatalog`, `LocalAdvancedDamageEffects.data`, `LocalMoveCatalog`
//! and `MoveDisplayName`, from `data/battle-v1.json` (`scripts/gen-battle-data.py`) on top of `data/catalog-v1.json`.
//! Parsed when a battle or encounter needs it and dropped after.

use crate::l10n::Language;
use crate::pokemon::Catalog;
use serde::Deserialize;
use std::collections::HashMap;

#[derive(Deserialize)]
pub struct SpeciesExtra {
    pub dex: u32,
    pub english: String,
    pub capture_rate: i64,
    pub base_experience: i64,
    pub effort: [i64; 6],
    /// Level evolution: target dex and level (`KantoSpecies.levelEvolutions`).
    pub evolution: Option<(u32, i64)>,
}

/// `LocalBattleCatalog.Move`.
#[derive(Deserialize, Clone)]
pub struct Rule {
    pub id: i64,
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub damage_class: String,
    pub power: i64,
    pub pp: i64,
    pub accuracy: Option<i64>,
    pub priority: i64,
    pub handler: String,
    pub stat_changes: Vec<(String, i64)>,
    pub stat_chance: i64,
    pub self_stats: bool,
    pub ailment: Option<String>,
    pub ailment_chance: i64,
    pub drain: i64,
    pub healing: i64,
    pub crit_stage: i64,
    pub flinch_chance: i64,
    pub effect_id: i64,
}

/// `LocalAdvancedDamageEffects.Item`.
#[derive(Deserialize, Clone, Copy)]
pub struct HeldItemData {
    pub id: i64,
    pub param: i64,
    pub pluck_effect: i64,
    pub fling_effect: i64,
    pub fling_power: i64,
    pub natural_gift_power: i64,
    pub berry: bool,
}

#[derive(Deserialize)]
struct RawItem(i64, i64, i64, i64, i64, i64, String, bool);

/// `LocalBattleCatalog.Encounter`.
#[derive(Deserialize, Clone)]
pub struct EncounterEntry {
    pub dex: u32,
    pub minimum_badges: u32,
    pub category: String,
    pub weight: i64,
    pub minimum_level: i64,
    pub requires_special_victories: bool,
    /// Legendary rows only; other Johto rows use `is_open`.
    pub minimum_johto_badges: i64,
    /// Legendary rows only: the party's median level that opens the row, on top of `minimum_level` in the window.
    pub minimum_median_level: i64,
    /// Always appears at `minimum_level`.
    pub fixed_level: bool,
}

#[derive(Deserialize)]
struct RawEncounter(u32, u32, String, i64, i64, bool, i64, i64, bool);

impl RawEncounter {
    fn entry(self) -> EncounterEntry {
        EncounterEntry {
            dex: self.0,
            minimum_badges: self.1,
            category: self.2,
            weight: self.3,
            minimum_level: self.4,
            requires_special_victories: self.5,
            minimum_johto_badges: self.6,
            minimum_median_level: self.7,
            fixed_level: self.8,
        }
    }
}

/// `TrainerGame.roamingLegendDex`: Raikou, Entei and Suicune.
pub const ROAMING_LEGEND_DEX: [u32; 3] = [243, 244, 245];
/// `nightOwls` (Hoothoot, Sneasel) weigh ×2 at night and ×½ by day; `dayBugs` (Ledyba) the reverse.
const NIGHT_OWLS: [u32; 2] = [163, 215];
const DAY_BUGS: [u32; 1] = [165];

#[derive(Deserialize)]
struct Raw {
    species: Vec<SpeciesExtra>,
    other_evolutions: Vec<(u32, u32)>,
    rules: Vec<Rule>,
    callable: Vec<(i64, String, i64, i64, String, String)>,
    move_names: Vec<(i64, String, String)>,
    types: HashMap<String, Vec<String>>,
    matchups: Vec<(String, String, i64)>,
    encounters: Vec<RawEncounter>,
    #[serde(default)]
    johto_encounters: Vec<RawEncounter>,
    tiers: Vec<(u32, HashMap<String, i64>)>,
    sound_moves: Vec<i64>,
    contact_moves: Vec<i64>,
    punch_moves: Vec<i64>,
    item_names: HashMap<String, String>,
    weights: Vec<i64>,
    items: HashMap<String, RawItem>,
    machines: HashMap<String, Vec<u32>>,
}

pub struct Data {
    pub catalog: Catalog,
    pub species: Vec<SpeciesExtra>,
    pub other_evolutions: Vec<(u32, u32)>,
    pub rules: HashMap<i64, Rule>,
    /// `LocalMoveCatalog.data.moves` in order.
    pub callable: Vec<super::fighter::BMove>,
    move_names: HashMap<i64, (String, String)>,
    types: HashMap<u32, Vec<String>>,
    matchups: HashMap<(String, String), i64>,
    pub encounters: Vec<EncounterEntry>,
    /// `encounters.johtoSpecies`: #152+ rows, drawn with the Kanto ones.
    pub johto_encounters: Vec<EncounterEntry>,
    pub tiers: Vec<(u32, HashMap<String, i64>)>,
    pub sound_moves: Vec<i64>,
    pub contact_moves: Vec<i64>,
    pub punch_moves: Vec<i64>,
    pub item_names: HashMap<String, String>,
    pub weights: Vec<i64>,
    pub items: HashMap<String, HeldItemData>,
    item_types: HashMap<String, String>,
    /// `LocalBattleCatalog.machineCompatibility`: TM/HM move id → the dex numbers that learn it.
    pub machines: HashMap<u16, Vec<u32>>,
}

impl Data {
    pub fn load() -> Data {
        let raw: Raw = serde_json::from_str(include_str!("../../data/battle-v1.json"))
            .expect("the embedded battle data parses (checked by tests)");
        let mut item_types = HashMap::new();
        let items = raw
            .items
            .into_iter()
            .map(|(k, v)| {
                item_types.insert(k.clone(), v.6.clone());
                (
                    k,
                    HeldItemData {
                        id: v.0,
                        param: v.1,
                        pluck_effect: v.2,
                        fling_effect: v.3,
                        fling_power: v.4,
                        natural_gift_power: v.5,
                        berry: v.7,
                    },
                )
            })
            .collect();
        let rules: HashMap<i64, Rule> = raw.rules.into_iter().map(|r| (r.id, r)).collect();
        let mut callable: Vec<super::fighter::BMove> = raw
            .callable
            .into_iter()
            .map(|(id, name, power, pp, kind, class)| super::fighter::BMove {
                id: Some(id),
                name,
                power,
                pp,
                max_pp: pp,
                kind,
                damage_class: class,
            })
            .collect();
        // `LocalMoveCatalog.data` appends the machine moves, then the trainer-only moves, in code.
        for id in [
            92, 315, 15, 19, 57, 70, 249, 285, 431, 216, 307, 308, 338, 344, 411, 433,
        ] {
            if let Some(r) = rules.get(&id)
                && !callable.iter().any(|m| m.id == Some(id))
            {
                callable.push(super::fighter::BMove {
                    id: Some(id),
                    name: r.name.clone(),
                    power: r.power,
                    pp: r.pp,
                    max_pp: r.pp,
                    kind: r.kind.clone(),
                    damage_class: r.damage_class.clone(),
                });
            }
        }
        Data {
            catalog: Catalog::load(),
            species: raw.species,
            other_evolutions: raw.other_evolutions,
            rules,
            callable,
            move_names: raw
                .move_names
                .into_iter()
                .map(|(id, ko, en)| (id, (ko, en)))
                .collect(),
            types: raw
                .types
                .into_iter()
                .filter_map(|(k, v)| Some((k.parse().ok()?, v)))
                .collect(),
            matchups: raw
                .matchups
                .into_iter()
                .map(|(a, d, f)| ((a, d), f))
                .collect(),
            encounters: raw
                .encounters
                .into_iter()
                .map(RawEncounter::entry)
                .collect(),
            johto_encounters: raw
                .johto_encounters
                .into_iter()
                .map(RawEncounter::entry)
                .collect(),
            tiers: raw.tiers,
            sound_moves: raw.sound_moves,
            contact_moves: raw.contact_moves,
            punch_moves: raw.punch_moves,
            item_names: raw.item_names,
            weights: raw.weights,
            items,
            item_types,
            machines: raw
                .machines
                .into_iter()
                .filter_map(|(k, v)| Some((k.parse().ok()?, v)))
                .collect(),
        }
    }

    /// `johtoEncounterSpecies`: the Kanto rows, then the Johto ones.
    pub fn all_encounters(&self) -> impl Iterator<Item = &EncounterEntry> {
        self.encounters.iter().chain(&self.johto_encounters)
    }

    /// `encounterSpecies(johto: true, night:)`: only the shares inside a tier move with the hour.
    pub fn encounter_species(&self, night: Option<bool>) -> Vec<EncounterEntry> {
        self.all_encounters()
            .map(|e| {
                let mut e = e.clone();
                if let Some(night) = night {
                    let (up, down): (&[u32], &[u32]) = if night {
                        (&NIGHT_OWLS, &DAY_BUGS)
                    } else {
                        (&DAY_BUGS, &NIGHT_OWLS)
                    };
                    if up.contains(&e.dex) {
                        e.weight *= 2;
                    } else if down.contains(&e.dex) {
                        e.weight /= 2;
                    }
                }
                e
            })
            .collect()
    }

    /// `uniqueSpeciesNames(johto: true)`: the legends (Kanto five, the roamers, Lugia, Ho-Oh, Celebi), one each.
    pub fn is_unique(&self, dex: u32) -> bool {
        ROAMING_LEGEND_DEX.contains(&dex)
            || self
                .all_encounters()
                .any(|e| e.dex == dex && e.category == "L")
    }

    pub fn rule(&self, id: Option<i64>) -> Option<&Rule> {
        id.and_then(|id| self.rules.get(&id))
    }

    pub fn dex(&self, species: &str) -> Option<u32> {
        self.catalog.species(species).map(|s| s.dex)
    }

    pub fn species_name(&self, dex: u32) -> Option<&str> {
        self.catalog
            .species
            .get((dex as usize).checked_sub(1)?)
            .map(|s| s.name.as_str())
    }

    pub fn extra(&self, dex: u32) -> Option<&SpeciesExtra> {
        self.species.get((dex as usize).checked_sub(1)?)
    }

    pub fn species_types(&self, dex: u32) -> Vec<String> {
        self.types.get(&dex).cloned().unwrap_or_default()
    }

    pub fn factor(&self, attack: &str, defense: &str) -> i64 {
        self.matchups
            .get(&(attack.to_owned(), defense.to_owned()))
            .copied()
            .unwrap_or(100)
    }

    pub fn callable(&self, id: i64) -> Option<&super::fighter::BMove> {
        self.callable.iter().find(|m| m.id == Some(id))
    }

    pub fn item(&self, id: Option<&str>) -> Option<HeldItemData> {
        id.and_then(|id| self.items.get(id).copied())
    }

    pub fn natural_gift_type(&self, id: Option<&str>) -> Option<&str> {
        id.and_then(|id| self.item_types.get(id).map(String::as_str))
    }

    pub fn item_identifier(&self, id: i64) -> Option<String> {
        let mut keys: Vec<&String> = self
            .items
            .iter()
            .filter(|(_, v)| v.id == id)
            .map(|(k, _)| k)
            .collect();
        keys.sort();
        keys.first().map(|k| (*k).clone())
    }

    /// `MoveDisplayName.name(for:)`.
    pub fn move_name(&self, id: Option<i64>, fallback: &str, language: Language) -> String {
        match id.and_then(|id| self.move_names.get(&id)) {
            Some((ko, en)) => match language {
                Language::Korean => ko.clone(),
                Language::English => en.clone(),
            },
            None => {
                let hangul = fallback
                    .chars()
                    .any(|c| ('\u{AC00}'..='\u{D7A3}').contains(&c));
                if hangul {
                    fallback.to_owned()
                } else {
                    language.s("알 수 없는 기술")
                }
            }
        }
    }

    /// `PokemonDisplayName.name(for:)`.
    pub fn species_display(&self, species: &str, language: Language) -> String {
        let Some(entry) = self.catalog.species(species) else {
            return species.to_owned();
        };
        match language {
            Language::Korean => entry.korean.clone(),
            Language::English => self
                .extra(entry.dex)
                .map_or_else(|| species.to_owned(), |e| e.english.clone()),
        }
    }

    /// `LocalStatusEffect.abilityName`.
    pub fn ability_name(&self, identifier: &str, language: Language) -> String {
        match self
            .catalog
            .abilities
            .iter()
            .find(|a| a.identifier == identifier)
        {
            Some(a) => match language {
                Language::Korean => a.name.clone(),
                Language::English => a.english.clone(),
            },
            None => language.s("특성"),
        }
    }

    pub fn ability_by_id(&self, id: i64) -> Option<&crate::pokemon::Ability> {
        self.catalog
            .abilities
            .iter()
            .find(|a| i64::from(a.id) == id)
    }

    /// `LocalHeldItems.name`: the bag item's name, else the HGSS item name.
    pub fn held_item_name(&self, id: &str, language: Language) -> String {
        crate::items::catalog()
            .into_iter()
            .find(|i| i.sprite == id)
            .map(|i| i.name(language).to_owned())
            .or_else(|| self.item_names.get(id).cloned())
            .unwrap_or_else(|| id.to_owned())
    }
}
