//! macOS `TrainerGame+Egg.swift` (Johto stage 6, spec 2026-12-17-johto-generation section 9): an egg from the
//! Lounge that hatches with work tokens. Kept apart from the party, so it never leads, battles, trades or goes into
//! a box.

use super::Cx;
use super::fighter::Fighter;
use super::game::{MAXIMUM_PARTY, Trainer};
use crate::l10n::Language;
use crate::pokemon::Random;
use serde::{Deserialize, Serialize};

/// App decision 2026-12-20: each original egg cycle is 10,000 effective tokens (a wild encounter is 30,000). An egg
/// received before keeps its remaining tokens.
pub const TOKENS_PER_CYCLE: i64 = 10_000;
/// `LocalWildEncounterPolicy.babies`, sorted.
pub const BABIES: [u32; 8] = [172, 173, 174, 175, 236, 238, 239, 240];

/// `GameEgg`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Egg {
    pub id: String,
    pub dex_number: u32,
    pub remaining_tokens: i64,
    /// Unix seconds.
    pub received_at: i64,
}

/// HGSS `FormatEggWatch` (msg_0302 105-108), chosen by the cycles left.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Watch {
    Soon,
    Close,
    NotClose,
    Long,
}

impl Watch {
    pub fn line(self, language: Language) -> String {
        language.s(match self {
            Watch::Soon => "안에서 소리가 들린다!\n곧 태어날 것 같다!",
            Watch::Close => "가끔 움직인다.\n태어날 때가\n가까운 것 같다.",
            Watch::NotClose => "무엇이 태어날까?\n아직 태어나려면\n멀었다.",
            Watch::Long => "태어나려면 아직\n시간이 오래\n걸릴 것 같다.",
        })
    }
}

impl Egg {
    pub fn new(dex_number: u32, received_at: i64, id: String) -> Egg {
        Egg {
            id,
            dex_number,
            remaining_tokens: Self::cycles(dex_number) * TOKENS_PER_CYCLE,
            received_at,
        }
    }

    /// `personal.json` egg cycles of the eight babies.
    pub fn cycles(dex_number: u32) -> i64 {
        if [172, 173, 174, 175].contains(&dex_number) {
            10
        } else {
            25
        }
    }

    pub fn is_ready_to_hatch(&self) -> bool {
        self.remaining_tokens == 0
    }

    fn remaining_cycles(&self) -> i64 {
        (self.remaining_tokens + TOKENS_PER_CYCLE - 1) / TOKENS_PER_CYCLE
    }

    pub fn watch(&self) -> Watch {
        match self.remaining_cycles() {
            ..=5 => Watch::Soon,
            6..=10 => Watch::Close,
            11..=40 => Watch::NotClose,
            _ => Watch::Long,
        }
    }

    /// `countEggTokens`: newly observed effective tokens; whether the egg moved.
    pub fn credit(&mut self, tokens: u64) -> bool {
        let before = self.remaining_tokens;
        self.remaining_tokens =
            (self.remaining_tokens - i64::try_from(tokens).unwrap_or(i64::MAX)).max(0);
        before != self.remaining_tokens
    }
}

/// `EggOffer`: what the Lounge egg keeper says.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Offer {
    Ready,
    NeedsBadges,
    Holding,
    PartyFull,
}

impl Trainer {
    /// Party slots left for Pokémon: the egg takes one.
    pub fn party_room(&self) -> usize {
        MAXIMUM_PARTY - usize::from(self.egg.is_some())
    }

    pub fn egg_offer(&self) -> Offer {
        if self.egg.is_some() {
            Offer::Holding
        } else if self.badges < 3 {
            Offer::NeedsBadges
        } else if self.party.len() < self.party_room() {
            Offer::Ready
        } else {
            Offer::PartyFull
        }
    }

    /// From the third Kanto badge (the wild babies' badge), one egg at a time, outside battle.
    pub fn receive_egg(&mut self, seed: u64, now: i64) -> bool {
        if self.egg_offer() != Offer::Ready || self.battle.is_some() {
            return false;
        }
        let mut random = Random(seed);
        let dex = BABIES[random.next(BABIES.len())];
        let id = super::encounter::id_from_seed(seed ^ 0x4547_4700_0000_0000);
        self.egg = Some(Egg::new(dex, now, id));
        true
    }

    /// The hatch scene's end: the baby takes the egg's place at the end of the party.
    pub fn hatch_egg(&mut self, cx: &Cx, seed: u64) -> Option<Fighter> {
        let egg = self.egg.clone()?;
        if !egg.is_ready_to_hatch() || self.battle.is_some() {
            return None;
        }
        let species = cx.d.species_name(egg.dex_number)?.to_owned();
        let mut baby = Fighter::new(cx.d, &species, 1, super::encounter::id_from_seed(seed));
        let mut random = Random(seed);
        let ivs = self.wild_ivs(&mut random);
        baby.refresh_stats(cx.d, &mut random, Some(ivs), None);
        if Random(seed ^ 0xD953_924D_746C_A979).next(8_192) == 0 {
            baby.shiny = true;
        }
        // `get_egg.c`: a hatched Pokémon starts at 120.
        baby.set_friendship(Some(120));
        baby.capture_ball = Some("pokeBall".into());
        baby.hp = baby.max_hp();
        self.egg = None;
        self.party.push(baby.clone());
        self.nickname_offer = Some(baby.id.clone());
        if !self.caught.contains(&egg.dex_number) {
            self.caught.push(egg.dex_number);
        }
        Some(baby)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::Data;

    #[test]
    fn an_egg_waits_for_three_badges_takes_a_slot_and_hatches_on_tokens() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let pet = Fighter::new(
            &data,
            "Pidgey",
            10,
            "00000000-0000-0000-0000-000000000001".into(),
        );
        let mut t = Trainer::new(vec![pet]);
        assert_eq!(t.egg_offer(), Offer::NeedsBadges);
        t.badges = 3;
        assert!(t.receive_egg(5, 100));
        assert_eq!(t.party_room(), 5);
        assert_eq!(t.egg_offer(), Offer::Holding);
        let Some(egg) = t.egg.as_mut() else { panic!() };
        assert!(BABIES.contains(&egg.dex_number));
        let cycles = Egg::cycles(egg.dex_number);
        assert_eq!(egg.remaining_tokens, cycles * TOKENS_PER_CYCLE);
        assert_eq!(
            egg.watch(),
            if cycles == 10 {
                Watch::Close
            } else {
                Watch::NotClose
            }
        );
        assert!(t.hatch_egg(&cx, 1).is_none());
        if let Some(egg) = t.egg.as_mut() {
            assert!(egg.credit(u64::MAX));
            assert_eq!(egg.watch(), Watch::Soon);
        }
        let Some(baby) = t.hatch_egg(&cx, 1) else {
            panic!()
        };
        assert_eq!((baby.level, baby.friendship(&data)), (1, 120));
        assert_eq!(t.party.len(), 2);
        assert!(t.egg.is_none() && t.nickname_offer == Some(baby.id));
    }
}
