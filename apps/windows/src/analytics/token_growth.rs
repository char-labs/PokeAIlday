//! macOS `DailyTokenGrowth` and `TokenGrowthWindows` (specs 2026-11-23-daily-token-growth-analytics and
//! 2026-11-23-token-growth-windows): token growth summed per KST day and per short window. Raw token counts and
//! Pokémon IDs stay in the save; only buckets, species and XP leave.

use super::{Event, Value, new_uuid};
use serde::{Deserialize, Serialize};

const DAY: i64 = 86_400;
const KST: i64 = 9 * 3_600;

/// `TokenUsageBucket.classify`.
pub fn usage_bucket(tokens: u64) -> &'static str {
    [
        (10_000, "under_10000"),
        (40_000, "10000_to_39999"),
        (100_000, "40000_to_99999"),
        (500_000, "100000_to_499999"),
    ]
    .iter()
    .find(|(limit, _)| tokens < *limit)
    .map_or("500000_or_more", |(_, bucket)| bucket)
}

fn duration_bucket(elapsed: i64) -> &'static str {
    [
        (300, "under_5m"),
        (900, "5m_to_15m"),
        (3_600, "15m_to_1h"),
        (10_800, "1h_to_3h"),
    ]
    .iter()
    .find(|(limit, _)| elapsed < *limit)
    .map_or("3h_or_more", |(_, bucket)| bucket)
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DailyEntry {
    pub pokemon: String,
    pub event_id: String,
    pub species: u32,
    pub starting_level: u32,
    pub tokens: u64,
    pub xp: u32,
}

/// One open KST day; `start` is its first second in Unix time.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Daily {
    pub start: i64,
    pub entries: Vec<DailyEntry>,
}

impl Daily {
    fn at(now: i64) -> Daily {
        Daily {
            start: (now + KST).div_euclid(DAY) * DAY - KST,
            entries: Vec::new(),
        }
    }

    fn ended(&self, now: i64) -> bool {
        now >= self.start + DAY
    }

    /// `dayLabel`: the KST date, `2026-12-14`.
    pub fn label(&self) -> String {
        let (y, m, d) = civil((self.start + KST).div_euclid(DAY));
        format!("{y:04}-{m:02}-{d:02}")
    }

    /// `token_growth_daily`, one per Pokémon and species, at the day's last second.
    pub fn events(&self) -> Vec<Event> {
        let label = self.label();
        self.entries
            .iter()
            .map(|e| Event {
                name: "token_growth_daily",
                properties: vec![
                    ("growthDay", Value::from(label.clone())),
                    ("speciesId", e.species.into()),
                    ("startingLevel", e.starting_level.into()),
                    ("tokenUsageBucket", usage_bucket(e.tokens).into()),
                    ("xpGained", e.xp.into()),
                ],
                id: e.event_id.clone(),
                time_ms: (self.start + DAY - 1) * 1000,
            })
            .collect()
    }
}

/// Days since 1970-01-01 to a civil date (Howard Hinnant's `civil_from_days`).
fn civil(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (yoe + era * 400 + i64::from(m <= 2), m, d)
}

/// `TokenGrowthWindow`, times in Unix seconds.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Window {
    pub pokemon: String,
    pub id: String,
    pub species: u32,
    pub starting_level: u32,
    pub started_at: i64,
    pub last_applied_at: i64,
    pub tokens: u64,
    pub multiple: bool,
    pub xp: u32,
    pub unlocked_evolution: bool,
}

impl Window {
    fn ended(&self, now: i64) -> bool {
        now - self.last_applied_at >= 900 || now - self.started_at >= 10_800
    }

    /// `token_growth_window` (`tokenGrowthWindowEvent`).
    pub fn event(&self) -> Event {
        let elapsed = if self.multiple {
            duration_bucket(self.last_applied_at - self.started_at)
        } else {
            "single_sample"
        };
        Event {
            name: "token_growth_window",
            properties: vec![
                ("growthWindowId", Value::from(self.id.as_str())),
                ("speciesId", self.species.into()),
                ("startingLevel", self.starting_level.into()),
                ("durationBucket", elapsed.into()),
                ("tokenUsageBucket", usage_bucket(self.tokens).into()),
                ("xpGained", self.xp.into()),
                ("unlockedEvolution", self.unlocked_evolution.into()),
            ],
            id: self.id.clone(),
            time_ms: self.last_applied_at * 1000,
        }
    }
}

/// `TokenGrowthEvolutionLink`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Link {
    pub pokemon: String,
    pub event_id: String,
    pub window_id: String,
    pub from: u32,
    pub to: u32,
    pub window_started_at: i64,
    pub unlocked_at: i64,
}

impl Link {
    fn expired(&self, now: i64) -> bool {
        now - self.unlocked_at >= DAY
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Windows {
    pub open: Vec<Window>,
    pub links: Vec<Link>,
}

/// One token credit to a Pokémon (`recordTokenGrowth`): its species and level before, the tokens, the XP it
/// actually gained and the species whose evolution this credit newly unlocked.
pub struct Credit<'a> {
    pub pokemon: &'a str,
    pub species: u32,
    pub level: u32,
    pub tokens: u64,
    pub xp: u32,
    pub unlocked: Option<u32>,
}

impl super::State {
    pub fn record_token_growth(&mut self, c: &Credit, now: i64) {
        if c.tokens == 0 {
            return;
        }
        let daily = self.daily.get_or_insert_with(|| Daily::at(now));
        if now >= daily.start && !daily.ended(now) {
            match daily
                .entries
                .iter_mut()
                .find(|e| e.pokemon == c.pokemon && e.species == c.species)
            {
                Some(e) => {
                    e.tokens += c.tokens;
                    e.xp += c.xp;
                }
                None => daily.entries.push(DailyEntry {
                    pokemon: c.pokemon.to_owned(),
                    event_id: new_uuid(),
                    species: c.species,
                    starting_level: c.level,
                    tokens: c.tokens,
                    xp: c.xp,
                }),
            }
        }
        let windows = self.windows.get_or_insert_with(Windows::default);
        let index = match windows
            .open
            .iter()
            .position(|w| w.pokemon == c.pokemon && w.species == c.species)
        {
            Some(i) => {
                if now < windows.open[i].last_applied_at {
                    return;
                }
                windows.open[i].multiple = true;
                i
            }
            None => {
                windows.open.push(Window {
                    pokemon: c.pokemon.to_owned(),
                    id: new_uuid(),
                    species: c.species,
                    starting_level: c.level,
                    started_at: now,
                    last_applied_at: now,
                    tokens: 0,
                    multiple: false,
                    xp: 0,
                    unlocked_evolution: false,
                });
                windows.open.len() - 1
            }
        };
        let w = &mut windows.open[index];
        w.tokens += c.tokens;
        w.xp += c.xp;
        w.last_applied_at = now;
        if let Some(to) = c.unlocked {
            w.unlocked_evolution = true;
            let link = Link {
                pokemon: c.pokemon.to_owned(),
                event_id: new_uuid(),
                window_id: w.id.clone(),
                from: c.species,
                to,
                window_started_at: w.started_at,
                unlocked_at: now,
            };
            windows.links.retain(|l| l.pokemon != c.pokemon);
            windows.links.push(link);
        }
    }

    /// `takeCompletedDailyTokenGrowth` and `takeCompletedTokenGrowthWindows`: the closed summaries' events, taken
    /// out of the state.
    pub fn take_completed_growth(&mut self, now: i64) -> Vec<Event> {
        let mut events = Vec::new();
        if self.daily.as_ref().is_some_and(|d| d.ended(now))
            && let Some(day) = self.daily.take()
        {
            events.extend(day.events());
        }
        if let Some(w) = &mut self.windows {
            events.extend(w.open.iter().filter(|w| w.ended(now)).map(Window::event));
            w.open.retain(|w| !w.ended(now));
            w.links.retain(|l| !l.expired(now));
        }
        events
    }

    /// `finishTokenGrowthEvolution`: an accepted evolution closes the window and returns its events.
    pub fn finish_growth_evolution(
        &mut self,
        pokemon: &str,
        from: u32,
        to: u32,
        now: i64,
    ) -> Vec<Event> {
        let Some(state) = &mut self.windows else {
            return Vec::new();
        };
        let mut events = Vec::new();
        if let Some(i) = state
            .open
            .iter()
            .position(|w| w.pokemon == pokemon && w.species == from)
        {
            events.push(state.open.remove(i).event());
        }
        if let Some(link) = state.links.iter().find(|l| {
            l.pokemon == pokemon
                && l.from == from
                && l.to == to
                && now >= l.unlocked_at
                && !l.expired(now)
        }) {
            events.push(Event {
                name: "token_growth_evolution",
                properties: vec![
                    ("growthWindowId", Value::from(link.window_id.as_str())),
                    ("fromSpeciesId", link.from.into()),
                    ("toSpeciesId", link.to.into()),
                    (
                        "durationBucket",
                        duration_bucket(now - link.window_started_at).into(),
                    ),
                ],
                id: link.event_id.clone(),
                time_ms: now * 1000,
            });
        }
        state.links.retain(|l| l.pokemon != pokemon);
        events
    }

    /// `discardTokenGrowthEvolution`: a refused evolution or a Pokémon that left keeps no link.
    pub fn discard_growth_evolution(&mut self, pokemon: &str) {
        if let Some(state) = &mut self.windows {
            state.links.retain(|l| l.pokemon != pokemon);
        }
    }
}
