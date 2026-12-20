//! macOS `HGSSTradeSequence.swift` (the HGSS trade sequence, overlay 71) and `HGSSTradeBallRenderer.swift`: the
//! phases, the motion inside each and the two-screen drawing. Frames are DS frames (60 per second); positions are
//! DS pixels on the upper or lower screen. The 3D ball is the original model, rasterized here on the CPU at the
//! ball's DS size like SceneKit's snapshot on macOS.

use super::Assets;
use super::field;
use super::text::Fonts;
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Send,
    Tube,
    Flyby,
    Wormhole,
    ReceiveBall,
    Reveal,
    Receive,
}

const PHASES: [Phase; 7] = [
    Phase::Send,
    Phase::Tube,
    Phase::Flyby,
    Phase::Wormhole,
    Phase::ReceiveBall,
    Phase::Reveal,
    Phase::Receive,
];

impl Phase {
    /// Phase lengths: send 282, tube 324, ball flyby 131, wormhole 86, receive ball 131, reveal 188, receive 290.
    pub fn frames(self) -> i32 {
        [282, 324, 131, 86, 131, 188, 290][self as usize]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Screen {
    Upper,
    Lower,
}

pub fn total_frames() -> i32 {
    PHASES.iter().map(|p| p.frames()).sum()
}

/// The phase playing at `frame` and the frame inside it; None once the sequence is over.
pub fn locate(frame: i32) -> Option<(Phase, i32)> {
    if frame < 0 {
        return None;
    }
    let mut start = 0;
    for phase in PHASES {
        if frame < start + phase.frames() {
            return Some((phase, frame - start));
        }
        start += phase.frames();
    }
    None
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ball {
    pub screen: Screen,
    pub x: f64,
    pub y: f64,
    pub radius: f64,
    pub alpha: f64,
    /// 0…1: the 3D layer's brightness blend towards white.
    pub white: f64,
    /// The model's X, Y, Z angles in degrees (applied in that order) and the camera's pitch.
    pub rotation: [f64; 3],
    pub pitch: f64,
}

impl Ball {
    fn new(screen: Screen, x: f64, y: f64, radius: f64) -> Ball {
        Ball {
            screen,
            x,
            y,
            radius,
            alpha: 1.0,
            white: 0.0,
            rotation: [0.0, 337.5, 0.0],
            pitch: 0.0,
        }
    }
}

type Key = (f64, f64, f64, f64);

fn along(keys: &[Key], f: f64) -> Option<(f64, f64, f64)> {
    let (first, last) = (keys.first()?, keys.last()?);
    if f < first.0 || f > last.0 {
        return None;
    }
    let next = keys.iter().position(|k| k.0 >= f)?;
    if next == 0 {
        return Some((first.1, first.2, first.3));
    }
    let (a, b) = (keys[next - 1], keys[next]);
    let t = (f - a.0) / (b.0 - a.0);
    Some((
        a.1 + (b.1 - a.1) * t,
        a.2 + (b.2 - a.2) * t,
        a.3 + (b.3 - a.3) * t,
    ))
}

fn ramp(f: i32, start: i32, frames: i32) -> f64 {
    (f64::from(f - start) / f64::from(frames)).clamp(0.0, 1.0)
}

// Send (main engine on the lower screen)

pub const SEND_WHITEN_START: i32 = 172;
pub const SEND_ORB_START: i32 = 184;
pub const SEND_BALL_START: i32 = 205;

/// Bounce after the Pokémon turned into the ball: gravity −1920 and first speed 12128 (fx32) per frame,
/// restitution 0.44, at 1.288 px per unit; the floor is screen y 101.
pub fn send_ball(f: i32) -> Option<Ball> {
    if f < SEND_BALL_START {
        return None;
    }
    let (mut y, mut speed, mut x, mut drift, mut resting, mut spin, mut turned) =
        (26.5, 2.961, 128.0, 0.0, false, 0.0, 0.0);
    for _ in 0..f - SEND_BALL_START {
        if resting {
            break;
        }
        y += speed;
        speed -= 0.469;
        x += drift;
        turned += spin;
        if y <= -4.0 {
            // Spin 176 (of 65536 per turn) from the first bounce: it rolls as it drifts.
            y = -4.0;
            speed = -speed * 0.44;
            drift = 0.28;
            spin = 0.967;
            if speed < 0.977 {
                resting = true;
            }
        }
    }
    Some(Ball {
        white: 1.0 - ramp(f, SEND_BALL_START, 16),
        rotation: [turned, 337.5, -turned],
        ..Ball::new(Screen::Lower, x, 96.0 - y * 1.288, 12.4)
    })
}

// Tube (lower screen first; the 3D layer moves to the upper screen at `TUBE_SWAP`)

pub const TUBE_BALL_START: i32 = 46;
pub const TUBE_SWAP: i32 = 125;
pub const TUBE_SHIMMER_STOP: i32 = 128;
pub const TUBE_SCROLL_START: i32 = 160;

const ZOOM_OUT: [(f64, f64); 9] = [
    (0.0, 0.281),
    (1.0, 0.281),
    (9.0, 0.304),
    (17.0, 0.379),
    (21.0, 0.447),
    (25.0, 0.544),
    (29.0, 0.686),
    (33.0, 0.894),
    (35.0, 1.0),
];
const ZOOM_IN: [(f64, f64); 10] = [
    (0.0, 1.0),
    (1.0, 1.0),
    (9.0, 0.922),
    (13.0, 0.839),
    (17.0, 0.735),
    (21.0, 0.62),
    (25.0, 0.503),
    (29.0, 0.394),
    (33.0, 0.296),
    (36.0, 0.25),
];

fn sample(table: &[(f64, f64)], f: f64) -> f64 {
    let last = table[table.len() - 1];
    if f >= last.0 {
        return last.1;
    }
    match table.iter().position(|e| e.0 >= f) {
        Some(next) if next > 0 => {
            let (a, b) = (table[next - 1], table[next]);
            a.1 + (b.1 - a.1) * (f - a.0) / (b.0 - a.0)
        }
        _ => table[0].1,
    }
}

/// Map pixels per screen pixel while the picture zooms out from the DS icon (BG scale 1152 → 4096 in 35 frames).
pub fn tube_scale(f: i32) -> f64 {
    sample(&ZOOM_OUT, f64::from(f))
}

/// How far the picture has scrolled down: +288/4096 px per frame per frame, stopping at 512 px (121 frames).
pub fn tube_scroll(f: i32) -> f64 {
    let n = f64::from((f - TUBE_SCROLL_START).max(0));
    (0.0703 * n * (n + 1.0) / 2.0).min(512.0)
}

pub fn tube_ball(f: i32) -> Option<Ball> {
    if f < TUBE_SWAP {
        let t = f64::from(f - TUBE_BALL_START);
        let entry: [Key; 10] = [
            (1.0, 128.0, 131.0, 12.3),
            (12.0, 117.0, 122.0, 13.0),
            (21.0, 108.0, 108.0, 13.5),
            (30.0, 134.0, 109.0, 13.9),
            (38.0, 109.0, 94.0, 14.3),
            (46.0, 152.0, 91.0, 14.7),
            (54.0, 109.0, 76.0, 15.1),
            (62.0, 138.0, 49.0, 15.5),
            (70.0, 128.0, 20.0, 16.0),
            (78.0, 128.0, -24.0, 16.0),
        ];
        let (x, y, r) = along(&entry, t)?;
        // Y spin eases from 90° to 18.3° per frame over the 30 entry frames; on the way out X tips back up to
        // 11.25° per frame.
        let (e, out) = (t.min(30.0), (t - 30.0).max(0.0));
        let tipping = out.min(30.0);
        let yaw = 90.0 * e - (90.0 - 18.3) * e * e / 60.0 + 18.3 * out;
        let tip = -(11.25 * tipping * tipping / 60.0 + 11.25 * (out - 30.0).max(0.0));
        return Some(Ball {
            alpha: ramp(f, TUBE_BALL_START, 24),
            rotation: [tip, yaw, 0.0],
            pitch: 28.3,
            ..Ball::new(Screen::Lower, x, y, r)
        });
    }
    let back: [Key; 8] = [
        (1.0, 126.0, 189.0, 15.2),
        (10.0, 130.0, 149.0, 15.2),
        (20.0, 128.0, 105.0, 15.2),
        (131.0, 128.0, 105.0, 15.2),
        (184.0, 128.0, 142.0, 15.2),
        (186.0, 128.0, 142.0, 15.2),
        (191.0, 128.0, 16.0, 15.2),
        (193.0, 128.0, -35.0, 15.2),
    ];
    let u = f64::from(f - TUBE_SWAP);
    let (x, y, r) = along(&back, u)?;
    // The Y spin dies out over 30 frames while a slow roll about Z builds up to 1.4° per frame over 50.
    let (slowing, rolling) = (u.min(30.0), u.min(50.0));
    Some(Ball {
        rotation: [
            0.0,
            18.3 * slowing - 18.3 * slowing * slowing / 60.0,
            1.4 * rolling * rolling / 100.0 + 1.4 * (u - 50.0).max(0.0),
        ],
        ..Ball::new(Screen::Upper, x, y, r)
    })
}

/// Ring orders (1…14) lit at `f`: a spark starts every 30 frames and moves one ring every 2 frames.
pub fn rings(f: i32, start: i32, stop: i32, outward: bool) -> Vec<i32> {
    if f < start {
        return Vec::new();
    }
    (start..=f.min(stop))
        .step_by(30)
        .filter_map(|spawn| {
            let step = (f - spawn) / 2;
            if step >= 15 {
                return None;
            }
            let order = if outward { step } else { 14 - step };
            (order >= 1).then_some(order)
        })
        .collect()
}

/// Blue streaks rushing down once the pillar fills the screens: 20 pairs, 33 px per frame, wrapping every 452 px.
/// ponytail: positions come from macOS's small fixed generator, not the original MT19937 seed 56182737.
pub fn streaks(f: i32) -> Vec<(f64, f64)> {
    let n = f - TUBE_SCROLL_START - 60;
    if n < 0 {
        return Vec::new();
    }
    let mut state: u32 = 56_182_737;
    let mut next = || {
        state = state.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
        i64::from(state >> 8)
    };
    (0..(n / 13 + 1).min(20))
        .filter_map(|index| {
            let x = (12 + next() % 232) as f64;
            let start = (-28 + next() % 452) as f64;
            let age = n - index * 13;
            let travelled = start + 33.0 * f64::from(age);
            // A streak is drawn from its first wrap on.
            (travelled >= 424.0).then(|| (x, (travelled + 28.0) % 452.0 - 28.0))
        })
        .collect()
}

// Ball flyby and return (sky)

pub fn flyby_ball(f: i32) -> Option<Ball> {
    let t = f64::from(f - 13);
    let lower: [Key; 6] = [
        (2.0, 144.0, 281.0, 116.0),
        (3.0, 100.0, 141.0, 78.0),
        (4.0, 80.0, 63.0, 58.0),
        (5.0, 71.0, 12.0, 45.0),
        (6.0, 69.0, -25.0, 37.0),
        (8.0, 68.0, -90.0, 30.0),
    ];
    // Model angles (45°, 315°, 0) with X turning 4.2° per frame; the camera looks up at the ball.
    let rotation = [45.0 + 4.22 * t, 315.0, 0.0];
    if let Some((x, y, r)) = along(&lower, t) {
        return Some(Ball {
            rotation,
            pitch: -35.0,
            ..Ball::new(Screen::Lower, x, y, r)
        });
    }
    let upper: [Key; 13] = [
        (9.0, 79.0, 143.0, 26.0),
        (12.0, 102.0, 110.0, 18.0),
        (15.0, 127.0, 100.0, 14.0),
        (21.0, 148.0, 110.0, 10.0),
        (27.0, 129.0, 118.0, 8.4),
        (33.0, 115.0, 104.0, 6.6),
        (39.0, 128.0, 94.0, 5.4),
        (45.0, 137.0, 100.0, 4.8),
        (51.0, 128.0, 105.0, 4.3),
        (57.0, 121.0, 98.0, 3.8),
        (60.0, 123.0, 95.0, 3.5),
        (66.0, 130.0, 96.0, 2.0),
        (71.0, 129.0, 98.0, 0.7),
    ];
    along(&upper, t).map(|(x, y, r)| Ball {
        rotation,
        pitch: -59.3,
        ..Ball::new(Screen::Upper, x, y, r)
    })
}

pub const FLYBY_STAR_START: i32 = 94;
pub const RECEIVE_STAR_START: i32 = 9;

pub fn receive_ball(f: i32) -> Option<Ball> {
    let t = f64::from(f - 30);
    let upper: [Key; 11] = [
        (1.0, 129.0, 98.0, 1.0),
        (7.0, 131.0, 96.0, 2.5),
        (13.0, 122.0, 96.0, 3.9),
        (22.0, 129.0, 109.0, 4.7),
        (31.0, 135.0, 102.0, 5.4),
        (40.0, 115.0, 116.0, 6.9),
        (49.0, 142.0, 136.0, 9.4),
        (58.0, 125.0, 131.0, 12.8),
        (61.0, 105.0, 149.0, 15.6),
        (64.0, 89.0, 190.0, 20.5),
        (66.0, 86.0, 230.0, 23.0),
    ];
    // The flyby in reverse: X turns back 4.2° per frame.
    let rotation = [45.0 - 4.22 * t, 315.0, 0.0];
    if let Some((x, y, r)) = along(&upper, t) {
        return Some(Ball {
            rotation,
            pitch: -59.3,
            ..Ball::new(Screen::Upper, x, y, r)
        });
    }
    let lower: [Key; 8] = [
        (67.0, 89.0, 21.0, 25.0),
        (68.0, 94.0, 48.0, 28.0),
        (69.0, 103.0, 80.0, 32.0),
        (70.0, 117.0, 115.0, 37.0),
        (71.0, 137.0, 156.0, 42.0),
        (72.0, 162.0, 204.0, 49.0),
        (73.0, 195.0, 261.0, 59.0),
        (76.0, 260.0, 400.0, 75.0),
    ];
    along(&lower, t).map(|(x, y, r)| Ball {
        rotation,
        pitch: -35.0,
        ..Ball::new(Screen::Lower, x, y, r)
    })
}

/// The sparkle at (128, 96): cells 10…14, four frames each.
pub fn star_cell(f: i32, start: i32) -> Option<i32> {
    let step = (f - start) / 4;
    (f >= start && step < 5).then_some(10 + step)
}

/// Top edges on the joined screens (0…191 upper, 192…383 lower): the sent Pokémon rises 5.6 px per frame from
/// below, the received one sinks 2.133 px per frame from above; both stop at 48 after 60 frames.
pub fn wormhole(f: i32) -> Option<(f64, f64)> {
    if f < 9 {
        return None;
    }
    let n = f64::from((f - 9).min(60));
    Some((384.0 - 5.6 * n, -80.0 + 2.1333 * n))
}

// Reveal (upper screen)

pub const REVEAL_RING_START: i32 = 58;
pub const REVEAL_BALL_FADE: i32 = 89;
pub const REVEAL_RING_STOP: i32 = 129;
pub const REVEAL_ZOOM_START: i32 = 150;

/// Rows the picture has slid up: 9.6 px per frame for 40 frames from frame 18.
pub fn reveal_slide(f: i32) -> f64 {
    384.0 * ramp(f, 18, 40)
}

pub fn reveal_scale(f: i32) -> f64 {
    sample(&ZOOM_IN, f64::from(f - REVEAL_ZOOM_START))
}

pub fn reveal_ball(f: i32) -> Option<Ball> {
    let alpha = 1.0 - ramp(f, REVEAL_BALL_FADE, 40);
    if alpha <= 0.0 {
        return None;
    }
    // It spins 22.5° per frame about Y the whole time.
    Some(Ball {
        alpha,
        rotation: [0.0, 22.5 * f64::from(f), 0.0],
        ..Ball::new(
            Screen::Upper,
            128.0,
            -15.0 + 4.46 * f64::from((f - 9).clamp(0, 16)),
            15.2,
        )
    })
}

// Receive (upper screen)

pub const RECEIVE_FALL_START: i32 = 58;
pub const RECEIVE_ORB_START: i32 = 76;
pub const RECEIVE_POKEMON_START: i32 = 87;

pub fn received_ball(f: i32) -> Option<Ball> {
    if !(17..RECEIVE_ORB_START).contains(&f) {
        return None;
    }
    let y = if f >= RECEIVE_FALL_START + 12 {
        110.5 - 39.5 * ramp(f, RECEIVE_FALL_START + 12, 6)
    } else if f >= RECEIVE_FALL_START {
        let n = f64::from(f - RECEIVE_FALL_START);
        (71.0 + 0.302 * n * n).min(110.5)
    } else {
        71.0
    };
    // The Y spin slows from 22.5° to 2.1° per frame over the first 30 frames.
    let n = f64::from(f - 17);
    let slowing = n.min(30.0);
    let yaw = 337.5 + 22.5 * slowing - (22.5 - 2.1) * slowing * slowing / 60.0
        + 2.1 * (n - 30.0).max(0.0);
    Some(Ball {
        alpha: ramp(f, 17, 20),
        white: ramp(f, RECEIVE_FALL_START + 12, 8),
        rotation: [0.0, yaw, 0.0],
        ..Ball::new(Screen::Upper, 128.0, y, 12.7)
    })
}

/// Light orb cells: shrinking (0,1,2,3 two frames each, 4,5,6 four each) or the reverse when a Pokémon appears.
pub fn orb_cell(f: i32, start: i32, growing: bool) -> Option<i32> {
    let n = f - start;
    if !(0..20).contains(&n) {
        return None;
    }
    const GROWING: [i32; 20] = [6, 6, 6, 6, 5, 5, 5, 5, 4, 4, 4, 4, 3, 3, 2, 2, 1, 1, 0, 0];
    Some(if growing {
        GROWING[n as usize]
    } else if n < 8 {
        n / 2
    } else {
        4 + (n - 8) / 4
    })
}

pub fn ball(phase: Phase, f: i32) -> Option<Ball> {
    match phase {
        Phase::Send => send_ball(f),
        Phase::Tube => tube_ball(f),
        Phase::Flyby => flyby_ball(f),
        Phase::Wormhole => None,
        Phase::ReceiveBall => receive_ball(f),
        Phase::Reveal => reveal_ball(f),
        Phase::Receive => received_ball(f),
    }
}

/// Full-screen fade colour (white) and strength for the phase's fade-in and fade-out (StartScreenFade steps).
pub fn fade(phase: Phase, f: i32) -> (bool, f64) {
    let (in_white, in_frames, out_white, out_start, out_frames) = match phase {
        Phase::Send => (false, 16, false, 240, 24),
        Phase::Tube => (false, 8, true, 320, 4),
        Phase::Flyby => (true, 3, true, 115, 16),
        Phase::Wormhole => (true, 8, true, 70, 16),
        Phase::ReceiveBall => (true, 8, true, 115, 16),
        Phase::Reveal => (true, 8, false, 164, 8),
        Phase::Receive => (false, 16, false, 273, 16),
    };
    if f >= out_start {
        return (out_white, ramp(f, out_start, out_frames));
    }
    (in_white, 1.0 - ramp(f, 0, in_frames))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Message {
    WillBeSent,
    ByeBye,
    SentOver,
    TakeCare,
}

pub fn message(phase: Phase, f: i32) -> Option<Message> {
    match (phase, f) {
        (Phase::Send, 29..90) => Some(Message::WillBeSent),
        (Phase::Send, 90..151) => Some(Message::ByeBye),
        (Phase::Receive, 142..202) => Some(Message::SentOver),
        (Phase::Receive, 202..262) => Some(Message::TakeCare),
        _ => None,
    }
}

/// HGSS picks the pillar and sky colours from the time of day: morning and day, twilight, night.
pub fn time_of_day(hour: u32) -> &'static str {
    match hour {
        4..17 => "day",
        17..20 => "evening",
        _ => "night",
    }
}

/// Every artwork file the sequence draws (all times of day), read with the trade screen's pictures.
pub fn files() -> Vec<String> {
    let mut names: Vec<String> = (0..=14)
        .filter(|&c| c != 9)
        .map(|c| format!("trade-cell-{c:02}"))
        .chain((1..=14).map(|r| format!("trade-ring-{r:02}")))
        .chain(["trade-streak-00", "trade-streak-01", "trade-wormhole"].map(String::from))
        .collect();
    for time in ["day", "evening", "night"] {
        for name in ["sky-upper", "sky-lower", "tube-send", "tube-receive"] {
            names.push(format!("trade-{name}-{time}"));
        }
    }
    names.push("trade-ball-texture".into());
    names
        .into_iter()
        .map(|n| format!("HGSSTradeArtwork/{n}.png"))
        .collect()
}

/// The ball model file, read on the worker with the two Pokémon pictures.
pub const BALL_MODEL: &str = "HGSSTradeArtwork/trade-ball-model.json";

/// The trade sequence's 3D ball (`trade_psel`, member 27 of a/0/8/9): triangles with normals and texture
/// coordinates, drawn orthographically at the ball's DS size with nearest texels, Lambert shading under an
/// ambient light and a key light from the upper left (`HGSSTradeBallRenderer`'s SceneKit scene), both faces.
pub struct BallModel {
    positions: Vec<[f64; 3]>,
    normals: Vec<[f64; 3]>,
    uvs: Vec<[f64; 2]>,
}

/// The model's radius in its own units (position scale 2.0 × 4.8).
const MODEL_RADIUS: f64 = 9.6;

impl BallModel {
    pub fn parse(json: &[u8]) -> Option<BallModel> {
        #[derive(serde::Deserialize)]
        struct Raw {
            positions: Vec<f64>,
            normals: Vec<f64>,
            uvs: Vec<f64>,
        }
        let raw: Raw = serde_json::from_slice(json).ok()?;
        let n = raw.positions.len();
        if n == 0 || !n.is_multiple_of(9) || raw.normals.len() != n || raw.uvs.len() / 2 != n / 3 {
            return None;
        }
        Some(BallModel {
            positions: raw
                .positions
                .chunks(3)
                .map(|c| [c[0], c[1], c[2]])
                .collect(),
            normals: raw.normals.chunks(3).map(|c| [c[0], c[1], c[2]]).collect(),
            uvs: raw.uvs.chunks(2).map(|c| [c[0], c[1]]).collect(),
        })
    }

    pub fn vertex_count(&self) -> usize {
        self.positions.len()
    }

    /// The ball `diameter` DS pixels wide, turned by the model's X → Y → Z angles (degrees) and seen from a camera
    /// pitched `pitch` degrees; None when it is too small to draw.
    pub fn image(
        &self,
        texture: &Image,
        diameter: u32,
        rotation: [f64; 3],
        pitch: f64,
    ) -> Option<Image> {
        if diameter == 0 || texture.width == 0 || texture.height == 0 {
            return None;
        }
        let turn = |v: [f64; 3]| {
            let v = rotate(v, 0, rotation[0]);
            let v = rotate(v, 1, rotation[1]);
            let v = rotate(v, 2, rotation[2]);
            rotate(v, 0, pitch)
        };
        // SceneKit: ambient 700 and a directional 500 (of 1000) along the light node's −Z, turned by its Euler
        // angles (−0.6, −0.5, 0) rad; the surface faces the light when its normal points back along it.
        let light = {
            let (a, b) = (-0.6f64, -0.5f64);
            let d = [0.0, a.sin(), -a.cos()];
            [
                -(d[0] * b.cos() + d[2] * b.sin()),
                -d[1],
                -(-d[0] * b.sin() + d[2] * b.cos()),
            ]
        };
        let size = diameter as usize;
        let d = f64::from(diameter);
        let mut depth = vec![f64::NEG_INFINITY; size * size];
        let mut pixels = vec![0u32; size * size];
        for tri in 0..self.positions.len() / 3 {
            let idx = [tri * 3, tri * 3 + 1, tri * 3 + 2];
            let p = idx.map(|i| {
                let v = turn(self.positions[i]);
                [
                    (v[0] / MODEL_RADIUS + 1.0) / 2.0 * d,
                    (1.0 - v[1] / MODEL_RADIUS) / 2.0 * d,
                    v[2],
                ]
            });
            let area = (p[1][0] - p[0][0]) * (p[2][1] - p[0][1])
                - (p[2][0] - p[0][0]) * (p[1][1] - p[0][1]);
            if area.abs() < 1e-9 {
                continue;
            }
            let normals = idx.map(|i| turn(self.normals[i]));
            let x0 = p
                .iter()
                .map(|v| v[0])
                .fold(f64::MAX, f64::min)
                .floor()
                .max(0.0) as usize;
            let x1 = (p.iter().map(|v| v[0]).fold(f64::MIN, f64::max).ceil() as usize).min(size);
            let y0 = p
                .iter()
                .map(|v| v[1])
                .fold(f64::MAX, f64::min)
                .floor()
                .max(0.0) as usize;
            let y1 = (p.iter().map(|v| v[1]).fold(f64::MIN, f64::max).ceil() as usize).min(size);
            for y in y0..y1 {
                for x in x0..x1 {
                    let (px, py) = (x as f64 + 0.5, y as f64 + 0.5);
                    let w = [
                        ((p[1][0] - px) * (p[2][1] - py) - (p[2][0] - px) * (p[1][1] - py)) / area,
                        ((p[2][0] - px) * (p[0][1] - py) - (p[0][0] - px) * (p[2][1] - py)) / area,
                        ((p[0][0] - px) * (p[1][1] - py) - (p[1][0] - px) * (p[0][1] - py)) / area,
                    ];
                    if w.iter().any(|&v| v < 0.0) {
                        continue;
                    }
                    let z = w[0] * p[0][2] + w[1] * p[1][2] + w[2] * p[2][2];
                    let at = y * size + x;
                    if z <= depth[at] {
                        continue;
                    }
                    depth[at] = z;
                    let mix = |k: usize| {
                        w[0] * normals[0][k] + w[1] * normals[1][k] + w[2] * normals[2][k]
                    };
                    let mut n = [mix(0), mix(1), mix(2)];
                    let length = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt().max(1e-9);
                    n = n.map(|c| c / length);
                    // Both faces are drawn; a back face is lit through its flipped normal.
                    if n[2] < 0.0 {
                        n = n.map(|c| -c);
                    }
                    let lit =
                        0.7 + 0.5 * (n[0] * light[0] + n[1] * light[1] + n[2] * light[2]).max(0.0);
                    let uv = |k: usize| {
                        w[0] * self.uvs[idx[0]][k]
                            + w[1] * self.uvs[idx[1]][k]
                            + w[2] * self.uvs[idx[2]][k]
                    };
                    // The material repeats its texture in both directions.
                    let tx = (uv(0).rem_euclid(1.0) * f64::from(texture.width)) as u32;
                    let ty = (uv(1).rem_euclid(1.0) * f64::from(texture.height)) as u32;
                    let texel = texture.pixels[(ty.min(texture.height - 1) * texture.width
                        + tx.min(texture.width - 1))
                        as usize];
                    let a = texel >> 24;
                    // SceneKit shades in linear light: the texel is decoded, lit, then encoded again.
                    let channel = |s: u32| {
                        use crate::lounge::render::{encoded, linear};
                        if a == 0 {
                            return 0;
                        }
                        let straight = ((texel >> s) & 255) as f32 / a as f32;
                        let shaded = encoded((linear(straight) * lit as f32).min(1.0));
                        ((shaded * a as f32).round() as u32).min(a)
                    };
                    pixels[at] = (a << 24) | (channel(16) << 16) | (channel(8) << 8) | channel(0);
                }
            }
        }
        Some(Image {
            width: diameter,
            height: diameter,
            pixels,
        })
    }
}

/// Turns `v` by `degrees` about axis 0 (X), 1 (Y) or 2 (Z), right-handed.
fn rotate(v: [f64; 3], axis: usize, degrees: f64) -> [f64; 3] {
    let (s, c) = degrees.to_radians().sin_cos();
    let (a, b) = match axis {
        0 => (1, 2),
        1 => (2, 0),
        _ => (0, 1),
    };
    let mut out = v;
    out[a] = v[a] * c - v[b] * s;
    out[b] = v[a] * s + v[b] * c;
    out
}

/// One trade being played: the two Pokémon's pictures (the pet sprites' first frame, as on macOS), their names
/// and the other trainer's.
pub struct Sequence {
    pub sending: Option<Image>,
    pub receiving: Option<Image>,
    pub sending_name: String,
    pub receiving_name: String,
    pub peer: String,
    pub time_of_day: &'static str,
    pub model: Option<BallModel>,
}

impl Sequence {
    pub fn text(&self, message: Message, language: Language) -> String {
        let (send, receive, peer) = (
            self.sending_name.as_str(),
            self.receiving_name.as_str(),
            self.peer.as_str(),
        );
        match message {
            Message::WillBeSent => language.t(
                "{pokemon|을/를}\n{trainer}에게 보냅니다.",
                &[("pokemon", send), ("trainer", peer)],
            ),
            Message::ByeBye => language.t("바이바이, {pokemon}!", &[("pokemon", send)]),
            Message::SentOver => language.t(
                "{trainer|이/가}\n{pokemon|을/를} 보내왔습니다.",
                &[("trainer", peer), ("pokemon", receive)],
            ),
            Message::TakeCare => language.t(
                "{pokemon|을/를} 소중히 대해 주세요!",
                &[("pokemon", receive)],
            ),
        }
    }

    /// The frame `frame` on the two DS screens (512 × 768 points).
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        frame: i32,
        language: Language,
        k: f64,
    ) {
        canvas.fill_rect(
            0.0,
            0.0,
            f64::from(canvas.width),
            f64::from(canvas.height),
            0xFF00_0000,
        );
        let Some((phase, f)) = locate(frame) else {
            return;
        };
        let state = ball(phase, f);
        let mut screens = [Plane::new(k), Plane::new(k)];
        self.scene(&mut screens, assets, phase, f, state.as_ref());
        let (white, amount) = fade(phase, f);
        for (i, plane) in screens.iter_mut().enumerate() {
            if amount > 0.0 {
                let color = if white { 0xFFFFFF } else { 0x000000 };
                let (w, h) = (f64::from(plane.0.width), f64::from(plane.0.height));
                plane.0.tint_rect(0.0, 0.0, w, h, color, amount);
            }
            let top = (384.0 * k).round() as usize * i;
            let width = canvas.width.min(plane.0.width) as usize;
            for row in 0..plane.0.height as usize {
                let target = (top + row) * canvas.width as usize;
                if top + row >= canvas.height as usize {
                    break;
                }
                let source = row * plane.0.width as usize;
                canvas.pixels[target..target + width]
                    .copy_from_slice(&plane.0.pixels[source..source + width]);
            }
        }
        if let Some(message) = message(phase, f) {
            let top = if phase == Phase::Send { 384.0 } else { 0.0 } + 288.0;
            field::dialogue_panel(canvas, fonts, &self.text(message, language), top, 512.0, k);
        }
    }

    fn scene(
        &self,
        screens: &mut [Plane; 2],
        assets: &Assets,
        phase: Phase,
        f: i32,
        state: Option<&Ball>,
    ) {
        let art = |name: &str| assets.image(&format!("HGSSTradeArtwork/trade-{name}.png"));
        match phase {
            Phase::Send => {
                let lower = &mut screens[1];
                if f >= 17 {
                    lower.cell(&art, 7, (128.0, 100.0));
                }
                if f < SEND_ORB_START {
                    let white = f64::from((f - SEND_WHITEN_START).clamp(0, 12)) / 12.0;
                    lower.pokemon(
                        self.sending.as_ref(),
                        (88.0, 20.0),
                        Some(PLATFORM_FOOT),
                        white,
                    );
                }
                if let Some(orb) = orb_cell(f, SEND_ORB_START, false) {
                    lower.cell(&art, orb, (128.0, 90.0));
                }
            }
            Phase::Tube => {
                self.pillar(
                    screens,
                    &art,
                    "tube-send",
                    Screen::Lower,
                    -tube_scroll(f),
                    tube_scale(f),
                    144.0,
                );
                let [upper, lower] = screens;
                let on = if f < TUBE_SWAP {
                    &mut *lower
                } else {
                    &mut *upper
                };
                on.rings(&art, &rings(f, 1, TUBE_SHIMMER_STOP, true), 128.0);
                // After the swap the sprite space starts on the upper screen; y ≥ 232 falls on the lower one.
                for (x, y) in streaks(f) {
                    for (name, dy) in [("streak-00", 0.0), ("streak-01", 56.0)] {
                        let y = y + dy;
                        let (plane, y) = if y >= 232.0 {
                            (&mut *lower, y - 232.0)
                        } else {
                            (&mut *upper, y)
                        };
                        plane.put(art(name).as_deref(), (x - 4.0, y - 28.0, 8.0, 56.0), 1.0);
                    }
                }
            }
            Phase::Flyby | Phase::ReceiveBall => {
                let [upper, lower] = &mut *screens;
                let time = self.time_of_day;
                upper.put(art(&format!("sky-upper-{time}")).as_deref(), FULL, 1.0);
                lower.put(art(&format!("sky-lower-{time}")).as_deref(), FULL, 1.0);
                let start = if phase == Phase::Flyby {
                    FLYBY_STAR_START
                } else {
                    RECEIVE_STAR_START
                };
                if let Some(star) = star_cell(f, start) {
                    upper.cell(&art, star, (128.0, 96.0));
                }
            }
            Phase::Wormhole => {
                let [upper, lower] = &mut *screens;
                upper.put(art("wormhole").as_deref(), FULL, 1.0);
                lower.put(art("wormhole").as_deref(), FULL, 1.0);
                if let Some((sending, receiving)) = wormhole(f) {
                    upper.pokemon(self.receiving.as_ref(), (16.0, receiving), None, 0.0);
                    upper.pokemon(self.sending.as_ref(), (160.0, sending), None, 0.0);
                    lower.pokemon(self.sending.as_ref(), (160.0, sending - 192.0), None, 0.0);
                }
            }
            Phase::Reveal => {
                self.pillar(
                    screens,
                    &art,
                    "tube-receive",
                    Screen::Upper,
                    640.0 + reveal_slide(f),
                    reveal_scale(f),
                    56.0,
                );
                let orders = rings(f, REVEAL_RING_START, REVEAL_RING_STOP, false);
                screens[0].rings(&art, &orders, 61.0);
            }
            Phase::Receive => {
                let upper = &mut screens[0];
                if f >= 17 {
                    upper.cell(&art, 7, (128.0, 100.0));
                }
                if let Some(orb) = orb_cell(f, RECEIVE_ORB_START, true) {
                    upper.cell(&art, orb, (128.0, 90.0));
                }
                if f >= RECEIVE_POKEMON_START {
                    let white = 1.0 - f64::from((f - RECEIVE_POKEMON_START).min(12)) / 12.0;
                    upper.pokemon(
                        self.receiving.as_ref(),
                        (88.0, 20.0),
                        Some(PLATFORM_FOOT),
                        white,
                    );
                }
            }
        }
        if let Some(ball) = state {
            let plane = match ball.screen {
                Screen::Upper => &mut screens[0],
                Screen::Lower => &mut screens[1],
            };
            self.ball(plane, &art, ball);
        }
    }

    fn ball(
        &self,
        plane: &mut Plane,
        art: &dyn Fn(&str) -> Option<std::rc::Rc<Image>>,
        ball: &Ball,
    ) {
        if ball.alpha <= 0.0 {
            return;
        }
        let diameter = (ball.radius * 2.0).round().max(0.0) as u32;
        let rendered = art("ball-texture").and_then(|texture| {
            self.model
                .as_ref()?
                .image(&texture, diameter, ball.rotation, ball.pitch)
        });
        // The rendered model fills its picture; the flat fallback fills 24 of the cell's 32 pixels.
        let (picture, side) = match rendered {
            Some(p) => (Some(std::rc::Rc::new(p)), ball.radius * 2.0),
            None => (art("cell-08"), ball.radius * 2.0 * 32.0 / 24.0),
        };
        let Some(picture) = picture else { return };
        let picture = whiten(&picture, ball.white);
        plane.put(
            Some(&picture),
            (ball.x - side / 2.0, ball.y - side / 2.0, side, side),
            ball.alpha,
        );
    }

    /// The affine pillar map on both screens. `scale` is map pixels per screen pixel around the main screen's
    /// `centre`; `row` is the map row shown at the main screen's top. The other screen sits 256 px away.
    #[allow(clippy::too_many_arguments)]
    fn pillar(
        &self,
        screens: &mut [Plane; 2],
        art: &dyn Fn(&str) -> Option<std::rc::Rc<Image>>,
        name: &str,
        main: Screen,
        row: f64,
        scale: f64,
        centre: f64,
    ) {
        let image = art(&format!("{name}-{}", self.time_of_day));
        for (screen, plane) in [Screen::Upper, Screen::Lower]
            .into_iter()
            .zip(screens.iter_mut())
        {
            // Virtual rows: the main screen is 0…191; the upper one is 256 above it, the lower one 256 below.
            let shift = if screen == main {
                0.0
            } else if screen == Screen::Upper {
                -256.0
            } else {
                256.0
            };
            plane.fill(FULL, 0x404040);
            let (height, width) = (1024.0 / scale, 256.0 / scale);
            let top = centre + (0.0 - row - centre) / scale - shift;
            for copy in -2..=2 {
                let y = top + f64::from(copy) * height;
                if y < 192.0 && y + height > 0.0 {
                    plane.put(
                        image.as_deref(),
                        (128.0 - 128.0 / scale, y, width, height),
                        1.0,
                    );
                }
            }
        }
    }
}

const FULL: (f64, f64, f64, f64) = (0.0, 0.0, 256.0, 192.0);
/// Cell 7 starts at DS row 100 and is 32 pixels tall.
const PLATFORM_FOOT: f64 = 100.0 + 32.0 / 2.0;

/// One DS screen (256 × 192 DS pixels) at 2 × `k` pixels per DS pixel: drawing here is clipped to it.
struct Plane(Canvas, f64);

impl Plane {
    fn new(k: f64) -> Plane {
        let (w, h) = ((512.0 * k).round() as u32, (384.0 * k).round() as u32);
        Plane(Canvas::new(w, h, 0xFF00_0000), 2.0 * k)
    }

    fn fill(&mut self, (x, y, w, h): (f64, f64, f64, f64), color: u32) {
        let s = self.1;
        self.0
            .fill_rect(x * s, y * s, (x + w) * s, (y + h) * s, color);
    }

    fn put(&mut self, image: Option<&Image>, (x, y, w, h): (f64, f64, f64, f64), opacity: f64) {
        if let Some(image) = image {
            let s = self.1;
            self.0
                .draw_picture(image, (x * s, y * s), (w * s, h * s), opacity);
        }
    }

    /// A cell centred on its DS anchor; origins are the exporter's (64×64 at −32, shadow 80×32 at (−40, 0),
    /// stars at −16).
    fn cell(
        &mut self,
        art: &dyn Fn(&str) -> Option<std::rc::Rc<Image>>,
        number: i32,
        (x, y): (f64, f64),
    ) {
        let (dx, dy, w, h) = match number {
            0..=6 => (-32.0, -32.0, 64.0, 64.0),
            7 => (-40.0, 0.0, 80.0, 32.0),
            _ => (-16.0, -16.0, 32.0, 32.0),
        };
        let image = art(&format!("cell-{number:02}"));
        self.put(image.as_deref(), (x + dx, y + dy, w, h), 1.0);
    }

    fn rings(
        &mut self,
        art: &dyn Fn(&str) -> Option<std::rc::Rc<Image>>,
        orders: &[i32],
        centre: f64,
    ) {
        for order in orders {
            let image = art(&format!("ring-{order:02}"));
            self.put(image.as_deref(), (0.0, centre - 128.0, 256.0, 256.0), 0.5);
        }
    }

    /// A Pokémon's picture fitted in the 80×80 box whose top-left is `corner`, standing on `foot` when given.
    fn pokemon(
        &mut self,
        image: Option<&Image>,
        corner: (f64, f64),
        foot: Option<f64>,
        white: f64,
    ) {
        let Some(image) = image.filter(|i| i.width > 0 && i.height > 0) else {
            return;
        };
        let (iw, ih) = (f64::from(image.width), f64::from(image.height));
        let scale = (80.0 / iw).min(80.0 / ih).min(1.0);
        let (w, h) = (iw * scale, ih * scale);
        let top = foot.map_or(corner.1 + 80.0 - h, |foot| foot - foot_row(image) * scale);
        let picture = whiten(image, white);
        self.put(
            Some(&picture),
            (corner.0 + (80.0 - w) / 2.0, top, w, h),
            1.0,
        );
    }
}

/// `HGSSBattleSpriteStore.footRow`: the row under the lowest pixel above 10% alpha.
fn foot_row(image: &Image) -> f64 {
    let w = image.width as usize;
    (0..image.height as usize)
        .rev()
        .find(|&y| {
            image.pixels[y * w..(y + 1) * w]
                .iter()
                .any(|p| p >> 24 > 25)
        })
        .map_or(f64::from(image.height), |y| (y + 1) as f64)
}

/// The picture with its drawn pixels moved `amount` of the way to white (SwiftUI `sourceAtop` white fill).
fn whiten(image: &Image, amount: f64) -> Image {
    let amount = amount.clamp(0.0, 1.0);
    let pixels = image
        .pixels
        .iter()
        .map(|&p| {
            if amount <= 0.0 {
                return p;
            }
            let a = p >> 24;
            let mix = |s: u32| {
                let c = f64::from((p >> s) & 255);
                ((c + (f64::from(a) - c) * amount).round() as u32).min(a) << s
            };
            (a << 24) | mix(16) | mix(8) | mix(0)
        })
        .collect();
    Image {
        width: image.width,
        height: image.height,
        pixels,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ui::reference;

    /// The phases add up to macOS `totalFrames` and `locate` walks them in order.
    #[test]
    fn the_phases_follow_the_macos_timeline() {
        assert_eq!(total_frames(), 1432);
        assert_eq!(locate(0), Some((Phase::Send, 0)));
        assert_eq!(locate(282), Some((Phase::Tube, 0)));
        assert_eq!(locate(1431), Some((Phase::Receive, 289)));
        assert_eq!(locate(1432), None);
        assert_eq!(locate(-1), None);
        // The send bounce comes to rest on the floor and rolls right after its first bounce.
        let resting = send_ball(400).expect("ball");
        assert!((resting.y - (96.0 + 4.0 * 1.288)).abs() < 1e-9 && resting.x > 128.0);
        assert_eq!(orb_cell(SEND_ORB_START + 9, SEND_ORB_START, false), Some(4));
        // Sparks from frames 1 and 31 at frame 33: one ring out each 2 frames.
        assert_eq!(rings(33, 1, TUBE_SHIMMER_STOP, true), vec![1]);
        assert_eq!(rings(5, 1, TUBE_SHIMMER_STOP, false), vec![12]);
        assert_eq!(message(Phase::Receive, 202), Some(Message::TakeCare));
        assert_eq!(time_of_day(16), "day");
        assert_eq!(time_of_day(19), "evening");
        assert_eq!(time_of_day(3), "night");
    }

    /// The original model has 792 vertices and turns as it spins: two angles give two different pictures.
    #[test]
    fn the_ball_model_draws_and_turns() {
        let assets = reference::assets();
        let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        let model = BallModel::parse(&std::fs::read(root.join(BALL_MODEL)).expect("model"))
            .expect("parses");
        assert_eq!(model.vertex_count(), 792);
        let texture = assets
            .image("HGSSTradeArtwork/trade-ball-texture.png")
            .expect("texture");
        let still = model
            .image(&texture, 30, [0.0, 337.5, 0.0], 0.0)
            .expect("drawn");
        let turned = model
            .image(&texture, 30, [0.0, 67.5, 0.0], 0.0)
            .expect("drawn");
        assert_ne!(still.pixels, turned.pixels);
        // A ball: the centre is covered, the corners are not.
        assert_eq!(still.pixels[15 * 30 + 15] >> 24, 255);
        assert_eq!(still.pixels[0] >> 24, 0);
        for (index, (angles, pitch)) in [
            ([0.0, 337.5, 0.0], 0.0),
            ([0.0, 67.5, 0.0], 0.0),
            ([0.0, 157.5, 0.0], 0.0),
            ([90.0, 315.0, 0.0], 0.0),
            ([45.0, 315.0, 0.0], -35.0),
        ]
        .into_iter()
        .enumerate()
        {
            let picture = model.image(&texture, 30, angles, pitch).expect("drawn");
            let mut canvas = Canvas::new(240, 240, 0xFF00_0000);
            canvas.draw_picture(&picture, (0.0, 0.0), (240.0, 240.0), 1.0);
            reference::save(&format!("trade-ball-{index}"), &canvas);
        }
    }

    /// One frame of every phase draws on both screens, with the Pokémon standing on the platform.
    #[test]
    fn every_phase_draws_on_both_screens() {
        let assets = reference::assets();
        let fonts = reference::fonts();
        let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        // What the panel reads (219d5df6, 79778d13): the HGSS front sheet's first pose, shiny for a shiny one.
        let front = |dex: u32, shiny: bool| {
            crate::entry::front_sheets(dex, None, shiny)
                .iter()
                .find_map(|name| assets.image(name))
                .map(|sheet| crate::entry::first_pose(&sheet))
        };
        let sequence = Sequence {
            sending: front(130, true),
            receiving: front(133, false),
            sending_name: "갸라도스".into(),
            receiving_name: "이브이".into(),
            peer: "은빛".into(),
            time_of_day: "day",
            model: BallModel::parse(&std::fs::read(root.join(BALL_MODEL)).expect("model")),
        };
        assert!(sequence.sending.is_some() && sequence.model.is_some());
        let shots: [(Phase, &[i32]); 7] = [
            (Phase::Send, &[60, 190, 225]),
            (Phase::Tube, &[10, 80, 150, 300]),
            (Phase::Flyby, &[17, 40]),
            (Phase::Wormhole, &[50]),
            (Phase::ReceiveBall, &[60, 100]),
            (Phase::Reveal, &[40, 100, 170]),
            (Phase::Receive, &[50, 82, 150, 220]),
        ];
        let mut start = 0;
        for (phase, locals) in shots {
            for &local in locals {
                let mut canvas = Canvas::new(512, 768, 0xFF00_0000);
                sequence.draw(
                    &mut canvas,
                    &fonts,
                    &assets,
                    start + local,
                    Language::Korean,
                    1.0,
                );
                reference::save(&format!("trade-sequence-{}-{local}", name(phase)), &canvas);
                let shot = format!("trade-sequence-{}-{local}", name(phase));
                if let Some(macos) = reference::load(&shot) {
                    let (count, _) = reference::differing(&canvas, &macos, 24);
                    // Glyph edges (Core Text) account for the frames with a message; the rest is the ball's
                    // shading at the edges (macOS 10,860 pixels before shading in linear light).
                    let limit = if message(phase, local).is_some() {
                        1000
                    } else {
                        260
                    };
                    assert!(count <= limit, "{shot}: {count} pixels over 24");
                }
                assert!(
                    canvas.pixels.iter().any(|&p| p != 0xFF00_0000),
                    "{phase:?} {local} blank"
                );
            }
            start += phase.frames();
        }
    }

    fn name(phase: Phase) -> &'static str {
        match phase {
            Phase::Send => "send",
            Phase::Tube => "tube",
            Phase::Flyby => "flyby",
            Phase::Wormhole => "wormhole",
            Phase::ReceiveBall => "receiveBall",
            Phase::Reveal => "reveal",
            Phase::Receive => "receive",
        }
    }
}
