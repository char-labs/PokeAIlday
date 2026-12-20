//! A Pokémon as the macOS app writes it (`GamePokemon` JSON), and the conversion to and from this app's
//! `PartyPokemon`. Fields this app does not model are kept as they came (`other`), so nothing is lost passing
//! through; what the other app sends is checked by `legality` before it is kept.

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

use crate::battle::data::Data;
use crate::growth::Pet;
use crate::pokemon::{Catalog, MoveSlot, PartyPokemon};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GamePokemon {
    pub id: String,
    pub hp: i64,
    pub moves: Vec<GameMove>,
    pub progression: Progression,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ability: Option<GameAbility>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub held_item: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub learning: Option<Learning>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nickname: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub server_stats: Option<ServerStats>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub status: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub shiny: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub capture_ball: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unown_form: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub effort_values: Option<Vec<i64>>,
    /// Battle-only state and anything newer than this app.
    #[serde(flatten)]
    pub other: Map<String, Value>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GameMove {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub move_id: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub display_name: Option<String>,
    #[serde(default, rename = "type", skip_serializing_if = "Option::is_none")]
    pub kind: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub damage_class: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub supported: Option<bool>,
    pub name: String,
    pub power: i64,
    pub pp: i64,
    #[serde(rename = "maxPP")]
    pub max_pp: i64,
    #[serde(rename = "basePP")]
    pub base_pp: i64,
    pub pp_ups: i64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GameAbility {
    pub ability_id: i64,
    pub catalog_version: String,
    pub dex_number: i64,
    pub display_name: String,
    pub identifier: String,
    pub slot: i64,
    pub supported: bool,
    #[serde(flatten)]
    pub other: Map<String, Value>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Learning {
    pub catalog_version: String,
    pub level: i64,
    pub species: i64,
    pub processed: Vec<i64>,
    pub pending: Vec<GameMove>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerStats {
    pub catalog_version: String,
    pub dex_number: i64,
    pub ivs: Vec<i64>,
    pub nature: String,
    pub values: Vec<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub capture_rate: Option<i64>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Progression {
    pub profile: Profile,
    #[serde(default)]
    pub learned_moves: Vec<String>,
    #[serde(default)]
    pub processed_token_count: i64,
    #[serde(default)]
    pub queued_level_ups: Vec<i64>,
    #[serde(default)]
    pub suppresses_evolution_for_current_batch: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pending_evolution: Option<PendingEvolution>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub remaining_tokens: Option<i64>,
    /// 0-255; macOS reads a missing value as the friendship grown since Lv.5.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub friendship: Option<i64>,
    /// `EvolutionStats`: the IVs, nature and effort values Tyrogue's evolution compares.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub evolution_stats: Option<EvolutionStats>,
    #[serde(flatten)]
    pub other: Map<String, Value>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EvolutionStats {
    pub ivs: Vec<i64>,
    pub nature: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub effort_values: Option<Vec<i64>>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Profile {
    pub experience: i64,
    pub level: i64,
    pub species_name: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PendingEvolution {
    pub source_species_name: String,
    pub target_species_name: String,
    pub level: i64,
}

/// A move as `GameMove` writes it (`applyLocalSupport`), from `LocalMoveCatalog.data` (the catalogue with the
/// machine and trainer-only moves after it).
pub fn game_move(data: &Data, slot: MoveSlot) -> Option<GameMove> {
    let m = data.callable(i64::from(slot.id))?;
    let base = m.pp;
    let step = (base / 5).max(1);
    Some(GameMove {
        move_id: Some(i64::from(slot.id)),
        display_name: Some(data.move_name(m.id, &m.name, crate::l10n::Language::Korean)),
        kind: Some(m.kind.clone()),
        damage_class: Some(m.damage_class.clone()),
        supported: Some(true),
        name: m.name.clone(),
        power: m.power,
        pp: i64::from(slot.pp),
        max_pp: i64::from(slot.max_pp),
        base_pp: base,
        pp_ups: ((i64::from(slot.max_pp) - base) / step).clamp(0, 3),
    })
}

/// This app's party Pokémon as the macOS app writes it; None without its species and level.
pub fn to_game(p: &PartyPokemon, catalog: &Catalog, data: &Data) -> Option<GamePokemon> {
    let growth = p.growth.as_ref()?;
    let species = catalog.species(&growth.species)?;
    let level = growth.level;
    let stats = p.stats(catalog, &species.name, level)?;
    let ability = species
        .abilities
        .iter()
        .find(|a| a.0 == p.ability_slot)
        .and_then(|&(slot, id)| {
            let a = catalog.abilities.iter().find(|a| a.id == id)?;
            Some(GameAbility {
                ability_id: i64::from(id),
                catalog_version: "local-abilities-v1".into(),
                dex_number: i64::from(species.dex),
                display_name: a.name.clone(),
                identifier: a.identifier.clone(),
                slot: i64::from(slot),
                supported: true,
                other: Map::new(),
            })
        });
    let full = |id: u16| {
        let pp = u8::try_from(data.callable(i64::from(id))?.pp).ok()?;
        game_move(data, MoveSlot { id, pp, max_pp: pp })
    };
    Some(GamePokemon {
        id: p.id.to_uppercase(),
        hp: i64::from(p.hp),
        moves: p
            .moves
            .iter()
            .filter_map(|m| game_move(data, m.clone()))
            .collect(),
        progression: Progression {
            profile: Profile {
                experience: i64::from(growth.experience),
                level: i64::from(level),
                species_name: species.name.clone(),
            },
            learned_moves: Vec::new(),
            processed_token_count: 0,
            queued_level_ups: Vec::new(),
            suppresses_evolution_for_current_batch: false,
            pending_evolution: p.pending_evolution.as_ref().map(|target| PendingEvolution {
                source_species_name: species.name.clone(),
                target_species_name: target.clone(),
                level: i64::from(level),
            }),
            remaining_tokens: (growth.remaining_tokens > 0)
                .then(|| i64::try_from(growth.remaining_tokens).unwrap_or(i64::MAX)),
            friendship: p.friendship.map(i64::from),
            evolution_stats: Some(EvolutionStats {
                ivs: p.ivs.iter().map(|&v| i64::from(v)).collect(),
                nature: p.nature.clone(),
                effort_values: p.effort_values.map(|e| e.to_vec()),
            }),
            other: Map::new(),
        },
        ability,
        held_item: p.held_item.clone(),
        learning: Some(Learning {
            catalog_version: "hgss-local-v1".into(),
            level: i64::from(level),
            species: i64::from(species.dex),
            processed: p.processed_moves.iter().map(|&m| i64::from(m)).collect(),
            pending: p.pending_moves.iter().filter_map(|&m| full(m)).collect(),
        }),
        nickname: p.nickname.clone(),
        server_stats: Some(ServerStats {
            catalog_version: "local-v1".into(),
            dex_number: i64::from(species.dex),
            ivs: p.ivs.iter().map(|&v| i64::from(v)).collect(),
            nature: p.nature.clone(),
            values: stats.iter().map(|&v| i64::from(v)).collect(),
            capture_rate: Some(data.extra(species.dex).map_or(120, |e| e.capture_rate)),
        }),
        status: p.status.clone(),
        shiny: p.shiny.then_some(true),
        capture_ball: p.capture_ball.clone(),
        unown_form: p.unown_form.clone(),
        effort_values: p.effort_values.map(|e| e.to_vec()),
        other: Map::new(),
    })
}

/// A macOS Pokémon as this app keeps it. Checks nothing: run `legality` on one from another app first.
pub fn from_game(g: &GamePokemon) -> Option<PartyPokemon> {
    let stats = g.server_stats.as_ref()?;
    let small = |v: i64| u32::try_from(v).ok();
    let byte = |v: i64| u8::try_from(v).ok();
    let ivs: Vec<u32> = stats.ivs.iter().map(|&v| small(v)).collect::<Option<_>>()?;
    let profile = &g.progression.profile;
    Some(PartyPokemon {
        id: g.id.clone(),
        ivs: ivs.try_into().ok()?,
        nature: stats.nature.clone(),
        ability_slot: g.ability.as_ref().and_then(|a| byte(a.slot)).unwrap_or(1),
        hp: small(g.hp)?,
        moves: g
            .moves
            .iter()
            .map(|m| {
                Some(MoveSlot {
                    id: u16::try_from(m.move_id?).ok()?,
                    pp: byte(m.pp)?,
                    max_pp: byte(m.max_pp)?,
                })
            })
            .collect::<Option<_>>()?,
        processed_moves: g
            .learning
            .as_ref()
            .map(|l| {
                l.processed
                    .iter()
                    .filter_map(|&m| u16::try_from(m).ok())
                    .collect()
            })
            .unwrap_or_default(),
        pending_moves: g
            .learning
            .as_ref()
            .map(|l| {
                l.pending
                    .iter()
                    .filter_map(|m| u16::try_from(m.move_id?).ok())
                    .collect()
            })
            .unwrap_or_default(),
        nickname: g.nickname.clone(),
        held_item: g.held_item.clone(),
        status: g.status.clone(),
        growth: Some(Pet {
            species: profile.species_name.clone(),
            level: small(profile.level)?,
            experience: small(profile.experience)?,
            remaining_tokens: g
                .progression
                .remaining_tokens
                .and_then(|t| u64::try_from(t).ok())
                .unwrap_or(0),
        }),
        shiny: g.shiny == Some(true),
        capture_ball: g.capture_ball.clone(),
        unown_form: g.unown_form.clone(),
        effort_values: g
            .effort_values
            .as_ref()
            .and_then(|e| e.clone().try_into().ok()),
        pending_evolution: g
            .progression
            .pending_evolution
            .as_ref()
            .map(|e| e.target_species_name.clone()),
        evolution_stopped_at: None,
        friendship: g.progression.friendship.map(|f| f.clamp(0, 255) as u8),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(name: &str) -> Value {
        let path = format!("{}/data/fixtures/{name}", env!("CARGO_MANIFEST_DIR"));
        serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json")
    }

    /// The macOS app's Pokémon read into this app and written back give the same JSON, field for field.
    #[test]
    fn macos_pokemon_round_trip_through_this_app() {
        let (catalog, data) = (Catalog::load(), Data::load());
        let Value::Array(samples) = fixture("game-pokemon.json") else {
            panic!("an array")
        };
        assert_eq!(samples.len(), 6);
        for sample in samples {
            let game: GamePokemon = serde_json::from_value(sample.clone()).expect("reads");
            assert_eq!(
                serde_json::to_value(&game).expect("writes"),
                sample,
                "as read"
            );
            let party = from_game(&game).expect("converts");
            let back = to_game(&party, &catalog, &data).expect("converts back");
            assert_eq!(
                serde_json::to_value(&back).expect("writes"),
                sample,
                "{}",
                game.progression.profile.species_name
            );
        }
    }
}
