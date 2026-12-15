//! macOS `AnalyticsDisplay` and `AnalyticsDisplayTracker`: what the panel put on screen, turned into events.
//! First displays that must count once across launches consume a marker kept in the save (`State::consume`).

use super::transition::{encounter_key, evolution_prefix, level_prefix, milestone_kind, move_key};
use super::{Event, FIRST_UI_KEY, Value};
use crate::save::GameSave;
use std::collections::HashMap;

/// `AnalyticsSurface`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Surface {
    Status,
    Party,
    Summary,
    Battle,
    Bag,
    Store,
    Badges,
    Account,
    Evolution,
}

impl Surface {
    pub fn raw(self) -> &'static str {
        match self {
            Surface::Status => "status",
            Surface::Party => "party",
            Surface::Summary => "summary",
            Surface::Battle => "battle",
            Surface::Bag => "bag",
            Surface::Store => "store",
            Surface::Badges => "badges",
            Surface::Account => "account",
            Surface::Evolution => "evolution",
        }
    }
}

/// `AnalyticsDisplay`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Display {
    /// A panel opened; `by_user` is false when the app opened it for a notice or a battle.
    Panel(Surface, bool),
    /// Level and experience of these Pokémon are visible.
    Pokemon(Vec<String>, Surface),
    MoveLearning(String, u16, Surface),
    Evolution(String),
    /// The waiting wild Pokémon is on screen.
    Encounter,
    /// The battle result's pages finished showing.
    BattleResult,
}

/// `AnalyticsDisplayTracker`: growth already on screen, and the result a resolved battle still has to show.
#[derive(Default)]
pub struct Tracker {
    shown: HashMap<String, (u32, u32)>,
    pending_result: Option<Vec<(&'static str, Value)>>,
}

fn growth(game: &GameSave) -> impl Iterator<Item = (String, (u32, u32))> + '_ {
    game.party.iter().enumerate().filter_map(|(i, m)| {
        let g = if i == 0 {
            game.pet.as_ref()
        } else {
            m.growth.as_ref()
        }?;
        Some((m.id.clone(), (g.level, g.experience)))
    })
}

impl Tracker {
    pub fn new(game: &GameSave) -> Tracker {
        Tracker {
            shown: growth(game).collect(),
            pending_result: None,
        }
    }

    /// `expectBattleResult`: the `battle_resolved` properties to show as `battle_result_shown`.
    pub fn expect_battle_result(&mut self, properties: Vec<(&'static str, Value)>) {
        self.pending_result = Some(properties);
    }

    /// The events `display` makes. Markers are consumed from `game.analytics`, so the caller saves after.
    pub fn resolve(&mut self, display: Display, game: &mut GameSave) -> Vec<Event> {
        let state = &mut game.analytics;
        match display {
            Display::Panel(surface, by_user) => {
                let mut events = Vec::new();
                if state.consume(FIRST_UI_KEY).is_some() {
                    events.push(Event::new(
                        "app_first_ui_opened",
                        vec![("surface", surface.raw().into())],
                    ));
                }
                if by_user && matches!(surface, Surface::Status | Surface::Party | Surface::Summary)
                {
                    events.push(Event::new(
                        "meaningful_action",
                        vec![
                            ("actionKind", "panel".into()),
                            ("panel", surface.raw().into()),
                        ],
                    ));
                }
                events
            }
            Display::Pokemon(ids, surface) => {
                let mut events = self.growth_events(&ids, surface, game);
                for id in &ids {
                    events.extend(milestones(game, surface, |k| {
                        k.starts_with(&level_prefix(id))
                    }));
                }
                events
            }
            Display::MoveLearning(id, move_id, surface) => {
                let key = move_key(&id, move_id);
                milestones(game, surface, |k| k == key)
            }
            Display::Evolution(id) => milestones(game, Surface::Evolution, |k| {
                k.starts_with(&evolution_prefix(&id))
            }),
            Display::Encounter => {
                let Some((_, id)) = state.encounter.clone() else {
                    return Vec::new();
                };
                match state.consume(&encounter_key(&id)) {
                    Some(id) => vec![Event::new(
                        "encounter_opened",
                        vec![("encounterId", id.into())],
                    )],
                    None => Vec::new(),
                }
            }
            Display::BattleResult => match self.pending_result.take() {
                Some(p) => vec![Event::new("battle_result_shown", p)],
                None => Vec::new(),
            },
        }
    }

    fn growth_events(&mut self, ids: &[String], surface: Surface, game: &GameSave) -> Vec<Event> {
        let (mut levels, mut grown) = (0u32, 0u32);
        let now: HashMap<String, (u32, u32)> = growth(game).collect();
        for id in ids {
            let Some(&current) = now.get(id) else {
                continue;
            };
            // The first sighting of a newly owned Pokémon only sets its baseline.
            if let Some(shown) = self.shown.insert(id.clone(), current)
                && shown < current
            {
                grown += 1;
                levels += current.0 - shown.0;
            }
        }
        if grown == 0 {
            return Vec::new();
        }
        vec![Event::new(
            "growth_feedback_shown",
            vec![
                ("surface", surface.raw().into()),
                ("levelsGained", levels.into()),
                ("pokemonCount", grown.into()),
            ],
        )]
    }
}

fn milestones(
    game: &mut GameSave,
    surface: Surface,
    matching: impl Fn(&str) -> bool,
) -> Vec<Event> {
    let state = &mut game.analytics;
    let keys: Vec<String> = state
        .milestones
        .iter()
        .map(|m| m.key.clone())
        .filter(|k| matching(k) && milestone_kind(k).is_some())
        .collect();
    keys.into_iter()
        .filter_map(|key| {
            let kind = milestone_kind(&key)?;
            let id = state.consume(&key)?;
            Some(Event::new(
                "milestone_shown",
                vec![
                    ("kind", kind.into()),
                    ("milestoneId", id.into()),
                    ("surface", surface.raw().into()),
                ],
            ))
        })
        .collect()
}
