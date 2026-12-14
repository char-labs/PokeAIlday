//! The most used parts of macOS `HGSSMoveTaskVisuals` and `HGSSMoveAffineTasks`: picture shakes (36), palette
//! tints (34), linear picture moves (52/57), resets (62), hiding (40) and the affine stretch (42). Offsets are
//! points (2 × DS pixels).

use super::script::{TaskEvent, increment};
use super::{cosine, sine};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tint {
    pub rgb555: i64,
    pub amount: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Frame {
    pub actor_offset: (f64, f64),
    pub target_offset: (f64, f64),
    pub actor_tint: Option<Tint>,
    pub target_tint: Option<Tint>,
    pub actor_scale: (f64, f64),
    pub target_scale: (f64, f64),
    pub actor_opacity: f64,
    pub target_opacity: f64,
    /// BG3 scroll in points (tasks 36 with bit 1024, 68).
    pub background_offset: (f64, f64),
    /// The last palette fade (task 33) over background bank 0, `amount` in sixteenths over 16.
    pub background_tint: Option<Tint>,
    /// Task 74: main background colours in grayscale.
    pub background_grayscale: bool,
    /// Degrees, clockwise, about the picture's centre plus the pivot (points).
    pub actor_rotation: f64,
    pub target_rotation: f64,
    pub actor_pivot: (f64, f64),
    pub target_pivot: (f64, f64),
    /// The shown part of the 80 × 80 picture (tasks 67 and 79), in DS pixels; it also hides the shadow.
    pub actor_crop: Option<super::picture_tasks::Rect>,
    pub target_crop: Option<super::picture_tasks::Rect>,
}

impl Default for Frame {
    fn default() -> Frame {
        Frame {
            actor_offset: (0.0, 0.0),
            target_offset: (0.0, 0.0),
            actor_tint: None,
            target_tint: None,
            actor_scale: (1.0, 1.0),
            target_scale: (1.0, 1.0),
            actor_opacity: 1.0,
            target_opacity: 1.0,
            background_offset: (0.0, 0.0),
            background_tint: None,
            background_grayscale: false,
            actor_rotation: 0.0,
            target_rotation: 0.0,
            actor_pivot: (0.0, 0.0),
            target_pivot: (0.0, 0.0),
            actor_crop: None,
            target_crop: None,
        }
    }
}

/// One picture's transform, sided as the player's or the opponent's.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Picture {
    pub offset: (f64, f64),
    pub scale: (f64, f64),
    pub tint: Option<Tint>,
    pub opacity: f64,
    /// Degrees about the picture's centre plus `pivot` (points).
    pub rotation: f64,
    pub pivot: (f64, f64),
    pub crop: Option<super::picture_tasks::Rect>,
}

impl Default for Picture {
    fn default() -> Picture {
        Picture {
            offset: (0.0, 0.0),
            scale: (1.0, 1.0),
            tint: None,
            opacity: 1.0,
            rotation: 0.0,
            pivot: (0.0, 0.0),
            crop: None,
        }
    }
}

/// (player picture, opponent picture, background).
pub type Sides = (Picture, Picture, Background);

/// The battle background's move state.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Background {
    pub offset: (f64, f64),
    pub tint: Option<Tint>,
    pub grayscale: bool,
}

impl Frame {
    pub fn background(&self) -> Background {
        Background {
            offset: self.background_offset,
            tint: self.background_tint,
            grayscale: self.background_grayscale,
        }
    }

    /// (player, opponent).
    pub fn sides(&self, actor_is_player: bool) -> (Picture, Picture) {
        let actor = Picture {
            offset: self.actor_offset,
            scale: self.actor_scale,
            tint: self.actor_tint,
            opacity: self.actor_opacity,
            rotation: self.actor_rotation,
            pivot: self.actor_pivot,
            crop: self.actor_crop,
        };
        let target = Picture {
            offset: self.target_offset,
            scale: self.target_scale,
            tint: self.target_tint,
            opacity: self.target_opacity,
            rotation: self.target_rotation,
            pivot: self.target_pivot,
            crop: self.target_crop,
        };
        if actor_is_player {
            (actor, target)
        } else {
            (target, actor)
        }
    }
}

/// One step of task 42 (`HGSSMoveAffineTasks.Sample`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Affine {
    pub scale: (f64, f64),
    pub anchors_feet: bool,
    pub foot_anchor_scale: Option<f64>,
    /// DS pixels.
    pub offset: (f64, f64),
    pub tint: Option<Tint>,
}

impl Default for Affine {
    fn default() -> Affine {
        Affine {
            scale: (1.0, 1.0),
            anchors_feet: true,
            foot_anchor_scale: None,
            offset: (0.0, 0.0),
            tint: None,
        }
    }
}

struct Interpolation {
    x: i64,
    y: i64,
    increment_x: i64,
    increment_y: i64,
    remaining: i64,
}

impl Interpolation {
    fn new(x0: i64, x1: i64, y0: i64, y1: i64, count: i64) -> Interpolation {
        Interpolation {
            x: x0 << 12,
            y: y0 << 12,
            increment_x: increment(x1 - x0, count),
            increment_y: increment(y1 - y0, count),
            remaining: count,
        }
    }
    fn step(&mut self, shared: bool) -> bool {
        if self.remaining <= 0 {
            return false;
        }
        self.x += self.increment_x;
        self.y += if shared {
            self.increment_x
        } else {
            self.increment_y
        };
        self.remaining -= 1;
        true
    }
    fn scale(&self) -> (f64, f64) {
        ((self.x >> 12) as f64 / 256.0, (self.y >> 12) as f64 / 256.0)
    }
    /// The foot correction reads the fx accumulator, not the truncated scale.
    fn pixel_y(&self) -> f64 {
        (self.y >> 12) as f64
    }

    fn exact_y(&self) -> f64 {
        self.y as f64 / 4096.0 / 256.0
    }
}

/// `HGSSMoveAffineTasks.affine`: task 42's steps, ending on the reset.
pub fn affine(args: &[i64]) -> Option<Vec<Affine>> {
    if args.len() < 8 || args[5] == 0 {
        return None;
    }
    let packed = args[7] as u32;
    let repeats = args[6] & 65535;
    let (outward, backward, hold) = (
        (packed >> 16) as i64,
        (packed & 65535) as i64,
        args[6] >> 16,
    );
    if outward <= 0
        || backward <= 0
        || repeats > 256
        || outward > 600
        || backward > 600
        || !(0..=600).contains(&hold)
    {
        return None;
    }
    let converted = |i: usize| ((args[i] << 8) / args[5]) as i16 as i64;
    let interpolation = |reverse: bool| {
        let (a, b, c, d) = if reverse { (2, 1, 4, 3) } else { (1, 2, 3, 4) };
        Interpolation::new(
            converted(a),
            converted(b),
            converted(c),
            converted(d),
            if reverse { backward } else { outward },
        )
    };
    let mut result = Vec::new();
    let mut visible = Affine {
        foot_anchor_scale: Some(1.0),
        ..Affine::default()
    };
    let (mut state, mut remaining, mut wait) = (0, repeats, hold);
    let mut scale = interpolation(false);
    while result.len() < 4096 {
        match state {
            0 => {
                scale = interpolation(false);
                // The constructor's immediate update uses the x increment for both axes.
                scale.step(true);
                visible.scale = scale.scale();
                visible.anchors_feet = false;
                state = 1;
            }
            1 | 4 => {
                if scale.step(false) {
                    visible.scale = scale.scale();
                    visible.anchors_feet = true;
                    visible.foot_anchor_scale = Some(scale.exact_y());
                } else if state == 1 {
                    state = 2;
                } else {
                    remaining -= 1;
                    if remaining > 0 {
                        state = 0;
                        wait = hold;
                    } else {
                        state = 5;
                    }
                }
            }
            2 => {
                if wait > 0 {
                    wait -= 1;
                } else {
                    scale = interpolation(true);
                    scale.step(false);
                    visible.scale = scale.scale();
                    visible.anchors_feet = false;
                    state = 4;
                }
            }
            _ => {
                result.push(Affine::default());
                return Some(result);
            }
        }
        result.push(visible);
    }
    None
}

/// `HGSSMoveAffineTasks` 5 (Strength), 6 (Bulk Up), 19 (Splash), 31 (Swagger) and 53 (Stockpile): the actor's
/// poses, one per callback after the constructor.
fn timeline(id: i64, args: &[i64]) -> Option<Vec<Affine>> {
    match id {
        19 => Some(splash()),
        31 => Some(swagger()),
        53 => stockpile(args),
        5 => strength(args),
        6 => Some(bulk_up()),
        _ => None,
    }
}

fn timeline_sample(id: i64, args: &[i64], tick: i64) -> Option<Affine> {
    let frames = timeline(id, args)?;
    if tick < 0 {
        return None;
    }
    if tick == 0 {
        return Some(Affine::default());
    }
    match frames.get((tick - 1) as usize) {
        Some(sample) => Some(*sample),
        None if id == 53 || id == 5 => frames.last().copied(),
        None => None,
    }
}

fn scaled(scale: (f64, f64)) -> Affine {
    Affine {
        scale,
        ..Affine::default()
    }
}

fn bulk_up() -> Vec<Affine> {
    let rows = [
        [100, 150, 100, 50, 10],
        [150, 50, 50, 150, 10],
        [50, 100, 150, 100, 5],
        [100, 150, 100, 150, 5],
        [150, 100, 150, 100, 5],
    ];
    let mut frames = Vec::new();
    for (index, row) in rows.iter().enumerate() {
        let mut scale = Interpolation::new(
            row[0] * 256 / 100,
            row[1] * 256 / 100,
            row[2] * 256 / 100,
            row[3] * 256 / 100,
            row[4],
        );
        while scale.step(false) {
            frames.push(scaled(scale.scale()));
        }
        frames.push(if index == rows.len() - 1 {
            Affine::default()
        } else {
            scaled(scale.scale())
        });
    }
    // Cleanup callback after resetting scale and Y.
    frames.push(Affine::default());
    frames
}

fn swagger() -> Vec<Affine> {
    (0..42)
        .map(|age| {
            let scale = if age < 8 {
                (256 + 16 * (age + 1)) as f64 / 256.0
            } else if age < 14 {
                1.5
            } else if age < 22 {
                (384 - 16 * (age - 13)) as f64 / 256.0
            } else {
                1.0
            };
            scaled((scale, scale))
        })
        .collect()
}

fn strength(args: &[i64]) -> Option<Vec<Affine>> {
    if args.len() < 4 || args[2] <= 0 || args[3] <= 0 {
        return None;
    }
    let (low, high) = (args[0] * 256 / 100, args[1] * 256 / 100);
    let mut scale = Interpolation::new(256, low, 256, low, args[2]);
    let (mut state, mut shake, mut cycles) = (0, 0, 0);
    let mut palette: Option<(i64, i64)> = None;
    let mut result = Vec::new();
    let mut visible = Affine::default();
    while result.len() < 4096 {
        match state {
            0 => {
                if scale.step(false) {
                    visible.scale = scale.scale();
                    if shake < 40 {
                        visible.offset.0 += [2.0, 0.0, -2.0, 0.0][shake % 4];
                        shake += 1;
                    }
                } else {
                    state = 1;
                }
            }
            1 => {
                palette = Some((0, 10));
                state = 2;
            }
            2 => {
                if palette.is_none() {
                    palette = Some((10, 0));
                    state = 3;
                }
            }
            3 => {
                if palette.is_none() {
                    cycles += 1;
                    if cycles < 3 {
                        state = 1;
                    } else {
                        scale = Interpolation::new(low, high, low, high, args[3]);
                        state = 4;
                    }
                }
            }
            4 => {
                if scale.step(false) {
                    visible.scale = scale.scale();
                } else {
                    state = 5;
                }
            }
            5 => {
                if scale.step(false) {
                    visible.scale = scale.scale();
                } else {
                    visible.scale = (1.0, 1.0);
                    state = 6;
                }
            }
            _ => {
                result.push(visible);
                return Some(result);
            }
        }
        // PokepicManager buffers the current palette amount after the main callback.
        if let Some((current, end)) = palette {
            visible.tint = Some(Tint {
                rgb555: 31,
                amount: current as f64 / 16.0,
            });
            palette = (current != end).then(|| (current + (end - current).signum(), end));
        }
        result.push(visible);
    }
    None
}

fn stockpile(args: &[i64]) -> Option<Vec<Affine>> {
    if args.len() < 5 || args[2] <= 0 || args[3] <= 0 {
        return None;
    }
    let (low, high) = (args[0] * 256 / 100, args[1] * 256 / 100);
    let mut scale = Interpolation::new(256, low, 256, low, args[2]);
    let (mut state, mut wait, mut shake) = (0, 0, 0);
    let mut result = Vec::new();
    let mut visible = Affine::default();
    while result.len() < 4096 {
        match state {
            0 => {
                if scale.step(false) {
                    visible.scale = scale.scale();
                    if shake < 40 {
                        visible.offset.0 += [2.0, 0.0, -2.0, 0.0][shake % 4];
                        shake += 1;
                    }
                } else {
                    state = 1;
                }
            }
            1 => {
                wait += 1;
                if wait > (args[4] & 255) {
                    scale = Interpolation::new(low, high, low, high, args[3]);
                    state = 2;
                }
            }
            2 => {
                if scale.step(false) {
                    visible.scale = scale.scale();
                } else {
                    state = 3;
                }
            }
            3 => {
                if scale.step(false) {
                    visible.scale = scale.scale();
                } else {
                    visible.scale = (1.0, 1.0);
                    state = 4;
                }
            }
            _ => {
                result.push(visible);
                return Some(result);
            }
        }
        result.push(visible);
    }
    None
}

fn splash() -> Vec<Affine> {
    // Tables ov07_022366F5 and ov07_022366D8: three five-update phases, run three times.
    let scales = [
        [100, 120, 100, 80],
        [120, 100, 80, 120],
        [100, 100, 120, 100],
    ];
    let positions = [[0, 16], [16, 0], [0, 0]];
    let (mut state, mut phase, mut cycles) = (0, 0, 0);
    let mut scale = Interpolation::new(256, 256, 256, 256, 1);
    let mut position = Interpolation::new(0, 0, 0, 0, 1);
    let mut result = Vec::new();
    let mut visible = Affine::default();
    while result.len() < 66 {
        match state {
            0 => {
                let (s, y) = (scales[phase], positions[phase]);
                scale = Interpolation::new(
                    (s[0] << 8) / 100,
                    (s[1] << 8) / 100,
                    (s[2] << 8) / 100,
                    (s[3] << 8) / 100,
                    5,
                );
                position = Interpolation::new(0, 0, y[0], y[1], 5);
                phase += 1;
                state = 1;
            }
            1 => {
                let (scaling, moving) = (scale.step(false), position.step(false));
                if !scaling && !moving {
                    if phase >= 3 {
                        cycles += 1;
                        phase = 0;
                        if cycles >= 3 {
                            state = 2;
                        }
                    } else {
                        state = 0;
                    }
                }
                visible.scale = scale.scale();
                visible.offset.1 = position.pixel_y();
            }
            _ => {
                result.push(Affine::default());
                return result;
            }
        }
        result.push(visible);
    }
    result
}

/// Flail's rotZ steps (ov07_02228E70), in 65536ths of a turn.
fn flail_angles() -> Vec<i64> {
    let (mut result, mut last): (Vec<i64>, i64) = (vec![0], 0);
    for (amplitude, count) in [(3640i64, 3i64), (2730, 3), (1820, 2), (910, 2), (0, 1)] {
        for reverse in [false, true] {
            let (from, to) = if reverse {
                (amplitude, -amplitude)
            } else {
                (-amplitude, amplitude)
            };
            let increment = (to - from).div_euclid(count);
            for step in 1..=count {
                last = from + increment * step;
                result.push(last);
            }
            // The interpolation's separate completion callback.
            result.push(last);
        }
    }
    // Cleanup restores rotZ.
    result.push(0);
    result
}

/// `HGSSMoveLungeTracks` (native 47/48): (actor picture, offset in points).
fn lunge(id: i64, age: i64, attacker_is_player: bool) -> Option<(bool, (f64, f64))> {
    let duration = match id {
        47 => 38,
        48 => 29,
        _ => return None,
    };
    if !(0..duration).contains(&age) {
        return None;
    }
    // The Pokepic buffer presents the task's preceding pose.
    let pose = age - 1;
    let actor = id == 47;
    let sign = if actor == attacker_is_player { 1 } else { -1 };
    let point = |x: i64, y: i64| ((x * 2) as f64, (y * 2) as f64);
    // Both movement phases have four callbacks; the FX12 increments divide exactly.
    let line = |from: i64, to: i64, step: i64| (from * 4096 + (to - from) * 1024 * step) >> 12;
    let shake = [4, 0, -4, 0];
    let offset = if actor {
        match pose {
            1..=16 => point(shake[((pose - 1) % 4) as usize], 0),
            18..=21 => point(line(0, 40 * sign, pose - 17), line(0, -7 * sign, pose - 17)),
            22..=31 => point(40 * sign, -7 * sign),
            32..=35 => point(line(40 * sign, 0, pose - 31), line(-7 * sign, 0, pose - 31)),
            _ => (0.0, 0.0),
        }
    } else {
        match pose {
            1..=4 => point(line(0, -40 * sign, pose), line(0, 16 * sign, pose)),
            5 | 22 => point(-40 * sign, 16 * sign),
            // 30C7C reads the previous Pokepic position before the next shake delta.
            6..=21 => point(
                -40 * sign + [4, 4, 0, 0][((pose - 6) % 4) as usize],
                16 * sign,
            ),
            23..=26 => point(
                line(-40 * sign, 0, pose - 22),
                line(16 * sign, 0, pose - 22),
            ),
            _ => (0.0, 0.0),
        }
    };
    Some((actor, offset))
}

/// Lengths of the tasks this module draws (`HGSSMoveTaskVisuals.duration`, `HGSSMoveAffineTasks.duration`).
pub fn duration(id: i64, args: &[i64]) -> Option<i64> {
    match id {
        36 if args.len() >= 5 => {
            let actions = args[3].max(0) * 4;
            Some(if actions == 0 {
                3
            } else {
                (actions - 1) * args[2].max(1) + 4
            })
        }
        40 if args.len() >= 2 => Some(0),
        42 => affine(args).map(|a| a.len() as i64),
        5 | 6 | 19 | 31 | 53 => timeline(id, args).map(|a| a.len() as i64),
        47 => Some(38),
        48 => Some(29),
        8 => Some(16),
        9 => Some(58),
        4 if args.len() >= 3 && args[2] > 0 => Some(args[2] * 2 + 3),
        10 if args.len() >= 3 && args[0] > 0 && args[1] > 0 => Some(args[0] * args[1] + 1),
        11 => Some(14),
        43 => Some(10),
        15 => Some(27),
        18 => Some(36),
        23 => Some(85),
        24 => Some(180),
        25 => Some(34),
        28 => Some(44),
        29 => Some(33),
        30 => Some(90),
        27 if args.first().copied().unwrap_or(0) == 0 => Some(flail_angles().len() as i64),
        27 if args.len() >= 5 => {
            let actions = args[4].max(0) * 4;
            Some(if actions == 0 {
                3
            } else {
                (actions - 1) * args[3].max(1) + 4
            })
        }
        50 if args.len() >= 2 => Some((args[0].max(0) * 2 + 1) * (args[1].max(0) + 1)),
        51 if args.len() >= 3 => Some((args[0] & 65535).max(1) + 3),
        61 if args.len() >= 2 => Some((args[1] & 65535).max(1) + 2),
        12 => Some(69),
        77 => super::picture_tasks::baton_pass_duration(args),
        71 => super::picture_tasks::snatch_duration(args),
        33 => duration33(args),
        62 if !args.is_empty() => Some(0),
        _ => None,
    }
}

fn duration33(args: &[i64]) -> Option<i64> {
    if args.len() < 5 || !(0..=2).contains(&args[0]) {
        return None;
    }
    let wait = args[1] as i8 as i64;
    let step = if wait < 0 { wait.abs() + 2 } else { 2 };
    let delta = ((args[3] & 255) - (args[2] & 255)).abs();
    let advances = ((delta + step - 1) / step).max(1);
    // The first colour is synchronous; the task sees the fade's completion one callback later.
    Some(3 + (advances - 1) * (wait.max(0) + 1))
}

/// `HGSSMovePaletteTracks.sample33`: (bank mask, colour, amount in sixteenths).
fn sample33(args: &[i64], age: i64) -> Option<(i64, i64, i64)> {
    duration33(args)?;
    if age < 0 {
        return None;
    }
    let wait = args[1] as i8 as i64;
    let step = if wait < 0 { wait.abs() + 2 } else { 2 };
    let (start, end) = (args[2] & 255, args[3] & 255);
    let advances = if age == 0 {
        0
    } else {
        1 + (age - 1) / (wait.max(0) + 1)
    };
    let moved = (end - start).abs().min(advances * step);
    let mask = if args[0] == 0 {
        0xff
    } else {
        1 << if args[0] == 1 { 8 } else { 9 }
    };
    Some((
        mask,
        args[4] & 32767,
        start + if end >= start { moved } else { -moved },
    ))
}

fn foot_correction(distance: f64, scale: f64) -> f64 {
    // 22674 rounds the twice-foot-distance delta before signed division by 2.
    (((2.0 * distance * (1.0 - scale) + 0.5).floor() as i64) / 2) as f64
}

/// Sprite-side picture effects of `HGSSMoveTaskVisuals` that need no sprite resources: 3 (squash), 5 (target
/// jolt), 6 (backstep), 7 (stretch) and 9 (white flash). `side` is +1 for the player's attack.
// 11's screen brightness is `Effects::brightness`.
// ponytail: 8 (Foresight), 12 and 13 (they need the sprite sequences) are not drawn.
fn sprite_pose(id: i64, age: i64, side: f64, result: &mut Frame, actor_feet: &mut bool) {
    match id {
        3 => {
            // Each step shows one frame after its callback; a finished phase holds until the next.
            let pose = age - 1;
            let phases = [(0, 8, 100, 70), (10, 3, 70, 120), (15, 3, 120, 100)];
            if let Some(&(start, count, from, to)) = phases.iter().rev().find(|p| p.0 < pose) {
                let step = count.min(pose - start);
                let (from, to) = (from * 256 / 100, to * 256 / 100);
                let fixed = from * 4096 + increment(to - from, count) * step;
                result.actor_scale.1 = (fixed >> 12) as f64 / 256.0;
            }
        }
        5 if (18..22).contains(&age) => {
            result.target_offset.0 += [8.0, 0.0, -8.0, 0.0][(age - 18) as usize];
        }
        6 => {
            let pose = age - 1;
            let displacement = match pose {
                0..=3 => -16.0 * (pose + 1) as f64 / 4.0,
                4 => -16.0,
                5..=6 => -16.0 + 16.0 * (pose - 4) as f64 / 2.0,
                30..=33 => -32.0 * (pose - 29) as f64 / 4.0,
                34 => -32.0,
                35..=38 => -32.0 + 32.0 * (pose - 34) as f64 / 4.0,
                _ => 0.0,
            };
            result.actor_offset.0 += displacement * side * 2.0;
        }
        7 if (1..=25).contains(&age) => {
            // Sprite task 2DBD8 stretches only the actor's affine height.
            let tick = if age <= 13 { age } else { age - 13 };
            let (start, end) = if age <= 13 { (256, 384) } else { (384, 256) };
            let value = (start * 4096 + increment(end - start, 12) * tick.min(12)) >> 12;
            result.actor_scale.1 = value as f64 / 256.0;
            *actor_feet = false;
        }
        9 if (52..58).contains(&age) => {
            // BeginPaletteFade(-8) steps by 10 and applies its start immediately.
            let i = (age - 52) as usize;
            result.background_tint = Some(Tint {
                rgb555: 32767,
                amount: [0, 0, 10, 16, 16, 6][i] as f64 / 16.0,
            });
            let tint = Some(Tint {
                rgb555: 32767,
                amount: [0, 14, 15, 16, 2, 1][i] as f64 / 16.0,
            });
            result.actor_tint = tint;
            result.target_tint = tint;
        }
        _ => {}
    }
}

/// Task 15 (Teleport): the actor narrows and stretches upward, rises out of view and disappears. Without the
/// picture's centre the source's canonical battler Y (224 or 96 points) is the origin, as on macOS.
fn teleport(age: i64, player: bool, foot: Option<f64>, result: &mut Frame, actor_feet: &mut bool) {
    let distance = foot.unwrap_or(40.0);
    let origin = if player { 224.0 } else { 96.0 };
    *actor_feet = false;
    // Pokepic attribute writes are drawn by the next 3D frame.
    let age = age - 1;
    if age >= 26 {
        result.actor_opacity = 0.0;
        result.actor_scale = (1.0, 1.0);
        return;
    }
    let step = age.clamp(0, 10);
    let x_scale = ((256 * 4096 + increment(25 - 256, 10) * step) >> 12) as f64 / 256.0;
    let height_fx = 256 * 4096 + increment(460 - 256, 10) * step;
    let initial_height = (height_fx >> 12) as f64 / 256.0;
    // ov07_02222674 reads the interpolator's fx accumulator, not the truncated scale.
    let exact_height = height_fx as f64 / 4096.0 / 256.0;
    let final_height = (256 * 4096 + increment(460 - 256, 10) * 10) as f64 / 4096.0 / 256.0;
    result.actor_scale = (x_scale, initial_height);
    if age <= 11 {
        result.actor_offset.1 += foot_correction(distance, exact_height) * 2.0;
    } else if age < 20 {
        let from = (origin / 2.0 + foot_correction(distance, final_height)) as i64;
        let count = (age - 12).clamp(0, 5);
        let y = (from * 4096 + increment(-from, 5) * count) >> 12;
        result.actor_offset.1 = y as f64 * 2.0 - origin;
    } else {
        let count = 5.min(age - 19);
        let height = ((460 * 4096 + increment(-460, 5) * count) >> 12) as f64 / 256.0;
        result.actor_scale = (25.0 / 256.0, height);
        let source_y_offset = 40.0 - distance;
        let departure = (origin / 2.0 + foot_correction(distance, final_height)) as i64;
        let arrival = (departure * 4096 + increment(-departure, 5) * 5) >> 12;
        let y = arrival as f64 - source_y_offset - foot_correction(distance, height);
        result.actor_offset.1 = y * 2.0 - origin;
    }
}

fn add_offset(x: f64, y: f64, selector: i64, frame: &mut Frame) {
    if selector & (2 | 64) != 0 {
        frame.actor_offset.0 += x;
        frame.actor_offset.1 += y;
    }
    if selector & (8 | 32 | 64) != 0 {
        frame.target_offset.0 += x;
        frame.target_offset.1 += y;
    }
}

/// Native 52/57: each step writes base + progress as the picture's absolute position.
struct LinearMove {
    frame: i64,
    count: i64,
    delta: (i64, i64),
    pictures: Vec<bool>,
}

impl LinearMove {
    fn new(
        task: &TaskEvent,
        attacker_is_player: bool,
        target_is_actor: bool,
    ) -> Option<LinearMove> {
        if task.sprite || !(task.id == 52 || task.id == 57) {
            return None;
        }
        let a = &task.arguments;
        let needed = if task.id == 52 { 3 } else { 4 };
        if a.len() < needed {
            return None;
        }
        let selector = a[needed - 1];
        if selector & 2 == 0 && selector & 8 == 0 {
            return None;
        }
        let selected_actor = selector & 2 != 0 || target_is_actor;
        let sign = if selected_actor == attacker_is_player {
            1
        } else {
            -1
        };
        let wrap = |v: i64| ((v as i16 as i64) * sign) as i16 as i64;
        let actor = selector & (2 | 64) != 0;
        let target = selector & (8 | 32 | 64) != 0;
        let pictures = if target_is_actor {
            vec![true]
        } else {
            [(actor, true), (target, false)]
                .into_iter()
                .filter(|p| p.0)
                .map(|p| p.1)
                .collect()
        };
        Some(LinearMove {
            frame: task.frame,
            count: (a[0] & 65535).max(1),
            delta: (wrap(a[1]), if task.id == 57 { wrap(a[2]) } else { 0 }),
            pictures,
        })
    }

    fn last_age(&self, frame: i64) -> Option<i64> {
        (frame >= self.frame).then(|| (frame - self.frame).min(self.count))
    }

    fn progress(&self, age: i64) -> (i64, i64) {
        let step = self.count.min(age + 1);
        (
            (increment(self.delta.0, self.count) * step) >> 12,
            (increment(self.delta.1, self.count) * step) >> 12,
        )
    }

    /// The picture's last written position among `tasks[..end]` by `frame`, with its writer.
    fn position(
        tasks: &[TaskEvent],
        end: usize,
        actor_picture: bool,
        frame: i64,
        attacker_is_player: bool,
        target_is_actor: bool,
    ) -> Option<(usize, (i64, i64))> {
        let mut latest: Option<(usize, i64, LinearMove, i64)> = None;
        for (index, task) in tasks.iter().enumerate().take(end) {
            let Some(m) = LinearMove::new(task, attacker_is_player, target_is_actor) else {
                continue;
            };
            if !m.pictures.contains(&actor_picture) {
                continue;
            }
            let Some(age) = m.last_age(frame) else {
                continue;
            };
            if latest.as_ref().is_none_or(|l| m.frame + age >= l.1) {
                latest = Some((index, m.frame + age, m, age));
            }
        }
        let (index, _, m, age) = latest?;
        let base = Self::position(
            tasks,
            index,
            actor_picture,
            m.frame,
            attacker_is_player,
            target_is_actor,
        )
        .map_or((0, 0), |p| p.1);
        let step = m.progress(age);
        Some((index, (base.0 + step.0, base.1 + step.1)))
    }
}

/// The pictures' transforms on `frame`. Foot distances are DS pixels from the picture's centre to its feet.
pub fn frame(
    tasks: &[TaskEvent],
    frame: i64,
    attacker_is_player: bool,
    target_is_actor: bool,
    foot_distance: (Option<f64>, Option<f64>),
    shadow_height: (i64, i64),
) -> Frame {
    let mut result = Frame::default();
    let (mut actor_feet, mut target_feet) = (true, true);
    let mut non_target_tint = None;
    // The pose the earlier tasks left on `at` (tasks 61 and 77 start from it).
    let frame_before = |index: usize, at: i64| {
        self::frame(
            &tasks[..index],
            at,
            attacker_is_player,
            target_is_actor,
            foot_distance,
            shadow_height,
        )
    };
    for (task_index, task) in tasks.iter().enumerate() {
        if task.frame > frame {
            continue;
        }
        let age = frame - task.frame;
        let args = &task.arguments;
        let arg = |i: usize| args.get(i).copied().unwrap_or(0);
        let side = if attacker_is_player { 1.0 } else { -1.0 };
        if task.sprite {
            sprite_pose(task.id, age, side, &mut result, &mut actor_feet);
            continue;
        }
        if let Some((actor, (x, y))) = lunge(task.id, age, attacker_is_player) {
            let offset = if actor {
                &mut result.actor_offset
            } else {
                &mut result.target_offset
            };
            offset.0 += x;
            offset.1 += y;
            continue;
        }
        match task.id {
            // Dig: the picture sinks into, or rises from, its own foot line.
            67 => {
                let actor = arg(0) == 2;
                let distance = if actor {
                    foot_distance.0
                } else {
                    foot_distance.1
                };
                let Some(((x, y, w, h), drop)) =
                    distance.and_then(|d| super::picture_tasks::crop(args, age, d))
                else {
                    continue;
                };
                let (crop, offset, scale, feet) = if actor {
                    (
                        &mut result.actor_crop,
                        &mut result.actor_offset,
                        &mut result.actor_scale,
                        &mut actor_feet,
                    )
                } else {
                    (
                        &mut result.target_crop,
                        &mut result.target_offset,
                        &mut result.target_scale,
                        &mut target_feet,
                    )
                };
                *crop = Some((x, y, w, h));
                offset.1 += (drop * 2) as f64;
                *scale = (1.0, 1.0);
                *feet = false;
            }
            // Nightmare: two-line strips of the target at alpha 8/31.
            79 => {
                if let Some(sample) = super::picture_tasks::nightmare(age, (0.0, 0.0)) {
                    let alpha = sample.alpha as f64 / 31.0;
                    if target_is_actor {
                        result.actor_crop = sample.crop;
                        result.actor_opacity = alpha;
                        result.actor_scale = (1.0, 1.0);
                        actor_feet = false;
                    } else {
                        result.target_crop = sample.crop;
                        result.target_opacity = alpha;
                        result.target_scale = (1.0, 1.0);
                        target_feet = false;
                    }
                }
            }
            // Extrasensory hides the target while its BG2 copy warps.
            37 => {
                if let Some((_, hidden)) =
                    super::picture_tasks::extrasensory(age, (0.0, 0.0), false)
                {
                    let opacity = if hidden { 0.0 } else { 1.0 };
                    if target_is_actor {
                        result.actor_opacity = opacity;
                    } else {
                        result.target_opacity = opacity;
                    }
                }
            }
            5 | 6 | 19 | 31 | 53 => {
                let Some(sample) = timeline_sample(task.id, args, age) else {
                    continue;
                };
                result.actor_scale = sample.scale;
                result.actor_offset.0 += sample.offset.0 * 2.0;
                result.actor_offset.1 += sample.offset.1 * 2.0;
                actor_feet = sample.anchors_feet;
                if sample.tint.is_some() {
                    result.actor_tint = sample.tint;
                }
            }
            4 if args.len() >= 3 && arg(2) > 0 => {
                let selector = arg(3);
                let actor_selected = selector != 0 && selector != 2;
                let selected_player = actor_selected == attacker_is_player;
                let sign = if selected_player { 1 } else { -1 };
                let count = arg(2);
                let first = (arg(1) - arg(0)).div_euclid(count) * sign;
                let peak = arg(0) + first * count;
                let pose = age - 1;
                let angle = if (0..count).contains(&pose) {
                    arg(0) + first * (pose + 1)
                } else if pose == count {
                    peak
                } else if pose > count && pose <= count * 2 + 1 {
                    peak + (arg(0) - peak).div_euclid(count) * count.min(pose - count)
                } else {
                    0
                };
                let pivot = if age >= count * 2 + 3 {
                    (0.0, 0.0)
                } else if selector == 1 {
                    // D0E8 zeroes the registers past the given arguments (move 130 variant 1).
                    ((arg(4) * 2) as f64, (arg(5) * 2) as f64)
                } else {
                    let flip = if selector == 2 { -1 } else { 1 };
                    ((40 * sign * flip * 2) as f64, 80.0)
                };
                let degrees = (angle as i16) as f64 * 360.0 / 65536.0;
                if actor_selected {
                    result.actor_rotation = degrees;
                    result.actor_pivot = pivot;
                } else {
                    result.target_rotation = degrees;
                    result.target_pivot = pivot;
                }
            }
            8 if (1..=14).contains(&age) => {
                // Back at its base on the last callback tick (moves 27, 97, 98 and 332).
                let angle = ((65535 / 8) * age.min(8)) & 65535;
                result.actor_offset.0 += (sine(angle) * 32.0 * side / 4096.0).floor() * 2.0;
                result.actor_offset.1 += (8.0 + (cosine(angle) * -8.0 / 4096.0).floor()) * 2.0;
            }
            9 if age >= 1 => {
                let pose = age - 1;
                let sign = if attacker_is_player { 1 } else { -1 };
                let outward = increment(-32, 3) * sign;
                let peak = (outward * 3) >> 12;
                let x = if pose < 3 {
                    (outward * (pose + 1)) >> 12
                } else if pose >= 16 {
                    (peak * 4096 + increment(-peak, 2) * 2.min(pose - 15)) >> 12
                } else {
                    peak
                };
                let angle = if pose < 4 {
                    0
                } else if pose < 12 {
                    455 * sign * (pose - 3)
                } else if pose < 52 {
                    3640 * sign
                } else {
                    3640 * sign - 910 * sign * 4.min(pose - 51)
                };
                result.actor_offset.0 += (x * 2) as f64;
                result.actor_rotation = angle as f64 * 360.0 / 65536.0;
                result.actor_pivot = ((-80 * sign) as f64, 80.0);
            }
            10 if args.len() >= 3 && arg(0) > 0 && arg(1) > 0 => {
                let count = arg(0) * arg(1);
                if (1..=count).contains(&age) {
                    let angle = ((65535 / arg(1)) * age) & 65535;
                    let amplitude = if arg(2) & (2 | 4) != 0 { -32.0 } else { 32.0 };
                    let x = (sine(angle) * amplitude / 4096.0).floor();
                    let y = 8.0 + (cosine(angle) * -8.0 / 4096.0).floor();
                    add_offset(x * 2.0, y * 2.0, arg(2), &mut result);
                } else if age > count {
                    if arg(2) & 2 != 0 {
                        result.actor_rotation = 0.0;
                    }
                    if arg(2) & 8 != 0 {
                        result.target_rotation = 0.0;
                    }
                }
            }
            11 if (1..=12).contains(&age) => {
                result.target_offset.0 += [4.0, 0.0, -4.0, 0.0][((age - 1) % 4) as usize];
            }
            // Native 22 hides the picture while its shrinking copies play.
            22 if (1..70).contains(&age) => result.actor_opacity = 0.0,
            // Hyper Voice hides the picture behind its OBJ window until callback 154.
            55 if age >= 0 => {
                result.actor_opacity = if age < 154 { 0.0 } else { 1.0 };
            }
            // The picture and its copies both show each callback's position one frame late.
            59 => {
                if let Some(offsets) = super::clone_tasks::tail_glow((age - 1).min(21)) {
                    result.actor_offset.0 += offsets[0];
                }
            }
            43 if (1..10).contains(&age) => {
                // The 3D Pokepic shows each callback's squash one frame later.
                let age = age - 1;
                let outward = age < 5;
                let (count, steps) = if outward {
                    (4, 4.min(age + 1))
                } else {
                    (3, 3.min(age - 4))
                };
                let (from_x, to_x, from_y, to_y) = if outward {
                    (256, 179, 256, 768)
                } else {
                    (179, 256, 768, 256)
                };
                let x_fixed = from_x * 4096 + increment(to_x - from_x, count) * steps;
                let y_fixed = from_y * 4096 + increment(to_y - from_y, count) * steps;
                let distance = if target_is_actor {
                    foot_distance.0
                } else {
                    foot_distance.1
                }
                .unwrap_or(40.0);
                let scale = (
                    (x_fixed >> 12) as f64 / 256.0,
                    (y_fixed >> 12) as f64 / 256.0,
                );
                let correction = (((2.0 * distance * (1.0 - y_fixed as f64 / 4096.0 / 256.0) + 0.5)
                    .floor() as i64)
                    / 2) as f64;
                let shake = if age < 8 {
                    [4.0, 0.0, -4.0, 0.0][(age % 4) as usize]
                } else {
                    0.0
                };
                let (picture_scale, offset, feet) = if target_is_actor {
                    (
                        &mut result.actor_scale,
                        &mut result.actor_offset,
                        &mut actor_feet,
                    )
                } else {
                    (
                        &mut result.target_scale,
                        &mut result.target_offset,
                        &mut target_feet,
                    )
                };
                *picture_scale = scale;
                offset.0 += shake;
                offset.1 += correction * 2.0;
                *feet = false;
            }
            30 => {
                // EBB0: a 64-update actor loop, a two-update shove of both, then eight-update returns.
                let pose = age - 1;
                if (1..=64).contains(&pose) {
                    let angle = (1023 * pose) & 65535;
                    let x = ((sine(angle) * 131072.0 * side + 2048.0) / 4096.0 / 4096.0).floor();
                    let y = ((cosine(angle) * -32768.0 + 2048.0) / 4096.0 / 4096.0).floor();
                    result.actor_offset = (x * 2.0, (y + 8.0) * 2.0);
                } else if (65..79).contains(&pose) {
                    let x = if pose < 71 {
                        (2.min(pose - 64) * 16) as f64
                    } else {
                        (32 - (pose - 70) * 4) as f64
                    };
                    result.actor_offset.0 += x * side * 2.0;
                }
                if (68..88).contains(&pose) {
                    let x = if pose < 80 {
                        (2.min(pose - 67) * 16) as f64
                    } else {
                        (32 - (pose - 79) * 4) as f64
                    };
                    result.target_offset.0 += x * side * 2.0;
                }
            }
            23 => {
                // The player's picture comes back one frame later than the foe's (move 185 tick 99).
                let end = if attacker_is_player { 83 } else { 82 };
                result.actor_opacity = if (1..end).contains(&age) { 0.0 } else { 1.0 };
            }
            18 => {
                // CEC0/CCBC: a black fade of the target with a shake one DS pixel off-centre toward the attacker.
                let lean = side * 2.0;
                if (1..=33).contains(&age) {
                    result.target_offset.0 += if age <= 16 {
                        [8.0, lean, -8.0, -lean][((age - 1) % 4) as usize]
                    } else {
                        -lean
                    };
                }
                let amount = if age <= 16 { age } else { (33 - age).max(0) };
                result.target_tint = Some(Tint {
                    rgb555: 0,
                    amount: amount.min(16) as f64 / 16.0,
                });
            }
            13 if (1..=32).contains(&age) => {
                let expanding = (age - 1) / 8 % 2 == 0;
                let step = 6.min((age - 1) % 8);
                // Setup starts the palette fade but leaves the previous scale in place.
                let fixed = if expanding || step == 0 {
                    (256 * 4096 + increment(38, 6) * if expanding { step } else { 6 }) >> 12
                } else {
                    (294 * 4096 + increment(-38, 6) * step) >> 12
                };
                let scale = fixed as f64 / 256.0;
                result.actor_scale = (scale, scale);
                actor_feet = false;
                result.actor_tint = Some(Tint {
                    rgb555: 32767,
                    amount: (if expanding { step } else { 6 - step }) as f64 / 16.0,
                });
            }
            14 if (1..=30).contains(&age) => {
                let phase = ((age - 1) / 10) as usize;
                let step = 8.min((age - 1) % 10);
                let values = [
                    [256, 384, 256, 128],
                    [384, 128, 128, 384],
                    [128, 256, 384, 256],
                ][phase];
                let scale = |from: i64, to: i64| {
                    ((from * 4096 + increment(to - from, 8) * step) >> 12) as f64 / 256.0
                };
                result.actor_scale = (scale(values[0], values[1]), scale(values[2], values[3]));
            }
            15 => teleport(
                age,
                attacker_is_player,
                foot_distance.0,
                &mut result,
                &mut actor_feet,
            ),
            16 if (1..44).contains(&age) => {
                // The constructor tick leaves both palettes untouched.
                let fade = age - 1;
                let (black, white) = if fade < 17 {
                    (fade.min(16), (fade * 4).min(16))
                } else if fade < 24 {
                    (16, 16)
                } else {
                    ((16 - (fade - 24)).max(0), (16 - (fade - 24) * 4).max(0))
                };
                result.actor_tint = Some(Tint {
                    rgb555: 0,
                    amount: black as f64 / 16.0,
                });
                result.background_tint = Some(Tint {
                    rgb555: 32767,
                    amount: white as f64 / 16.0,
                });
            }
            60 if args.len() >= 3
                && arg(1) > 0
                && arg(2) > 0
                && age > 0
                && age <= arg(1) * arg(2) =>
            {
                let angle = ((65535 / arg(2)) * age) & 65535;
                let x = (sine(angle) * 16.0 / 4096.0).floor();
                let y = 8.0 + (-cosine(angle) * 4.0 / 4096.0).floor();
                add_offset(x * 2.0, y * 2.0, arg(0), &mut result);
            }
            24 => {
                let shake_x = |phase: i64| {
                    if !(0..168).contains(&phase) || phase % 21 >= 20 {
                        return 0.0;
                    }
                    let amplitude = [12, 10, 8, 6, 4, 2, 1, 0][(phase / 21) as usize];
                    (amplitude * [1, 0, -1, 0][((phase % 21) % 4) as usize] * 2) as f64
                };
                // The BG scroll register shows one tick before the Pokepic pose.
                result.background_offset.0 = shake_x(age - 10);
                let picture = shake_x(age - 11);
                result.actor_offset.0 += picture;
                result.target_offset.0 += picture;
                let phase = (age - 10).max(0);
                let amount = if age < 11 {
                    10.min((age / 2) * 2)
                } else if phase < 168 && (1..=2).contains(&(phase % 21)) {
                    10
                } else {
                    0
                };
                if amount > 0 {
                    result.background_tint = Some(Tint {
                        rgb555: if (phase / 21) % 2 == 0 { 0 } else { 32767 },
                        amount: amount as f64 / 16.0,
                    });
                }
            }
            25 if age >= 1 => {
                let pose = age - 1;
                let cycle = 3.min(pose / 8);
                let local = (pose % 8) as usize;
                let sign = side * if cycle % 2 == 0 { 1.0 } else { -1.0 };
                let (angle, bob) = if pose < 32 {
                    (
                        [910.0, 1820.0, 2730.0, 2730.0, 1820.0, 910.0, 0.0, 0.0][local]
                            * sign
                            * 360.0
                            / 65536.0,
                        [0.0, 1.0, 2.0, 2.0, 1.0, 0.0, 0.0, 0.0][local] * 2.0,
                    )
                } else {
                    (0.0, 0.0)
                };
                let pivot = (-sign * 32.0, 100.0);
                if arg(0) == 0 {
                    result.actor_rotation = angle;
                    result.actor_pivot = pivot;
                    result.actor_offset.1 += bob;
                } else {
                    result.target_rotation = angle;
                    result.target_pivot = pivot;
                    result.target_offset.1 += bob;
                }
            }
            27 => {
                result.actor_pivot.1 = 200.0;
                if arg(0) == 0 {
                    let angles = flail_angles();
                    let angle = angles[(age as usize).min(angles.len() - 1)];
                    result.actor_rotation = angle as f64 * 360.0 / 65536.0;
                } else if args.len() >= 5 {
                    let pose = age - 1;
                    let interval = arg(3).max(1);
                    let actions = arg(4).max(0) * 4;
                    let last = if actions > 0 {
                        1 + (actions - 1) * interval
                    } else {
                        0
                    };
                    let (mut x, mut y) = (0, 0);
                    for tick in 1..=pose.min(last) {
                        let sign = [1, 0, -1, 0][(((tick - 1) / interval) % 4) as usize];
                        x += arg(1) * sign;
                        y += arg(2) * sign;
                    }
                    result.target_offset.0 += (x * 2) as f64;
                    result.target_offset.1 += (y * 2) as f64;
                }
            }
            28 => {
                // ponytail: the animation packet's Magnitude power is not passed here, so the shake uses
                // rank 0 like macOS without it; pass the power when Magnitude's size matters.
                let rank = 0;
                if (2..=41).contains(&age) {
                    // The initial callback configures the shake without moving either plane.
                    let x = ((rank + 2) * [1, 0, -1, 0][((age - 2) % 4) as usize] * 2) as f64;
                    result.actor_offset.0 += x;
                    result.target_offset.0 += x;
                }
                if (1..=40).contains(&age) {
                    // The BG scroll reaches the display one frame before the Pokepic quads.
                    let sign = [1, 0, -1, 0][((age - 1) % 4) as usize];
                    result.background_offset =
                        (((rank + 2) * sign * 2) as f64, (rank * sign * 2) as f64);
                }
            }
            29 if (1..=32).contains(&age) => {
                let pose = age - 1;
                let (phase, local) = (pose / 8, pose % 8);
                let (from, to) = if phase % 2 == 0 { (0, 32) } else { (32, 0) };
                let pixel = if local == 0 {
                    if phase % 2 == 0 { 0 } else { 31 }
                } else {
                    (from * 4096 + increment(to - from, 6) * 6.min(local)) >> 12
                };
                result.actor_offset.1 += (pixel * 2) as f64;
            }
            50 if args.len() >= 2 => {
                let Some(length) = duration(50, args) else {
                    continue;
                };
                if age >= length {
                    result.actor_opacity = 1.0;
                } else {
                    let toggles = (arg(0).max(0) * 2).min(age / (arg(1).max(0) + 1));
                    if toggles % 2 != 0 {
                        result.actor_opacity = 1.0 - result.actor_opacity;
                    }
                }
            }
            // Acid Armor hides the actor while its BG2 copy melts.
            12 if age < 67 => result.actor_opacity = 0.0,
            // Roar and Whirlwind: the selected picture slides off its side of the screen.
            61 if args.len() >= 2 => {
                let before = frame_before(task_index, task.frame);
                let actor_selected = arg(0) & 2 != 0;
                let player = actor_selected == attacker_is_player;
                // The raw picture points' x: 128 for the player's, 384 for the opponent's.
                let origin = if player { 128.0 } else { 384.0 };
                let prior = if actor_selected {
                    before.actor_offset.0
                } else {
                    before.target_offset.0
                };
                let x = super::picture_tasks::slide_out(
                    args,
                    age,
                    ((origin + prior) / 2.0) as i64,
                    player,
                );
                if actor_selected {
                    result.actor_offset.0 = (x * 2) as f64 - origin;
                } else if arg(0) & 8 != 0 {
                    result.target_offset.0 = (x * 2) as f64 - origin;
                }
            }
            // Baton Pass: the picture leaves or re-enters from where the earlier tasks left it.
            77 if args.len() >= 3 => {
                let Some(duration) = super::picture_tasks::baton_pass_duration(args) else {
                    continue;
                };
                // Missing singles partner selectors resolve to battler 0: 4 and 16 select the player's picture.
                let actor_selected =
                    arg(1) == 2 || ((arg(1) == 4 || arg(1) == 16) && attacker_is_player);
                let effective_actor = actor_selected || (arg(1) == 8 && target_is_actor);
                let player = effective_actor == attacker_is_player;
                let before = frame_before(task_index, task.frame);
                let prior = if effective_actor {
                    before.actor_offset.0
                } else {
                    before.target_offset.0
                };
                let current = ((if player { 128.0 } else { 384.0 } + prior) / 2.0) as i64;
                if let Some(dx) = super::picture_tasks::baton_pass(
                    args,
                    age.min(duration - 1),
                    player,
                    Some(current),
                ) {
                    if actor_selected {
                        result.actor_offset.0 += dx;
                    } else {
                        result.target_offset.0 += dx;
                    }
                }
            }
            // Snatch: three passes across the screen, the middle one a row higher or lower.
            71 => {
                if let Some((dx, dy)) = super::picture_tasks::snatch_duration(args).and_then(|d| {
                    super::picture_tasks::snatch(
                        age.min(d - 1),
                        attacker_is_player,
                        target_is_actor,
                        None,
                    )
                }) {
                    result.actor_offset.0 += dx;
                    result.actor_offset.1 += dy;
                }
            }
            51 if args.len() >= 3 => {
                let count = (arg(0) & 65535).max(1);
                // The first move shows a frame after creation.
                let step = count.min((age - 1).max(0));
                let actor_selected = arg(2) & 2 != 0;
                let sign = if actor_selected == attacker_is_player {
                    1
                } else {
                    -1
                };
                let delta = (arg(1) as i16) as i64 * sign;
                let pixel = (increment(delta, count) * step) >> 12;
                add_offset((pixel * 2) as f64, 0.0, arg(2), &mut result);
            }
            40 if args.len() >= 2 => {
                let opacity = if arg(1) != 0 { 0.0 } else { 1.0 };
                if arg(0) & 2 != 0 {
                    result.actor_opacity = opacity;
                }
                if arg(0) & 8 != 0 {
                    result.target_opacity = opacity;
                }
            }
            42 => {
                // A constructor on the tick an earlier 42 of the same pictures publishes its last step waits.
                let chained = tasks[..task_index].iter().any(|o| {
                    !o.sprite
                        && o.id == 42
                        && o.arguments.first() == args.first()
                        && affine(&o.arguments)
                            .is_some_and(|a| o.frame + a.len() as i64 - 1 == frame)
                });
                if age == 0 && chained {
                    continue;
                }
                let Some(sample) = affine(args).and_then(|a| a.get(age as usize).copied()) else {
                    continue;
                };
                let selector = arg(0);
                for (bit, actor) in [(2, true), (8, false)] {
                    if selector & bit == 0 {
                        continue;
                    }
                    let (scale, offset, feet, shadow) = if actor {
                        (
                            &mut result.actor_scale,
                            &mut result.actor_offset,
                            &mut actor_feet,
                            shadow_height.0,
                        )
                    } else {
                        (
                            &mut result.target_scale,
                            &mut result.target_offset,
                            &mut target_feet,
                            shadow_height.1,
                        )
                    };
                    *scale = sample.scale;
                    *feet = sample.anchors_feet;
                    if let Some(s) = sample.foot_anchor_scale {
                        // Task 42 anchors to the native shadow height plus 16.
                        offset.1 += foot_correction((24 - shadow) as f64, s) * 2.0;
                        *feet = false;
                    }
                }
            }
            62 if !args.is_empty() => {
                if arg(0) & 2 != 0 {
                    result.actor_offset = (0.0, 0.0);
                }
                if arg(0) & 8 != 0 {
                    result.target_offset = (0.0, 0.0);
                }
            }
            52 | 57 => {
                let Some(m) = LinearMove::new(task, attacker_is_player, target_is_actor) else {
                    continue;
                };
                for &actor_picture in &m.pictures {
                    let Some((index, (x, y))) = LinearMove::position(
                        tasks,
                        tasks.len(),
                        actor_picture,
                        frame,
                        attacker_is_player,
                        target_is_actor,
                    ) else {
                        continue;
                    };
                    if index != task_index {
                        continue;
                    }
                    let o = if actor_picture {
                        &mut result.actor_offset
                    } else {
                        &mut result.target_offset
                    };
                    o.0 += x as f64 * 2.0;
                    o.1 += y as f64 * 2.0;
                }
            }
            36 if args.len() >= 5 => {
                let interval = arg(2).max(1);
                let actions = arg(3).max(0) * 4;
                let last = if actions > 0 {
                    1 + (actions - 1) * interval
                } else {
                    0
                };
                let last_of = |o: &TaskEvent| {
                    let actions = o.arguments[3].max(0) * 4;
                    if actions > 0 {
                        1 + (actions - 1) * o.arguments[2].max(1)
                    } else {
                        0
                    }
                };
                // A later shake of the same pictures replaces this one while it writes.
                let overwritten = tasks.iter().any(|o| {
                    !o.sprite
                        && o.id == 36
                        && o.frame > task.frame
                        && o.arguments.len() >= 5
                        && o.arguments[4] == arg(4)
                        && frame - o.frame >= 2
                        && frame - o.frame <= last_of(o) + 1
                });
                let sign = |age: i64, interval: i64| {
                    [1.0, 0.0, -1.0, 0.0][(((age - 2) / interval) % 4) as usize]
                };
                if arg(4) & 256 != 0 && age >= 2 && age <= last + 1 && !overwritten {
                    let s = sign(age, interval);
                    add_offset(
                        arg(0) as f64 * s * 2.0,
                        arg(1) as f64 * s * 2.0,
                        arg(4),
                        &mut result,
                    );
                }
                // An earlier shake still displaced at this one's constructor stays in its base.
                if arg(4) & 256 != 0 && age >= 2 && !overwritten {
                    for o in tasks.iter().filter(|o| {
                        !o.sprite
                            && o.id == 36
                            && o.frame < task.frame
                            && o.arguments.len() >= 5
                            && o.arguments[4] == arg(4)
                    }) {
                        let o_interval = o.arguments[2].max(1);
                        let o_last = last_of(o);
                        let o_age = task.frame - 1 - o.frame;
                        if o_age < 2
                            || o_age > o_last + 1
                            || !(o.frame + o_last <= task.frame + last || age <= last + 1)
                        {
                            continue;
                        }
                        let s = sign(o_age, o_interval);
                        add_offset(
                            o.arguments[0] as f64 * s * 2.0,
                            o.arguments[1] as f64 * s * 2.0,
                            arg(4),
                            &mut result,
                        );
                    }
                }
                if arg(4) & 1024 != 0 && age >= 1 && age <= last {
                    let s = [1.0, 0.0, -1.0, 0.0][(((age - 1) / interval) % 4) as usize];
                    result.background_offset.0 += arg(0) as f64 * s * 2.0;
                }
            }
            33 => {
                if let Some((mask, rgb555, amount)) = sample33(args, age)
                    && mask & 1 != 0
                {
                    result.background_tint = Some(Tint {
                        rgb555,
                        amount: amount as f64 / 16.0,
                    });
                }
            }
            74 if !args.is_empty() => result.background_grayscale = arg(0) != 0,
            68 if args.len() >= 4 => {
                let interval = arg(2).max(1);
                let repeats = if args.len() > 4 { arg(4).max(0) + 1 } else { 1 };
                let cycle = 4 * interval * arg(3).max(0) + 1;
                if age >= cycle * repeats {
                    continue;
                }
                let local = age % cycle;
                // Zero steps write nothing and hold the prior offset; the final step resets.
                let sign = if local < cycle - 1 {
                    [1.0, 1.0, -1.0, -1.0][((local / interval) % 4) as usize]
                } else {
                    0.0
                };
                let bg2 = |a: &[i64]| a.len() > 5 && a[5] != 0;
                // Among overlapping shakes of one layer the most recent write stays on screen (move 317).
                let last_write = |o: &TaskEvent| -> Option<i64> {
                    let a = &o.arguments;
                    if o.sprite
                        || o.id != 68
                        || a.len() < 4
                        || o.frame > frame
                        || bg2(a) != bg2(args)
                    {
                        return None;
                    }
                    let interval = a[2].max(1);
                    let cycle = 4 * interval * a[3].max(0) + 1;
                    let total = cycle * if a.len() > 4 { a[4].max(0) + 1 } else { 1 };
                    let age = frame - o.frame;
                    if age >= total {
                        return Some(o.frame + total - 1);
                    }
                    let local = age % cycle;
                    Some(if local < cycle - 1 && (local / interval) % 2 == 1 {
                        frame - local % interval - 1
                    } else {
                        frame
                    })
                };
                let written = last_write(task).unwrap_or(frame);
                let overwritten = tasks.iter().enumerate().any(|(index, o)| {
                    index != task_index
                        && last_write(o)
                            .is_some_and(|w| w > written || (w == written && index > task_index))
                });
                // ponytail: BG2 shakes (argument 5) move a layer this screen does not draw.
                if !overwritten && !bg2(args) {
                    result.background_offset =
                        (arg(0) as f64 * sign * 2.0, arg(1) as f64 * sign * 2.0);
                }
            }
            34 if args.len() >= 5 => {
                let tint_age = age - 1;
                if tint_age < 0 {
                    continue;
                }
                let delay = arg(1).max(0) + 1;
                let repeats = arg(2).max(1);
                let peak = arg(4).clamp(0, 16);
                let hold = if args.len() > 5 { arg(5).max(0) } else { 0 };
                let cycle = peak * delay * 2 + 4;
                if tint_age >= cycle * repeats + hold {
                    continue;
                }
                // The hold counter is consumed once; later cycles have none.
                let first = cycle + hold;
                let (local, local_hold) = if tint_age < first {
                    (tint_age, hold)
                } else {
                    ((tint_age - first) % cycle, 0)
                };
                let reverse = peak * delay + local_hold + 2;
                let amount = if local < reverse {
                    peak.min(local / delay)
                } else {
                    (peak - (local - reverse) / delay).max(0)
                };
                let tint = Some(Tint {
                    rgb555: arg(3),
                    amount: amount as f64 / 16.0,
                });
                match arg(0) {
                    2 => result.actor_tint = tint,
                    8 => result.target_tint = tint,
                    0x802 | 0x804 | 0x808 | 0x810 => {
                        let selects_player = arg(0) != 0x808;
                        if selects_player == attacker_is_player {
                            result.actor_tint = tint;
                        } else if target_is_actor {
                            non_target_tint = tint;
                        } else {
                            result.target_tint = tint;
                        }
                    }
                    _ => {}
                }
            }
            _ => {}
        }
    }
    if actor_feet && result.actor_scale.1 != 1.0 {
        result.actor_offset.1 +=
            foot_correction(foot_distance.0.unwrap_or(40.0), result.actor_scale.1) * 2.0;
    }
    if target_feet && result.target_scale.1 != 1.0 {
        result.target_offset.1 +=
            foot_correction(foot_distance.1.unwrap_or(40.0), result.target_scale.1) * 2.0;
    }
    if target_is_actor {
        result.actor_offset.0 += result.target_offset.0;
        result.actor_offset.1 += result.target_offset.1;
        result.target_offset = (0.0, 0.0);
        result.actor_scale.0 *= result.target_scale.0;
        result.actor_scale.1 *= result.target_scale.1;
        result.target_scale = (1.0, 1.0);
        result.actor_opacity *= result.target_opacity;
        result.target_opacity = 1.0;
        result.actor_tint = result.target_tint.or(result.actor_tint);
        result.target_tint = None;
        result.actor_rotation += result.target_rotation;
        result.target_rotation = 0.0;
        if result.target_pivot != (0.0, 0.0) {
            result.actor_pivot = result.target_pivot;
            result.target_pivot = (0.0, 0.0);
        }
    }
    if non_target_tint.is_some() {
        result.target_tint = non_target_tint;
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `HGSSMoveAffineTasksTests.splashReplaysThreeSourceSquashStretchCycles`.
    #[test]
    fn splash_replays_three_squash_stretch_cycles() {
        assert_eq!(duration(19, &[]), Some(66));
        let first = timeline_sample(19, &[], 0).unwrap();
        let squash = timeline_sample(19, &[], 6).unwrap();
        let stretch = timeline_sample(19, &[], 13).unwrap();
        assert_eq!(first.scale, (1.0, 1.0));
        assert!(squash.scale.0 > 1.0 && squash.scale.1 < 1.0);
        // fx12 truncation, not a rounded 16.
        assert_eq!(squash.offset.1, 15.0);
        assert!(stretch.scale.1 > 1.0);
        assert_eq!(timeline_sample(19, &[], 28).unwrap().scale, squash.scale);
        assert_eq!(timeline_sample(19, &[], 50).unwrap().scale, squash.scale);
        assert_eq!(timeline_sample(19, &[], 66).unwrap().scale, first.scale);
        assert_eq!(timeline_sample(19, &[], 67), None);
    }

    /// `stockpileBodyPreservesSourceShakeAndResetsAffineScale` (the sample half).
    #[test]
    fn stockpile_keeps_its_shake_and_resets_the_scale() {
        let args = [70, 120, 10, 5, 15];
        assert_eq!(duration(53, &args), Some(35));
        assert_eq!(
            timeline_sample(53, &args, 10).unwrap().scale.0,
            179.0 / 256.0
        );
        assert_eq!(timeline_sample(53, &args, 34).unwrap().scale.0, 1.0);
        assert_eq!(timeline_sample(53, &args, 50).unwrap().offset.0, 2.0);
    }

    /// `HGSSMoveLungeTracksTests`.
    #[test]
    fn lunges_shake_move_wait_and_restore() {
        let pose = |id, age, player| lunge(id, age, player).unwrap();
        assert_eq!(pose(47, 1, true).1, (0.0, 0.0));
        assert_eq!(pose(47, 2, true).1, (8.0, 0.0));
        assert_eq!(pose(47, 4, true).1, (-8.0, 0.0));
        assert_eq!(pose(47, 18, true).1, (0.0, 0.0));
        assert_eq!(pose(47, 19, true).1, (20.0, -4.0));
        assert_eq!(pose(47, 22, true).1, (80.0, -14.0));
        assert_eq!(pose(47, 32, true).1, (80.0, -14.0));
        assert_eq!(pose(47, 36, true).1, (0.0, 0.0));
        assert_eq!(duration(47, &[]), Some(38));
        let enemy = pose(48, 5, true);
        assert!(!enemy.0);
        assert_eq!(enemy.1, (80.0, -32.0));
        assert_eq!(pose(48, 5, false).1, (-80.0, 32.0));
        assert_eq!(pose(48, 1, true).1, (0.0, 0.0));
        for (age, x) in [(7, 88.0), (8, 88.0), (9, 80.0), (10, 80.0), (27, 0.0)] {
            assert_eq!(pose(48, age, true).1.0, x, "age {age}");
        }
        assert_eq!(lunge(48, 29, true), None);
    }
}
