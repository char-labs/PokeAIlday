//! macOS `PokemonLegality`: a Pokémon from another app is rebuilt from this app's own catalogue, or refused.
//! Only the choices a player can make are kept (species, level, IVs, nature, ability slot, which moves, remaining
//! PP and PP Ups), and each must be one the game allows.

use std::collections::HashSet;

use serde_json::Map;

use super::pokemon::{GameAbility, GameMove, GamePokemon, Learning, ServerStats, game_move};
use crate::battle::data::Data;
use crate::pokemon::{Catalog, MoveSlot, Random};

const HISTORY_LIMIT: usize = 512;
const NICKNAME_LIMIT: usize = 10;
const VOLT_TACKLE: i64 = 344;
const PIKACHU: u32 = 25;
/// The last species apps before the Johto species know.
pub const KANTO_APPS_LAST_DEX: u32 = 151;
const SMEARGLE: u32 = 235;

/// `LocalAbilityEffects.supported`.
const SUPPORTED_ABILITIES: &[&str] = &[
    "battle-armor",
    "shell-armor",
    "volt-absorb",
    "water-absorb",
    "flash-fire",
    "levitate",
    "soundproof",
    "mold-breaker",
    "dry-skin",
    "overgrow",
    "blaze",
    "torrent",
    "swarm",
    "guts",
    "thick-fat",
    "adaptability",
    "technician",
    "tinted-lens",
    "filter",
    "sniper",
    "skill-link",
    "rock-head",
    "compound-eyes",
    "swift-swim",
    "chlorophyll",
    "limber",
    "insomnia",
    "vital-spirit",
    "immunity",
    "water-veil",
    "own-tempo",
    "inner-focus",
    "clear-body",
    "keen-eye",
    "hyper-cutter",
    "shield-dust",
    "serene-grace",
    "pressure",
    "stench",
    "sturdy",
    "damp",
    "sand-veil",
    "static",
    "oblivious",
    "cloud-nine",
    "intimidate",
    "effect-spore",
    "synchronize",
    "natural-cure",
    "lightning-rod",
    "illuminate",
    "trace",
    "poison-point",
    "magnet-pull",
    "early-bird",
    "flame-body",
    "run-away",
    "pickup",
    "cute-charm",
    "sticky-hold",
    "shed-skin",
    "liquid-ooze",
    "arena-trap",
    "tangled-feet",
    "rivalry",
    "anger-point",
    "download",
    "iron-fist",
    "hydration",
    "magic-guard",
    "no-guard",
    "leaf-guard",
    "forewarn",
    "scrappy",
    "reckless",
    // Johto species (plan 2026-12-17-johto-stage2-foundation Task 6).
    "speed-boost",
    "suction-cups",
    "shadow-tag",
    "huge-power",
    "magma-armor",
    "sand-stream",
    "hustle",
    "steadfast",
    "snow-cloak",
    "gluttony",
    "solar-power",
    "quick-feet",
    "super-luck",
    "frisk",
];

/// Battle-only keys a Pokémon in a battle can carry; any of them makes it refused, or dropped.
const REFUSED: &[&str] = &["temporaryBattleForm", "battleSubstitute", "battleVanished"];
const DROPPED: &[&str] = &[
    "battleTypes",
    "battleSpeciesName",
    "battleGender",
    "knockedOffItem",
];

pub fn ability_supported(identifier: &str) -> bool {
    SUPPORTED_ABILITIES.contains(&identifier)
}

/// The stats macOS keeps (`localStats`), effort values included.
pub fn local_stats(
    base: [u32; 6],
    ivs: &[i64],
    evs: Option<&[i64]>,
    nature: (usize, usize),
    level: i64,
) -> Vec<i64> {
    (0..6)
        .map(|i| {
            let raw = (2 * i64::from(base[i]) + ivs[i] + evs.map_or(0, |e| e[i]) / 4) * level / 100;
            if i == 0 {
                return raw + level + 10;
            }
            let factor = match nature {
                (up, down) if up == down => 100,
                (up, _) if up == i => 110,
                (_, down) if down == i => 90,
                _ => 100,
            };
            (raw + 5) * factor / 100
        })
        .collect()
}

fn legal_effort(evs: &[i64]) -> bool {
    evs.len() == 6 && evs.iter().all(|e| (0..=255).contains(e)) && evs.iter().sum::<i64>() <= 510
}

fn max_hp(pet: &GamePokemon) -> i64 {
    pet.server_stats
        .as_ref()
        .and_then(|s| s.values.first().copied())
        .unwrap_or(20 + pet.progression.profile.level * 2)
}

/// `LocalGameSaveStore.isLegal(_ pet:)`.
fn is_legal(pet: &GamePokemon, catalog: &Catalog) -> bool {
    let profile = &pet.progression.profile;
    (1..=100).contains(&profile.level)
        && catalog.species(&profile.species_name).is_some()
        && (0..=10_000).contains(&profile.experience)
        && profile.level <= 5.max(profile.experience / 100)
        && pet.hp >= 0
        && pet.hp <= max_hp(pet)
        && pet.moves.len() <= 4
        && pet.unown_form.as_deref().is_none_or(|f| {
            profile.species_name == "Unown" && crate::battle::unown::FORMS.contains(&f)
        })
        && pet
            .moves
            .iter()
            .all(|m| m.pp >= 0 && m.pp <= m.max_pp && m.max_pp > 0 && m.max_pp <= 100)
        && pet.server_stats.as_ref().is_none_or(|s| {
            s.values.len() == 6
                && s.ivs.len() == 6
                && s.ivs.iter().all(|v| (0..=31).contains(v))
                && s.values.iter().all(|v| (1..=1000).contains(v))
        })
}

/// The species and every earlier stage it can have evolved from in this game, without stages above `last_dex`.
/// Follows the catalogue's `evolves_from` only, so baby Pokémon (Pichu before Pikachu) count as earlier stages.
pub fn lineage(dex: u32, last_dex: u32, catalog: &Catalog) -> HashSet<u32> {
    let mut result = HashSet::from([dex]);
    let mut current = dex;
    while let Some(earlier) = catalog
        .species
        .iter()
        .find(|s| s.dex == current)
        .and_then(|s| s.evolves_from)
        && earlier <= last_dex
        && result.insert(earlier)
    {
        current = earlier;
    }
    result
}

/// Level-up moves of the species or an earlier stage, up to `level`.
pub fn level_up_moves(lineage: &HashSet<u32>, level: i64, catalog: &Catalog) -> HashSet<i64> {
    catalog
        .species
        .iter()
        .filter(|s| lineage.contains(&s.dex))
        .flat_map(|s| s.learnset.iter())
        .filter(|(l, _)| i64::from(*l) <= level)
        .map(|(_, m)| i64::from(*m))
        .collect()
}

/// TM and HM moves the game can teach that the species or an earlier stage is compatible with.
pub fn machine_moves(lineage: &HashSet<u32>, data: &Data) -> HashSet<i64> {
    crate::items::catalog()
        .iter()
        .filter_map(|i| i.machine_move)
        .filter(|id| data.callable(i64::from(*id)).is_some())
        .filter(|id| {
            data.machines
                .get(id)
                .is_some_and(|dex| dex.iter().any(|d| lineage.contains(d)))
        })
        .map(i64::from)
        .collect()
}

/// `MoveDisplayName.moveID(for:)`: by English or Korean name, letters and digits only, case ignored.
fn move_id(name: &str, data: &Data) -> Option<i64> {
    let key = |v: &str| {
        v.to_lowercase()
            .chars()
            .filter(|c| c.is_alphanumeric())
            .collect::<String>()
    };
    let wanted = key(name);
    let renamed = [
        ("vicegrip", "visegrip"),
        ("faintattack", "feintattack"),
        ("hijumpkick", "highjumpkick"),
        ("smellingsalt", "smellingsalts"),
    ];
    let wanted = renamed
        .iter()
        .find(|r| r.0 == wanted)
        .map_or(wanted.clone(), |r| r.1.to_string());
    // Every move this app can keep is in `callable`, so a name found nowhere else is refused either way.
    data.callable
        .iter()
        .filter_map(|m| Some((m.id?, m)))
        .find(|(id, m)| {
            key(&m.name) == wanted
                || key(&data.move_name(Some(*id), &m.name, crate::l10n::Language::Korean)) == wanted
        })
        .map(|(id, _)| id)
}

/// The move as this app defines it, keeping only the remaining PP and the PP Ups within the game's limits.
fn rebuilt(
    claimed: &GameMove,
    allowed: &HashSet<i64>,
    fresh: bool,
    data: &Data,
) -> Option<GameMove> {
    let id = claimed.move_id.or_else(|| move_id(&claimed.name, data))?;
    if !allowed.contains(&id) || !(0..=3).contains(&claimed.pp_ups) {
        return None;
    }
    let base = u8::try_from(data.callable(id)?.pp).ok()?;
    let slot = MoveSlot {
        id: u16::try_from(id).ok()?,
        pp: base,
        max_pp: base,
    };
    let mut m = game_move(data, slot)?;
    if fresh {
        return (claimed.pp_ups == 0).then_some(m);
    }
    m.pp_ups = claimed.pp_ups;
    m.max_pp = m.base_pp + (m.base_pp / 5) * m.pp_ups;
    if !(0..=m.max_pp).contains(&claimed.pp) || claimed.max_pp != m.max_pp {
        return None;
    }
    m.pp = claimed.pp;
    Some(m)
}

/// FNV-1a of the ID's text, the seed macOS draws a stat-less Pokémon's IVs, nature and ability from.
fn id_seed(id: &str) -> u64 {
    id.bytes().fold(1_469_598_103_934_665_603u64, |h, b| {
        (h ^ u64::from(b)).wrapping_mul(1_099_511_628_211)
    })
}

fn ability(catalog: &Catalog, dex: u32, slot: u8, id: u16) -> Option<GameAbility> {
    let a = catalog.abilities.iter().find(|a| a.id == id)?;
    Some(GameAbility {
        ability_id: i64::from(id),
        catalog_version: "local-abilities-v1".into(),
        dex_number: i64::from(dex),
        display_name: a.name.clone(),
        identifier: a.identifier.clone(),
        slot: i64::from(slot),
        supported: ability_supported(&a.identifier),
        other: Map::new(),
    })
}

/// `PokemonLegality.verified`: the Pokémon as this app rebuilds it, or None.
pub fn verified(pet: &GamePokemon, catalog: &Catalog, data: &Data) -> Option<GamePokemon> {
    verified_through(pet, 251, catalog, data)
}

/// Whether an app from before the Johto species would accept it: #1-151 and what they learn there.
pub fn readable_by_kanto_apps(pet: &GamePokemon, catalog: &Catalog, data: &Data) -> bool {
    verified_through(pet, KANTO_APPS_LAST_DEX, catalog, data).is_some()
}

/// `last_dex` checks the Pokémon as an app that knows only species up to it would (151: apps before the Johto species).
pub fn verified_through(
    pet: &GamePokemon,
    last_dex: u32,
    catalog: &Catalog,
    data: &Data,
) -> Option<GamePokemon> {
    let profile = &pet.progression.profile;
    let species = catalog
        .species(&profile.species_name)
        .filter(|s| s.dex <= last_dex)?;
    let items = data
        .item_names
        .contains_key(pet.held_item.as_deref().unwrap_or(""));
    if !is_legal(pet, catalog)
        || REFUSED.iter().any(|k| pet.other.contains_key(*k))
        || pet
            .nickname
            .as_ref()
            .is_some_and(|n| n.chars().count() > NICKNAME_LIMIT)
        || (pet.held_item.is_some() && !items)
        || pet.effort_values.as_ref().is_some_and(|e| !legal_effort(e))
    {
        return None;
    }
    let mut result = pet.clone();
    for key in DROPPED {
        result.other.remove(*key);
    }
    let capture_rate = data.extra(species.dex).map_or(120, |e| e.capture_rate);
    let nature_of = |name: &str| catalog.natures.iter().find(|n| n.0 == name);
    if let Some(claimed) = &pet.server_stats {
        if claimed.ivs.len() != 6 || !claimed.ivs.iter().all(|v| (0..=31).contains(v)) {
            return None;
        }
        let nature = nature_of(&claimed.nature)?;
        result.server_stats = Some(ServerStats {
            catalog_version: "local-v1".into(),
            dex_number: i64::from(species.dex),
            ivs: claimed.ivs.clone(),
            nature: nature.0.clone(),
            values: local_stats(
                species.base,
                &claimed.ivs,
                pet.effort_values.as_deref(),
                (nature.1, nature.2),
                profile.level,
            ),
            capture_rate: Some(capture_rate),
        });
        if result.hp > max_hp(&result) {
            return None;
        }
        result.ability = if species.abilities.is_empty() {
            None
        } else {
            let claimed = pet.ability.as_ref().map(|a| a.ability_id);
            let &(slot, id) = species
                .abilities
                .iter()
                .find(|a| Some(i64::from(a.1)) == claimed)?;
            Some(ability(catalog, species.dex, slot, id)?)
        };
    } else {
        // A Pokémon without stats (a save from before they were stored) gets them here, drawn from its ID.
        pet.learning.as_ref()?;
        let mut random = Random(id_seed(&pet.id));
        let ivs: Vec<i64> = (0..6).map(|_| random.next(32) as i64).collect();
        let nature = &catalog.natures[random.next(catalog.natures.len())];
        result.progression.evolution_stats = Some(super::pokemon::EvolutionStats {
            ivs: ivs.clone(),
            nature: nature.0.clone(),
            effort_values: pet.effort_values.clone(),
        });
        result.server_stats = Some(ServerStats {
            catalog_version: "local-v1".into(),
            dex_number: i64::from(species.dex),
            ivs: ivs.clone(),
            nature: nature.0.clone(),
            values: local_stats(
                species.base,
                &ivs,
                pet.effort_values.as_deref(),
                (nature.1, nature.2),
                profile.level,
            ),
            capture_rate: Some(capture_rate),
        });
        result.ability = if species.abilities.is_empty() {
            None
        } else {
            let (slot, id) = species.abilities[random.next(species.abilities.len())];
            ability(catalog, species.dex, slot, id)
        };
        result.hp = if pet.hp == 0 { 0 } else { max_hp(&result) };
    }

    let lineage = lineage(species.dex, last_dex, catalog);
    let level_up = level_up_moves(&lineage, profile.level, catalog);
    let mut teachable: HashSet<i64> = level_up
        .union(&machine_moves(&lineage, data))
        .copied()
        .collect();
    if lineage.contains(&PIKACHU) && profile.level >= 20 {
        teachable.insert(VOLT_TACKLE);
    }
    // What Smeargle can learn by Sketch: every move but Struggle, Sketch and Chatter (`BtlCmd_TrySketch`).
    if lineage.contains(&SMEARGLE) {
        teachable.extend(
            data.callable
                .iter()
                .filter_map(|m| m.id)
                .filter(|id| ![165, 166, 448].contains(id)),
        );
    }
    if !(1..=4).contains(&pet.moves.len()) {
        return None;
    }
    let mut moves: Vec<GameMove> = Vec::new();
    for claimed in &pet.moves {
        let m = rebuilt(claimed, &teachable, false, data)?;
        if moves.iter().any(|k| k.move_id == m.move_id) {
            return None;
        }
        moves.push(m);
    }
    result.moves = moves;

    if let Some(learning) = &pet.learning {
        if !u32::try_from(learning.species).is_ok_and(|s| lineage.contains(&s))
            || !(1..=profile.level).contains(&learning.level)
            || learning.processed.len() > HISTORY_LIMIT
            || learning.pending.len() > HISTORY_LIMIT
        {
            return None;
        }
        let pending = learning
            .pending
            .iter()
            .map(|m| rebuilt(m, &level_up, true, data))
            .collect::<Option<Vec<_>>>()?;
        result.learning = Some(Learning {
            pending,
            ..learning.clone()
        });
    }
    Some(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    /// macOS `CrossPlatformFixtureTests.legalityCases`: every forged or unusual Pokémon is kept or refused as
    /// the macOS app does, and what is kept is the same, field for field.
    #[test]
    fn legality_matches_macos() {
        let (catalog, data) = (Catalog::load(), Data::load());
        let path = format!(
            "{}/data/fixtures/legality-cases.json",
            env!("CARGO_MANIFEST_DIR")
        );
        let cases: Vec<Value> =
            serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json");
        assert!(cases.len() > 30);
        let mut wrong = Vec::new();
        for case in cases {
            let name = case["name"].as_str().unwrap_or_default().to_string();
            let pet: GamePokemon = serde_json::from_value(case["pokemon"].clone()).expect("reads");
            let got =
                verified(&pet, &catalog, &data).map(|p| serde_json::to_value(p).expect("writes"));
            let want = case.get("verified").cloned().filter(|v| !v.is_null());
            if got != want {
                wrong.push(format!("{name}: got {got:?}\nwant {want:?}"));
            }
        }
        assert!(wrong.is_empty(), "{}", wrong.join("\n\n"));
    }

    /// `everySpeciesAsTheGameMakesItPassesUnchanged`, on the macOS samples.
    #[test]
    fn macos_samples_pass_unchanged() {
        let (catalog, data) = (Catalog::load(), Data::load());
        let path = format!("{}/data/fixtures/legality.json", env!("CARGO_MANIFEST_DIR"));
        let want: Vec<Value> =
            serde_json::from_slice(&std::fs::read(&path).expect("fixture")).expect("json");
        let path = format!(
            "{}/data/fixtures/game-pokemon.json",
            env!("CARGO_MANIFEST_DIR")
        );
        let samples: Vec<GamePokemon> =
            serde_json::from_slice(&std::fs::read(path).expect("fixture")).expect("json");
        for (pet, want) in samples.iter().zip(want) {
            let got =
                verified(pet, &catalog, &data).map(|p| serde_json::to_value(p).expect("writes"));
            assert_eq!(got, Some(want), "{}", pet.progression.profile.species_name);
        }
    }
}
