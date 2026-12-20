//! A Pokémon in a local battle: macOS `GamePokemon` with its battle-only fields, `GameMove`, `refreshLocalStats`,
//! `reconcileLocalMoves`, `grantBattleExperience` and `BattleExperienceProgress`.

use super::data::Data;
use crate::l10n::Language;
use crate::pokemon::Random;
use serde::{Deserialize, Serialize};

/// macOS `GameMove` (no PP-up count: the Windows pet sells no PP Up yet, so `max_pp` carries it).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct BMove {
    /// None only for the app's Struggle stand-in.
    pub id: Option<i64>,
    pub name: String,
    pub power: i64,
    pub pp: i64,
    pub max_pp: i64,
    /// Empty when the move has no type or damage class (Struggle).
    pub kind: String,
    pub damage_class: String,
}

impl BMove {
    pub fn struggle() -> BMove {
        BMove {
            id: None,
            name: "Struggle".into(),
            power: 50,
            pp: 1,
            max_pp: 1,
            kind: String::new(),
            damage_class: String::new(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Status {
    Sleep,
    Freeze,
    Paralysis,
    Burn,
    Poison,
}

impl Status {
    pub fn raw(self) -> &'static str {
        match self {
            Status::Sleep => "sleep",
            Status::Freeze => "freeze",
            Status::Paralysis => "paralysis",
            Status::Burn => "burn",
            Status::Poison => "poison",
        }
    }

    pub fn from_raw(raw: &str) -> Option<Status> {
        Some(match raw {
            "sleep" => Status::Sleep,
            "freeze" => Status::Freeze,
            "paralysis" => Status::Paralysis,
            "burn" => Status::Burn,
            "poison" => Status::Poison,
            _ => return None,
        })
    }

    /// `BattleStatus.displayName`.
    pub fn display(self, language: Language) -> String {
        language.s(match self {
            Status::Sleep => "잠듦",
            Status::Freeze => "얼음",
            Status::Paralysis => "마비",
            Status::Burn => "화상",
            Status::Poison => "독",
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Sex {
    Male,
    Female,
    Genderless,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct BAbility {
    pub id: i64,
    pub identifier: String,
    pub slot: i64,
}

/// `GamePokemon.ServerStats`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Stats {
    pub dex: u32,
    pub ivs: [i64; 6],
    pub nature: String,
    pub values: [i64; 6],
    pub capture_rate: i64,
}

/// `GamePokemon.TemporaryBattleForm`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TempForm {
    pub stats: Option<Stats>,
    pub moves: Vec<BMove>,
    pub ability: Option<BAbility>,
    pub types: Option<Vec<String>>,
    pub species: Option<String>,
    pub gender: Option<Sex>,
    pub restores_all_move_pp: bool,
}

/// `BattleExperienceProgress`: exact raw battle experience inside the 100-point level.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExperienceCarry {
    pub snapshot: i64,
    pub level: i64,
    pub raw_within_level: i64,
    pub growth_rate: String,
    pub level_span: i64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Fighter {
    /// A UUID; its last byte decides the gender.
    pub id: String,
    pub species: String,
    pub level: i64,
    /// The 100-points-a-level progress (`PetProfile.experience`).
    pub experience: i64,
    pub nickname: Option<String>,
    pub hp: i64,
    pub moves: Vec<BMove>,
    pub status: Option<Status>,
    pub stats: Option<Stats>,
    pub ability: Option<BAbility>,
    pub held_item: Option<String>,
    pub knocked_off_item: Option<String>,
    pub effort_values: Option<[i64; 6]>,
    pub shiny: bool,
    pub capture_ball: Option<String>,
    /// Unown only (`GamePokemon.unownForm`): one of `unown::FORMS`; None reads as A.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unown_form: Option<String>,
    /// `MoveLearningState`; None before the first `reconcileLocalMoves`.
    pub learning: Option<(Vec<i64>, Vec<i64>)>,
    pub experience_carry: Option<ExperienceCarry>,
    pub battle_substitute: Option<bool>,
    pub battle_vanished: Option<bool>,
    pub battle_types: Option<Vec<String>>,
    pub battle_species: Option<String>,
    pub battle_gender: Option<Sex>,
    pub temporary_form: Option<Box<TempForm>>,
    /// The save member's `pendingEvolution` and `evolutionStoppedAt`, carried through the PC boxes.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pending_evolution: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub evolution_stopped_at: Option<u32>,
    /// A nearby battle's `PetProgression` fields besides the profile and the carry (`remainingTokens`,
    /// `processedTokenCount`, ...), kept as sent: macOS hashes them.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub progression_rest: Option<serde_json::Map<String, serde_json::Value>>,
}

impl Fighter {
    /// `GamePokemon(species:level:id:)`: Tackle until `reconcileLocalMoves`.
    pub fn new(data: &Data, species: &str, level: i64, id: String) -> Fighter {
        let mut f = Fighter {
            id,
            species: species.to_owned(),
            level,
            experience: level * 100,
            nickname: None,
            hp: 20 + level * 2,
            moves: vec![BMove {
                id: None,
                name: "Tackle".into(),
                power: 40,
                pp: 35,
                max_pp: 35,
                kind: String::new(),
                damage_class: String::new(),
            }],
            status: None,
            stats: None,
            ability: None,
            held_item: None,
            knocked_off_item: None,
            effort_values: None,
            shiny: false,
            capture_ball: None,
            unown_form: None,
            learning: None,
            experience_carry: None,
            battle_substitute: None,
            battle_vanished: None,
            battle_types: None,
            battle_species: None,
            battle_gender: None,
            temporary_form: None,
            pending_evolution: None,
            evolution_stopped_at: None,
            progression_rest: None,
        };
        if let Some(entry) = data.catalog.species(species) {
            f.set_friendship(Some(crate::pokemon::base_friendship(entry.dex)));
        }
        f.reconcile_moves(data);
        f
    }

    /// `PetProgression.currentFriendship`. Friendship and `evolutionStats` stay in `progression_rest`, where macOS
    /// writes them.
    pub fn friendship(&self, data: &Data) -> u8 {
        self.stored_friendship().unwrap_or_else(|| {
            let dex = data.catalog.species(&self.species).map_or(0, |s| s.dex);
            crate::pokemon::grown_friendship(dex, self.level.clamp(1, 100) as u32)
        })
    }

    pub fn stored_friendship(&self) -> Option<u8> {
        self.progression_rest
            .as_ref()?
            .get("friendship")?
            .as_u64()
            .map(|v| v.min(255) as u8)
    }

    pub fn set_friendship(&mut self, value: Option<u8>) {
        let rest = self.progression_rest.get_or_insert_with(Default::default);
        match value {
            Some(v) => rest.insert("friendship".into(), v.into()),
            None => rest.remove("friendship"),
        };
    }

    /// `PetProgression.changeFriendship`.
    pub fn change_friendship(&mut self, data: &Data, step: crate::pokemon::FriendshipStep) {
        let value = crate::pokemon::friendship_change(self.friendship(data), step);
        self.set_friendship(Some(value));
    }

    pub fn max_hp(&self) -> i64 {
        self.stats
            .as_ref()
            .map_or(20 + self.level * 2, |s| s.values[0])
    }

    pub fn ability_id(&self) -> Option<&str> {
        self.ability.as_ref().map(|a| a.identifier.as_str())
    }

    pub fn appearance(&self) -> &str {
        self.battle_species.as_deref().unwrap_or(&self.species)
    }

    /// `GamePokemon.gender`.
    pub fn gender(&self, data: &Data) -> Sex {
        let rate = data
            .catalog
            .species(&self.species)
            .map_or(-1, |s| s.gender_rate);
        if rate < 0 {
            return Sex::Genderless;
        }
        let last = self
            .id
            .get(self.id.len().saturating_sub(2)..)
            .and_then(|h| u8::from_str_radix(h, 16).ok())
            .unwrap_or(0);
        if i32::from(last) < rate * 32 {
            Sex::Female
        } else {
            Sex::Male
        }
    }

    pub fn appearance_gender(&self, data: &Data) -> Sex {
        self.battle_gender.unwrap_or_else(|| self.gender(data))
    }

    /// `GamePokemon.baseCatchRate`.
    pub fn base_catch_rate(&self, data: &Data) -> i64 {
        if let Some(form) = self.battle_species.as_deref().and_then(|s| data.dex(s)) {
            return data.extra(form).map_or(120, |e| e.capture_rate);
        }
        self.stats
            .as_ref()
            .map(|s| s.capture_rate)
            .unwrap_or_else(|| {
                data.dex(&self.species)
                    .and_then(|d| data.extra(d))
                    .map_or(120, |e| e.capture_rate)
            })
    }

    /// `PokemonDisplayName.name(of:)`.
    pub fn name(&self, data: &Data, language: Language) -> String {
        self.nickname
            .clone()
            .unwrap_or_else(|| data.species_display(&self.species, language))
    }

    /// `GamePokemon.localStats`.
    pub fn local_stats(
        base: [u32; 6],
        ivs: [i64; 6],
        evs: Option<[i64; 6]>,
        nature: (usize, usize),
        level: i64,
    ) -> [i64; 6] {
        std::array::from_fn(|i| {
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
    }

    /// `refreshLocalStats(random:initialIVs:initialNature:initialAbilitySlot:)`.
    pub fn refresh_stats(
        &mut self,
        data: &Data,
        random: &mut Random,
        initial_ivs: Option<[i64; 6]>,
        initial_nature: Option<&str>,
    ) {
        let Some(entry) = data.catalog.species(&self.species) else {
            return;
        };
        let extra_capture = data.extra(entry.dex).map_or(120, |e| e.capture_rate);
        let old = self.stats.clone();
        let ivs = old
            .as_ref()
            .map(|o| o.ivs)
            .or(initial_ivs)
            .unwrap_or_else(|| std::array::from_fn(|_| random.next(32) as i64));
        let wanted = old.as_ref().map(|o| o.nature.as_str()).or(initial_nature);
        let natures = &data.catalog.natures;
        let nature = match wanted.and_then(|w| natures.iter().find(|n| n.0 == w)) {
            Some(n) => n,
            None => &natures[random.next(natures.len())],
        };
        let previous_max = self.max_hp();
        let values = Self::local_stats(
            entry.base,
            ivs,
            self.effort_values,
            (nature.1, nature.2),
            self.level,
        );
        self.stats = Some(Stats {
            dex: entry.dex,
            ivs,
            nature: nature.0.clone(),
            values,
            capture_rate: extra_capture,
        });
        // `progression.evolutionStats`: what Tyrogue's evolution compares.
        let mut evolution = serde_json::json!({"ivs": ivs, "nature": nature.0});
        if let Some(evs) = self.effort_values {
            evolution["effortValues"] = evs.into();
        }
        self.progression_rest
            .get_or_insert_with(Default::default)
            .insert("evolutionStats".into(), evolution);
        if !entry.abilities.is_empty() {
            let wanted_slot = self.ability.as_ref().map(|a| a.slot);
            let chosen = match entry
                .abilities
                .iter()
                .find(|a| Some(i64::from(a.0)) == wanted_slot)
            {
                Some(a) => *a,
                None => entry.abilities[random.next(entry.abilities.len())],
            };
            if let Some(def) = data.ability_by_id(i64::from(chosen.1)) {
                self.ability = Some(BAbility {
                    id: i64::from(def.id),
                    identifier: def.identifier.clone(),
                    slot: i64::from(chosen.0),
                });
            }
        }
        let max = self.max_hp();
        self.hp = if old.is_none() {
            max
        } else if self.hp == 0 {
            0
        } else {
            max.min((self.hp + max - previous_max).max(1))
        };
        self.reconcile_moves(data);
    }

    /// `reconcileLocalMoves`.
    pub fn reconcile_moves(&mut self, data: &Data) {
        let Some(entry) = data.catalog.species(&self.species) else {
            return;
        };
        let eligible: Vec<i64> = entry
            .learnset
            .iter()
            .filter(|(l, _)| i64::from(*l) <= self.level)
            .map(|e| i64::from(e.1))
            .collect();
        match self.learning.as_mut() {
            None => {
                let mut known: Vec<BMove> = Vec::new();
                for id in &eligible {
                    if let Some(m) = data.callable(*id)
                        && !known.iter().any(|k| k.id == Some(*id))
                    {
                        known.push(m.clone());
                    }
                }
                self.moves = known[known.len().saturating_sub(4)..].to_vec();
                self.learning = Some((eligible, Vec::new()));
            }
            Some((processed, pending)) => {
                for id in eligible {
                    if processed.contains(&id) || pending.contains(&id) {
                        continue;
                    }
                    if self.moves.iter().any(|m| m.id == Some(id)) {
                        processed.push(id);
                        continue;
                    }
                    if data.callable(id).is_some() {
                        pending.push(id);
                    }
                }
            }
        }
    }

    /// `gainEffort`: HGSS stat order, 510 in total and 255 per stat; Lv.100 gains none.
    pub fn gain_effort(&mut self, yield_: [i64; 6]) {
        if self.level >= 100 {
            return;
        }
        let mut evs = self.effort_values.unwrap_or([0; 6]);
        let mut total: i64 = evs.iter().sum();
        for stat in [0, 1, 2, 5, 3, 4] {
            if total >= 510 {
                break;
            }
            let gain = yield_[stat].min(510 - total).min(255 - evs[stat]);
            evs[stat] += gain;
            total += gain;
        }
        self.effort_values = Some(evs);
    }

    /// `beginTemporaryBattleForm`.
    pub fn begin_temporary_form(&mut self, copy_all_moves: bool) {
        match self.temporary_form.as_mut() {
            None => {
                self.temporary_form = Some(Box::new(TempForm {
                    stats: self.stats.clone(),
                    moves: self.moves.clone(),
                    ability: self.ability.clone(),
                    types: self.battle_types.clone(),
                    species: self.battle_species.clone(),
                    gender: self.battle_gender,
                    restores_all_move_pp: copy_all_moves,
                }));
            }
            Some(original) if copy_all_moves => {
                for i in 0..original.moves.len() {
                    if let Some(m) = self.moves.get(i)
                        && m.id == original.moves[i].id
                    {
                        original.moves[i].pp = m.pp;
                    }
                }
                original.restores_all_move_pp = true;
            }
            Some(_) => {}
        }
    }

    pub fn restore_knocked_off_item(&mut self) {
        if let Some(item) = self.knocked_off_item.take() {
            self.held_item = Some(item);
        }
    }

    /// `restoreTemporaryBattleForm`.
    pub fn restore_temporary_form(&mut self) {
        self.battle_substitute = None;
        self.battle_vanished = None;
        let Some(original) = self.temporary_form.take() else {
            self.battle_types = None;
            self.battle_species = None;
            self.battle_gender = None;
            return;
        };
        let mut restored = original.moves.clone();
        if !original.restores_all_move_pp {
            for (i, r) in restored.iter_mut().enumerate() {
                if let Some(m) = self.moves.get(i)
                    && m.id == r.id
                {
                    r.pp = m.pp;
                }
            }
        }
        self.stats = original.stats;
        self.moves = restored;
        self.ability = original.ability;
        self.battle_types = original.types;
        self.battle_species = original.species;
        self.battle_gender = original.gender;
    }

    /// `grantBattleExperience(amount:)`: returns (raw, initial exp, final exp, initial level, final level).
    pub fn grant_experience(
        &mut self,
        data: &Data,
        amount: i64,
    ) -> Option<(i64, i64, i64, i64, i64)> {
        if amount <= 0 || self.hp <= 0 {
            return None;
        }
        let suspended = self.suspend_form();
        self.settle_levels();
        let (initial_level, initial_experience) = (self.level, self.experience);
        let mut awarded = None;
        if self.level < 100
            && let Some((normalized, carry)) = apply_carry(
                data,
                amount,
                &self.species,
                self.level,
                self.experience,
                self.experience_carry.as_ref(),
            )
        {
            self.experience = normalized;
            self.experience_carry = Some(carry);
            self.settle_levels();
            awarded = Some(amount);
        }
        let mut random = Random(0);
        self.refresh_stats(data, &mut random, None, None);
        self.resume_form(suspended);
        awarded.map(|a| {
            (
                a,
                initial_experience,
                self.experience,
                initial_level,
                self.level,
            )
        })
    }

    /// `PetProgression.settleBattleLevelUps` without evolution (decided by the app after the battle).
    fn settle_levels(&mut self) {
        let target = (self.experience / 100).min(100);
        if target > self.level {
            // `raiseFriendshipForLevelUp`, once per level; a Pokémon without a stored value counts them already.
            if let Some(mut f) = self.stored_friendship() {
                for _ in self.level..target {
                    f = crate::pokemon::friendship_change(f, crate::pokemon::FRIENDSHIP_LEVEL_UP);
                }
                self.set_friendship(Some(f));
            }
            self.level = target;
        }
        self.experience = self.experience.max(self.level * 100);
    }

    fn suspend_form(&mut self) -> Option<(TempForm, Fighter)> {
        let form = self.temporary_form.take()?;
        let combat = self.clone();
        self.stats = form.stats.clone();
        let mut original = form.moves.clone();
        if !form.restores_all_move_pp {
            for (i, o) in original.iter_mut().enumerate() {
                if let Some(m) = combat.moves.get(i)
                    && m.id == o.id
                {
                    o.pp = m.pp;
                }
            }
        }
        self.moves = original;
        self.ability = form.ability.clone();
        self.battle_types = form.types.clone();
        self.battle_species = form.species.clone();
        self.battle_gender = form.gender;
        Some((*form, combat))
    }

    fn resume_form(&mut self, suspended: Option<(TempForm, Fighter)>) {
        let Some((mut form, combat)) = suspended else {
            return;
        };
        let permanent_max = self.max_hp();
        form.stats = self.stats.clone();
        form.moves = self.moves.clone();
        form.ability = self.ability.clone();
        if form.restores_all_move_pp
            && let Some(mut stats) = combat.stats.clone()
        {
            stats.values[0] = permanent_max;
            self.stats = Some(stats);
        }
        self.moves = combat.moves;
        self.ability = combat.ability;
        self.battle_types = combat.battle_types;
        self.battle_species = combat.battle_species;
        self.battle_gender = combat.battle_gender;
        self.temporary_form = Some(Box::new(form));
    }
}

fn growth_table<'a>(data: &'a Data, species: &str) -> Option<(&'a str, &'a [u32])> {
    let growth = &data.catalog.species(species)?.growth;
    let table = data.catalog.growth_tables.get(growth)?;
    (table.len() == 101).then_some((growth.as_str(), table.as_slice()))
}

/// `BattleExperienceProgress.current`.
fn current_carry(
    data: &Data,
    species: &str,
    level: i64,
    normalized: i64,
    previous: Option<&ExperienceCarry>,
) -> Option<ExperienceCarry> {
    if !(1..=100).contains(&level) {
        return None;
    }
    let (growth, table) = growth_table(data, species)?;
    let at = |l: i64| i64::from(table[l as usize]);
    let span = if level == 100 {
        0
    } else {
        at(level + 1) - at(level)
    };
    let percent = 99.min(0.max(normalized.max(0) - level * 100));
    let mut raw = span * percent / 100;
    if let Some(p) = previous
        && p.level == level
        && p.growth_rate == growth
        && p.level_span == span
        && (0..span).contains(&p.raw_within_level)
        && p.snapshot <= normalized
    {
        let old_percent = 99.min(0.max(p.snapshot.max(0) - level * 100));
        raw = (span - 1).min(p.raw_within_level + raw - span * old_percent / 100);
    }
    Some(ExperienceCarry {
        snapshot: normalized,
        level,
        raw_within_level: raw,
        growth_rate: growth.to_owned(),
        level_span: span,
    })
}

/// `BattleExperienceProgress.applying`.
fn apply_carry(
    data: &Data,
    amount: i64,
    species: &str,
    level: i64,
    normalized: i64,
    previous: Option<&ExperienceCarry>,
) -> Option<(i64, ExperienceCarry)> {
    if amount <= 0 {
        return None;
    }
    let start = current_carry(data, species, level, normalized, previous)?;
    let (_, table) = growth_table(data, species)?;
    let at = |l: i64| i64::from(table[l as usize]);
    let (mut current, mut span, mut raw, mut remaining) =
        (level, start.level_span, start.raw_within_level, amount);
    while current < 100 {
        let needed = span - raw;
        if remaining < needed {
            raw += remaining;
            break;
        }
        remaining -= needed;
        current += 1;
        raw = 0;
        if current == 100 {
            break;
        }
        span = at(current + 1) - at(current);
        if span <= 0 {
            return None;
        }
    }
    let normalized = if current == 100 {
        10_000
    } else {
        current * 100 + raw * 100 / span
    };
    Some((
        normalized,
        ExperienceCarry {
            snapshot: normalized,
            level: current,
            raw_within_level: raw,
            growth_rate: start.growth_rate,
            level_span: if current == 100 { 0 } else { span },
        },
    ))
}

/// Bridges to the Windows save (`pokemon::PartyPokemon` + `growth::Pet`). Fields the save does not keep yet
/// (effort values, the raw experience carry, shininess, the capture ball) start empty.
impl Fighter {
    pub fn from_party(
        data: &Data,
        party: &crate::pokemon::PartyPokemon,
        pet: &crate::growth::Pet,
    ) -> Fighter {
        let level = i64::from(pet.level);
        let mut f = Fighter::new(data, &pet.species, level, party.id.clone());
        f.experience = i64::from(pet.experience);
        f.nickname = party.nickname.clone();
        f.pending_evolution = party.pending_evolution.clone();
        f.evolution_stopped_at = party.evolution_stopped_at;
        f.set_friendship(party.friendship);
        f.held_item = party.held_item.clone();
        f.status = party.status.as_deref().and_then(Status::from_raw);
        f.ability = Some(BAbility {
            id: 0,
            identifier: String::new(),
            slot: i64::from(party.ability_slot),
        });
        let ivs = party.ivs.map(i64::from);
        f.refresh_stats(data, &mut Random(0), Some(ivs), Some(&party.nature));
        f.hp = i64::from(party.hp).min(f.max_hp());
        f.learning = Some((
            party
                .processed_moves
                .iter()
                .map(|&m| i64::from(m))
                .collect(),
            party.pending_moves.iter().map(|&m| i64::from(m)).collect(),
        ));
        f.moves = party
            .moves
            .iter()
            .filter_map(|slot| {
                let mut m = data.callable(i64::from(slot.id))?.clone();
                m.pp = i64::from(slot.pp);
                m.max_pp = i64::from(slot.max_pp);
                Some(m)
            })
            .collect();
        f
    }

    /// Writes the battle result back: HP, status, PP, held item, moves waiting to be learned, level and experience.
    pub fn write_back(
        &self,
        party: &mut crate::pokemon::PartyPokemon,
        pet: &mut crate::growth::Pet,
    ) {
        party.hp = self.hp.max(0) as u32;
        party.status = self.status.map(|s| s.raw().to_owned());
        party.held_item = self.held_item.clone();
        party.moves = self
            .moves
            .iter()
            .filter_map(|m| {
                Some(crate::pokemon::MoveSlot {
                    id: u16::try_from(m.id?).ok()?,
                    pp: m.pp.clamp(0, 255) as u8,
                    max_pp: m.max_pp.clamp(0, 255) as u8,
                })
            })
            .collect();
        if let Some((processed, pending)) = &self.learning {
            party.processed_moves = processed
                .iter()
                .filter_map(|&m| u16::try_from(m).ok())
                .collect();
            party.pending_moves = pending
                .iter()
                .filter_map(|&m| u16::try_from(m).ok())
                .collect();
        }
        pet.level = self.level.clamp(1, 100) as u32;
        pet.experience = self.experience.clamp(0, 10_000) as u32;
        party.friendship = self.stored_friendship();
    }
}
