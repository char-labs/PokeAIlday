//! The battle part of macOS `TrainerGame`: `performLocalCommand` (start, strike, capture, run, item, switch),
//! `finishLocalTurn`, `awardOpponentExperience` and `resolveLocalDefeat`, for wild battles only.

use super::combat;
use super::effects::{self as fx, Weather};
use super::fighter::Fighter;
use super::gym::{self, GymBadge, GymState};
use super::support::{self, control, damage as adv};
use super::{CaptureResult, Conds, Cx, DefeatStage, ExperiencePage, Step, Transition};
use crate::items::Inventory;
use crate::pokemon::{MoveSlot, PartyPokemon, Random};
use serde::{Deserialize, Serialize};

pub const MAXIMUM_PARTY: usize = 6;
/// Gauge credits (100 tokens each) a wild encounter needs, 30,000 tokens; `TrainerGame.localEncounterCredits`.
/// A multiple of 5, so 300 desktop seconds fill the gauge without a rounding gap.
pub const ENCOUNTER_CREDITS: i64 = 300;
/// Local play counts each token as 1.8 for the active Pokémon's growth; `TrainerGame.localTokenBoostPercent`.
pub const LOCAL_TOKEN_BOOST_PERCENT: u64 = 180;

/// The tokens `tokens` earned are worth to the active Pokémon's token XP.
// ponytail: drops under one token per batch where macOS counts in whole 100-token credits; carry a remainder if it shows.
pub fn growth_tokens(tokens: u64) -> u64 {
    tokens.saturating_mul(LOCAL_TOKEN_BOOST_PERCENT) / 100
}
pub const UNITS_PER_CREDIT: i64 = 180;
pub const DESKTOP_ENCOUNTER_SECONDS: i64 = 300;
pub const ENCOUNTER_COOLDOWN_SECONDS: i64 = 180;

/// `LocalOpponentStrategy`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Strategy {
    pub disruption: bool,
    pub random_state: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub switch_cooldown: Option<i64>,
}

/// macOS `BattleState` without the link parts.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct BattleState {
    pub wild: Fighter,
    pub log: String,
    pub capture_attempts: i64,
    /// `localRandomState`.
    pub random: u64,
    pub weather: Option<Weather>,
    pub strategy: Option<Strategy>,
    pub pc: Conds,
    pub oc: Conds,
    pub ps: Conds,
    pub os: Conds,
    pub participants: Vec<String>,
    pub awarded: Vec<String>,
    /// "faint" or "baton-pass" while the player must pick the next Pokémon.
    pub pending_player_switch: Option<String>,
    /// `gym`: the leader's waiting party in a gym battle.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub gym: Option<GymState>,
    /// `experienceParticipantsByOpponent`: who fought each opponent that went back to the bench.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub participants_by_opponent: Option<std::collections::BTreeMap<String, Vec<String>>>,
    /// A nearby battle (`BattleState.link`); only on the scratch battle, never saved.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub link: Option<super::link::Context>,
    /// `pendingOpponentSwitch`: the trainer side's pause in a nearby battle ("faint" or "baton-pass").
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pending_opponent_switch: Option<String>,
    /// `linkOpponentChoice`: the accepter's choice while the turn resolves.
    #[serde(skip)]
    pub link_choice: Option<super::link::Action>,
}

impl BattleState {
    pub fn new(wild: Fighter, log: String) -> BattleState {
        BattleState {
            wild,
            log,
            capture_attempts: 0,
            random: 0,
            weather: None,
            strategy: None,
            pc: Conds::default(),
            oc: Conds::default(),
            ps: Conds::default(),
            os: Conds::default(),
            participants: Vec::new(),
            awarded: Vec::new(),
            pending_player_switch: None,
            gym: None,
            participants_by_opponent: None,
            link: None,
            pending_opponent_switch: None,
            link_choice: None,
        }
    }
}

/// `maximumMoney`.
pub const MAXIMUM_MONEY: i64 = 999_999;

/// The trainer state a wild battle needs. The app keeps it in its save and drives it with the commands below.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Trainer {
    pub party: Vec<Fighter>,
    /// The PC boxes (`TrainerGame.storage`).
    #[serde(default)]
    pub storage: crate::storage::PokemonStorage,
    pub active: String,
    pub battle: Option<BattleState>,
    pub pending: Option<Fighter>,
    pub money: i64,
    pub inventory: Inventory,
    pub caught: Vec<u32>,
    pub wild_caught_unique: Vec<u32>,
    pub badges: i64,
    pub encounter_xp: i64,
    pub encounter_remainder: i64,
    /// Unix seconds of the last finished encounter.
    pub last_resolved_at: Option<i64>,
    pub message: String,
    /// `nicknameOfferID`: the Pokémon just caught, asked about a nickname after the battle.
    #[serde(default)]
    pub nickname_offer: Option<String>,
    /// `earnedGymBadges[].earnedAt` in Unix seconds, one per badge in `badges`.
    #[serde(default)]
    pub badge_dates: Vec<i64>,
    /// `hasReceivedExpShare`: Lt. Surge's first win gives the save's one Exp. Share.
    #[serde(default)]
    pub received_exp_share: bool,
    /// `pendingEncounter.trainer`: the gauge trainer behind `pending`, their first Pokémon.
    #[serde(default)]
    pub pending_trainer: Option<super::trainers::PendingTrainer>,
    /// `localWildEncountersSinceTrainer`.
    #[serde(default)]
    pub wild_since_trainer: i64,
    /// `roamingLegends`: roamers met and still roaming, with the HP and status they left the last battle with.
    #[serde(default)]
    pub roaming_legends: Vec<Fighter>,
    /// `recentWildSpecies`: the last wild species, oldest first.
    #[serde(default)]
    pub recent_wild_species: Vec<u32>,
    /// `metSpecialTrainers` and `defeatedSpecialTrainers`: Green, Red and the Johto bosses by raw id.
    #[serde(default)]
    pub met_special_trainers: Vec<String>,
    #[serde(default)]
    pub defeated_special_trainers: Vec<String>,
    /// `earnedJohtoBadges`: raw badge id and when it was earned.
    #[serde(default)]
    pub earned_johto_badges: Vec<(String, i64)>,
    /// `rematchWins`: when each leader's (and Green's) rematch was last won, by raw id.
    #[serde(default)]
    pub rematch_wins: std::collections::BTreeMap<String, i64>,
    /// `leagueWins`: wins in the current Elite Four run; None in saves from before runs restarted.
    #[serde(default)]
    pub league_wins: Option<usize>,
    /// `redReturned`: Red is back on the summit after a Lance win.
    #[serde(default)]
    pub red_returned: bool,
    #[serde(default)]
    pub last_silver_battle_at: Option<i64>,
    /// `bossTrainerItems`: one Full Restore flag per item the trainer carries, emptied when used.
    #[serde(default)]
    pub boss_trainer_items: Option<Vec<bool>>,
    /// `unownForms`: forms caught so far, in order; kept after release or trade.
    #[serde(default)]
    pub unown_forms: Vec<String>,
    /// The Lounge egg (Johto stage 6), kept apart from `party`; it takes a party slot (`party_room`).
    #[serde(default)]
    pub egg: Option<super::egg::Egg>,
}

pub type OnStep<'a> = &'a mut dyn FnMut(Step);

impl Trainer {
    pub fn new(party: Vec<Fighter>) -> Trainer {
        let active = party.first().map(|p| p.id.clone()).unwrap_or_default();
        Trainer {
            party,
            storage: crate::storage::PokemonStorage::default(),
            active,
            battle: None,
            pending: None,
            money: 3000,
            inventory: Inventory::default(),
            caught: Vec::new(),
            wild_caught_unique: Vec::new(),
            badges: 0,
            encounter_xp: 0,
            encounter_remainder: 0,
            last_resolved_at: None,
            message: String::new(),
            nickname_offer: None,
            badge_dates: Vec::new(),
            received_exp_share: false,
            pending_trainer: None,
            wild_since_trainer: 0,
            roaming_legends: Vec::new(),
            recent_wild_species: Vec::new(),
            met_special_trainers: Vec::new(),
            defeated_special_trainers: Vec::new(),
            earned_johto_badges: Vec::new(),
            rematch_wins: Default::default(),
            league_wins: None,
            red_returned: false,
            last_silver_battle_at: None,
            boss_trainer_items: None,
            unown_forms: Vec::new(),
            egg: None,
        }
    }

    pub fn active_index(&self) -> Option<usize> {
        self.party.iter().position(|p| p.id == self.active)
    }

    pub fn active(&self) -> Option<&Fighter> {
        self.active_index().map(|i| &self.party[i])
    }

    /// `settleLead`: outside a battle the lead is the first healthy Pokémon.
    fn settle_lead(&mut self) {
        if self.battle.is_some() {
            return;
        }
        if let Some(lead) = self.party.iter().find(|p| p.hp > 0).or(self.party.first()) {
            self.active = lead.id.clone();
        }
    }

    /// `battle = nil` and its `didSet`: knocked-off items come back and the lead settles.
    pub(super) fn end_battle(&mut self) {
        let Some(ended) = self.battle.take() else {
            return;
        };
        self.settle_roaming_legend(&ended);
        for p in &mut self.party {
            p.restore_knocked_off_item();
        }
        self.settle_lead();
    }

    fn next_healthy(&self) -> Option<String> {
        self.party.iter().find(|p| p.hp > 0).map(|p| p.id.clone())
    }

    /// `startBattle` in `performLocalCommand`.
    pub fn start_battle(&mut self, cx: &Cx, seed: u64, on_step: OnStep) {
        if self.active().is_none_or(|a| a.hp <= 0) || self.battle.is_some() {
            return;
        }
        if let Some(pending) = self.pending_trainer.clone() {
            self.begin_trainer(cx, pending, seed, on_step);
            return;
        }
        let Some(wild) = self.pending.take() else {
            return;
        };
        let announcement = cx.t(
            "야생 {pokemon|이/가} 나타났다!",
            &[("pokemon", &cx.name(&wild))],
        );
        let mut next = BattleState::new(wild, announcement.clone());
        next.participants = vec![self.active.clone()];
        next.random = seed;
        self.message = announcement;
        if let Some(lead) = self.active().cloned() {
            combat::plan_opponent(cx, &mut next, &lead, &self.party, seed);
            combat::enter(cx, &lead, &mut next, true, on_step);
            if self.roaming_legends.iter().any(|r| r.id == next.wild.id) {
                next.oc.set(combat::ROAMING_FLEE_KEY, 1);
            }
        }
        self.battle = Some(next);
    }

    /// `.startGym(badge)` and `beginTrainerBattle`: only the next badge, with no battle or wild Pokémon waiting.
    pub fn start_gym(&mut self, cx: &Cx, badge: GymBadge, seed: u64, on_step: OnStep) -> bool {
        if GymBadge::next(self.badges.max(0) as u32) != Some(badge) {
            return false;
        }
        self.begin_gym(cx, badge, seed, false, on_step)
    }

    /// `.startBattle` on a gauge trainer: `beginTrainerBattle` with the party drawn when they appeared.
    fn begin_trainer(
        &mut self,
        cx: &Cx,
        pending: super::trainers::PendingTrainer,
        seed: u64,
        on_step: OnStep,
    ) {
        let (Some(class), Some(first)) = (pending.class(), self.pending.clone()) else {
            return;
        };
        let log = cx.t(
            "{leaderName|과/와}의 배틀 시작!",
            &[("leaderName", &class.name(cx.lang))],
        );
        let mut next = BattleState::new(first, log.clone());
        next.gym = Some(GymState {
            badge: None,
            trainer: Some(class.id.clone()),
            count: pending.remaining.len() + 1,
            remaining: pending.remaining,
            rematch: false,
            awaiting_switch: false,
            sleep_turns: Default::default(),
            ..Default::default()
        });
        next.random = seed;
        next.participants = vec![self.active.clone()];
        if let Some(lead) = self.active().cloned() {
            combat::plan_opponent(cx, &mut next, &lead, &self.party, seed);
            combat::enter(cx, &lead, &mut next, true, on_step);
        }
        self.battle = Some(next);
        self.pending = None;
        self.pending_trainer = None;
        self.message = log;
        self.encounter_xp = 0;
        self.encounter_remainder = 0;
    }

    /// `beginLinkBattle`: a nearby battle on a scratch game; the requester's party is `party`, the accepter's the
    /// trainer side. The gym id matches no badge or trainer, so no leader text, prize or badge applies.
    pub fn begin_link(
        &mut self,
        cx: &Cx,
        context: super::link::Context,
        mut opponents: Vec<Fighter>,
        seed: u64,
        log: String,
        on_step: OnStep,
    ) {
        if opponents.is_empty() || self.active().is_none() {
            return;
        }
        let first = opponents.remove(0);
        let mut next = BattleState::new(first, log.clone());
        next.gym = Some(GymState {
            badge: None,
            trainer: None,
            count: opponents.len() + 1,
            remaining: opponents,
            rematch: false,
            awaiting_switch: false,
            sleep_turns: Default::default(),
            ..Default::default()
        });
        next.link = Some(context);
        next.random = seed;
        next.participants = vec![self.active.clone()];
        if let Some(lead) = self.active().cloned() {
            combat::plan_opponent(cx, &mut next, &lead, &self.party, seed);
            combat::enter(cx, &lead, &mut next, true, on_step);
        }
        self.battle = Some(next);
        self.message = log;
    }

    /// `chooseLinkOpponent`: the accepter's replacement after a faint, or the Baton Pass target.
    pub fn choose_link_opponent(&mut self, cx: &Cx, id: &str, now: i64, on_step: OnStep) {
        let Some(mut current) = self.battle.clone() else {
            return;
        };
        let (Some(_), Some(pending)) = (
            current.link.as_ref(),
            current.pending_opponent_switch.clone(),
        ) else {
            return;
        };
        let Some(index) = current.gym.as_ref().and_then(|g| {
            g.remaining
                .iter()
                .position(|p| p.id.eq_ignore_ascii_case(id) && p.hp > 0)
        }) else {
            return;
        };
        current.pending_opponent_switch = None;
        if pending == "baton-pass" || pending == "u-turn" {
            current.link_choice = Some(super::link::Action::Replacement { _0: id.to_owned() });
            self.battle = Some(current);
            self.finish_turn(cx, now, on_step);
        } else {
            self.send_out_opponent_at(cx, &mut current, index, now, on_step);
        }
    }

    /// `rematchUnlocked`: all eight badges.
    pub fn rematch_unlocked(&self) -> bool {
        self.badges >= GymBadge::ALL.len() as i64
    }

    /// `hasWonRematch(_:on:)`: a window is one slot on one weekday, so a win within the day before `now` on that
    /// weekday closes it until next week (2026-12-22 user decision).
    pub fn has_won_rematch(
        &self,
        raw: &str,
        now: i64,
        weekday: u32,
        schedule: (u32, bool),
    ) -> bool {
        weekday == schedule.0
            && self
                .rematch_wins
                .get(raw)
                .is_some_and(|won| (now - won).abs() < 86_400)
    }

    /// `.rematchGym(badge)` on its local weekday (1 = Sunday) and hour.
    pub fn rematch_gym(
        &mut self,
        cx: &Cx,
        badge: GymBadge,
        (weekday, hour): (u32, u32),
        now: i64,
        seed: u64,
        on_step: OnStep,
    ) -> bool {
        if !self.rematch_unlocked()
            || !gym::rematch::is_open(badge, weekday, hour)
            || self.has_won_rematch(badge.raw(), now, weekday, gym::rematch::schedule(badge))
        {
            return false;
        }
        self.begin_gym(cx, badge, seed, true, on_step)
    }

    fn begin_gym(
        &mut self,
        cx: &Cx,
        badge: GymBadge,
        seed: u64,
        rematch: bool,
        on_step: OnStep,
    ) -> bool {
        if self.battle.is_some()
            || self.pending.is_some()
            || self.active().is_none_or(|a| a.hp <= 0)
        {
            return false;
        }
        let mut random = Random(seed);
        let mut opponents = if rematch {
            gym::rematch::opponents(cx, badge, seed, &mut random)
        } else {
            gym::opponents(cx, badge, seed, &mut random)
        };
        if opponents.is_empty() {
            return false;
        }
        let first = opponents.remove(0);
        let log = cx.t(
            "{leaderName|과/와}의 배틀 시작!",
            &[("leaderName", &badge.leader_name(cx.lang))],
        );
        let mut next = BattleState::new(first, log.clone());
        next.gym = Some(GymState {
            badge: Some(badge),
            trainer: None,
            count: opponents.len() + 1,
            remaining: opponents,
            rematch,
            awaiting_switch: false,
            sleep_turns: Default::default(),
            ..Default::default()
        });
        next.random = random.0;
        next.participants = vec![self.active.clone()];
        if let Some(lead) = self.active().cloned() {
            combat::plan_opponent(cx, &mut next, &lead, &self.party, seed);
            combat::enter(cx, &lead, &mut next, true, on_step);
        }
        self.battle = Some(next);
        self.message = log;
        self.encounter_xp = 0;
        self.encounter_remainder = 0;
        true
    }

    /// `beginTrainerBattle` for Green, Red and the Johto leaders and bosses: the opening field pages, the
    /// battle's weather, entry abilities and the Full Restores the trainer carries.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn begin_scripted(
        &mut self,
        cx: &Cx,
        id: &str,
        name: &str,
        player: &str,
        mut opponents: Vec<Fighter>,
        random: u64,
        seed: u64,
        rematch: bool,
        weather: Option<super::effects::Weather>,
        opening: Vec<String>,
        on_step: OnStep,
    ) -> bool {
        if self.battle.is_some()
            || self.pending.is_some()
            || self.active().is_none_or(|a| a.hp <= 0)
            || opponents.is_empty()
        {
            return false;
        }
        let first = opponents.remove(0);
        let log = cx.t("{leaderName|과/와}의 배틀 시작!", &[("leaderName", name)]);
        let mut next = BattleState::new(first, log.clone());
        next.gym = Some(GymState {
            count: opponents.len() + 1,
            remaining: opponents,
            rematch,
            special: Some(id.to_owned()),
            player: player.to_owned(),
            ..Default::default()
        });
        next.random = random;
        next.participants = vec![self.active.clone()];
        next.weather = weather.clone();
        if let Some(lead) = self.active().cloned() {
            combat::plan_opponent(cx, &mut next, &lead, &self.party, seed);
            for page in opening {
                let mut s = Step::new(&lead, &next.wild, page);
                s.trainer_appearance = Some(super::TrainerAppearance::FieldDialogue);
                on_step(s);
            }
            if let Some(w) = &weather {
                let mut s = Step::new(
                    &lead,
                    &next.wild,
                    super::effects::weather_starts(cx, &w.kind),
                );
                s.starts_battle = true;
                s.weather = Some((w.kind.clone(), super::WeatherPhase::Starts));
                on_step(s);
            }
            combat::enter(cx, &lead, &mut next, weather.is_none(), on_step);
        }
        let items = super::johto::trainer_item_count(id, rematch, 0);
        self.boss_trainer_items = (items > 0).then(|| vec![true; items]);
        self.battle = Some(next);
        self.message = log;
        self.encounter_xp = 0;
        self.encounter_remainder = 0;
        true
    }

    /// What forfeiting the current gym battle costs (`localForfeitMoneyLoss`); the confirmation shows it.
    pub fn forfeit_loss(&self) -> Option<i64> {
        let gym = self.battle.as_ref()?.gym.as_ref()?;
        Some(if gym.rematch { 0 } else { self.defeat_loss() })
    }

    fn defeat_loss(&self) -> i64 {
        let highest = self
            .party
            .iter()
            .chain(self.storage.all())
            .map(|p| p.level)
            .max()
            .unwrap_or(1);
        defeat_money_loss(highest, self.badges, self.money)
    }

    /// `.forfeitGym`: a defeat with its usual loss, without the faint lines or the Pokémon Center recovery.
    pub fn forfeit_gym(&mut self, cx: &Cx, now: i64, on_step: OnStep) {
        let Some(current) = self.battle.clone().filter(|b| b.gym.is_some()) else {
            return;
        };
        self.resolve_defeat(cx, &current, now, true, on_step);
        self.encounter_xp = 0;
    }

    fn prepare_context(&self, cx: &Cx, current: &mut BattleState) {
        let replacements = self
            .party
            .iter()
            .filter(|p| p.hp > 0 && p.id != self.active)
            .count() as i64;
        let statuses = self.party.iter().filter(|p| p.status.is_some()).count() as i64;
        current.pc.set("replacement-count", replacements);
        current.pc.set("party-status", statuses);
        let remaining = current.gym.as_ref().map_or(&[][..], |g| &g.remaining[..]);
        let replacements = remaining.iter().filter(|p| p.hp > 0).count() as i64;
        let statuses = remaining.iter().filter(|p| p.status.is_some()).count() as i64;
        current.oc.set("replacement-count", replacements);
        current.oc.set("party-status", statuses);
        // Beat Up strikers (BtlCmd_BeatUp). The trainer's order is its active Pokémon, then the rest as kept.
        fn beat_up<'a>(
            cx: &Cx,
            party: impl Iterator<Item = &'a Fighter>,
            user: &str,
            conditions: &mut Conds,
        ) {
            let keys: Vec<String> = conditions
                .0
                .keys()
                .filter(|k| k.starts_with("beat-up-"))
                .cloned()
                .collect();
            for key in keys {
                conditions.remove(&key);
            }
            let strikers = party.filter(|p| p.id == user || p.hp > 0 && p.status.is_none());
            for (i, pet) in strikers.enumerate() {
                let dex = i64::from(cx.d.dex(&pet.species).unwrap_or(0));
                conditions.set(&format!("beat-up-{i}"), dex * 1000 + pet.level);
                if pet.id == user {
                    conditions.set("beat-up-user", i as i64);
                }
            }
        }
        beat_up(cx, self.party.iter(), &self.active, &mut current.pc);
        if let Some(gym) = current.gym.as_ref() {
            let wild_id = current.wild.id.clone();
            beat_up(
                cx,
                std::iter::once(&current.wild).chain(gym.remaining.iter()),
                &wild_id,
                &mut current.oc,
            );
        }
    }

    /// `registerActiveExperienceParticipant`: also remembered per opponent, for when it comes back.
    fn register_participant(&self, battle: &mut BattleState) {
        if !battle.participants.contains(&self.active) {
            battle.participants.push(self.active.clone());
        }
        battle
            .participants_by_opponent
            .get_or_insert_default()
            .insert(battle.wild.id.clone(), battle.participants.clone());
    }

    fn restore_party(&mut self, cx: &Cx, current: Option<&BattleState>) {
        for p in &mut self.party {
            let empty = Conds::default();
            let conditions = if p.id == self.active {
                current.map_or(&empty, |c| &c.pc)
            } else {
                &empty
            };
            if fx::effective_ability(cx, p, conditions).as_deref() == Some("natural-cure") {
                p.status = None;
            }
            p.restore_temporary_form();
        }
    }

    /// `.strike(slot:)`.
    pub fn strike(&mut self, cx: &Cx, requested: usize, now: i64, on_step: OnStep) {
        let Some(mut current) = self.battle.clone() else {
            return;
        };
        let Some(index) = self
            .party
            .iter()
            .position(|p| p.id == self.active && p.hp > 0)
        else {
            return;
        };
        if current.wild.hp <= 0 || current.pending_player_switch.is_some() {
            return;
        }
        let pet = &self.party[index];
        let available: Vec<usize> = (0..pet.moves.len())
            .filter(|&i| {
                pet.moves[i].pp > 0
                    && !control::blocked(&pet.moves[i], &current.pc, &current.oc, &current.wild)
                    && combat::executable(cx, &pet.moves[i])
            })
            .collect();
        let forced = super::support::forced_action(pet, &current.pc);
        let slot = match forced {
            Some(s) => s,
            None => (!available.is_empty()).then_some(requested),
        };
        if forced.is_none()
            && !available.is_empty()
            && !slot.is_some_and(|s| available.contains(&s))
        {
            self.message = cx.s("이 기술은 현재 사용할 수 없습니다.");
            return;
        }
        if forced.is_none() && available.is_empty() {
            adv::interrupt(&mut current.pc, false);
            current.pc.remove("charging-slot");
            current.pc.remove("charging-move");
            let notice = cx.t(
                "{name|은/는} 쓸 수 있는 기술이 없다!",
                &[("name", &cx.name(pet))],
            );
            on_step(Step::new(pet, &current.wild, notice));
        }
        self.register_participant(&mut current);
        self.prepare_context(cx, &mut current);
        if let Some(replacement) =
            combat::opponent_switch_index(cx, &mut current, &self.party[index])
        {
            self.switch_opponent(cx, &mut current, replacement, index, slot, true, on_step);
        } else if self.use_opponent_item(cx, &mut current, index, on_step) {
            combat::player_turn_while_opponent_switches(
                cx,
                &mut self.party[index],
                &mut current,
                slot,
                false,
                on_step,
            );
        } else {
            combat::turn(cx, &mut self.party[index], &mut current, slot, on_step);
        }
        self.battle = Some(current);
        self.finish_turn(cx, now, on_step);
    }

    /// `switchLocalOpponent`: the trainer recalls its Pokémon and sends in `replacement`; Pursuit hits first.
    #[allow(clippy::too_many_arguments)]
    fn switch_opponent(
        &mut self,
        cx: &Cx,
        current: &mut BattleState,
        replacement: usize,
        index: usize,
        slot: Option<usize>,
        player_acts: bool,
        on_step: OnStep,
    ) {
        if current.gym.is_none() {
            return;
        }
        let pursuit =
            slot.is_some_and(|s| self.party[index].moves.get(s).and_then(|m| m.id) == Some(228));
        if pursuit {
            combat::player_turn_while_opponent_switches(
                cx,
                &mut self.party[index],
                current,
                slot,
                true,
                on_step,
            );
            if current.wild.hp == 0 {
                combat::opponent_turn(
                    cx,
                    &mut self.party[index],
                    current,
                    false,
                    true,
                    false,
                    on_step,
                );
                return;
            }
        }
        if let Some(s) = current.strategy.as_mut() {
            s.switch_cooldown = Some(2);
        }
        let mut outgoing = current.wild.clone();
        let mut s = Step::new(&self.party[index], &outgoing, cx.recall(&outgoing, false));
        s.transition = Some(Transition::Recall(false));
        on_step(s);
        if fx::effective_ability(cx, &outgoing, &current.oc).as_deref() == Some("natural-cure") {
            outgoing.status = None;
        }
        let Some(mut g) = current.gym.take() else {
            return;
        };
        if outgoing.status == Some(super::Status::Sleep)
            && let Some(turns) = current.oc.get("sleep")
        {
            g.sleep_turns.insert(outgoing.id.clone(), turns);
        }
        outgoing.restore_temporary_form();
        current.wild = std::mem::replace(&mut g.remaining[replacement], outgoing);
        current.gym = Some(g);
        current.os = Conds::default();
        current.oc = control::after_switch(&current.oc);
        for key in ["mean-look", "trap", "infatuation"] {
            current.pc.remove(key);
        }
        current.participants = participants_for(current);
        self.register_participant(current);
        self.prepare_context(cx, current);
        let mut s = Step::new(
            &self.party[index],
            &current.wild,
            cx.send_out(&current.wild, false),
        );
        s.transition = Some(Transition::SendOut(false));
        on_step(s);
        self.opponent_entry(cx, current, on_step);
        if pursuit || !player_acts {
            combat::opponent_turn(
                cx,
                &mut self.party[index],
                current,
                false,
                true,
                false,
                on_step,
            );
        } else {
            combat::player_turn_while_opponent_switches(
                cx,
                &mut self.party[index],
                current,
                slot,
                false,
                on_step,
            );
        }
    }

    /// `.runAway`.
    pub fn run_away(&mut self, cx: &Cx, now: i64) {
        // msg_0197_00793 for every trainer battle, and for a gauge trainer still waiting to battle.
        if self
            .battle
            .as_ref()
            .map_or(self.pending_trainer.is_some(), |b| b.gym.is_some())
        {
            self.message = cx.s("안 돼! 승부 도중에 상대에게 등을 보일 수는 없어!");
            return;
        }
        let pc = self.battle.as_ref().map(|b| &b.pc);
        if let Some(active) = self.active() {
            let run_away = active.ability_id() == Some("run-away");
            if !run_away
                && pc.is_some_and(|c| c.has("ingrain") || c.has("trap") || c.has("mean-look"))
            {
                self.message = cx.s("지금은 도망칠 수 없습니다.");
                return;
            }
            if !run_away
                && self
                    .battle
                    .as_ref()
                    .is_some_and(|b| fx::trapped(cx, active, &b.wild))
            {
                self.message = cx.s("상대의 특성 때문에 도망칠 수 없습니다.");
                return;
            }
        }
        if self.battle.is_none() && self.pending.is_none() {
            return;
        }
        let current = self.battle.clone();
        self.restore_party(cx, current.as_ref());
        self.end_battle();
        self.pending = None;
        self.pending_trainer = None;
        self.encounter_xp = 0;
        self.last_resolved_at = Some(now);
        self.message = cx.s("무사히 도망쳤다!");
    }

    /// `.capture(ball:)`; `ball` is the inventory id (`pokeBall`, `greatBall`, `ultraBall`, `masterBall`).
    pub fn capture(&mut self, cx: &Cx, ball: &str, now: i64, on_step: OnStep) {
        let Some(mut current) = self.battle.clone() else {
            return;
        };
        let Some(index) = self
            .party
            .iter()
            .position(|p| p.id == self.active && p.hp > 0)
        else {
            return;
        };
        if current.wild.hp <= 0
            || current.pending_player_switch.is_some()
            || self.inventory.quantity(ball) == 0
            || ball_tenths(ball).is_none()
        {
            return;
        }
        if current.gym.is_some() {
            let mut s = Step::new(
                &self.party[index],
                &current.wild,
                cx.t("{ball|을/를} 썼다!", &[("ball", &item_name(cx, ball))]),
            );
            s.deflected_ball = Some(ball.to_owned());
            on_step(s);
            for page in ["트레이너가 볼을 튕겨내 버렸다!", "남의 것에 손대면 도둑!"]
            {
                on_step(Step::new(&self.party[index], &current.wild, cx.s(page)));
            }
            self.prepare_context(cx, &mut current);
            combat::opponent_turn(
                cx,
                &mut self.party[index],
                &mut current,
                true,
                false,
                false,
                on_step,
            );
            self.battle = Some(current);
            self.finish_turn(cx, now, on_step);
            return;
        }
        // `canStoreCapture`: with the party and every box full no ball is thrown.
        if !self.can_store_capture() {
            return;
        }
        if let Some(reason) = self.unique_block(cx, &current.wild) {
            self.message = reason.clone();
            on_step(Step::new(&self.party[index], &current.wild, reason));
            return;
        }
        if !self.inventory.consume(ball, 1) {
            return;
        }
        current.capture_attempts += 1;
        let seed = format!("{}:{}:{}", current.random, current.capture_attempts, ball);
        let result = resolve_capture(
            current.wild.hp,
            current.wild.max_hp(),
            current.wild.base_catch_rate(cx.d),
            ball,
            current.wild.status,
            &seed,
        );
        let ball_name = item_name(cx, ball);
        let species_name = cx.d.species_display(&current.wild.species, cx.lang);
        let outcome = if result.success {
            cx.t(
                "신난다!\n{pokemon|을/를} 붙잡았다!",
                &[("pokemon", &species_name)],
            )
        } else {
            cx.s(match result.shakes {
                0 => "안돼! 포켓몬이\n볼에서 나와버렸다!",
                1 => "아쉽다!",
                2 => "아깝다!\n조금만 더 하면 잡을 수 있었는데!",
                _ => "분하다!\n조금만 더 하면 됐는데!",
            })
        };
        let mut s = Step::new(
            &self.party[index],
            &current.wild,
            cx.t("{ball|을/를} 썼다!", &[("ball", &ball_name)]),
        );
        s.capture = Some(result.clone());
        on_step(s);
        let mut s = Step::new(&self.party[index], &current.wild, outcome.clone());
        s.opponent_captured = result.success;
        on_step(s);
        if !result.success {
            self.prepare_context(cx, &mut current);
            combat::opponent_turn(
                cx,
                &mut self.party[index],
                &mut current,
                true,
                false,
                false,
                on_step,
            );
            self.battle = Some(current);
            self.finish_turn(cx, now, on_step);
            return;
        }
        self.award_experience(cx, &mut current, true, on_step);
        current.wild.capture_ball = Some(ball.to_owned());
        current.wild.restore_temporary_form();
        current.wild.restore_knocked_off_item();
        let dex = cx.d.dex(&current.wild.species);
        if let Some(d) = dex
            && cx.d.is_unique(d)
            && !self.wild_caught_unique.contains(&d)
        {
            self.wild_caught_unique.push(d);
        }
        let previous = self.battle.clone();
        self.restore_party(cx, previous.as_ref());
        let wild = current.wild.clone();
        self.record_unown_form(&wild);
        self.nickname_offer = Some(wild.id.clone());
        let mut transfer = None;
        if self.party.len() < self.party_room() {
            self.party.push(wild.clone());
        } else {
            transfer = self.store_captured(wild.clone(), now);
        }
        if let Some(d) = dex
            && !self.caught.contains(&d)
        {
            self.caught.push(d);
            let mut s = Step::new(
                &self.party[index],
                &wild,
                cx.t(
                    "{pokemon}의 데이터가 새로\n포켓몬 도감에 등록됩니다!",
                    &[("pokemon", &species_name)],
                ),
            );
            s.opponent_captured = true;
            on_step(s);
        }
        if let Some((to, previous)) = transfer {
            let name = wild
                .nickname
                .clone()
                .unwrap_or_else(|| species_name.clone());
            let line = self.transfer_message(&name, to, previous, cx.lang);
            let mut s = Step::new(&self.party[index], &wild, line);
            s.opponent_captured = true;
            on_step(s);
        }
        self.money += 50.max(wild.level * 20);
        self.end_battle();
        self.last_resolved_at = Some(now);
        self.message = outcome;
    }

    fn unique_block(&self, cx: &Cx, wild: &Fighter) -> Option<String> {
        let dex = cx.d.dex(&wild.species)?;
        if !cx.d.is_unique(dex) {
            return None;
        }
        if self
            .party
            .iter()
            .chain(self.storage.all())
            .any(|p| p.species == wild.species)
        {
            return Some(cx.s("이미 가지고 있는 포켓몬이에요."));
        }
        self.wild_caught_unique
            .contains(&dex)
            .then(|| cx.s("이미 직접 잡은 포켓몬이에요."))
    }

    /// `.useItem` in battle for medicine and PP items, reusing the field rules in `recovery.rs`.
    pub fn use_item(
        &mut self,
        cx: &Cx,
        item: &str,
        target: Option<&str>,
        move_slot: Option<usize>,
        now: i64,
        on_step: OnStep,
    ) {
        let catalog = crate::items::catalog();
        let Some(data) = catalog.iter().find(|i| i.id == item) else {
            return;
        };
        let id = target
            .map(str::to_owned)
            .unwrap_or_else(|| self.active.clone());
        let Some(index) = self.party.iter().position(|p| p.id == id) else {
            return;
        };
        if !["medicine", "pp"].contains(&data.category.as_str())
            || self
                .battle
                .as_ref()
                .is_some_and(|b| b.pending_player_switch.is_some())
        {
            self.message = cx.s("사용해도 효과가 없습니다.");
            return;
        }
        // Vitamins and PP Up work outside battle only.
        if crate::recovery::effort_stat(&data.id).is_some() || data.id == "ppUp" {
            self.message = cx.s("사용해도 효과가 없습니다.");
            return;
        }
        let before = self.party[index].clone();
        let mut party = to_party(&before);
        let name = cx.name(&before);
        let max_hp = before.max_hp().max(0) as u32;
        let Some(field_line) = crate::recovery::apply(
            data,
            &mut party,
            &name,
            max_hp,
            move_slot,
            &mut self.inventory,
            cx.lang,
        ) else {
            self.message = cx.s("사용해도 효과가 없습니다.");
            return;
        };
        let pet = &mut self.party[index];
        pet.hp = i64::from(party.hp);
        pet.status = party
            .status
            .as_deref()
            .and_then(super::fighter::Status::from_raw);
        for (m, slot) in pet.moves.iter_mut().zip(&party.moves) {
            m.pp = i64::from(slot.pp);
        }
        let Some(mut current) = self.battle.clone() else {
            self.message = field_line;
            self.settle_lead();
            return;
        };
        self.message = cx.t(
            "{pokemon}에게 {item|을/를} 사용했다!",
            &[("pokemon", &name), ("item", data.name(cx.lang))],
        );
        let Some(active_index) = self.active_index() else {
            return;
        };
        let field_hp = (index == active_index).then_some(before.hp);
        on_step(
            Step::new(
                &self.party[active_index],
                &current.wild,
                self.message.clone(),
            )
            .hp(field_hp, field_hp.map(|_| current.wild.hp)),
        );
        self.prepare_context(cx, &mut current);
        combat::opponent_turn(
            cx,
            &mut self.party[active_index],
            &mut current,
            true,
            false,
            false,
            on_step,
        );
        self.battle = Some(current);
        self.finish_turn(cx, now, on_step);
    }

    /// `playerSwitchTrapped` (BattlerCanSwitch): binding, Ingrain, Mean Look or a trapping Ability hold the active
    /// Pokémon in on a voluntary switch. A forced switch (fainted, Baton Pass) is never held in.
    pub fn player_switch_trapped(&self, cx: &Cx) -> bool {
        let (Some(current), Some(outgoing)) = (self.battle.as_ref(), self.active()) else {
            return false;
        };
        current.pending_player_switch.is_none()
            && (["ingrain", "trap", "mean-look"]
                .iter()
                .any(|k| current.pc.has(k))
                || fx::trapped(cx, outgoing, &current.wild))
    }

    /// `.switchGym(pokemonID)` in a wild battle: a free switch, a faint replacement or a Baton Pass.
    pub fn switch_to(&mut self, cx: &Cx, id: &str, now: i64, on_step: OnStep) {
        let Some(mut current) = self.battle.clone() else {
            return;
        };
        let Some(index) = self.party.iter().position(|p| p.id == id && p.hp > 0) else {
            return;
        };
        if self.active == id {
            return;
        }
        let forced = current.pending_player_switch.is_some();
        let baton = current.pending_player_switch.as_deref() == Some("baton-pass");
        // U-turn (subscript_0175_PivotMove) continues the turn like Baton Pass but passes nothing on.
        let pivot = current.pending_player_switch.as_deref() == Some("u-turn");
        let baton_opponent_acted = current.pc.get("baton-opponent-acted") == Some(1);
        if !forced
            && (current.pc.has("ingrain") || current.pc.has("trap") || current.pc.has("mean-look"))
        {
            self.message = cx.s("지금은 교대할 수 없습니다.");
            return;
        }
        if !forced
            && self
                .active()
                .is_some_and(|a| fx::trapped(cx, a, &current.wild))
        {
            self.message = cx.s("상대의 특성 때문에 교대할 수 없습니다.");
            return;
        }
        self.prepare_context(cx, &mut current);
        let mut pursuit = false;
        if !forced && let Some(old) = self.active_index() {
            pursuit =
                combat::pursuit_before_switch(cx, &mut self.party[old], &mut current, on_step);
            if self.party[old].hp == 0 {
                combat::opponent_turn(
                    cx,
                    &mut self.party[old],
                    &mut current,
                    false,
                    true,
                    false,
                    on_step,
                );
                self.battle = Some(current);
                self.finish_turn(cx, now, on_step);
                return;
            }
        }
        if let Some(old) = self.active_index() {
            if fx::effective_ability(cx, &self.party[old], &current.pc).as_deref()
                == Some("natural-cure")
            {
                self.party[old].status = None;
            }
            let outgoing = &self.party[old];
            if !baton && outgoing.hp > 0 {
                let line = if pivot {
                    pivot_message(cx, outgoing)
                } else {
                    cx.recall(outgoing, true)
                };
                let mut s = Step::new(outgoing, &current.wild, line);
                s.transition = Some(Transition::Recall(true));
                on_step(s);
            }
            self.party[old].restore_temporary_form();
        }
        for key in ["mean-look", "trap", "infatuation"] {
            current.oc.remove(key);
        }
        self.register_participant(&mut current);
        let healing_wish = current.pc.has("healing-wish");
        self.active = id.to_owned();
        current.pending_player_switch = None;
        if let Some(g) = current.gym.as_mut() {
            g.awaiting_switch = false;
        }
        if !baton {
            current.ps = Conds::default();
        }
        self.register_participant(&mut current);
        current.pc = if baton {
            control::after_baton_pass(&current.pc)
        } else {
            control::after_switch(&current.pc)
        };
        if healing_wish {
            current.pc.set("healing-wish", 1);
        }
        if baton && current.pc.has("power-trick") {
            support::swap_attack_and_defense(&mut self.party[index]);
        }
        // A replacement after a faint comes in between turns (BattleControllerPlayer_TurnEnd), so Speed Boost works
        // on its first turn.
        if forced && !baton && !pivot {
            current.pc.set(fx::SETTLED_KEY, 1);
        }
        self.party[index].battle_substitute = Some(current.pc.has("substitute-hp"));
        current.log = cx.send_out(&self.party[index], true);
        let mut s = Step::new(&self.party[index], &current.wild, current.log.clone());
        s.transition = Some(Transition::SendOut(true));
        on_step(s);
        self.apply_entry(cx, index, &mut current, on_step);
        if self.party[index].hp > 0 && (!forced || baton || pivot) {
            let replacement = if !baton && !pivot && current.link.is_some() && !pursuit {
                combat::opponent_switch_index(cx, &mut current, &self.party[index])
            } else {
                None
            };
            if let Some(replacement) = replacement {
                // Both nearby trainers switched: the accepter's Pokémon comes in, then the turn ends.
                self.switch_opponent(cx, &mut current, replacement, index, None, false, on_step);
            } else if pursuit || (baton || pivot) && baton_opponent_acted {
                combat::opponent_turn(
                    cx,
                    &mut self.party[index],
                    &mut current,
                    false,
                    true,
                    false,
                    on_step,
                );
            } else {
                combat::opponent_turn(
                    cx,
                    &mut self.party[index],
                    &mut current,
                    true,
                    baton || pivot,
                    true,
                    on_step,
                );
            }
        }
        self.battle = Some(current);
        self.finish_turn(cx, now, on_step);
    }

    /// `applyLocalEntry`.
    fn apply_entry(&mut self, cx: &Cx, index: usize, current: &mut BattleState, on_step: OnStep) {
        let mut logs = Vec::new();
        let initial = self.party[index].hp;
        control::enter(cx, &mut self.party[index], &mut current.pc, &mut logs);
        for line in logs {
            on_step(
                Step::new(&self.party[index], &current.wild, line)
                    .hp(Some(initial), Some(current.wild.hp)),
            );
        }
        if self.party[index].hp > 0 && current.pc.remove("healing-wish").is_some() {
            let before = self.party[index].hp;
            let pet = &mut self.party[index];
            pet.hp = pet.max_hp();
            pet.status = None;
            on_step(
                Step::new(pet, &current.wild, cx.s("치유소원이 이루어졌다!"))
                    .hp(Some(before), Some(current.wild.hp)),
            );
        }
        if let Some(active) = self.active().cloned() {
            combat::enter(cx, &active, current, false, on_step);
        }
    }

    fn apply_party_cures(&mut self, current: &mut BattleState) {
        // party-cure 2 is Heal Bell: BattleIOCmd_RefreshPartyStatus leaves Soundproof party members as they are.
        let cures = |pet: &Fighter, cure: i64| cure != 2 || pet.ability_id() != Some("soundproof");
        if let Some(cure) = current.pc.remove("party-cure") {
            for p in &mut self.party {
                if cures(p, cure) {
                    p.status = None;
                }
            }
            if self.active().is_none_or(|a| cures(a, cure)) {
                for key in ["sleep", "toxic", "nightmare"] {
                    current.pc.remove(key);
                }
            }
        }
        if let Some(cure) = current.oc.remove("party-cure") {
            if let Some(g) = current.gym.as_mut() {
                for p in &mut g.remaining {
                    if cures(p, cure) {
                        p.status = None;
                        g.sleep_turns.remove(&p.id);
                    }
                }
                if cure != 2 {
                    g.sleep_turns.clear();
                }
            }
            if cures(&current.wild, cure) {
                current.wild.status = None;
                for key in ["sleep", "toxic", "nightmare"] {
                    current.oc.remove(key);
                }
            }
        }
    }

    /// `applyLocalOpponentEntry`: hazards and held items, Healing Wish, then entry abilities.
    fn opponent_entry(&mut self, cx: &Cx, current: &mut BattleState, on_step: OnStep) {
        let Some(active) = self.active().cloned() else {
            return;
        };
        let mut logs = Vec::new();
        if let Some(turns) = current
            .gym
            .as_mut()
            .and_then(|g| g.sleep_turns.remove(&current.wild.id))
            && current.wild.status == Some(super::Status::Sleep)
        {
            current.oc.set("sleep", turns);
        }
        let initial = current.wild.hp;
        control::enter(cx, &mut current.wild, &mut current.oc, &mut logs);
        for line in logs {
            on_step(Step::new(&active, &current.wild, line).hp(Some(active.hp), Some(initial)));
        }
        if current.wild.hp > 0 && current.oc.remove("healing-wish").is_some() {
            let before = current.wild.hp;
            current.wild.hp = current.wild.max_hp();
            current.wild.status = None;
            on_step(
                Step::new(&active, &current.wild, cx.s("치유소원이 이루어졌다!"))
                    .hp(Some(active.hp), Some(before)),
            );
        }
        combat::enter(cx, &active, current, false, on_step);
    }

    /// The gym part of `resolveBattleReplacement`: Roar and Whirlwind bring in a random healthy member,
    /// and the leader's Baton Pass a random receiver.
    fn replace_in_gym(&mut self, cx: &Cx, current: &mut BattleState, on_step: OnStep) {
        let player_forced = current.pc.has("forced-out");
        let opponent_forced = current.oc.has("forced-out");
        // U-turn takes Baton Pass's way out, but as an ordinary switch: no stages or conditions pass on.
        let opponent_pivot = current.oc.has("u-turn");
        let opponent_baton = current.oc.has("baton-pass") || opponent_pivot;
        if !(player_forced || opponent_forced || opponent_baton) {
            return;
        }
        let mut random = Random(current.random);
        if player_forced {
            let choices: Vec<usize> = (0..self.party.len())
                .filter(|&i| self.party[i].hp > 0 && self.party[i].id != self.active)
                .collect();
            if choices.is_empty() {
                return;
            }
            // The move already announced the forced switch: the exit page only plays the transition.
            if let Some(outgoing) = self.active().filter(|a| a.hp > 0) {
                let mut s = Step::new(outgoing, &current.wild, "");
                s.transition = Some(Transition::ForcedExit(true));
                on_step(s);
            }
            if let Some(old) = self.active_index() {
                self.party[old].restore_temporary_form();
            }
            let next = choices[random.next(choices.len())];
            self.active = self.party[next].id.clone();
            current.ps = Conds::default();
            current.pc = control::after_switch(&current.pc);
            self.register_participant(current);
            let mut s = Step::new(
                &self.party[next],
                &current.wild,
                cx.send_out(&self.party[next], true),
            );
            s.transition = Some(Transition::SendOut(true));
            on_step(s);
            self.apply_entry(cx, next, current, on_step);
        }
        if (opponent_forced || opponent_baton)
            && let Some(mut g) = current.gym.take()
        {
            let choices: Vec<usize> = (0..g.remaining.len())
                .filter(|&i| g.remaining[i].hp > 0)
                .collect();
            if choices.is_empty() {
                current.gym = Some(g);
                return;
            }
            let index = choices[random.next(choices.len())];
            if !opponent_baton
                && current.wild.hp > 0
                && let Some(active) = self.active()
            {
                let mut s = Step::new(active, &current.wild, "");
                s.transition = Some(Transition::ForcedExit(false));
                on_step(s);
            }
            if opponent_pivot
                && current.wild.hp > 0
                && let Some(active) = self.active()
            {
                let mut s = Step::new(active, &current.wild, pivot_message(cx, &current.wild));
                s.transition = Some(Transition::Recall(false));
                on_step(s);
            }
            current.wild.restore_temporary_form();
            let outgoing = std::mem::replace(&mut current.wild, g.remaining.remove(index));
            g.remaining.push(outgoing);
            current.gym = Some(g);
            let passes = opponent_baton && !opponent_pivot;
            current.oc = if passes {
                control::after_baton_pass(&current.oc)
            } else {
                current.os = Conds::default();
                control::after_switch(&current.oc)
            };
            if passes && current.oc.has("power-trick") {
                support::swap_attack_and_defense(&mut current.wild);
            }
            if !opponent_baton {
                current.oc.set(fx::SETTLED_KEY, 1);
            }
            current.participants = participants_for(current);
            self.register_participant(current);
            current.wild.battle_substitute = Some(current.oc.has("substitute-hp"));
            current.log = cx.send_out(&current.wild, false);
            if let Some(active) = self.active() {
                let mut s = Step::new(active, &current.wild, current.log.clone());
                s.transition = Some(Transition::SendOut(false));
                on_step(s);
            }
            self.opponent_entry(cx, current, on_step);
        }
        current.random = random.0;
        if let Some(index) = self.active_index()
            && self.party[index].hp > 0
            && current.wild.hp > 0
        {
            combat::opponent_turn(
                cx,
                &mut self.party[index],
                current,
                false,
                true,
                false,
                on_step,
            );
        }
    }

    /// `sendOutLocalOpponent`: the leader's next Pokémon after a knockout, the best matchup against the player's.
    fn send_out_opponent(&mut self, cx: &Cx, current: &mut BattleState, now: i64, on_step: OnStep) {
        let index = self
            .active()
            .and_then(|a| combat::opponent_replacement_index(cx, current, a))
            .unwrap_or(0);
        self.send_out_opponent_at(cx, current, index, now, on_step);
    }

    fn send_out_opponent_at(
        &mut self,
        cx: &Cx,
        current: &mut BattleState,
        index: usize,
        now: i64,
        on_step: OnStep,
    ) {
        let Some(mut g) = current.gym.take() else {
            return;
        };
        let Some(active) = self.active().cloned() else {
            current.gym = Some(g);
            return;
        };
        current.pc.remove("trap");
        let healing_wish = current.oc.has("healing-wish");
        current.wild = g.remaining.remove(index);
        current.gym = Some(g);
        current.os = Conds::default();
        current.oc = control::after_switch(&current.oc);
        current.log = cx.send_out(&current.wild, false);
        if healing_wish {
            current.oc.set("healing-wish", 1);
        }
        let mut s = Step::new(&active, &current.wild, current.log.clone());
        s.transition = Some(Transition::SendOut(false));
        on_step(s);
        self.opponent_entry(cx, current, on_step);
        self.message = current.log.clone();
        if let Some(g) = current.gym.as_mut() {
            g.awaiting_switch = active.hp <= 0;
        }
        current.participants = participants_for(current);
        if active.hp > 0 {
            self.register_participant(current);
        }
        self.present_last_opponent_dialogue(cx, current, on_step);
        if active.hp <= 0 && current.wild.hp > 0 {
            current.pending_player_switch = Some("faint".into());
            self.battle = Some(current.clone());
        } else if current.wild.hp == 0 {
            self.battle = Some(current.clone());
            self.finish_turn_inner(cx, current, now, on_step);
        } else {
            self.battle = Some(current.clone());
        }
    }

    /// The gym branch of `finishLocalTurn` after a knockout: the next member, or the leader's defeat.
    fn finish_gym_knockout(
        &mut self,
        cx: &Cx,
        current: &mut BattleState,
        now: i64,
        on_step: OnStep,
    ) {
        let Some(g) = current.gym.clone() else {
            return;
        };
        if !g.remaining.is_empty() {
            self.send_out_opponent(cx, current, now, on_step);
            return;
        }
        let Some(active) = self.active().cloned() else {
            return;
        };
        if g.special.is_some() {
            // `FRIENDSHIP_EVENT_LEAGUE_BATTLE` after Red, Green, a leader or the league.
            for p in &mut self.party {
                p.change_friendship(cx.d, (3, 2, 1));
            }
            self.finish_scripted_victory(cx, current, now, on_step);
            self.money =
                MAXIMUM_MONEY.min(self.money + adv::pay_day_money(&current.pc, &current.oc));
            self.end_battle();
            self.last_resolved_at = Some(now);
            return;
        }
        if let Some(class) = g.trainer_class() {
            // BattleWin: win line, the trainer slides back in with TRMSG_LOSE, then CalcPrizeMoney. No party heal.
            let prize = class.prize(current.wild.level);
            self.money = MAXIMUM_MONEY.min(self.money + prize);
            let name = class.name(cx.lang);
            let won = cx.t("{trainer}에게 승리했다!", &[("trainer", &name)]);
            let prize_line = cx.t(
                "상금으로 {prize}원을 손에 넣었다!",
                &[("prize", &prize.to_string())],
            );
            on_step(Step::new(&active, &current.wild, &won));
            for (i, line) in class.lose_pages(cx.lang).iter().enumerate() {
                let mut s = Step::new(&active, &current.wild, line);
                s.trainer_appearance = Some(if i == 0 {
                    super::TrainerAppearance::Entering
                } else {
                    super::TrainerAppearance::Standing
                });
                on_step(s);
            }
            let mut s = Step::new(&active, &current.wild, &prize_line);
            s.trainer_appearance = Some(super::TrainerAppearance::Standing);
            on_step(s);
            self.message = format!("{won}\n{prize_line}");
        }
        // `FRIENDSHIP_EVENT_LEAGUE_BATTLE`: every party Pokémon after beating a leader, Red or Green.
        if g.trainer_class().is_none() {
            for p in &mut self.party {
                p.change_friendship(cx.d, (3, 2, 1));
            }
        }
        let Some(badge) = g.badge else {
            self.money =
                MAXIMUM_MONEY.min(self.money + adv::pay_day_money(&current.pc, &current.oc));
            self.end_battle();
            self.last_resolved_at = Some(now);
            return;
        };
        if g.rematch {
            self.rematch_wins.insert(badge.raw().to_owned(), now);
            // A rematch pays the prize only; the badge, TM and first-win rewards stay with the first battle.
            let prize = gym::rematch::prize(badge);
            self.money = MAXIMUM_MONEY.min(self.money + prize);
            self.message = cx.t(
                "{leaderName}에게 승리했다!\n상금으로 {prize}원을 손에 넣었다!",
                &[
                    ("leaderName", &badge.leader_name(cx.lang)),
                    ("prize", &prize.to_string()),
                ],
            );
        }
        if g.rematch || self.apply_gym_victory(cx, badge, now) {
            self.recover_party(cx, current);
            for (i, page) in self.message.split('\n').enumerate() {
                let mut s = Step::new(&active, &current.wild, page);
                s.trainer_appearance = match i {
                    0 => None,
                    1 => Some(super::TrainerAppearance::Entering),
                    _ => Some(super::TrainerAppearance::Standing),
                };
                on_step(s);
            }
        }
        self.money = MAXIMUM_MONEY.min(self.money + adv::pay_day_money(&current.pc, &current.oc));
        self.end_battle();
        self.last_resolved_at = Some(now);
    }

    /// `lowerFriendshipOnFaint`: FAINT_SMALL, or FAINT_LARGE when the opponent is 30+ levels higher
    /// (`AdjustFriendshipOnBattleFaint`).
    fn lower_friendship_on_faint(&mut self, cx: &Cx, id: &str, opponent_level: i64) {
        if let Some(p) = self.party.iter_mut().find(|p| p.id == id) {
            let step = if opponent_level - p.level >= 30 {
                (-5, -5, -10)
            } else {
                (-1, -1, -1)
            };
            p.change_friendship(cx.d, step);
        }
    }

    /// `applyGymBattleResult` (victory) plus the BattleWin rewards: badge, prize, TM, Exp. Share and the
    /// Master Ball for the eighth badge. Leaves the payout text in `message`.
    fn apply_gym_victory(&mut self, cx: &Cx, badge: GymBadge, now: i64) -> bool {
        if GymBadge::next(self.badges.max(0) as u32) != Some(badge) {
            return false;
        }
        self.badges += 1;
        self.badge_dates.push(now);
        let expected_share = badge == GymBadge::Thunder && !self.received_exp_share;
        if expected_share {
            self.received_exp_share = true;
            self.inventory.add("expShare", 1);
        }
        let prize = badge.prize();
        self.money = MAXIMUM_MONEY.min(self.money + prize);
        self.inventory.add(badge.machine(), 1);
        let mut message = cx.t(
            "{leaderName}에게 승리했다!\n{victoryDialogue}\n상금으로 {prize}원을 손에 넣었다!\n{badge|을/를} 받았다!",
            &[
                ("leaderName", &badge.leader_name(cx.lang)),
                ("victoryDialogue", &badge.victory_dialogue(cx.lang)),
                ("prize", &prize.to_string()),
                ("badge", &badge.badge_name(cx.lang)),
            ],
        );
        message += "\n";
        message += &cx.t(
            "{item|을/를} 받았다!",
            &[("item", &item_name(cx, badge.machine()))],
        );
        if badge == GymBadge::Earth {
            self.inventory.add("masterBall", 1);
            message += "\n";
            message += &cx.s("비주기: 여덟 배지를 모두 모았군. 이 마스터볼을 받아라.");
            message += "\n";
            message += &cx.s("마스터볼을 얻었다!");
            message += "\n";
            message += &cx.s("관장들이 한층 강해진 포켓몬으로 재대결을 기다린다는 소문이 들린다…");
            message += "\n";
            message += &cx.s("어딘가에 무시무시하게 강한 트레이너가 나타났다는 소문이 들린다…");
        }
        if expected_share {
            message += "\n";
            message += &cx.t(
                "{item|을/를} 손에 넣었다!",
                &[("item", &item_name(cx, "expShare"))],
            );
        }
        self.message = message;
        true
    }

    /// `recoverLocalBattleParty`.
    pub(super) fn recover_party(&mut self, cx: &Cx, current: &BattleState) {
        self.restore_party(cx, Some(current));
        for p in &mut self.party {
            p.hp = p.max_hp();
            p.status = None;
            p.battle_substitute = Some(false);
            for m in &mut p.moves {
                m.pp = m.max_pp;
            }
        }
    }

    /// `finishLocalTurn` for a wild battle.
    pub(super) fn finish_turn(&mut self, cx: &Cx, now: i64, on_step: OnStep) {
        let Some(mut current) = self.battle.clone() else {
            return;
        };
        self.finish_turn_inner(cx, &mut current, now, on_step);
        if self.battle.is_none() {
            self.restore_party(cx, Some(&current));
            if self.active().is_some_and(|a| a.hp == 0)
                && let Some(next) = self.next_healthy()
            {
                self.active = next;
            }
        }
    }

    fn finish_turn_inner(&mut self, cx: &Cx, current: &mut BattleState, now: i64, on_step: OnStep) {
        self.apply_party_cures(current);
        self.message = current.log.clone();
        if !self.party.iter().any(|p| p.hp > 0) {
            self.resolve_defeat(cx, current, now, false, on_step);
            return;
        }
        for pass in ["baton-pass", "u-turn"] {
            if current.pc.has(pass) {
                current.pending_player_switch = Some(pass.into());
                self.battle = Some(current.clone());
                return;
            }
        }
        if current.gym.is_some() {
            self.replace_in_gym(cx, current, on_step);
        } else if current.pc.has("forced-out")
            || current.oc.has("forced-out")
            || current.oc.has("baton-pass")
            || current.oc.has("u-turn")
        {
            self.end_battle();
            self.last_resolved_at = Some(now);
            self.message = cx.s("배틀을 마쳤다!");
            return;
        }
        let Some(active) = self.active().cloned() else {
            return;
        };
        if current.pc.has("escaped") || current.oc.has("escaped") {
            // Only a roamer's run can follow the lead fainting from its own move; it still counts as a faint.
            if active.hp <= 0 {
                self.lower_friendship_on_faint(cx, &active.id, current.wild.level);
                let mut s = Step::new(
                    &active,
                    &current.wild,
                    cx.t(
                        "{pokemon|은/는} 쓰러졌다!",
                        &[("pokemon", &cx.name(&active))],
                    ),
                );
                s.fainted_side_is_player = Some(true);
                on_step(s);
            }
            self.end_battle();
            self.last_resolved_at = Some(now);
            self.message = current
                .log
                .split('\n')
                .next_back()
                .map_or_else(|| cx.s("무사히 도망쳤다!"), str::to_owned);
            return;
        }
        if current.wild.hp > 0 {
            self.present_last_opponent_dialogue(cx, current, on_step);
            self.battle = Some(current.clone());
        }
        if active.hp <= 0 && self.party.iter().any(|p| p.hp > 0) {
            self.lower_friendship_on_faint(cx, &active.id, current.wild.level);
            let mut s = Step::new(
                &active,
                &current.wild,
                cx.t(
                    "{pokemon|은/는} 쓰러졌다!",
                    &[("pokemon", &cx.name(&active))],
                ),
            );
            s.fainted_side_is_player = Some(true);
            on_step(s);
            if current.wild.hp > 0 {
                current.pending_player_switch = Some("faint".into());
                if let Some(g) = current.gym.as_mut() {
                    g.awaiting_switch = true;
                }
                self.battle = Some(current.clone());
                return;
            }
        }
        if current.wild.hp != 0 {
            if active.hp <= 0
                && let Some(g) = current.gym.as_mut()
            {
                g.awaiting_switch = true;
            }
            self.battle = Some(current.clone());
            return;
        }
        self.award_experience(cx, current, false, on_step);
        if let Some(index) = self.active_index()
            && current.pc.has(combat::DEFERRED_END_OF_TURN)
        {
            let before = self.party[index].hp;
            combat::finish_deferred_end_of_turn(cx, &mut self.party[index], current, on_step);
            if !self.party.iter().any(|p| p.hp > 0) {
                self.resolve_defeat(cx, current, now, false, on_step);
                return;
            }
            if before > 0 && self.party[index].hp == 0 {
                let id = self.party[index].id.clone();
                self.lower_friendship_on_faint(cx, &id, current.wild.level);
                let fainted = &self.party[index];
                let mut s = Step::new(
                    fainted,
                    &current.wild,
                    cx.t(
                        "{pokemon|은/는} 쓰러졌다!",
                        &[("pokemon", &cx.name(fainted))],
                    ),
                );
                s.fainted_side_is_player = Some(true);
                on_step(s);
            }
        }
        if current.link.is_some() {
            // Nearby battle: the accepter picks the next Pokémon (and the requester too after a double knockout).
            // Otherwise the accepter is out of Pokémon: keep the state for the result.
            if current
                .gym
                .as_ref()
                .is_some_and(|g| g.remaining.iter().any(|p| p.hp > 0))
            {
                current.pending_opponent_switch = Some("faint".into());
                if self.active().is_some_and(|a| a.hp <= 0) {
                    current.pending_player_switch = Some("faint".into());
                    if let Some(g) = current.gym.as_mut() {
                        g.awaiting_switch = true;
                    }
                }
            }
            self.battle = Some(current.clone());
            return;
        }
        if current.gym.is_some() {
            self.finish_gym_knockout(cx, current, now, on_step);
            return;
        }
        self.money += adv::pay_day_money(&current.pc, &current.oc);
        self.money += 50.max(current.wild.level * 20);
        let mut drop = Random(current.random);
        self.end_battle();
        self.last_resolved_at = Some(now);
        self.message = cx.s("야생 포켓몬과의 배틀에서 승리했다!");
        if drop.next(15) == 0 {
            self.inventory.add("heartScale", 1);
            let name = item_name(cx, "heartScale");
            self.message += "\n";
            self.message += &cx.t("{item|을/를} 손에 넣었다!", &[("item", &name)]);
        }
    }

    /// `resolveLocalDefeat` (not forfeited, wild).
    fn resolve_defeat(
        &mut self,
        cx: &Cx,
        current: &BattleState,
        now: i64,
        forfeited: bool,
        on_step: OnStep,
    ) {
        let Some(outgoing) = self.active().cloned() else {
            return;
        };
        if current.link.is_some() {
            // Nearby battle: the result is read from the kept state; no prize, blackout or recovery.
            let mut s = Step::new(
                &outgoing,
                &current.wild,
                cx.t(
                    "{pokemon|은/는} 쓰러졌다!",
                    &[("pokemon", &cx.name(&outgoing))],
                ),
            );
            s.fainted_side_is_player = Some(true);
            on_step(s);
            self.battle = Some(current.clone());
            return;
        }
        let mut winner = None;
        let page = |text: String,
                    stage: Option<DefeatStage>,
                    winner: Option<super::TrainerAppearance>,
                    on_step: &mut dyn FnMut(Step)| {
            let mut s = Step::new(&outgoing, &current.wild, text);
            s.defeat_stage = stage;
            s.trainer_appearance = if matches!(
                stage,
                Some(DefeatStage::Rescue | DefeatStage::RescueExit | DefeatStage::Recovered)
            ) {
                None
            } else {
                winner
            };
            on_step(s);
        };
        if !forfeited {
            self.lower_friendship_on_faint(cx, &outgoing.id, current.wild.level);
            let mut s = Step::new(
                &outgoing,
                &current.wild,
                cx.t(
                    "{pokemon|은/는} 쓰러졌다!",
                    &[("pokemon", &cx.name(&outgoing))],
                ),
            );
            s.fainted_side_is_player = Some(true);
            on_step(s);
            page(
                cx.s("더 이상 싸울 수 있는 포켓몬이 없다!"),
                None,
                winner,
                on_step,
            );
        }
        if current
            .gym
            .as_ref()
            .and_then(|g| super::johto::JohtoBoss::from_raw(&g.id()))
            .is_some_and(|b| b != super::johto::JohtoBoss::Silver)
        {
            self.league_wins = Some(0);
        }
        winner = self.scripted_defeat_pages(cx, current, &outgoing, on_step);
        // A rematch is optional and pays only a prize, so losing it costs nothing (2026-11-24 user decision).
        let loss = if current.gym.as_ref().is_some_and(|g| g.rematch) {
            0
        } else {
            self.defeat_loss()
        };
        self.money -= loss;
        if loss > 0 {
            let source = if current.gym.is_some() {
                "상금으로 {loss}원을 건네주었다!"
            } else {
                "당황해서\n{loss}원을 떨어뜨렸다!"
            };
            page(
                cx.t(source, &[("loss", &loss.to_string())]),
                None,
                winner,
                on_step,
            );
        }
        page("…… ……".into(), None, winner, on_step);
        page(
            "…… ……".into(),
            Some(DefeatStage::SceneFade),
            winner,
            on_step,
        );
        page(
            cx.s("눈앞이 깜깜해졌다!"),
            Some(DefeatStage::Blackout),
            winner,
            on_step,
        );
        page(
            cx.s("눈앞이 깜깜해졌다!"),
            Some(DefeatStage::ExitFade),
            winner,
            on_step,
        );
        if forfeited {
            // Spec 2026-12-09-gym-forfeit-keeps-damage: no Pokémon Center pages and no recovery.
            self.restore_party(cx, Some(current));
            for p in &mut self.party {
                p.battle_substitute = Some(false);
            }
            self.end_battle();
            if self.active().is_some_and(|a| a.hp == 0)
                && let Some(next) = self.next_healthy()
            {
                self.active = next;
            }
            self.pending = None;
            self.pending_trainer = None;
            self.encounter_xp = 0;
            self.encounter_remainder = 0;
            self.last_resolved_at = Some(now);
            self.message = cx.s("체육관 도전을 마쳤습니다.");
            return;
        }
        let rescue = cx.s("상처 입고 쓰러진\n포켓몬을 보호하며\n포켓몬센터로\n서둘러 돌아왔다…");
        page(rescue.clone(), Some(DefeatStage::Rescue), winner, on_step);
        page(rescue, Some(DefeatStage::RescueExit), winner, on_step);
        self.recover_party(cx, current);
        self.end_battle();
        self.pending = None;
        self.pending_trainer = None;
        self.encounter_xp = 0;
        self.encounter_remainder = 0;
        self.last_resolved_at = Some(now);
        self.message = cx.s("포켓몬의 체력이\n모두 회복되었다!");
        if let Some(recovered) = self.active() {
            let mut s = Step::new(recovered, &current.wild, self.message.clone());
            s.defeat_stage = Some(DefeatStage::Recovered);
            on_step(s);
        }
    }

    /// `awardOpponentExperience` for a wild battle.
    fn award_experience(
        &mut self,
        cx: &Cx,
        battle: &mut BattleState,
        captured: bool,
        on_step: OnStep,
    ) {
        if !(captured || battle.wild.hp == 0) || battle.awarded.contains(&battle.wild.id) {
            return;
        }
        let Some(active) = self.active().cloned() else {
            return;
        };
        battle.awarded.push(battle.wild.id.clone());
        self.register_participant(battle);
        let participants: Vec<usize> = (0..self.party.len())
            .filter(|&i| self.party[i].hp > 0 && battle.participants.contains(&self.party[i].id))
            .collect();
        if !captured {
            let mut s = Step::new(
                &active,
                &battle.wild,
                cx.t(
                    "{pokemon|은/는} 쓰러졌다!",
                    &[("pokemon", &cx.name(&battle.wild))],
                ),
            );
            s.fainted_side_is_player = Some(false);
            on_step(s);
        }
        // Nearby battles award no experience (and so no level-up, learning or evolution).
        if battle.link.is_some() {
            return;
        }
        let Some(dex) = battle
            .wild
            .stats
            .as_ref()
            .map(|s| s.dex)
            .or_else(|| cx.d.dex(&battle.wild.species))
        else {
            return;
        };
        let holders: Vec<usize> = (0..self.party.len())
            .filter(|&i| {
                self.party[i].hp > 0
                    && self.party[i]
                        .held_item
                        .as_ref()
                        .or(self.party[i].knocked_off_item.as_ref())
                        .map(String::as_str)
                        == Some("exp-share")
            })
            .collect();
        let capture_hp = captured.then(|| (battle.wild.hp, battle.wild.max_hp()));
        // Gym leaders keep HGSS's trainer ×1.5, applied once to the summed shares; gauge trainers give the wild
        // 1.25× (user decision 2026-12-04).
        let trainer = battle.gym.as_ref().is_some_and(|g| g.trainer.is_none());
        let share = |count: usize| {
            if count == 0 {
                0
            } else {
                experience_share(
                    cx,
                    dex,
                    battle.wild.level,
                    count as i64,
                    capture_hp,
                    !holders.is_empty(),
                    trainer,
                )
            }
        };
        let (battler_share, holder_share) = (share(participants.len()), share(holders.len()));
        let recipients: Vec<usize> = (0..self.party.len())
            .filter(|i| participants.contains(i) || holders.contains(i))
            .collect();
        if !captured && let Some(extra) = cx.d.extra(dex) {
            for &i in &recipients {
                self.party[i].gain_effort(extra.effort);
            }
        }
        for &index in &recipients {
            let amount = if participants.contains(&index) {
                battler_share
            } else {
                0
            } + if holders.contains(&index) {
                holder_share
            } else {
                0
            };
            let amount = if trainer { amount * 150 / 100 } else { amount };
            if amount <= 0 {
                continue;
            }
            let mut initial = self.party[index].clone();
            initial.restore_temporary_form();
            let Some((raw, initial_exp, final_exp, initial_level, final_level)) =
                self.party[index].grant_experience(cx.d, amount)
            else {
                continue;
            };
            let Some(displayed) = self.active().cloned() else {
                continue;
            };
            let pet = self.party[index].clone();
            let name = cx.name(&pet);
            let recipient = |level: i64, experience: i64| -> Fighter {
                let mut snapshot = pet.clone();
                snapshot.restore_temporary_form();
                let values = stats_at(cx, &snapshot, level);
                snapshot.level = level;
                snapshot.experience = experience;
                if let Some(stats) = snapshot.stats.as_mut() {
                    stats.values = values;
                    snapshot.hp = snapshot
                        .max_hp()
                        .min(initial.hp + 0.max(snapshot.max_hp() - initial.max_hp()));
                }
                snapshot
            };
            let mut st = (initial_exp, initial_level, false);
            let experience_page =
                |st: &mut (i64, i64, bool),
                 through: i64,
                 level: i64,
                 on_step: &mut dyn FnMut(Step)| {
                    let (previous_exp, previous_level, announced) = *st;
                    let message = if announced {
                        String::new()
                    } else {
                        cx.t(
                            "{name|은/는}\n{experience}의 경험치를 얻었다!",
                            &[("name", &name), ("experience", &raw.to_string())],
                        )
                    };
                    let mut s = Step::new(&displayed, &battle.wild, message);
                    s.experience = Some(ExperiencePage {
                        raw: if announced { 0 } else { raw },
                        initial_experience: previous_exp,
                        final_experience: through,
                        initial_level: previous_level,
                        final_level: level,
                    });
                    s.opponent_captured = captured;
                    s.experience_recipient = Some(recipient(level, through));
                    on_step(s);
                    *st = (through, level, true);
                };
            let mut emitted: Vec<i64> = Vec::new();
            if final_level > initial_level {
                for level in initial_level + 1..=final_level {
                    experience_page(&mut st, level * 100, level, on_step);
                    let message = cx.t(
                        "{name|은/는}\n레벨 {level|이/가} 되었다!",
                        &[("name", &name), ("level", &level.to_string())],
                    );
                    let mut s = Step::new(&displayed, &battle.wild, message.clone());
                    s.opponent_captured = captured;
                    s.experience_recipient = Some(recipient(level, level * 100));
                    s.experience_display_level = Some(level);
                    on_step(s.clone());
                    for totals in [false, true] {
                        let values = stats_at(cx, &pet, level);
                        let gains = if totals {
                            values
                        } else {
                            let lower = stats_at(cx, &pet, level - 1);
                            std::array::from_fn(|i| values[i] - lower[i])
                        };
                        let mut t = s.clone();
                        t.level_up = Some((gains, totals));
                        on_step(t);
                    }
                    let learnset =
                        cx.d.catalog
                            .species(&pet.species)
                            .map(|e| e.learnset.clone())
                            .unwrap_or_default();
                    for &id in pet.learning.as_ref().map_or(&Vec::new(), |l| &l.1) {
                        let learn_level = learnset
                            .iter()
                            .find(|(_, m)| i64::from(*m) == id)
                            .map_or(0, |(l, _)| i64::from(*l));
                        if emitted.contains(&id) || learn_level > level {
                            continue;
                        }
                        emitted.push(id);
                        let mv = cx.d.move_name(Some(id), "", cx.lang);
                        let mut t = Step::new(
                            &displayed,
                            &battle.wild,
                            cx.t(
                                "{pokemon|은/는} 새로 {move|을/를} 배우고 싶다!",
                                &[("pokemon", &name), ("move", &mv)],
                            ),
                        );
                        t.opponent_captured = captured;
                        t.experience_recipient = Some(recipient(level, level * 100));
                        t.experience_display_level = Some(level);
                        t.learning_move = Some(id);
                        on_step(t);
                    }
                }
            }
            if !st.2 || st.0 < final_exp {
                experience_page(&mut st, final_exp, final_level, on_step);
            }
        }
    }
}

/// `LocalBattleLevelUp`'s stats at a level.
fn stats_at(cx: &Cx, pet: &Fighter, level: i64) -> [i64; 6] {
    let mut snapshot = pet.clone();
    snapshot.restore_temporary_form();
    snapshot.level = level;
    snapshot.experience = level * 100;
    snapshot.refresh_stats(cx.d, &mut Random(0), None, None);
    snapshot.stats.map_or([0; 6], |s| s.values)
}

fn to_party(f: &Fighter) -> PartyPokemon {
    PartyPokemon {
        id: f.id.clone(),
        ivs: [0; 6],
        nature: String::new(),
        ability_slot: 0,
        hp: f.hp.max(0) as u32,
        moves: f
            .moves
            .iter()
            .map(|m| MoveSlot {
                id: m.id.unwrap_or(0) as u16,
                pp: m.pp.clamp(0, 255) as u8,
                max_pp: m.max_pp.clamp(0, 255) as u8,
            })
            .collect(),
        processed_moves: Vec::new(),
        pending_moves: Vec::new(),
        nickname: None,
        held_item: None,
        status: f.status.map(|s| s.raw().to_owned()),
        ..PartyPokemon::default()
    }
}

/// `LocalPokemonTransition.pivotMessage`: U-turn's return (msg_0197_01067). The app has no player name to show, so
/// it names the trainer generically on both sides.
fn pivot_message(cx: &Cx, pokemon: &Fighter) -> String {
    cx.t(
        "{pokemon|은/는} 트레이너에게 돌아갔다!",
        &[("pokemon", &cx.name(pokemon))],
    )
}

pub(super) fn item_name(cx: &Cx, id: &str) -> String {
    crate::items::catalog()
        .into_iter()
        .find(|i| i.id == id)
        .map_or_else(|| id.to_owned(), |i| i.name(cx.lang).to_owned())
}

/// `LocalDefeatPolicy.moneyLoss`.
/// HGSS CalcMoneyLoss: highest party level × 4 × sBadgePenalty, capped at the current wallet balance.
pub fn defeat_money_loss(highest_level: i64, badges: i64, money: i64) -> i64 {
    const FACTORS: [i64; 9] = [2, 4, 6, 9, 12, 16, 20, 25, 30];
    money
        .max(0)
        .min(highest_level.clamp(0, 100) * 4 * FACTORS[badges.clamp(0, 8) as usize])
}

/// `BattleExperiencePolicy.share` for a wild opponent.
pub fn experience_share(
    cx: &Cx,
    dex: u32,
    level: i64,
    participants: i64,
    capture_hp: Option<(i64, i64)>,
    halved: bool,
    trainer: bool,
) -> i64 {
    let Some(extra) = cx.d.extra(dex) else {
        return 0;
    };
    if !(1..=100).contains(&level) || participants <= 0 {
        return 0;
    }
    let divisor = if halved { 2 } else { 1 };
    let total = extra.base_experience * level / 7;
    if trainer {
        // HGSS truncates the share before the trainer multiplier, which the caller applies.
        return 1.max(total / divisor / participants);
    }
    let wild_total = total * 125 / 100 / divisor;
    if let Some((current, maximum)) = capture_hp {
        if current <= 0 || current >= maximum {
            return 0;
        }
        let share =
            wild_total as f64 * (maximum - current) as f64 / (maximum as f64 * participants as f64);
        return 1.max(share.round() as i64);
    }
    1.max((wild_total + participants / 2) / participants)
}

fn ball_tenths(ball: &str) -> Option<i64> {
    match ball {
        "pokeBall" => Some(10),
        "greatBall" => Some(15),
        "ultraBall" => Some(20),
        "masterBall" => Some(0),
        _ => None,
    }
}

fn integer_sqrt(value: i64) -> i64 {
    if value <= 0 {
        return 0;
    }
    let (mut lower, mut upper, mut answer) = (1, value.min(65_536), 0);
    while lower <= upper {
        let middle = lower + (upper - lower) / 2;
        if middle <= value / middle {
            answer = middle;
            lower = middle + 1;
        } else {
            upper = middle - 1;
        }
    }
    answer
}

/// `CapturePolicy.modifiedCatchValue`.
pub fn modified_catch_value(
    current_hp: i64,
    max_hp: i64,
    base_rate: i64,
    ball: &str,
    status: Option<super::fighter::Status>,
) -> i64 {
    use super::fighter::Status;
    if max_hp <= 0 || current_hp <= 0 {
        return 0;
    }
    if ball == "masterBall" {
        return 255;
    }
    let Some(multiplier) = ball_tenths(ball).filter(|_| base_rate > 0) else {
        return 0;
    };
    let three = max_hp * 3;
    let lost = three - current_hp * 2;
    let mut value = (base_rate.min(255) * multiplier / 10) * lost.max(0) / three;
    match status {
        Some(Status::Sleep | Status::Freeze) => value *= 2,
        Some(_) => value = value * 15 / 10,
        None => {}
    }
    value
}

/// `CapturePolicy.shakeThreshold`.
pub fn shake_threshold(value: i64) -> i64 {
    if value <= 0 {
        return 0;
    }
    if value >= 255 {
        return 65_536;
    }
    let first = integer_sqrt(16_711_680 / value);
    if first <= 0 {
        return 0;
    }
    let fourth = integer_sqrt(first);
    if fourth <= 0 {
        return 0;
    }
    65_536.min(1_048_560 / fourth)
}

/// `CapturePolicy.resolve` with its FNV-1a seed.
pub fn resolve_capture(
    current_hp: i64,
    max_hp: i64,
    base_rate: i64,
    ball: &str,
    status: Option<super::fighter::Status>,
    seed: &str,
) -> CaptureResult {
    let value = modified_catch_value(current_hp, max_hp, base_rate, ball, status);
    let threshold = shake_threshold(value);
    if value <= 0 {
        return CaptureResult {
            ball: ball.into(),
            success: false,
            shakes: 0,
            chance: 0.0,
        };
    }
    if value >= 255 {
        return CaptureResult {
            ball: ball.into(),
            success: true,
            shakes: 4,
            chance: 1.0,
        };
    }
    let hash = seed.bytes().fold(1_469_598_103_934_665_603u64, |h, b| {
        (h ^ u64::from(b)).wrapping_mul(1_099_511_628_211)
    });
    let mut random = Random(hash);
    let rolls: Vec<i64> = (0..4).map(|_| random.next(65_536) as i64).collect();
    let shakes = rolls.iter().take_while(|&&r| r < threshold).count();
    CaptureResult {
        ball: ball.into(),
        success: shakes == 4,
        shakes,
        chance: (threshold as f64 / 65_536.0).powi(4),
    }
}

/// `experienceParticipantsByOpponent[wild.id] ?? []`.
fn participants_for(battle: &BattleState) -> Vec<String> {
    battle
        .participants_by_opponent
        .as_ref()
        .and_then(|by| by.get(&battle.wild.id))
        .cloned()
        .unwrap_or_default()
}
