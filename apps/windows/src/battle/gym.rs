//! macOS `GymBadge`, `GymLeaderParty`, `GymChallenge` and `LocalGymPrizePolicy`: the eight Kanto gyms the
//! badge case starts. The battle itself runs in `game.rs` (`Trainer::start_gym` and the gym branches).

use super::Cx;
use super::combat;
use super::fighter::{BMove, Fighter};
use crate::l10n::Language;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum GymBadge {
    Boulder,
    Cascade,
    Thunder,
    Rainbow,
    Soul,
    Marsh,
    Volcano,
    Earth,
}

use GymBadge::*;

impl GymBadge {
    pub const ALL: [GymBadge; 8] = [
        Boulder, Cascade, Thunder, Rainbow, Soul, Marsh, Volcano, Earth,
    ];

    /// `GymBadge.next(after:)`: the badge a trainer with `tier` badges challenges next.
    pub fn next(after_tier: u32) -> Option<GymBadge> {
        Self::ALL.get(after_tier as usize).copied()
    }

    pub fn index(self) -> usize {
        self as usize
    }

    /// The `rawValue` (`gymId`).
    pub fn raw(self) -> &'static str {
        [
            "boulder", "cascade", "thunder", "rainbow", "soul", "marsh", "volcano", "earth",
        ][self.index()]
    }

    pub fn badge_name(self, language: Language) -> String {
        language.s([
            "그레이배지",
            "블루배지",
            "오렌지배지",
            "레인보우배지",
            "핑크배지",
            "골드배지",
            "크림슨배지",
            "그린배지",
        ][self.index()])
    }

    /// `shortName`, for compact badge-case labels.
    pub fn short_name(self, language: Language) -> String {
        language.s([
            "그레이",
            "블루",
            "오렌지",
            "레인보우",
            "핑크",
            "골드",
            "크림슨",
            "그린",
        ][self.index()])
    }

    pub fn leader_name(self, language: Language) -> String {
        language.s([
            "웅",
            "이슬",
            "마티스",
            "민화",
            "독수",
            "초련",
            "강연",
            "비주기",
        ][self.index()])
    }

    pub fn city(self, language: Language) -> String {
        language.s([
            "회색시티",
            "블루시티",
            "갈색시티",
            "무지개시티",
            "연분홍시티",
            "노랑시티",
            "홍련섬",
            "상록시티",
        ][self.index()])
    }

    pub fn victory_dialogue(self, language: Language) -> String {
        language.s([
            "웅: 내 단단한 방어를 이겨 냈구나. 이 배지를 받아!",
            "이슬: 멋진 배틀이었어! 네 실력을 인정할게.",
            "마티스: 훌륭한 승부였다! 너의 실력을 증명했군!",
            "민화: 정말 훌륭하시네요. 이 배지를 받아 주세요.",
            "독수: 나의 기술을 뛰어넘다니! 자네의 실력을 인정하지.",
            "초련: 네 힘은 내 예상을 뛰어넘었어. 이 배지는 네 것이야.",
            "강연: 뜨거운 승부였구나! 이 배지를 받아라!",
            "비주기: 훌륭하다. 나를 이긴 증거로 이 배지를 주지.",
        ][self.index()])
    }

    /// `GymLeaderParty.party(for:)`: species, level and fixed move ids (empty: level-up moves).
    pub fn party(self) -> &'static [(&'static str, i64, &'static [i64])] {
        match self {
            Boulder => &[("Geodude", 12, &[]), ("Onix", 14, &[])],
            Cascade => &[("Staryu", 18, &[]), ("Starmie", 21, &[])],
            Thunder => &[
                ("Voltorb", 21, &[]),
                ("Pikachu", 18, &[]),
                ("Raichu", 24, &[]),
            ],
            Rainbow => &[
                ("Victreebel", 29, &[]),
                ("Tangela", 24, &[]),
                ("Vileplume", 29, &[]),
            ],
            Soul => &[
                ("Koffing", 37, &[]),
                ("Muk", 39, &[]),
                ("Koffing", 37, &[]),
                ("Weezing", 43, &[]),
            ],
            Marsh => &[
                ("Kadabra", 38, &[]),
                ("Mr. Mime", 37, &[]),
                ("Venomoth", 38, &[]),
                ("Alakazam", 43, &[]),
            ],
            Volcano => &[
                ("Growlithe", 42, &[]),
                ("Ponyta", 40, &[]),
                ("Rapidash", 42, &[]),
                ("Arcanine", 47, &[]),
            ],
            // Spec 2026-12-09-giovanni-gym-moves: fixed learnable moves.
            Earth => &[
                ("Rhyhorn", 45, &[444, 89, 92, 36]),
                ("Dugtrio", 42, &[89, 389, 444, 163]),
                ("Nidoqueen", 44, &[414, 58, 247, 85]),
                ("Nidoking", 45, &[414, 247, 53, 85]),
                ("Rhydon", 50, &[89, 444, 421, 359]),
            ],
        }
    }

    /// `LocalGymPrizePolicy.amount(for:)`: the last member's level × 4 × the trainer class factor.
    pub fn prize(self) -> i64 {
        let last = self.party().last().map_or(0, |m| m.1);
        last * 4 * if self == Earth { 45 } else { 30 }
    }

    /// `LocalGymPrizePolicy.technicalMachine(for:)`: the inventory id.
    pub fn machine(self) -> &'static str {
        [
            "tm80", "tm03", "tm34", "tm19", "tm06", "tm29", "tm50", "tm26",
        ][self.index()]
    }
}

/// macOS `GymRematch` (spec 2026-11-24-gym-leader-rematch): after the eighth badge, each leader takes one weekday
/// slot. Parties follow pret/pokeheartgold trainers 720–726 at e1d5a4606640e31c44d36714ad0b5cdd9c8763fd, with Kanto
/// replacements (comments name the original); Koga and Giovanni use this app's parties.
pub mod rematch {
    use super::*;

    /// `weekday` counts from 1 on Sunday (Calendar's); `evening` is 18:00–23:59, otherwise 12:00–17:59.
    pub fn schedule(badge: GymBadge) -> (u32, bool) {
        match badge {
            Boulder => (7, true),
            Cascade => (4, false),
            Thunder => (6, false),
            Rainbow => (1, false),
            Soul => (2, false),
            Marsh => (1, true),
            Volcano => (3, false),
            Earth => (5, true),
        }
    }

    /// The slot's local hours, end exclusive.
    pub fn hours(badge: GymBadge) -> std::ops::Range<u32> {
        if schedule(badge).1 { 18..24 } else { 12..18 }
    }

    /// `isOpen(_:at:)` for a local weekday (1 = Sunday) and hour.
    pub fn is_open(badge: GymBadge, weekday: u32, hour: u32) -> bool {
        schedule(badge).0 == weekday && hours(badge).contains(&hour)
    }

    /// The slot starts strictly after a local weekday (1 = Sunday) and second of the day, for `weeks` weeks: each
    /// leader with the days ahead and the local hour. macOS repeats one notification a week (`scheduleRematches`);
    /// Windows' scheduled toasts do not repeat, so it schedules this many ahead.
    pub fn starts(weekday: u32, second: u32, weeks: u32) -> Vec<(GymBadge, u32, u32)> {
        let today = weekday.clamp(1, 7);
        let mut out = Vec::new();
        for badge in GymBadge::ALL {
            let hour = hours(badge).start;
            let mut days = (schedule(badge).0 + 7 - today) % 7;
            if days == 0 && second >= hour * 3_600 {
                days = 7;
            }
            out.extend((0..weeks).map(|week| (badge, days + week * 7, hour)));
        }
        out
    }

    /// `invitation(for:)`: the app's own copy.
    pub fn invitation(badge: GymBadge, language: Language) -> String {
        language.s([
            "내 바위 포켓몬들이 얼마나 단단해졌는지 보러 와!",
            "우리 애들, 물살을 타는 솜씨가 늘었어. 한판 어때?",
            "찌릿한 승부, 한 번 더 해 보자고!",
            "꽃들이 활짝 피었어요. 다시 한 번 겨뤄 보실래요?",
            "내 독을 돌파할 비책은 세웠는가?",
            "오늘 네가 올 것 같은 예감이 들었어.",
            "퀴즈다! 지난번보다 더 뜨거운 건? 바로 오늘의 배틀이다!",
            "다시 왔을 때 네가 얼마나 강해졌을지 궁금하군.",
        ][badge.index()])
    }

    /// Species, level, nature, ability slot, moves and held item.
    pub type Entry = (
        &'static str,
        i64,
        &'static str,
        i64,
        [i64; 4],
        Option<&'static str>,
    );

    /// Johto stage 5: the second-generation species the Kanto list replaced come back at their original slot, level,
    /// moves, nature and ability; Koga takes Elite Four Koga's Ariados, Forretress and Crobat.
    pub fn entries(badge: GymBadge) -> [Entry; 6] {
        let mut party = kanto_entries(badge);
        for (index, entry) in johto_slots(badge) {
            party[*index] = *entry;
        }
        party
    }

    fn johto_slots(badge: GymBadge) -> &'static [(usize, Entry)] {
        match badge {
            Cascade => &[
                (1, ("Quagsire", 56, "naughty", 2, [352, 133, 89, 240], None)),
                (3, ("Lanturn", 54, "jolly", 2, [109, 85, 57, 86], None)),
            ],
            Rainbow => &[
                (1, ("Jumpluff", 53, "sassy", 1, [369, 262, 79, 202], None)),
                (3, ("Bellossom", 56, "lonely", 1, [241, 76, 202, 188], None)),
            ],
            Marsh => &[
                (1, ("Espeon", 58, "careful", 2, [347, 226, 247, 94], None)),
                (
                    4,
                    ("Wobbuffet", 53, "relaxed", 2, [68, 243, 194, 227], None),
                ),
            ],
            Volcano => &[
                (3, ("Magcargo", 58, "quirky", 2, [174, 360, 315, 444], None)),
                (4, ("Houndoom", 54, "relaxed", 2, [247, 399, 53, 389], None)),
            ],
            Soul => &[
                (0, ("Ariados", 54, "quirky", 1, [398, 169, 226, 202], None)),
                (
                    2,
                    ("Forretress", 55, "gentle", 1, [182, 129, 153, 390], None),
                ),
                (4, ("Crobat", 55, "bold", 1, [104, 98, 17, 305], None)),
            ],
            Boulder | Thunder | Earth => &[],
        }
    }

    fn kanto_entries(badge: GymBadge) -> [Entry; 6] {
        match badge {
            Boulder => [
                ("Golem", 55, "adamant", 2, [201, 157, 397, 89], None),
                (
                    "Aerodactyl",
                    54,
                    "mild",
                    2,
                    [444, 423, 89, 156],
                    Some("lum-berry"),
                ), // Relicanth
                ("Omastar", 56, "docile", 2, [246, 362, 182, 201], None),
                (
                    "Onix",
                    61,
                    "bashful",
                    2,
                    [231, 157, 397, 201],
                    Some("sitrus-berry"),
                ),
                ("Kabutops", 55, "mild", 2, [157, 453, 203, 202], None),
                ("Rhydon", 57, "serious", 2, [89, 444, 419, 397], None), // Rampardos
            ],
            Cascade => [
                (
                    "Starmie",
                    60,
                    "naive",
                    2,
                    [85, 94, 58, 362],
                    Some("colbur-berry"),
                ),
                ("Golduck", 56, "naive", 2, [352, 133, 58, 240], None), // Quagsire
                ("Lapras", 56, "timid", 2, [56, 195, 59, 240], None),
                ("Cloyster", 54, "hasty", 2, [48, 58, 362, 92], None), // Lanturn
                ("Seaking", 54, "brave", 2, [392, 398, 127, 175], None), // Floatzel
                ("Gyarados", 60, "jolly", 2, [56, 58, 156, 214], None), // Milotic
            ],
            Thunder => [
                ("Raichu", 60, "careful", 1, [86, 98, 85, 411], None),
                (
                    "Jolteon",
                    52,
                    "serious",
                    1,
                    [86, 363, 85, 247],
                    Some("pinap-berry"),
                ), // Manectric
                ("Magneton", 52, "naive", 1, [85, 104, 393, 429], None), // Magnezone
                ("Electrode", 52, "careful", 2, [86, 104, 85, 153], None),
                ("Pikachu", 58, "docile", 2, [98, 231, 435, 97], None), // Pachirisu
                (
                    "Electabuzz",
                    56,
                    "impish",
                    2,
                    [85, 280, 94, 231],
                    Some("sitrus-berry"),
                ), // Electivire
            ],
            Rainbow => [
                ("Exeggutor", 54, "serious", 1, [437, 94, 153, 241], None), // Shiftry
                ("Parasect", 53, "bashful", 1, [404, 78, 147, 202], None),  // Jumpluff
                (
                    "Victreebel",
                    56,
                    "gentle",
                    1,
                    [363, 188, 437, 348],
                    Some("kelpsy-berry"),
                ),
                ("Vileplume", 56, "timid", 1, [241, 76, 202, 188], None), // Bellossom
                ("Tangela", 60, "jolly", 1, [14, 438, 246, 282], None),   // Tangrowth
                ("Venusaur", 55, "calm", 1, [79, 202, 188, 73], None),    // Roserade
            ],
            Soul => [
                ("Arbok", 54, "docile", 1, [137, 398, 242, 89], None),
                ("Venomoth", 56, "lonely", 1, [79, 324, 94, 188], None),
                ("Tentacruel", 55, "hardy", 1, [390, 188, 56, 58], None),
                ("Muk", 57, "quirky", 1, [398, 280, 153, 107], None),
                ("Golbat", 55, "lax", 1, [109, 305, 403, 114], None),
                (
                    "Weezing",
                    60,
                    "bashful",
                    1,
                    [188, 261, 85, 153],
                    Some("sitrus-berry"),
                ),
            ],
            Marsh => [
                ("Alakazam", 60, "bold", 1, [356, 411, 247, 94], None),
                ("Hypno", 58, "sassy", 2, [347, 86, 247, 94], None), // Espeon
                ("Mr. Mime", 56, "rash", 2, [115, 113, 87, 94], None),
                ("Jynx", 54, "rash", 2, [59, 195, 94, 411], None),
                ("Slowbro", 53, "hardy", 2, [94, 58, 303, 281], None), // Wobbuffet
                (
                    "Exeggutor",
                    53,
                    "docile",
                    2,
                    [452, 94, 95, 153],
                    Some("sitrus-berry"),
                ), // Gallade
            ],
            Volcano => [
                ("Ninetales", 54, "impish", 1, [241, 261, 76, 315], None), // Torkoal
                ("Arcanine", 57, "modest", 2, [245, 126, 76, 241], None),  // Camerupt
                ("Rapidash", 60, "adamant", 2, [224, 98, 315, 394], None),
                ("Flareon", 58, "hardy", 2, [261, 231, 315, 424], None), // Magcargo
                ("Charizard", 54, "bashful", 2, [403, 406, 53, 421], None), // Houndoom
                ("Magmar", 62, "impish", 2, [94, 280, 53, 109], None),   // Magmortar
            ],
            Earth => [
                ("Dugtrio", 58, "modest", 1, [89, 444, 389, 400], None),
                ("Persian", 57, "quirky", 1, [252, 417, 399, 85], None),
                ("Nidoqueen", 60, "timid", 1, [414, 188, 58, 276], None),
                ("Nidoking", 60, "serious", 1, [89, 224, 398, 126], None),
                ("Marowak", 58, "bashful", 1, [155, 14, 157, 38], None),
                (
                    "Rhydon",
                    63,
                    "timid",
                    1,
                    [89, 444, 224, 397],
                    Some("sitrus-berry"),
                ),
            ],
        }
    }

    /// HGSS CalcPrizeMoney: the last member's level × 4 × the class factor.
    pub fn prize(badge: GymBadge) -> i64 {
        entries(badge)[5].1 * 4 * if badge == Earth { 45 } else { 30 }
    }

    /// `party(for:random:)`: IVs 24, fixed nature, ability slot, moves and berry.
    pub fn opponents(
        cx: &Cx,
        badge: GymBadge,
        seed: u64,
        random: &mut crate::pokemon::Random,
    ) -> Vec<Fighter> {
        entries(badge)
            .iter()
            .enumerate()
            .map(|(i, &(species, level, nature, slot, moves, item))| {
                let id = super::super::encounter::id_from_seed(seed.wrapping_add(i as u64 + 1));
                let mut pet = Fighter::new(cx.d, species, level, id);
                // HGSS TrMon_FrustrationCheckAndSetFriendship.
                pet.set_friendship(Some(255));
                pet.ability = Some(super::super::fighter::BAbility {
                    id: 0,
                    identifier: String::new(),
                    slot,
                });
                pet.refresh_stats(cx.d, random, Some([24; 6]), Some(nature));
                pet.held_item = item.map(str::to_string);
                pet.moves = moves
                    .iter()
                    .filter_map(|&id| cx.d.callable(id).cloned())
                    .collect();
                pet
            })
            .collect()
    }
}

/// `GymLeaderParty.levelUpMoves(for:)`: the last four executable level-up moves, keeping one attack.
pub fn level_up_moves(cx: &Cx, pet: &Fighter) -> Vec<BMove> {
    let Some(entry) = cx.d.catalog.species(&pet.species) else {
        return Vec::new();
    };
    let mut eligible: Vec<BMove> = Vec::new();
    for (level, id) in &entry.learnset {
        let id = i64::from(*id);
        if i64::from(*level) > pet.level || eligible.iter().any(|m| m.id == Some(id)) {
            continue;
        }
        if let Some(m) = cx.d.callable(id)
            && combat::executable(cx, m)
        {
            eligible.push(m.clone());
        }
    }
    let mut moves = eligible[eligible.len().saturating_sub(4)..].to_vec();
    if !moves.iter().any(|m| m.damage_class != "status")
        && let Some(attack) = eligible.iter().rev().find(|m| m.damage_class != "status")
    {
        moves = moves[moves.len().saturating_sub(3)..].to_vec();
        moves.push(attack.clone());
    }
    moves
}

/// The `.startGym` opponents: IVs 15, Hardy, fixed or level-up moves. `random` continues into the battle.
pub fn opponents(
    cx: &Cx,
    badge: GymBadge,
    seed: u64,
    random: &mut crate::pokemon::Random,
) -> Vec<Fighter> {
    badge
        .party()
        .iter()
        .enumerate()
        .map(|(i, &(species, level, fixed))| {
            let id = super::encounter::id_from_seed(seed.wrapping_add(i as u64 + 1));
            let mut pet = Fighter::new(cx.d, species, level, id);
            // HGSS TrMon_FrustrationCheckAndSetFriendship.
            pet.set_friendship(Some(255));
            pet.refresh_stats(cx.d, random, Some([15; 6]), Some("hardy"));
            pet.moves = if fixed.is_empty() {
                level_up_moves(cx, &pet)
            } else {
                fixed
                    .iter()
                    .filter_map(|&id| cx.d.callable(id).cloned())
                    .collect()
            };
            pet
        })
        .collect()
}

/// macOS `GymChallenge`: the current opponent stays in `BattleState.wild`.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct GymState {
    /// None for a gauge trainer (`GymChallenge.badge`).
    pub badge: Option<GymBadge>,
    /// The gauge trainer's class id (`LocalTrainerClass.id`); saves from before trainer battles have none.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub trainer: Option<String>,
    pub remaining: Vec<Fighter>,
    /// `opponentCount`: the party size at the start.
    pub count: usize,
    /// `rulesVersion == GymRematch.rulesVersion`: a rematch pays the prize only and costs nothing to lose.
    #[serde(default)]
    pub rematch: bool,
    /// `awaitingSwitch`: the player's Pokémon fainted and the next one is not chosen yet.
    #[serde(default)]
    pub awaiting_switch: bool,
    /// `opponentSleepTurns`: the sleep counter of a sleeping opponent that went back to the bench.
    #[serde(default, skip_serializing_if = "std::collections::BTreeMap::is_empty")]
    pub sleep_turns: std::collections::BTreeMap<String, i64>,
    /// `gymId` of Green, Red, a Johto leader or a Johto boss (`johto.rs`).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub special: Option<String>,
    /// `lastOpponentDialogue`: 1 once the last Pokémon spoke on coming out, 2 once it spoke at half HP.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub last_dialogue: u8,
    /// The player's name the scripted trainers say (`trainer?.name` when the battle started).
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub player: String,
}

fn is_zero(value: &u8) -> bool {
    *value == 0
}

impl GymState {
    /// `gymId`: the badge's raw value, or `trainer-<class>`.
    pub fn id(&self) -> String {
        if let Some(special) = &self.special {
            return special.clone();
        }
        match (&self.trainer, self.badge) {
            (Some(class), _) => format!("trainer-{class}"),
            (None, Some(badge)) => badge.raw().to_string(),
            (None, None) => String::new(),
        }
    }

    pub fn trainer_class(&self) -> Option<&'static super::trainers::TrainerClass> {
        let id = self.trainer.as_deref()?;
        super::trainers::TrainerClass::all()
            .iter()
            .find(|c| c.id == id)
    }

    /// `remainingCount`: the current opponent and those still waiting.
    pub fn remaining_count(&self) -> usize {
        self.count.min(self.remaining.len() + 1)
    }

    /// Party balls for the trainer's side, in order: true where the member has fainted.
    pub fn fainted(&self, current: &Fighter) -> Vec<bool> {
        let gone = self.count.saturating_sub(self.remaining.len() + 1);
        (0..self.count)
            .map(|i| {
                if i < gone {
                    true
                } else if i == gone {
                    current.hp <= 0
                } else {
                    self.remaining.get(i - gone - 1).is_some_and(|p| p.hp <= 0)
                }
            })
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::{Data, Trainer};
    use crate::pokemon::Random;

    fn lead(cx: &Cx, species: &str, level: i64) -> Trainer {
        let mut f = Fighter::new(
            cx.d,
            species,
            level,
            "00000000-0000-0000-0000-000000000001".into(),
        );
        f.refresh_stats(cx.d, &mut Random(9), Some([31; 6]), Some("hardy"));
        let mut t = Trainer::new(vec![f]);
        t.money = 3000;
        t
    }

    /// Plays the strongest-looking move until the battle ends; returns every page.
    fn play(cx: &Cx, t: &mut Trainer) -> Vec<String> {
        let mut pages = Vec::new();
        for turn in 0..200 {
            let Some(b) = t.battle.as_ref() else { break };
            if b.pending_player_switch.is_some() {
                let Some(next) = t.party.iter().find(|p| p.hp > 0 && p.id != t.active) else {
                    break;
                };
                let id = next.id.clone();
                t.switch_to(cx, &id, turn, &mut |s| pages.push(s.message));
                continue;
            }
            let Some(a) = t.active() else { break };
            let slot = (0..a.moves.len())
                .max_by_key(|&i| a.moves[i].power)
                .unwrap_or(0);
            t.strike(cx, slot, turn, &mut |s| pages.push(s.message));
        }
        pages
    }

    #[test]
    fn leaders_parties_and_prizes_match_macos() {
        let ko = Language::Korean;
        assert_eq!(
            GymBadge::ALL.map(|b| b.leader_name(ko)),
            [
                "웅",
                "이슬",
                "마티스",
                "민화",
                "독수",
                "초련",
                "강연",
                "비주기"
            ]
        );
        assert_eq!(
            GymBadge::ALL.map(|b| b.party().len()),
            [2, 2, 3, 3, 4, 4, 4, 5]
        );
        assert_eq!(Boulder.party()[1].0, "Onix");
        assert_eq!(Boulder.prize(), 14 * 4 * 30);
        assert_eq!(Earth.prize(), 50 * 4 * 45);
        assert_eq!(GymBadge::next(0), Some(Boulder));
        assert_eq!(GymBadge::next(8), None);
        assert_eq!(Earth.badge_name(Language::English), "Earth Badge");
        let data = Data::load();
        for b in GymBadge::ALL {
            for m in b.party() {
                assert!(data.dex(m.0).is_some(), "{}", m.0);
            }
        }
    }

    /// macOS `LocalOpponentReplacementTests.partyOrderStaysWhenTheChoiceIsUnknownOrEveryReserveFaintsOnEntry`
    /// (spec 2026-12-12-trainer-replacement-after-faint): Giovanni's bench in party order with Nidoking about to
    /// faint sends Nidoqueen, not Rhyhorn, against Gyarados.
    #[test]
    fn a_trainer_sends_out_its_best_matchup_after_a_faint() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let pet = |species: &str, level: i64, moves: &[i64]| {
            let mut f = Fighter::new(cx.d, species, level, format!("{species}-id"));
            f.refresh_stats(cx.d, &mut Random(1), Some([15; 6]), Some("hardy"));
            f.ability = None;
            f.moves = moves
                .iter()
                .filter_map(|&id| cx.d.callable(id).cloned())
                .collect();
            assert_eq!(f.moves.len(), moves.len(), "{species}");
            f
        };
        let gyarados = pet("Gyarados", 60, &[127, 423]);
        let mut nidoking = pet("Nidoking", 45, &[414, 247, 53, 85]);
        nidoking.hp = 1;
        let mut t = lead(&cx, "Mewtwo", 70);
        t.badges = 7;
        assert!(t.start_gym(&cx, Earth, 3, &mut |_| {}));
        let mut battle = t.battle.take().unwrap();
        battle.wild = nidoking;
        battle.gym.as_mut().unwrap().remaining = vec![
            pet("Rhyhorn", 45, &[444, 89, 92, 36]),
            pet("Dugtrio", 42, &[89, 389, 444, 163]),
            pet("Nidoqueen", 44, &[414, 58, 247, 85]),
            pet("Rhydon", 50, &[89, 444, 421, 359]),
        ];
        battle.pc = crate::battle::Conds::default();
        battle.oc = crate::battle::Conds::default();
        crate::battle::combat::plan_opponent(
            &cx,
            &mut battle,
            &gyarados,
            std::slice::from_ref(&gyarados),
            91,
        );
        let index = |b: &crate::battle::BattleState, f: &Fighter| {
            crate::battle::combat::opponent_replacement_index(&cx, b, f)
        };
        assert_eq!(index(&battle, &gyarados), Some(2));

        let mut fainted = gyarados.clone();
        fainted.hp = 0;
        assert_eq!(index(&battle, &fainted), None);

        for reserve in &mut battle.gym.as_mut().unwrap().remaining {
            reserve.hp = 1;
        }
        battle.oc.set("spikes", 1);
        assert_eq!(index(&battle, &gyarados), None);
    }

    /// macOS `gymStaysInWhenTrappedCommittedOrWithoutASafeReserve` and the cooldown of
    /// `gymSwitchesOutOfABadMatchup`.
    #[test]
    fn a_trainer_leaves_a_bad_matchup_unless_held_or_without_a_safe_reserve() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let pet = |species: &str, level: i64, moves: &[i64]| {
            let mut f = Fighter::new(cx.d, species, level, format!("{species}-id"));
            f.refresh_stats(cx.d, &mut Random(1), Some([15; 6]), Some("hardy"));
            f.ability = None;
            f.moves = moves
                .iter()
                .filter_map(|&id| cx.d.callable(id).cloned())
                .collect();
            f
        };
        let player = pet("Squirtle", 20, &[55]);
        let mut t = lead(&cx, "Mewtwo", 70);
        assert!(t.start_gym(&cx, Boulder, 3, &mut |_| {}));
        let mut b = t.battle.take().unwrap();
        b.wild = pet("Geodude", 25, &[33]);
        b.gym.as_mut().unwrap().remaining = vec![pet("Bulbasaur", 25, &[22])];
        (b.pc, b.oc) = Default::default();
        crate::battle::combat::plan_opponent(
            &cx,
            &mut b,
            &player,
            std::slice::from_ref(&player),
            91,
        );
        let pick = |b: &mut crate::battle::BattleState| {
            crate::battle::combat::opponent_switch_index(&cx, b, &player)
        };
        for held in [
            &[("trap", 2)][..],
            &[("mean-look", 1)],
            &[("ingrain", 1)],
            &[("recharge", 1)],
            &[("charging-slot", 1), ("charging-move", 33)],
        ] {
            b.oc = Default::default();
            for (key, value) in held {
                b.oc.set(key, *value);
            }
            assert_eq!(pick(&mut b), None, "{held:?}");
        }
        b.oc = Default::default();
        assert_eq!(pick(&mut b), Some(0));
        b.strategy.as_mut().unwrap().switch_cooldown = Some(2);
        assert_eq!(
            [pick(&mut b), pick(&mut b), pick(&mut b)],
            [None, None, Some(0)]
        );
        b.gym.as_mut().unwrap().remaining[0].hp = 1;
        b.oc.set("spikes", 1);
        assert_eq!(pick(&mut b), None);
        b.gym.as_mut().unwrap().remaining = vec![pet("Onix", 25, &[33])];
        assert_eq!(pick(&mut b), None);
        b.gym = None;
        assert_eq!(pick(&mut b), None);
    }

    #[test]
    fn giovanni_keeps_fixed_moves_and_others_use_level_up_moves() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let mut t = lead(&cx, "Mewtwo", 70);
        t.badges = 7;
        assert!(t.start_gym(&cx, Earth, 3, &mut |_| {}));
        let b = t.battle.as_ref().unwrap();
        let g = b.gym.as_ref().unwrap();
        let ids: Vec<Vec<i64>> = std::iter::once(&b.wild)
            .chain(&g.remaining)
            .map(|p| p.moves.iter().filter_map(|m| m.id).collect())
            .collect();
        assert_eq!(
            ids,
            [
                vec![444, 89, 92, 36],
                vec![89, 389, 444, 163],
                vec![414, 58, 247, 85],
                vec![414, 247, 53, 85],
                vec![89, 444, 421, 359]
            ]
        );
        assert_eq!(b.wild.stats.as_ref().unwrap().ivs, [15; 6]);
        assert_eq!(b.wild.stats.as_ref().unwrap().nature, "hardy");
        let mut t = lead(&cx, "Mewtwo", 70);
        t.start_gym(&cx, Boulder, 3, &mut |_| {});
        let b = t.battle.as_ref().unwrap();
        assert_eq!(b.wild.moves, level_up_moves(&cx, &b.wild));
        assert!(b.wild.moves.iter().any(|m| m.damage_class != "status"));
    }

    #[test]
    fn only_the_next_badge_can_be_challenged() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let mut t = lead(&cx, "Mewtwo", 70);
        assert!(!t.start_gym(&cx, Cascade, 1, &mut |_| {}));
        t.pending = Some(Fighter::new(
            &data,
            "Pidgey",
            3,
            "00000000-0000-0000-0000-0000000000AA".into(),
        ));
        assert!(!t.start_gym(&cx, Boulder, 1, &mut |_| {}));
    }

    #[test]
    fn a_seeded_win_awards_the_badge_prize_and_machine() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let mut t = lead(&cx, "Blastoise", 60);
        assert!(t.start_gym(&cx, Boulder, 42, &mut |_| {}));
        t.run_away(&cx, 1);
        assert!(t.battle.is_some());
        assert_eq!(
            t.message,
            "안 돼! 승부 도중에 상대에게 등을 보일 수는 없어!"
        );
        t.inventory.add("pokeBall", 1);
        let balls = t.inventory.quantity("pokeBall");
        let mut pages = Vec::new();
        t.capture(&cx, "pokeBall", 1, &mut |s| pages.push(s.message));
        assert_eq!(
            t.inventory.quantity("pokeBall"),
            balls,
            "a deflected ball is not used up"
        );
        assert!(pages.iter().any(|p| p == "남의 것에 손대면 도둑!"));
        let pages = play(&cx, &mut t);
        assert!(t.battle.is_none());
        assert_eq!(t.badges, 1);
        assert_eq!(t.badge_dates.len(), 1);
        assert_eq!(t.money, 3000 + 1680);
        assert_eq!(t.inventory.quantity("tm80"), 1);
        assert!(
            pages.iter().any(|p| p.ends_with("나왔다!")),
            "the leader sends out Onix"
        );
        assert!(
            pages.iter().any(|p| p == "그레이배지를 받았다!"),
            "{pages:?}"
        );
        assert_eq!(t.party[0].hp, t.party[0].max_hp());
    }

    #[test]
    fn a_loss_pays_the_leader_and_a_forfeit_keeps_the_damage() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let mut t = lead(&cx, "Caterpie", 3);
        t.start_gym(&cx, Boulder, 5, &mut |_| {});
        let pages = play(&cx, &mut t);
        assert!(t.battle.is_none());
        assert_eq!(t.badges, 0);
        assert!(
            pages
                .iter()
                .any(|p| p.starts_with("상금으로 ") && p.ends_with("원을 건네주었다!")),
            "{pages:?}"
        );
        // `canEscape: battle.gym == nil`: the leader's Pokémon is "상대", never "야생".
        assert!(!pages.iter().any(|p| p.contains("야생")), "{pages:?}");
        assert!(pages.iter().any(|p| p.starts_with("상대 ")), "{pages:?}");
        assert_eq!(t.party[0].hp, t.party[0].max_hp());

        let mut t = lead(&cx, "Blastoise", 60);
        t.start_gym(&cx, Boulder, 5, &mut |_| {});
        t.party[0].hp -= 10;
        let loss = t.forfeit_loss().unwrap();
        t.forfeit_gym(&cx, 9, &mut |_| {});
        assert!(t.battle.is_none());
        assert_eq!(t.money, 3000 - loss);
        assert_eq!(t.party[0].hp, t.party[0].max_hp() - 10);
        assert_eq!(t.message, "체육관 도전을 마쳤습니다.");
    }

    #[test]
    fn a_gym_battle_round_trips_through_json() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let mut t = lead(&cx, "Blastoise", 60);
        t.badges = 2;
        assert!(t.start_gym(&cx, Thunder, 5, &mut |_| {}));
        let b = t.battle.clone().unwrap();
        let g = b.gym.as_ref().unwrap();
        assert_eq!((g.count, g.remaining_count()), (3, 3));
        assert_eq!(g.fainted(&b.wild), [false, false, false]);
        let back: crate::battle::BattleState =
            serde_json::from_str(&serde_json::to_string(&b).unwrap()).unwrap();
        assert_eq!(back, b);
        assert!(serde_json::to_string(&b).unwrap().contains("\"thunder\""));
    }

    /// The slot starts are strictly ahead: at Sunday 12:00 sharp Erika's next is a week away, Sabrina's today.
    #[test]
    fn rematch_starts_are_strictly_ahead_for_each_week() {
        let at = |weekday, second| rematch::starts(weekday, second, 2);
        let of = |list: Vec<(GymBadge, u32, u32)>, badge| {
            list.into_iter()
                .filter(|s| s.0 == badge)
                .map(|s| (s.1, s.2))
                .collect::<Vec<_>>()
        };
        assert_eq!(of(at(1, 12 * 3_600 - 60), Rainbow), [(0, 12), (7, 12)]);
        assert_eq!(of(at(1, 12 * 3_600), Rainbow), [(7, 12), (14, 12)]);
        assert_eq!(of(at(1, 12 * 3_600), Marsh), [(0, 18), (7, 18)]);
        // Saturday 23:00 → Sunday 12:00 is a day ahead.
        assert_eq!(of(at(7, 23 * 3_600), Rainbow), [(1, 12), (8, 12)]);
        assert_eq!(at(3, 0).len(), 16);
    }

    /// macOS `GymRematchTests.scheduleCoversEveryWeekdayWithTwoSlotsAndNoClash`.
    #[test]
    fn the_rematch_schedule_covers_every_weekday_without_a_clash() {
        let slots: std::collections::HashSet<_> = GymBadge::ALL
            .iter()
            .map(|&b| rematch::schedule(b))
            .collect();
        assert_eq!(slots.len(), 8);
        let days: std::collections::HashSet<_> = slots.iter().map(|s| s.0).collect();
        assert_eq!(days, (1..=7).collect());
        // Brock: Saturday 18:00–23:59.
        assert!(!rematch::is_open(Boulder, 7, 17));
        assert!(rematch::is_open(Boulder, 7, 18) && rematch::is_open(Boulder, 7, 23));
        assert!(!rematch::is_open(Boulder, 1, 0));
        // Erika: Sunday 12:00–17:59; Sabrina takes Sunday evening.
        assert!(rematch::is_open(Rainbow, 1, 12) && !rematch::is_open(Rainbow, 1, 11));
        assert!(rematch::is_open(Marsh, 1, 18) && !rematch::is_open(Rainbow, 1, 18));
    }

    /// `everyRematchPartyIsSixKantoPokemonWithSupportedMoves`.
    #[test]
    fn every_rematch_party_is_six_with_four_moves() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        for badge in GymBadge::ALL {
            let party = rematch::opponents(&cx, badge, 1, &mut Random(1));
            assert_eq!(party.len(), 6, "{badge:?}");
            for pet in &party {
                assert!(
                    data.catalog.species(&pet.species).is_some(),
                    "{}",
                    pet.species
                );
                assert_eq!(pet.moves.len(), 4, "{badge:?} {}", pet.species);
            }
        }
        let brock = rematch::opponents(&cx, Boulder, 1, &mut Random(1));
        assert_eq!(
            brock.iter().map(|p| p.level).collect::<Vec<_>>(),
            [55, 54, 56, 61, 55, 57]
        );
        let natures: Vec<_> = brock
            .iter()
            .map(|p| p.stats.as_ref().map(|s| s.nature.clone()))
            .collect();
        assert_eq!(
            natures,
            ["adamant", "mild", "docile", "bashful", "mild", "serious"]
                .map(|n| Some(n.to_string()))
        );
        assert_eq!(brock[0].ability.as_ref().map(|a| a.slot), Some(2));
        assert_eq!(rematch::prize(Boulder), 57 * 4 * 30);
        assert_eq!(rematch::prize(Earth), 63 * 4 * 45);
    }

    /// `rematchOpensAfterTheEighthBadgeOnScheduleAndPaysOnlyThePrize`.
    #[test]
    fn a_rematch_opens_after_eight_badges_on_schedule_and_pays_the_prize_only() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let saturday_night = (7, 20);
        let mut seven = lead(&cx, "Mewtwo", 100);
        seven.badges = 7;
        assert!(!seven.rematch_gym(&cx, Boulder, saturday_night, 0, 1, &mut |_| {}));
        let mut t = lead(&cx, "Mewtwo", 100);
        t.badges = 8;
        assert!(!t.rematch_gym(&cx, Boulder, (7, 12), 0, 1, &mut |_| {}));
        assert!(!t.rematch_gym(&cx, Cascade, saturday_night, 0, 1, &mut |_| {}));
        assert!(t.rematch_gym(&cx, Boulder, saturday_night, 0, 1, &mut |_| {}));
        let gym = t
            .battle
            .as_ref()
            .and_then(|b| b.gym.as_ref())
            .expect("rematch");
        assert!(gym.rematch && gym.count == 6 && gym.badge == Some(Boulder));
        assert_eq!(t.forfeit_loss(), Some(0));
        let money = t.money;
        let items = t.inventory.clone();
        if let Some(b) = t.battle.as_mut() {
            b.wild.hp = 1;
            if let Some(g) = b.gym.as_mut() {
                for p in &mut g.remaining {
                    p.hp = 1;
                }
            }
        }
        play(&cx, &mut t);
        assert!(t.battle.is_none());
        assert_eq!(t.money, money + rematch::prize(Boulder));
        assert_eq!(t.inventory, items);
        assert_eq!(t.badges, 8);
        assert!(
            t.message.starts_with(&format!(
                "웅에게 승리했다!\n상금으로 {}원을 손에 넣었다!",
                rematch::prize(Boulder)
            )),
            "{}",
            t.message
        );
        // One win a week: closed for the rest of the slot, open again next Saturday (2026-12-22 user decision).
        assert!(!t.rematch_gym(&cx, Boulder, saturday_night, 3_600, 2, &mut |_| {}));
        assert!(t.rematch_gym(&cx, Boulder, saturday_night, 7 * 86_400, 2, &mut |_| {}));
    }

    /// `losingARematchKeepsTheMoney`.
    #[test]
    fn losing_a_rematch_keeps_the_money() {
        let data = Data::load();
        let cx = Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let mut t = lead(&cx, "Squirtle", 5);
        t.badges = 8;
        t.money = 50_000;
        assert!(t.rematch_gym(&cx, Boulder, (7, 20), 0, 3, &mut |_| {}));
        play(&cx, &mut t);
        assert!(t.battle.is_none());
        assert_eq!(t.money, 50_000);
        assert!(t.party[0].hp == t.party[0].max_hp());
        // A loss leaves the slot open.
        assert!(t.rematch_gym(&cx, Boulder, (7, 20), 60, 4, &mut |_| {}));
    }
}
