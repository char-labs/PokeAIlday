//! macOS `BattleEntranceTimeline` and `HGSSPartyGauge`: the HGSS battle start (`subscript_0000_StartEncounter`).
//! A wild Pokémon slides in on its platform half dark and brightens, or a Gym Leader slides in, plays its intro
//! with both party gauges and sends out its Pokémon; then "가랏!", the player's throw and the send-out. Ticks run
//! at 60 Hz, two per original frame; positions are DS pixels unless named points.

use serde::Deserialize;

const SLIDE_FRAMES: i64 = 34;
/// `((slideWait + slideFrames) × 20 + 10) / 11`: the slide runs 1.1× the original pace.
pub const ARRIVAL: i64 = (SLIDE_FRAMES * 20 + 10) / 11;
const OPPONENT_HUD_START: i64 = 16;
const HUD_DURATION: i64 = 18;
pub const ANNOUNCEMENT_HOLD: i64 = 60;
const GO_LEAD: i64 = 16;
const RELEASE_FRAME: i64 = 15;
const APPEAR_FRAME: i64 = RELEASE_FRAME + 27;
const TINT_HOLD: i64 = 9;
const TINT_FADE: i64 = 16;
const PLAYER_HUD_DELAY: i64 = (APPEAR_FRAME + TINT_HOLD + TINT_FADE) * 2;
const REDUCED_ANNOUNCEMENT: i64 = 60;
const REDUCED_SEND_OUT: i64 = 16;
const GYM_CHALLENGE_FRAME: i64 = 8;
const GYM_APPEAR_FRAME: i64 = 22;
const GYM_HUD_DELAY: i64 = (GYM_APPEAR_FRAME + TINT_HOLD + TINT_FADE) * 2;
pub const LEADER: (f64, f64) = (192.0, 50.0);
/// `HGSSTrainerBackPose.restX`.
pub const TRAINER_REST_X: f64 = 64.0;
/// `sFadeColors` indexed by the ball, RGB555.
pub fn fade_color(ball: &str) -> u16 {
    let rgb = |r: u16, g: u16, b: u16| r | g << 5 | b << 10;
    match ball {
        "greatBall" => rgb(16, 23, 30),
        "ultraBall" => rgb(31, 31, 15),
        "masterBall" => rgb(25, 19, 31),
        _ => rgb(31, 22, 30),
    }
}

/// `HGSSTrainerBackPose.throwSequence` (NANR 1), one step per 60 Hz tick.
const THROW: [(usize, i64); 9] = [
    (0, 8),
    (1, 16),
    (2, 6),
    (3, 2),
    (4, 4),
    (5, 2),
    (6, 2),
    (7, 52),
    (0, 2),
];

pub fn throw_cell(tick: i64) -> usize {
    let mut remaining = tick.max(0);
    for (cell, duration) in THROW {
        if remaining < duration {
            return cell;
        }
        remaining -= duration;
    }
    0
}

/// One cell of an NCER sprite (`HGSSGymLeaderArtwork.Cell`).
#[derive(Clone, Debug, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Cell {
    pub image: String,
    pub origin_x: f64,
    pub origin_y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq)]
pub struct Step {
    pub cell: usize,
    pub duration: i64,
    pub x: f64,
    pub y: f64,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Sequence {
    pub frames: Vec<Step>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Sprite {
    pub cells: Vec<Cell>,
    pub sequences: Vec<Sequence>,
}

#[derive(Deserialize)]
struct Leader {
    front: Sprite,
}

/// The parts of `gym-leader-artwork-manifest.json` the battle start draws.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Manifest {
    leaders: std::collections::HashMap<String, Leader>,
    pub party_gauge: Sprite,
}

impl Manifest {
    pub fn parse(bytes: &[u8]) -> Option<Manifest> {
        serde_json::from_slice(bytes).ok()
    }

    /// The leader's front picture cells and its intro (NANR sequence 1).
    pub fn leader(&self, id: &str) -> Option<(&[Cell], &[Step])> {
        let front = &self.leaders.get(id)?.front;
        let intro = front.sequences.get(1).map_or(&[][..], |s| &s.frames[..]);
        Some((&front.cells, intro))
    }
}

/// `HGSSGymLeaderArtwork.step`: the intro step on a tick, holding the last.
fn step(intro: &[Step], tick: i64) -> Option<Step> {
    let mut remaining = tick.max(0);
    for s in intro {
        if remaining < s.duration {
            return Some(*s);
        }
        remaining -= s.duration;
    }
    intro.last().copied()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Ball {
    Healthy,
    Statused,
    Fainted,
    Empty,
}

/// `HGSSPartyGauge.balls(for:count:)`: six slots, filled first.
pub fn balls(filled: impl IntoIterator<Item = Ball>) -> [Ball; 6] {
    let mut out = [Ball::Empty; 6];
    for (slot, ball) in out.iter_mut().zip(filled) {
        *slot = ball;
    }
    out
}

/// One side of `HGSSPartyGauge`: the arrow's x, the alpha and each ball's x and cell.
#[derive(Clone, Debug, PartialEq)]
pub struct Gauge {
    pub player: bool,
    pub arrow_x: f64,
    pub alpha: f64,
    pub balls: Vec<(f64, usize)>,
}

pub mod gauge {
    use super::{Ball, Gauge};

    pub fn arrow_y(player: bool) -> f64 {
        if player { 120.0 } else { 56.0 }
    }

    pub fn ball_y(player: bool) -> f64 {
        arrow_y(player) - 6.0
    }

    /// NANR sequences 0–5: theirs roll 0,7,6…1, ours 0,1…7; statused +8, fainted +16; empty is cell 24.
    pub fn cell(ball: Ball, player: bool, roll: i64) -> usize {
        let base = match ball {
            Ball::Empty => return 24,
            Ball::Healthy => 0,
            Ball::Statused => 8,
            Ball::Fainted => 16,
        };
        let step = roll.rem_euclid(8) as usize;
        base + if player { step } else { (8 - step) % 8 }
    }

    fn ceil_div(a: i64, b: i64) -> i64 {
        (a + b - 1) / b
    }
    fn overflow(slot: i64, player: bool) -> i64 {
        if player {
            156 + 15 * slot
        } else {
            100 - 15 * slot
        }
    }
    fn end(slot: i64, player: bool) -> i64 {
        if player {
            162 + 16 * slot
        } else {
            94 - 16 * slot
        }
    }
    fn delay(slot: i64) -> i64 {
        3 * slot + 5
    }
    fn arrival(slot: i64, player: bool) -> i64 {
        let distance = if player {
            276 - overflow(slot, true)
        } else {
            overflow(slot, false) + 20
        };
        delay(slot) - 1 + ceil_div(distance, 18)
    }

    /// The last ball releases all six back toward their places, 6 px per frame.
    pub fn settled(player: bool) -> i64 {
        let all = (0..6).map(|s| arrival(s, player)).max().unwrap_or(0);
        all + 1
            + (0..6)
                .map(|s| ceil_div((end(s, player) - overflow(s, player)).abs(), 6))
                .max()
                .unwrap_or(0)
    }

    /// `Task_ShowArrow` and `Task_ShowPokeballs_StartOfBattle`.
    pub fn show(party: &[Ball; 6], player: bool, frame: i64) -> Gauge {
        let arrow = if player {
            (352 - 18 * (frame + 1)).max(224)
        } else {
            (-96 + 18 * (frame + 1)).min(32)
        };
        let released = (0..6).map(|s| arrival(s, player)).max().unwrap_or(0) + 1;
        let balls = party
            .iter()
            .enumerate()
            .map(|(slot, &ball)| {
                let slot = slot as i64;
                let moved = frame - delay(slot) + 1;
                let start = if player { 276 } else { -20 };
                if moved <= 0 {
                    return (start as f64, cell(ball, player, 0));
                }
                let (peak, rest) = (overflow(slot, player), end(slot, player));
                if frame < released {
                    let x = if player {
                        peak.max(start - 18 * moved)
                    } else {
                        peak.min(start + 18 * moved)
                    };
                    return (x as f64, cell(ball, player, moved));
                }
                let back = frame - released + 1;
                let x = if player {
                    rest.min(peak + 6 * back)
                } else {
                    rest.max(peak - 6 * back)
                };
                let c = if x == rest {
                    cell(ball, player, 0)
                } else {
                    cell(ball, !player, back)
                };
                (x as f64, c)
            })
            .collect();
        Gauge {
            player,
            arrow_x: arrow as f64,
            alpha: 1.0,
            balls,
        }
    }

    /// `Task_HidePartyArrow` and `Task_HidePokeballs_StartOfBattle`; `None` once the arrow has faded out.
    pub fn hide(party: &[Ball; 6], player: bool, frame: i64) -> Option<Gauge> {
        let shown = show(party, player, 1000);
        let steps = (frame - 3).max(0);
        if steps >= 16 {
            return None;
        }
        let direction = if player { -1.0 } else { 1.0 };
        let balls = party
            .iter()
            .enumerate()
            .map(|(slot, &ball)| {
                let moved = (frame - (4 + 3 * slot as i64) + 1).max(0);
                (
                    shown.balls[slot].0 + direction * (12 * moved) as f64,
                    cell(ball, player, moved),
                )
            })
            .collect();
        Some(Gauge {
            player,
            arrow_x: shown.arrow_x + direction * (4 * steps) as f64,
            alpha: (16 - steps) as f64 / 16.0,
            balls,
        })
    }
}

/// `HGSSSwitchTimeline.Visual` for a send-out: the ball in flight or opening, then the Pokémon growing out of it
/// in the ball's colour with a ring of white sparks.
#[derive(Clone, Debug, PartialEq)]
pub struct SendOut {
    pub player: bool,
    /// Capture-ball cell, centre in points, clockwise degrees and the fade to white.
    pub ball: Option<(usize, (f64, f64), f64, f64)>,
    pub scale: f64,
    pub tint: f64,
    pub flash: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Message {
    Blank,
    /// "야생 {pokemon}이/가 나타났다!".
    Wild,
    /// "체육관 관장 {leaderName}이/가 승부를 걸어왔다!".
    Challenge,
    /// "체육관 관장 {leaderName}은/는\n{pokemon}을/를 내보냈다!".
    SentOut,
    /// "가랏! {pokemon}!".
    Go,
}

/// One frame of the battle start (`BattleAnimationFrame`'s fields that it sets).
#[derive(Clone, Debug, PartialEq)]
pub struct Frame {
    pub message: Message,
    /// The platforms' x (opponent, player) while they slide.
    pub platforms: Option<(f64, f64)>,
    /// `opponentX` in points.
    pub opponent_dx: f64,
    pub opponent_darkness: f64,
    pub opponent_opacity: f64,
    pub player_opacity: f64,
    pub opponent_hud_x: f64,
    pub player_hud_x: f64,
    /// The player's back picture: cell and x.
    pub trainer: Option<(usize, f64)>,
    /// The leader's front cell at (x, y).
    pub leader: Option<(usize, f64, f64)>,
    pub gauges: Vec<Gauge>,
    pub send_out: Option<SendOut>,
    /// BATTLE_ANIMATION_SHINY: the shiny side (`true` = player) and the animation's original frame.
    pub sparkle: Option<(bool, i64)>,
    /// The `HGSSPokemonEntry` clock of each picture once its entry animation starts.
    pub player_entry: Option<i64>,
    pub opponent_entry: Option<i64>,
}

/// The gym part of the battle start.
pub struct Gym {
    pub intro: Vec<Step>,
    pub opponent_balls: [Ball; 6],
    pub player_balls: [Ball; 6],
}

pub struct Timeline {
    pub reduced: bool,
    /// The lead can fight (`player.hp > 0`).
    pub sends_out: bool,
    pub opponent_fainted: bool,
    pub gym: Option<Gym>,
    /// The shiny sparkle's length in original frames on each side (`Sparkle.duration`), if that side is shiny.
    pub opponent_sparkle: Option<i64>,
    pub player_sparkle: Option<i64>,
    /// `HGSSPokemonEntry` lengths in ticks (0 when the catalog is missing).
    pub opponent_entry: i64,
    pub player_entry: i64,
    hold: i64,
}

fn quantize(v: f64) -> f64 {
    (v / 2.0).floor() * 2.0
}

fn clamp01(v: f64) -> f64 {
    v.clamp(0.0, 1.0)
}

/// The platforms' x (DS px) on a tick before arrival.
pub fn platform_x(tick: i64) -> (f64, f64) {
    let frame = (tick * 11 / 20).clamp(0, SLIDE_FRAMES) as f64;
    (-80.0 + 8.0 * frame, 336.0 - 8.0 * frame)
}

/// Type 6 arc: (10, 100) to the player's position + 32, 48 px high, 20 updates held on 11…14, in points.
pub fn ball_point(frame: i64) -> (f64, f64) {
    let held = (frame - 10).clamp(0, 4);
    let progress = (frame - held).clamp(0, 20) as f64 / 20.0;
    let x = 10.0 + 54.0 * progress;
    let y = 100.0 + 44.0 * progress - 48.0 * (progress * std::f64::consts::PI).sin();
    (x.round() * 2.0, y.round() * 2.0)
}

impl Timeline {
    pub fn new(
        reduced: bool,
        sends_out: bool,
        opponent_fainted: bool,
        gym: Option<Gym>,
    ) -> Timeline {
        Timeline {
            reduced,
            sends_out,
            opponent_fainted,
            gym,
            opponent_sparkle: None,
            player_sparkle: None,
            opponent_entry: 0,
            player_entry: 0,
            hold: ANNOUNCEMENT_HOLD,
        }
    }

    fn hud_start(&self) -> i64 {
        ARRIVAL + OPPONENT_HUD_START
    }
    /// Only the general field slides the trainer in on platforms; every Kanto gym battle uses it here.
    fn slide_ticks(&self) -> i64 {
        if self.gym.is_some() && !self.reduced {
            ARRIVAL
        } else {
            0
        }
    }
    fn gym_challenge(&self) -> i64 {
        if self.reduced {
            0
        } else {
            self.slide_ticks() + GYM_CHALLENGE_FRAME * 2
        }
    }
    fn gym_ready(&self) -> i64 {
        let Some(gym) = &self.gym else { return 0 };
        if self.reduced {
            return 0;
        }
        let gauges = self.gym_challenge() + gauge::settled(false) * 2;
        let intro: i64 = gym.intro.iter().map(|s| s.duration).sum();
        gauges.max(self.slide_ticks() + intro)
    }
    fn gym_send_out(&self) -> i64 {
        self.gym_ready() + self.hold
    }
    fn gym_appear(&self) -> i64 {
        self.gym_send_out()
            + if self.reduced {
                0
            } else {
                GYM_APPEAR_FRAME * 2
            }
    }
    /// Original frames of the battle animation queue run at 30 Hz: two ticks each.
    fn opponent_sparkle_start(&self) -> i64 {
        ARRIVAL + self.opponent_entry
    }
    fn opponent_sparkle_end(&self) -> i64 {
        match (&self.gym, self.opponent_sparkle) {
            (None, Some(d)) => self.opponent_sparkle_start() + d * 2,
            _ => 0,
        }
    }
    fn fade_start(&self) -> i64 {
        self.throw_start() + APPEAR_FRAME * 2 + TINT_HOLD * 2
    }
    fn player_sparkle_start(&self) -> i64 {
        self.fade_start() + self.player_entry
    }
    /// The script's wait after the gauge also waits for the encounter task, so the sparkle delays the message.
    fn announcement_start(&self) -> i64 {
        if self.reduced {
            0
        } else {
            (self.hud_start() + HUD_DURATION).max(self.opponent_sparkle_end())
        }
    }
    fn go_start(&self) -> i64 {
        if self.gym.is_some() {
            return self.gym_send_out()
                + if self.reduced {
                    REDUCED_ANNOUNCEMENT
                } else {
                    GYM_HUD_DELAY + HUD_DURATION
                };
        }
        self.announcement_start() + self.hold
    }
    fn throw_start(&self) -> i64 {
        self.go_start() + if self.reduced { 0 } else { GO_LEAD }
    }

    pub fn total(&self) -> i64 {
        if !self.sends_out {
            return if self.reduced && self.gym.is_none() {
                REDUCED_ANNOUNCEMENT
            } else {
                self.go_start()
            };
        }
        if self.reduced {
            return self.go_start() + REDUCED_SEND_OUT;
        }
        let hud = self.throw_start() + PLAYER_HUD_DELAY + HUD_DURATION;
        let fade = self.throw_start() + APPEAR_FRAME * 2 + TINT_HOLD * 2;
        let opponent = if self.gym.is_none() {
            ARRIVAL
        } else {
            self.gym_appear() + TINT_HOLD * 2
        } + self.opponent_entry;
        let player_entry = self.player_sparkle_start() + self.player_sparkle.unwrap_or(0) * 2;
        hud.max(fade).max(opponent).max(player_entry)
    }

    /// Enter during the announcement shortens its hold (`confirmAnnouncement`), once.
    pub fn confirm(&mut self, tick: i64) {
        if !self.sends_out || self.hold != ANNOUNCEMENT_HOLD {
            return;
        }
        let (start, end, ready) = if self.gym.is_some() {
            (self.gym_challenge(), self.gym_send_out(), self.gym_ready())
        } else {
            (
                self.announcement_start(),
                self.go_start(),
                self.announcement_start(),
            )
        };
        if (start..end).contains(&tick) {
            self.hold = (tick - ready).max(0);
        }
    }

    pub fn frame(&self, requested: i64) -> Frame {
        let tick = requested.clamp(0, self.total());
        let mut r = Frame {
            message: if tick < self.announcement_start() {
                Message::Blank
            } else {
                Message::Wild
            },
            platforms: None,
            opponent_dx: 0.0,
            opponent_darkness: 0.0,
            opponent_opacity: 1.0,
            player_opacity: 0.0,
            opponent_hud_x: 0.0,
            player_hud_x: 256.0,
            trainer: None,
            leader: None,
            gauges: Vec::new(),
            send_out: None,
            sparkle: None,
            player_entry: None,
            opponent_entry: None,
        };
        if let Some(gym) = &self.gym {
            self.gym_frame(&mut r, gym, tick);
        }
        if self.sends_out && tick >= self.go_start() {
            r.message = Message::Go;
        }
        if self.reduced {
            if self.gym.is_none() {
                r.opponent_hud_x = if self.opponent_fainted { -256.0 } else { 0.0 };
            }
            if self.sends_out && tick >= self.go_start() {
                r.player_opacity = 1.0;
                r.player_hud_x = 0.0;
            } else if self.sends_out {
                r.trainer = Some((0, TRAINER_REST_X));
            }
            return r;
        }
        if self.gym.is_none() {
            self.encounter(&mut r, tick);
        } else if self.sends_out && tick >= self.slide_ticks() {
            r.trainer = Some((0, TRAINER_REST_X));
        }
        if self.sends_out {
            self.send_out(&mut r, tick - self.throw_start());
        }
        let sparkle = |duration: Option<i64>, start: i64| {
            let age = tick - start;
            duration
                .filter(|d| (0..d * 2).contains(&age))
                .map(|_| age / 2)
        };
        if self.gym.is_none()
            && let Some(frame) = sparkle(self.opponent_sparkle, self.opponent_sparkle_start())
        {
            r.sparkle = Some((false, frame));
        }
        if self.sends_out
            && let Some(frame) = sparkle(self.player_sparkle, self.player_sparkle_start())
        {
            r.sparkle = Some((true, frame));
        }
        r
    }

    fn gym_frame(&self, r: &mut Frame, gym: &Gym, tick: i64) {
        r.opponent_opacity = 0.0;
        r.opponent_hud_x = -256.0;
        r.message = if tick < self.gym_challenge() {
            Message::Blank
        } else {
            Message::Challenge
        };
        let send_out = self.gym_send_out();
        if tick >= send_out {
            r.message = Message::SentOut;
        }
        // Party gauges: both appear with the challenge; theirs leaves at "sent out", ours at "Go!".
        if tick >= self.gym_challenge() {
            let shown = if self.reduced {
                1000
            } else {
                (tick - self.gym_challenge()) / 2
            };
            if tick < send_out {
                r.gauges
                    .push(gauge::show(&gym.opponent_balls, false, shown));
            } else if !self.reduced
                && let Some(side) = gauge::hide(&gym.opponent_balls, false, (tick - send_out) / 2)
            {
                r.gauges.push(side);
            }
            if self.sends_out {
                let go = self.go_start();
                if tick < go {
                    r.gauges.push(gauge::show(&gym.player_balls, true, shown));
                } else if !self.reduced
                    && let Some(side) = gauge::hide(&gym.player_balls, true, (tick - go) / 2)
                {
                    r.gauges.push(side);
                }
            }
        }
        if self.reduced {
            if tick < send_out {
                let last = gym.intro.last().map_or(0, |s| s.cell);
                r.leader = Some((last, LEADER.0, LEADER.1));
            } else {
                r.opponent_opacity = 1.0;
                r.opponent_hud_x = 0.0;
            }
            return;
        }
        if tick < self.slide_ticks() {
            let platforms = platform_x(tick);
            r.platforms = Some(platforms);
            r.leader = Some((0, platforms.0, LEADER.1));
            if self.sends_out {
                r.trainer = Some((0, platforms.1));
            }
            return;
        }
        // The leader plays its intro on arrival, then leaves right at 5 px a frame (gone at x ≥ 296).
        let s = step(&gym.intro, tick - self.slide_ticks());
        let leaving = if tick >= send_out {
            (5 * ((tick - send_out) / 2)) as f64
        } else {
            0.0
        };
        if LEADER.0 + leaving < 296.0 {
            let (cell, x, y) = s.map_or((0, 0.0, 0.0), |s| (s.cell, s.x, s.y));
            r.leader = Some((cell, LEADER.0 + leaving + x, LEADER.1 + y));
        }
        if tick < send_out {
            return;
        }
        // Ball type 1 sits at (192, 86), opens, whitens and releases the Pokémon in the ball colour.
        let frame = (tick - send_out) / 2;
        let mut visual = SendOut {
            player: false,
            ball: None,
            scale: 0.0,
            tint: 0.0,
            flash: 0.0,
        };
        if frame < GYM_APPEAR_FRAME {
            if frame >= 1 {
                let cell = if frame < 13 {
                    0
                } else if frame < 15 {
                    8
                } else {
                    9
                };
                let white = (2 * (frame - 17)).clamp(0, 14) as f64 / 16.0;
                visual.ball = Some((cell, (LEADER.0 * 2.0, 86.0 * 2.0), 0.0, white));
            }
        } else {
            self.grow(&mut visual, frame - GYM_APPEAR_FRAME);
            r.opponent_opacity = if frame == GYM_APPEAR_FRAME { 0.0 } else { 1.0 };
            if frame - GYM_APPEAR_FRAME >= TINT_HOLD {
                r.opponent_entry = Some(tick - (self.gym_appear() + TINT_HOLD * 2));
            }
        }
        // The player's send-out takes over from "Go!".
        if tick < self.go_start() {
            r.send_out = Some(visual);
        }
        let hud = clamp01((tick - send_out - GYM_HUD_DELAY) as f64 / HUD_DURATION as f64);
        r.opponent_hud_x = -quantize(256.0 * (1.0 - hud));
    }

    fn grow(&self, visual: &mut SendOut, grown: i64) {
        let g = grown as f64;
        visual.scale = (g / 8.0).min(1.0);
        visual.tint = clamp01(1.0 - (grown - TINT_HOLD) as f64 / TINT_FADE as f64);
        visual.flash = if grown < 16 {
            (g / 16.0 * std::f64::consts::PI).sin() * 0.8
        } else {
            0.0
        };
    }

    fn encounter(&self, r: &mut Frame, tick: i64) {
        if tick < ARRIVAL {
            // StartFade(8, 8) holds the opponent half dark while it slides in.
            let platforms = platform_x(tick);
            r.platforms = Some(platforms);
            r.opponent_dx = (platforms.0 - LEADER.0) * 2.0;
            r.opponent_darkness = 0.5;
            r.opponent_hud_x = -256.0;
            if self.sends_out {
                r.trainer = Some((0, platforms.1));
            }
            return;
        }
        // StartFade(8, 0): from half dark to normal, one level per frame, with the entry animation.
        r.opponent_entry = Some(tick - ARRIVAL);
        r.opponent_darkness = (8 - (tick - ARRIVAL) / 2).max(0) as f64 / 16.0;
        let hud = clamp01((tick - self.hud_start()) as f64 / HUD_DURATION as f64);
        r.opponent_hud_x = if self.opponent_fainted {
            -256.0
        } else {
            -quantize(256.0 * (1.0 - hud))
        };
        if self.sends_out {
            r.trainer = Some((0, TRAINER_REST_X));
        }
    }

    fn send_out(&self, r: &mut Frame, tick: i64) {
        if tick < 0 {
            return;
        }
        // Task_ThrowTrainerBall: −5 px a frame, deleted once x ≤ −40.
        let x = TRAINER_REST_X - (5 * (tick / 2)) as f64;
        r.trainer = (x > -40.0).then(|| (throw_cell(tick), x));
        let frame = tick / 2;
        let mut visual = SendOut {
            player: true,
            ball: None,
            scale: 0.0,
            tint: 0.0,
            flash: 0.0,
        };
        if frame < APPEAR_FRAME {
            let flight = frame - RELEASE_FRAME;
            if flight >= 0 {
                let rotation = (flight.min(20) + (flight - 20).max(0) * 2) as f64 * 45.0;
                let white = ((flight - 19).max(0) * 2).min(14) as f64 / 16.0;
                visual.ball = Some((0, ball_point(flight), rotation, white));
            }
        } else {
            self.grow(&mut visual, frame - APPEAR_FRAME);
            r.player_opacity = if frame == APPEAR_FRAME { 0.0 } else { 1.0 };
        }
        r.send_out = Some(visual);
        if tick + self.throw_start() >= self.fade_start() {
            r.player_entry = Some(tick + self.throw_start() - self.fade_start());
        }
        let hud = clamp01((tick - PLAYER_HUD_DELAY) as f64 / HUD_DURATION as f64);
        r.player_hud_x = quantize(256.0 * (1.0 - hud));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_wild_pokemon_slides_in_dark_brightens_and_the_lead_is_thrown() {
        let t = Timeline::new(false, true, false, None);
        let start = t.frame(0);
        assert_eq!(start.platforms, Some((-80.0, 336.0)));
        assert_eq!(start.opponent_darkness, 0.5);
        assert_eq!(start.message, Message::Blank);
        assert_eq!(ARRIVAL, 62);
        let arrived = t.frame(ARRIVAL);
        assert_eq!(arrived.platforms, None);
        assert_eq!(arrived.trainer, Some((0, 64.0)));
        assert_eq!(t.frame(ARRIVAL + 16).opponent_darkness, 0.0);
        assert_eq!(t.frame(96).message, Message::Wild);
        assert_eq!(t.frame(96).opponent_hud_x, 0.0);
        // Hold 60, then "Go!" and the throw 16 ticks later.
        assert_eq!(t.frame(156).message, Message::Go);
        let released = t.frame(172 + 30);
        assert_eq!(
            released.send_out.as_ref().and_then(|s| s.ball).map(|b| b.1),
            Some((20.0, 200.0))
        );
        assert_eq!(t.frame(t.total()).player_hud_x, 0.0);
        assert_eq!(t.frame(t.total()).player_opacity, 1.0);
    }

    #[test]
    fn enter_shortens_the_announcement_once() {
        let mut t = Timeline::new(false, true, false, None);
        let before = t.total();
        t.confirm(100);
        assert_eq!(t.total(), before - 56);
        t.confirm(101);
        assert_eq!(t.total(), before - 56, "only once");
    }

    #[test]
    fn the_gauges_roll_in_overshoot_and_settle() {
        let party = balls([Ball::Healthy, Ball::Fainted]);
        let rest = gauge::show(&party, true, 1000);
        assert_eq!(rest.arrow_x, 224.0);
        assert_eq!(rest.balls[0], (162.0, 0));
        assert_eq!(rest.balls[1], (178.0, 16));
        assert_eq!(rest.balls[2], (194.0, 24));
        let theirs = gauge::show(&party, false, 1000);
        assert_eq!((theirs.arrow_x, theirs.balls[0].0), (32.0, 94.0));
        assert!(gauge::hide(&party, true, 19).is_none());
    }

    #[test]
    fn a_gym_leader_slides_in_challenges_and_sends_out() {
        let gym = Gym {
            intro: vec![
                Step {
                    cell: 0,
                    duration: 4,
                    x: 0.0,
                    y: 0.0,
                },
                Step {
                    cell: 2,
                    duration: 2,
                    x: 0.0,
                    y: 0.0,
                },
            ],
            opponent_balls: balls([Ball::Healthy; 2]),
            player_balls: balls([Ball::Healthy]),
        };
        let t = Timeline::new(false, true, false, Some(gym));
        let start = t.frame(0);
        assert_eq!(start.leader, Some((0, -80.0, 50.0)));
        assert_eq!(start.opponent_opacity, 0.0);
        let challenge = t.frame(ARRIVAL + 16);
        assert_eq!(challenge.message, Message::Challenge);
        assert_eq!(challenge.gauges.len(), 2);
        let sent = t.gym_send_out();
        assert_eq!(t.frame(sent).message, Message::SentOut);
        assert_eq!(
            t.frame(sent + 2).send_out.and_then(|s| s.ball).map(|b| b.0),
            Some(0)
        );
        assert_eq!(t.frame(t.go_start()).message, Message::Go);
        assert_eq!(t.frame(t.total()).opponent_hud_x, 0.0);
    }

    #[test]
    fn a_shiny_sparkle_delays_the_announcement_and_plays_after_the_send_out() {
        let mut t = Timeline::new(false, true, false, None);
        let plain = t.total();
        t.opponent_sparkle = Some(51);
        t.player_sparkle = Some(51);
        assert_eq!(t.announcement_start(), ARRIVAL + 102);
        assert_eq!(t.frame(ARRIVAL + 3).sparkle, Some((false, 1)));
        assert_eq!(t.frame(ARRIVAL + 102).sparkle, None);
        let start = t.player_sparkle_start();
        assert_eq!(t.frame(start + 100).sparkle, Some((true, 50)));
        assert!(t.total() >= start + 102 && t.total() > plain);
        assert_eq!(
            Timeline::new(true, true, false, None).frame(10).sparkle,
            None
        );
    }

    #[test]
    fn entry_animations_start_on_arrival_and_after_the_tint_and_push_the_sparkle() {
        let mut t = Timeline::new(false, true, false, None);
        t.opponent_entry = 24;
        t.player_entry = 30;
        t.opponent_sparkle = Some(51);
        assert_eq!(t.frame(ARRIVAL - 1).opponent_entry, None);
        assert_eq!(t.frame(ARRIVAL + 5).opponent_entry, Some(5));
        assert_eq!(t.frame(ARRIVAL + 24).sparkle, Some((false, 0)));
        assert_eq!(t.announcement_start(), ARRIVAL + 24 + 102);
        let fade = t.fade_start();
        assert_eq!(t.frame(fade - 1).player_entry, None);
        assert_eq!(t.frame(fade + 3).player_entry, Some(3));
        assert!(t.total() >= fade + 30);
    }

    #[test]
    fn the_throw_follows_the_original_cells() {
        assert_eq!(throw_cell(0), 0);
        assert_eq!(throw_cell(8), 1);
        assert_eq!(throw_cell(30), 3);
        assert_eq!(throw_cell(34), 4);
        assert_eq!(throw_cell(46), 7);
    }
}
