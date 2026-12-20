//! macOS `PokemonStorage` and `TrainerGame+Storage`: the HGSS Pokémon Storage System (pret/pokeheartgold
//! `NUM_BOXES`, `MONS_PER_BOX`), 18 boxes of 6 × 5 slots, and its deposit, withdraw, move and release rules.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::battle::fighter::Fighter;
use crate::battle::game::{MAXIMUM_PARTY, Trainer};
use crate::l10n::Language;

pub const BOX_COUNT: usize = 18;
pub const SLOTS_PER_BOX: usize = 30;
pub const COLUMNS: usize = 6;
pub const NAME_LIMIT: usize = 8;
/// HGSS default wallpapers in menu order: Scenery 1–3 and Etc.
pub const WALLPAPER_COUNT: u8 = 16;
/// A newly boxed Pokémon that needs healing rests a day before it comes out healed.
const REST_SECONDS: i64 = 24 * 60 * 60;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct StorageBox {
    /// None shows the localized default name.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    /// None keeps the HGSS default (box index % 16).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub wallpaper: Option<u8>,
    pub slots: Vec<Option<Fighter>>,
}

impl Default for StorageBox {
    fn default() -> Self {
        StorageBox {
            name: None,
            wallpaper: None,
            slots: vec![None; SLOTS_PER_BOX],
        }
    }
}

impl StorageBox {
    pub fn count(&self) -> usize {
        self.slots.iter().flatten().count()
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PokemonStorage {
    pub boxes: Vec<StorageBox>,
    pub current_box: usize,
    /// Unix seconds by Pokémon id: only newly boxed Pokémon that need healing have a deadline.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    rest_ends_at: BTreeMap<String, i64>,
}

impl Default for PokemonStorage {
    fn default() -> Self {
        PokemonStorage {
            boxes: vec![StorageBox::default(); BOX_COUNT],
            current_box: 0,
            rest_ends_at: BTreeMap::new(),
        }
    }
}

/// `StorageLocation`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Location {
    Party(usize),
    Box(usize, usize),
}

/// `StorageRejection`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Rejection {
    InBattle,
    LastHealthy,
    BoxFull,
    PartyFull,
    Empty,
    Invalid,
    HoldsExpShare,
}

impl Rejection {
    /// Meaning translations of the HGSS box messages (msg_0025).
    pub fn message(self, language: Language) -> String {
        language.s(match self {
            Rejection::InBattle => "배틀 중에는 PC를 쓸 수 없어요.",
            Rejection::LastHealthy => "마지막 포켓몬이에요!",
            Rejection::BoxFull => "박스가 가득 찼어요.",
            Rejection::PartyFull => "파티가 가득 찼어요.",
            Rejection::Empty | Rejection::Invalid => "포켓몬을 선택해 주세요.",
            Rejection::HoldsExpShare => "학습장치를 지니고 있어서 놓아줄 수 없어요.",
        })
    }
}

fn needs_healing(f: &Fighter) -> bool {
    f.hp < f.max_hp() || f.status.is_some() || f.moves.iter().any(|m| m.pp < m.max_pp)
}

fn restore(f: &mut Fighter) {
    f.hp = f.max_hp();
    f.status = None;
    for m in &mut f.moves {
        m.pp = m.max_pp;
    }
}

impl PokemonStorage {
    pub fn default_name(index: usize, language: Language) -> String {
        let number = (index + 1).to_string();
        language.t("박스 {number}", &[("number", &number)])
    }

    pub fn name(&self, index: usize, language: Language) -> String {
        self.boxes[index]
            .name
            .clone()
            .unwrap_or_else(|| Self::default_name(index, language))
    }

    pub fn wallpaper(&self, index: usize) -> u8 {
        self.boxes[index]
            .wallpaper
            .unwrap_or((index % usize::from(WALLPAPER_COUNT)) as u8)
    }

    pub fn all(&self) -> impl Iterator<Item = &Fighter> {
        self.boxes.iter().flat_map(|b| b.slots.iter().flatten())
    }

    pub fn is_full(&self) -> bool {
        self.boxes.iter().all(|b| b.count() == SLOTS_PER_BOX)
    }

    /// A boxed Pokémon as it comes out: healed once its rest is over.
    pub fn rested(&self, f: &Fighter, now: i64) -> Fighter {
        let mut f = f.clone();
        let resting = self.rest_ends_at.get(&f.id).is_some_and(|&end| end > now);
        if !resting && needs_healing(&f) {
            restore(&mut f);
        }
        f
    }

    /// Takes a Pokémon out of whichever box holds it (`storage.remove`); false when none does.
    pub fn remove(&mut self, id: &str) -> bool {
        for slot in self.boxes.iter_mut().flat_map(|b| b.slots.iter_mut()) {
            if slot.as_ref().is_some_and(|f| f.id.eq_ignore_ascii_case(id)) {
                *slot = None;
                self.rest_ends_at.remove(id);
                return true;
            }
        }
        false
    }

    pub fn place(&mut self, f: Fighter, b: usize, slot: usize, now: i64) {
        if needs_healing(&f) {
            self.rest_ends_at.insert(f.id.clone(), now + REST_SECONDS);
        }
        self.boxes[b].slots[slot] = Some(f);
    }

    fn clear_rest(&mut self, id: &str) {
        self.rest_ends_at.remove(id);
    }

    /// HGSS `PCStorage_FindFirstBoxWithEmptySlot`: the given box first, then the following boxes, wrapping around.
    pub fn first_empty_slot(&self, start: usize) -> Option<(usize, usize)> {
        (0..BOX_COUNT).find_map(|offset| {
            let b = (start + offset) % BOX_COUNT;
            self.boxes[b]
                .slots
                .iter()
                .position(Option::is_none)
                .map(|s| (b, s))
        })
    }

    fn slot(&self, b: usize, s: usize) -> Option<&Fighter> {
        self.boxes.get(b)?.slots.get(s)?.as_ref()
    }

    pub fn find_ref(&self, id: &str) -> Option<&Fighter> {
        self.all().find(|f| f.id == id)
    }

    pub fn find_mut(&mut self, id: &str) -> Option<&mut Fighter> {
        self.boxes
            .iter_mut()
            .flat_map(|b| b.slots.iter_mut().flatten())
            .find(|f| f.id == id)
    }
}

fn holds_exp_share(f: &Fighter) -> bool {
    f.held_item.as_deref() == Some("exp-share")
}

impl Trainer {
    /// Fill from Box 1 and open the receiving box on the next PC visit (`storeCaptured`); the box and the one open
    /// before.
    pub fn store_captured(&mut self, caught: Fighter, now: i64) -> Option<(usize, usize)> {
        let (b, s) = self.storage.first_empty_slot(0)?;
        let previous = self.storage.current_box;
        self.storage.place(caught, b, s, now);
        self.storage.current_box = b;
        Some((b, previous))
    }

    /// `transferMessage`: a destination after the previous box proves that the scan found that previous box full.
    pub fn transfer_message(
        &self,
        pokemon: &str,
        b: usize,
        previous: usize,
        language: Language,
    ) -> String {
        let name = self.storage.name(b, language);
        if b <= previous {
            language.t(
                "{pokemon|은/는}\n{box|으로/로} 전송되었다!",
                &[("pokemon", pokemon), ("box", &name)],
            )
        } else {
            let previous = self.storage.name(previous, language);
            language.t(
                "{previous|이/가} 가득 차서\n{pokemon|은/는} {box|으로/로} 전송되었다!",
                &[
                    ("previous", &previous),
                    ("pokemon", pokemon),
                    ("box", &name),
                ],
            )
        }
    }

    /// Local saves send a full-party capture to the boxes; with every box full no ball can be thrown.
    pub fn can_store_capture(&self) -> bool {
        self.party.len() < self.party_room() || !self.storage.is_full()
    }

    /// `pokemon(at:)`: a boxed Pokémon as it would come out.
    pub fn pokemon_at(&self, location: Location, now: i64) -> Option<Fighter> {
        match location {
            Location::Party(i) => self.party.get(i).cloned(),
            Location::Box(b, s) => self.storage.slot(b, s).map(|f| self.storage.rested(f, now)),
        }
    }

    fn stored(&self, location: Location) -> Option<&Fighter> {
        match location {
            Location::Party(i) => self.party.get(i),
            Location::Box(b, s) => self.storage.slot(b, s),
        }
    }

    /// HGSS `BoxAppMan_OnLastAliveMon`: the party may lose this Pokémon only if it is fainted or another one can fight.
    fn party_can_lose(&self, index: usize) -> bool {
        self.party.len() > 1
            && (self.party[index].hp == 0
                || self
                    .party
                    .iter()
                    .enumerate()
                    .any(|(i, p)| i != index && p.hp > 0))
    }

    fn reassign_active(&mut self) {
        if self.party.iter().any(|p| p.id == self.active) {
            return;
        }
        let next = self.party.iter().find(|p| p.hp > 0).or(self.party.first());
        self.active = next.map(|p| p.id.clone()).unwrap_or_default();
    }

    fn is_valid(location: Location) -> bool {
        match location {
            Location::Party(i) => i < MAXIMUM_PARTY,
            Location::Box(b, s) => b < BOX_COUNT && s < SLOTS_PER_BOX,
        }
    }

    pub fn select_box(&mut self, index: usize) {
        if index < BOX_COUNT {
            self.storage.current_box = index;
        }
    }

    /// HGSS NAME: trimmed, cut to 8 characters; an empty name restores the default.
    pub fn rename_box(
        &mut self,
        index: usize,
        name: &str,
        language: Language,
    ) -> Option<Rejection> {
        if index >= BOX_COUNT {
            return Some(Rejection::Invalid);
        }
        let cut: String = name.trim().chars().take(NAME_LIMIT).collect();
        let default = PokemonStorage::default_name(index, language);
        self.storage.boxes[index].name = (!cut.is_empty() && cut != default).then_some(cut);
        None
    }

    pub fn set_wallpaper(&mut self, index: usize, wallpaper: u8) -> Option<Rejection> {
        if index >= BOX_COUNT || wallpaper >= WALLPAPER_COUNT {
            return Some(Rejection::Invalid);
        }
        let default = (index % usize::from(WALLPAPER_COUNT)) as u8;
        self.storage.boxes[index].wallpaper = (wallpaper != default).then_some(wallpaper);
        None
    }

    /// Party → first empty slot of `b`.
    pub fn deposit(&mut self, party_index: usize, b: usize, now: i64) -> Option<Rejection> {
        if self.battle.is_some() {
            return Some(Rejection::InBattle);
        }
        if party_index >= self.party.len() || b >= BOX_COUNT {
            return Some(Rejection::Invalid);
        }
        if !self.party_can_lose(party_index) {
            return Some(Rejection::LastHealthy);
        }
        let Some(slot) = self.storage.boxes[b].slots.iter().position(Option::is_none) else {
            return Some(Rejection::BoxFull);
        };
        let pet = self.party.remove(party_index);
        self.storage.place(pet, b, slot, now);
        self.reassign_active();
        None
    }

    /// Box → end of the party.
    pub fn withdraw(&mut self, b: usize, slot: usize, now: i64) -> Option<Rejection> {
        if self.party.len() >= self.party_room() && self.battle.is_none() {
            return Some(Rejection::PartyFull);
        }
        self.move_pokemon(
            Location::Box(b, slot),
            Location::Party(self.party.len()),
            now,
        )
    }

    /// Moves into an empty slot or swaps with the occupant. `Party(party.len())` appends to the party.
    pub fn move_pokemon(
        &mut self,
        source: Location,
        target: Location,
        now: i64,
    ) -> Option<Rejection> {
        if self.battle.is_some() {
            return Some(Rejection::InBattle);
        }
        if !Self::is_valid(source) || !Self::is_valid(target) {
            return Some(Rejection::Invalid);
        }
        if source == target {
            return None;
        }
        let Some(moving) = self.stored(source).cloned() else {
            return Some(Rejection::Empty);
        };
        let occupant = self.stored(target).cloned();
        match (source, target) {
            (Location::Party(from), Location::Party(to)) => {
                if occupant.is_none() {
                    return Some(Rejection::Invalid);
                }
                self.party.swap(from, to);
            }
            (Location::Party(from), Location::Box(b, s)) => {
                if let Some(occupant) = occupant {
                    let arriving = self.storage.rested(&occupant, now);
                    if arriving.hp == 0 && !self.party_can_lose(from) {
                        return Some(Rejection::LastHealthy);
                    }
                    self.party[from] = arriving;
                    self.storage.clear_rest(&occupant.id);
                } else {
                    if !self.party_can_lose(from) {
                        return Some(Rejection::LastHealthy);
                    }
                    self.party.remove(from);
                }
                self.storage.place(moving, b, s, now);
            }
            (Location::Box(b, s), Location::Party(to)) => {
                let arriving = self.storage.rested(&moving, now);
                if let Some(occupant) = occupant {
                    if arriving.hp == 0 && !self.party_can_lose(to) {
                        return Some(Rejection::LastHealthy);
                    }
                    self.party[to] = arriving;
                    self.storage.place(occupant, b, s, now);
                } else {
                    if self.party.len() >= self.party_room() {
                        return Some(Rejection::PartyFull);
                    }
                    self.party.push(arriving);
                    self.storage.boxes[b].slots[s] = None;
                }
                self.storage.clear_rest(&moving.id);
            }
            (Location::Box(fb, fs), Location::Box(tb, ts)) => {
                self.storage.boxes[fb].slots[fs] = occupant;
                self.storage.boxes[tb].slots[ts] = Some(moving);
            }
        }
        self.reassign_active();
        None
    }

    pub fn release(&mut self, location: Location) -> Option<Rejection> {
        if self.battle.is_some() {
            return Some(Rejection::InBattle);
        }
        if !Self::is_valid(location) {
            return Some(Rejection::Invalid);
        }
        let Some(pet) = self.stored(location).cloned() else {
            return Some(Rejection::Empty);
        };
        if holds_exp_share(&pet) {
            return Some(Rejection::HoldsExpShare);
        }
        match location {
            Location::Party(i) => {
                if !self.party_can_lose(i) {
                    return Some(Rejection::LastHealthy);
                }
                self.party.remove(i);
                self.reassign_active();
            }
            Location::Box(b, s) => {
                self.storage.boxes[b].slots[s] = None;
                self.storage.clear_rest(&pet.id);
            }
        }
        None
    }

    /// Saves from before the PC kept full-party captures in a list; they move into the boxes from Box 1.
    pub fn migrate_boxed(&mut self, boxed: Vec<Fighter>) {
        for pet in boxed {
            let Some((b, s)) = self.storage.first_empty_slot(0) else {
                break;
            };
            self.storage.boxes[b].slots[s] = Some(pet);
        }
    }
}

#[cfg(test)]
mod tests;
