//! Party Pokémon, ported from macOS `GamePokemon` with `refreshLocalStats` and `reconcileLocalMoves`
//! (spec 2026-12-12 P2). The catalog (`data/catalog-v1.json`, from `scripts/gen-catalog.py`) is parsed when
//! needed and dropped after, so the pet keeps none of it at rest.

use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
pub struct Catalog {
    pub species: Vec<Species>,
    /// Identifier, raised stat, lowered stat (equal: neutral), Korean and English names.
    pub natures: Vec<(String, usize, usize, String, String)>,
    /// `BattleExperienceCatalog.growthTables`: total experience at each level 0…100.
    pub growth_tables: std::collections::HashMap<String, Vec<u32>>,
    pub moves: Vec<Move>,
    pub abilities: Vec<Ability>,
}

#[derive(Deserialize)]
pub struct Species {
    pub dex: u32,
    pub name: String,
    pub korean: String,
    pub growth: String,
    pub base: [u32; 6],
    pub types: Vec<String>,
    /// Level and move id, in the catalog's order.
    pub learnset: Vec<(u32, u16)>,
    /// Ability slot and ability id.
    pub abilities: Vec<(u8, u16)>,
    /// Eighths female; -1 genderless.
    pub gender_rate: i32,
    /// `KantoSpecies.evolution`: target dex and minimum level.
    #[serde(default)]
    pub evolution: Option<(u32, u32)>,
    /// PokeAPI `evolves_from_species_id` (`PokemonLegality.lineage`).
    #[serde(default)]
    pub evolves_from: Option<u32>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Move {
    pub move_id: u16,
    pub name: String,
    pub display_name: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub damage_class: String,
    pub power: u32,
    pub pp: u8,
    pub english: String,
}

#[derive(Deserialize)]
pub struct Ability {
    pub id: u16,
    pub identifier: String,
    pub name: String,
    pub description: String,
    pub english: String,
    pub english_description: String,
}

impl Catalog {
    pub fn load() -> Catalog {
        serde_json::from_str(include_str!("../data/catalog-v1.json"))
            .expect("the embedded catalog parses (checked by tests)")
    }

    pub fn species(&self, name: &str) -> Option<&Species> {
        self.species.iter().find(|s| s.name == name)
    }

    pub fn move_by_id(&self, id: u16) -> Option<&Move> {
        self.moves.iter().find(|m| m.move_id == id)
    }

    /// `PetProgression.experienceOnGrowthCurve` with no battle carry: the curve's total, what is left to the
    /// next level and the fraction of the level done, from the 100-points-a-level progress.
    pub fn experience(
        &self,
        species: &str,
        level: u32,
        experience: u32,
    ) -> Option<(u32, u32, f64)> {
        let table = self.growth_tables.get(&self.species(species)?.growth)?;
        let earned = level.max(experience / 100).min(100);
        let at = |l: u32| table.get(l as usize).copied();
        let span = if earned == 100 {
            0
        } else {
            at(earned + 1)? - at(earned)?
        };
        let percent = experience.saturating_sub(earned * 100).min(99);
        let raw = span * percent / 100;
        let total = at(earned)? + raw;
        if level < earned {
            return Some((total, 0, 1.0));
        }
        let fraction = if span > 0 {
            f64::from(raw) / f64::from(span)
        } else {
            0.0
        };
        Some((total, span - raw, fraction))
    }
}

/// macOS `LocalBattleRandom` (SplitMix64).
pub struct Random(pub u64);

impl Random {
    pub fn next(&mut self, upper: usize) -> usize {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut v = self.0;
        v = (v ^ (v >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        v = (v ^ (v >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        ((v ^ (v >> 31)) % upper.max(1) as u64) as usize
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct MoveSlot {
    pub id: u16,
    pub pp: u8,
    pub max_pp: u8,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Gender {
    Male,
    Female,
    Genderless,
}

/// What the save keeps per Pokémon beyond species, level and experience (which stay in `growth::Pet` for
/// the one Pokémon the Windows pet has until capture arrives in W4).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PartyPokemon {
    /// A UUID; its last byte decides the gender as on macOS.
    pub id: String,
    pub ivs: [u32; 6],
    pub nature: String,
    pub ability_slot: u8,
    pub hp: u32,
    pub moves: Vec<MoveSlot>,
    /// Level-up moves already offered or known (`MoveLearningState.processed`).
    #[serde(default)]
    pub processed_moves: Vec<u16>,
    /// Level-up moves waiting for the player (`MoveLearningState.pending`).
    #[serde(default)]
    pub pending_moves: Vec<u16>,
    #[serde(default)]
    pub nickname: Option<String>,
    #[serde(default)]
    pub held_item: Option<String>,
    #[serde(default)]
    pub status: Option<String>,
    /// Species, level and experience of a member other than the lead, whose own live in `GameSave.pet`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub growth: Option<crate::growth::Pet>,
    /// `GamePokemon.isShiny`, `captureBall` and `effortValues`, from W4's captures.
    #[serde(default)]
    pub shiny: bool,
    #[serde(default)]
    pub capture_ball: Option<String>,
    /// `unownForm`: Unown only; None reads as A.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unown_form: Option<String>,
    #[serde(default)]
    pub effort_values: Option<[i64; 6]>,
    /// `PetProgression.pendingEvolution`: the species it evolves into once the scene plays.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pending_evolution: Option<String>,
    /// The level at which the player stopped the last evolution (`suppressesEvolutionForCurrentBatch`): it is
    /// not asked again until the next level.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub evolution_stopped_at: Option<u32>,
    /// `PetProgression.friendship` (0-255). None: a Pokémon from before it, read as `grown_friendship`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub friendship: Option<u8>,
}

/// `sFriendshipModTable` steps for the 0-99, 100-199 and 200-255 tiers.
pub type FriendshipStep = (i32, i32, i32);
/// `FRIENDSHIP_EVENT_GROW_LEVEL` and VITAMIN.
pub const FRIENDSHIP_LEVEL_UP: FriendshipStep = (5, 3, 2);

/// `PetProgression.baseFriendshipByDex`: `personal.json` base friendship where it is not 70.
pub fn base_friendship(dex: u32) -> u8 {
    match dex {
        35 | 36 | 113 | 173 | 242 => 140,
        150 | 249 | 250 => 0,
        151 | 251 => 100,
        144..=149 | 197 | 198 | 200 | 215 | 228 | 229 | 243..=248 => 35,
        _ => 70,
    }
}

/// `PetProgression.friendshipChange`.
pub fn friendship_change(current: u8, (low, middle, high): FriendshipStep) -> u8 {
    let c = i32::from(current);
    let step = if c < 100 {
        low
    } else if c < 200 {
        middle
    } else {
        high
    };
    (c + step).clamp(0, 255) as u8
}

/// User decision 2026-12-17: a Pokémon from before friendship counts every level since Lv.5 as a level-up.
pub fn grown_friendship(dex: u32, level: u32) -> u8 {
    (6..=level).fold(base_friendship(dex), |v, _| {
        friendship_change(v, FRIENDSHIP_LEVEL_UP)
    })
}

/// HGSS EVO_FRIENDSHIP (220 or more): Golbat, Chansey, Pichu, Cleffa, Igglybuff, Togepi. Eevee by the hour.
pub const FRIENDSHIP_EVOLUTIONS: [(u32, u32); 6] = [
    (42, 169),
    (113, 242),
    (172, 25),
    (173, 35),
    (174, 39),
    (175, 176),
];

/// `KantoSpecies.heldItemTradeEvolutions`: traded while holding the item, which is used up.
pub const HELD_ITEM_TRADE_EVOLUTIONS: [(u32, &str, u32); 6] = [
    (61, "kings-rock", 186),
    (79, "kings-rock", 199),
    (95, "metal-coat", 208),
    (123, "metal-coat", 212),
    (117, "dragon-scale", 230),
    (137, "up-grade", 233),
];

/// The hour on this PC's clock (`EVO_FRIENDSHIP_DAY`/`_NIGHT` read local time).
pub fn local_hour() -> u32 {
    #[cfg(windows)]
    {
        let mut now = windows_sys::Win32::Foundation::SYSTEMTIME::default();
        // SAFETY: fills a struct we own.
        unsafe { windows_sys::Win32::System::SystemInformation::GetLocalTime(&mut now) };
        u32::from(now.wHour)
    }
    #[cfg(not(windows))]
    {
        let secs = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_secs());
        (secs / 3_600 % 24) as u32
    }
}

/// `PetProgression.levelUpTarget`: the dex `dex` evolves into by levelling to `level`, given its friendship,
/// the time of day and (Tyrogue) its stats at that level.
pub fn level_up_target(
    catalog: &Catalog,
    dex: u32,
    level: u32,
    friendship: u8,
    night: bool,
    stats: Option<[u32; 6]>,
) -> Option<u32> {
    if friendship >= 220 {
        if let Some(&(_, target)) = FRIENDSHIP_EVOLUTIONS.iter().find(|e| e.0 == dex) {
            return Some(target);
        }
        if dex == 133 {
            return Some(if night { 197 } else { 196 });
        }
    }
    if let Some((target, minimum)) = catalog.species.get(dex as usize - 1)?.evolution {
        return (level >= minimum).then_some(target);
    }
    // Tyrogue: `EVO_LEVEL_ATK_GT_DEF` Hitmonlee, `_LT_` Hitmonchan, `_EQ_` Hitmontop, all at Lv.20.
    if dex != 236 || level < 20 {
        return None;
    }
    let s = stats.unwrap_or(catalog.species.get(235)?.base);
    Some(match s[1].cmp(&s[2]) {
        std::cmp::Ordering::Greater => 106,
        std::cmp::Ordering::Less => 107,
        std::cmp::Ordering::Equal => 237,
    })
}

/// `GamePokemon.localStats`: HP, Attack, Defense, Sp. Atk, Sp. Def, Speed.
pub fn stats(
    base: [u32; 6],
    ivs: [u32; 6],
    evs: [i64; 6],
    nature: (usize, usize),
    level: u32,
) -> [u32; 6] {
    std::array::from_fn(|i| {
        let effort = evs[i].clamp(0, 255) as u32 / 4;
        let raw = (2 * base[i] + ivs[i] + effort) * level / 100;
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
}

impl PartyPokemon {
    /// `chooseLocalStarter`: `GamePokemon(species:level:)` then `refreshLocalStats` with `seed`.
    pub fn new(
        catalog: &Catalog,
        species: &str,
        level: u32,
        id: String,
        seed: u64,
    ) -> Option<PartyPokemon> {
        let entry = catalog.species(species)?;
        let mut random = Random(seed);
        let ivs = std::array::from_fn(|_| random.next(32) as u32);
        let nature = catalog.natures[random.next(catalog.natures.len())]
            .0
            .clone();
        let ability_slot = if entry.abilities.is_empty() {
            0
        } else {
            entry.abilities[random.next(entry.abilities.len())].0
        };
        // `reconcileLocalMoves` before any learning state: the last four distinct moves learnt by this level.
        let eligible: Vec<u16> = entry
            .learnset
            .iter()
            .filter(|(l, _)| *l <= level)
            .map(|e| e.1)
            .collect();
        let mut known: Vec<u16> = Vec::new();
        for id in &eligible {
            if !known.contains(id) && catalog.move_by_id(*id).is_some() {
                known.push(*id);
            }
        }
        let moves = known[known.len().saturating_sub(4)..]
            .iter()
            .filter_map(|id| catalog.move_by_id(*id))
            .map(|m| MoveSlot {
                id: m.move_id,
                pp: m.pp,
                max_pp: m.pp,
            })
            .collect();
        let mut pokemon = PartyPokemon {
            id,
            ivs,
            nature,
            ability_slot,
            hp: 0,
            moves,
            processed_moves: eligible,
            pending_moves: Vec::new(),
            nickname: None,
            held_item: None,
            status: None,
            growth: None,
            shiny: false,
            capture_ball: None,
            unown_form: None,
            effort_values: None,
            pending_evolution: None,
            evolution_stopped_at: None,
            friendship: Some(base_friendship(entry.dex)),
        };
        pokemon.hp = pokemon.stats(catalog, species, level)?[0];
        Some(pokemon)
    }

    pub fn stats(&self, catalog: &Catalog, species: &str, level: u32) -> Option<[u32; 6]> {
        let entry = catalog.species(species)?;
        let nature = catalog.natures.iter().find(|n| n.0 == self.nature)?;
        let evs = self.effort_values.unwrap_or([0; 6]);
        Some(stats(
            entry.base,
            self.ivs,
            evs,
            (nature.1, nature.2),
            level,
        ))
    }

    /// `refreshLocalStats` after a level change: HP rises with the maximum, new level-up moves wait.
    pub fn level_changed(&mut self, catalog: &Catalog, species: &str, from: u32, to: u32) {
        let (Some(before), Some(after)) = (
            self.stats(catalog, species, from),
            self.stats(catalog, species, to),
        ) else {
            return;
        };
        if self.hp > 0 {
            self.hp = (self.hp + after[0])
                .saturating_sub(before[0])
                .clamp(1, after[0]);
        }
        let Some(entry) = catalog.species(species) else {
            return;
        };
        // `raiseFriendshipForLevelUp`: a Pokémon without a stored value already counts each level.
        if let Some(f) = self.friendship.as_mut() {
            for _ in from..to {
                *f = friendship_change(*f, FRIENDSHIP_LEVEL_UP);
            }
        }
        for &(level, id) in &entry.learnset {
            if level > to || self.processed_moves.contains(&id) || self.pending_moves.contains(&id)
            {
                continue;
            }
            if self.moves.iter().any(|m| m.id == id) {
                self.processed_moves.push(id);
            } else if catalog.move_by_id(id).is_some() {
                self.pending_moves.push(id);
            }
        }
    }

    /// `PetProgression.evolution(for:at:)` after a level change: the level evolution waits for its scene,
    /// unless one already waits or the player stopped it at this level.
    /// `night` picks Umbreon over Espeon.
    pub fn check_evolution(&mut self, catalog: &Catalog, species: &str, level: u32, night: bool) {
        if self.pending_evolution.is_some()
            || self
                .evolution_stopped_at
                .is_some_and(|stopped| level <= stopped)
        {
            return;
        }
        let Some(dex) = catalog.species(species).map(|s| s.dex) else {
            return;
        };
        let friendship = self.current_friendship(dex, level);
        let stats = self.stats(catalog, species, level);
        self.pending_evolution = level_up_target(catalog, dex, level, friendship, night, stats)
            .and_then(|target| catalog.species.get(target as usize - 1))
            .map(|target| target.name.clone());
    }

    /// `PetProgression.currentFriendship`.
    pub fn current_friendship(&self, dex: u32, level: u32) -> u8 {
        self.friendship
            .unwrap_or_else(|| grown_friendship(dex, level))
    }

    /// `PetProgression.changeFriendship`.
    pub fn change_friendship(&mut self, dex: u32, level: u32, step: FriendshipStep) {
        self.friendship = Some(friendship_change(self.current_friendship(dex, level), step));
    }

    /// `acceptEvolution`: the stats of `target` at `level`, HP raised by the gain, and its level-up moves up to
    /// `level` offered (`reconcileLocalMoves`). `species` is the one it had.
    pub fn evolve(&mut self, catalog: &Catalog, species: &str, target: &str, level: u32) {
        let before = self.stats(catalog, species, level).map_or(0, |s| s[0]);
        let after = self.stats(catalog, target, level).map_or(before, |s| s[0]);
        if self.hp > 0 {
            self.hp = (self.hp + after.saturating_sub(before)).min(after);
        }
        self.pending_evolution = None;
        self.evolution_stopped_at = None;
        self.level_changed(catalog, target, level, level);
    }

    /// `cancelEvolution`: stopped at `level`.
    pub fn stop_evolution(&mut self, level: u32) {
        self.pending_evolution = None;
        self.evolution_stopped_at = Some(level);
    }

    /// `GamePokemon.gender`: female when the id's last byte is below 32 × the rate.
    pub fn gender(&self, catalog: &Catalog, species: &str) -> Gender {
        let rate = catalog.species(species).map_or(-1, |s| s.gender_rate);
        if rate < 0 {
            return Gender::Genderless;
        }
        let last = self
            .id
            .get(self.id.len().saturating_sub(2)..)
            .and_then(|h| u8::from_str_radix(h, 16).ok())
            .unwrap_or(0);
        if i32::from(last) < rate * 32 {
            Gender::Female
        } else {
            Gender::Male
        }
    }

    /// `TrainerGame.chooseLocalMove`: the first waiting move goes into `slot` (appended while there are fewer
    /// than four, a forgettable move replaced otherwise), or is given up with `-1`. Returns whether it changed.
    /// `learned` is the move at full PP.
    pub fn choose_move(&mut self, learned: MoveSlot, slot: i32) -> bool {
        let move_id = learned.id;
        if self.pending_moves.first() != Some(&move_id) || slot < -1 {
            return false;
        }
        if slot >= 0 {
            let slot = slot as usize;
            if self.moves.len() < 4 {
                self.moves.push(learned);
            } else if slot < self.moves.len() && can_forget(self.moves[slot].id) {
                self.moves[slot] = learned;
            } else {
                return false;
            }
        }
        self.pending_moves.remove(0);
        self.processed_moves.push(move_id);
        true
    }
}

/// `MoveInformation`: the description in both languages and the accuracy (`data/moves-v1.json`, exported
/// from macOS `MoveInformation.catalog` by `WindowsReferenceExport.moves`).
#[derive(Deserialize)]
pub struct MoveInfo {
    pub id: u16,
    pub description: String,
    pub english_description: String,
    pub accuracy: Option<u32>,
}

/// Every move's information, parsed on demand (on a worker) so nothing stays in memory.
pub fn move_infos() -> Vec<MoveInfo> {
    serde_json::from_str(include_str!("../data/moves-v1.json")).unwrap_or_default()
}

/// `PokemonNickname.normalized`: trimmed and cut to 10 characters; empty text or the species name in either
/// language clears the nickname.
pub fn normalized_nickname(text: &str, catalog: &Catalog, species: &str) -> Option<String> {
    let cut: String = text.trim().chars().take(10).collect();
    let trimmed = cut.trim();
    if trimmed.is_empty() {
        return None;
    }
    let entry = catalog.species(species);
    let names = [
        Some(species),
        entry.map(|s| s.korean.as_str()),
        entry.map(|s| s.name.as_str()),
    ];
    (!names.contains(&Some(trimmed))).then(|| trimmed.to_owned())
}

/// `MachineLearning.canForget`: a hidden machine's move stays.
pub fn can_forget(move_id: u16) -> bool {
    !crate::items::catalog()
        .iter()
        .any(|i| i.id.starts_with("hm") && i.machine_move == Some(move_id))
}

/// `MoveLearningReceipt.messages`: the pages after a move change, from the move names before and after.
pub fn learning_receipt(
    pokemon: &str,
    previous: &[String],
    current: &[String],
    language: crate::l10n::Language,
) -> Vec<String> {
    let added: Vec<&String> = current.iter().filter(|m| !previous.contains(m)).collect();
    if added.is_empty() {
        return Vec::new();
    }
    let forgotten: Vec<&String> = previous.iter().filter(|m| !current.contains(m)).collect();
    let mut pages = Vec::new();
    if !forgotten.is_empty() {
        pages.push(language.s("1, 2, ... 짠!"));
        for m in forgotten {
            pages.push(language.t(
                "{pokemon|은/는}\n{move|을/를} 잊었다!",
                &[("pokemon", pokemon), ("move", m)],
            ));
        }
        pages.push(language.s("그리고..."));
    }
    for m in added {
        pages.push(language.t(
            "{pokemon|은/는}\n{move|을/를} 배웠다!",
            &[("pokemon", pokemon), ("move", m)],
        ));
    }
    pages
}

#[cfg(test)]
mod tests {
    use super::*;

    /// macOS `chooseLocalStarter("Charmander", seed: 8)` dumped by `WindowsReferenceExport.w2` (2026-12-12).
    #[test]
    fn the_starter_matches_the_macos_one_for_the_same_seed() {
        let catalog = Catalog::load();
        let id = "00000000-0000-0000-0000-0000000000FF".to_owned();
        let p = PartyPokemon::new(&catalog, "Charmander", 5, id, 8).unwrap();
        assert_eq!(p.ivs, [22, 1, 1, 20, 10, 16]);
        assert_eq!(p.nature, "serious");
        assert_eq!(p.ability_slot, 1);
        assert_eq!(
            p.stats(&catalog, "Charmander", 5),
            Some([20, 10, 9, 12, 10, 12])
        );
        assert_eq!(p.hp, 20);
        let moves: Vec<_> = p.moves.iter().map(|m| (m.id, m.pp)).collect();
        assert_eq!(moves, [(10, 35), (45, 40)]);
        assert_eq!(p.processed_moves, [10, 45]);
        assert_eq!(p.gender(&catalog, "Charmander"), Gender::Male);
        // The summary's 경험치 135 and 다음 레벨까지 44 in the same export.
        assert_eq!(
            catalog.experience("Charmander", 5, 500),
            Some((135, 44, 0.0))
        );
    }

    #[test]
    fn a_level_up_raises_hp_and_queues_new_moves() {
        let catalog = Catalog::load();
        let mut p = PartyPokemon::new(&catalog, "Charmander", 5, "x-00".into(), 8).unwrap();
        p.hp = 15;
        p.level_changed(&catalog, "Charmander", 5, 7);
        let max = p.stats(&catalog, "Charmander", 7).unwrap()[0];
        assert_eq!(p.hp, 15 + max - 20);
        assert_eq!(p.pending_moves, [52]); // Ember at 7
        assert_eq!(p.gender(&catalog, "Charmander"), Gender::Female);
    }

    #[test]
    fn a_waiting_move_is_appended_replaced_or_given_up() {
        let catalog = Catalog::load();
        let mut p = PartyPokemon::new(&catalog, "Charmander", 5, "x-00".into(), 8).unwrap();
        let full = |id: u16| {
            let pp = catalog.move_by_id(id).unwrap().pp;
            MoveSlot { id, pp, max_pp: pp }
        };
        p.pending_moves = vec![52, 44];
        assert!(!p.choose_move(full(44), 0)); // only the first waits
        let before = p.moves.len();
        assert!(p.choose_move(full(52), before as i32));
        assert_eq!(p.moves.len(), before + 1);
        while p.moves.len() < 4 {
            p.moves.push(p.moves[0].clone());
        }
        p.moves[1].id = 15; // Cut, a hidden machine move
        assert!(!p.choose_move(full(44), 1));
        assert!(p.choose_move(full(44), 2));
        assert_eq!(p.moves[2].id, 44);
        assert_eq!(
            p.processed_moves.iter().rev().take(2).collect::<Vec<_>>(),
            [&44, &52]
        );
        p.pending_moves = vec![53];
        assert!(p.choose_move(full(53), -1));
        assert!(p.pending_moves.is_empty() && !p.moves.iter().any(|m| m.id == 53));
    }

    /// `JohtoEvolutionTests`: grown friendship, the 220 evolutions, Eevee by the hour and Tyrogue by its stats.
    #[test]
    fn johto_level_evolutions_follow_friendship_time_and_stats() {
        let catalog = Catalog::load();
        assert_eq!(grown_friendship(25, 40), 187);
        assert_eq!(grown_friendship(25, 72), 255);
        assert_eq!(level_up_target(&catalog, 42, 10, 219, false, None), None);
        assert_eq!(
            level_up_target(&catalog, 42, 10, 220, false, None),
            Some(169)
        );
        assert_eq!(
            level_up_target(&catalog, 133, 10, 220, false, None),
            Some(196)
        );
        assert_eq!(
            level_up_target(&catalog, 133, 10, 220, true, None),
            Some(197)
        );
        assert_eq!(
            level_up_target(&catalog, 152, 16, 70, false, None),
            Some(153)
        );
        assert_eq!(level_up_target(&catalog, 236, 19, 70, false, None), None);
        let tyrogue = |attack, defense| Some([30, attack, defense, 20, 20, 20]);
        assert_eq!(
            level_up_target(&catalog, 236, 20, 70, false, tyrogue(30, 20)),
            Some(106)
        );
        assert_eq!(
            level_up_target(&catalog, 236, 20, 70, false, tyrogue(20, 30)),
            Some(107)
        );
        assert_eq!(
            level_up_target(&catalog, 236, 20, 70, false, tyrogue(25, 25)),
            Some(237)
        );
    }

    #[test]
    fn a_level_evolution_waits_until_accepted_or_stopped() {
        let catalog = Catalog::load();
        let mut p = PartyPokemon::new(
            &catalog,
            "Charmander",
            15,
            "00000000-0000-0000-0000-0000000000FF".into(),
            8,
        )
        .unwrap();
        p.check_evolution(&catalog, "Charmander", 15, false);
        assert_eq!(p.pending_evolution, None);
        p.check_evolution(&catalog, "Charmander", 16, false);
        assert_eq!(p.pending_evolution.as_deref(), Some("Charmeleon"));
        p.stop_evolution(16);
        p.check_evolution(&catalog, "Charmander", 16, false);
        assert_eq!(p.pending_evolution, None);
        p.check_evolution(&catalog, "Charmander", 17, false);
        assert_eq!(p.pending_evolution.as_deref(), Some("Charmeleon"));
        let hp = p.hp;
        p.evolve(&catalog, "Charmander", "Charmeleon", 17);
        assert!(p.hp > hp && p.pending_evolution.is_none() && p.evolution_stopped_at.is_none());
        // Charmeleon learns Dragon Rage (82) at 17.
        assert!(p.pending_moves.contains(&82));
    }

    #[test]
    fn a_nickname_is_trimmed_cut_and_never_the_species_name() {
        let catalog = Catalog::load();
        let name = |t: &str| normalized_nickname(t, &catalog, "Charmander");
        assert_eq!(name("  불꽃이  "), Some("불꽃이".into()));
        assert_eq!(
            name("가나다라마바사아자차카"),
            Some("가나다라마바사아자차".into())
        );
        assert_eq!(name("파이리"), None);
        assert_eq!(name("Charmander"), None);
        assert_eq!(name("   "), None);
    }

    #[test]
    fn the_receipt_names_forgotten_then_learned_moves() {
        use crate::l10n::Language;
        let s = |v: &[&str]| v.iter().map(|x| x.to_string()).collect::<Vec<_>>();
        let pages = learning_receipt(
            "파이리",
            &s(&["할퀴기", "울음소리"]),
            &s(&["할퀴기", "물기"]),
            Language::Korean,
        );
        assert_eq!(
            pages,
            [
                "1, 2, ... 짠!",
                "파이리는\n울음소리를 잊었다!",
                "그리고...",
                "파이리는\n물기를 배웠다!"
            ]
        );
        assert!(
            learning_receipt("파이리", &s(&["할퀴기"]), &s(&["할퀴기"]), Language::Korean)
                .is_empty()
        );
    }
}
