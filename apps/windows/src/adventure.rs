//! The save's side of `TrainerGame` for W4: the encounter gauge, the waiting wild Pokémon and the dex records,
//! and the conversion between the save and `battle::Trainer`, which runs every battle command.

use crate::battle::game::BattleState;
use crate::battle::game::{ENCOUNTER_COOLDOWN_SECONDS, ENCOUNTER_CREDITS, UNITS_PER_CREDIT};

/// `TrainerGame.desktopEncounterDuration`: seconds of desktop app use that fill the gauge.
const DESKTOP_ENCOUNTER_SECONDS: i64 = 300;
use crate::battle::{Data, Step, Trainer, fighter::Fighter};
use crate::growth::Pet;
use crate::pokemon::PartyPokemon;
use crate::save::GameSave;
use serde::{Deserialize, Serialize};

/// `StarterRegion.species`: the three balls of each case, left to right.
pub const KANTO_STARTERS: [&str; 3] = ["Bulbasaur", "Charmander", "Squirtle"];
pub const JOHTO_STARTERS: [&str; 3] = ["Chikorita", "Cyndaquil", "Totodile"];

/// The case a starter comes from.
pub fn starter_region(species: &str) -> Option<&'static str> {
    if KANTO_STARTERS.contains(&species) {
        Some("kanto")
    } else if JOHTO_STARTERS.contains(&species) {
        Some("johto")
    } else {
        None
    }
}

/// `RedRewardClaim`: where the Red reward went, or why it still waits.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RedRewardClaim {
    Party(usize),
    /// The party had no room; the reward went to this box, which the PC now opens on.
    Box(usize),
    /// The party and every box are full; nothing changed.
    NoRoom,
    /// No reward is offered now or the species is not one of its three; nothing changed.
    Refused,
}

/// `pendingRedReward`: the other region's case after beating Red, outside a battle, until one is claimed. A save
/// without a recorded region started in Kanto.
pub fn pending_red_reward(save: &GameSave) -> Option<&'static str> {
    let e = &save.encounter;
    if e.battle.is_some()
        || save.party.is_empty()
        || e.received_red_reward
        || !e.defeated_special_trainers.iter().any(|d| d == "red")
    {
        return None;
    }
    Some(if e.starter_region.as_deref() == Some("johto") {
        "kanto"
    } else {
        "johto"
    })
}

/// `claimRedReward`: `species` from the pending region at Lv.5, never shiny, to the party or the first free box.
pub fn claim_red_reward(save: &mut GameSave, species: &str, seed: u64, now: i64) -> RedRewardClaim {
    let three = match pending_red_reward(save) {
        Some("kanto") => KANTO_STARTERS,
        Some(_) => JOHTO_STARTERS,
        None => return RedRewardClaim::Refused,
    };
    if !three.contains(&species) {
        return RedRewardClaim::Refused;
    }
    let data = Data::load();
    let mut t = trainer(save, &data);
    let mut reward = Fighter::new(
        &data,
        species,
        5,
        crate::battle::encounter::id_from_seed(seed),
    );
    reward.refresh_stats(&data, &mut crate::pokemon::Random(seed), None, None);
    let claim = if t.party.len() < t.party_room() {
        t.party.push(reward);
        RedRewardClaim::Party(t.party.len() - 1)
    } else if let Some((stored, _)) = t.store_captured(reward, now) {
        RedRewardClaim::Box(stored)
    } else {
        return RedRewardClaim::NoRoom;
    };
    if let Some(dex) = data.dex(species)
        && !t.caught.contains(&dex)
    {
        t.caught.push(dex);
    }
    store(&t, save);
    save.encounter.received_red_reward = true;
    claim
}

/// What `TrainerGame` keeps for the wild that the Windows save had no place for.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Encounter {
    /// `encounterExperience` and its remainder.
    pub xp: i64,
    pub remainder: i64,
    /// Unix seconds of the last finished encounter.
    pub last_resolved_at: Option<i64>,
    /// The wild Pokémon waiting on the field (`pendingEncounter`).
    pub pending: Option<Fighter>,
    /// `caughtDexNumbers` and `wildCaughtUniqueSpecies`.
    pub caught: Vec<u32>,
    pub wild_caught_unique: Vec<u32>,
    /// `starterRegion` ("kanto" or "johto"); `None` for saves from before the Johto starters, which began in Kanto.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub starter_region: Option<String>,
    /// `hasReceivedRedReward`: the Red reward (a starter of the other region) is taken once.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub received_red_reward: bool,
    /// `roamingLegends` and `recentWildSpecies`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub roaming_legends: Vec<Fighter>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub recent_wild_species: Vec<u32>,
    /// `metSpecialTrainers`, `defeatedSpecialTrainers` (Green, Red, the Johto bosses), `earnedJohtoBadges`,
    /// `lastSilverBattleAt` and `bossTrainerItems`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub met_special_trainers: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub defeated_special_trainers: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub earned_johto_badges: Vec<(String, i64)>,
    /// `rematchWins`, `leagueWins` and `redReturned` (specs 2026-12-22-league-runs-and-boss-rematches).
    #[serde(default, skip_serializing_if = "std::collections::BTreeMap::is_empty")]
    pub rematch_wins: std::collections::BTreeMap<String, i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub league_wins: Option<usize>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub red_returned: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_silver_battle_at: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub boss_trainer_items: Option<Vec<bool>>,
    /// `unownForms` and the Lounge `egg`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub unown_forms: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub egg: Option<crate::battle::egg::Egg>,
    pub badges: i64,
    /// Captures past a full party in saves from before the PC; they move into `storage` on the next command.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub boxed: Vec<Fighter>,
    /// The PC boxes (`TrainerGame.storage`).
    #[serde(default)]
    pub storage: crate::storage::PokemonStorage,
    /// Tokens short of the next 100-token credit (`processedTokens % 100`).
    pub token_remainder: u64,
    /// The battle in progress (`TrainerGame.battle`), so a restart resumes it like macOS.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub battle: Option<BattleState>,
    /// `activeID` when it is not the first member (a switch in battle).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub active: Option<String>,
    /// `nicknameOfferID`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nickname_offer: Option<String>,
    /// `earnedGymBadges[].earnedAt`, Unix seconds, one per badge.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub badge_dates: Vec<i64>,
    /// `hasReceivedExpShare`.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub received_exp_share: bool,
    /// `pendingEncounter.trainer`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pending_trainer: Option<crate::battle::trainers::PendingTrainer>,
    /// `localWildEncountersSinceTrainer`.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub wild_since_trainer: i64,
    /// `lastFreeRestAt`: Unix seconds of the last Center heal; none means the first heal is ready.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_free_rest_at: Option<i64>,
    /// `centerHealTokens`: tokens counted toward the next heal since then.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub center_heal_tokens: Option<u64>,
    /// `hasAnnouncedEvolutionStones`.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub announced_evolution_stones: bool,
    /// `encounterDesktopUnits`: the gauge units desktop activity filled since the gauge was empty; none when the
    /// gauge started filling before this was kept (analytics only, spec 2026-12-14-windows-analytics).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub desktop_units: Option<i64>,
}

/// `TrainerGame+CenterHeal`: eight hours or 1.5 million tokens since the last heal, whichever comes first.
pub const CENTER_HEAL_SECONDS: i64 = 28_800;
pub const CENTER_HEAL_TOKENS: u64 = 1_500_000;

/// `CenterHealOutcome` without `notSaved`: the Windows save is written later on its worker, which keeps the
/// change in memory and retries when a write fails.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CenterHeal {
    Healed,
    NotReady,
    AlreadyHealthy,
}

/// `StoreCatalog.drinkOffers`: the Lounge Mart's drink cooler at the HGSS item prices.
pub const DRINKS: [(&str, u32); 3] = [("freshWater", 200), ("sodaPop", 300), ("lemonade", 350)];

/// `VendingOutcome` without `notSaved` (the save worker retries a failed write).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Vending {
    NotEnoughMoney,
    BagFull,
    /// One can dropped; the bonus can was given, lost to a full bag, or did not come.
    Dropped(Option<bool>),
}

/// `vend`: money first, then room for one; pay and drop one, then a 1-in-64 bonus can that needs room of its own.
/// None for an item the machine does not sell or during a battle.
pub fn vend(save: &mut GameSave, item: &str, bonus: bool) -> Option<Vending> {
    let &(_, price) = DRINKS.iter().find(|(id, _)| *id == item)?;
    if save.encounter.battle.is_some() {
        return None;
    }
    let full = |save: &GameSave| save.inventory.quantity(item) >= crate::items::MAXIMUM_QUANTITY;
    if save.money < price {
        return Some(Vending::NotEnoughMoney);
    }
    if full(save) {
        return Some(Vending::BagFull);
    }
    save.money -= price;
    save.inventory.add(item, 1);
    if !bonus {
        return Some(Vending::Dropped(None));
    }
    if full(save) {
        return Some(Vending::Dropped(Some(false)));
    }
    save.inventory.add(item, 1);
    Some(Vending::Dropped(Some(true)))
}

/// `healAtCenter`: restores faint, HP, PP and status for the whole party and starts a new cycle, or changes nothing.
pub fn heal_at_center(save: &mut GameSave, now: i64) -> CenterHeal {
    if save.encounter.battle.is_some() || save.encounter.center_heal_progress(now) < 1.0 {
        return CenterHeal::NotReady;
    }
    let catalog = crate::pokemon::Catalog::load();
    let maxima: Vec<Option<u32>> = save
        .party
        .iter()
        .enumerate()
        .map(|(i, m)| {
            let pet = growth(save, i, m)?;
            Some(m.stats(&catalog, &pet.species, pet.level)?[0])
        })
        .collect();
    let needs = |m: &PartyPokemon, max: Option<u32>| {
        max.is_some_and(|max| m.hp < max)
            || m.status.is_some()
            || m.moves.iter().any(|s| s.pp < s.max_pp)
    };
    if !save
        .party
        .iter()
        .zip(&maxima)
        .any(|(m, &max)| needs(m, max))
    {
        return CenterHeal::AlreadyHealthy;
    }
    for (m, max) in save.party.iter_mut().zip(maxima) {
        if let Some(max) = max {
            m.hp = max;
        }
        m.status = None;
        for slot in &mut m.moves {
            slot.pp = slot.max_pp;
        }
    }
    save.encounter.last_free_rest_at = Some(now);
    save.encounter.center_heal_tokens = Some(0);
    CenterHeal::Healed
}

/// A battle command from the screen (`performLocalCommand`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Command {
    /// `useItem(_:on:moveSlot:)` in battle: medicine on party member `target` (an id), the wild Pokémon acts.
    UseItem {
        item: String,
        target: String,
        slot: Option<usize>,
    },
    Start,
    Fight(usize),
    Run,
    Capture(String),
    Switch(String),
    /// `.startGym(badge)` from the badge case.
    StartGym(crate::battle::gym::GymBadge),
    /// `.rematchGym(badge)` at a local weekday (1 = Sunday) and hour.
    RematchGym(crate::battle::gym::GymBadge, (u32, u32)),
    /// `.startTrainerBattle`: Green, then Red.
    StartSpecialTrainer(crate::battle::johto::SpecialTrainer, (u32, u32)),
    /// `.startJohtoGym`.
    StartJohtoGym(crate::battle::johto::JohtoGymBadge),
    /// `.rematchJohtoGym` at a local weekday (1 = Sunday) and hour.
    RematchJohtoGym(crate::battle::johto::JohtoGymBadge, (u32, u32)),
    /// `.startJohtoBoss`; `week_start` is this week's Monday 0:00 local time (`johto::week_start`).
    StartJohtoBoss(crate::battle::johto::JohtoBoss, i64),
    /// `.forfeitGym`.
    Forfeit,
}

/// One Pokémon as the battle screen shows it.
#[derive(Clone, Debug, PartialEq)]
pub struct Side {
    pub name: String,
    pub level: u32,
    pub hp: u32,
    pub max_hp: u32,
    pub female: Option<bool>,
    pub status: Option<String>,
    pub dex: u32,
    /// Unown's form (`unown::file_key`); `None` for every other species.
    pub unown_form: Option<String>,
    pub shiny: bool,
    /// `captureBall`: the item id it was caught in (`pokeBall`, `greatBall`, …).
    pub ball: Option<String>,
    /// 0…1 of the level (`experienceFraction`).
    pub experience: f64,
    pub moves: Vec<MoveSlot>,
    /// The number of its own species: Transform shows it until its animation swaps the picture.
    // ponytail: a second Transform starts from the own species, not the earlier copy.
    pub own_dex: u32,
    /// `battleSubstitute`: the doll stands in for it.
    pub substitute: bool,
    /// `battleVanished`: Fly, Dig and the like, or a move that took it off the field.
    pub vanished: bool,
    /// It left the field and its HUD slid out: it fainted on an earlier page, was caught or passed the baton.
    pub gone: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct MoveSlot {
    pub name: String,
    pub type_id: String,
    pub type_name: String,
    pub pp: u32,
    pub max_pp: u32,
}

/// A page of battle text with both sides as they stand when it shows.
#[derive(Clone, Debug, PartialEq)]
pub struct Page {
    /// Empty only on a page that plays something and moves on by itself.
    pub message: String,
    pub player: Side,
    pub opponent: Side,
    /// `HGSSLevelUpStats`: the six increases, or the totals when `true`.
    pub level_up: Option<([i64; 6], bool)>,
    /// The party member (id) a level-up page is about (`experienceRecipient`), for `growth_feedback_shown`.
    pub level_up_of: Option<String>,
    /// The blackout recovery screens (`LocalDefeatStage.isRecoveryScreen`) replace both battle screens.
    pub defeat: bool,
    /// `LocalBattleStep.learningMove`: the party member (id) that wants to learn this move.
    pub learning: Option<(String, u16)>,
    /// `LocalMoveTimeline`: the move's generic effect and the HP scroll, when the page plays one.
    pub motion: Option<Motion>,
    /// `LocalDefeatStage` for `HGSSDefeatTimeline`'s fades.
    pub stage: Option<crate::battle::DefeatStage>,
    /// `BattleExperienceTimeline`: the field Pokémon's normalized EXP (level × 100 + %) before and after.
    pub experience: Option<(i64, i64)>,
    /// `trainerAppearance` with the battle's `gymID` (`LocalTrainerVictoryPresentation` needs both).
    pub trainer: Option<(crate::battle::TrainerAppearance, String)>,
    /// A switch, ball, faint, stat stage, weather, residual or confusion page; it plays instead of `motion`, which
    /// then only holds the HP before the page.
    pub feedback: Option<crate::ui::feedback::Feedback>,
    /// The next page follows as soon as this one has played.
    pub flows: bool,
}

impl Page {
    /// A plain line of text.
    pub fn new(message: impl Into<String>, player: Side, opponent: Side) -> Page {
        Page {
            message: message.into(),
            player,
            opponent,
            level_up: None,
            level_up_of: None,
            defeat: false,
            learning: None,
            motion: None,
            stage: None,
            experience: None,
            trainer: None,
            feedback: None,
            flows: false,
        }
    }
}

/// `BattleExperienceTimeline`'s segments: one per level, filling over 36…90 ticks, holding a full rail 12 ticks.
fn experience_segments(from: i64, to: i64) -> Vec<(i64, i64, u32, u32)> {
    let mut segments = Vec::new();
    let mut start = from;
    while start < to {
        let end = to.min((start / 100 + 1) * 100);
        let fill = (end - start).clamp(36, 90) as u32;
        let hold = if end % 100 == 0 { 12 } else { 0 };
        segments.push((start, end, fill, hold));
        start = end;
    }
    segments
}

/// `BattleExperienceTimeline.duration`.
pub fn experience_ticks(from: i64, to: i64) -> u32 {
    experience_segments(from, to)
        .iter()
        .map(|s| s.2 + s.3)
        .sum()
}

/// `BattleExperienceTimeline.fraction` and the levels crossed so far at `tick`.
pub fn experience_at(from: i64, to: i64, tick: u32) -> (f64, i64) {
    let mut left = tick;
    for (start, end, fill, hold) in experience_segments(from, to) {
        if left < fill + hold {
            let value =
                start as f64 + (end - start) as f64 * (f64::from(left) / f64::from(fill)).min(1.0);
            let full = left >= fill && hold > 0;
            let crossed = value as i64 / 100 - from / 100 - i64::from(full);
            let fraction = if full {
                1.0
            } else {
                value.rem_euclid(100.0) / 100.0
            };
            return (fraction, crossed);
        }
        left -= fill + hold;
    }
    let fraction = if to >= 10_000 {
        0.0
    } else {
        (to % 100) as f64 / 100.0
    };
    (fraction, to / 100 - from / 100)
}

/// `HGSSDefeatTimeline.duration`: DF0/DF1 palette fades over 16 ticks, the field blackout over 8.
pub fn defeat_ticks(stage: crate::battle::DefeatStage) -> u32 {
    use crate::battle::DefeatStage::*;
    match stage {
        SceneFade | ExitFade => 16,
        Rescue | RescueExit | Recovered => 8,
        Blackout => 0,
    }
}

/// `HGSSDefeatTimeline.frame`: (scene white, dialogue white, black) at `tick`.
pub fn defeat_fades(stage: crate::battle::DefeatStage, tick: u32) -> (f64, f64, f64) {
    use crate::battle::DefeatStage::*;
    let duration = defeat_ticks(stage);
    let progress = if duration == 0 {
        1.0
    } else {
        f64::from(tick.min(duration)) / f64::from(duration)
    };
    match stage {
        SceneFade => (progress, 0.0, 0.0),
        Blackout => (1.0, 0.0, 0.0),
        ExitFade => (1.0, progress, 0.0),
        Rescue | Recovered => (0.0, 0.0, 1.0 - progress),
        RescueExit => (0.0, 0.0, progress),
    }
}

/// `LocalMoveTimeline`: the original HGSS animation when there is one, otherwise a 6-tick windup and 24 ticks of
/// the generic effect when a move animates, then 18 ticks of HP scrolling from the HP before the page. Ticks run
/// at 30 Hz, one original frame each.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Motion {
    pub player_hp: u32,
    pub opponent_hp: u32,
    /// `fallbackEffects` kind (impact, flame, water, electric, leaf, ice, psychic, wing, recovery), if animated.
    pub effect: Option<&'static str>,
    pub player_acts: bool,
    /// The effect lands on the player's side.
    pub targets_player: bool,
    /// A damaging move lunges its user `sin(progress·π)·12` points toward the target.
    pub lunges: bool,
    /// The animated move's id and `animationVariant`, for its original animation.
    pub move_id: Option<i64>,
    pub variant: i64,
    /// The original animation's length in frames, once it is simulated.
    pub original: Option<u32>,
    /// `initialPlayerSubstitute` and the opponent's: the doll until the animation ends.
    pub substitute: [Option<bool>; 2],
    /// Whether a side is off the field until the animation starts, when the move changes that.
    pub vanished: [Option<bool>; 2],
}

impl Motion {
    pub fn windup(&self) -> u32 {
        if self.effect.is_some() && self.original.is_none() {
            6
        } else {
            0
        }
    }
    pub fn effect_ticks(&self) -> u32 {
        match (self.effect, self.original) {
            (Some(_), Some(frames)) => frames,
            (Some(_), None) => 24,
            _ => 0,
        }
    }
    pub fn duration(&self) -> u32 {
        self.windup() + self.effect_ticks() + 18
    }
    /// HP shown at `tick` for one side, from the start value to the page's.
    pub fn hp(&self, tick: u32, from: u32, to: u32) -> u32 {
        let start = self.windup() + self.effect_ticks();
        let progress = (f64::from(tick.saturating_sub(start)) / 18.0).min(1.0);
        (f64::from(from) + (f64::from(to) - f64::from(from)) * progress) as u32
    }
    /// The effect's 0…1 progress at `tick`, while it plays.
    pub fn effect_progress(&self, tick: u32) -> Option<f64> {
        let (start, len) = (self.windup(), self.effect_ticks());
        (len > 0 && (start..start + len).contains(&tick))
            .then(|| f64::from(tick - start) / f64::from(len))
    }
}

/// `LocalMoveTimeline.plays` and its effect mapping.
fn motion(s: &crate::battle::Step) -> Option<Motion> {
    let (player_hp, opponent_hp) = (s.initial_player_hp?, s.initial_opponent_hp?);
    let animated = s.mv.as_ref().filter(|_| s.plays_move_animation);
    if animated.is_none() && player_hp == s.player.hp && opponent_hp == s.opponent.hp {
        return None;
    }
    let mut targets_player = !s.player_acts;
    let effect = animated.map(|m| {
        if m.damage_class == "status" {
            const HEALS: [&str; 8] = [
                "Recover",
                "Rest",
                "Synthesis",
                "Moonlight",
                "Morning Sun",
                "Soft-Boiled",
                "Milk Drink",
                "Slack Off",
            ];
            if HEALS.contains(&m.name.as_str()) {
                targets_player = s.player_acts;
                return "recovery";
            }
            return "psychic";
        }
        match m.kind.to_lowercase().as_str() {
            "fire" | "dragon" => "flame",
            "water" => "water",
            "electric" => "electric",
            "grass" | "bug" => "leaf",
            "ice" => "ice",
            "psychic" | "ghost" | "dark" | "poison" => "psychic",
            "flying" => "wing",
            _ => "impact",
        }
    });
    let mut vanished = [None; 2];
    if let Some(id) = animated.and_then(|m| m.id) {
        let side = |player: bool| usize::from(!player);
        // Until its animation plays, a charge shows its user and a strike keeps it hidden.
        if [19, 91, 291, 340, 467].contains(&id) {
            vanished[side(s.player_acts)] = Some(s.animation_variant == 1);
        }
        // Teleport and Baton Pass take the user off the field; Whirlwind and Roar the target.
        match id {
            100 | 226 => vanished[side(s.player_acts)] = Some(false),
            18 | 46 => vanished[side(!s.player_acts)] = Some(false),
            _ => {}
        }
    }
    Some(Motion {
        substitute: if animated.is_some() {
            [s.initial_player_substitute, s.initial_opponent_substitute]
        } else {
            [None; 2]
        },
        vanished,
        player_hp: player_hp.max(0) as u32,
        opponent_hp: opponent_hp.max(0) as u32,
        effect,
        player_acts: s.player_acts,
        targets_player,
        lunges: animated.is_some_and(|m| m.damage_class != "status"),
        // C01C/34C64 redirects Secret Power to Needle Arm on the app's fixed grass terrain.
        move_id: animated
            .and_then(|m| m.id)
            .map(|id| if id == 290 { 302 } else { id }),
        variant: s.animation_variant,
        original: None,
    })
}

/// What a command left: the pages to play, then the state to rest on.
pub struct Outcome {
    pub pages: Vec<Page>,
    /// `TrainerGame.message` after the command.
    pub message: String,
    /// The active Pokémon and the wild one while the battle goes on.
    pub battle: Option<(Side, Side)>,
    /// The bag afterwards (a thrown ball is gone).
    pub inventory: crate::items::Inventory,
    /// Every party member in save order with its id, the one in battle, and whether it fainted and must be
    /// replaced (`awaitsPlayerSwitch`).
    pub party: Vec<(String, Side)>,
    pub active: String,
    pub forced: bool,
    /// `playerSwitchTrapped`: the active Pokémon cannot be switched out voluntarily.
    pub trapped: bool,
    /// The save's party afterwards (moves and waiting moves for `MoveLearningPanel`).
    pub members: Vec<PartyPokemon>,
    /// `nicknameOfferPokemon` afterwards: a capture asks about a nickname once the battle is over.
    pub nickname_offer: Option<NicknameOffer>,
}

/// `dex`, then its level evolutions, up to four (`EvolutionSpriteSizing` sizes a picture by them).
pub fn evolution_chain(data: &Data, dex: u32) -> Vec<u32> {
    let mut chain = vec![dex];
    while chain.len() < 4
        && let Some((next, _)) = chain.last().and_then(|&d| data.extra(d)?.evolution)
    {
        chain.push(next);
    }
    chain
}

/// The Pokémon `HGSSNicknameQuestion` asks about.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NicknameOffer {
    pub id: String,
    /// `PokemonDisplayName.name(of:)`.
    pub name: String,
    pub shiny: bool,
    pub gender: crate::battle::fighter::Sex,
    /// The dex number, then its level evolutions (`EvolutionSpriteSizing` sizes the picture by them).
    pub chain: Vec<u32>,
    /// Unown's form (`unown::file_key`).
    pub form: Option<String>,
}

/// `nicknameOfferPokemon`: the caught Pokémon in the party or the box, once no battle is left.
fn nickname_offer(
    t: &Trainer,
    data: &Data,
    language: crate::l10n::Language,
) -> Option<NicknameOffer> {
    let id = t.nickname_offer.as_ref().filter(|_| t.battle.is_none())?;
    offer_for(t, id, data, language)
}

fn offer_for(
    t: &Trainer,
    id: &str,
    data: &Data,
    language: crate::l10n::Language,
) -> Option<NicknameOffer> {
    let f = t.party.iter().chain(t.storage.all()).find(|f| f.id == id)?;
    let chain = evolution_chain(data, data.dex(&f.species)?);
    Some(NicknameOffer {
        id: id.to_owned(),
        name: f
            .nickname
            .clone()
            .unwrap_or_else(|| data.species_display(&f.species, language)),
        shiny: f.shiny,
        gender: f.gender(data),
        chain,
        form: f.unown_form.clone(),
    })
}

/// User decision 2026-12-17: a gauge that fills stands in for FRIENDSHIP_EVENT_WALKING, +1 for every party
/// Pokémon without the 50% roll. `was_full` is the gauge before the credit.
pub fn raise_friendship_if_filled(save: &mut GameSave, was_full: bool) {
    if was_full || !save.encounter.is_full() {
        return;
    }
    let catalog = crate::pokemon::Catalog::load();
    for i in 0..save.party.len() {
        let Some((species, level)) =
            growth(save, i, &save.party[i]).map(|p| (p.species.clone(), p.level))
        else {
            continue;
        };
        if let Some(dex) = catalog.species(&species).map(|s| s.dex) {
            save.party[i].change_friendship(dex, level, (1, 1, 1));
        }
    }
}

/// `settleBattleLevelUps` leaves evolution to the app: each member that reached its level evolves once its scene
/// plays.
fn check_evolutions(save: &mut GameSave, catalog: &crate::pokemon::Catalog) {
    let night = crate::ui::transition::is_night(crate::pokemon::local_hour());
    for i in 0..save.party.len() {
        let Some(pet) = growth(save, i, &save.party[i]).cloned() else {
            continue;
        };
        save.party[i].check_evolution(catalog, &pet.species, pet.level, night);
    }
}

/// `acceptEvolution` (`accept`) or `cancelEvolution` for party member `index`. Returns the species it had and
/// the one it has now; None when nothing waits.
pub fn settle_evolution(
    save: &mut GameSave,
    index: usize,
    accept: bool,
) -> Option<(String, String)> {
    let pet = growth(save, index, save.party.get(index)?)?.clone();
    let target = save.party[index].pending_evolution.clone()?;
    if !accept {
        save.party[index].stop_evolution(pet.level);
        return Some((pet.species.clone(), pet.species));
    }
    let catalog = crate::pokemon::Catalog::load();
    let dex = catalog.species(&target)?.dex;
    // EVO_TRADE_ITEM uses the held item up when the Pokémon evolves (`consumedHeldItem`).
    let source = catalog.species(&pet.species).map(|s| s.dex);
    if let Some(route) = crate::pokemon::HELD_ITEM_TRADE_EVOLUTIONS
        .iter()
        .find(|e| Some(e.0) == source && e.2 == dex)
        && save.party[index].held_item.as_deref() == Some(route.1)
    {
        save.party[index].held_item = None;
    }
    save.party[index].evolve(&catalog, &pet.species, &target, pet.level);
    let grown = if index == 0 {
        save.pet.as_mut()
    } else {
        save.party[index].growth.as_mut()
    };
    if let Some(grown) = grown {
        grown.species = target.clone();
    }
    // The original registers the evolved species (`Pokedex_Capture` in evolution.c).
    if !save.encounter.caught.contains(&dex) {
        save.encounter.caught.push(dex);
    }
    Some((pet.species, target))
}

/// HGSS `MoveRelearner_GetEligibleLevelUpMoves` (macOS `relearnableMoves`): level-up moves at or below the
/// current level, by level, without moves it knows or repeats. App choices: no 20-move cap, and earlier stages'
/// level-up moves count too (2026-12-17; HGSS reads only the current species), the set `legality` accepts.
pub fn relearnable(save: &GameSave, catalog: &crate::pokemon::Catalog, index: usize) -> Vec<u16> {
    let Some(member) = save.party.get(index) else {
        return Vec::new();
    };
    let Some(pet) = growth(save, index, member) else {
        return Vec::new();
    };
    let Some(entry) = catalog.species(&pet.species) else {
        return Vec::new();
    };
    let lineage = crate::link::legality::lineage(entry.dex, u32::MAX, catalog);
    // Current species first so equal levels keep its own learnset order; the sort is stable.
    let mut stages: Vec<_> = catalog
        .species
        .iter()
        .filter(|s| lineage.contains(&s.dex))
        .collect();
    stages.sort_by_key(|s| s.dex != entry.dex);
    let mut learnset: Vec<(u32, u16)> = stages
        .iter()
        .flat_map(|s| s.learnset.iter().copied())
        .collect();
    learnset.sort_by_key(|&(level, _)| level);
    let mut ids = Vec::new();
    for &(level, id) in &learnset {
        if level <= pet.level && !member.moves.iter().any(|m| m.id == id) && !ids.contains(&id) {
            ids.push(id);
        }
    }
    ids
}

/// `relearnMove`: one Heart Scale per remembered move, taken only with the move itself. The move arrives at
/// full PP; four known moves need a forgettable `slot`, fewer take the next one.
pub fn relearn(save: &mut GameSave, index: usize, move_id: u16, slot: usize) -> bool {
    let catalog = crate::pokemon::Catalog::load();
    if save.encounter.battle.is_some()
        || save.inventory.quantity("heartScale") == 0
        || !relearnable(save, &catalog, index).contains(&move_id)
    {
        return false;
    }
    let Some(pp) = catalog.move_by_id(move_id).map(|m| m.pp) else {
        return false;
    };
    let learned = crate::pokemon::MoveSlot {
        id: move_id,
        pp,
        max_pp: pp,
    };
    let member = &mut save.party[index];
    if member.moves.len() < 4 {
        if slot != member.moves.len() {
            return false;
        }
        member.moves.push(learned);
    } else if slot < member.moves.len() && crate::pokemon::can_forget(member.moves[slot].id) {
        member.moves[slot] = learned;
    } else {
        return false;
    }
    if let Some(i) = member.pending_moves.iter().position(|&m| m == move_id) {
        member.pending_moves.remove(i);
        member.processed_moves.push(move_id);
    }
    save.inventory.consume("heartScale", 1)
}

/// `MachineLearningStatus`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum MachineStatus {
    Compatible,
    Incompatible,
    AlreadyKnown,
    Unavailable,
}

/// `MachineLearning.status(item, for:)` for party member `index`.
pub fn machine_status(save: &GameSave, data: &Data, index: usize, move_id: u16) -> MachineStatus {
    let Some(member) = save.party.get(index) else {
        return MachineStatus::Incompatible;
    };
    let dex = growth(save, index, member).and_then(|g| data.dex(&g.species));
    if !dex.is_some_and(|d| data.machines.get(&move_id).is_some_and(|l| l.contains(&d))) {
        return MachineStatus::Incompatible;
    }
    if member.moves.iter().any(|m| m.id == move_id) {
        return MachineStatus::AlreadyKnown;
    }
    if data.rules.contains_key(&i64::from(move_id)) && data.catalog.move_by_id(move_id).is_some() {
        MachineStatus::Compatible
    } else {
        MachineStatus::Unavailable
    }
}

/// `teachMachine`: the TM/HM `item` teaches its move to member `index` in `slot` (a TM is used up, an HM is not).
pub fn teach_machine(save: &mut GameSave, index: usize, item: &str, slot: usize) -> bool {
    let catalog = crate::items::catalog();
    let Some(move_id) = catalog
        .iter()
        .find(|i| i.id == item)
        .and_then(|i| i.machine_move)
    else {
        return false;
    };
    let data = Data::load();
    if save.encounter.battle.is_some()
        || save.inventory.quantity(item) == 0
        || machine_status(save, &data, index, move_id) != MachineStatus::Compatible
    {
        return false;
    }
    let Some(pp) = data.catalog.move_by_id(move_id).map(|m| m.pp) else {
        return false;
    };
    let learned = crate::pokemon::MoveSlot {
        id: move_id,
        pp,
        max_pp: pp,
    };
    let member = &mut save.party[index];
    if member.moves.len() < 4 {
        if slot != member.moves.len() {
            return false;
        }
        member.moves.push(learned);
    } else if slot < member.moves.len() && crate::pokemon::can_forget(member.moves[slot].id) {
        member.moves[slot] = learned;
    } else {
        return false;
    }
    if let Some(i) = member.pending_moves.iter().position(|&m| m == move_id) {
        member.pending_moves.remove(i);
        member.processed_moves.push(move_id);
    }
    item.starts_with("hm") || save.inventory.consume(item, 1)
}

/// `KantoSpecies.stoneEvolutions`: the stone, then source dex → target dex.
pub(crate) const STONE_EVOLUTIONS: [(&str, &[(u32, u32)]); 6] = [
    ("fireStone", &[(37, 38), (58, 59), (133, 136)]),
    ("waterStone", &[(61, 62), (90, 91), (120, 121), (133, 134)]),
    ("thunderStone", &[(25, 26), (133, 135)]),
    ("leafStone", &[(44, 45), (70, 71), (102, 103)]),
    ("moonStone", &[(30, 31), (33, 34), (35, 36), (39, 40)]),
    ("sunStone", &[(44, 182), (191, 192)]),
];

/// `evolutionStoneTarget`: the species `item` turns member `index` into, or None when it is UNABLE!.
pub fn stone_target(save: &GameSave, index: usize, item: &str) -> Option<String> {
    let member = save.party.get(index)?;
    if save.encounter.battle.is_some()
        || save.inventory.quantity(item) == 0
        || member.pending_evolution.is_some()
    {
        return None;
    }
    let catalog = crate::pokemon::Catalog::load();
    let source = catalog.species(&growth(save, index, member)?.species)?.dex;
    let (_, table) = STONE_EVOLUTIONS.iter().find(|(stone, _)| *stone == item)?;
    let (_, target) = table.iter().find(|(from, _)| *from == source)?;
    catalog
        .species
        .iter()
        .find(|s| s.dex == *target)
        .map(|s| s.name.clone())
}

/// `useEvolutionStone`: the member evolves as an accepted evolution would, and the stone is used up.
pub fn use_stone(save: &mut GameSave, index: usize, item: &str) -> bool {
    let Some(target) = stone_target(save, index, item) else {
        return false;
    };
    save.party[index].pending_evolution = Some(target.clone());
    let evolved = settle_evolution(save, index, true).is_some_and(|(_, to)| to == target);
    evolved && save.inventory.consume(item, 1)
}

/// The offer the save still holds (the panel closed before it was answered). Loads the battle data only then.
pub fn pending_nickname_offer(
    save: &GameSave,
    language: crate::l10n::Language,
) -> Option<NicknameOffer> {
    save.encounter.nickname_offer.as_ref()?;
    let data = Data::load();
    nickname_offer(&trainer(save, &data), &data, language)
}

/// The party's 이름 바꾸기 for member `index`: the screen's Pokémon named by its species (`{pokemon}의 이름은?`),
/// and its nickname to start from.
pub fn rename_offer(
    save: &GameSave,
    index: usize,
    language: crate::l10n::Language,
) -> Option<(NicknameOffer, String)> {
    let member = save.party.get(index)?;
    let data = Data::load();
    let mut offer = offer_for(&trainer(save, &data), &member.id, &data, language)?;
    let species = growth(save, index, member)?.species.clone();
    offer.name = data.species_display(&species, language);
    Some((offer, member.nickname.clone().unwrap_or_default()))
}

/// `renamePokemon`: `PokemonNickname.normalized` on the party member or boxed Pokémon `id`, and the offer for it
/// is settled. False when no Pokémon has that id or a battle is on.
pub fn rename(save: &mut GameSave, id: &str, text: &str) -> bool {
    if save.encounter.battle.is_some() {
        return false;
    }
    let catalog = crate::pokemon::Catalog::load();
    let species = save.party.iter().position(|m| m.id == id).map(|i| {
        if i == 0 {
            save.pet.as_ref().map(|p| p.species.clone())
        } else {
            save.party[i].growth.as_ref().map(|g| g.species.clone())
        }
    });
    if let Some(species) = species {
        let Some(member) = save.party.iter_mut().find(|m| m.id == id) else {
            return false;
        };
        member.nickname =
            species.and_then(|s| crate::pokemon::normalized_nickname(text, &catalog, &s));
    } else if let Some(f) = save.encounter.storage.find_mut(id) {
        f.nickname = crate::pokemon::normalized_nickname(text, &catalog, &f.species);
    } else {
        return false;
    }
    if save.encounter.nickname_offer.as_deref() == Some(id) {
        save.encounter.nickname_offer = None;
    }
    true
}

/// `swapPokemon` (HGSS SWITCH) and `chooseActive` (a swap into the first slot): outside battle only. The
/// lead's growth lives in `save.pet`, so it trades places with the member's growth.
pub fn swap_party(save: &mut GameSave, a: usize, b: usize) -> bool {
    if save.encounter.battle.is_some() || a == b || a.max(b) >= save.party.len() {
        return false;
    }
    let (first, other) = (a.min(b), a.max(b));
    if first == 0 {
        let lead = save.pet.take();
        save.pet = save.party[other].growth.take();
        save.party[0].growth = lead;
    }
    save.party.swap(first, other);
    true
}

/// `PokemonTypeName.name(for:)`.
pub fn type_name(id: &str, language: crate::l10n::Language) -> String {
    let korean = match id {
        "normal" => "노말",
        "fire" => "불꽃",
        "water" => "물",
        "grass" => "풀",
        "electric" => "전기",
        "ice" => "얼음",
        "fighting" => "격투",
        "poison" => "독",
        "ground" => "땅",
        "flying" => "비행",
        "psychic" => "에스퍼",
        "bug" => "벌레",
        "rock" => "바위",
        "ghost" => "고스트",
        "dragon" => "드래곤",
        "dark" => "악",
        "steel" => "강철",
        _ => return language.s("타입 —"),
    };
    match language {
        crate::l10n::Language::Korean => korean.to_owned(),
        crate::l10n::Language::English => {
            let mut c = id.chars();
            c.next()
                .map(|f| f.to_uppercase().collect::<String>() + c.as_str())
                .unwrap_or_default()
        }
    }
}

fn side(cx: &crate::battle::Cx, f: &Fighter) -> Side {
    use crate::battle::fighter::{Sex, Status};
    let species = f.battle_species.as_deref().unwrap_or(&f.species);
    Side {
        name: cx.name(f),
        level: f.level.clamp(0, 100) as u32,
        hp: f.hp.max(0) as u32,
        max_hp: f.max_hp().max(1) as u32,
        female: match f.battle_gender.unwrap_or_else(|| f.gender(cx.d)) {
            Sex::Male => Some(false),
            Sex::Female => Some(true),
            Sex::Genderless => None,
        },
        status: f.status.as_ref().map(|s| {
            match s {
                Status::Sleep => "sleep",
                Status::Freeze => "freeze",
                Status::Paralysis => "paralysis",
                Status::Burn => "burn",
                Status::Poison => "poison",
            }
            .to_owned()
        }),
        dex: cx.d.dex(species).unwrap_or(0),
        unown_form: f.unown_form.clone(),
        shiny: f.shiny,
        ball: f.capture_ball.clone(),
        experience: if f.level >= 100 {
            0.0
        } else {
            ((f.experience - f.level * 100) as f64 / 100.0).clamp(0.0, 1.0)
        },
        moves: f
            .moves
            .iter()
            .map(|m| {
                let kind = if m.kind.is_empty() { "normal" } else { &m.kind };
                MoveSlot {
                    name: cx.move_name(m),
                    type_id: kind.to_owned(),
                    type_name: type_name(kind, cx.lang),
                    pp: m.pp.max(0) as u32,
                    max_pp: m.max_pp.max(0) as u32,
                }
            })
            .collect(),
        own_dex: cx.d.dex(&f.species).unwrap_or(0),
        substitute: f.battle_substitute == Some(true),
        vanished: f.battle_vanished == Some(true),
        gone: f.hp <= 0,
    }
}

/// An unchanged save normally means a rejected command. Run has no such failure:
/// it either ends the battle or shows the trainer, trap or ability restriction.
pub fn check_rejection(save: &GameSave, command: &Command) -> bool {
    save.encounter.battle.is_some() && !matches!(command, Command::Run)
}

/// Runs `command` on the save's trainer and writes the result back.
pub fn command(
    save: &mut GameSave,
    language: crate::l10n::Language,
    now: i64,
    seed: u64,
    command: &Command,
) -> Outcome {
    let data = Data::load();
    let cx = crate::battle::Cx {
        d: &data,
        lang: language,
        link: false,
        mirrored: false,
        foe: None,
    };
    let mut t = trainer(save, &data);
    let player = save
        .trainer
        .as_ref()
        .map(|c| c.name.clone())
        .unwrap_or_default();
    let gym_before = gym_id(&t);
    let mut steps = Vec::new();
    let mut record = |s: Step| steps.push(s);
    match command {
        Command::Start => t.start_battle(&cx, seed, &mut record),
        Command::Fight(slot) => t.strike(&cx, *slot, now, &mut record),
        Command::Run => t.run_away(&cx, now),
        Command::Capture(ball) => t.capture(&cx, ball, now, &mut record),
        Command::Switch(id) => t.switch_to(&cx, id, now, &mut record),
        Command::StartGym(badge) => {
            t.start_gym(&cx, *badge, seed, &mut record);
        }
        Command::RematchGym(badge, at) => {
            t.rematch_gym(&cx, *badge, *at, now, seed, &mut record);
        }
        Command::StartSpecialTrainer(trainer, at) => {
            t.start_special_trainer(&cx, *trainer, &player, *at, now, seed, &mut record);
        }
        Command::StartJohtoGym(badge) => {
            t.start_johto_gym(&cx, *badge, &player, seed, &mut record);
        }
        Command::RematchJohtoGym(badge, at) => {
            t.rematch_johto_gym(&cx, *badge, &player, *at, now, seed, &mut record);
        }
        Command::StartJohtoBoss(boss, week_start) => {
            t.start_johto_boss(&cx, *boss, &player, now, *week_start, seed, &mut record);
        }
        Command::Forfeit => t.forfeit_gym(&cx, now, &mut record),
        Command::UseItem { item, target, slot } => {
            t.use_item(&cx, item, Some(target), *slot, now, &mut record)
        }
    }
    store(&t, save);
    check_evolutions(save, &data.catalog);
    // The battle that just ended is gone from `t`: its pages keep the gym they were fought in
    // (`before.battle?.gym?.gymId`).
    let gym = gym_before.or_else(|| gym_id(&t));
    let outcome = view_in(&cx, &t, &steps, gym.as_deref());
    Outcome {
        inventory: save.inventory.clone(),
        members: save.party.clone(),
        nickname_offer: nickname_offer(&t, &data, language),
        ..outcome
    }
}

/// `battle.gym?.gymId`.
fn gym_id(t: &Trainer) -> Option<String> {
    Some(t.battle.as_ref()?.gym.as_ref()?.id())
}

/// The battle screens' pages and sides for `steps` on `t` (also a nearby battle's `viewerGame`).
pub fn view(cx: &crate::battle::Cx, t: &Trainer, steps: &[Step]) -> Outcome {
    view_in(cx, t, steps, gym_id(t).as_deref())
}

/// The pages of `steps`: one per step, one per hit of a multi-hit move, none for a step without a line that plays
/// nothing.
fn pages(cx: &crate::battle::Cx, steps: &[Step], gym: Option<&str>) -> Vec<Page> {
    let mut pages = Vec::new();
    for (index, step) in steps.iter().enumerate() {
        // A queued KO stays visible until its own faint page.
        let falls_later = |f: &Fighter| {
            steps[index + 1..]
                .iter()
                .any(|s| match s.fainted_side_is_player {
                    Some(true) => s.player.id == f.id,
                    Some(false) => s.opponent.id == f.id,
                    None => false,
                })
        };
        if step.hit_steps.is_empty() {
            pages.extend(page(cx, step, gym, &falls_later));
            continue;
        }
        let from = pages.len();
        for hit in &step.hit_steps {
            pages.extend(page(cx, hit, gym, &falls_later));
        }
        let last = pages.len().saturating_sub(1);
        for hit in pages.iter_mut().take(last).skip(from) {
            hit.flows = true;
        }
    }
    pages
}

fn page(
    cx: &crate::battle::Cx,
    s: &Step,
    gym: Option<&str>,
    falls_later: &dyn Fn(&Fighter) -> bool,
) -> Option<Page> {
    use crate::battle::DefeatStage::{ExitFade, Recovered, Rescue, RescueExit, SceneFade};
    let feedback = crate::ui::feedback::Feedback::of(s);
    let motion = motion(s);
    // HGSS animates the gauge only for the Pokémon on the field (`Task_GetExp`).
    let experience = s
        .experience
        .filter(|_| {
            s.experience_recipient
                .as_ref()
                .is_none_or(|r| r.id == s.player.id)
        })
        .map(|e| (e.initial_experience, e.final_experience));
    let plays = feedback.is_some() || motion.is_some() || experience.is_some();
    if s.message.is_empty() && !plays {
        return None;
    }
    let (mut player, mut opponent) = (side(cx, &s.player), side(cx, &s.opponent));
    player.gone &= !falls_later(&s.player);
    opponent.gone &= !falls_later(&s.opponent);
    opponent.gone |= s.opponent_captured;
    Some(Page {
        learning: s.learning_move.and_then(|id| {
            let recipient = s.experience_recipient.as_ref()?;
            Some((recipient.id.clone(), u16::try_from(id).ok()?))
        }),
        level_up: s.level_up,
        level_up_of: s
            .level_up
            .and(s.experience_recipient.as_ref())
            .map(|r| r.id.clone()),
        defeat: matches!(s.defeat_stage, Some(Rescue | RescueExit | Recovered)),
        // `LocalDefeatStage.advancesAutomatically`: a fade needs no reading.
        flows: s.message.is_empty()
            || feedback.as_ref().is_some_and(|f| f.flows())
            || matches!(s.defeat_stage, Some(SceneFade | ExitFade | RescueExit)),
        motion,
        stage: s.defeat_stage,
        experience,
        trainer: s.trainer_appearance.zip(gym.map(str::to_owned)),
        feedback,
        ..Page::new(s.message.clone(), player, opponent)
    })
}

fn view_in(cx: &crate::battle::Cx, t: &Trainer, steps: &[Step], gym: Option<&str>) -> Outcome {
    let passing = |pending: Option<&String>| pending.is_some_and(|p| p == "baton-pass");
    Outcome {
        pages: pages(cx, steps, gym),
        message: t.message.clone(),
        inventory: Default::default(),
        members: Vec::new(),
        nickname_offer: None,
        party: t
            .party
            .iter()
            .map(|f| (f.id.clone(), side(cx, f)))
            .collect(),
        active: t.active.clone(),
        forced: t
            .battle
            .as_ref()
            .is_some_and(|b| b.pending_player_switch.is_some()),
        trapped: t.player_switch_trapped(cx),
        // subscript_0114_BatonPass takes the passer off the field before the party list opens.
        battle: t.battle.as_ref().and_then(|b| {
            let (mut player, mut opponent) = (side(cx, t.active()?), side(cx, &b.wild));
            player.gone |= passing(b.pending_player_switch.as_ref());
            opponent.gone |= passing(b.pending_opponent_switch.as_ref());
            Some((player, opponent))
        }),
    }
}

impl Encounter {
    /// The encounter part of `applyTokens`: every 100 tokens is a credit for the gauge. A waiting wild Pokémon
    /// empties it. Returns whether the gauge moved.
    /// `lure` is the lead's `encounter_lure`.
    pub fn credit_tokens(&mut self, tokens: u64, lure: (i64, i64)) -> bool {
        let total = self.token_remainder + tokens;
        self.token_remainder = total % 100;
        if self.pending.is_some() {
            (self.xp, self.remainder) = (0, 0);
            return false;
        }
        let gained = (total / 100).min(ENCOUNTER_CREDITS as u64 * 2) as i64;
        if gained == 0 {
            return false;
        }
        let gained = gained * UNITS_PER_CREDIT * lure.0 / lure.1;
        let units = (ENCOUNTER_CREDITS * UNITS_PER_CREDIT).min(self.units() + gained);
        self.advance(units, false)
    }

    /// Whether the gauge holds every credit an encounter needs.
    pub fn is_full(&self) -> bool {
        self.xp >= ENCOUNTER_CREDITS
    }

    /// `centerHealProgress`: 0…1, full before the first heal.
    pub fn center_heal_progress(&self, now: i64) -> f64 {
        let Some(last) = self.last_free_rest_at else {
            return 1.0;
        };
        let time = (now - last) as f64 / CENTER_HEAL_SECONDS as f64;
        let tokens = self.center_heal_tokens.unwrap_or(0) as f64 / CENTER_HEAL_TOKENS as f64;
        time.max(tokens).clamp(0.0, 1.0)
    }

    /// `countCenterHealTokens` for newly observed tokens; returns whether the count moved.
    /// `countEggTokens`: newly observed tokens bring the Lounge egg closer to hatching; whether it moved.
    pub fn credit_egg(&mut self, tokens: u64) -> bool {
        self.egg
            .as_mut()
            .is_some_and(|egg| tokens > 0 && egg.credit(tokens))
    }

    pub fn credit_heal(&mut self, tokens: u64) -> bool {
        if self.last_free_rest_at.is_none() || tokens == 0 {
            return false;
        }
        let before = self.center_heal_tokens;
        let counted = before.unwrap_or(0) + tokens.min(CENTER_HEAL_TOKENS);
        self.center_heal_tokens = Some(counted.min(CENTER_HEAL_TOKENS));
        before != self.center_heal_tokens
    }

    fn units(&self) -> i64 {
        self.xp * UNITS_PER_CREDIT + self.remainder
    }

    /// `localEncounterGaugeUnits`.
    pub fn gauge_units(&self) -> i64 {
        self.units()
    }

    /// `advanceLocalEncounterGauge`: moves the gauge to `units`, counting the desktop's share; whether it moved.
    fn advance(&mut self, units: i64, from_desktop: bool) -> bool {
        let before = self.units();
        let desktop = if before == 0 {
            Some(0)
        } else {
            self.desktop_units
        };
        (self.xp, self.remainder) = (units / UNITS_PER_CREDIT, units % UNITS_PER_CREDIT);
        self.desktop_units = desktop.map(|d| d + if from_desktop { units - before } else { 0 });
        before != units
    }

    /// `applyDesktopEncounterActivity`: 1…30 seconds of a supported desktop app in use advance the gauge so
    /// that 300 seconds fill it (`desktopEncounterDuration`). A waiting wild Pokémon empties it instead.
    pub fn credit_desktop(&mut self, seconds: u32, lure: (i64, i64)) -> bool {
        if !(1..=30).contains(&seconds) {
            return false;
        }
        if self.pending.is_some() {
            (self.xp, self.remainder) = (0, 0);
            return false;
        }
        let gained = i64::from(seconds) * ENCOUNTER_CREDITS * UNITS_PER_CREDIT * lure.0
            / (DESKTOP_ENCOUNTER_SECONDS * lure.1);
        let units = (ENCOUNTER_CREDITS * UNITS_PER_CREDIT).min(self.units() + gained);
        self.advance(units, true)
    }

    /// `encounterProgress`: 0…1 toward the next encounter, held back by the cooldown.
    pub fn progress(&self, now: i64) -> f64 {
        if self.pending.is_some() {
            return 1.0;
        }
        let gauge = (self.units() as f64 / (ENCOUNTER_CREDITS * UNITS_PER_CREDIT) as f64).min(1.0);
        let cooldown = self.last_resolved_at.map_or(1.0, |t| {
            ((now - t).max(0) as f64 / ENCOUNTER_COOLDOWN_SECONDS as f64).min(1.0)
        });
        gauge.min(cooldown)
    }

    /// Seconds until the cooldown lets a full gauge bring a wild Pokémon, while that is all it waits for: macOS makes
    /// the encounter on the activity tick the shown progress reaches 100%, not on the next token.
    pub fn cooldown_left(&self, now: i64) -> Option<i64> {
        if self.xp < ENCOUNTER_CREDITS || self.pending.is_some() {
            return None;
        }
        let left = ENCOUNTER_COOLDOWN_SECONDS - (now - self.last_resolved_at?);
        (left > 0).then_some(left)
    }

    /// Whether `createLocalEncounter` could make a wild Pokémon now, without loading the battle data.
    pub fn ready(&self, now: i64) -> bool {
        self.xp >= ENCOUNTER_CREDITS
            && self.pending.is_none()
            && self
                .last_resolved_at
                .is_none_or(|t| now - t >= ENCOUNTER_COOLDOWN_SECONDS)
    }
}

/// How the lead's ability moves the gauge, as (times, over): Illuminate doubles it, Stench halves it.
pub fn encounter_lure(catalog: &crate::pokemon::Catalog, species: &str, slot: u8) -> (i64, i64) {
    let ability = catalog
        .species(species)
        .and_then(|s| s.abilities.iter().find(|a| a.0 == slot))
        .and_then(|a| catalog.abilities.iter().find(|x| x.id == a.1));
    match ability.map(|a| a.identifier.as_str()) {
        Some("illuminate") => (2, 1),
        Some("stench") => (1, 2),
        _ => (1, 1),
    }
}

/// `createLocalEncounter` on the save: a wild Pokémon comes out when the gauge is full.
pub fn create_encounter(
    save: &mut GameSave,
    language: crate::l10n::Language,
    now: i64,
    seed: u64,
) -> bool {
    if !save.encounter.ready(now) {
        return false;
    }
    let data = Data::load();
    let mut t = trainer(save, &data);
    let made = t.create_encounter(
        &crate::battle::Cx {
            d: &data,
            lang: language,
            link: false,
            mirrored: false,
            foe: None,
        },
        now,
        seed,
    );
    if made {
        store(&t, save);
    }
    made
}

/// The member's growth: the lead's is the save's `pet`.
fn growth<'a>(save: &'a GameSave, index: usize, member: &'a PartyPokemon) -> Option<&'a Pet> {
    if index == 0 {
        save.pet.as_ref()
    } else {
        member.growth.as_ref()
    }
}

/// The save as a `battle::Trainer`.
pub fn trainer(save: &GameSave, data: &Data) -> Trainer {
    let party = save
        .party
        .iter()
        .enumerate()
        .filter_map(|(i, member)| {
            let pet = growth(save, i, member)?;
            let mut f = Fighter::from_party(data, member, pet);
            f.shiny = member.shiny;
            f.capture_ball = member.capture_ball.clone();
            f.unown_form = member.unown_form.clone();
            f.effort_values = member.effort_values;
            Some(f)
        })
        .collect();
    let mut trainer = Trainer::new(party);
    let e = &save.encounter;
    trainer.money = i64::from(save.money);
    trainer.inventory = save.inventory.clone();
    trainer.storage = e.storage.clone();
    trainer.migrate_boxed(e.boxed.clone());
    trainer.pending = e.pending.clone();
    trainer.caught = e.caught.clone();
    trainer.wild_caught_unique = e.wild_caught_unique.clone();
    trainer.roaming_legends = e.roaming_legends.clone();
    trainer.recent_wild_species = e.recent_wild_species.clone();
    trainer.met_special_trainers = e.met_special_trainers.clone();
    trainer.defeated_special_trainers = e.defeated_special_trainers.clone();
    trainer.earned_johto_badges = e.earned_johto_badges.clone();
    trainer.rematch_wins = e.rematch_wins.clone();
    trainer.league_wins = e.league_wins;
    trainer.red_returned = e.red_returned;
    trainer.last_silver_battle_at = e.last_silver_battle_at;
    trainer.boss_trainer_items = e.boss_trainer_items.clone();
    trainer.unown_forms = e.unown_forms.clone();
    trainer.egg = e.egg.clone();
    trainer.badges = e.badges;
    trainer.encounter_xp = e.xp;
    trainer.encounter_remainder = e.remainder;
    trainer.last_resolved_at = e.last_resolved_at;
    trainer.battle = e.battle.clone();
    trainer.nickname_offer = e.nickname_offer.clone();
    trainer.badge_dates = e.badge_dates.clone();
    trainer.received_exp_share = e.received_exp_share;
    trainer.pending_trainer = e.pending_trainer.clone();
    trainer.wild_since_trainer = e.wild_since_trainer.max(0);
    if let Some(id) = e
        .active
        .as_ref()
        .filter(|id| trainer.party.iter().any(|p| &p.id == *id))
    {
        trainer.active = id.clone();
    }
    trainer
}

/// A fighter new to the party (a capture) as a save member.
fn member(f: &Fighter) -> PartyPokemon {
    let stats = f.stats.as_ref();
    PartyPokemon {
        id: f.id.clone(),
        ivs: stats.map_or([0; 6], |s| s.ivs.map(|v| v.clamp(0, 31) as u32)),
        nature: stats.map(|s| s.nature.clone()).unwrap_or_default(),
        ability_slot: f.ability.as_ref().map_or(0, |a| a.slot.clamp(0, 255) as u8),
        ..PartyPokemon::default()
    }
}

/// A fighter as a save member and its growth: `existing` keeps what only the save holds.
fn member_of(existing: Option<&PartyPokemon>, f: &Fighter) -> (PartyPokemon, Pet) {
    let mut m = existing.cloned().unwrap_or_else(|| member(f));
    let mut pet = Pet {
        species: f.species.clone(),
        level: 0,
        experience: 0,
        remaining_tokens: 0,
    };
    f.write_back(&mut m, &mut pet);
    m.nickname = f.nickname.clone();
    m.pending_evolution = f.pending_evolution.clone();
    m.evolution_stopped_at = f.evolution_stopped_at;
    m.shiny = f.shiny;
    m.capture_ball = f.capture_ball.clone();
    m.unown_form = f.unown_form.clone();
    m.effort_values = f.effort_values;
    (m, pet)
}

/// Writes `trainer` back into the save after a battle command. The party follows the trainer's order; the
/// lead's growth stays in `pet` and keeps its token remainder.
pub fn store(trainer: &Trainer, save: &mut GameSave) {
    let remaining_tokens = save.pet.as_ref().map_or(0, |p| p.remaining_tokens);
    let mut party = Vec::with_capacity(trainer.party.len());
    for (i, f) in trainer.party.iter().enumerate() {
        let (mut m, mut pet) = member_of(save.party.iter().find(|m| m.id == f.id), f);
        if i == 0 {
            pet.remaining_tokens = remaining_tokens;
            save.pet = Some(pet);
            m.growth = None;
        } else {
            m.growth = Some(pet);
        }
        party.push(m);
    }
    save.party = party;
    save.money = trainer.money.clamp(0, i64::from(u32::MAX)) as u32;
    save.inventory = trainer.inventory.clone();
    let e = &mut save.encounter;
    e.boxed = Vec::new();
    e.storage = trainer.storage.clone();
    e.pending = trainer.pending.clone();
    e.caught = trainer.caught.clone();
    e.wild_caught_unique = trainer.wild_caught_unique.clone();
    e.roaming_legends = trainer.roaming_legends.clone();
    e.recent_wild_species = trainer.recent_wild_species.clone();
    e.met_special_trainers = trainer.met_special_trainers.clone();
    e.defeated_special_trainers = trainer.defeated_special_trainers.clone();
    e.earned_johto_badges = trainer.earned_johto_badges.clone();
    e.rematch_wins = trainer.rematch_wins.clone();
    e.league_wins = trainer.league_wins;
    e.red_returned = trainer.red_returned;
    e.last_silver_battle_at = trainer.last_silver_battle_at;
    e.boss_trainer_items = trainer.boss_trainer_items.clone();
    e.unown_forms = trainer.unown_forms.clone();
    e.egg = trainer.egg.clone();
    e.badges = trainer.badges;
    e.xp = trainer.encounter_xp;
    e.remainder = trainer.encounter_remainder;
    e.last_resolved_at = trainer.last_resolved_at;
    e.battle = trainer.battle.clone();
    e.nickname_offer = trainer.nickname_offer.clone();
    e.badge_dates = trainer.badge_dates.clone();
    e.received_exp_share = trainer.received_exp_share;
    e.pending_trainer = trainer.pending_trainer.clone();
    e.wild_since_trainer = trainer.wild_since_trainer;
    e.active = (trainer.party.first().map(|p| &p.id) != Some(&trainer.active))
        .then(|| trainer.active.clone());
}

/// `gymBadgeTier`: how many badges the save has earned.
/// `localForfeitMoneyLoss`: what forfeiting the gym battle in progress would cost, or None outside one.
pub fn forfeit_loss(save: &GameSave) -> Option<i64> {
    save.encounter.battle.as_ref()?.gym.as_ref()?;
    trainer(save, &Data::load()).forfeit_loss()
}

pub fn gym_tier(save: &GameSave) -> u32 {
    save.encounter.badges.clamp(0, 8) as u32
}

/// `.startGym(badge)` without the entry pages; `command(.., &Command::StartGym(badge))` returns them.
pub fn start_gym(save: &mut GameSave, badge: crate::battle::gym::GymBadge) -> bool {
    let seed = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos() as u64);
    let data = Data::load();
    let cx = crate::battle::Cx {
        d: &data,
        lang: crate::l10n::Language::Korean,
        link: false,
        mirrored: false,
        foe: None,
    };
    let mut t = trainer(save, &data);
    let started = t.start_gym(&cx, badge, seed, &mut |_| {});
    if started {
        store(&t, save);
    }
    started
}

/// The PC's view of the save: the party and every box, each boxed Pokémon as it would come out (rested).
pub fn pc_snapshot(
    save: &GameSave,
    now: i64,
    language: crate::l10n::Language,
) -> crate::ui::pc::Snapshot {
    let catalog = crate::pokemon::Catalog::load();
    let items = crate::items::catalog();
    let data = Data::load();
    let t = trainer(save, &data);
    let mon = |member: &PartyPokemon, pet: &Pet| {
        let d = crate::ui::summary::Data::new(
            &catalog,
            &pet.species,
            pet.level,
            pet.experience,
            member,
            language,
        );
        let item = member.held_item.as_ref().map(|id| {
            items
                .iter()
                .find(|i| &i.id == id)
                .map_or(id.clone(), |i| i.name(language).to_owned())
        });
        crate::ui::pc::Mon {
            id: member.id.clone(),
            dex: d.dex,
            form: d.form.clone(),
            name: d.name.clone(),
            species_name: d.species_name.clone(),
            gender: d.gender,
            types: d.types.clone(),
            level: d.level,
            nature: d.nature.clone(),
            ability: d.ability.clone(),
            item,
            moves: d.moves.iter().map(|r| r.name.clone()).collect(),
            fainted: member.hp == 0,
            shiny: member.shiny,
            holds_exp_share: member.held_item.as_deref() == Some("exp-share"),
        }
    };
    let party = save
        .party
        .iter()
        .enumerate()
        .filter_map(|(i, m)| Some(mon(m, growth(save, i, m)?)))
        .collect();
    let boxes = t
        .storage
        .boxes
        .iter()
        .map(|b| {
            b.slots
                .iter()
                .map(|slot| {
                    let rested = t.storage.rested(slot.as_ref()?, now);
                    let (member, pet) = member_of(None, &rested);
                    Some(mon(&member, &pet))
                })
                .collect()
        })
        .collect();
    let count = t.storage.boxes.len();
    crate::ui::pc::Snapshot {
        egg: save.encounter.egg.is_some(),
        party,
        boxes,
        names: (0..count).map(|i| t.storage.name(i, language)).collect(),
        wallpapers: (0..count).map(|i| t.storage.wallpaper(i)).collect(),
        current: t.storage.current_box,
        custom_names: t
            .storage
            .boxes
            .iter()
            .map(|b| b.name.clone().unwrap_or_default())
            .collect(),
    }
}

/// `apply`: one storage change on the save, or the refusal line. True in `Ok` when the lead changed.
pub fn pc_apply(
    save: &mut GameSave,
    op: &crate::ui::pc::Op,
    now: i64,
    language: crate::l10n::Language,
) -> Result<bool, String> {
    use crate::ui::pc::Op;
    let data = Data::load();
    let mut t = trainer(save, &data);
    let lead = t.party.first().map(|f| f.id.clone());
    let refusal = match op {
        Op::Move(from, to) => t.move_pokemon(*from, *to, now),
        Op::Withdraw(b, s) => t.withdraw(*b, *s, now),
        Op::Deposit(i, b) => t.deposit(*i, *b, now),
        Op::Release(at) => t.release(*at),
        Op::SelectBox(b) => {
            t.select_box(*b);
            None
        }
        Op::RenameBox(b, name) => t.rename_box(*b, name, language),
        Op::Wallpaper(b, w) => t.set_wallpaper(*b, *w),
    };
    if let Some(r) = refusal {
        return Err(r.message(language));
    }
    store(&t, save);
    Ok(t.party.first().map(|f| f.id.clone()) != lead)
}

/// 이름 바꾸기 from the PC: the naming offer for a party or boxed Pokémon by id, and its nickname.
pub fn rename_offer_by_id(
    save: &GameSave,
    id: &str,
    language: crate::l10n::Language,
) -> Option<(NicknameOffer, String)> {
    let data = Data::load();
    let t = trainer(save, &data);
    let f = t.party.iter().chain(t.storage.all()).find(|f| f.id == id)?;
    let nickname = f.nickname.clone().unwrap_or_default();
    let offer = offer_for(&t, id, &data, language)?;
    Some((offer, nickname))
}

fn is_zero(value: &i64) -> bool {
    *value == 0
}

/// `eggOffer`: what the Lounge egg keeper says now.
pub fn egg_offer(save: &GameSave) -> crate::battle::egg::Offer {
    trainer(save, &Data::load()).egg_offer()
}

/// `receiveEgg`: the keeper's egg joins the party's last slot; false when it could not (saved nothing).
pub fn receive_egg(save: &mut GameSave, seed: u64, now: i64) -> bool {
    let data = Data::load();
    let mut t = trainer(save, &data);
    if !t.receive_egg(seed, now) {
        return false;
    }
    store(&t, save);
    true
}

/// The Egg Watch line of the egg in the party (`HGSSEggSummaryView`'s memo).
pub fn egg_watch(save: &GameSave, language: crate::l10n::Language) -> Option<String> {
    Some(save.encounter.egg.as_ref()?.watch().line(language))
}

/// `hatchEgg`: the ready egg becomes a Lv. 1 baby at the end of the party, with the nickname question pending.
/// Returns the baby's id and its name as the scene shows it, with its dex and shininess for the picture.
pub fn hatch_egg(
    save: &mut GameSave,
    seed: u64,
    language: crate::l10n::Language,
) -> Option<(String, String, u32, bool)> {
    let data = Data::load();
    let mut t = trainer(save, &data);
    let cx = crate::battle::Cx {
        d: &data,
        lang: language,
        link: false,
        mirrored: false,
        foe: None,
    };
    let baby = t.hatch_egg(&cx, seed)?;
    store(&t, save);
    let dex = data.dex(&baby.species)?;
    Some((baby.id.clone(), baby.name(&data, language), dex, baby.shiny))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_exp_rail_fills_level_by_level() {
        // Lv.5 at 80 % to Lv.6 at 20 %: 36 ticks to the end of Lv.5, a full rail for 12, then 36 more.
        assert_eq!(experience_ticks(580, 620), 36 + 12 + 36);
        assert_eq!(experience_at(580, 620, 0), (0.8, 0));
        assert_eq!(
            experience_at(580, 620, 40),
            (1.0, 0),
            "the full rail holds before the level counts"
        );
        assert_eq!(experience_at(580, 620, 48), (0.0, 1));
        assert_eq!(experience_at(580, 620, u32::MAX), (0.2, 1));
    }

    #[test]
    fn steps_become_pages_that_know_who_is_still_on_the_field() {
        use crate::battle::Transition;
        let data = Data::load();
        let cx = crate::battle::Cx {
            d: &data,
            lang: crate::l10n::Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        let fighter = |name: &str| Fighter::new(&data, name, 5, name.into());
        let (player, mut foe) = (fighter("Charmander"), fighter("Pidgey"));
        let start = foe.hp;
        let mut hits = Step::new(&player, &foe, "hits");
        for left in [start / 2, 0] {
            let before = foe.hp;
            foe.hp = left;
            hits.hit_steps
                .push(Step::new(&player, &foe, "hit").hp(Some(player.hp), Some(before)));
        }
        hits.opponent = foe.clone();
        let line = Step::new(&player, &foe, "twice");
        let mut faint = Step::new(&player, &foe, "faints");
        faint.fainted_side_is_player = Some(false);
        let after = Step::new(&player, &foe, "won");
        let mut exit = Step::new(&player, &foe, "");
        exit.transition = Some(Transition::ForcedExit(true));
        let silent = Step::new(&player, &foe, "");
        let steps = [hits, line, faint, after, exit, silent];
        let pages = pages(&cx, &steps, None);
        let shown: Vec<_> = pages
            .iter()
            .map(|p| (p.message.as_str(), p.flows, p.opponent.gone))
            .collect();
        assert_eq!(
            shown,
            [
                ("hit", true, false),
                ("hit", false, false),
                ("twice", false, false),
                // Its own page moves it off; from then on it stays away.
                ("faints", false, true),
                ("won", false, true),
                ("", true, true),
            ]
        );
    }

    #[test]
    fn a_move_page_scrolls_hp_after_its_effect() {
        let m = Motion {
            player_hp: 20,
            opponent_hp: 30,
            effect: Some("impact"),
            player_acts: true,
            targets_player: false,
            lunges: true,
            move_id: Some(33),
            variant: 0,
            original: None,
            ..Default::default()
        };
        // `LocalMoveTimeline`: 6 windup + 24 effect + 18 HP ticks.
        assert_eq!(m.duration(), 48);
        assert_eq!(m.hp(29, 30, 12), 30, "HP holds through the effect");
        assert_eq!(m.hp(39, 30, 12), 21, "halfway through the scroll");
        assert_eq!(m.hp(48, 30, 12), 12);
        assert_eq!(m.effect_progress(5), None);
        assert_eq!(m.effect_progress(18), Some(0.5));
        let plain = Motion { effect: None, ..m };
        assert_eq!(plain.duration(), 18, "an HP change alone only scrolls");
        let original = Motion {
            original: Some(51),
            ..m
        };
        assert_eq!(
            original.duration(),
            51 + 18,
            "the original animation has no windup"
        );
        assert_eq!(original.effect_progress(0), Some(0.0));
    }

    /// A party with one hurt Charmander, healed once at `START` (`CenterHealTests.game`).
    const START: i64 = 1_000_000;
    fn healed_once() -> GameSave {
        let data = Data::load();
        let mut lead = PartyPokemon::new(
            &data.catalog,
            "Charmander",
            5,
            "00000000-0000-0000-0000-0000000000FF".into(),
            8,
        )
        .unwrap();
        lead.hp = 1;
        let mut save = GameSave {
            pet: Some(Pet::starter("Charmander")),
            party: vec![lead],
            ..GameSave::default()
        };
        assert_eq!(heal_at_center(&mut save, START), CenterHeal::Healed);
        save.party[0].hp = 1;
        save
    }

    #[test]
    fn the_red_reward_offers_the_other_case_once() {
        let mut save = healed_once();
        save.encounter.starter_region = Some("kanto".into());
        assert_eq!(pending_red_reward(&save), None);
        save.encounter.defeated_special_trainers = vec!["green".into(), "red".into()];
        assert_eq!(pending_red_reward(&save), Some("johto"));
        assert_eq!(
            claim_red_reward(&mut save, "Charmander", 1, START),
            RedRewardClaim::Refused
        );
        assert_eq!(
            claim_red_reward(&mut save, "Totodile", 1, START),
            RedRewardClaim::Party(1)
        );
        assert_eq!(save.party.len(), 2);
        assert!(save.encounter.caught.contains(&158));
        assert_eq!(pending_red_reward(&save), None);
        // A save from before the Johto cases started in Kanto.
        save.encounter.starter_region = None;
        save.encounter.received_red_reward = false;
        assert_eq!(pending_red_reward(&save), Some("johto"));
    }

    fn percent(save: &GameSave, after: i64) -> i64 {
        (save.encounter.center_heal_progress(START + after) * 100.0).floor() as i64
    }

    /// `theFirstVisitIsFullAndFree`.
    #[test]
    fn the_first_center_visit_is_full_and_free() {
        let mut save = healed_once();
        save.encounter.last_free_rest_at = None;
        save.party[0].hp = 0;
        save.party[0].status = Some("poison".into());
        save.party[0].moves[0].pp = 0;
        let money = save.money;
        assert_eq!(save.encounter.center_heal_progress(START), 1.0);
        assert_eq!(heal_at_center(&mut save, START), CenterHeal::Healed);
        let m = &save.party[0];
        assert!(m.hp > 1 && m.status.is_none() && m.moves[0].pp == m.moves[0].max_pp);
        assert_eq!(save.money, money);
        assert_eq!(save.encounter.center_heal_progress(START), 0.0);
    }

    /// `timeAloneFillsTheGauge`, `tokensAloneFillTheGauge`, `halfTimeAndHalfTokensShowHalfNotFull`.
    #[test]
    fn time_or_tokens_fill_the_center_gauge() {
        let mut save = healed_once();
        assert_eq!(percent(&save, 28_799), 99);
        assert_eq!(
            heal_at_center(&mut save, START + 28_799),
            CenterHeal::NotReady
        );
        assert_eq!(
            heal_at_center(&mut save, START + 28_801),
            CenterHeal::Healed
        );
        let mut save = healed_once();
        save.encounter.credit_heal(1_499_999);
        assert_eq!(percent(&save, 0), 99);
        save.encounter.credit_heal(1);
        assert_eq!(percent(&save, 0), 100);
        let mut save = healed_once();
        save.encounter.credit_heal(750_000);
        assert_eq!(percent(&save, 14_400), 50);
        save.encounter.credit_heal(450_000);
        assert_eq!(percent(&save, 6 * 3_600), 80);
    }

    /// `aHealthyPartyKeepsTheGauge`, and no heal during a battle.
    #[test]
    fn a_healthy_party_keeps_the_center_gauge() {
        let mut save = healed_once();
        let catalog = crate::pokemon::Catalog::load();
        save.party[0].hp = save.party[0].stats(&catalog, "Charmander", 5).unwrap()[0];
        let later = START + CENTER_HEAL_SECONDS;
        assert_eq!(heal_at_center(&mut save, later), CenterHeal::AlreadyHealthy);
        assert_eq!(save.encounter.last_free_rest_at, Some(START));
        save.party[0].hp = 1;
        let saved: GameSave = serde_json::from_str(&serde_json::to_string(&save).unwrap()).unwrap();
        assert_eq!(saved.encounter.last_free_rest_at, Some(START));
        assert_eq!(heal_at_center(&mut save, later), CenterHeal::Healed);
    }

    fn vending_fixture(money: u32, stock: &[(&str, u8)]) -> GameSave {
        let mut save = GameSave {
            money,
            ..GameSave::default()
        };
        save.inventory = crate::items::Inventory::default();
        for (item, _) in DRINKS {
            let held = save.inventory.quantity(item);
            assert_eq!(held, 0, "{item}");
        }
        for &(item, count) in stock {
            save.inventory.add(item, count);
        }
        save
    }

    /// `aCanDropsForItsPriceAndTheBonusAddsOneMore`.
    #[test]
    fn a_can_drops_for_its_price_and_the_bonus_adds_one_more() {
        for (item, price) in DRINKS {
            let mut save = vending_fixture(1_000, &[]);
            assert_eq!(vend(&mut save, item, false), Some(Vending::Dropped(None)));
            assert_eq!(
                (save.money, save.inventory.quantity(item)),
                (1_000 - price, 1)
            );
            assert_eq!(
                vend(&mut save, item, true),
                Some(Vending::Dropped(Some(true)))
            );
            assert_eq!(
                (save.money, save.inventory.quantity(item)),
                (1_000 - 2 * price, 3)
            );
        }
    }

    /// `notEnoughMoneyIsCheckedBeforeTheBag` and `aBonusWithNoRoomLeavesTheBoughtCan`.
    #[test]
    fn money_then_room_then_the_bonus_s_own_room() {
        let mut poor = vending_fixture(199, &[("freshWater", 99)]);
        assert_eq!(
            vend(&mut poor, "freshWater", true),
            Some(Vending::NotEnoughMoney)
        );
        assert_eq!(
            (poor.money, poor.inventory.quantity("freshWater")),
            (199, 99)
        );
        let mut full = vending_fixture(1_000, &[("freshWater", 99)]);
        assert_eq!(vend(&mut full, "freshWater", true), Some(Vending::BagFull));
        assert_eq!(full.money, 1_000);
        let mut almost = vending_fixture(1_000, &[("sodaPop", 98)]);
        assert_eq!(
            vend(&mut almost, "sodaPop", true),
            Some(Vending::Dropped(Some(false)))
        );
        assert_eq!(
            (almost.money, almost.inventory.quantity("sodaPop")),
            (700, 99)
        );
        assert_eq!(vend(&mut almost, "potion", false), None);
    }

    #[test]
    fn medicine_in_battle_heals_and_takes_the_item() {
        let data = Data::load();
        let id = "00000000-0000-0000-0000-0000000000FF";
        let mut lead = PartyPokemon::new(&data.catalog, "Charmander", 5, id.into(), 8).unwrap();
        lead.hp = 3;
        let mut save = GameSave {
            pet: Some(Pet::starter("Charmander")),
            party: vec![lead],
            ..GameSave::default()
        };
        save.inventory.add("potion", 1);
        let potions = save.inventory.quantity("potion");
        save.encounter.xp = ENCOUNTER_CREDITS;
        let ko = crate::l10n::Language::Korean;
        assert!(create_encounter(&mut save, ko, 1_000, 7));
        command(&mut save, ko, 1_001, 3, &Command::Start);
        let used = command(
            &mut save,
            ko,
            1_002,
            4,
            &Command::UseItem {
                item: "potion".into(),
                target: id.into(),
                slot: None,
            },
        );
        assert!(!used.pages.is_empty());
        assert_eq!(save.inventory.quantity("potion"), potions - 1);
        let (_, side) = &used.party[0];
        // A potion restores 20; the wild Pokémon may hit back once.
        assert!(side.hp > 3 || used.battle.is_none(), "hp {}", side.hp);
    }

    #[test]
    fn trainer_run_is_never_a_blocked_command() {
        let mut save = GameSave {
            pet: Some(Pet::starter("Bulbasaur")),
            party: vec![
                PartyPokemon::new(&Data::load().catalog, "Bulbasaur", 5, "test".into(), 1).unwrap(),
            ],
            ..GameSave::default()
        };
        assert!(start_gym(&mut save, crate::battle::gym::GymBadge::ALL[0]));
        for _ in 0..2 {
            assert!(!check_rejection(&save, &Command::Run));
            let result = command(
                &mut save,
                crate::l10n::Language::Korean,
                1,
                1,
                &Command::Run,
            );
            assert!(result.battle.is_some());
            assert!(check_rejection(&save, &Command::Fight(0)));
        }
    }

    #[test]
    fn a_wild_battle_runs_from_the_save() {
        let data = Data::load();
        let mut save = GameSave {
            pet: Some(Pet::starter("Charmander")),
            party: vec![
                PartyPokemon::new(
                    &data.catalog,
                    "Charmander",
                    5,
                    "00000000-0000-0000-0000-0000000000FF".into(),
                    8,
                )
                .unwrap(),
            ],
            ..GameSave::default()
        };
        save.encounter.xp = ENCOUNTER_CREDITS;
        assert!(create_encounter(
            &mut save,
            crate::l10n::Language::Korean,
            1_000,
            7
        ));
        let started = command(
            &mut save,
            crate::l10n::Language::Korean,
            1_001,
            3,
            &Command::Start,
        );
        assert!(started.battle.is_some());
        assert!(save.encounter.battle.is_some() && save.encounter.pending.is_none());
        let resumed = trainer(&save, &data);
        assert!(resumed.battle.is_some());
        let mut turns = 0;
        while save.encounter.battle.is_some() && turns < 60 {
            let fought = command(
                &mut save,
                crate::l10n::Language::Korean,
                1_002 + turns,
                turns as u64,
                &Command::Fight(0),
            );
            assert!(!fought.pages.is_empty() || fought.battle.is_none());
            turns += 1;
        }
        let ran = command(
            &mut save,
            crate::l10n::Language::Korean,
            2_000,
            1,
            &Command::Run,
        );
        assert!(ran.battle.is_none() && save.encounter.battle.is_none());
    }

    #[test]
    fn tokens_fill_the_gauge_and_bring_a_wild_pokemon() {
        let data = Data::load();
        let mut save = GameSave {
            pet: Some(Pet::starter("Charmander")),
            party: vec![
                PartyPokemon::new(
                    &data.catalog,
                    "Charmander",
                    5,
                    "00000000-0000-0000-0000-0000000000FF".into(),
                    8,
                )
                .unwrap(),
            ],
            ..GameSave::default()
        };
        let e = &mut save.encounter;
        assert!(!e.credit_tokens(99, (1, 1)));
        assert!(e.credit_tokens(1, (1, 1)));
        assert_eq!((e.xp, e.token_remainder), (1, 0));
        assert!((e.progress(0) - 1.0 / 300.0).abs() < 1e-9);
        e.credit_tokens(30_000, (1, 1));
        assert_eq!(e.xp, ENCOUNTER_CREDITS);
        assert!(create_encounter(
            &mut save,
            crate::l10n::Language::Korean,
            1_000,
            7
        ));
        assert!(save.encounter.pending.is_some());
        assert_eq!(save.encounter.progress(1_000), 1.0);
        assert!(!save.encounter.credit_tokens(500, (1, 1)));
        assert_eq!(save.encounter.xp, 0);
    }

    #[test]
    fn illuminate_doubles_and_stench_halves_the_gauge() {
        let catalog = crate::pokemon::Catalog::load();
        let slot = |species: &str, ability: &str| {
            let id = catalog
                .abilities
                .iter()
                .find(|a| a.identifier == ability)
                .unwrap()
                .id;
            let entry = catalog.species(species).unwrap();
            entry.abilities.iter().find(|a| a.1 == id).unwrap().0
        };
        let lure = |species: &str, ability: &str| {
            encounter_lure(&catalog, species, slot(species, ability))
        };
        assert_eq!(lure("Staryu", "illuminate"), (2, 1));
        assert_eq!(lure("Grimer", "stench"), (1, 2));
        assert_eq!(lure("Staryu", "natural-cure"), (1, 1));
        let gained = |lure| {
            let (mut tokens, mut desktop) = (Encounter::default(), Encounter::default());
            tokens.credit_tokens(1_000, lure);
            desktop.credit_desktop(10, lure);
            (tokens.units(), desktop.units())
        };
        let (plain, bright, foul) = (gained((1, 1)), gained((2, 1)), gained((1, 2)));
        assert_eq!(bright, (plain.0 * 2, plain.1 * 2));
        assert_eq!(foul, (plain.0 / 2, plain.1 / 2));
    }

    #[test]
    fn a_capture_round_trips_through_the_save() {
        let data = Data::load();
        let catalog = &data.catalog;
        let mut save = GameSave {
            pet: Some(Pet::starter("Charmander")),
            party: vec![
                PartyPokemon::new(
                    catalog,
                    "Charmander",
                    5,
                    "00000000-0000-0000-0000-0000000000FF".into(),
                    8,
                )
                .unwrap(),
            ],
            ..GameSave::default()
        };
        let mut t = trainer(&save, &data);
        let mut wild = Fighter::new(
            &data,
            "Pidgey",
            3,
            "00000000-0000-0000-0000-000000000011".into(),
        );
        wild.refresh_stats(&data, &mut crate::pokemon::Random(4), None, None);
        wild.capture_ball = Some("pokeBall".into());
        t.party.push(wild.clone());
        t.caught.push(16);
        t.encounter_xp = 40;
        store(&t, &mut save);
        assert_eq!(save.party.len(), 2);
        let pidgey = &save.party[1];
        assert_eq!(
            pidgey
                .growth
                .as_ref()
                .map(|g| (g.species.as_str(), g.level)),
            Some(("Pidgey", 3))
        );
        assert_eq!(
            pidgey.ivs,
            wild.stats.as_ref().unwrap().ivs.map(|v| v as u32)
        );
        assert_eq!(
            (save.encounter.caught.clone(), save.encounter.xp),
            (vec![16], 40)
        );
        let again = trainer(&save, &data);
        assert_eq!(again.party[1].max_hp(), wild.max_hp());
        assert_eq!(again.party[1].capture_ball.as_deref(), Some("pokeBall"));
        assert_eq!(save.pet.as_ref().map(|p| p.experience), Some(500));

        // The capture asks for a nickname; a name settles the offer, the species name clears it.
        t.nickname_offer = Some(wild.id.clone());
        store(&t, &mut save);
        let offer = nickname_offer(&t, &data, crate::l10n::Language::Korean).unwrap();
        assert_eq!(
            (offer.name.as_str(), offer.chain.clone()),
            ("구구", vec![16, 17, 18])
        );
        assert!(rename(&mut save, &wild.id, " 구구짱 "));
        assert_eq!(save.party[1].nickname.as_deref(), Some("구구짱"));
        assert_eq!(save.encounter.nickname_offer, None);
        assert!(rename(&mut save, &wild.id, "구구"));
        assert_eq!(save.party[1].nickname, None);
        assert!(!rename(&mut save, "missing", "이름"));
    }

    #[test]
    fn a_machine_teaches_a_compatible_pokemon_and_is_used_up() {
        let data = Data::load();
        let catalog = crate::pokemon::Catalog::load();
        let lead = PartyPokemon::new(
            &catalog,
            "Charmander",
            30,
            "00000000-0000-0000-0000-000000000001".into(),
            8,
        )
        .unwrap();
        let mut pet = Pet::starter("Charmander");
        pet.level = 30;
        let mut save = GameSave {
            pet: Some(pet),
            party: vec![lead],
            ..GameSave::default()
        };
        save.party[0].moves.truncate(3);
        // TM35 Flamethrower (53) for Charmander; TM03 Water Pulse (352) is not.
        assert_eq!(
            machine_status(&save, &data, 0, 352),
            MachineStatus::Incompatible
        );
        assert_eq!(
            machine_status(&save, &data, 0, 53),
            MachineStatus::Compatible
        );
        assert!(!teach_machine(&mut save, 0, "tm35", 3), "not in the bag");
        save.inventory.add("tm35", 1);
        assert!(
            !teach_machine(&mut save, 0, "tm35", 1),
            "a free slot takes the next place"
        );
        assert!(teach_machine(&mut save, 0, "tm35", 3));
        assert_eq!(save.party[0].moves[3].id, 53);
        assert_eq!(save.inventory.quantity("tm35"), 0);
        assert_eq!(
            machine_status(&save, &data, 0, 53),
            MachineStatus::AlreadyKnown
        );
    }

    #[test]
    fn a_moon_stone_evolves_only_the_pokemon_it_fits() {
        let catalog = crate::pokemon::Catalog::load();
        let Some(clefairy) = catalog
            .species
            .iter()
            .find(|s| s.dex == 35)
            .map(|s| s.name.clone())
        else {
            return;
        };
        let lead = PartyPokemon::new(
            &catalog,
            &clefairy,
            20,
            "00000000-0000-0000-0000-000000000001".into(),
            8,
        )
        .unwrap();
        let mut pet = Pet::starter(&clefairy);
        pet.level = 20;
        let mut save = GameSave {
            pet: Some(pet),
            party: vec![lead],
            ..GameSave::default()
        };
        assert_eq!(stone_target(&save, 0, "moonStone"), None, "not in the bag");
        save.inventory.add("moonStone", 1);
        save.inventory.add("fireStone", 1);
        assert_eq!(stone_target(&save, 0, "fireStone"), None);
        let target = stone_target(&save, 0, "moonStone").unwrap();
        assert!(use_stone(&mut save, 0, "moonStone"));
        assert_eq!(save.pet.as_ref().map(|p| p.species.clone()), Some(target));
        assert_eq!(save.inventory.quantity("moonStone"), 0);
        assert_eq!(save.inventory.quantity("fireStone"), 1);
    }

    #[test]
    fn swapping_with_the_lead_moves_its_growth() {
        let catalog = crate::pokemon::Catalog::load();
        let member = |species: &str, id: &str| {
            PartyPokemon::new(&catalog, species, 5, id.into(), 8).unwrap()
        };
        let mut second = member("Bulbasaur", "00000000-0000-0000-0000-000000000002");
        second.growth = Some(Pet::starter("Bulbasaur"));
        let mut save = GameSave {
            pet: Some(Pet::starter("Charmander")),
            party: vec![
                member("Charmander", "00000000-0000-0000-0000-000000000001"),
                second,
            ],
            ..GameSave::default()
        };
        let lead = save.party[0].id.clone();
        assert!(swap_party(&mut save, 1, 0));
        assert_eq!(save.party[0].id, "00000000-0000-0000-0000-000000000002");
        assert_eq!(
            save.pet.as_ref().map(|p| p.species.as_str()),
            Some("Bulbasaur")
        );
        assert_eq!(save.party[1].id, lead);
        assert!(save.party[1].growth.is_some());
        assert!(!swap_party(&mut save, 1, 1));
    }

    #[test]
    fn a_heart_scale_remembers_one_forgotten_move() {
        let catalog = crate::pokemon::Catalog::load();
        let mut lead = PartyPokemon::new(
            &catalog,
            "Charmander",
            30,
            "00000000-0000-0000-0000-0000000000FF".into(),
            8,
        )
        .unwrap();
        lead.moves = [10, 45, 52, 108]
            .iter()
            .map(|&id| crate::pokemon::MoveSlot {
                id,
                pp: 1,
                max_pp: 1,
            })
            .collect();
        lead.pending_moves = vec![163];
        let mut pet = Pet::starter("Charmander");
        pet.level = 30;
        let mut save = GameSave {
            pet: Some(pet),
            party: vec![lead],
            ..GameSave::default()
        };
        // macOS `WindowsReferenceExport.w5relearner`: the same Charmander at Lv. 30.
        assert_eq!(relearnable(&save, &catalog, 0), vec![82, 184, 424, 163]);
        assert!(!relearn(&mut save, 0, 163, 1), "no Heart Scale");
        save.inventory.add("heartScale", 2);
        assert!(!relearn(&mut save, 0, 33, 1), "not in the list");
        assert!(relearn(&mut save, 0, 163, 1));
        let member = &save.party[0];
        assert_eq!(member.moves[1].id, 163);
        assert_eq!(member.moves[1].pp, catalog.move_by_id(163).unwrap().pp);
        assert!(member.pending_moves.is_empty() && member.processed_moves.contains(&163));
        assert_eq!(save.inventory.quantity("heartScale"), 1);
        assert_eq!(relearnable(&save, &catalog, 0), vec![45, 82, 184, 424]);
    }

    /// `evolvedSpeciesRememberPreEvolutionMovesUpToTheirLevel` (2026-12-17 app choice): earlier stages' level-up
    /// moves up to the current level count too, e.g. Arcanine recalls Growlithe's Flamethrower.
    #[test]
    fn heart_scales_recall_earlier_stages_moves() {
        let data = Data::load();
        let catalog = &data.catalog;
        let at = |species: &str, level: u32| {
            let lead = PartyPokemon::new(
                catalog,
                species,
                level,
                "00000000-0000-0000-0000-0000000000FF".into(),
                8,
            )
            .unwrap();
            let mut pet = Pet::starter(species);
            pet.level = level;
            let save = GameSave {
                pet: Some(pet),
                party: vec![lead],
                ..GameSave::default()
            };
            relearnable(&save, catalog, 0)
        };
        assert!(at("Raichu", 60).contains(&87), "Pikachu's Thunder");
        let moves = at("Arcanine", 100);
        assert!(moves.contains(&53), "Growlithe's Flamethrower");
        let mut unique = moves.clone();
        unique.sort_unstable();
        unique.dedup();
        assert_eq!(unique.len(), moves.len());
        assert!(!at("Arcanine", 5).contains(&53));
    }

    #[test]
    fn a_waiting_evolution_is_accepted_or_stopped() {
        let data = Data::load();
        let mut lead = PartyPokemon::new(
            &data.catalog,
            "Charmander",
            16,
            "00000000-0000-0000-0000-0000000000FF".into(),
            8,
        )
        .unwrap();
        lead.pending_evolution = Some("Charmeleon".into());
        let mut pet = Pet::starter("Charmander");
        pet.level = 16;
        let mut save = GameSave {
            pet: Some(pet),
            party: vec![lead],
            ..GameSave::default()
        };
        let mut stopped = save.clone();
        assert_eq!(
            settle_evolution(&mut stopped, 0, false),
            Some(("Charmander".into(), "Charmander".into()))
        );
        assert_eq!(stopped.party[0].evolution_stopped_at, Some(16));
        assert_eq!(
            settle_evolution(&mut save, 0, true),
            Some(("Charmander".into(), "Charmeleon".into()))
        );
        assert_eq!(
            save.pet.as_ref().map(|p| p.species.as_str()),
            Some("Charmeleon")
        );
        assert!(save.encounter.caught.contains(&5));
        assert_eq!(settle_evolution(&mut save, 0, true), None);
    }

    /// `LocalSinglePlayerTests`: the gauge fills at 30,000 tokens, and 10,000 tokens plus 200 desktop seconds
    /// leave it one second short (`299` credits, no remainder).
    #[test]
    fn thirty_thousand_tokens_or_mixed_desktop_use_fill_the_gauge() {
        let mut encounter = Encounter::default();
        encounter.credit_tokens(29_999, (1, 1));
        assert!(!encounter.is_full());
        encounter.credit_tokens(1, (1, 1));
        assert!(encounter.is_full());

        let mut mixed = Encounter::default();
        mixed.credit_tokens(10_000, (1, 1));
        for _ in 0..6 {
            mixed.credit_desktop(30, (1, 1));
        }
        mixed.credit_desktop(19, (1, 1));
        assert_eq!((mixed.xp, mixed.remainder), (299, 0));
        assert!(!mixed.is_full());
        mixed.credit_desktop(1, (1, 1));
        assert!(mixed.is_full());
    }

    /// `9182a56d`: a full gauge waits out the cooldown, and the encounter is ready the moment it ends.
    #[test]
    fn a_full_gauge_waits_only_for_the_cooldown() {
        let mut e = Encounter {
            last_resolved_at: Some(1_000),
            ..Encounter::default()
        };
        e.credit_tokens(15_000, (1, 1));
        assert_eq!(
            e.cooldown_left(1_090),
            None,
            "half a gauge waits for tokens, not a timer"
        );
        e.credit_tokens(15_000, (1, 1));
        assert_eq!(e.cooldown_left(1_090), Some(90));
        assert!((e.progress(1_090) - 0.5).abs() < 1e-9);
        assert!(!e.ready(1_179));
        assert_eq!(e.cooldown_left(1_180), None);
        assert!(e.ready(1_180));
    }

    #[test]
    fn five_minutes_of_desktop_use_fill_the_encounter_gauge() {
        let mut encounter = Encounter::default();
        for _ in 0..9 {
            assert!(encounter.credit_desktop(30, (1, 1)));
        }
        assert!(encounter.xp < ENCOUNTER_CREDITS);
        assert!(encounter.credit_desktop(30, (1, 1)));
        assert_eq!(encounter.xp, ENCOUNTER_CREDITS);
        assert!(!encounter.credit_desktop(31, (1, 1)));
        assert!(!encounter.credit_desktop(0, (1, 1)));
    }
}
