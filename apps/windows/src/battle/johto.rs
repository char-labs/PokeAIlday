//! macOS `SpecialTrainer` (Green and Red), `JohtoGym` and `JohtoBoss` (Johto stage 5,
//! docs/plans/2026-12-18-johto-stage5-opponents.md): parties, prizes, schedules and the Full Restores the trainer AI
//! uses. Parties come from pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd as the macOS app has them.

use super::Cx;
use super::fighter::{BAbility, Fighter};
use super::gym::level_up_moves;
use crate::l10n::Language;
use crate::pokemon::Random;

/// Species, level, nature, ability slot, moves (empty: the last four level-up moves) and held item.
pub type Entry = (
    &'static str,
    i64,
    &'static str,
    i64,
    &'static [i64],
    Option<&'static str>,
);

/// `JohtoGym.party` / `SpecialTrainer.party`: fixed personality, held item and maximum friendship.
pub fn party(cx: &Cx, entries: &[Entry], ivs: i64, seed: u64, random: &mut Random) -> Vec<Fighter> {
    entries
        .iter()
        .enumerate()
        .map(|(i, &(species, level, nature, slot, moves, item))| {
            let id = super::encounter::id_from_seed(seed.wrapping_add(i as u64 + 1));
            let mut pet = Fighter::new(cx.d, species, level, id);
            // HGSS TrMon_FrustrationCheckAndSetFriendship.
            pet.set_friendship(Some(255));
            pet.ability = Some(BAbility {
                id: 0,
                identifier: String::new(),
                slot,
            });
            pet.refresh_stats(cx.d, random, Some([ivs; 6]), Some(nature));
            pet.held_item = item.map(str::to_string);
            pet.moves = if moves.is_empty() {
                level_up_moves(cx, &pet)
            } else {
                moves
                    .iter()
                    .filter_map(|&id| cx.d.callable(id).cloned())
                    .collect()
            };
            pet
        })
        .collect()
}

/// `SpecialTrainer`: Green after the eighth Kanto badge, Red after Green.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SpecialTrainer {
    Green,
    Red,
}

impl SpecialTrainer {
    pub const ALL: [SpecialTrainer; 2] = [SpecialTrainer::Green, SpecialTrainer::Red];

    pub fn raw(self) -> &'static str {
        match self {
            SpecialTrainer::Green => "green",
            SpecialTrainer::Red => "red",
        }
    }

    pub fn from_raw(raw: &str) -> Option<SpecialTrainer> {
        Self::ALL.into_iter().find(|t| t.raw() == raw)
    }

    pub fn name(self, language: Language) -> String {
        match self {
            SpecialTrainer::Green => language.c("그린", "trainer"),
            SpecialTrainer::Red => language.s("레드"),
        }
    }

    /// The representative the badge case shows: the highest level.
    pub fn ace(self) -> (&'static str, i64) {
        match self {
            SpecialTrainer::Green => ("Pidgeot", 60),
            SpecialTrainer::Red => ("Pikachu", 88),
        }
    }

    /// `rematchAce`: Green's rematch party is stronger; Red's never changes.
    pub fn rematch_ace(self) -> (&'static str, i64) {
        match self {
            SpecialTrainer::Green => ("Pidgeot", 72),
            SpecialTrainer::Red => self.ace(),
        }
    }

    /// Green's own evening in pmtel_book.json (`GymRematch.greenSchedule`), as in `JohtoGymBadge::schedule`.
    pub const GREEN_SCHEDULE: (u32, bool) = (1, true);

    /// `party(rematch: true)`: Green's trainer 727 with Rhydon for Rhyperior (the first at 12 IVs, difficulty 100).
    pub fn rematch_party(self, cx: &Cx, seed: u64, random: &mut Random) -> Vec<Fighter> {
        if self == SpecialTrainer::Red {
            return party(cx, self.entries(), self.ivs(), seed, random);
        }
        const LEAD: &[Entry] = &[("Exeggutor", 67, "adamant", 1, &[437, 94, 153, 433], None)];
        #[rustfmt::skip]
        const REST: &[Entry] = &[
            ("Machamp", 69, "sassy", 2, &[223, 444, 374, 89], Some("iron-ball")),
            ("Rhydon", 70, "gentle", 2, &[224, 444, 422, 89], None),
            ("Arcanine", 68, "naughty", 2, &[394, 245, 422, 242], None),
            ("Tyranitar", 70, "serious", 2, &[67, 424, 157, 89], None),
            ("Pidgeot", 72, "careful", 2, &[216, 104, 403, 211], Some("sitrus-berry")),
        ];
        let mut out = party(cx, LEAD, 12, seed, random);
        out.extend(party(cx, REST, self.ivs(), seed.wrapping_add(1), random));
        out
    }

    /// pret/pokeheartgold trainers 261 and 260; Green 30 IVs, Red 6V (user decision 2026-12-20).
    pub fn entries(self) -> &'static [Entry] {
        match self {
            SpecialTrainer::Green => &[
                ("Exeggutor", 55, "quiet", 1, &[437, 94, 95, 433], None),
                ("Arcanine", 58, "brave", 1, &[46, 406, 394, 245], None),
                ("Rhydon", 58, "calm", 2, &[224, 444, 422, 89], None),
                ("Gyarados", 52, "sassy", 2, &[423, 127, 349, 216], None),
                ("Machamp", 56, "gentle", 2, &[223, 89, 444, 9], None),
                (
                    "Pidgeot",
                    60,
                    "sassy",
                    2,
                    &[216, 18, 403, 119],
                    Some("sitrus-berry"),
                ),
            ],
            SpecialTrainer::Red => &[
                (
                    "Pikachu",
                    88,
                    "bashful",
                    1,
                    &[344, 231, 98, 85],
                    Some("light-ball"),
                ),
                ("Lapras", 80, "brave", 2, &[59, 362, 94, 34], None),
                ("Snorlax", 82, "hardy", 2, &[247, 242, 59, 416], None),
                ("Venusaur", 84, "sassy", 2, &[188, 202, 79, 338], None),
                ("Charizard", 84, "relaxed", 2, &[394, 403, 307, 406], None),
                ("Blastoise", 84, "naive", 2, &[411, 308, 59, 430], None),
            ],
        }
    }

    pub fn ivs(self) -> i64 {
        match self {
            SpecialTrainer::Green => 30,
            SpecialTrainer::Red => 31,
        }
    }

    /// HGSS field banks 449/125 in Blue's voice, rewritten where the app differs.
    /// The rematch lines are HGSS msg_0533 34 and 35.
    pub fn opening_pages(self, cx: &Cx, rematch: bool) -> Vec<String> {
        match self {
            SpecialTrainer::Green if rematch => {
                vec![cx.s("그린: 좋아!\n나한테 지러 와 줘서 고맙다!")]
            }
            SpecialTrainer::Green => [
                "그린: 여어 왔구나",
                "네가 관장들이랑 싸우는 동안\n나도 놀고만 있진 않았어",
                "지금은 한없이\n싸우고 싶은 기분인걸!",
                "...... ...... ......",
                "네가 관동의 배지를\n전부 모았다고?",
                "하하하 그 정도로\n벌써 우쭐해진 거냐!",
                "뭐 좋아\n싸우면 알게 되는 거야",
                "네 실력인지\n포켓몬의 실력인지 말이야!",
            ]
            .iter()
            .map(|s| cx.s(s))
            .collect(),
            SpecialTrainer::Red => vec![summit_silence(cx)],
        }
    }

    pub fn after_battle_pages(self, cx: &Cx, rematch: bool) -> Vec<String> {
        match self {
            SpecialTrainer::Green if rematch => {
                vec![cx.s("그린: 하하하!\n겁을 줘도 전혀 안 통하는걸!")]
            }
            SpecialTrainer::Green => [
                "그린: 뭐야!",
                "내가 이런 녀석에게\n지다니!!",
                "...... ...... ......\n...쳇 할 수 없군",
            ]
            .iter()
            .map(|s| cx.s(s))
            .collect(),
            SpecialTrainer::Red => vec![summit_silence(cx)],
        }
    }

    pub fn defeat_line(self, cx: &Cx) -> String {
        match self {
            SpecialTrainer::Green => cx.s("그것이 관동\n최강의 실력..."),
            SpecialTrainer::Red => cx.s("...... ...... ......!"),
        }
    }
}

fn summit_silence(cx: &Cx) -> String {
    cx.s("...... ...... ......\n...... ...... ......")
}

/// `JohtoGymBadge`: eight Johto Gyms after the eighth Kanto badge, counted apart from `GymBadge`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum JohtoGymBadge {
    Zephyr,
    Hive,
    Plain,
    Fog,
    Storm,
    Mineral,
    Glacier,
    Rising,
}

use JohtoGymBadge::*;

impl JohtoGymBadge {
    pub const ALL: [JohtoGymBadge; 8] = [Zephyr, Hive, Plain, Fog, Storm, Mineral, Glacier, Rising];

    pub fn raw(self) -> &'static str {
        [
            "zephyr", "hive", "plain", "fog", "storm", "mineral", "glacier", "rising",
        ][self.index()]
    }

    pub fn from_raw(raw: &str) -> Option<JohtoGymBadge> {
        Self::ALL.into_iter().find(|b| b.raw() == raw)
    }

    pub fn index(self) -> usize {
        Self::ALL.iter().position(|&b| b == self).unwrap_or(0)
    }

    pub fn next(after: usize) -> Option<JohtoGymBadge> {
        Self::ALL.get(after).copied()
    }

    /// The label under the badge in the badge case.
    pub fn short_name(self, language: Language) -> String {
        language.s([
            "윙",
            "인섹트",
            "레귤러",
            "팬텀",
            "쇼크",
            "스틸",
            "아이스",
            "라이징",
        ][self.index()])
    }

    pub fn badge_name(self, language: Language) -> String {
        language.s([
            "윙배지",
            "인섹트배지",
            "레귤러배지",
            "팬텀배지",
            "쇼크배지",
            "스틸배지",
            "아이스배지",
            "라이징배지",
        ][self.index()])
    }

    pub fn leader_name(self, language: Language) -> String {
        language.s([
            "비상", "호일", "꼭두", "유빈", "사도", "규리", "류옹", "이향",
        ][self.index()])
    }

    pub fn city(self, language: Language) -> String {
        language.s([
            "도라지시티",
            "고동마을",
            "금빛시티",
            "인주시티",
            "진청시티",
            "담청시티",
            "황토마을",
            "검은먹시티",
        ][self.index()])
    }

    /// Rematch notice copy written for this app, in each leader's voice.
    pub fn invitation(self, language: Language) -> String {
        language.s([
            "내 새 포켓몬들이 더 높이 날게 됐어. 확인하러 와!",
            "벌레 포켓몬 연구가 한 단계 나아갔어. 배틀로 보여 줄게!",
            "이번엔 안 울 거야! 아마도… 얼른 와!",
            "오늘 네가 올 미래가 보였어.",
            "수행으로 단련한 주먹을 받아 봐라! 우오오!",
            "저기… 강철 포켓몬들과 기다리고 있을게요.",
            "겨울을 견딘 늙은이의 배틀을 다시 보여 주마.",
            "드래곤 사용자의 자존심을 걸고 다시 붙어 보자!",
        ][self.index()])
    }

    /// The weekday (1 = Sunday) and whether the slot is the evening one (user decision 2026-12-18).
    pub fn schedule(self) -> (u32, bool) {
        [
            (7, true),
            (2, true),
            (7, false),
            (3, true),
            (4, true),
            (5, false),
            (1, false),
            (6, true),
        ][self.index()]
    }

    pub fn hours(self) -> std::ops::Range<u32> {
        if self.schedule().1 { 18..24 } else { 12..18 }
    }

    pub fn is_open(self, weekday: u32, hour: u32) -> bool {
        self.schedule().0 == weekday && self.hours().contains(&hour)
    }

    /// The original leader TM when the app has it, otherwise one of the leader's type (user decision 2026-12-20).
    pub fn machine(self) -> &'static str {
        [
            "tm40", "tm81", "tm68", "tm30", "tm31", "tm23", "tm13", "tm59",
        ][self.index()]
    }

    /// Species, level, fixed moves (empty: level-up moves) and held item of the first battle.
    pub fn first_members(
        self,
    ) -> &'static [(&'static str, i64, &'static [i64], Option<&'static str>)] {
        match self {
            Zephyr => &[
                ("Pidgeotto", 50, &[], None),
                ("Noctowl", 51, &[355, 403, 247, 297], None),
                ("Dodrio", 51, &[], None),
                ("Pidgeot", 53, &[216, 104, 207, 355], Some("sitrus-berry")),
            ],
            Hive => &[
                ("Scyther", 52, &[], Some("sitrus-berry")),
                ("Pinsir", 53, &[89, 12, 404, 317], None),
                ("Heracross", 53, &[370, 224, 444, 68], None),
                ("Scizor", 55, &[418, 404, 14, 276], None),
            ],
            Plain => &[
                ("Girafarig", 53, &[94, 247, 347, 226], None),
                ("Clefable", 54, &[59, 87, 126, 347], None),
                ("Ursaring", 54, &[], None),
                ("Miltank", 56, &[34, 358, 214, 156], Some("lum-berry")),
            ],
            Fog => &[
                ("Haunter", 55, &[], None),
                ("Misdreavus", 56, &[], None),
                ("Xatu", 56, &[], None),
                ("Gengar", 58, &[95, 109, 247, 411], Some("sitrus-berry")),
            ],
            Storm => &[
                ("Hitmonchan", 56, &[183, 207, 68, 104], None),
                ("Hitmonlee", 57, &[136, 252, 299, 370], None),
                ("Primeape", 57, &[370, 371, 9, 207], None),
                ("Hitmontop", 57, &[], None),
                ("Poliwrath", 59, &[104, 127, 170, 164], Some("sitrus-berry")),
            ],
            Mineral => &[
                ("Magneton", 58, &[], None),
                ("Magneton", 59, &[], None),
                ("Skarmory", 59, &[403, 191, 400, 211], None),
                ("Forretress", 59, &[], None),
                ("Steelix", 61, &[444, 38, 46, 231], Some("sitrus-berry")),
            ],
            Glacier => &[
                ("Cloyster", 60, &[], None),
                ("Jynx", 60, &[], None),
                ("Sneasel", 60, &[], None),
                ("Dewgong", 61, &[291, 329, 214, 156], None),
                ("Piloswine", 63, &[], Some("sitrus-berry")),
            ],
            Rising => &[
                ("Dragonair", 61, &[86, 407, 85, 53], None),
                ("Gyarados", 62, &[349, 89, 127, 406], None),
                ("Aerodactyl", 62, &[89, 422, 157, 46], None),
                ("Charizard", 62, &[421, 403, 337, 424], None),
                ("Dragonite", 64, &[87, 219, 225, 63], None),
                ("Kingdra", 65, &[281, 56, 58, 225], Some("sitrus-berry")),
            ],
        }
    }

    /// The original rematch six (trainers 712–719) with 1st/2nd-generation stand-ins.
    pub fn rematch_entries(self) -> &'static [Entry] {
        match self {
            Zephyr => &[
                ("Dodrio", 53, "lonely", 1, &[], None),
                ("Noctowl", 55, "mild", 1, &[355, 403, 247, 297], None),
                ("Fearow", 55, "lax", 1, &[], Some("flame-orb")),
                ("Murkrow", 57, "careful", 1, &[], None),
                ("Pidgeotto", 51, "naive", 1, &[], None),
                ("Pidgeot", 59, "lax", 1, &[216, 104, 207, 355], None),
            ],
            Hive => &[
                (
                    "Scizor",
                    59,
                    "gentle",
                    2,
                    &[418, 404, 14, 276],
                    Some("sitrus-berry"),
                ),
                ("Venomoth", 51, "hardy", 2, &[], None),
                ("Yanma", 55, "quirky", 2, &[], None),
                ("Pinsir", 58, "timid", 2, &[89, 12, 404, 317], None),
                ("Heracross", 57, "gentle", 2, &[370, 224, 444, 68], None),
                ("Beedrill", 55, "mild", 2, &[], Some("sitrus-berry")),
            ],
            Plain => &[
                ("Girafarig", 55, "quiet", 1, &[94, 247, 347, 226], None),
                ("Lickitung", 53, "docile", 1, &[], None),
                ("Ursaring", 57, "lax", 1, &[], None),
                ("Wigglytuff", 57, "naive", 2, &[], None),
                ("Clefable", 55, "sassy", 2, &[59, 87, 126, 347], None),
                (
                    "Miltank",
                    61,
                    "hasty",
                    2,
                    &[34, 358, 214, 156],
                    Some("lum-berry"),
                ),
            ],
            Fog => &[
                ("Xatu", 55, "bashful", 2, &[], Some("sitrus-berry")),
                ("Haunter", 55, "docile", 2, &[], None),
                ("Murkrow", 55, "gentle", 2, &[], None),
                ("Misdreavus", 57, "impish", 2, &[], None),
                ("Gengar", 60, "quiet", 2, &[95, 109, 247, 411], None),
                ("Gengar", 60, "quiet", 2, &[164, 247, 85, 194], None),
            ],
            Storm => &[
                ("Hitmontop", 57, "impish", 1, &[], Some("sitrus-berry")),
                ("Hitmonchan", 55, "bashful", 2, &[183, 207, 68, 104], None),
                ("Hitmonlee", 58, "naive", 2, &[136, 252, 299, 370], None),
                ("Heracross", 57, "gentle", 2, &[], Some("toxic-orb")),
                ("Primeape", 59, "careful", 2, &[370, 371, 9, 207], None),
                (
                    "Poliwrath",
                    63,
                    "brave",
                    2,
                    &[104, 127, 170, 164],
                    Some("sitrus-berry"),
                ),
            ],
            Mineral => &[
                ("Forretress", 55, "rash", 1, &[], None),
                ("Magneton", 59, "impish", 2, &[], None),
                ("Skarmory", 55, "naughty", 2, &[403, 191, 400, 211], None),
                ("Magneton", 53, "modest", 2, &[], None),
                ("Scizor", 55, "sassy", 2, &[], None),
                ("Steelix", 65, "modest", 2, &[444, 38, 46, 231], None),
            ],
            Glacier => &[
                ("Jynx", 59, "quirky", 1, &[], None),
                (
                    "Dewgong",
                    61,
                    "mild",
                    1,
                    &[291, 329, 214, 156],
                    Some("lum-berry"),
                ),
                ("Cloyster", 55, "timid", 1, &[], None),
                ("Sneasel", 55, "docile", 1, &[], None),
                ("Lapras", 57, "rash", 2, &[], None),
                ("Piloswine", 63, "quiet", 2, &[], Some("sitrus-berry")),
            ],
            Rising => &[
                ("Gyarados", 59, "hardy", 1, &[349, 89, 127, 406], None),
                ("Dragonair", 55, "timid", 1, &[86, 407, 85, 53], None),
                ("Aerodactyl", 55, "mild", 1, &[89, 422, 157, 46], None),
                ("Kingdra", 59, "brave", 2, &[281, 56, 58, 225], None),
                ("Charizard", 55, "impish", 2, &[421, 403, 337, 424], None),
                (
                    "Dragonite",
                    63,
                    "bold",
                    2,
                    &[87, 219, 225, 63],
                    Some("sitrus-berry"),
                ),
            ],
        }
    }

    /// `JohtoGym.prize(for:)`: the Kanto first-battle formula on the highest level.
    pub fn prize(self) -> i64 {
        self.first_members().iter().map(|m| m.1).max().unwrap_or(0) * 4 * 30
    }

    /// HGSS CalcPrizeMoney with the last member's level.
    pub fn rematch_prize(self) -> i64 {
        self.rematch_entries().last().map_or(0, |e| e.1) * 4 * 30
    }

    /// `firstParty`: 6V, Hardy, fixed or level-up moves and the original held items; the ability is drawn as for
    /// the Kanto leaders.
    pub fn first_party(self, cx: &Cx, seed: u64, random: &mut Random) -> Vec<Fighter> {
        self.first_members()
            .iter()
            .enumerate()
            .map(|(i, &(species, level, moves, item))| {
                let id = super::encounter::id_from_seed(seed.wrapping_add(i as u64 + 1));
                let mut pet = Fighter::new(cx.d, species, level, id);
                pet.set_friendship(Some(255));
                pet.refresh_stats(cx.d, random, Some([31; 6]), Some("hardy"));
                pet.held_item = item.map(str::to_string);
                pet.moves = if moves.is_empty() {
                    level_up_moves(cx, &pet)
                } else {
                    moves
                        .iter()
                        .filter_map(|&id| cx.d.callable(id).cloned())
                        .collect()
                };
                pet
            })
            .collect()
    }
}

/// `JohtoBoss`: the Elite Four and Lance after the eighth Johto badge, and Silver once a week.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum JohtoBoss {
    Will,
    Koga,
    Bruno,
    Karen,
    Lance,
    Silver,
}

impl JohtoBoss {
    pub const ALL: [JohtoBoss; 6] = [
        JohtoBoss::Will,
        JohtoBoss::Koga,
        JohtoBoss::Bruno,
        JohtoBoss::Karen,
        JohtoBoss::Lance,
        JohtoBoss::Silver,
    ];
    /// Challenge order; Lance opens after the four.
    pub const LEAGUE: [JohtoBoss; 5] = [
        JohtoBoss::Will,
        JohtoBoss::Koga,
        JohtoBoss::Bruno,
        JohtoBoss::Karen,
        JohtoBoss::Lance,
    ];

    pub fn raw(self) -> &'static str {
        ["will", "koga", "bruno", "karen", "lance", "silver"][self as usize]
    }

    pub fn from_raw(raw: &str) -> Option<JohtoBoss> {
        Self::ALL.into_iter().find(|b| b.raw() == raw)
    }

    pub fn name(self, language: Language) -> String {
        language.s(["일목", "독수", "시바", "카렌", "목호", "실버"][self as usize])
    }

    /// HGSS msg_0730 class names.
    pub fn class_name(self, language: Language) -> String {
        language.s(match self {
            JohtoBoss::Lance => "챔피언",
            JohtoBoss::Silver => "라이벌",
            _ => "사천왕",
        })
    }

    /// sPrizeMoneyTbl factors.
    fn prize_factor(self) -> i64 {
        match self {
            JohtoBoss::Lance => 50,
            JohtoBoss::Silver => 16,
            _ => 30,
        }
    }

    /// The four are 3 levels and Lance 1 level above the spec table (user decisions 2026-12-20).
    pub fn elite_party(self) -> &'static [Entry] {
        match self {
            JohtoBoss::Will => &[
                ("Xatu", 61, "careful", 1, &[369, 382, 109, 94], None),
                ("Jynx", 62, "quirky", 1, &[3, 142, 8, 94], None),
                ("Exeggutor", 62, "bold", 1, &[115, 95, 121, 94], None),
                ("Slowbro", 63, "bashful", 2, &[174, 133, 352, 94], None),
                (
                    "Xatu",
                    65,
                    "modest",
                    2,
                    &[332, 466, 109, 94],
                    Some("sitrus-berry"),
                ),
            ],
            JohtoBoss::Koga => &[
                ("Ariados", 63, "bashful", 2, &[398, 169, 226, 202], None),
                ("Venomoth", 64, "docile", 2, &[48, 16, 94, 92], None),
                ("Forretress", 65, "gentle", 2, &[182, 129, 153, 390], None),
                ("Muk", 65, "naughty", 2, &[107, 103, 441, 92], None),
                (
                    "Crobat",
                    67,
                    "lax",
                    2,
                    &[104, 98, 17, 305],
                    Some("sitrus-berry"),
                ),
            ],
            JohtoBoss::Bruno => &[
                ("Hitmontop", 64, "quirky", 2, &[68, 98, 91, 167], None),
                ("Hitmonlee", 64, "hasty", 2, &[207, 116, 136, 299], None),
                ("Hitmonchan", 64, "calm", 2, &[9, 8, 7, 418], None),
                ("Onix", 65, "lax", 2, &[225, 89, 201, 157], None),
                (
                    "Machamp",
                    67,
                    "mild",
                    2,
                    &[157, 193, 279, 238],
                    Some("sitrus-berry"),
                ),
            ],
            JohtoBoss::Karen => &[
                ("Umbreon", 65, "modest", 1, &[104, 109, 185, 371], None),
                ("Vileplume", 65, "docile", 1, &[78, 51, 236, 80], None),
                ("Gengar", 66, "impish", 1, &[122, 180, 411, 194], None),
                ("Murkrow", 66, "quirky", 2, &[365, 18, 389, 185], None),
                (
                    "Houndoom",
                    67,
                    "docile",
                    2,
                    &[417, 399, 53, 242],
                    Some("sitrus-berry"),
                ),
            ],
            JohtoBoss::Lance => &[
                ("Gyarados", 69, "bold", 1, &[175, 406, 127, 423], None),
                ("Dragonite", 73, "naive", 1, &[86, 407, 87, 63], None),
                ("Dragonite", 73, "naive", 1, &[86, 407, 59, 63], None),
                ("Aerodactyl", 71, "lonely", 2, &[332, 242, 157, 422], None),
                ("Charizard", 71, "sassy", 2, &[421, 403, 337, 424], None),
                (
                    "Dragonite",
                    76,
                    "sassy",
                    2,
                    &[126, 219, 200, 63],
                    Some("sitrus-berry"),
                ),
            ],
            JohtoBoss::Silver => &[],
        }
    }

    /// Spec item 6: one Kanto badge (Lv.18), two or three (22), four (32–34), five to seven (40), eight (50),
    /// then eight Johto badges (60).
    pub fn silver_stage(kanto_badges: i64, johto_badges: usize) -> usize {
        if johto_badges == JohtoGymBadge::ALL.len() {
            return 5;
        }
        match kanto_badges {
            ..2 => 0,
            2..=3 => 1,
            4 => 2,
            5..=7 => 3,
            _ => 4,
        }
    }

    /// Silver takes the Johto starter strong against the player's: Grass 0, Fire 1, Water 2.
    pub fn silver_column(player_starter_dex: Option<u32>) -> usize {
        let Some(dex) = player_starter_dex else {
            return 0;
        };
        let element = match dex {
            1..=9 => (dex - 1) / 3,
            152..=160 => (dex - 152) / 3,
            _ => 2,
        };
        (element as usize + 1) % 3
    }

    /// Two Full Restores for the Elite Four and Silver's last party, four for Lance.
    pub fn trainer_items(self, silver_stage: usize) -> usize {
        match self {
            JohtoBoss::Lance => 4,
            JohtoBoss::Silver => {
                if silver_stage == 5 {
                    2
                } else {
                    0
                }
            }
            _ => 2,
        }
    }

    pub fn prize(self, last_level: i64) -> i64 {
        last_level * 4 * self.prize_factor()
    }
}

/// Rows: Silver's starter Grass, Fire, Water; columns: the six badge stages.
pub fn silver_party(column: usize, stage: usize) -> &'static [Entry] {
    const GRASS: [&[Entry]; 6] = [
        &[
            ("Gastly", 14, "modest", 1, &[], None),
            ("Zubat", 16, "brave", 1, &[], None),
            ("Bayleef", 18, "serious", 1, &[], None),
        ],
        &[
            ("Gastly", 20, "careful", 1, &[122, 109, 212, 174], None),
            ("Magnemite", 18, "timid", 1, &[86, 84, 48, 49], None),
            ("Zubat", 20, "hardy", 1, &[310, 48, 44, 17], None),
            ("Bayleef", 22, "calm", 1, &[235, 115, 345, 77], None),
        ],
        &[
            ("Golbat", 32, "lonely", 1, &[310, 44, 109, 314], None),
            ("Magnemite", 30, "docile", 1, &[48, 209, 49, 86], None),
            ("Haunter", 32, "quirky", 1, &[109, 212, 174, 247], None),
            ("Sneasel", 34, "hasty", 1, &[196, 98, 154, 185], None),
            ("Meganium", 34, "gentle", 1, &[115, 235, 77, 80], None),
        ],
        &[
            ("Sneasel", 36, "impish", 1, &[98, 196, 185, 154], None),
            ("Golbat", 38, "hasty", 1, &[310, 44, 109, 314], None),
            ("Magneton", 37, "relaxed", 1, &[209, 48, 86, 443], None),
            ("Haunter", 37, "careful", 1, &[212, 174, 247, 109], None),
            ("Kadabra", 37, "timid", 1, &[50, 60, 105, 115], None),
            ("Meganium", 40, "docile", 1, &[115, 80, 77, 235], None),
        ],
        &[
            ("Sneasel", 46, "hardy", 1, &[98, 196, 185, 421], None),
            ("Golbat", 47, "quiet", 1, &[305, 44, 109, 314], None),
            ("Magneton", 46, "sassy", 1, &[435, 48, 86, 443], None),
            ("Gengar", 48, "serious", 1, &[212, 174, 247, 109], None),
            ("Alakazam", 48, "bashful", 1, &[50, 105, 115, 94], None),
            ("Meganium", 50, "relaxed", 1, &[80, 77, 235, 113], None),
        ],
        &[
            ("Sneasel", 55, "adamant", 1, &[196, 421, 185, 232], None),
            ("Crobat", 58, "rash", 1, &[92, 44, 109, 314], None),
            ("Magneton", 55, "mild", 1, &[435, 429, 86, 443], None),
            ("Gengar", 56, "naughty", 1, &[399, 188, 247, 109], None),
            ("Alakazam", 56, "timid", 1, &[105, 411, 94, 115], None),
            ("Meganium", 60, "docile", 1, &[80, 34, 113, 235], None),
        ],
    ];
    const FIRE: [&[Entry]; 6] = [
        &[
            ("Gastly", 14, "adamant", 1, &[], None),
            ("Zubat", 16, "gentle", 1, &[], None),
            ("Quilava", 18, "quirky", 1, &[], None),
        ],
        &[
            ("Gastly", 20, "hasty", 1, &[122, 109, 212, 174], None),
            ("Magnemite", 18, "careful", 1, &[86, 84, 48, 49], None),
            ("Zubat", 20, "relaxed", 1, &[310, 48, 44, 17], None),
            ("Quilava", 22, "timid", 1, &[172, 108, 52, 98], None),
        ],
        &[
            ("Golbat", 32, "serious", 1, &[310, 44, 109, 314], None),
            ("Magnemite", 30, "hasty", 1, &[48, 209, 49, 86], None),
            ("Haunter", 32, "timid", 1, &[109, 212, 174, 247], None),
            ("Sneasel", 34, "sassy", 1, &[196, 98, 154, 185], None),
            ("Quilava", 34, "careful", 1, &[108, 129, 98, 172], None),
        ],
        &[
            ("Sneasel", 36, "gentle", 1, &[98, 196, 185, 154], None),
            ("Golbat", 38, "bashful", 1, &[310, 44, 109, 314], None),
            ("Magneton", 37, "naive", 1, &[209, 48, 86, 443], None),
            ("Haunter", 37, "hasty", 1, &[212, 174, 247, 109], None),
            ("Kadabra", 37, "quiet", 1, &[50, 60, 105, 115], None),
            ("Typhlosion", 40, "modest", 1, &[436, 129, 98, 172], None),
        ],
        &[
            ("Sneasel", 46, "hasty", 1, &[98, 196, 185, 421], None),
            ("Golbat", 47, "sassy", 1, &[305, 44, 109, 314], None),
            ("Magneton", 46, "impish", 1, &[435, 48, 86, 443], None),
            ("Gengar", 48, "quiet", 1, &[212, 174, 247, 109], None),
            ("Alakazam", 48, "careful", 1, &[50, 105, 115, 94], None),
            ("Typhlosion", 50, "naive", 1, &[53, 98, 172, 129], None),
        ],
        &[
            ("Sneasel", 55, "impish", 1, &[196, 421, 185, 232], None),
            ("Crobat", 58, "bold", 1, &[92, 44, 109, 314], None),
            ("Magneton", 55, "gentle", 1, &[435, 429, 86, 443], None),
            ("Gengar", 56, "lax", 1, &[399, 188, 247, 109], None),
            ("Alakazam", 56, "modest", 1, &[105, 411, 94, 115], None),
            ("Typhlosion", 60, "rash", 1, &[205, 53, 261, 129], None),
        ],
    ];
    const WATER: [&[Entry]; 6] = [
        &[
            ("Gastly", 14, "bold", 1, &[], None),
            ("Zubat", 16, "careful", 1, &[], None),
            ("Croconaw", 18, "sassy", 1, &[], None),
        ],
        &[
            ("Gastly", 20, "jolly", 1, &[122, 109, 212, 174], None),
            ("Magnemite", 18, "hardy", 1, &[86, 84, 48, 49], None),
            ("Zubat", 20, "lax", 1, &[310, 48, 44, 17], None),
            ("Croconaw", 22, "impish", 1, &[184, 423, 55, 44], None),
        ],
        &[
            ("Golbat", 30, "bashful", 1, &[310, 44, 109, 314], None),
            ("Magnemite", 28, "careful", 1, &[48, 209, 49, 86], None),
            ("Haunter", 30, "sassy", 1, &[109, 212, 174, 247], None),
            ("Sneasel", 32, "adamant", 1, &[196, 98, 154, 185], None),
            ("Feraligatr", 32, "quiet", 1, &[423, 55, 242, 37], None),
        ],
        &[
            ("Sneasel", 36, "adamant", 1, &[98, 196, 185, 154], None),
            ("Golbat", 38, "hardy", 1, &[310, 44, 109, 314], None),
            ("Magneton", 37, "brave", 1, &[209, 48, 86, 443], None),
            ("Haunter", 37, "bashful", 1, &[212, 174, 247, 109], None),
            ("Kadabra", 37, "quirky", 1, &[50, 60, 105, 115], None),
            ("Feraligatr", 40, "bold", 1, &[127, 423, 242, 163], None),
        ],
        &[
            ("Sneasel", 46, "mild", 1, &[98, 196, 185, 421], None),
            ("Golbat", 47, "impish", 1, &[305, 44, 109, 314], None),
            ("Magneton", 46, "jolly", 1, &[435, 48, 86, 443], None),
            ("Gengar", 48, "adamant", 1, &[212, 174, 247, 109], None),
            ("Alakazam", 48, "lax", 1, &[50, 105, 115, 94], None),
            ("Feraligatr", 50, "bashful", 1, &[127, 423, 242, 163], None),
        ],
        &[
            ("Sneasel", 55, "rash", 1, &[196, 421, 185, 232], None),
            ("Crobat", 58, "timid", 1, &[92, 44, 109, 314], None),
            ("Magneton", 55, "relaxed", 1, &[435, 429, 86, 443], None),
            ("Gengar", 56, "calm", 1, &[399, 188, 247, 109], None),
            ("Alakazam", 56, "lonely", 1, &[105, 411, 94, 115], None),
            ("Feraligatr", 60, "lonely", 1, &[242, 401, 163, 423], None),
        ],
    ];
    [GRASS, FIRE, WATER][column.min(2)][stage.min(5)]
}

/// `trainerItemCount`: Full Restores the trainer carries. A Johto leader has two (three in a rematch), Red four,
/// the league and Silver their own count.
pub fn trainer_item_count(gym_id: &str, rematch: bool, count: usize) -> usize {
    if JohtoGymBadge::from_raw(gym_id).is_some() {
        return if rematch { 3 } else { 2 };
    }
    if gym_id == SpecialTrainer::Red.raw() {
        return 4;
    }
    if JohtoBoss::from_raw(gym_id).is_some() {
        count
    } else {
        0
    }
}

/// `hasLastOpponentDialogue`: Green and the Johto leaders and bosses speak when their last Pokémon comes out.
pub fn has_last_opponent_dialogue(gym_id: &str) -> bool {
    gym_id == SpecialTrainer::Green.raw()
        || JohtoGymBadge::from_raw(gym_id).is_some()
        || JohtoBoss::from_raw(gym_id).is_some()
}

use super::dialogue::{TrainerScript, boss_script, gym_script};
use super::game::{OnStep, Trainer};
use super::gym::GymBadge;
use super::{BattleState, Step, TrainerAppearance};

/// The Monday 0:00 local time of the week containing `now`; `weekday` counts from 1 on Sunday and
/// `second_of_day` is the local clock.
pub fn week_start(now: i64, weekday: u32, second_of_day: u32) -> i64 {
    let days_since_monday = i64::from((weekday + 5) % 7);
    now - days_since_monday * 86_400 - i64::from(second_of_day)
}

impl Trainer {
    fn kanto_complete(&self) -> bool {
        self.badges >= GymBadge::ALL.len() as i64
    }

    pub fn has_defeated(&self, raw: &str) -> bool {
        self.defeated_special_trainers.iter().any(|d| d == raw)
    }

    /// Hidden until all eight badges, Red only after beating Green.
    pub fn revealed_special_trainers(&self) -> Vec<SpecialTrainer> {
        if !self.kanto_complete() {
            return Vec::new();
        }
        if self.has_defeated(SpecialTrainer::Green.raw()) {
            SpecialTrainer::ALL.to_vec()
        } else {
            vec![SpecialTrainer::Green]
        }
    }

    /// `canBattle(_:at:)`: Green comes back every Sunday evening like a leader, one win a week. Red follows HGSS: he
    /// leaves after a loss and returns each time Lance is beaten (2026-12-22 user decision).
    pub fn can_battle(
        &self,
        trainer: SpecialTrainer,
        (weekday, hour): (u32, u32),
        now: i64,
    ) -> bool {
        if !self.revealed_special_trainers().contains(&trainer) {
            return false;
        }
        if !self.has_defeated(trainer.raw()) {
            return true;
        }
        match trainer {
            SpecialTrainer::Green => {
                let schedule = SpecialTrainer::GREEN_SCHEDULE;
                weekday == schedule.0
                    && (18..24).contains(&hour)
                    && !self.has_won_rematch(trainer.raw(), now, weekday, schedule)
            }
            SpecialTrainer::Red => self.red_returned,
        }
    }

    /// The first one not beaten yet.
    pub fn next_special_trainer(&self) -> Option<SpecialTrainer> {
        self.revealed_special_trainers()
            .into_iter()
            .find(|t| !self.has_defeated(t.raw()))
    }

    /// A revealed trainer the player has not battled yet.
    pub fn has_new_special_trainer(&self) -> bool {
        self.revealed_special_trainers()
            .iter()
            .any(|t| !self.met_special_trainers.iter().any(|m| m == t.raw()))
    }

    pub fn johto_badge_tier(&self) -> usize {
        self.earned_johto_badges.len()
    }

    /// The next Johto leader, one at a time in the original order, after all eight Kanto badges.
    pub fn next_johto_gym(&self) -> Option<JohtoGymBadge> {
        if !self.kanto_complete() {
            return None;
        }
        JohtoGymBadge::next(self.johto_badge_tier())
    }

    pub fn johto_rematch_unlocked(&self) -> bool {
        self.kanto_complete() && self.johto_badge_tier() == JohtoGymBadge::ALL.len()
    }

    /// The next of the Elite Four or Lance after the eighth Johto badge. A loss restarts the run at Will, and so
    /// does beating Lance, so the league can always be challenged again (2026-12-22 user decision).
    pub fn next_league_boss(&self) -> Option<JohtoBoss> {
        if self.johto_badge_tier() != JohtoGymBadge::ALL.len() {
            return None;
        }
        Some(JohtoBoss::LEAGUE[self.league_run_wins()])
    }

    /// `leagueRunWins`: a save from before runs restarted keeps its place, or starts a new run once Lance is beaten.
    pub fn league_run_wins(&self) -> usize {
        let wins = self.league_wins.unwrap_or_else(|| {
            if self.has_defeated(JohtoBoss::Lance.raw()) {
                return 0;
            }
            JohtoBoss::LEAGUE
                .iter()
                .take_while(|b| self.has_defeated(b.raw()))
                .count()
        });
        if wins < JohtoBoss::LEAGUE.len() {
            wins
        } else {
            0
        }
    }

    /// Silver appears from the first Kanto badge.
    pub fn silver_revealed(&self) -> bool {
        self.badges >= 1
    }

    /// One battle a week, back at Monday 0:00 local time (`week_start`).
    pub fn can_battle_silver(&self, week_start: i64) -> bool {
        self.silver_revealed()
            && self
                .last_silver_battle_at
                .is_none_or(|last| last < week_start)
    }

    pub fn silver_stage(&self) -> usize {
        JohtoBoss::silver_stage(self.badges, self.johto_badge_tier())
    }

    fn boss_entries(&self, cx: &Cx, boss: JohtoBoss) -> &'static [Entry] {
        if boss != JohtoBoss::Silver {
            return boss.elite_party();
        }
        let starter = self.caught.first().copied();
        let _ = cx;
        silver_party(JohtoBoss::silver_column(starter), self.silver_stage())
    }

    /// The badge case card's party: species and level.
    pub fn boss_members(&self, cx: &Cx, boss: JohtoBoss) -> Vec<(&'static str, i64)> {
        self.boss_entries(cx, boss)
            .iter()
            .map(|e| (e.0, e.1))
            .collect()
    }

    /// HGSS CalcPrizeMoney with the party table's last member.
    pub fn boss_prize(&self, cx: &Cx, boss: JohtoBoss) -> i64 {
        boss.prize(self.boss_entries(cx, boss).last().map_or(0, |e| e.1))
    }

    /// `.startTrainerBattle` at a local weekday (1 = Sunday) and hour: Red fights in Mt. Silver's endless hail.
    #[allow(clippy::too_many_arguments)]
    pub fn start_special_trainer(
        &mut self,
        cx: &Cx,
        trainer: SpecialTrainer,
        player: &str,
        at: (u32, u32),
        now: i64,
        seed: u64,
        on_step: OnStep,
    ) -> bool {
        if !self.can_battle(trainer, at, now) {
            return false;
        }
        let mut random = Random(seed);
        // Green's rematch is on the leaders' terms: one win a week and nothing lost in defeat. Red's stays as the
        // first battle.
        let rematch = trainer == SpecialTrainer::Green && self.has_defeated(trainer.raw());
        let opponents = if rematch {
            trainer.rematch_party(cx, seed, &mut random)
        } else {
            party(cx, trainer.entries(), trainer.ivs(), seed, &mut random)
        };
        let weather = (trainer == SpecialTrainer::Red).then(|| super::effects::Weather {
            kind: "hail".into(),
            remaining_turns: 5,
            permanent: true,
        });
        let started = self.begin_scripted(
            cx,
            trainer.raw(),
            &trainer.name(cx.lang),
            player,
            opponents,
            random.0,
            seed,
            rematch,
            weather,
            trainer.opening_pages(cx, rematch),
            on_step,
        );
        if started && !self.met_special_trainers.iter().any(|m| m == trainer.raw()) {
            self.met_special_trainers.push(trainer.raw().to_owned());
        }
        started
    }

    /// `.startJohtoGym`.
    pub fn start_johto_gym(
        &mut self,
        cx: &Cx,
        badge: JohtoGymBadge,
        player: &str,
        seed: u64,
        on_step: OnStep,
    ) -> bool {
        if self.next_johto_gym() != Some(badge) {
            return false;
        }
        let mut random = Random(seed);
        let opponents = badge.first_party(cx, seed, &mut random);
        let opening = gym_script(cx, badge, player).opening;
        let name = badge.leader_name(cx.lang);
        self.begin_scripted(
            cx,
            badge.raw(),
            &name,
            player,
            opponents,
            random.0,
            seed,
            false,
            None,
            opening,
            on_step,
        )
    }

    /// `.rematchJohtoGym` on its local weekday (1 = Sunday) and hour.
    #[allow(clippy::too_many_arguments)]
    pub fn rematch_johto_gym(
        &mut self,
        cx: &Cx,
        badge: JohtoGymBadge,
        player: &str,
        (weekday, hour): (u32, u32),
        now: i64,
        seed: u64,
        on_step: OnStep,
    ) -> bool {
        if !self.johto_rematch_unlocked()
            || !badge.is_open(weekday, hour)
            || self.has_won_rematch(badge.raw(), now, weekday, badge.schedule())
        {
            return false;
        }
        let mut random = Random(seed);
        let opponents = party(cx, badge.rematch_entries(), 31, seed, &mut random);
        let opening = self
            .script(cx, badge.raw(), true, player)
            .map(|s| s.opening)
            .unwrap_or_default();
        let name = badge.leader_name(cx.lang);
        self.begin_scripted(
            cx,
            badge.raw(),
            &name,
            player,
            opponents,
            random.0,
            seed,
            true,
            None,
            opening,
            on_step,
        )
    }

    /// `.startJohtoBoss`: the league in order; Silver once a week (`week_start`, from `week_start`).
    #[allow(clippy::too_many_arguments)]
    pub fn start_johto_boss(
        &mut self,
        cx: &Cx,
        boss: JohtoBoss,
        player: &str,
        now: i64,
        week_start: i64,
        seed: u64,
        on_step: OnStep,
    ) -> bool {
        let open = if boss == JohtoBoss::Silver {
            self.can_battle_silver(week_start)
        } else {
            self.next_league_boss() == Some(boss)
        };
        if !open {
            return false;
        }
        let mut random = Random(seed);
        let mut opponents = party(cx, self.boss_entries(cx, boss), 31, seed, &mut random);
        // Silver's ace holds nothing in the original; the app gives it a Sitrus Berry (user decision 2026-12-20).
        if boss == JohtoBoss::Silver
            && let Some(last) = opponents.last_mut()
            && last.held_item.is_none()
        {
            last.held_item = Some("sitrus-berry".into());
        }
        let opening = self
            .script(cx, boss.raw(), false, player)
            .map(|s| s.opening)
            .unwrap_or_default();
        let name = boss.name(cx.lang);
        if !self.begin_scripted(
            cx,
            boss.raw(),
            &name,
            player,
            opponents,
            random.0,
            seed,
            false,
            None,
            opening,
            on_step,
        ) {
            return false;
        }
        let items = boss.trainer_items(self.silver_stage());
        self.boss_trainer_items = (items > 0).then(|| vec![true; items]);
        if !self.met_special_trainers.iter().any(|m| m == boss.raw()) {
            self.met_special_trainers.push(boss.raw().to_owned());
        }
        if boss == JohtoBoss::Silver {
            self.last_silver_battle_at = Some(now);
        }
        true
    }

    /// `trainerScript`: a rematch leaves out the Badge pages; Silver follows the badge stage.
    pub fn script(&self, cx: &Cx, id: &str, rematch: bool, player: &str) -> Option<TrainerScript> {
        if let Some(badge) = JohtoGymBadge::from_raw(id) {
            let mut script = gym_script(cx, badge, player);
            if rematch {
                script.reaction = script
                    .reaction
                    .iter()
                    .enumerate()
                    .filter(|(i, _)| !script.badge_pages.contains(i))
                    .map(|(_, line)| line.clone())
                    .collect();
            }
            return Some(script);
        }
        let boss = JohtoBoss::from_raw(id)?;
        Some(boss_script(
            cx,
            boss,
            player,
            self.silver_stage(),
            self.has_defeated(JohtoBoss::Lance.raw()),
        ))
    }

    /// `presentLastOpponentDialogue`: once when the last Pokémon comes out, again at half HP.
    pub(super) fn present_last_opponent_dialogue(
        &self,
        cx: &Cx,
        current: &mut BattleState,
        on_step: OnStep,
    ) {
        let Some(active) = self.active().cloned() else {
            return;
        };
        let Some(g) = current.gym.as_ref() else {
            return;
        };
        let id = g.id();
        if !has_last_opponent_dialogue(&id) || !g.remaining.is_empty() || current.wild.hp <= 0 {
            return;
        }
        let script = if id == SpecialTrainer::Green.raw() {
            Some(TrainerScript {
                last: vec![cx.s("후후후... 이렇게\n방심하게 한 후... 쓰러뜨린다!")],
                half: vec![cx.s("방심한 것은 나인가?")],
                ..TrainerScript::default()
            })
        } else {
            self.script(cx, &id, g.rematch, &g.player)
        };
        let (stage, pages) = match g.last_dialogue {
            0 => (1, script.map(|s| s.last).unwrap_or_default()),
            1 if current.wild.hp <= current.wild.max_hp() / 2 => {
                (2, script.map(|s| s.half).unwrap_or_default())
            }
            _ => return,
        };
        if let Some(g) = current.gym.as_mut() {
            g.last_dialogue = stage;
        }
        // subscript_0041: TrainerSlideIn, the whole message, TrainerSlideOut. Only the first page brings the trainer in.
        let Some(last) = pages.last().cloned() else {
            return;
        };
        let mut page = |text: String, appearance: TrainerAppearance| {
            let mut s = Step::new(&active, &current.wild, text);
            s.trainer_appearance = Some(appearance);
            on_step(s);
        };
        for (i, line) in pages.into_iter().enumerate() {
            page(
                line,
                if i == 0 {
                    TrainerAppearance::Entering
                } else {
                    TrainerAppearance::Standing
                },
            );
        }
        page(last, TrainerAppearance::Leaving);
    }

    /// `opponentItemSlot`: a Full Restore when the active Pokémon is above 0 and below a quarter of its HP. Slot `i`
    /// past the first is tried only while the usable Pokémon number at most `items - i`.
    fn opponent_item_slot(&self, current: &BattleState) -> Option<usize> {
        let g = current.gym.as_ref()?;
        let items = self.boss_trainer_items.as_ref()?;
        if current.link.is_some()
            || current.wild.hp <= 0
            || current.wild.hp >= current.wild.max_hp() / 4
            || items.len() != trainer_item_count(&g.id(), g.rematch, items.len())
        {
            return None;
        }
        let usable = 1 + g.remaining.iter().filter(|p| p.hp > 0).count();
        (0..items.len()).find(|&i| items[i] && (i == 0 || usable <= items.len() - i))
    }

    /// `useOpponentItem`: the item in place of the opponent's move; the caller then runs the player's action alone.
    pub(super) fn use_opponent_item(
        &mut self,
        cx: &Cx,
        current: &mut BattleState,
        player: usize,
        on_step: OnStep,
    ) -> bool {
        let Some(slot) = self.opponent_item_slot(current) else {
            return false;
        };
        let id = current.gym.as_ref().map(|g| g.id()).unwrap_or_default();
        let trainer = if let Some(boss) = JohtoBoss::from_raw(&id) {
            format!("{} {}", boss.class_name(cx.lang), boss.name(cx.lang))
        } else if let Some(badge) = JohtoGymBadge::from_raw(&id) {
            badge.leader_name(cx.lang)
        } else {
            SpecialTrainer::from_raw(&id)
                .map(|t| t.name(cx.lang))
                .unwrap_or_default()
        };
        if let Some(items) = self.boss_trainer_items.as_mut() {
            items[slot] = false;
        }
        let before = current.wild.hp;
        current.wild.hp = current.wild.max_hp();
        current.wild.status = None;
        for key in ["confusion", "sleep", "toxic"] {
            current.oc.remove(key);
        }
        let item = super::game::item_name(cx, "fullRestore");
        let mut s = Step::new(
            &self.party[player],
            &current.wild,
            cx.t(
                "{trainer|은/는} {item|을/를} 사용했다!",
                &[("trainer", &trainer), ("item", &item)],
            ),
        );
        s.initial_player_hp = Some(self.party[player].hp);
        s.initial_opponent_hp = Some(before);
        on_step(s);
        true
    }

    /// The Johto leader, boss, Green or Red branch of the gym knockout; false when the battle is none of them.
    pub(super) fn finish_scripted_victory(
        &mut self,
        cx: &Cx,
        current: &BattleState,
        now: i64,
        on_step: OnStep,
    ) -> bool {
        let Some(g) = current.gym.clone() else {
            return false;
        };
        let Some(active) = self.active().cloned() else {
            return false;
        };
        let id = g.id();
        if g.rematch {
            self.rematch_wins.insert(id.clone(), now);
        }
        let page =
            |text: &str, appearance: Option<TrainerAppearance>, on_step: &mut dyn FnMut(Step)| {
                let mut s = Step::new(&active, &current.wild, text);
                s.trainer_appearance = appearance;
                on_step(s);
            };
        if let Some(trainer) = SpecialTrainer::from_raw(&id) {
            self.message = cx.t(
                "{trainer}에게 승리했다!",
                &[("trainer", &trainer.name(cx.lang))],
            );
            page(&self.message.clone(), None, on_step);
            page(
                &trainer.defeat_line(cx),
                Some(TrainerAppearance::Entering),
                on_step,
            );
            for line in trainer.after_battle_pages(cx, g.rematch) {
                page(&line, Some(TrainerAppearance::FieldDialogue), on_step);
            }
            if trainer == SpecialTrainer::Red {
                self.red_returned = false;
            }
            if !self.has_defeated(trainer.raw()) {
                self.defeated_special_trainers
                    .push(trainer.raw().to_owned());
                if trainer == SpecialTrainer::Green {
                    let rumor = cx.s("그보다 더 강한 누군가가 기다리고 있다는 이야기가 들린다…");
                    self.message += "\n";
                    self.message += &rumor;
                    page(&rumor, None, on_step);
                }
            }
            return true;
        }
        let script = self.script(cx, &id, g.rematch, &g.player);
        let (win, prize, rewards) = if let Some(badge) = JohtoGymBadge::from_raw(&id) {
            self.recover_party(cx, current);
            let first = !g.rematch && JohtoGymBadge::next(self.johto_badge_tier()) == Some(badge);
            let prize = if first {
                badge.prize()
            } else {
                badge.rematch_prize()
            };
            let mut rewards = Vec::new();
            if first {
                self.earned_johto_badges.push((badge.raw().to_owned(), now));
                rewards.push(cx.t(
                    "{badge|을/를} 받았다!",
                    &[("badge", &badge.badge_name(cx.lang))],
                ));
                self.inventory.add(badge.machine(), 1);
                rewards.push(cx.t(
                    "{item|을/를} 받았다!",
                    &[("item", &super::game::item_name(cx, badge.machine()))],
                ));
                if badge == Rising {
                    rewards.push(cx.s("성도의 관장들도 재대결을 기다린다는 소문이 들린다…"));
                }
            }
            (
                cx.t(
                    "{leaderName}에게 승리했다!",
                    &[("leaderName", &badge.leader_name(cx.lang))],
                ),
                prize,
                rewards,
            )
        } else if let Some(boss) = JohtoBoss::from_raw(&id) {
            // Like Red: no party heal until Lance.
            let prize = self.boss_prize(cx, boss);
            let name = format!("{} {}", boss.class_name(cx.lang), boss.name(cx.lang));
            let mut rewards = Vec::new();
            if boss == JohtoBoss::Lance {
                self.league_wins = Some(0);
                // game_clear.c heals the party after the Hall of Fame.
                self.recover_party(cx, current);
                if self.has_defeated(SpecialTrainer::Red.raw()) && !self.red_returned {
                    self.red_returned = true;
                    rewards.push(cx.s("은빛산 정상에 누군가 다시 나타났다는 소문이 들린다…"));
                }
            } else if boss != JohtoBoss::Silver {
                self.league_wins = Some(self.league_run_wins() + 1);
            }
            (
                cx.t("{trainer}에게 승리했다!", &[("trainer", &name)]),
                prize,
                rewards,
            )
        } else {
            return false;
        };
        self.money = super::game::MAXIMUM_MONEY.min(self.money + prize);
        let prize_line = cx.t(
            "상금으로 {prize}원을 손에 넣었다!",
            &[("prize", &prize.to_string())],
        );
        let mut lines = vec![win.clone(), prize_line.clone()];
        lines.extend(rewards.iter().cloned());
        self.message = lines.join("\n");
        // presentScriptedVictory: win line, TRMSG_LOSE as they slide in, the prize, the field reaction, rewards.
        let script = script.unwrap_or_default();
        page(&win, None, on_step);
        for (i, line) in script.lose.iter().enumerate() {
            let a = if i == 0 {
                TrainerAppearance::Entering
            } else {
                TrainerAppearance::Standing
            };
            page(line, Some(a), on_step);
        }
        let prize_appearance = if script.lose.is_empty() {
            TrainerAppearance::Entering
        } else {
            TrainerAppearance::Standing
        };
        page(&prize_line, Some(prize_appearance), on_step);
        for line in &script.reaction {
            page(line, Some(TrainerAppearance::FieldDialogue), on_step);
        }
        let reward_appearance = if script.reaction.is_empty() {
            TrainerAppearance::Standing
        } else {
            TrainerAppearance::FieldDialogue
        };
        for line in &rewards {
            page(line, Some(reward_appearance), on_step);
        }
        if let Some(boss) = JohtoBoss::from_raw(&id)
            && !self.has_defeated(boss.raw())
        {
            self.defeated_special_trainers.push(boss.raw().to_owned());
        }
        true
    }

    /// BattleLose for Red (a silent win) and Silver (`TRMSG_WIN`): the winner slides in and stays through the payout.
    pub(super) fn scripted_defeat_pages(
        &self,
        cx: &Cx,
        current: &BattleState,
        outgoing: &super::fighter::Fighter,
        on_step: OnStep,
    ) -> Option<TrainerAppearance> {
        let g = current.gym.as_ref()?;
        let id = g.id();
        let mut winner = None;
        if id == SpecialTrainer::Red.raw() {
            let mut s = Step::new(outgoing, &current.wild, "...... ...... ......");
            s.trainer_appearance = Some(TrainerAppearance::WonBattle);
            on_step(s);
            winner = Some(TrainerAppearance::WonStanding);
        }
        let lines = self
            .script(cx, &id, g.rematch, &g.player)
            .map(|s| s.win)
            .unwrap_or_default();
        for (i, line) in lines.iter().enumerate() {
            let mut s = Step::new(outgoing, &current.wild, line);
            s.trainer_appearance = Some(if i == 0 {
                TrainerAppearance::WonBattle
            } else {
                TrainerAppearance::WonStanding
            });
            on_step(s);
            winner = Some(TrainerAppearance::WonStanding);
        }
        winner
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::Data;

    fn cx(data: &Data) -> Cx<'_> {
        Cx {
            d: data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        }
    }

    /// A Lv.100 Mewtwo with Psystrike-class moves so every scripted battle ends in a few turns.
    fn champion(cx: &Cx) -> Trainer {
        let mut f = Fighter::new(
            cx.d,
            "Mewtwo",
            100,
            "00000000-0000-0000-0000-000000000001".into(),
        );
        f.refresh_stats(cx.d, &mut Random(9), Some([31; 6]), Some("modest"));
        f.moves = [94, 247, 85, 58]
            .iter()
            .filter_map(|&id| cx.d.callable(id).cloned())
            .collect();
        let mut t = Trainer::new(vec![f]);
        t.badges = 8;
        t
    }

    fn play(cx: &Cx, t: &mut Trainer) -> Vec<Step> {
        let mut pages = Vec::new();
        for turn in 0..400 {
            if t.battle.is_none() {
                break;
            }
            if let Some(p) = t.party.first_mut() {
                p.hp = p.max_hp();
                for m in &mut p.moves {
                    m.pp = m.max_pp;
                }
            }
            // Walks the moves: Psychic alone never touches a Dark type.
            let slot = turn as usize % t.party.first().map_or(1, |p| p.moves.len().max(1));
            t.strike(cx, slot, turn, &mut |s| pages.push(s));
        }
        pages
    }

    /// `parties.json` comes from the macOS app (temporary export `WindowsJohtoExport.exportParties`): every
    /// scripted opponent's party for a seed, with stats, ability, moves, held item and friendship.
    #[test]
    fn parties_match_macos() {
        let data = Data::load();
        let cx = cx(&data);
        let cases: Vec<serde_json::Value> =
            serde_json::from_str(include_str!("testdata/parties.json")).unwrap_or_default();
        assert_eq!(cases.len(), 90);
        let mut failures = Vec::new();
        for case in &cases {
            let name = case["name"].as_str().unwrap_or_default();
            let seed = case["seed"].as_u64().unwrap_or_default();
            let mut random = Random(seed);
            let mut items = None;
            let party = if let Some(t) = SpecialTrainer::from_raw(name) {
                party(&cx, t.entries(), t.ivs(), seed, &mut random)
            } else if name == "green-rematch" {
                SpecialTrainer::Green.rematch_party(&cx, seed, &mut random)
            } else if let Some(b) = name
                .strip_prefix("first-")
                .and_then(JohtoGymBadge::from_raw)
            {
                b.first_party(&cx, seed, &mut random)
            } else if let Some(b) = name
                .strip_prefix("rematch-")
                .and_then(JohtoGymBadge::from_raw)
            {
                party(&cx, b.rematch_entries(), 31, seed, &mut random)
            } else if let Some(b) = name
                .strip_prefix("kanto-rematch-")
                .and_then(|raw| GymBadge::ALL.into_iter().find(|g| g.raw() == raw))
            {
                super::super::gym::rematch::opponents(&cx, b, seed, &mut random)
            } else {
                let boss = name
                    .strip_prefix("boss-")
                    .and_then(|rest| rest.split('-').next())
                    .and_then(JohtoBoss::from_raw);
                let Some(boss) = boss else {
                    failures.push(format!("{name}: unknown case"));
                    continue;
                };
                let mut t = Trainer::new(Vec::new());
                t.badges = case["kanto"].as_i64().unwrap_or_default();
                t.earned_johto_badges = JohtoGymBadge::ALL
                    .iter()
                    .take(case["johto"].as_u64().unwrap_or_default() as usize)
                    .map(|b| (b.raw().to_owned(), 0))
                    .collect();
                t.caught = vec![case["starter"].as_u64().unwrap_or_default() as u32];
                let mut p = party(&cx, t.boss_entries(&cx, boss), 31, seed, &mut random);
                if boss == JohtoBoss::Silver
                    && let Some(last) = p.last_mut()
                    && last.held_item.is_none()
                {
                    last.held_item = Some("sitrus-berry".into());
                }
                items = Some(boss.trainer_items(t.silver_stage()));
                p
            };
            if let Some(items) = items
                && case["items"].as_u64() != Some(items as u64)
            {
                failures.push(format!("{name}: items {items} vs {}", case["items"]));
            }
            let expected = case["party"].as_array().cloned().unwrap_or_default();
            if expected.len() != party.len() {
                failures.push(format!(
                    "{name}: {} members vs {}",
                    party.len(),
                    expected.len()
                ));
                continue;
            }
            for (i, (pet, want)) in party.iter().zip(&expected).enumerate() {
                let stats = pet.stats.as_ref();
                let got = serde_json::json!({
                    "species": pet.species,
                    "level": pet.level,
                    "held": pet.held_item,
                    "friendship": pet.friendship(cx.d),
                    "moves": pet.moves.iter().map(|m| m.id).collect::<Vec<_>>(),
                    "ivs": stats.map(|s| s.ivs),
                    "nature": stats.map(|s| s.nature.clone()),
                    "values": stats.map(|s| s.values),
                    "ability": pet.ability.as_ref().map(|a| a.slot),
                });
                let want = serde_json::json!({
                    "species": want["species"],
                    "level": want["level"],
                    "held": want["held"],
                    "friendship": want["friendship"],
                    "moves": want["moves"].as_array().map(|m| m.iter().map(|x| x[0].clone()).collect::<Vec<_>>()),
                    "ivs": want["stats"][1],
                    "nature": want["stats"][2],
                    "values": want["stats"][3],
                    "ability": want["ability"][2],
                });
                if got != want {
                    failures.push(format!("{name} #{i}: {got} vs {want}"));
                }
            }
        }
        assert!(
            failures.is_empty(),
            "{}\n{}",
            failures.len(),
            failures.join("\n")
        );
    }

    #[test]
    fn green_then_red_open_after_kanto_and_red_fights_in_hail() {
        let data = Data::load();
        let cx = cx(&data);
        let mut t = champion(&cx);
        t.badges = 7;
        assert_eq!(t.next_special_trainer(), None);
        t.badges = 8;
        assert_eq!(t.next_special_trainer(), Some(SpecialTrainer::Green));
        assert!(!t.start_special_trainer(
            &cx,
            SpecialTrainer::Red,
            "골드",
            (2, 12),
            0,
            1,
            &mut |_| {}
        ));
        let mut opening = Vec::new();
        assert!(t.start_special_trainer(
            &cx,
            SpecialTrainer::Green,
            "골드",
            (2, 12),
            0,
            1,
            &mut |s| opening.push(s)
        ));
        assert_eq!(
            opening.first().map(|s| s.message.as_str()),
            Some("그린: 여어 왔구나")
        );
        assert_eq!(t.met_special_trainers, ["green"]);
        assert_eq!(t.boss_trainer_items, None);
        let pages = play(&cx, &mut t);
        assert!(
            pages.iter().any(|s| s.message == "그린에게 승리했다!"),
            "{:?}",
            pages.iter().map(|s| &s.message).collect::<Vec<_>>()
        );
        assert!(
            pages
                .iter()
                .any(|s| s.message == "후후후... 이렇게\n방심하게 한 후... 쓰러뜨린다!")
        );
        assert_eq!(t.defeated_special_trainers, ["green"]);
        assert_eq!(t.next_special_trainer(), Some(SpecialTrainer::Red));
        let mut steps = Vec::new();
        assert!(t.start_special_trainer(
            &cx,
            SpecialTrainer::Red,
            "골드",
            (2, 12),
            0,
            2,
            &mut |s| steps.push(s)
        ));
        let battle = t
            .battle
            .as_ref()
            .map(|b| (b.weather.clone(), b.gym.as_ref().map(|g| g.id())));
        assert_eq!(
            battle,
            Some((
                Some(super::super::effects::Weather {
                    kind: "hail".into(),
                    remaining_turns: 5,
                    permanent: true
                }),
                Some("red".into())
            ))
        );
        assert!(
            steps
                .iter()
                .any(|s| s.weather == Some(("hail".into(), super::super::WeatherPhase::Starts)))
        );
        assert_eq!(t.boss_trainer_items, Some(vec![true; 4]));
    }

    #[test]
    fn johto_gyms_pay_badges_and_machines_in_order_then_open_the_league() {
        let data = Data::load();
        let cx = cx(&data);
        let mut t = champion(&cx);
        assert_eq!(t.next_johto_gym(), Some(Zephyr));
        assert!(!t.start_johto_gym(&cx, Hive, "골드", 1, &mut |_| {}));
        for (i, badge) in JohtoGymBadge::ALL.into_iter().enumerate() {
            let money = t.money;
            assert!(
                t.start_johto_gym(&cx, badge, "골드", i as u64 + 3, &mut |_| {}),
                "{badge:?}"
            );
            assert_eq!(t.boss_trainer_items, Some(vec![true; 2]));
            play(&cx, &mut t);
            assert!(t.battle.is_none());
            assert_eq!(t.johto_badge_tier(), i + 1);
            assert_eq!(t.inventory.quantity(badge.machine()), 1);
            assert!(t.money >= money + badge.prize());
        }
        assert!(
            t.message
                .contains("성도의 관장들도 재대결을 기다린다는 소문이 들린다…")
        );
        assert_eq!(t.next_league_boss(), Some(JohtoBoss::Will));
        assert!(!t.start_johto_boss(&cx, JohtoBoss::Lance, "골드", 0, 0, 1, &mut |_| {}));
        // Zephyr's rematch is Saturday evening and keeps the Badge page out.
        assert!(!t.rematch_johto_gym(&cx, Zephyr, "골드", (7, 12), 0, 1, &mut |_| {}));
        assert!(t.rematch_johto_gym(&cx, Zephyr, "골드", (7, 19), 0, 1, &mut |_| {}));
        assert_eq!(t.boss_trainer_items, Some(vec![true; 3]));
        let pages = play(&cx, &mut t);
        assert!(t.battle.is_none());
        assert_eq!(t.johto_badge_tier(), 8);
        assert!(!pages.iter().any(|p| p.message.contains("윙배지를 가져가")));
        // One win a week.
        t.party[0].hp = t.party[0].max_hp();
        assert!(!t.rematch_johto_gym(&cx, Zephyr, "골드", (7, 19), 60, 1, &mut |_| {}));
        assert!(t.rematch_johto_gym(&cx, Zephyr, "골드", (7, 19), 7 * 86_400, 1, &mut |_| {}));
    }

    /// Specs 2026-12-22-league-runs-and-boss-rematches: a loss restarts the run at Will, Lance ends it with a heal,
    /// and the league, Red and Green's Sunday evening open again.
    #[test]
    fn the_league_runs_restart_and_the_bosses_come_back() {
        let data = Data::load();
        let cx = cx(&data);
        let mut t = champion(&cx);
        t.earned_johto_badges = JohtoGymBadge::ALL
            .iter()
            .map(|b| (b.raw().to_owned(), 0))
            .collect();
        t.defeated_special_trainers = vec!["green".into(), "red".into(), "will".into()];
        assert_eq!(t.league_wins, None);
        assert_eq!(
            t.next_league_boss(),
            Some(JohtoBoss::Koga),
            "a save from before runs keeps its place"
        );
        assert!(!t.can_battle(SpecialTrainer::Red, (1, 20), 0));

        // Losing (or giving up) to Koga starts over.
        assert!(t.start_johto_boss(&cx, JohtoBoss::Koga, "골드", 0, 0, 1, &mut |_| {}));
        t.forfeit_gym(&cx, 0, &mut |_| {});
        assert!(t.battle.is_none());
        assert_eq!(t.next_league_boss(), Some(JohtoBoss::Will));

        for (i, boss) in JohtoBoss::LEAGUE.into_iter().enumerate() {
            assert_eq!(t.next_league_boss(), Some(boss));
            t.party[0].hp = t.party[0].max_hp();
            assert!(t.start_johto_boss(&cx, boss, "골드", 0, 0, i as u64 + 2, &mut |_| {}));
            play(&cx, &mut t);
            assert!(t.battle.is_none(), "{boss:?}");
        }
        assert_eq!(t.party[0].hp, t.party[0].max_hp());
        assert!(t.party[0].moves.iter().all(|m| m.pp == m.max_pp));
        assert!(t.message.contains("은빛산 정상에 누군가"), "{}", t.message);
        assert_eq!(t.next_league_boss(), Some(JohtoBoss::Will));

        assert!(t.can_battle(SpecialTrainer::Red, (2, 12), 0));
        assert!(t.start_special_trainer(
            &cx,
            SpecialTrainer::Red,
            "골드",
            (2, 12),
            0,
            9,
            &mut |_| {}
        ));
        play(&cx, &mut t);
        assert!(!t.can_battle(SpecialTrainer::Red, (2, 12), 0));

        // Green: Sunday 18–24, once a week, the stronger party, and nothing lost in defeat.
        let green = SpecialTrainer::Green;
        assert!(!t.can_battle(green, (1, 17), 0) && !t.can_battle(green, (2, 20), 0));
        assert!(t.start_special_trainer(&cx, green, "골드", (1, 20), 0, 9, &mut |_| {}));
        assert_eq!(t.forfeit_loss(), Some(0));
        let ace = t
            .battle
            .as_ref()
            .and_then(|b| b.gym.as_ref())
            .and_then(|g| g.remaining.last())
            .map(|p| (p.species.clone(), p.level));
        assert_eq!(ace, Some(("Pidgeot".to_owned(), green.rematch_ace().1)));
        play(&cx, &mut t);
        assert!(!t.can_battle(green, (1, 21), 3_600));
        assert!(t.can_battle(green, (1, 18), 7 * 86_400));
    }

    /// subscript_0041: the trainer slides in on the first page only and leaves after the last.
    #[test]
    fn a_mid_battle_line_ends_with_the_trainer_leaving() {
        let data = Data::load();
        let cx = cx(&data);
        let mut t = champion(&cx);
        assert!(t.start_johto_gym(&cx, Zephyr, "골드", 3, &mut |_| {}));
        let shown: Vec<_> = play(&cx, &mut t)
            .into_iter()
            .filter_map(|s| s.trainer_appearance)
            .collect();
        let leaving = shown
            .iter()
            .position(|a| *a == TrainerAppearance::Leaving)
            .expect("a mid-battle line");
        let before = &shown[..leaving];
        assert!(before.contains(&TrainerAppearance::Entering));
    }

    #[test]
    fn silver_follows_the_badge_stage_and_battles_once_a_week() {
        let data = Data::load();
        let cx = cx(&data);
        let mut t = champion(&cx);
        t.badges = 0;
        t.caught = vec![4];
        assert!(!t.silver_revealed());
        t.badges = 1;
        // Charmander (Fire) → Silver takes the Water starter.
        assert_eq!(
            t.boss_members(&cx, JohtoBoss::Silver).last(),
            Some(&("Croconaw", 18))
        );
        t.badges = 4;
        assert_eq!(t.silver_stage(), 2);
        // Saturday 2026-12-19 12:00 UTC: the week began Monday 2026-12-14 0:00.
        let saturday = 1_766_145_600;
        let start = week_start(saturday, 7, 12 * 3600);
        assert_eq!(start, 1_765_670_400);
        assert!(t.start_johto_boss(
            &cx,
            JohtoBoss::Silver,
            "골드",
            saturday,
            start,
            1,
            &mut |_| {}
        ));
        assert_eq!(
            t.battle
                .as_ref()
                .and_then(|b| b.gym.as_ref())
                .and_then(|g| g.remaining.last())
                .and_then(|p| p.held_item.clone()),
            Some("sitrus-berry".into())
        );
        assert_eq!(t.boss_trainer_items, None);
        play(&cx, &mut t);
        assert!(t.has_defeated("silver"));
        assert!(!t.can_battle_silver(start));
        assert!(t.can_battle_silver(start + 7 * 86_400));
    }

    #[test]
    fn a_trainer_heals_once_below_a_quarter_and_keeps_the_second_for_the_last() {
        let data = Data::load();
        let cx = cx(&data);
        let mut t = champion(&cx);
        t.earned_johto_badges = JohtoGymBadge::ALL
            .iter()
            .map(|b| (b.raw().to_owned(), 0))
            .collect();
        assert!(t.start_johto_boss(&cx, JohtoBoss::Will, "골드", 0, 0, 1, &mut |_| {}));
        let Some(mut b) = t.battle.clone() else {
            panic!()
        };
        b.wild.hp = 1;
        assert_eq!(t.opponent_item_slot(&b), Some(0));
        if let Some(items) = t.boss_trainer_items.as_mut() {
            items[0] = false;
        }
        // Four left on the bench: the second Full Restore waits for the last Pokémon.
        assert_eq!(t.opponent_item_slot(&b), None);
        if let Some(g) = b.gym.as_mut() {
            g.remaining.clear();
        }
        assert_eq!(t.opponent_item_slot(&b), Some(1));
        let mut lines = Vec::new();
        assert!(t.use_opponent_item(&cx, &mut b, 0, &mut |s| lines.push(s.message)));
        assert_eq!(b.wild.hp, b.wild.max_hp());
        assert_eq!(lines, ["사천왕 일목은 회복약을 사용했다!"]);
    }
}
