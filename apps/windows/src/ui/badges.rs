//! macOS `HGSSGymChallengeView` in the popover: the Kanto badges, then the Johto badges, the Elite Four and the
//! bosses as pages of their own (spec 2026-12-17-johto-generation §7), the selected opponent's card with 도전, and
//! the prompt bar with 돌아가기. `Model::new` reads the save; the screen only moves between its slots.

use super::Assets;
use super::hgss::{self, ButtonState, CORAL, INK, PAPER, Rect, SLATE, WHITE};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::adventure::Command;
use crate::battle::gym::{GymBadge, rematch};
use crate::battle::johto::{self, JohtoBoss, JohtoGymBadge, SpecialTrainer};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use std::collections::HashMap;
use std::rc::Rc;

/// `HGSS.badgeCase`.
const CASE: u32 = 0x212B54;
const GOLD: u32 = 0xF2BF2E;
const PROMPT_GOLD: u32 = 0xE8A308;
/// The ids the badge, the leader sprite and the badge order share (`GymBadge.rawValue`).
pub const IDS: [&str; 8] = [
    "boulder", "cascade", "thunder", "rainbow", "soul", "marsh", "volcano", "earth",
];
/// `HGSS.Metrics.badgePageArrow` and `leagueFigureWidth`.
const ARROW: f64 = 18.0;
const FIGURE: f64 = 44.0;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Focus {
    Badges,
    Challenge,
    Back,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Page {
    Kanto,
    Johto,
    League,
    Bosses,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Boss {
    Silver,
    Kanto(SpecialTrainer),
}

#[derive(Clone, Debug, PartialEq)]
pub enum Action {
    Close,
    /// Ask before starting this battle (`askToChallenge`).
    Challenge(Challenge),
}

/// What 도전 starts and how the question names it.
#[derive(Clone, Debug, PartialEq)]
pub struct Challenge {
    pub command: Command,
    /// The opponent as the question names them ("???" while unknown).
    pub name: String,
    /// "재대결을 신청할까요?" rather than "도전할까요?".
    pub rematch: bool,
}

/// `Opponent`: one slot's card, and the figure or badge it shows in the case.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Opponent {
    /// The picture under the resources (trimmed when drawn).
    pub portrait: String,
    pub silhouette: bool,
    /// The figure's name in the case.
    pub name: String,
    pub caption: String,
    pub title: String,
    pub count: usize,
    /// The representative Pokémon and its level; a boss shows it once known.
    pub ace: Option<(String, u32)>,
    /// The card shows the stronger rematch party.
    pub rematch_party: bool,
    pub prize: Option<i64>,
    /// The badge at stake (`MenuUIIcons/gym-badge-<id>.png`).
    pub stake: Option<String>,
    pub cleared: bool,
    /// An opponent not open yet: no button, only what opens it.
    pub lock: Option<String>,
    /// Shown in place of the representative (Silver's week).
    pub status: Option<String>,
    /// The figure's note in the case: 승리, 이번 주.
    pub note: Option<String>,
    /// `challengeAction`.
    pub challenge: Option<Challenge>,
}

/// The badge row of a badge page.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Item {
    pub image: String,
    pub short_name: String,
}

/// Everything the case shows, read from the save when it opens.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Model {
    /// The visible pages in order with their slot counts; slots number on across them.
    pub pages: Vec<(Page, usize)>,
    pub selectable: Vec<usize>,
    /// The slot the cursor follows without a selection (the current challenge).
    pub current: usize,
    /// One per slot across every page.
    pub opponents: Vec<Opponent>,
    pub kanto: Vec<Item>,
    pub johto: Vec<Item>,
    /// Earned badges on each badge page.
    pub tier: usize,
    pub johto_tier: usize,
    /// Header progress of the league and boss pages: done, and the boss page's title.
    pub league_done: usize,
    pub bosses_done: usize,
    pub bosses_title: String,
    pub lead_level: u32,
    /// `challengeHint` when the button is disabled; None can challenge.
    pub hint: Option<String>,
    /// The heading's menu icon (`menu_icon`).
    pub icon: String,
}

/// The local clock the case checks schedules against; the domain checks again when the battle starts.
#[derive(Clone, Copy, Debug)]
pub struct Clock {
    /// Unix seconds.
    pub now: i64,
    /// 1 = Sunday.
    pub weekday: u32,
    pub hour: u32,
    pub second_of_day: u32,
    /// The local date.
    pub date: (i32, u32, u32),
}

impl Clock {
    pub fn week_start(&self) -> i64 {
        johto::week_start(self.now, self.weekday, self.second_of_day)
    }

    /// `nextSilverBattleAt`: next Monday's month and day.
    fn next_monday(&self) -> (u32, u32) {
        let (y, m, d) = self.date;
        let ahead = 7 - i64::from((self.weekday + 5) % 7);
        let (_, month, day) = super::trainer_card::civil(days_from_civil(y, m, d) + ahead);
        (month, day)
    }
}

/// Days since 1970-01-01 of a proleptic Gregorian date (Howard Hinnant's `days_from_civil`).
fn days_from_civil(y: i32, m: u32, d: u32) -> i64 {
    let y = i64::from(y) - i64::from(m <= 2);
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let m = i64::from(m);
    let doy = (153 * if m > 2 { m - 3 } else { m + 9 } + 2) / 5 + i64::from(d) - 1;
    era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
}

/// Calendar weekday 1 (Sunday) to 7.
fn weekday_name(weekday: u32, language: Language) -> String {
    let names = [
        "일요일",
        "월요일",
        "화요일",
        "수요일",
        "목요일",
        "금요일",
        "토요일",
    ];
    language.s(names[(weekday.clamp(1, 7) - 1) as usize])
}

/// `scheduleArguments`: "재대결 토요일 18~24시".
pub fn schedule_text((weekday, evening): (u32, bool), language: Language) -> String {
    let hours = if evening { "18~24시" } else { "12~18시" };
    language.t(
        "재대결 {weekday} {hours}",
        &[
            ("weekday", &weekday_name(weekday, language)),
            ("hours", &language.s(hours)),
        ],
    )
}

/// Silver from the first Kanto badge with Green and Red beside him (spec 2026-12-09-boss-page).
pub fn bosses(t: &crate::battle::Trainer) -> Vec<Boss> {
    let silver = t.silver_revealed();
    let mut out = if silver {
        vec![Boss::Silver]
    } else {
        Vec::new()
    };
    if silver || !t.revealed_special_trainers().is_empty() {
        out.extend(SpecialTrainer::ALL.map(Boss::Kanto));
    }
    out
}

/// Whether the badge case has its boss page (`bosses` not empty), read from the save without building the trainer:
/// Silver shows from the first Kanto badge, and Green only after all eight. Names the menu entry (2026-12-14 request).
pub fn bosses_revealed(save: &crate::save::GameSave) -> bool {
    save.encounter.badges >= 1
}

/// `PopoverDestination.badgeIcon`: the Champion Ribbon once Lance is beaten, a crown for Green and Red (with Johto
/// badges only after all eight), else the latest badge; Boulder before any.
pub fn menu_icon(save: &crate::save::GameSave) -> String {
    let e = &save.encounter;
    let beat = |raw: &str| e.defeated_special_trainers.iter().any(|d| d == raw);
    let johto = e.earned_johto_badges.len().min(JohtoGymBadge::ALL.len());
    let id = if beat(JohtoBoss::Lance.raw()) {
        "champion"
    } else if SpecialTrainer::ALL.iter().all(|t| beat(t.raw()))
        && (johto == 0 || johto == JohtoGymBadge::ALL.len())
    {
        "crown"
    } else if johto > 0 {
        JohtoGymBadge::ALL[johto - 1].raw()
    } else {
        IDS[(e.badges.clamp(1, 8) - 1) as usize]
    };
    menu_file(id)
}

fn menu_file(id: &str) -> String {
    format!("MenuUIIcons/hgss-menu-badge-{id}.png")
}

/// `pages(for:)`: Kanto, then Johto after the eighth Kanto badge, the league after the eighth Johto badge, the
/// bosses once revealed. With Johto on the Kanto complete card never shows (the bosses are there by then).
pub fn pages(t: &crate::battle::Trainer) -> Vec<(Page, usize)> {
    let mut pages = vec![(Page::Kanto, GymBadge::ALL.len())];
    if t.badges >= GymBadge::ALL.len() as i64 {
        pages.push((Page::Johto, JohtoGymBadge::ALL.len()));
        if t.johto_badge_tier() == JohtoGymBadge::ALL.len() {
            pages.push((Page::League, JohtoBoss::LEAGUE.len()));
        }
    }
    let bosses = bosses(t).len();
    if bosses > 0 {
        pages.push((Page::Bosses, bosses));
    }
    pages
}

fn base_of(pages: &[(Page, usize)], page: Page) -> Option<usize> {
    let mut base = 0;
    for &(p, count) in pages {
        if p == page {
            return Some(base);
        }
        base += count;
    }
    None
}

/// `locate`: the page and the index on it.
pub fn locate(pages: &[(Page, usize)], slot: usize) -> (Page, usize) {
    let mut base = 0;
    for &(page, count) in pages {
        if slot < base + count {
            return (page, slot - base);
        }
        base += count;
    }
    (Page::Kanto, 0)
}

/// Beaten leaders and the next one can be selected, later ones stay locked; every league and boss figure can.
pub fn selectable(t: &crate::battle::Trainer, pages: &[(Page, usize)]) -> Vec<usize> {
    let (mut slots, mut base) = (Vec::new(), 0);
    for &(page, count) in pages {
        let open = match page {
            Page::Kanto => (t.badges.max(0) as usize + 1).min(count),
            Page::Johto => (t.johto_badge_tier() + 1).min(count),
            Page::League | Page::Bosses => count,
        };
        slots.extend(base..base + open);
        base += count;
    }
    slots
}

/// `slot(nil, …)`: the current challenge — Kanto, Johto, the league, then Green or Red.
pub fn current(t: &crate::battle::Trainer, pages: &[(Page, usize)], slots: &[usize]) -> usize {
    let tier = t.badges.max(0) as usize;
    if tier < GymBadge::ALL.len() {
        return tier;
    }
    if let (Some(next), Some(base)) = (t.next_johto_gym(), base_of(pages, Page::Johto)) {
        return base + next.index();
    }
    // A cleared league waits behind the bosses until its next run starts.
    if (!t.has_defeated(JohtoBoss::Lance.raw()) || t.league_run_wins() > 0)
        && let (Some(boss), Some(base)) = (t.next_league_boss(), base_of(pages, Page::League))
        && let Some(i) = JohtoBoss::LEAGUE.iter().position(|&b| b == boss)
    {
        return base + i;
    }
    if let (Some(trainer), Some(base)) = (t.next_special_trainer(), base_of(pages, Page::Bosses))
        && let Some(i) = bosses(t).iter().position(|&b| b == Boss::Kanto(trainer))
    {
        return base + i;
    }
    slots.last().copied().unwrap_or(0)
}

fn known(t: &crate::battle::Trainer, raw: &str) -> bool {
    t.met_special_trainers.iter().any(|m| m == raw) || t.has_defeated(raw)
}

/// The species and level with the highest level, the later one on a tie (the ace usually comes last).
fn ace(members: &[(&str, i64)], name: &dyn Fn(&str) -> String) -> Option<(String, u32)> {
    let top = members.iter().map(|m| m.1).max()?;
    let (species, level) = members.iter().rev().find(|m| m.1 == top)?;
    Some((name(species), *level as u32))
}

impl Model {
    /// `HGSSGymChallengeView` for `save` at `clock`.
    pub fn new(save: &crate::save::GameSave, language: Language, clock: Clock) -> Model {
        let data = crate::battle::Data::load();
        let t = crate::adventure::trainer(save, &data);
        let cx = crate::battle::Cx {
            d: &data,
            lang: language,
            link: false,
            mirrored: false,
            foe: None,
        };
        let name = |species: &str| match (language, data.catalog.species(species)) {
            (Language::Korean, Some(s)) => s.korean.clone(),
            _ => species.to_owned(),
        };
        let mut model = Model::of(&t, &cx, &name, clock);
        model.icon = menu_icon(save);
        model.lead_level = save.pet.as_ref().map_or(0, |p| p.level);
        model.hint = if save.encounter.battle.is_some() {
            Some(language.s("진행 중인 배틀을 먼저 마쳐 주세요."))
        } else if save.encounter.pending.is_some() {
            Some(language.s("야생 포켓몬 조우를 먼저 마쳐 주세요."))
        } else if save.party.is_empty() {
            Some(language.s("대표 포켓몬을 선택해 주세요."))
        } else if save.party.first().is_some_and(|p| p.hp == 0) {
            Some(language.s("포켓몬을 먼저 회복해 주세요."))
        } else {
            None
        };
        model
    }

    /// The case for trainer `t`; `name` gives a species' display name.
    pub fn of(
        t: &crate::battle::Trainer,
        cx: &crate::battle::Cx,
        name: &dyn Fn(&str) -> String,
        clock: Clock,
    ) -> Model {
        let language = cx.lang;
        let pages = pages(t);
        let selectable = selectable(t, &pages);
        let current = current(t, &pages, &selectable);
        let tier = t.badges.clamp(0, 8) as usize;
        let johto_tier = t.johto_badge_tier();
        let (weekday, hour) = (clock.weekday, clock.hour);
        let week_start = clock.week_start();
        // `leagueShownWins`: this run's wins; a cleared league stays complete until the next run's first win.
        let league_done = match t.league_run_wins() {
            0 if t.has_defeated(JohtoBoss::Lance.raw()) => JohtoBoss::LEAGUE.len(),
            wins => wins,
        };
        let mut opponents = Vec::new();
        for &(page, _) in &pages {
            match page {
                Page::Kanto => {
                    let rematches = tier == GymBadge::ALL.len();
                    for (i, badge) in GymBadge::ALL.into_iter().enumerate() {
                        let cleared = i < tier;
                        let rematch_party = cleared && rematches;
                        let members: Vec<(&str, i64)> = if rematch_party {
                            rematch::entries(badge).iter().map(|m| (m.0, m.1)).collect()
                        } else {
                            badge.party().iter().map(|m| (m.0, m.1)).collect()
                        };
                        let leader = badge.leader_name(language);
                        let schedule = rematch::schedule(badge);
                        let won = t.has_won_rematch(badge.raw(), clock.now, weekday, schedule);
                        let challenge = if cleared {
                            (rematch_party && rematch::is_open(badge, weekday, hour) && !won).then(
                                || Challenge {
                                    command: Command::RematchGym(badge, (weekday, hour)),
                                    name: leader.clone(),
                                    rematch: true,
                                },
                            )
                        } else {
                            (i == tier).then(|| Challenge {
                                command: Command::StartGym(badge),
                                name: leader.clone(),
                                rematch: false,
                            })
                        };
                        opponents.push(Opponent {
                            portrait: format!("TrainerSprites/{}.png", badge.raw()),
                            caption: leader_caption(
                                cleared,
                                rematch_party,
                                challenge.is_some(),
                                won,
                                schedule,
                                language,
                            ),
                            title: format!("{leader} · {}", badge.city(language)),
                            name: leader,
                            count: members.len(),
                            ace: ace(&members, name),
                            rematch_party,
                            prize: Some(if rematch_party {
                                rematch::prize(badge)
                            } else {
                                badge.prize()
                            }),
                            stake: Some(badge_file(badge.raw())),
                            cleared,
                            challenge,
                            ..Opponent::default()
                        });
                    }
                }
                Page::Johto => {
                    let next = t.next_johto_gym();
                    for (i, badge) in JohtoGymBadge::ALL.into_iter().enumerate() {
                        let cleared = i < johto_tier;
                        let rematch_party = cleared && t.johto_rematch_unlocked();
                        let members: Vec<(&str, i64)> = if rematch_party {
                            badge.rematch_entries().iter().map(|m| (m.0, m.1)).collect()
                        } else {
                            badge.first_members().iter().map(|m| (m.0, m.1)).collect()
                        };
                        let leader = badge.leader_name(language);
                        let won =
                            t.has_won_rematch(badge.raw(), clock.now, weekday, badge.schedule());
                        let challenge = if cleared {
                            (rematch_party && badge.is_open(weekday, hour) && !won).then(|| {
                                Challenge {
                                    command: Command::RematchJohtoGym(badge, (weekday, hour)),
                                    name: leader.clone(),
                                    rematch: true,
                                }
                            })
                        } else {
                            (next == Some(badge)).then(|| Challenge {
                                command: Command::StartJohtoGym(badge),
                                name: leader.clone(),
                                rematch: false,
                            })
                        };
                        opponents.push(Opponent {
                            portrait: front_file(badge.raw()),
                            caption: leader_caption(
                                cleared,
                                rematch_party,
                                challenge.is_some(),
                                won,
                                badge.schedule(),
                                language,
                            ),
                            title: format!("{leader} · {}", badge.city(language)),
                            name: leader,
                            count: members.len(),
                            ace: ace(&members, name),
                            rematch_party,
                            prize: Some(if rematch_party {
                                badge.rematch_prize()
                            } else {
                                badge.prize()
                            }),
                            stake: Some(badge_file(badge.raw())),
                            cleared,
                            challenge,
                            ..Opponent::default()
                        });
                    }
                }
                Page::League => {
                    let next = t.next_league_boss();
                    for (i, boss) in JohtoBoss::LEAGUE.into_iter().enumerate() {
                        let shown = known(t, boss.raw());
                        let label = if shown {
                            boss.name(language)
                        } else {
                            "???".to_owned()
                        };
                        let beaten = i < league_done;
                        let lock = (!beaten && next != Some(boss))
                            .then(|| language.s("앞의 상대를 이기면 도전할 수 있어요."));
                        let members = t.boss_members(cx, boss);
                        opponents.push(Opponent {
                            portrait: front_file(boss.raw()),
                            silhouette: !shown,
                            // A known one keeps its representative while locked; the caption tells why.
                            caption: match &lock {
                                Some(lock) if shown => lock.clone(),
                                _ => boss.class_name(language),
                            },
                            title: label.clone(),
                            count: members.len(),
                            ace: if shown { ace(&members, name) } else { None },
                            prize: Some(t.boss_prize(cx, boss)),
                            cleared: beaten,
                            lock,
                            note: beaten.then(|| language.s("승리")),
                            challenge: (next == Some(boss)).then(|| Challenge {
                                command: Command::StartJohtoBoss(boss, week_start),
                                name: label.clone(),
                                rematch: false,
                            }),
                            name: label,
                            ..Opponent::default()
                        });
                    }
                }
                Page::Bosses => {
                    let list = bosses(t);
                    let has_silver = list.contains(&Boss::Silver);
                    for boss in list {
                        opponents.push(match boss {
                            Boss::Silver => {
                                let silver = JohtoBoss::Silver;
                                let shown = known(t, silver.raw());
                                let label = if shown {
                                    silver.name(language)
                                } else {
                                    "???".to_owned()
                                };
                                let open = t.can_battle_silver(week_start);
                                let (month, day) = clock.next_monday();
                                Opponent {
                                    portrait: front_file(silver.raw()),
                                    silhouette: !shown,
                                    caption: language.s("라이벌 · 주 1회"),
                                    title: label.clone(),
                                    count: t.boss_members(cx, silver).len(),
                                    prize: Some(t.boss_prize(cx, silver)),
                                    status: Some(if open {
                                        language.s("이번 주 도전할 수 있어요")
                                    } else {
                                        language.t(
                                            "다음 도전 {month}월 {day}일 {weekday} 0시",
                                            &[
                                                ("month", &month.to_string()),
                                                ("day", &day.to_string()),
                                                ("weekday", &weekday_name(2, language)),
                                            ],
                                        )
                                    }),
                                    note: (shown && open).then(|| language.s("이번 주")),
                                    challenge: open.then(|| Challenge {
                                        command: Command::StartJohtoBoss(silver, week_start),
                                        name: label.clone(),
                                        rematch: false,
                                    }),
                                    name: label,
                                    ..Opponent::default()
                                }
                            }
                            Boss::Kanto(trainer) => {
                                let shown = known(t, trainer.raw());
                                let label = if shown {
                                    trainer.name(language)
                                } else {
                                    "???".to_owned()
                                };
                                let beaten = t.has_defeated(trainer.raw());
                                let next = t.next_special_trainer() == Some(trainer);
                                let lock = if beaten || next {
                                    None
                                } else if t.revealed_special_trainers().contains(&trainer) {
                                    Some(language.s("앞의 보스를 이기면 도전할 수 있어요."))
                                } else {
                                    Some(language.s("관동 배지 8개를 모으면 도전할 수 있어요."))
                                };
                                let can = t.can_battle(trainer, (weekday, hour), clock.now);
                                let (species, level) = if beaten {
                                    trainer.rematch_ace()
                                } else {
                                    trainer.ace()
                                };
                                let green = trainer == SpecialTrainer::Green;
                                Opponent {
                                    portrait: front_file(trainer.raw()),
                                    silhouette: !shown,
                                    caption: if !beaten {
                                        language.s("보스")
                                    } else if can {
                                        language.s("지금 재대결할 수 있어요")
                                    } else if green {
                                        let schedule = SpecialTrainer::GREEN_SCHEDULE;
                                        let won = t.has_won_rematch(
                                            trainer.raw(),
                                            clock.now,
                                            weekday,
                                            schedule,
                                        );
                                        rematch_caption(won, schedule, language)
                                    } else {
                                        language.s("사천왕과 챔피언을 이기면 다시 나타나요")
                                    },
                                    rematch_party: beaten && green,
                                    title: label.clone(),
                                    count: trainer.entries().len(),
                                    ace: shown.then(|| (name(species), level as u32)),
                                    cleared: beaten,
                                    lock,
                                    note: (beaten && has_silver).then(|| language.s("승리")),
                                    // The question stays "도전할까요?" for them, as on macOS.
                                    challenge: can.then(|| Challenge {
                                        command: Command::StartSpecialTrainer(
                                            trainer,
                                            (weekday, hour),
                                        ),
                                        name: label.clone(),
                                        rematch: false,
                                    }),
                                    name: label,
                                    ..Opponent::default()
                                }
                            }
                        });
                    }
                }
            }
        }
        let list = bosses(t);
        let bosses_done = list
            .iter()
            .filter(|b| match b {
                Boss::Silver => t.has_defeated(JohtoBoss::Silver.raw()),
                Boss::Kanto(trainer) => t.has_defeated(trainer.raw()),
            })
            .count();
        let conquered = bosses_done == list.len() && !list.contains(&Boss::Silver);
        Model {
            selectable,
            current,
            opponents,
            kanto: GymBadge::ALL
                .iter()
                .map(|b| Item {
                    image: badge_file(b.raw()),
                    short_name: b.short_name(language),
                })
                .collect(),
            johto: JohtoGymBadge::ALL
                .iter()
                .map(|b| Item {
                    image: badge_file(b.raw()),
                    short_name: b.short_name(language),
                })
                .collect(),
            tier,
            johto_tier,
            league_done,
            bosses_done,
            bosses_title: language.s(if conquered {
                "관동 정복!"
            } else {
                "보스"
            }),
            lead_level: 0,
            hint: None,
            icon: menu_file(IDS[0]),
            pages,
        }
    }
}

/// The Kanto and Johto cards' caption.
fn leader_caption(
    cleared: bool,
    rematch_party: bool,
    open: bool,
    won: bool,
    schedule: (u32, bool),
    language: Language,
) -> String {
    match (cleared, rematch_party, open) {
        (false, ..) => language.s("다음 관장"),
        (true, false, _) => language.s("이긴 관장"),
        (true, true, true) => language.s("지금 재대결할 수 있어요"),
        (true, true, false) => rematch_caption(won, schedule, language),
    }
}

/// `rematchCaption`: after today's win the card names next week's day.
fn rematch_caption(won: bool, schedule: (u32, bool), language: Language) -> String {
    if won {
        language.t(
            "다음 재대결 다음 주 {weekday}",
            &[("weekday", &weekday_name(schedule.0, language))],
        )
    } else {
        schedule_text(schedule, language)
    }
}

fn badge_file(id: &str) -> String {
    format!("MenuUIIcons/gym-badge-{id}.png")
}

/// The HGSS front picture of a Johto leader or boss.
fn front_file(id: &str) -> String {
    format!("HGSSGymLeaderArtwork/gym-front-{id}-0.png")
}

pub struct Badges {
    pub model: Model,
    pub selection: Option<usize>,
    pub focus: Focus,
    /// Pictures by resource path, portraits trimmed to their opaque pixels.
    images: HashMap<String, Option<Rc<Image>>>,
    ball: Option<Rc<Image>>,
}

/// The pictures the screen draws, for the worker to read.
pub fn files() -> Vec<String> {
    let mut files: Vec<String> = IDS
        .iter()
        .flat_map(|id| [badge_file(id), format!("TrainerSprites/{id}.png")])
        .collect();
    files.extend(
        JohtoGymBadge::ALL
            .iter()
            .flat_map(|b| [badge_file(b.raw()), front_file(b.raw())]),
    );
    files.extend(JohtoBoss::ALL.iter().map(|b| front_file(b.raw())));
    files.extend(SpecialTrainer::ALL.iter().map(|t| front_file(t.raw())));
    let johto = JohtoGymBadge::ALL.iter().map(|b| b.raw());
    files.extend(
        IDS.into_iter()
            .chain(johto)
            .chain(["crown", "champion"])
            .map(menu_file),
    );
    files
}

impl Badges {
    pub fn load(assets: &Assets) -> Badges {
        let images = files()
            .into_iter()
            .map(|f| {
                let image = assets.image(&f);
                let portrait = f.starts_with("TrainerSprites/") || f.contains("gym-front-");
                let image = if portrait {
                    image.map(|p| Rc::new(trimmed(&p)))
                } else {
                    image
                };
                (f, image)
            })
            .collect();
        Badges {
            model: Model::default(),
            selection: None,
            focus: Focus::Badges,
            images,
            ball: assets.image("PartyUI/party-ball.png"),
        }
    }

    fn image(&self, path: &str) -> Option<&Rc<Image>> {
        self.images.get(path)?.as_ref()
    }

    /// Badge `id`'s picture (`gym-badge-<id>.png`).
    pub fn badge_image(&self, id: &str) -> Option<Rc<Image>> {
        self.image(&badge_file(id)).cloned()
    }

    /// Back to the badges with the cursor on the current challenge (`onDisappear`).
    pub fn reset(&mut self) {
        self.selection = None;
        self.focus = Focus::Badges;
    }

    /// The cursor on leader `id`, when it can be selected.
    pub fn select(&mut self, id: &str) {
        let place = |page: Page, index: usize| {
            let before = self.model.pages.iter().take_while(|p| p.0 != page);
            self.model
                .pages
                .iter()
                .any(|p| p.0 == page)
                .then(|| before.map(|p| p.1).sum::<usize>() + index)
        };
        let kanto = IDS.iter().position(|k| *k == id);
        let johto = JohtoGymBadge::ALL.iter().position(|b| b.raw() == id);
        self.selection = kanto
            .and_then(|i| place(Page::Kanto, i))
            .or_else(|| johto.and_then(|i| place(Page::Johto, i)));
    }

    /// `slot(_:game:)`: the selection when selectable, else the current challenge.
    pub fn slot(&self) -> usize {
        match self.selection {
            Some(s) if self.model.selectable.contains(&s) => s,
            _ => self.model.current,
        }
    }

    fn location(&self) -> (Page, usize) {
        locate(&self.model.pages, self.slot())
    }

    fn opponent(&self) -> Option<&Opponent> {
        self.model.opponents.get(self.slot())
    }

    /// `challengeAction`.
    pub fn challenge(&self) -> Option<&Challenge> {
        self.opponent()?.challenge.as_ref()
    }

    fn enabled(&self) -> bool {
        self.model.hint.is_none() && self.challenge().is_some()
    }

    fn start(&self) -> Option<Action> {
        if self.model.hint.is_some() {
            return None;
        }
        self.challenge().cloned().map(Action::Challenge)
    }

    /// `turn(to:)`: back lands on the page's last open slot, forward on its current challenge or first slot.
    fn turn(&mut self, position: usize) {
        let Some(&(page, count)) = self.model.pages.get(position) else {
            return;
        };
        let base = base_of(&self.model.pages, page).unwrap_or(0);
        let open: Vec<usize> = self
            .model
            .selectable
            .iter()
            .copied()
            .filter(|s| (base..base + count).contains(s))
            .collect();
        let here = self.page_position();
        if open.contains(&self.model.current) {
            self.selection = Some(self.model.current);
        } else if let Some(&target) = if position < here {
            open.last()
        } else {
            open.first()
        } {
            self.selection = Some(target);
        }
    }

    fn page_position(&self) -> usize {
        let page = self.location().0;
        self.model
            .pages
            .iter()
            .position(|p| p.0 == page)
            .unwrap_or(0)
    }

    /// `handle(_:)`.
    pub fn key(&mut self, key: Key) -> Option<Action> {
        let action_focus = if self.enabled() {
            Focus::Challenge
        } else {
            Focus::Back
        };
        let slot = self.slot();
        let (page, index) = self.location();
        match (self.focus, key) {
            (_, Key::Cancel | Key::Back) => return Some(Action::Close),
            (Focus::Badges, Key::Down) if self.enabled() && page != Page::League => {
                self.focus = Focus::Challenge
            }
            (Focus::Badges, Key::Left) => {
                if let Some(&t) = self.model.selectable.iter().rev().find(|&&s| s < slot) {
                    self.selection = Some(t);
                }
            }
            (Focus::Badges, Key::Right) => {
                if let Some(&t) = self.model.selectable.iter().find(|&&s| s > slot) {
                    self.selection = Some(t);
                }
            }
            (Focus::Badges, Key::Up | Key::Down) => {
                // Each page is a grid of its own: ↓ from its last row goes to the buttons.
                let base = slot - index;
                let count = self
                    .model
                    .pages
                    .iter()
                    .find(|p| p.0 == page)
                    .map_or(0, |p| p.1);
                let local: Vec<usize> = self
                    .model
                    .selectable
                    .iter()
                    .filter(|s| (base..base + count).contains(s))
                    .map(|s| s - base)
                    .collect();
                let lance = JohtoBoss::LEAGUE.len() - 1;
                let target = match page {
                    Page::Kanto | Page::Johto if local.contains(&index) => {
                        grid_move(key, index, &local)
                    }
                    // Lance stands above the four.
                    Page::League if key == Key::Up && index < lance => lance,
                    Page::League if key == Key::Down && index == lance => 1,
                    _ => index,
                };
                if target != index {
                    self.selection = Some(base + target);
                } else if key == Key::Down {
                    self.focus = action_focus;
                }
            }
            (Focus::Badges, Key::Confirm) => self.focus = action_focus,
            (Focus::Challenge, Key::Up | Key::Left) => self.focus = Focus::Badges,
            (Focus::Challenge, Key::Down | Key::Right) => self.focus = Focus::Back,
            (Focus::Challenge, Key::Confirm) => return self.start(),
            (Focus::Back, Key::Up | Key::Left) => {
                self.focus = if action_focus == Focus::Challenge {
                    Focus::Challenge
                } else {
                    Focus::Badges
                }
            }
            (Focus::Back, Key::Confirm) => return Some(Action::Close),
            _ => {}
        }
        None
    }

    /// A click picks a slot, turns the page, or presses 도전 or 돌아가기.
    pub fn click(
        &mut self,
        fonts: &Fonts,
        language: Language,
        point: (f64, f64),
    ) -> Option<Action> {
        if back_rect().contains(point) {
            return Some(Action::Close);
        }
        if let Some(rect) = self.button_rect(fonts, language)
            && rect.contains(point)
            && self.enabled()
        {
            return self.start();
        }
        let position = self.page_position();
        let (left, right) = self.arrow_rects(fonts);
        if left.is_some_and(|r| r.contains(point)) {
            self.turn(position - 1);
            return None;
        }
        if right.is_some_and(|r| r.contains(point)) {
            self.turn(position + 1);
            return None;
        }
        let slot = self.slot();
        let (page, index) = self.location();
        let base = slot - index;
        let count = self.model.pages.get(position).map_or(0, |p| p.1);
        let hit = (0..count).find(|&i| cell_rect(page, i, count).contains(point))?;
        if self.model.selectable.contains(&(base + hit)) {
            self.selection = Some(base + hit);
            self.focus = Focus::Badges;
        }
        None
    }

    /// The header's ◀ and ▶ when there is a page that way.
    fn arrow_rects(&self, fonts: &Fonts) -> (Option<Rect>, Option<Rect>) {
        let position = self.page_position();
        let y = header_y(fonts) + (header_height(fonts) - ARROW) / 2.0;
        (
            (position > 0).then(|| Rect::new(4.0, y, ARROW, ARROW)),
            (position + 1 < self.model.pages.len())
                .then(|| Rect::new(508.0 - ARROW, y, ARROW, ARROW)),
        )
    }

    fn button_label(&self, language: Language) -> String {
        let cleared = self.opponent().is_some_and(|o| o.cleared);
        language.s(if cleared { "재대결" } else { "도전" })
    }

    /// The card's 도전 button, or None when the card shows 승리 or nothing.
    fn button_rect(&self, fonts: &Fonts, language: Language) -> Option<Rect> {
        self.challenge()?;
        let w = hgss::button_width(fonts, &self.button_label(language));
        Some(Rect::new(502.0 - w, CARD.y + 6.0 + 104.0 - 44.0, w, 44.0))
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        prompt: &str,
        k: f64,
    ) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);

        // HGSSMenuHeading, as the main menu draws it.
        let heading = Style::medium(20.0, INK);
        let row = fonts.line_height(heading.face, heading.size).max(26.0);
        if let Some(icon) = self.image(&self.model.icon) {
            let y = 4.0 + (row - 26.0) / 2.0;
            canvas.draw_picture(icon, (10.0 * k, y * k), (40.0 * k, 32.0 * k), 1.0);
        }
        let title_y = 4.0 + (row - fonts.line_height(heading.face, heading.size)) / 2.0 + 1.0;
        text::draw(
            fonts,
            canvas,
            heading,
            &language.s("배지"),
            (62.0, title_y),
            k,
            1.0,
        );

        self.draw_header(canvas, fonts, language, k);
        hgss::fill_frame(canvas, CASE_RECT, hgss::RADIUS_PANEL, 1.0, CASE, 1.0, k);
        hgss::stroke_frame(canvas, CASE_RECT, hgss::RADIUS_PANEL, 1.0, 2.0, INK, 1.0, k);
        let (page, _) = self.location();
        match page {
            Page::Kanto => self.draw_badges(canvas, fonts, &self.model.kanto, self.model.tier, k),
            Page::Johto => {
                self.draw_badges(canvas, fonts, &self.model.johto, self.model.johto_tier, k)
            }
            Page::League | Page::Bosses => self.draw_figures(canvas, fonts, page, k),
        }
        self.draw_card(canvas, fonts, language, k);

        // HGSSPromptBar with 돌아가기, under 4 points of padding.
        let back = back_rect();
        let bar = Rect::new(8.0, back.y, back.x - 8.0 - 8.0, 44.0);
        hgss::fill_frame(canvas, bar, hgss::RADIUS_PANEL, 1.0, WHITE, 1.0, k);
        hgss::stroke_frame(
            canvas,
            bar,
            hgss::RADIUS_CONTROL,
            1.0,
            4.0,
            PROMPT_GOLD,
            1.0,
            k,
        );
        let style = Style::medium(18.0, INK);
        let y = bar.y + (bar.h - fonts.line_height(style.face, style.size)) / 2.0;
        text::draw(fonts, canvas, style, prompt, (bar.x + 8.0, y), k, 1.0);
        let state = if self.focus == Focus::Back {
            ButtonState::Selected
        } else {
            ButtonState::Normal
        };
        hgss::button(
            canvas,
            fonts,
            &language.s("돌아가기"),
            back,
            state,
            false,
            k,
        );

        hgss::stroke_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, 2.0, SLATE, 1.0, k);
    }

    /// The page's title, its progress bars and "n/total", between ◀ and ▶.
    fn draw_header(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let (page, _) = self.location();
        let m = &self.model;
        let (label, done, total) = match page {
            Page::Kanto => (language.s("관동 배지"), m.tier, GymBadge::ALL.len()),
            Page::Johto => (
                language.s("성도 배지"),
                m.johto_tier,
                JohtoGymBadge::ALL.len(),
            ),
            Page::League => (language.s("사천왕"), m.league_done, JohtoBoss::LEAGUE.len()),
            Page::Bosses => (
                m.bosses_title.clone(),
                m.bosses_done,
                m.pages.last().map_or(0, |p| p.1),
            ),
        };
        let title = Style::new(Face::Bold, 18.0, INK);
        let count = Style::new(Face::Bold, 16.0, INK);
        let (y, height) = (header_y(fonts), header_height(fonts));
        let centre = |s: Style| y + (height - fonts.line_height(s.face, s.size)) / 2.0;
        let (left, right) = self.arrow_rects(fonts);
        if let Some(r) = left {
            super::bag::page_arrow(canvas, r, false, true, k);
        }
        if let Some(r) = right {
            super::bag::page_arrow(canvas, r, true, true, k);
        }
        let x = left.map_or(4.0, |r| r.x + r.w + 8.0);
        text::draw(fonts, canvas, title, &label, (x, centre(title)), k, 1.0);
        let label = format!("{done}/{total}");
        let end = right.map_or(508.0, |r| r.x - 8.0);
        let x = end - fonts.width(count, &label);
        text::draw(fonts, canvas, count, &label, (x, centre(count)), k, 1.0);
        let bars = x - 8.0 - (total as f64 * 10.0 + total.saturating_sub(1) as f64 * 3.0);
        for i in 0..total {
            let r = Rect::new(bars + i as f64 * 13.0, y + (height - 6.0) / 2.0, 10.0, 6.0);
            if i < done {
                hgss::fill_rect(canvas, r, GOLD, 1.0, k);
            } else {
                hgss::fill_rect(canvas, r, SLATE, 0.35, k);
            }
        }
    }

    fn draw_badges(&self, canvas: &mut Canvas, fonts: &Fonts, items: &[Item], tier: usize, k: f64) {
        let (_, selected) = self.location();
        for (i, item) in items.iter().enumerate() {
            let cell = slot_rect(i);
            let (earned, upcoming) = (i < tier, i == tier);
            let zone = Rect::new(cell.x + (cell.w - 50.0) / 2.0, cell.y, 50.0, 38.0);
            let ellipse = Rect::new(zone.x + 5.0, zone.y + 2.0, 40.0, 34.0);
            fill_ellipse(canvas, ellipse, 0x000000, 0.28, k);
            if let Some(image) = self.image(&item.image) {
                let opacity = if earned {
                    1.0
                } else if upcoming {
                    0.75
                } else {
                    0.55
                };
                let image = if earned {
                    image.clone()
                } else {
                    Rc::new(multiplied(image, 0.08))
                };
                canvas.draw_picture(
                    &image,
                    ((zone.x + 9.0) * k, (zone.y + 3.0) * k),
                    (32.0 * k, 32.0 * k),
                    opacity,
                );
            }
            if self.focus == Focus::Badges && i == selected {
                // ponytail: the 0.5 s blink is left out (no timer at rest); add a coalesced timer while the case shows if wanted.
                stroke_rect(canvas, zone, 2.0, GOLD, k);
            }
            let bright = earned || upcoming;
            let style = Style::new(
                if bright { Face::Bold } else { Face::Regular },
                12.0,
                if bright { PAPER } else { SLATE },
            );
            let x = cell.x + (cell.w - fonts.width(style, &item.short_name)) / 2.0;
            text::draw(
                fonts,
                canvas,
                style,
                &item.short_name,
                (x, zone.y + 41.0),
                k,
                1.0,
            );
        }
    }

    /// The league (Lance above the four) and the bosses in a row, each a figure with its name and note; an
    /// unknown one is a slate silhouette ("???").
    fn draw_figures(&self, canvas: &mut Canvas, fonts: &Fonts, page: Page, k: f64) {
        let (_, selected) = self.location();
        let base = self.slot() - selected;
        let count = self
            .model
            .pages
            .iter()
            .find(|p| p.0 == page)
            .map_or(0, |p| p.1);
        let name_style = Style::new(Face::Bold, 12.0, WHITE);
        let note_style = Style::new(Face::Bold, 11.0, GOLD);
        let lh = |s: Style| fonts.line_height(s.face, s.size);
        for i in 0..count {
            let Some(o) = self.model.opponents.get(base + i) else {
                continue;
            };
            let cell = cell_rect(page, i, count);
            let picture = self.image(&o.portrait).map(|p| {
                if o.silhouette {
                    Rc::new(tinted(p, SLATE))
                } else {
                    p.clone()
                }
            });
            let note = o.note.as_deref();
            if page == Page::League {
                // A square picture box, the name and the (always reserved) note line beside it.
                let text_w = fonts
                    .width(name_style, &o.name)
                    .max(note.map_or(0.0, |n| fonts.width(note_style, n)));
                let w = FIGURE + 4.0 + text_w;
                let x = cell.x + (cell.w - w) / 2.0;
                let y = cell.y + (cell.h - FIGURE) / 2.0;
                if let Some(p) = &picture {
                    fit(canvas, p, Rect::new(x, y, FIGURE, FIGURE), 1.0, k);
                }
                let th = lh(name_style) + 1.0 + lh(note_style);
                let ty = cell.y + (cell.h - th) / 2.0;
                let tx = x + FIGURE + 4.0;
                text::draw(fonts, canvas, name_style, &o.name, (tx, ty), k, 1.0);
                if let Some(n) = note {
                    text::draw(
                        fonts,
                        canvas,
                        note_style,
                        n,
                        (tx, ty + lh(name_style) + 1.0),
                        k,
                        1.0,
                    );
                }
            } else {
                let line = lh(name_style).max(note.map_or(0.0, |_| lh(note_style)));
                let image = Rect::new(
                    cell.x + 4.0,
                    cell.y + 4.0,
                    cell.w - 8.0,
                    cell.h - 8.0 - 3.0 - line,
                );
                if let Some(p) = &picture {
                    fit(canvas, p, image, 1.0, k);
                }
                let name_w = fonts.width(name_style, &o.name);
                let note_w = note.map_or(0.0, |n| 4.0 + fonts.width(note_style, n));
                let x = cell.x + (cell.w - name_w - note_w) / 2.0;
                let y = image.y + image.h + 3.0;
                text::draw(fonts, canvas, name_style, &o.name, (x, y), k, 1.0);
                if let Some(n) = note {
                    let ny = y + (line - lh(note_style)) / 2.0;
                    text::draw(fonts, canvas, note_style, n, (x + name_w + 4.0, ny), k, 1.0);
                }
            }
            if self.focus == Focus::Badges && i == selected {
                hgss::stroke_frame(canvas, cell, hgss::RADIUS_CONTROL, 1.0, 2.0, GOLD, 1.0, k);
            }
        }
    }

    /// `opponentRow`: portrait, caption, title, closed balls and count, the lock text or the ace, the badge at
    /// stake, and the prize over 도전 (or 승리).
    fn draw_card(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let Some(o) = self.opponent() else {
            return;
        };
        hgss::fill_frame(canvas, CARD, hgss::RADIUS_PANEL, 1.0, PAPER, 1.0, k);
        hgss::stroke_frame(canvas, CARD, hgss::RADIUS_PANEL, 1.0, 2.0, SLATE, 1.0, k);
        let top = CARD.y + 6.0;
        let portrait = Rect::new(10.0, top, 78.0, 104.0);
        hgss::fill_frame(
            canvas,
            portrait,
            hgss::RADIUS_CONTROL,
            1.0,
            hgss::AQUA,
            0.45,
            k,
        );
        if let Some(image) = self.image(&o.portrait) {
            if o.silhouette {
                fit(canvas, &multiplied(image, 0.0), portrait, 1.0, k);
            } else {
                fit(canvas, image, portrait, 1.0, k);
            }
        }

        // The right column: the prize, then 도전 (or 승리) at the bottom.
        let small = Style::new(Face::Regular, 12.0, INK);
        let prize = o
            .prize
            .map(|p| language.t("상금 {prize}원", &[("prize", &p.to_string())]));
        let prize_w = prize.as_ref().map_or(0.0, |p| fonts.width(small, p));
        if let Some(prize) = &prize {
            text::draw(fonts, canvas, small, prize, (502.0 - prize_w, top), k, 1.0);
        }
        let challengeable = o.challenge.is_some();
        let button_w = match self.button_rect(fonts, language) {
            Some(rect) if o.lock.is_none() => {
                let state = match (self.focus == Focus::Challenge, self.model.hint.is_none()) {
                    (_, false) => ButtonState::Disabled,
                    (true, true) => ButtonState::Selected,
                    _ => ButtonState::Normal,
                };
                hgss::button(
                    canvas,
                    fonts,
                    &self.button_label(language),
                    rect,
                    state,
                    false,
                    k,
                );
                rect.w
            }
            None if o.cleared && o.lock.is_none() => {
                let won = Style::new(Face::Bold, 16.0, GOLD);
                let label = language.s("승리");
                let w = fonts.width(won, &label);
                let h = fonts.line_height(won.face, won.size);
                text::draw(
                    fonts,
                    canvas,
                    won,
                    &label,
                    (502.0 - w, top + 104.0 - h),
                    k,
                    1.0,
                );
                w
            }
            _ => 0.0,
        };
        let column = 502.0 - prize_w.max(button_w);

        // The badge at stake, 72 points turned −14° in an 84×104 column; dark until won.
        if let Some(image) = o.stake.as_deref().and_then(|s| self.image(s)) {
            let stake = Rect::new(column - 10.0 - 84.0, top, 84.0, 104.0);
            let (image, opacity) = if o.cleared {
                (image.clone(), 0.9)
            } else {
                (Rc::new(multiplied(image, 0.08)), 0.12)
            };
            rotated(
                canvas,
                &image,
                (stake.x + 42.0, stake.y + 52.0),
                72.0,
                -14.0,
                opacity,
                k,
            );
        }

        // The text column: caption, title, the closed balls and count, then a line between two spacers.
        let x = 98.0;
        let caption = Style::new(Face::Regular, 12.0, SLATE);
        let title = Style::new(Face::Bold, 18.0, INK);
        let lh = |s: Style| fonts.line_height(s.face, s.size);
        text::draw(fonts, canvas, caption, &o.caption, (x, top), k, 1.0);
        let mut y = top + lh(caption) + 3.0;
        text::draw(fonts, canvas, title, &o.title, (x, y), k, 1.0);
        y += lh(title) + 3.0;
        for i in 0..o.count {
            if let Some(ball) = &self.ball {
                let at = ((x + i as f64 * 16.0) * k, y * k);
                canvas.draw_picture(ball, at, (16.0 * k, 16.0 * k), 1.0);
            }
        }
        let count = language.t("포켓몬 {count}마리", &[("count", &o.count.to_string())]);
        text::draw(fonts, canvas, small, &count, (x, y + 18.0), k, 1.0);
        y += 18.0 + lh(small) + 3.0;
        let line = if let (Some(lock), None) = (&o.lock, &o.ace) {
            Some((lock.clone(), small))
        } else if let (true, Some(hint)) = (challengeable, &self.model.hint) {
            Some((hint.clone(), Style::new(Face::Regular, 12.0, CORAL)))
        } else if let Some(status) = &o.status {
            let style = if challengeable {
                Style::new(Face::Bold, 12.0, CORAL)
            } else {
                small
            };
            Some((status.clone(), style))
        } else {
            o.ace.as_ref().map(|(species, level)| {
                let behind = challengeable && self.model.lead_level < *level;
                let text = language.t(
                    if o.rematch_party {
                        "재대결 대표 {pokemon} Lv.{level}"
                    } else {
                        "대표 {pokemon} Lv.{level}"
                    },
                    &[("pokemon", species), ("level", &level.to_string())],
                );
                let style = if behind {
                    Style::new(Face::Bold, 12.0, CORAL)
                } else {
                    small
                };
                (text, style)
            })
        };
        if let Some((line, style)) = line {
            let free = (top + 104.0 - y - 3.0 - lh(style) - 3.0).max(0.0);
            text::draw(
                fonts,
                canvas,
                style,
                &line,
                (x, y + free / 2.0 + 3.0),
                k,
                1.0,
            );
        }
    }
}

fn header_height(fonts: &Fonts) -> f64 {
    fonts
        .line_height(Face::Bold, 18.0)
        .max(fonts.line_height(Face::Bold, 16.0))
        .max(ARROW)
}

fn header_y(fonts: &Fonts) -> f64 {
    CASE_RECT.y - 4.0 - header_height(fonts)
}

/// Slot `i` of `count` on `page`: a badge cell, or a league or boss figure.
fn cell_rect(page: Page, i: usize, count: usize) -> Rect {
    let inner = Rect::new(
        CASE_RECT.x + 6.0,
        CASE_RECT.y + 6.0,
        CASE_RECT.w - 12.0,
        CASE_RECT.h - 12.0,
    );
    match page {
        Page::Kanto | Page::Johto => slot_rect(i),
        Page::League => {
            let w = (inner.w - 12.0) / 4.0;
            let h = (inner.h - 4.0) / 2.0;
            let lance = JohtoBoss::LEAGUE.len() - 1;
            if i == lance {
                Rect::new(inner.x + (inner.w - w) / 2.0, inner.y, w, h)
            } else {
                Rect::new(inner.x + i as f64 * (w + 4.0), inner.y + h + 4.0, w, h)
            }
        }
        Page::Bosses => {
            let n = count.max(1) as f64;
            let w = (inner.w - 4.0 * (n - 1.0)) / n;
            Rect::new(inner.x + i as f64 * (w + 4.0), inner.y, w, inner.h)
        }
    }
}

/// `renderingMode(.template)`: the picture's shape in one colour.
fn tinted(image: &Image, color: u32) -> Image {
    let channel = |a: u32, shift: u32| ((((color >> shift) & 255) * a + 127) / 255) << shift;
    Image {
        width: image.width,
        height: image.height,
        pixels: image
            .pixels
            .iter()
            .map(|&p| {
                let a = p >> 24;
                (a << 24) | channel(a, 16) | channel(a, 8) | channel(a, 0)
            })
            .collect(),
    }
}

const CASE_RECT: Rect = Rect {
    x: 4.0,
    y: 59.0,
    w: 504.0,
    h: 126.0,
};
const CARD: Rect = Rect {
    x: 4.0,
    y: 189.0,
    w: 504.0,
    h: 116.0,
};

fn back_rect() -> Rect {
    Rect::new(408.0, 332.0, 96.0, 44.0)
}

/// Badge `i`'s cell in the 4-column case: 6 points in, 4 apart, 55 tall.
fn slot_rect(i: usize) -> Rect {
    let w = (CASE_RECT.w - 12.0 - 12.0) / 4.0;
    Rect::new(
        CASE_RECT.x + 6.0 + (i % 4) as f64 * (w + 4.0),
        CASE_RECT.y + 6.0 + (i / 4) as f64 * 59.0,
        w,
        55.0,
    )
}

/// `GameGridNavigation.move` with selectable slots, 4 columns.
fn grid_move(key: Key, current: usize, available: &[usize]) -> usize {
    let (row, column) = ((current / 4) as i64, (current % 4) as i64);
    let candidates = available.iter().copied().filter(|&t| {
        let (r, c) = ((t / 4) as i64, (t % 4) as i64);
        match key {
            Key::Up => r < row,
            Key::Down => r > row,
            Key::Left => c < column,
            Key::Right => c > column,
            _ => false,
        }
    });
    let score = |t: usize| {
        let (rows, cols) = (
            ((t / 4) as i64 - row).abs(),
            ((t % 4) as i64 - column).abs(),
        );
        if matches!(key, Key::Up | Key::Down) {
            rows * 1000 + cols
        } else {
            cols * 1000 + rows
        }
    };
    candidates.min_by_key(|&t| (score(t), t)).unwrap_or(current)
}

/// `HGSSGymChallengeView.trimmed`: the picture cropped to its opaque pixels.
pub(crate) fn trimmed(image: &Image) -> Image {
    let (mut x0, mut y0, mut x1, mut y1) = (image.width, image.height, 0, 0);
    for y in 0..image.height {
        for x in 0..image.width {
            if image.pixels[(y * image.width + x) as usize] >> 24 != 0 {
                (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x + 1), y1.max(y + 1));
            }
        }
    }
    if x1 <= x0 {
        return image.crop(0, 0, image.width, image.height);
    }
    image.crop(x0, y0, x1 - x0, y1 - y0)
}

/// `colorMultiply(Color(white:))` on premultiplied pixels.
fn multiplied(image: &Image, white: f64) -> Image {
    let scale =
        |p: u32, shift: u32| ((((p >> shift) & 255) as f64 * white).round() as u32) << shift;
    Image {
        width: image.width,
        height: image.height,
        pixels: image
            .pixels
            .iter()
            .map(|&p| (p & 0xFF00_0000) | scale(p, 16) | scale(p, 8) | scale(p, 0))
            .collect(),
    }
}

/// `scaledToFit` with no interpolation, centred in `rect`.
fn fit(canvas: &mut Canvas, image: &Image, rect: Rect, opacity: f64, k: f64) {
    if image.width == 0 || image.height == 0 {
        return;
    }
    let s = (rect.w / f64::from(image.width)).min(rect.h / f64::from(image.height));
    let (w, h) = (f64::from(image.width) * s, f64::from(image.height) * s);
    let at = (
        (rect.x + (rect.w - w) / 2.0) * k,
        (rect.y + (rect.h - h) / 2.0) * k,
    );
    canvas.draw_picture(image, at, (w * k, h * k), opacity);
}

/// The picture `size` points square, centred at `centre` and turned `degrees`, nearest-sampled.
pub(crate) fn rotated(
    canvas: &mut Canvas,
    image: &Image,
    centre: (f64, f64),
    size: f64,
    degrees: f64,
    opacity: f64,
    k: f64,
) {
    if image.width == 0 || image.height == 0 {
        return;
    }
    let (sin, cos) = degrees.to_radians().sin_cos();
    let (cx, cy) = (centre.0 * k, centre.1 * k);
    let half = size * k / 2.0;
    let reach = half * std::f64::consts::SQRT_2;
    let alpha = (opacity.clamp(0.0, 1.0) * 255.0).round() as u32;
    let y0 = (cy - reach).floor().max(0.0) as i64;
    let y1 = ((cy + reach).ceil() as i64).min(i64::from(canvas.height));
    let x0 = (cx - reach).floor().max(0.0) as i64;
    let x1 = ((cx + reach).ceil() as i64).min(i64::from(canvas.width));
    for ty in y0..y1 {
        for tx in x0..x1 {
            let (dx, dy) = (tx as f64 + 0.5 - cx, ty as f64 + 0.5 - cy);
            // Inverse rotation back into the upright square.
            let (u, v) = (dx * cos + dy * sin + half, -dx * sin + dy * cos + half);
            if u < 0.0 || v < 0.0 || u >= 2.0 * half || v >= 2.0 * half {
                continue;
            }
            let sx = ((u / (2.0 * half)) * f64::from(image.width)) as u32;
            let sy = ((v / (2.0 * half)) * f64::from(image.height)) as u32;
            let source = image.pixels
                [(sy.min(image.height - 1) * image.width + sx.min(image.width - 1)) as usize];
            let s = |shift: u32| ((((source >> shift) & 255) * alpha + 127) / 255) << shift;
            let source = s(24) | s(16) | s(8) | s(0);
            let target = &mut canvas.pixels[(ty * i64::from(canvas.width) + tx) as usize];
            *target = crate::canvas::over(source, *target);
        }
    }
}

fn fill_ellipse(canvas: &mut Canvas, rect: Rect, color: u32, opacity: f64, k: f64) {
    let (cx, cy) = ((rect.x + rect.w / 2.0) * k, (rect.y + rect.h / 2.0) * k);
    let (rx, ry) = (rect.w / 2.0 * k, rect.h / 2.0 * k);
    let points: Vec<(f64, f64)> = (0..64)
        .map(|i| {
            let a = i as f64 / 64.0 * std::f64::consts::TAU;
            (cx + rx * a.cos(), cy + ry * a.sin())
        })
        .collect();
    canvas.fill_rings(&[points], color, opacity);
}

fn stroke_rect(canvas: &mut Canvas, r: Rect, line: f64, color: u32, k: f64) {
    hgss::fill_rect(
        canvas,
        Rect::new(r.x - line / 2.0, r.y - line / 2.0, r.w + line, line),
        color,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(r.x - line / 2.0, r.y + r.h - line / 2.0, r.w + line, line),
        color,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(r.x - line / 2.0, r.y + line / 2.0, line, r.h - line),
        color,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(r.x + r.w - line / 2.0, r.y + line / 2.0, line, r.h - line),
        color,
        1.0,
        k,
    );
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::Trainer;

    /// The menu's `bosses_revealed` reads the save the way `bosses` reads the trainer, Green beaten or not.
    #[test]
    fn the_menu_knows_the_boss_page_from_the_save() {
        let data = crate::battle::Data::load();
        for badges in 0..=8 {
            for green in [false, true] {
                let mut save = crate::save::GameSave::default();
                save.encounter.badges = badges;
                let mut t = crate::adventure::trainer(&save, &data);
                if green {
                    t.defeated_special_trainers
                        .push(SpecialTrainer::Green.raw().into());
                }
                assert_eq!(
                    bosses_revealed(&save),
                    !bosses(&t).is_empty(),
                    "{badges} {green}"
                );
            }
        }
    }

    #[test]
    fn the_menu_icon_follows_the_latest_badge() {
        let icon = |kanto: i64, johto: usize, beaten: &[&str]| {
            let mut save = crate::save::GameSave::default();
            save.encounter.badges = kanto;
            save.encounter.earned_johto_badges = JohtoGymBadge::ALL[..johto]
                .iter()
                .map(|b| (b.raw().to_owned(), 0))
                .collect();
            save.encounter.defeated_special_trainers =
                beaten.iter().map(|b| (*b).to_owned()).collect();
            menu_icon(&save)
        };
        let bosses = ["green", "red"];
        for (got, id) in [
            (icon(0, 0, &[]), "boulder"),
            (icon(3, 0, &[]), "thunder"),
            (icon(8, 0, &bosses), "crown"),
            (icon(8, 2, &bosses), "hive"),
            (icon(8, 8, &bosses), "crown"),
            (icon(8, 8, &["lance"]), "champion"),
        ] {
            assert_eq!(got, menu_file(id));
            assert!(files().contains(&got));
        }
    }

    /// Saturday 2026-12-19 20:00 local.
    const CLOCK: Clock = Clock {
        now: 1_766_174_400,
        weekday: 7,
        hour: 20,
        second_of_day: 72_000,
        date: (2026, 12, 19),
    };

    fn trainer(kanto: i64, johto: usize) -> Trainer {
        let mut t = Trainer::new(Vec::new());
        t.badges = kanto;
        t.earned_johto_badges = JohtoGymBadge::ALL[..johto]
            .iter()
            .map(|b| (b.raw().to_owned(), 0))
            .collect();
        t
    }

    fn model(t: &Trainer, clock: Clock) -> Model {
        let data = crate::battle::Data::load();
        let cx = crate::battle::Cx {
            d: &data,
            lang: Language::Korean,
            link: false,
            mirrored: false,
            foe: None,
        };
        Model::of(t, &cx, &|s: &str| s.to_owned(), clock)
    }

    fn case(t: &Trainer) -> Badges {
        let mut b = Badges::load(&Assets::preloaded(Vec::new()));
        b.model = model(t, CLOCK);
        b
    }

    fn command(b: &Badges, slot: usize) -> Option<Command> {
        b.model.opponents[slot]
            .challenge
            .as_ref()
            .map(|c| c.command.clone())
    }

    #[test]
    fn keys_follow_the_macos_badge_case() {
        let mut b = case(&trainer(2, 0));
        assert_eq!(b.slot(), 2, "the cursor starts on the next leader");
        b.key(Key::Right);
        assert_eq!(b.slot(), 8, "→ skips the locked badges to the boss page");
        b.key(Key::Left);
        b.key(Key::Left);
        assert_eq!(b.slot(), 1);
        b.key(Key::Down);
        assert_eq!(
            b.focus,
            Focus::Back,
            "a beaten leader has no 도전 before the eighth badge"
        );
        b.focus = Focus::Badges;
        b.key(Key::Right);
        b.key(Key::Down);
        assert_eq!(
            b.focus,
            Focus::Challenge,
            "↓ from the next leader goes to 도전"
        );
        assert!(matches!(
            b.key(Key::Confirm),
            Some(Action::Challenge(Challenge {
                command: Command::StartGym(GymBadge::Thunder),
                rematch: false,
                ..
            }))
        ));
        b.key(Key::Down);
        assert_eq!(b.focus, Focus::Back);
        assert_eq!(b.key(Key::Confirm), Some(Action::Close));

        let mut hurt = case(&trainer(0, 0));
        hurt.model.hint = Some("포켓몬을 먼저 회복해 주세요.".into());
        hurt.key(Key::Down);
        assert_eq!(hurt.focus, Focus::Back, "a disabled 도전 is skipped");
    }

    /// `pages(for:)`, `selectableSlots`, `slot(nil)`: slots number on across Kanto, Johto, the league and the bosses.
    #[test]
    fn pages_and_slots_number_on_across_the_case() {
        let t = trainer(0, 0);
        assert_eq!(
            pages(&t),
            vec![(Page::Kanto, 8)],
            "no bosses before the first badge"
        );

        let t = trainer(3, 0);
        assert_eq!(pages(&t), vec![(Page::Kanto, 8), (Page::Bosses, 3)]);
        let p = pages(&t);
        assert_eq!(selectable(&t, &p), vec![0, 1, 2, 3, 8, 9, 10]);
        assert_eq!(locate(&p, 9), (Page::Bosses, 1));

        let mut t = trainer(8, 3);
        let p = pages(&t);
        assert_eq!(
            p,
            vec![(Page::Kanto, 8), (Page::Johto, 8), (Page::Bosses, 3)]
        );
        let s = selectable(&t, &p);
        assert_eq!(current(&t, &p, &s), 8 + 3, "the next Johto leader");
        assert!(s.contains(&11) && !s.contains(&12));

        t = trainer(8, 8);
        t.defeated_special_trainers = vec!["will".into(), "koga".into()];
        let p = pages(&t);
        assert_eq!(p[2], (Page::League, 5));
        let s = selectable(&t, &p);
        assert_eq!(current(&t, &p, &s), 16 + 2, "Bruno is next");
        assert_eq!(
            locate(&p, 21),
            (Page::Bosses, 0),
            "Silver opens the boss page"
        );

        t.defeated_special_trainers = ["will", "koga", "bruno", "karen", "lance"]
            .map(String::from)
            .to_vec();
        let p = pages(&t);
        let s = selectable(&t, &p);
        assert_eq!(current(&t, &p, &s), 22, "Green after the league");
    }

    /// `challengeAction` per slot: start, rematch in its slot, the next boss, Silver once a week, Green then Red.
    #[test]
    fn each_slot_sends_its_command() {
        let mut t = trainer(8, 8);
        t.defeated_special_trainers = vec!["will".into(), "green".into()];
        t.met_special_trainers = vec!["will".into(), "green".into(), "silver".into()];
        let b = case(&t);
        let week = CLOCK.week_start();
        // Saturday 18–24: Brock's rematch (Kanto) and Falkner's (Johto) are open, Erika's is not.
        assert_eq!(
            command(&b, 0),
            Some(Command::RematchGym(GymBadge::Boulder, (7, 20)))
        );
        assert_eq!(command(&b, 3), None);
        assert_eq!(
            command(&b, 8),
            Some(Command::RematchJohtoGym(JohtoGymBadge::Zephyr, (7, 20)))
        );
        assert_eq!(command(&b, 9), None);
        assert_eq!(command(&b, 16), None, "Will is beaten");
        assert_eq!(
            command(&b, 17),
            Some(Command::StartJohtoBoss(JohtoBoss::Koga, week))
        );
        assert_eq!(command(&b, 18), None);
        assert!(b.model.opponents[18].lock.is_some());
        assert_eq!(
            b.model.opponents[18].name, "???",
            "Bruno is unknown until met"
        );
        assert_eq!(
            command(&b, 21),
            Some(Command::StartJohtoBoss(JohtoBoss::Silver, week))
        );
        assert_eq!(command(&b, 22), None, "Green waits for Sunday evening");
        assert_eq!(b.model.opponents[22].caption, "재대결 일요일 18~24시");
        assert_eq!(
            command(&b, 23),
            Some(Command::StartSpecialTrainer(SpecialTrainer::Red, (7, 20)))
        );
        assert_eq!(b.model.opponents[23].name, "???");
        assert!(b.model.opponents[21].status.as_deref() == Some("이번 주 도전할 수 있어요"));

        // Silver after this week's battle: the next Monday is 12월 21일.
        t.last_silver_battle_at = Some(CLOCK.now - 60);
        let b = case(&t);
        assert_eq!(command(&b, 21), None);
        assert_eq!(
            b.model.opponents[21].status.as_deref(),
            Some("다음 도전 12월 21일 월요일 0시")
        );
        let confirm = b.model.opponents[17].challenge.clone().map(|c| c.name);
        assert_eq!(
            confirm.as_deref(),
            Some("???"),
            "the question names an unmet boss as on its card"
        );
    }

    /// A won slot, a known but locked boss, Green's Sunday, and the league after Lance.
    #[test]
    fn rematches_and_league_runs_show_on_the_cards() {
        let mut t = trainer(8, 8);
        t.defeated_special_trainers = ["will", "koga", "bruno", "karen", "lance", "green", "red"]
            .map(String::from)
            .to_vec();
        t.rematch_wins
            .insert(GymBadge::Boulder.raw().into(), CLOCK.now - 600);
        let b = case(&t);
        assert_eq!(command(&b, 0), None);
        assert_eq!(b.model.opponents[0].caption, "다음 재대결 다음 주 토요일");
        assert_eq!(b.model.league_done, 5, "a cleared league stays complete");
        assert!(matches!(
            command(&b, 16),
            Some(Command::StartJohtoBoss(JohtoBoss::Will, _))
        ));
        assert_eq!(
            b.model.opponents[23].caption,
            "사천왕과 챔피언을 이기면 다시 나타나요"
        );

        t.league_wins = Some(1);
        t.red_returned = true;
        let sunday = Clock {
            now: CLOCK.now + 86_400,
            weekday: 1,
            ..CLOCK
        };
        let m = model(&t, sunday);
        assert_eq!((m.league_done, m.current), (1, 17));
        let bruno = &m.opponents[18];
        assert_eq!(bruno.caption, "앞의 상대를 이기면 도전할 수 있어요.");
        assert!(bruno.lock.is_some() && bruno.ace.is_some() && bruno.challenge.is_none());
        let green = &m.opponents[22];
        assert_eq!(green.caption, "지금 재대결할 수 있어요");
        assert_eq!(green.ace, Some(("Pidgeot".into(), 72)));
        assert!(green.rematch_party && green.challenge.as_ref().is_some_and(|c| !c.rematch));
        assert!(m.opponents[23].challenge.is_some());
    }

    #[test]
    fn the_league_and_boss_pages_move_like_macos() {
        let mut t = trainer(8, 8);
        t.defeated_special_trainers = vec!["will".into()];
        let mut b = case(&t);
        assert_eq!(b.slot(), 17, "Koga");
        b.key(Key::Up);
        assert_eq!(b.slot(), 20, "↑ goes to Lance above");
        b.key(Key::Down);
        assert_eq!(b.slot(), 17, "↓ from Lance lands on the second of the four");
        b.key(Key::Down);
        assert_eq!(b.focus, Focus::Challenge);
        b.focus = Focus::Badges;
        b.turn(0);
        assert_eq!(b.location().0, Page::Kanto, "◀ lands on Kanto");
        b.turn(3);
        assert_eq!(b.slot(), 21, "▶ to the bosses lands on their first slot");
        // A clicked rematch toast.
        b.select("cascade");
        assert_eq!(b.location(), (Page::Kanto, 1));
        b.select(JohtoGymBadge::ALL[2].raw());
        assert_eq!(b.location(), (Page::Johto, 2));
    }

    #[test]
    fn next_monday_crosses_the_month() {
        let clock = Clock {
            date: (2026, 12, 30),
            weekday: 4,
            ..CLOCK
        };
        assert_eq!(clock.next_monday(), (1, 4));
        assert_eq!(days_from_civil(1970, 1, 1), 0);
    }

    /// Every page and card state draws (pictures may be missing outside the full checkout).
    #[test]
    fn every_page_draws() {
        let fonts = crate::ui::reference::fonts();
        let assets = crate::ui::reference::assets();
        let mut t = trainer(8, 8);
        t.defeated_special_trainers = vec!["will".into(), "green".into()];
        t.met_special_trainers = vec!["will".into(), "green".into(), "silver".into()];
        let mut b = Badges::load(&assets);
        b.model = model(&t, CLOCK);
        b.model.lead_level = 40;
        for slot in [0, 3, 8, 12, 16, 17, 20, 21, 22, 23] {
            b.selection = Some(slot);
            for focus in [Focus::Badges, Focus::Challenge] {
                b.focus = focus;
                let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
                b.draw(
                    &mut canvas,
                    &fonts,
                    Language::Korean,
                    "배지를 모아 보세요.",
                    1.0,
                );
                crate::ui::reference::save(&format!("badges-johto-{slot}"), &canvas);
            }
        }
    }

    #[test]
    fn grid_moves_by_rows_across_the_locked_badges() {
        let all: Vec<usize> = (0..8).collect();
        assert_eq!(grid_move(Key::Down, 1, &all), 5);
        assert_eq!(grid_move(Key::Down, 2, &[0, 1, 2]), 2);
    }
}
