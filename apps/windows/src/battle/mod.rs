//! The local wild battle domain ported from macOS `PetDomain` (W4). See `docs/plans/2026-12-12-windows-macos-ui-parity.md`.
//!
//! `Trainer` (macOS `TrainerGame`'s battle part) is what the UI drives: `apply_tokens` / `apply_desktop_seconds`
//! fill the encounter gauge and create a wild encounter, `start_battle`, `strike`, `capture`, `run_away`,
//! `use_item` and `switch_to` play a turn and return its `Step`s (macOS `LocalBattleStep`) for the dialogue.
//! Random draws use the same SplitMix64 stream as macOS, so a seed gives the same battle on both.

pub mod combat;
pub mod data;
pub mod dialogue;
pub mod effects;
pub mod egg;
pub mod encounter;
pub mod fighter;
pub mod game;
pub mod gym;
pub mod held;
pub mod johto;
pub mod link;
pub mod support;
pub mod trainers;
pub mod unown;

pub use data::Data;
pub use fighter::{BMove, Fighter, Status};
pub use game::{BattleState, Trainer};

use crate::l10n::Language;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// macOS `[String: Int]` battle conditions and stat stages.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Conds(pub BTreeMap<String, i64>);

impl Conds {
    pub fn get(&self, key: &str) -> Option<i64> {
        self.0.get(key).copied()
    }
    pub fn has(&self, key: &str) -> bool {
        self.0.contains_key(key)
    }
    /// `conditions[key, default: 0]`.
    pub fn d(&self, key: &str) -> i64 {
        self.get(key).unwrap_or(0)
    }
    pub fn set(&mut self, key: &str, value: i64) {
        self.0.insert(key.to_owned(), value);
    }
    /// `conditions[key] = value` with an optional value.
    pub fn put(&mut self, key: &str, value: Option<i64>) {
        match value {
            Some(v) => self.set(key, v),
            None => {
                self.0.remove(key);
            }
        }
    }
    pub fn remove(&mut self, key: &str) -> Option<i64> {
        self.0.remove(key)
    }
    pub fn add(&mut self, key: &str, amount: i64) {
        let v = self.d(key) + amount;
        self.set(key, v);
    }
}

/// What every rule needs: the data and the language of the battle text.
pub struct Cx<'a> {
    pub d: &'a Data,
    pub lang: Language,
    /// A nearby battle (`isLink`): the trainer side may swap and steal items like the player.
    pub link: bool,
    /// `LinkBattleViewpoint.mirrored`: the accepter's app writes the text with the requester's side as the foe.
    /// Only text reads it, so both apps stay identical.
    pub mirrored: bool,
    /// `LinkBattleViewpoint.foeName`: the viewer's opponent in a nearby battle.
    pub foe: Option<&'a str>,
}

impl Cx<'_> {
    pub fn t(&self, source: &str, values: &[(&str, &str)]) -> String {
        self.lang.t(source, values)
    }
    pub fn s(&self, source: &str) -> String {
        self.lang.s(source)
    }
    pub fn name(&self, f: &Fighter) -> String {
        f.name(self.d, self.lang)
    }
    /// `LocalPokemonTransition.sendOutMessage`: the foe's send-out names the other trainer in a nearby battle.
    pub fn send_out(&self, f: &Fighter, is_player: bool) -> String {
        let name = self.name(f);
        if is_player != self.mirrored {
            return self.t("{pokemon}, 나와라!", &[("pokemon", &name)]);
        }
        match self.foe {
            Some(foe) => self.t(
                "{name|이/가} {pokemon|을/를} 내보냈다!",
                &[("name", foe), ("pokemon", &name)],
            ),
            None => self.t("{pokemon|이/가} 나왔다!", &[("pokemon", &name)]),
        }
    }
    /// `LocalPokemonTransition.recallMessage`.
    pub fn recall(&self, f: &Fighter, is_player: bool) -> String {
        let name = self.name(f);
        match self.foe {
            Some(foe) if is_player == self.mirrored => self.t(
                "{name|은/는} {pokemon|을/를} 불러들였다!",
                &[("name", foe), ("pokemon", &name)],
            ),
            _ => self.t("잘했어! {pokemon}, 돌아와!", &[("pokemon", &name)]),
        }
    }
    pub fn move_name(&self, m: &BMove) -> String {
        self.d.move_name(m.id, &m.name, self.lang)
    }
    /// `LocalBattleCatalog.types`.
    pub fn types(&self, f: &Fighter) -> Vec<String> {
        if let Some(t) = &f.battle_types {
            return t.clone();
        }
        self.d
            .dex(&f.species)
            .map(|dex| self.d.species_types(dex))
            .unwrap_or_default()
    }
}

/// `LocalBattleStatChange`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StatChange {
    pub is_player: bool,
    pub stat: String,
    pub amount: i64,
}

pub const STATS: [&str; 7] = [
    "attack",
    "defense",
    "special-attack",
    "special-defense",
    "speed",
    "accuracy",
    "evasion",
];

impl StatChange {
    pub fn name(cx: &Cx, stat: &str) -> String {
        match stat {
            "attack" => cx.s("공격"),
            "defense" => cx.s("방어"),
            "special-attack" => cx.s("특수공격"),
            "special-defense" => cx.s("특수방어"),
            "speed" => cx.s("스피드"),
            "accuracy" => cx.s("명중률"),
            "evasion" => cx.s("회피율"),
            _ => stat.to_owned(),
        }
    }

    pub fn message(&self, cx: &Cx, pokemon: &str) -> String {
        let magnitude = self.amount.abs();
        let verb = if self.amount > 0 {
            cx.s(match magnitude {
                3.. => "매우 크게 올라갔다!",
                2 => "크게 올라갔다!",
                _ => "올라갔다!",
            })
        } else {
            cx.s(match magnitude {
                3.. => "매우 크게 떨어졌다!",
                2 => "크게 떨어졌다!",
                _ => "떨어졌다!",
            })
        };
        let stat = Self::name(cx, &self.stat);
        cx.t(
            "{pokemon}의 {stat|이/가} {verb}",
            &[("pokemon", pokemon), ("stat", &stat), ("verb", &verb)],
        )
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConfusionPhase {
    Active,
    SelfHit,
    Inflicted,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ResidualOrder {
    MessageFirst,
    AnimationFirst,
    DrainBeforeMessage,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum WeatherPhase {
    Starts,
    Continues,
    Ends,
    Damage(bool),
    Heal(bool),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DefeatStage {
    SceneFade,
    Blackout,
    ExitFade,
    Rescue,
    RescueExit,
    Recovered,
}

/// `CaptureResolution`.
#[derive(Clone, Debug, PartialEq)]
pub struct CaptureResult {
    pub ball: String,
    pub success: bool,
    pub shakes: usize,
    pub chance: f64,
}

/// `BattleExperienceAward` on one page.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ExperiencePage {
    pub raw: i64,
    pub initial_experience: i64,
    pub final_experience: i64,
    pub initial_level: i64,
    pub final_level: i64,
}

/// macOS `LocalBattleStep`: one dialogue page and the field it shows.
#[derive(Clone, Debug, PartialEq)]
pub struct Step {
    pub message: String,
    pub player: Fighter,
    pub opponent: Fighter,
    pub initial_player_hp: Option<i64>,
    pub initial_opponent_hp: Option<i64>,
    pub mv: Option<BMove>,
    pub player_acts: bool,
    pub animation_variant: i64,
    pub plays_move_animation: bool,
    pub stat_change: Option<StatChange>,
    pub initial_player_substitute: Option<bool>,
    pub initial_opponent_substitute: Option<bool>,
    pub hit_steps: Vec<Step>,
    /// Which side, and the confusion animation.
    pub confusion: Option<(bool, ConfusionPhase)>,
    /// Battle animation id, side, order of a residual effect page.
    pub residual: Option<(i64, bool, ResidualOrder)>,
    pub weather: Option<(String, WeatherPhase)>,
    pub fainted_side_is_player: Option<bool>,
    pub capture: Option<CaptureResult>,
    pub opponent_captured: bool,
    pub experience: Option<ExperiencePage>,
    /// The recipient as shown on an experience or level-up page.
    pub experience_recipient: Option<Fighter>,
    pub experience_display_level: Option<i64>,
    /// `LocalBattleLevelUp`: stat gains (false) or totals (true).
    pub level_up: Option<([i64; 6], bool)>,
    pub learning_move: Option<i64>,
    pub starts_battle: bool,
    pub defeat_stage: Option<DefeatStage>,
    /// The send-out, recall or forced exit of a switch.
    pub transition: Option<Transition>,
    /// `trainerAppearance`: the defeated leader slides in (`Entering`) and stays (`Standing`).
    pub trainer_appearance: Option<TrainerAppearance>,
    /// `capture.deflectedBall`: the ball a gym leader knocked away.
    pub deflected_ball: Option<String>,
}

/// `LocalPokemonTransition.Kind` with its side (true: the player's).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Transition {
    Recall(bool),
    /// Roar or Whirlwind took it off: only the HUD slides out.
    ForcedExit(bool),
    SendOut(bool),
}

impl Transition {
    fn mirrored(self) -> Transition {
        match self {
            Transition::Recall(p) => Transition::Recall(!p),
            Transition::ForcedExit(p) => Transition::ForcedExit(!p),
            Transition::SendOut(p) => Transition::SendOut(!p),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrainerAppearance {
    Entering,
    Standing,
    /// After a mid-battle line the trainer slides out and the page moves on by itself.
    Leaving,
    /// Field dialogue before or after a scripted battle.
    FieldDialogue,
    /// The trainer who won slides in (`wonBattle`), then stays (`wonStanding`).
    WonBattle,
    WonStanding,
}

impl Step {
    /// `LocalBattleStep.mirrored()`: the same page from a nearby battle's accepter side. The message is already
    /// written for that side (`Cx::mirrored`).
    pub fn mirrored(&self) -> Step {
        let mut s = self.clone();
        std::mem::swap(&mut s.player, &mut s.opponent);
        std::mem::swap(&mut s.initial_player_hp, &mut s.initial_opponent_hp);
        std::mem::swap(
            &mut s.initial_player_substitute,
            &mut s.initial_opponent_substitute,
        );
        s.player_acts = !s.player_acts;
        s.fainted_side_is_player = s.fainted_side_is_player.map(|p| !p);
        s.hit_steps = s.hit_steps.iter().map(Step::mirrored).collect();
        s.transition = s.transition.map(Transition::mirrored);
        s.confusion = s.confusion.map(|(p, phase)| (!p, phase));
        s.residual = s.residual.map(|(a, p, o)| (a, !p, o));
        if let Some(c) = s.stat_change.as_mut() {
            c.is_player = !c.is_player;
        }
        if let Some((_, phase)) = s.weather.as_mut() {
            *phase = match phase.clone() {
                WeatherPhase::Damage(p) => WeatherPhase::Damage(!p),
                WeatherPhase::Heal(p) => WeatherPhase::Heal(!p),
                other => other,
            };
        }
        s
    }

    pub fn new(player: &Fighter, opponent: &Fighter, message: impl Into<String>) -> Step {
        Step {
            message: message.into(),
            player: player.clone(),
            opponent: opponent.clone(),
            initial_player_hp: None,
            initial_opponent_hp: None,
            mv: None,
            player_acts: true,
            animation_variant: 0,
            plays_move_animation: true,
            stat_change: None,
            initial_player_substitute: None,
            initial_opponent_substitute: None,
            hit_steps: Vec::new(),
            confusion: None,
            residual: None,
            weather: None,
            fainted_side_is_player: None,
            capture: None,
            opponent_captured: false,
            experience: None,
            experience_recipient: None,
            experience_display_level: None,
            level_up: None,
            learning_move: None,
            starts_battle: false,
            defeat_stage: None,
            transition: None,
            trainer_appearance: None,
            deflected_ball: None,
        }
    }
    pub fn hp(mut self, player: Option<i64>, opponent: Option<i64>) -> Step {
        self.initial_player_hp = player;
        self.initial_opponent_hp = opponent;
        self
    }
}

#[cfg(test)]
mod tests;
