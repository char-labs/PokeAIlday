//! macOS `AnalyticsTransition`: the events one change of the save makes, found by comparing a small snapshot
//! taken after the previous change with the save now. Every change of the pet window's save passes `mark_dirty`,
//! which calls `events`.

use super::{Event, State, Value};
use crate::battle::gym::GymBadge;
use crate::battle::johto::SpecialTrainer;
use crate::save::GameSave;

/// `localEncounterAnalyticsRulesVersion`.
pub const ENCOUNTER_RULES_VERSION: &str = "local-v1";

#[derive(Clone, Debug, PartialEq)]
struct Member {
    id: String,
    species: String,
    level: u32,
    experience: u32,
    pending_moves: Vec<u16>,
    pending_evolution: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
struct Wild {
    id: String,
    species: String,
    shiny: bool,
}

/// What the next change is compared with.
#[derive(Clone, Debug, PartialEq)]
pub struct Snapshot {
    members: Vec<Member>,
    encounter: Option<Wild>,
    battle: Option<(&'static str, Wild)>,
    kanto_rematch: Option<bool>,
    already_caught: Option<bool>,
    balls: u16,
    badges: u32,
    /// Green and Red, once beaten (`defeatedSpecialTrainers`).
    bosses: Vec<&'static str>,
    /// The encounter gauge in units and the desktop's share of it (`encounterDesktopUnits`).
    gauge: (i64, Option<i64>),
}

fn wild(f: &crate::battle::fighter::Fighter) -> Wild {
    Wild {
        id: f.id.clone(),
        species: f.species.clone(),
        shiny: f.shiny,
    }
}

const BATTLE_KEY: &str = "battleAttempt";

impl Snapshot {
    fn battle_context(&self, properties: &mut Vec<(&'static str, Value)>, id: Option<String>) {
        properties.push(("kantoBadgeCount", self.badges.into()));
        if let Some(caught) = self.already_caught {
            properties.push(("alreadyCaught", caught.into()));
        }
        if let Some(rematch) = self.kanto_rematch {
            properties.push(("kantoRematch", rematch.into()));
        }
        if let Some(id) = id {
            properties.push(("battleAttemptId", id.into()));
        }
    }

    pub fn of(game: &GameSave) -> Snapshot {
        let members = game
            .party
            .iter()
            .enumerate()
            .filter_map(|(i, m)| {
                let growth = if i == 0 {
                    game.pet.as_ref()
                } else {
                    m.growth.as_ref()
                }?;
                Some(Member {
                    id: m.id.clone(),
                    species: growth.species.clone(),
                    level: growth.level,
                    experience: growth.experience,
                    pending_moves: m.pending_moves.clone(),
                    pending_evolution: m.pending_evolution.clone(),
                })
            })
            .collect();
        let e = &game.encounter;
        Snapshot {
            members,
            encounter: e.pending.as_ref().map(wild),
            battle: e.battle.as_ref().map(|b| (battle_kind(b), wild(&b.wild))),
            already_caught: e.battle.as_ref().filter(|b| b.gym.is_none()).and_then(|b| {
                let dex = b.wild.stats.as_ref()?.dex;
                Some(e.caught.contains(&dex))
            }),
            kanto_rematch: e.battle.as_ref().and_then(|b| {
                let gym = b.gym.as_ref()?;
                gym.badge.map(|_| gym.rematch)
            }),
            balls: ["pokeBall", "greatBall", "ultraBall", "masterBall"]
                .iter()
                .map(|item| u16::from(game.inventory.quantity(item)))
                .sum(),
            badges: e.badges.clamp(0, 8) as u32,
            bosses: cleared_bosses(game),
            gauge: (e.gauge_units(), e.desktop_units),
        }
    }
}

/// `battleKind`: `wild`, `gym` (Gym Leaders) or `trainer` (encounter-gauge trainers).
fn battle_kind(b: &crate::battle::game::BattleState) -> &'static str {
    match &b.gym {
        None => "wild",
        Some(g) if g.trainer.is_some() => "trainer",
        Some(_) => "gym",
    }
}

/// `WildEncounter.DesktopContribution` of a full gauge.
pub fn desktop_contribution((total, desktop): (i64, Option<i64>)) -> &'static str {
    match desktop {
        Some(d) if (0..=total).contains(&d) => {
            if d == 0 {
                "token_only"
            } else if d == total {
                "desktop_only"
            } else if d * 4 < total {
                "mostly_token"
            } else if d * 4 > total * 3 {
                "mostly_desktop"
            } else {
                "mixed"
            }
        }
        _ => "unknown",
    }
}

pub fn level_prefix(pokemon: &str) -> String {
    format!("level:{pokemon}:")
}

pub fn move_key(pokemon: &str, move_id: u16) -> String {
    format!("move:{pokemon}:{move_id}")
}

pub fn evolution_prefix(pokemon: &str) -> String {
    format!("evolution:{pokemon}:")
}

pub fn encounter_key(id: &str) -> String {
    format!("encounter:{id}")
}

/// `milestoneKind(key:)`.
pub fn milestone_kind(key: &str) -> Option<&'static str> {
    match key.split(':').next()? {
        "level" => Some("levelUp"),
        "move" => Some("moveLearning"),
        "evolution" => Some("evolution"),
        _ => None,
    }
}

/// `actionKinds`: commands that are a deliberate action; an item is a battle action in battle.
fn action_kind(command: &str, in_battle: bool) -> Option<&'static str> {
    Some(match command {
        "useItem" if in_battle => "battle",
        "useItem" => "manage",
        "startBattle" | "strike" | "capture" | "runAway" | "switchGym" | "resolveVictory" => {
            "battle"
        }
        "purchase" | "rest" | "chooseActive" | "release" => "manage",
        "startGym" | "forfeitGym" => "gym",
        _ => return None,
    })
}

/// What made the change: a command's macOS name (`GameCommand.name`), or None for tokens and desktop activity.
/// `lost` is whether the command's battle steps ended in a defeat.
#[derive(Clone, Copy, Debug, Default)]
pub struct Cause<'a> {
    pub command: Option<&'a str>,
    pub lost: bool,
}

/// The species' National Dex number; the catalog loads only when an event needs one.
struct Dex(Option<crate::pokemon::Catalog>);

impl Dex {
    fn of(&mut self, species: &str) -> Option<u32> {
        let catalog = self.0.get_or_insert_with(crate::pokemon::Catalog::load);
        catalog.species(species).map(|s| s.dex)
    }
}

/// `AnalyticsTransition.prepare` and `tokenGrowthEvolutionEvents` for the change from `before` to `game`.
/// Milestone and encounter markers go into `game.analytics` so they are saved with the change.
pub fn events(before: &Snapshot, game: &mut GameSave, cause: Cause, now: i64) -> Vec<Event> {
    let after = Snapshot::of(game);
    let mut dex = Dex(None);
    let state = &mut game.analytics;
    let mut events = Vec::new();
    if before.members.is_empty()
        && let Some(starter) = after.members.first()
    {
        state.starter = Some(starter.id.clone());
        let mut p = vec![("startingLevel", Value::from(starter.level))];
        if let Some(d) = dex.of(&starter.species) {
            p.insert(0, ("speciesId", d.into()));
        }
        events.push(Event::new("starter_selected", p));
    }
    events.extend(growth(before, &after, state, cause));
    let owns = |id: &str| {
        game.party.iter().any(|m| m.id == id) || game.encounter.storage.find_ref(id).is_some()
    };
    let state = &mut game.analytics;
    let attempt = if before.battle.is_some() && cause.command == Some("capture") {
        state
            .milestone_id(BATTLE_KEY)
            .and_then(crate::link::message::uuid)
    } else {
        None
    };
    events.extend(encounter_and_battle(
        before, &after, state, cause, owns, &mut dex,
    ));
    if let Some(command) = cause.command
        && let Some(kind) = action_kind(command, before.battle.is_some())
    {
        let mut properties = vec![("actionKind", kind.into()), ("command", command.into())];
        if command == "capture"
            && matches!(before.battle, Some(("wild", _)))
            && after.balls < before.balls
        {
            let caught = events.iter().any(|e| e.name == "capture_completed");
            before.battle_context(&mut properties, attempt);
            properties.push(("battleKind", "wild".into()));
            properties.push(("captureSucceeded", caught.into()));
        }
        events.push(Event::new("meaningful_action", properties));
    }
    events.extend(badge_events(state, after.badges, Some(before.badges)));
    events.extend(boss_events(state, &after.bosses, Some(&before.bosses)));
    let in_storage = |id: &str| game.encounter.storage.find_ref(id).is_some();
    let state = &mut game.analytics;
    for old in &before.members {
        let Some(target) = &old.pending_evolution else {
            continue;
        };
        match after.members.iter().find(|m| m.id == old.id) {
            Some(new) if new.species == *target && new.species != old.species => {
                if let (Some(from), Some(to)) = (dex.of(&old.species), dex.of(&new.species)) {
                    events.extend(state.finish_growth_evolution(&old.id, from, to, now));
                }
            }
            Some(new) if new.pending_evolution != old.pending_evolution => {
                state.discard_growth_evolution(&old.id)
            }
            None if !in_storage(&old.id) => state.discard_growth_evolution(&old.id),
            _ => {}
        }
    }
    events
}

fn growth(before: &Snapshot, after: &Snapshot, state: &mut State, cause: Cause) -> Vec<Event> {
    let (mut levels, mut grown) = (0u32, 0u32);
    let (mut milestones, mut starter) = (Vec::new(), Vec::new());
    for pet in &after.members {
        let Some(old) = before.members.iter().find(|m| m.id == pet.id) else {
            continue;
        };
        if (pet.level, pet.experience) > (old.level, old.experience) {
            grown += 1;
        }
        if pet.level > old.level {
            levels += pet.level - old.level;
            if state.starter.as_deref() == Some(pet.id.as_str()) {
                let source = match cause.command {
                    None => "token",
                    Some(c) if action_kind(c, true) == Some("battle") => "battle",
                    Some(_) => "other",
                };
                starter.push(Event::new(
                    "starter_level_up",
                    vec![
                        ("fromLevel", old.level.into()),
                        ("toLevel", pet.level.into()),
                        ("growthSource", source.into()),
                    ],
                ));
            }
            for level in old.level + 1..=pet.level {
                milestones.extend(milestone(
                    state,
                    "levelUp",
                    format!("{}{level}", level_prefix(&pet.id)),
                ));
            }
        }
        for &m in pet
            .pending_moves
            .iter()
            .filter(|m| !old.pending_moves.contains(m))
        {
            milestones.extend(milestone(state, "moveLearning", move_key(&pet.id, m)));
        }
        if let Some(target) = &pet.pending_evolution
            && old.pending_evolution.as_ref() != Some(target)
        {
            milestones.extend(milestone(
                state,
                "evolution",
                format!("{}{target}", evolution_prefix(&pet.id)),
            ));
        }
    }
    if grown == 0 && milestones.is_empty() {
        return Vec::new();
    }
    let mut events = Vec::new();
    if grown > 0 {
        events.push(Event::new(
            "growth_applied",
            vec![
                (
                    "source",
                    if cause.command.is_none() {
                        "activity"
                    } else {
                        "command"
                    }
                    .into(),
                ),
                ("levelsGained", levels.into()),
                ("pokemonCount", grown.into()),
            ],
        ));
    }
    events.extend(milestones);
    events.extend(starter);
    events
}

fn milestone(state: &mut State, kind: &'static str, key: String) -> Option<Event> {
    let id = state.register(&key, None)?;
    Some(Event::new(
        "milestone_created",
        vec![("kind", kind.into()), ("milestoneId", id.into())],
    ))
}

fn encounter_and_battle(
    before: &Snapshot,
    after: &Snapshot,
    state: &mut State,
    cause: Cause,
    owns: impl Fn(&str) -> bool,
    dex: &mut Dex,
) -> Vec<Event> {
    let mut events = Vec::new();
    let old_id = state.encounter.as_ref().map(|(_, a)| a.clone());
    let old = before.encounter.as_ref().map(|w| w.id.as_str());
    let new = after.encounter.as_ref();
    if old != new.map(|w| w.id.as_str()) {
        // A passed encounter can no longer be opened; its marker goes so it does not crowd out milestones.
        if let Some(id) = &old_id {
            state.consume(&encounter_key(id));
        }
        state.encounter = None;
        if let Some(w) = new {
            let id = super::new_uuid();
            state.register(&encounter_key(&id), Some(id.clone()));
            state.encounter = Some((w.id.clone(), id.clone()));
            events.push(Event::new(
                "encounter_available",
                vec![
                    ("encounterId", id.clone().into()),
                    (
                        "desktopContribution",
                        desktop_contribution(before.gauge).into(),
                    ),
                    ("encounterRulesVersion", ENCOUNTER_RULES_VERSION.into()),
                ],
            ));
            if w.shiny {
                events.push(shiny(
                    "shiny_encounter_available",
                    &w.species,
                    Some(&id),
                    dex,
                ));
            }
        }
    }
    if before.battle.is_none()
        && let Some((kind, _)) = &after.battle
    {
        let mut p = vec![("battleKind", Value::from(*kind))];
        if before.encounter.is_some()
            && let Some(id) = &old_id
        {
            p.push(("encounterId", id.clone().into()));
        }
        let mut started = Event::new("battle_started", p);
        state.consume(BATTLE_KEY);
        let id = state.register(BATTLE_KEY, Some(started.id.clone()));
        after.battle_context(&mut started.properties, id);
        events.push(started);
    }
    if let Some((kind, w)) = &before.battle
        && after.battle.is_none()
    {
        let captured = owns(&w.id);
        let outcome = match cause.command {
            _ if cause.lost => "lost",
            _ if captured => "captured",
            Some("runAway") => "fled",
            Some("forfeitGym") => "forfeited",
            _ => "won",
        };
        let mut p = vec![("battleKind", (*kind).into()), ("outcome", outcome.into())];
        let id = state
            .consume(BATTLE_KEY)
            .as_deref()
            .and_then(crate::link::message::uuid);
        before.battle_context(&mut p, id);
        events.push(Event::new("battle_resolved", p));
        if captured {
            events.push(Event::new("capture_completed", vec![]));
            if w.shiny {
                events.push(shiny("shiny_capture_completed", &w.species, None, dex));
            }
        }
    }
    events
}

/// Shiny Pokémon (spec 2026-12-03-shiny-analytics): the species only.
fn shiny(name: &'static str, species: &str, encounter: Option<&str>, dex: &mut Dex) -> Event {
    let mut p = Vec::new();
    if let Some(d) = dex.of(species) {
        p.push(("speciesId", Value::from(d)));
    }
    if let Some(id) = encounter {
        p.push(("encounterId", id.into()));
    }
    Event::new(name, p)
}

/// `gym_badge_earned` (spec 2026-12-09-gym-badge-analytics): each badge of the save once; `previous` is the badge
/// count before the change, None at launch (everything already there is a backfill).
pub fn badge_events(state: &mut State, badges: u32, previous: Option<u32>) -> Vec<Event> {
    let mut events = Vec::new();
    for (i, badge) in GymBadge::ALL.iter().take(badges as usize).enumerate() {
        let raw = badge.raw();
        if state.reported_badges.iter().any(|b| b == raw) {
            continue;
        }
        state.reported_badges.push(raw.to_owned());
        events.push(Event::new(
            "gym_badge_earned",
            vec![
                ("badge", raw.into()),
                ("backfilled", previous.is_none_or(|p| (i as u32) < p).into()),
            ],
        ));
    }
    events
}

/// `SpecialTrainer.allCases.filter(game.hasDefeated)`: Green and Red only, as on macOS; the Johto bosses are not
/// reported there either.
pub fn cleared_bosses(game: &GameSave) -> Vec<&'static str> {
    SpecialTrainer::ALL
        .into_iter()
        .map(SpecialTrainer::raw)
        .filter(|raw| {
            game.encounter
                .defeated_special_trainers
                .iter()
                .any(|d| d == raw)
        })
        .collect()
}

/// `boss_cleared` (spec 2026-12-07-boss-clear-analytics): each boss of the save once; `previous` is the bosses
/// beaten before the change, None at launch (everything already there is a backfill).
pub fn boss_events(
    state: &mut State,
    bosses: &[&'static str],
    previous: Option<&[&'static str]>,
) -> Vec<Event> {
    let mut events = Vec::new();
    for &boss in bosses {
        if state.reported_bosses.iter().any(|b| b == boss) {
            continue;
        }
        state.reported_bosses.push(boss.to_owned());
        events.push(Event::new(
            "boss_cleared",
            vec![
                ("boss", boss.into()),
                (
                    "backfilled",
                    previous.is_none_or(|p| p.contains(&boss)).into(),
                ),
            ],
        ));
    }
    events
}
