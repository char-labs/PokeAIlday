//! macOS `LocalTrainerClass` and `localTrainerParty` (spec 2026-12-04-local-trainer-battles): the ordinary HGSS
//! trainer classes met through the encounter gauge. `local-trainers-v1.json` is the macOS app's, from
//! `scripts/export-hgss-trainer-classes.py` at the pinned pret revision.

use super::Cx;
use super::fighter::Fighter;
use super::game::Trainer;
use crate::l10n::Language;
use crate::pokemon::Random;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::OnceLock;

/// `GymChallenge.rulesVersion` for a gauge trainer.
pub const RULES_VERSION: &str = "local-trainer-v1";
/// App choice: after three wild encounters the fourth is a trainer.
pub const WILD_ENCOUNTERS_BEFORE_TRAINER: i64 = 3;
pub const MAXIMUM_PARTY_SIZE: usize = 5;
/// `KantoSpecies.tradeEvolutions`.
const TRADE_EVOLUTIONS: [(u32, u32); 4] = [(64, 65), (67, 68), (75, 76), (93, 94)];

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrainerClass {
    pub id: String,
    /// HGSS trainer class number.
    pub trainer_class: u32,
    /// `sPrizeMoneyTbl` entry used by `CalcPrizeMoney`.
    pub prize_factor: i64,
    /// The first original trainer's English `TRMSG_LOSE` pages; the Korean line is the app's translation.
    lose_pages: Vec<String>,
    /// Every original single-battle party of the class, #1-251 without legendaries, in party order.
    parties: Vec<Vec<u32>>,
    /// Johto stage 5: Swimmers, Juggler, Scientist and Boarder. The Johto release is on, so every class is met.
    #[serde(default)]
    pub johto: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Catalog {
    classes: Vec<TrainerClass>,
    species_lowest_trainer_level: HashMap<String, i64>,
}

fn catalog() -> &'static Catalog {
    static CATALOG: OnceLock<Catalog> = OnceLock::new();
    CATALOG.get_or_init(|| {
        serde_json::from_str(include_str!(
            "../../../macos/Projects/Domains/Pet/Domain/Resources/local-trainers-v1.json"
        ))
        .unwrap_or(Catalog {
            classes: Vec::new(),
            species_lowest_trainer_level: HashMap::new(),
        })
    })
}

/// A gauge trainer waiting to battle (`WildEncounter.Trainer`); `Trainer.pending` is their first Pokémon.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PendingTrainer {
    pub class_id: String,
    pub remaining: Vec<Fighter>,
}

impl PendingTrainer {
    pub fn class(&self) -> Option<&'static TrainerClass> {
        TrainerClass::all().iter().find(|c| c.id == self.class_id)
    }
}

impl TrainerClass {
    pub fn all() -> &'static [TrainerClass] {
        &catalog().classes
    }

    /// The battle id shared by `GymChallenge.gymId`, the artwork manifest and the screens.
    pub fn gym_id(&self) -> String {
        format!("trainer-{}", self.id)
    }

    /// `gym_id` for the screens, which keep the artwork id as a static name.
    pub fn art_id(&self) -> Option<&'static str> {
        const IDS: [&str; 19] = [
            "trainer-youngster",
            "trainer-lass",
            "trainer-camper",
            "trainer-picnicker",
            "trainer-bug-catcher",
            "trainer-hiker",
            "trainer-fisherman",
            "trainer-black-belt",
            "trainer-psychic",
            "trainer-firebreather",
            "trainer-biker",
            "trainer-bird-keeper",
            "trainer-ace-trainer-m",
            "trainer-ace-trainer-f",
            "trainer-swimmer-m",
            "trainer-swimmer-f",
            "trainer-juggler",
            "trainer-scientist",
            "trainer-boarder",
        ];
        IDS.into_iter()
            .find(|id| id.strip_prefix("trainer-") == Some(self.id.as_str()))
    }

    pub fn with_gym_id(id: &str) -> Option<&'static TrainerClass> {
        Self::all().iter().find(|c| c.gym_id() == id)
    }

    /// Korean names from the Korean Pokémon wiki's trainer-class list; not checked against a Korean ROM.
    pub fn name(&self, language: Language) -> String {
        language.s(match self.id.as_str() {
            "youngster" => "반바지 꼬마",
            "lass" => "짧은 치마",
            "camper" => "캠프보이",
            "picnicker" => "피크닉걸",
            "bug-catcher" => "곤충채집 소년",
            "hiker" => "등산가",
            "fisherman" => "낚시꾼",
            "black-belt" => "태권왕",
            "psychic" => "초능력자",
            "firebreather" => "불놀이꾼",
            "biker" => "폭주족",
            "ace-trainer-m" | "ace-trainer-f" => "엘리트트레이너",
            "swimmer-m" => "수영팬티 소년",
            "swimmer-f" => "비키니 아가씨",
            "juggler" => "저글러",
            "scientist" => "연구원",
            "boarder" => "보더",
            _ => "새 조련사",
        })
    }

    /// Shown when the trainer walks back in after losing (HGSS BattleWin). English is `lose_pages`.
    pub fn lose_pages(&self, language: Language) -> Vec<String> {
        if language == Language::English {
            return self.lose_pages.clone();
        }
        vec![
            match self.id.as_str() {
                "youngster" => "으윽…\n싸울 수 있는 포켓몬이 없어.",
                "lass" => "아, 안 돼, 안 돼!",
                "camper" => "흐음. 실망인걸.",
                "picnicker" => "칫.\n진지해지기도 전에 져 버렸어!",
                "bug-catcher" => "으아아앙…",
                "hiker" => "오, 오, 오!",
                "fisherman" => "풍덩!",
                "black-belt" => "우와아악!",
                "psychic" => "네 정신력이\n나보다 강하구나!",
                "firebreather" => "날은 맑은데\n내 마음엔 비가 내려…",
                "biker" => "미, 미안!",
                "ace-trainer-m" => "이럴 수가!",
                "ace-trainer-f" => "말도 안 돼! 믿을 수 없어!",
                "swimmer-m" => "알았어! 내가 졌어!",
                "swimmer-f" => "져 버렸네!",
                "juggler" => "휴우! 짜릿했어!",
                "scientist" => "사소한 전술 실수 하나로…",
                "boarder" => "너무 강해서 무서울 정도야!",
                _ => "끄아악!",
            }
            .to_string(),
        ]
    }

    /// HGSS `CalcPrizeMoney` doubled (app choice, 2026-12-05).
    pub fn prize(&self, last_level: i64) -> i64 {
        last_level * 4 * self.prize_factor * 2
    }

    /// Spec item 7: two below the centre for factor 4, one below otherwise, one lower again for three or more.
    fn base_level(center: i64, prize_factor: i64, party_size: usize) -> i64 {
        center - if prize_factor <= 4 { 2 } else { 1 } - i64::from(party_size >= 3)
    }

    /// The wild floor, raised to the lowest level the species has in any original trainer party.
    pub fn minimum_level(cx: &Cx, dex: u32) -> i64 {
        let wild =
            cx.d.all_encounters()
                .find(|e| e.dex == dex)
                .map_or(1, |e| e.minimum_level);
        wild.max(
            *catalog()
                .species_lowest_trainer_level
                .get(&dex.to_string())
                .unwrap_or(&1),
        )
    }

    /// Spec item 8: back to a pre-evolution while under the minimum level, then along level evolutions. Johto
    /// stage 5 also leads back through held-item trades and friendship (Steelix → Onix, Pikachu → Pichu).
    pub fn stage(cx: &Cx, dex: u32, level: i64) -> Option<u32> {
        let previous = |target: u32| {
            (1..=251u32)
                .find(|&d| {
                    cx.d.extra(d)
                        .and_then(|e| e.evolution)
                        .is_some_and(|(t, _)| t == target)
                })
                .or_else(|| TRADE_EVOLUTIONS.iter().find(|e| e.1 == target).map(|e| e.0))
                .or_else(|| {
                    crate::adventure::STONE_EVOLUTIONS
                        .iter()
                        .flat_map(|(_, table)| table.iter())
                        .find(|e| e.1 == target)
                        .map(|e| e.0)
                })
                .or_else(|| {
                    crate::pokemon::FRIENDSHIP_EVOLUTIONS
                        .iter()
                        .find(|e| e.1 == target)
                        .map(|e| e.0)
                })
                .or_else(|| {
                    crate::pokemon::HELD_ITEM_TRADE_EVOLUTIONS
                        .iter()
                        .find(|e| e.2 == target)
                        .map(|e| e.0)
                })
        };
        let mut dex = dex;
        while level < Self::minimum_level(cx, dex) {
            dex = previous(dex)?;
        }
        while let Some((next, at)) = cx.d.extra(dex).and_then(|e| e.evolution)
            && level >= at
            && level >= Self::minimum_level(cx, next)
        {
            dex = next;
        }
        Some(dex)
    }
}

/// App choice (user request 2026-12-04): a fourth Pokémon in 2 of 20 encounters, a fifth in 1 of 20.
fn wanted_party_size(roll: usize) -> usize {
    match roll {
        0 => 5,
        1 | 2 => 4,
        _ => 3,
    }
}

impl Trainer {
    /// `localTrainerParty` (spec items 5–9). Parties that leave nobody at the drawn levels are skipped.
    pub fn trainer_party(
        &self,
        cx: &Cx,
        class: &TrainerClass,
        random: &mut Random,
    ) -> Vec<Fighter> {
        let longest = class.parties.iter().map(Vec::len).max().unwrap_or(1);
        let limit = wanted_party_size(random.next(20))
            .min(self.party.len().max(1))
            .min(longest);
        let parties: Vec<&Vec<u32>> = class
            .parties
            .iter()
            .filter(|p| limit <= 3 || p.len() >= limit)
            .collect();
        if parties.is_empty() {
            return Vec::new();
        }
        let first = random.next(parties.len());
        for offset in 0..parties.len() {
            let source = parties[(first + offset) % parties.len()];
            let size = source.len().min(limit);
            let Some(&last) = source.last() else { continue };
            let members: Vec<u32> = source[..size - 1].iter().copied().chain([last]).collect();
            let base = TrainerClass::base_level(self.level_center(), class.prize_factor, size);
            let party: Vec<Fighter> = members
                .iter()
                .enumerate()
                .filter_map(|(index, &dex)| {
                    let level = (if index == members.len() - 1 {
                        base + 1
                    } else {
                        base - random.next(2) as i64
                    })
                    .clamp(2, 100);
                    let stage = TrainerClass::stage(cx, dex, level)?;
                    let species = cx.d.species_name(stage)?.to_owned();
                    let id = super::encounter::id_from_seed(random.0 ^ (index as u64 + 1));
                    let mut pet = Fighter::new(cx.d, &species, level, id);
                    // HGSS TrMon_FrustrationCheckAndSetFriendship.
                    pet.set_friendship(Some(255));
                    let ivs = self.wild_ivs(random);
                    pet.refresh_stats(cx.d, random, Some(ivs), None);
                    pet.moves = super::gym::level_up_moves(cx, &pet);
                    Some(pet)
                })
                .collect();
            if !party.is_empty() {
                return party;
            }
        }
        Vec::new()
    }
}

#[cfg(test)]
mod tests;
