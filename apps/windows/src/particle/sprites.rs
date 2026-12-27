//! macOS `HGSSMoveSpriteEffects` (the NARC 22–25 move sprite catalog) and `HGSSMoveSpriteTracks` (the overlay 07
//! sprite task choreography). Positions are points (2 × DS pixels).

use super::script::{TaskEvent, increment};
use super::{cosine, sine};
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::OnceLock;

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Cell {
    pub image: String,
    pub origin_x: i64,
    pub origin_y: i64,
    pub width: i64,
    pub height: i64,
    pub duration: i64,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Sequence {
    pub play_mode: i64,
    pub loop_start: usize,
    pub frames: Vec<Cell>,
}

impl Sequence {
    fn duration(&self) -> i64 {
        self.frames.iter().map(|f| f.duration).sum()
    }
}

#[derive(Debug, Deserialize)]
pub struct Resource {
    pub sequences: Vec<Sequence>,
}

impl Resource {
    pub fn duration(&self, sequence: usize) -> i64 {
        self.sequences.get(sequence).map_or(0, Sequence::duration)
    }

    /// The NANR cell shown `tick` ticks into `sequence`; loops (play mode 2) from `loop_start`.
    pub fn frame(&self, tick: i64, sequence: usize) -> Option<&Cell> {
        let animation = self.sequences.get(sequence)?;
        let total = animation.duration();
        if animation.frames.is_empty() || total <= 0 {
            return None;
        }
        let mut elapsed = tick.max(0);
        if animation.play_mode == 2 {
            let prefix: i64 = animation.frames[..animation.loop_start.min(animation.frames.len())]
                .iter()
                .map(|f| f.duration)
                .sum();
            let looping = total - prefix;
            if elapsed >= prefix && looping > 0 {
                elapsed = prefix + (elapsed - prefix) % looping;
            }
        } else {
            elapsed = elapsed.min(total - 1);
        }
        for frame in &animation.frames {
            if elapsed < frame.duration {
                return Some(frame);
            }
            elapsed -= frame.duration;
        }
        animation.frames.last()
    }
}

#[derive(Debug, Deserialize)]
pub struct Catalog {
    version: i64,
    resources: HashMap<String, Resource>,
}

impl Catalog {
    /// `HGSSMoveSprites/HGSSMoveSpriteEffects.json`; `None` when missing or of another version.
    pub fn read(folder: &std::path::Path) -> Option<Catalog> {
        let catalog: Catalog = serde_json::from_slice(
            &crate::assets::read(folder.join("HGSSMoveSpriteEffects.json")).ok()?,
        )
        .ok()?;
        (catalog.version == 1).then_some(catalog)
    }

    pub fn resource(&self, ids: &[i64]) -> Option<&Resource> {
        if ids.len() < 4 {
            return None;
        }
        let key = ids[..4]
            .iter()
            .map(i64::to_string)
            .collect::<Vec<_>>()
            .join("-");
        self.resources.get(&key)
    }

    /// The task's length for the script's waits (`spriteDuration`).
    pub fn task_duration(&self, task: &TaskEvent) -> Option<i64> {
        let resource = self.resource(&task.sprite_resources)?;
        duration(task, resource.duration(0), &|s| resource.duration(s), 0)
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Sample {
    pub position: (f64, f64),
    pub sequence: usize,
    pub tick: i64,
    pub scale: (f64, f64),
    /// Degrees about `position + pivot`.
    pub rotation: f64,
    pub opacity: f64,
    pub pivot: (f64, f64),
    pub behind_actor: bool,
    pub tint: Option<(i64, f64)>,
    /// BLDALPHA EVA/EVB; `None` draws the sprite opaque at `opacity`.
    pub blend: Option<(i64, i64)>,
}

impl Sample {
    fn at(position: (f64, f64)) -> Sample {
        Sample {
            position,
            sequence: 0,
            tick: 0,
            scale: (1.0, 1.0),
            rotation: 0.0,
            opacity: 1.0,
            pivot: (0.0, 0.0),
            behind_actor: false,
            tint: None,
            blend: None,
        }
    }
}

/// `HGSSMoveSpriteTracks.duration`. `animation` is sequence 0's NANR length; `sequence` gives any sequence's.
pub fn duration(
    task: &TaskEvent,
    animation: i64,
    sequence: &dyn Fn(usize) -> i64,
    seed: u32,
) -> Option<i64> {
    if !task.sprite {
        return None;
    }
    let args = &task.arguments;
    Some(match task.id {
        -2 | -1 => 0,
        1 => 117,
        2 => kinesis_frames((0.0, 0.0), true, animation).len() as i64,
        3 => 120,
        4 => 49,
        5 => 59,
        6 => 41,
        7 => 44,
        8 => FORESIGHT,
        9 => 83,
        13 => baton_opening(sequence(0)) + sequence(1).max(1) + 20,
        15 => 53,
        10 => 24,
        11 => mean_look_fade_out(animation) + 12,
        12 => {
            let frames = ((animation - 55 + 1) / 2).max(0);
            6 * (frames.max(9) + 1) + 22 + frames + 2
        }
        17 if args.len() >= 4 => args[2].max(1),
        18 => fake_out_fade_out(animation) + 11,
        19 => 61,
        20 => 57,
        21 => assist_frames(seed).len() as i64,
        22 => 40,
        23 => 124,
        24 => 156,
        26 => swallow_frames().len() as i64,
        25 => animation.max(1) + 1,
        _ => return None,
    })
}

/// `HGSSMoveSpriteTracks.capturedIngrainSeed`: the LCG state both move 275 captures hold.
pub const INGRAIN_SEED: u32 = 0x02B3_2A14;

/// `HGSSMoveSpriteTracks.samples`: the task's sprites on `frame`. `siblings` are the script's tasks.
/// `HGSSMoveAssetNativeTasks.frames`: native task 49's visible slot and its pose at `age`.
pub fn water_column(age: i64, attacker_is_player: bool) -> Option<(i64, Sample)> {
    if !(0..31).contains(&age) {
        return None;
    }
    let base = if attacker_is_player {
        (152.0, 240.0)
    } else {
        (288.0, 128.0)
    };
    let accumulator =
        |from: i64, to: i64, steps: i64| from * 4096 + increment(to - from, 12) * steps;
    let (mut x, mut y_acc, mut alpha) = (256, 5 * 256 / 100 * 4096, (1, 30));
    if age >= 1 {
        let steps = age.min(12);
        x = accumulator(256, 60 * 256 / 100, steps) >> 12;
        y_acc = accumulator(5 * 256 / 100, 150 * 256 / 100, steps);
        // The blend register leads the OBJ affine by one callback.
        let a = (age + 1).min(12);
        alpha = (a, 31 - a);
    }
    if age >= 18 {
        let steps = (age - 17).min(12);
        x = accumulator(60 * 256 / 100, 150 * 256 / 100, steps) >> 12;
        y_acc = accumulator(150 * 256 / 100, 10 * 256 / 100, steps);
    }
    if age >= 17 {
        let steps = (age - 16).min(12);
        alpha = ((12 - steps).max(0), (19 + steps).min(31));
    }
    let y = y_acc >> 12;
    // ov07_02222674's foot correction (distance 24) from the fx accumulator, half-pixel rounded.
    let correction = ((48.0 * (1.0 - y_acc as f64 / 4096.0 / 256.0) + 0.5).floor() as i64) / 2;
    Some((
        if attacker_is_player { 0 } else { 1 },
        Sample {
            sequence: if attacker_is_player { 0 } else { 1 },
            tick: (age + 1).min(31),
            scale: (x as f64 / 256.0, y as f64 / 256.0),
            behind_actor: attacker_is_player,
            blend: Some(alpha),
            ..Sample::at((base.0, base.1 + (correction * 2) as f64))
        },
    ))
}

#[allow(clippy::too_many_arguments)]
pub fn samples(
    task: &TaskEvent,
    frame: i64,
    actor: (f64, f64),
    target: (f64, f64),
    attacker_is_player: bool,
    animation: i64,
    sequence: &dyn Fn(usize) -> i64,
    seed: u32,
    siblings: &[TaskEvent],
) -> Vec<Sample> {
    let age = frame - task.frame;
    let args = &task.arguments;
    let arg = |i: usize| args.get(i).copied().unwrap_or(0);
    // Every icicle callback redraws all icicles, so a newer one shows once more at its previous pose while an
    // older icicle task still runs (move 333).
    let older_icicle_draws = task.id == 17
        && siblings.iter().any(|o| {
            o.sprite && o.id == 17 && o.frame < task.frame && o.arguments.len() >= 4 && {
                let a = frame - o.frame;
                a >= 0 && a <= o.arguments[2].max(1) - 2
            }
        });
    let earliest = if older_icicle_draws { -1 } else { 0 };
    if !task.sprite || age < earliest || task.stop_frame.is_some_and(|s| frame >= s) {
        return Vec::new();
    }
    if task.id == -1 {
        // Native task 49 moves the slot once it starts.
        if let Some(native) = siblings
            .iter()
            .rfind(|t| !t.sprite && t.id == 49 && t.frame >= task.frame && t.frame <= frame)
        {
            return water_column(frame - native.frame, attacker_is_player)
                .filter(|(slot, ..)| *slot == task.sprite_slot)
                .map(|(_, sample)| sample)
                .into_iter()
                .collect();
        }
        return vec![Sample {
            tick: age,
            ..Sample::at(target)
        }];
    }
    let Some(lifetime) = duration(task, animation, sequence, seed) else {
        return Vec::new();
    };
    if age >= lifetime {
        return Vec::new();
    }
    let side = if attacker_is_player { 1.0 } else { -1.0 };
    let fx = |from: i64, to: i64, count: i64, step: i64| {
        (from * 4096 + increment(to - from, count) * step) >> 12
    };
    match task.id {
        1 => {
            let (starts, periods) = ([8, 13, 18], [2, 1, 3]);
            let counter = age + 1;
            let scale = fx(256, 153, 10, (age - 45).clamp(0, 10)) as f64 / 256.0;
            let alpha = if age < 100 {
                15.0 / 16.0
            } else {
                ((114 - age) as f64 / 16.0).max(0.0)
            };
            let a = (alpha * 16.0) as i64;
            (0..3)
                .filter(|&i| {
                    age >= 44
                        || (counter >= starts[i]
                            && ((counter - starts[i] + 1) / periods[i]) % 2 == 1)
                })
                .map(|i| Sample {
                    tick: age,
                    scale: (scale, 1.0),
                    opacity: alpha,
                    blend: Some((a, 15 - a)),
                    ..Sample::at((target.0, target.1 + (32 - 4 * i as i64) as f64 * 2.0))
                })
                .collect()
        }
        2 => kinesis_frames(actor, attacker_is_player, animation)
            .into_iter()
            .nth(age as usize)
            .unwrap_or_default(),
        3 => trick_frames()
            .get(age as usize)
            .cloned()
            .unwrap_or_default(),
        4 if age < 48 => {
            let fixed = if age < 8 {
                (25 * 4096 + (231 * 4096 / 8) * (age + 1)) >> 12
            } else if age < 39 {
                256
            } else {
                (256 * 4096 - (231 * 4096 / 8) * (age - 38).min(8)) >> 12
            };
            let scale = fixed as f64 / 256.0;
            let (start, peak) = if attacker_is_player {
                (-184, -7284)
            } else {
                (0, 7280)
            };
            // No rotation is written before the first swing.
            let angle = if age >= 9 {
                let phase = (age - 9).min(29);
                let (leg, step) = (phase / 5, (phase % 5 + 1).min(4));
                let (from, to) = if leg % 2 == 0 {
                    (start, peak)
                } else {
                    (peak, start)
                };
                from + ((to - from) / 4) * step
            } else {
                0
            };
            vec![Sample {
                sequence: if attacker_is_player { 0 } else { 1 },
                scale: (scale, scale),
                rotation: angle as f64 * 360.0 / 65536.0,
                pivot: (-24.0 * side, 24.0),
                ..Sample::at((actor.0 + 80.0 * side, actor.1))
            }]
        }
        5 if age < 58 => {
            let phase_age = age - 22;
            let scale = if phase_age >= 0 {
                let (phase, step) = ((phase_age / 9).min(3), (phase_age % 9 + 1).min(8));
                let (from, to) = if phase % 2 == 0 {
                    (256, 204)
                } else {
                    (204, 256)
                };
                fx(from, to, 8, step) as f64 / 256.0
            } else {
                1.0
            };
            (0..4i64)
                .filter(|i| age >= (i + 1) * 4)
                .map(|i| Sample {
                    tick: (age - (i + 1) * 4).max(0),
                    scale: (scale * if i % 2 == 1 { -1.0 } else { 1.0 }, 1.0),
                    ..Sample::at((target.0, target.1 + (16 - i * 10) as f64 * 2.0))
                })
                .collect()
        }
        6 if (8..29).contains(&age) => {
            let returning = age >= 19;
            let step = if returning {
                age - 18
            } else {
                (age - 7).min(10)
            };
            let (start, end) = if returning {
                (target, actor)
            } else {
                (actor, target)
            };
            let coordinate =
                |a: f64, b: f64| fx((a / 2.0) as i64, (b / 2.0) as i64, 10, step) as f64 * 2.0;
            let angle = (0x3fff + ((0xbfff - 0x3fff) / 10) * step) & 65535;
            let arc = (cosine(angle) * if returning { -32.0 } else { 32.0 } / 4096.0).floor() * 2.0;
            vec![Sample {
                tick: (age - 8) * 2,
                ..Sample::at((coordinate(start.0, end.0), coordinate(start.1, end.1) + arc))
            }]
        }
        7 if age < 41 => {
            let step = (age + 1).min(32);
            // .5 → 1.2 in fx8 before the 32-update interpolation.
            let scale = fx(128, 307, 32, step) as f64 / 256.0;
            let rise = if attacker_is_player { -24 } else { 8 };
            let dy = (increment(rise, 32) * step) >> 12;
            // The fade-out shows one frame ahead of the callback count.
            let fade = age - 31;
            let alpha = if fade <= 0 {
                1.0
            } else {
                (1.0 - fade as f64 / 8.0).max(0.0)
            };
            vec![Sample {
                tick: age * 2,
                scale: (scale, scale),
                opacity: alpha,
                blend: Some(if fade <= 0 {
                    (31, 26)
                } else {
                    ((16 - fade * 2).max(0), (14 + fade / 4).min(16))
                }),
                ..Sample::at((actor.0 + side * 64.0, actor.1 + dy as f64 * 2.0))
            }]
        }
        8 => match foresight(age) {
            Some(f) if f.visible => vec![Sample {
                opacity: f.blend.map_or(1.0, |b| b.0 as f64 / 16.0),
                blend: f.blend,
                ..Sample::at((target.0 + f.offset.0, target.1 + f.offset.1))
            }],
            _ => Vec::new(),
        },
        9 if age < 83 => {
            if (63..83).contains(&age) && ((age - 63) / 5) % 2 == 0 {
                return Vec::new();
            }
            let starts = [18, 25, 32, 39];
            let deltas = [(80, 80), (0, -80), (-80, 80), (40, -40)];
            let (mut x, mut y) = (-40, -40);
            for i in 0..4 {
                let step = (age - starts[i] + 1).clamp(0, 4);
                x += deltas[i].0 * step / 4;
                y += deltas[i].1 * step / 4;
            }
            vec![Sample {
                sequence: usize::from(age >= 43),
                tick: (age - 43).max(0) * 2,
                blend: Some((31, 26)),
                ..Sample::at((target.0 + x as f64 * 2.0, target.1 + y as f64 * 2.0))
            }]
        }
        11 => {
            let fade_out = mean_look_fade_out(animation);
            if age >= fade_out + 10 {
                return Vec::new();
            }
            let intro = mean_look_intro();
            let scale = if age < 51 { intro[age as usize].0 } else { 1.0 };
            let alpha = if age < 51 {
                intro[age as usize].1
            } else if age < 56 {
                (age - 50).min(4) as f64 / 4.0
            } else if age < fade_out {
                1.0
            } else {
                // The fade-out register leads the cell by one callback (move 212).
                (1.0 - (age - fade_out + 1) as f64 / 8.0).max(0.0)
            };
            let a = (alpha * 16.0) as i64;
            vec![Sample {
                tick: if age < 51 { 62 } else { (age - 51) * 2 },
                scale: (scale, scale),
                opacity: alpha,
                blend: Some((
                    a,
                    if age < 51 {
                        intro[age as usize].2
                    } else {
                        16 - a
                    },
                )),
                ..Sample::at(target)
            }]
        }
        12 => {
            let starts = torment_starts(animation);
            let phase = ((animation - 55 + 1) / 2).max(0).max(9);
            let all_start = 6 * (phase + 1) + 22;
            if age >= lifetime - 1 {
                return Vec::new();
            }
            (0..6usize)
                .filter(|&i| age >= starts[i])
                .map(|i| {
                    let angle = (i as i64 / 2) * 0x1555;
                    let dx = (cosine(angle) * 48.0 / 4096.0).floor() * 2.0;
                    let dy = (sine(angle) * 48.0 / 4096.0).floor() * 2.0;
                    let (sequence, tick) = if age >= all_start {
                        (0, 55 + (age - all_start) * 2)
                    } else if age >= starts[i] + phase {
                        (1, (age - starts[i] - phase) * 2)
                    } else {
                        (0, 55 + (age - starts[i]) * 2)
                    };
                    Sample {
                        sequence,
                        tick,
                        scale: (if i % 2 == 0 { -1.0 } else { 1.0 }, 1.0),
                        ..Sample::at((actor.0 + if i % 2 == 0 { dx } else { -dx }, actor.1 - dy))
                    }
                })
                .collect()
        }
        13 => {
            let (first, second) = (baton_opening(sequence(0)), sequence(1).max(1));
            // The capture changes sequence, departs and disappears one tick before the callback count.
            if age >= first + second + 19 {
                return Vec::new();
            }
            let change = first + 9;
            let departure = change + second;
            let sequence_index = usize::from(age >= change);
            let tick = if sequence_index == 0 {
                (age * 2).min((sequence(0) - 1).max(0))
            } else {
                (age - change).min(second - 1)
            };
            let y = if age > departure {
                let from = (actor.1 / 2.0) as i64;
                fx(from, 0, 8, (age - departure).min(8)) as f64 * 2.0
            } else {
                actor.1
            };
            vec![Sample {
                sequence: sequence_index,
                tick,
                ..Sample::at((actor.0, y))
            }]
        }
        15 if age < 52 => {
            // The blend registers run one callback ahead of the orbit pose (move 288).
            let fade = age + 1;
            let alpha = if fade <= 11 {
                (1 + 15 * fade / 10).min(16) as f64 / 16.0
            } else if fade < 41 {
                1.0
            } else {
                ((16 * 4096 - (15 * 4096 / 10) * (fade - 40)) >> 12).max(1) as f64 / 16.0
            };
            let b = if fade <= 11 {
                ((15 * 4096 - 6144 * fade.min(10)) >> 12).max(0)
            } else if fade < 41 {
                0
            } else {
                ((6144 * (fade - 40)) >> 12).min(15)
            };
            // The side sign scales the angular speed and the y amplitude, so the opponent's flames orbit backwards.
            let speed = (0x7fff / 48) * side as i64;
            (0..6i64)
                .map(|i| {
                    let angle = (i * 0x2aaa + speed * (age + 1).min(48)) & 65535;
                    let x = (sine(angle) * 50.0 / 4096.0).floor() * 2.0;
                    let y = (sine(angle * 5) * 10.0 * side / 4096.0).floor() * 2.0;
                    Sample {
                        tick: age * 2,
                        opacity: alpha,
                        behind_actor: !(0x3fff..=0xbf49).contains(&angle),
                        blend: Some(((alpha * 16.0) as i64, b)),
                        ..Sample::at((actor.0 + x, actor.1 + y))
                    }
                })
                .collect()
        }
        10 => {
            // Angry mark: two pop cycles around the defender.
            let second = age >= 13;
            let local = if second { age - 13 } else { age };
            if !(0..8).contains(&local) {
                return Vec::new();
            }
            // The second pop moves the OBJ before its affine is rewritten (moves 207, 259 and 269).
            let fixed = if second && local == 0 {
                307
            } else {
                [256, 281, 307, 332, 358, 358, 332, 307][local as usize]
            };
            let scale = fixed as f64 / 256.0;
            vec![Sample {
                scale: (scale, scale),
                ..Sample::at((
                    target.0 + if second { -48.0 } else { 48.0 } * side,
                    target.1 - if second { 48.0 } else { 32.0 },
                ))
            }]
        }
        17 if args.len() >= 4 => {
            let count = arg(2).max(1);
            // The OBJ shows each callback's pose one display frame ahead of the callback count.
            let pose = |callback_age: i64| {
                let age = callback_age + 1;
                let step = count.min(age + 1);
                let linear = |a: f64, b: f64| {
                    let (from, to) = ((a / 2.0) as i64, (b / 2.0) as i64);
                    ((from * 4096 + increment(to - from, count) * step) as f64 / 4096.0).floor()
                        * 2.0
                };
                let angle = (0x3fff + ((0xbfff - 0x3fff) / count) * step) & 65535;
                let radians = (angle >> 4) as f64 * 2.0 * std::f64::consts::PI / 4096.0;
                let arc = (radians.cos() * arg(3) as f64).floor() * 2.0;
                let (start, end) = if attacker_is_player {
                    (0x0e38, 0x5c71)
                } else {
                    (-0x3fff, -0x5c71)
                };
                let rotation = start + (increment(end - start, 10) >> 12) * age.min(10);
                Sample {
                    tick: age + 1,
                    rotation: rotation as f64 * 360.0 / 65536.0,
                    ..Sample::at((
                        linear(actor.0, target.0 + arg(0) as f64 * 2.0 * side),
                        linear(actor.1, target.1 + arg(1) as f64 * 2.0 * side) + arc,
                    ))
                }
            };
            let mut result = Vec::new();
            // The final callback removes the actor without drawing it.
            if age >= 0 && age < count - 1 {
                result.push(pose(age));
            }
            if older_icicle_draws {
                result.push(pose((age - 1).max(-1)));
            }
            result
        }
        18 => {
            let out_start = fake_out_fade_out(animation);
            // Both ramps lead the callback count by two frames.
            let alpha = if age < 8 {
                ((age + 1) as f64 / 8.0).min(1.0)
            } else if age < out_start - 2 {
                1.0
            } else {
                (1.0 - (age + 2 - out_start) as f64 / 8.0).max(0.0)
            };
            vec![Sample {
                tick: age * 2,
                opacity: alpha,
                ..Sample::at(target)
            }]
        }
        19 => {
            // The fade-out's first step lands one callback before the peak hold ends (move 269, tick 49).
            let alpha = if age <= 43 {
                (age + 2).min(15) as f64 / 16.0
            } else {
                ((58 - age) as f64 / 16.0).max(0.0)
            };
            let a = (alpha * 16.0) as i64;
            vec![Sample {
                sequence: if attacker_is_player { 0 } else { 1 },
                tick: age + 1,
                opacity: alpha,
                blend: Some((a, 15 - a)),
                ..Sample::at((256.0, 160.0))
            }]
        }
        20 if age < 56 && ![21, 28, 35].contains(&age) => clap(age),
        21 => assist_frames(seed)
            .into_iter()
            .nth(age as usize)
            .unwrap_or_default(),
        22 => [(-64.0, 0.0), (-64.0, 64.0), (64.0, 0.0), (64.0, 64.0)]
            .iter()
            .enumerate()
            .map(|(i, offset)| Sample {
                tick: if i < 2 { age + 1 } else { (age - 9).max(0) },
                scale: (if i < 2 { -1.0 } else { 1.0 }, 1.0),
                ..Sample::at((target.0 + offset.0, target.1 + offset.1))
            })
            .collect(),
        23 if age < 123 => {
            let mut random = seed;
            let mut counters = vec![0];
            for i in 1..4 {
                random = random.wrapping_mul(1_103_515_245).wrapping_add(24_691);
                counters.push(i * 5 + ((random >> 16) & 3) as i64);
            }
            let tint = if (50..108).contains(&age) {
                let (phase, step) = (((age - 50) / 10).min(5), ((age - 50) % 10).min(7));
                (if phase % 2 == 0 {
                    step * 2
                } else {
                    14 - step * 2
                }) as f64
                    / 16.0
            } else {
                0.0
            };
            let offsets = [(-32.0, 0.0), (40.0, 4.0), (32.0, 0.0), (-40.0, 4.0)];
            let base_y = if attacker_is_player { 140.0 } else { 84.0 };
            // The first fade step is already EVA 13; the last drawn frame (age 122) uses EVA 0 / EVB 15 (move 275).
            let fade = (122 - age).max(0);
            let alpha = if age < 109 { 1.0 } else { fade as f64 / 16.0 };
            (0..4usize)
                .map(|i| Sample {
                    tick: (counters[i] + age - 18).max(0),
                    scale: (if i == 1 || i == 2 { -1.0 } else { 1.0 }, 1.0),
                    opacity: alpha,
                    tint: Some((32767, tint)),
                    blend: (age >= 109).then_some((fade, 15 - fade)),
                    ..Sample::at((actor.0 + offsets[i].0 * 2.0, (base_y + offsets[i].1) * 2.0))
                })
                .collect()
        }
        24 => {
            // Frenzy Plant: the constructor samples the actor → defender line every second step of 20.
            let coordinate = |from: f64, to: f64, step: i64| {
                fx((from / 2.0) as i64, (to / 2.0) as i64, 20, step) as f64 * 2.0
            };
            (0..8i64)
                .filter_map(|i| {
                    let counter = (8 - i) * 4 + age + 1;
                    if counter >= 160 {
                        return None;
                    }
                    let step = (i + if attacker_is_player { 1 } else { 2 }) * 2;
                    let (x, y) = (
                        coordinate(actor.0, target.0, step),
                        coordinate(actor.1, target.1, step),
                    );
                    // The roots on the player's half sit behind the back picture.
                    Some(Sample {
                        tick: (counter - 31).min(age + 1).max(0),
                        scale: (if i % 2 == 1 { -1.0 } else { 1.0 }, 1.0),
                        behind_actor: y >= 160.0 && x < 256.0,
                        ..Sample::at((x, y))
                    })
                })
                .collect()
        }
        26 => {
            let Some(&(x, angle)) = swallow_frames().get(age as usize) else {
                return Vec::new();
            };
            // The leftward pass is drawn behind the picture.
            vec![Sample {
                sequence: if attacker_is_player { 0 } else { 1 },
                tick: age + 1,
                rotation: angle * 360.0 / 65536.0,
                pivot: (-16.0, 32.0),
                behind_actor: (10..=30).contains(&age),
                ..Sample::at((target.0 + x * 2.0, target.1 + 24.0))
            }]
        }
        25 if args.len() >= 2 => vec![Sample {
            tick: age + 1,
            ..Sample::at((
                target.0 + arg(0) as f64 * 2.0,
                target.1 + arg(1) as f64 * 2.0,
            ))
        }],
        _ => Vec::new(),
    }
}

/// Task 20 (Clap): three pairs of hands meet, then the last pair claps.
fn clap(age: i64) -> Vec<Sample> {
    let originals = [
        (80, 50),
        (180, 50),
        (80, 100),
        (180, 100),
        (80, 75),
        (180, 75),
    ];
    let phase = if age < 22 {
        0
    } else if age < 29 {
        1
    } else if age < 36 {
        2
    } else {
        3
    };
    let (starts, counts) = ([15, 22, 29, 36], [5, 5, 5, 3]);
    let indices = [[0, 3], [1, 2], [4, 5], [4, 5]][phase];
    let destinations = if phase == 3 {
        [(88, 80), (168, 80)]
    } else {
        [(120, 80), (136, 80)]
    };
    let count = counts[phase];
    let step = (age - starts[phase]).max(0).min(count);
    let alpha = if age < 15 {
        (age + 2).min(15) as f64 / 16.0
    } else {
        (15 - (age - 39).max(0)).max(0) as f64 / 16.0
    };
    let tick = if age < 40 { 2 * age + 1 } else { age + 40 };
    let a = (alpha * 16.0) as i64;
    indices
        .iter()
        .enumerate()
        .map(|(hand, &index)| {
            let to = destinations[hand];
            // The last pair keeps the fixed-point position the third pair ended on (move 270, tick 37).
            let from = if phase == 3 {
                (if hand == 0 { 120 } else { 136 }, 80)
            } else {
                originals[index]
            };
            let source = originals[if phase == 3 { 4 + hand } else { index }];
            let coordinate = |a: i64, b: i64, source: i64| {
                let origin = if phase == 3 {
                    source * 4096 + increment(a - source, 5) * 5
                } else {
                    a * 4096
                };
                ((origin + increment(b - a, count) * step) >> 12) as f64 * 2.0
            };
            Sample {
                sequence: [0, 0, 1, 1, 2, 3][index],
                tick: tick + if age < 40 { 8 } else { 0 },
                scale: (if index == 0 || index == 3 { -1.0 } else { 1.0 }, 1.0),
                opacity: alpha,
                blend: Some((a, 15 - a)),
                ..Sample::at((
                    coordinate(from.0, to.0, source.0),
                    coordinate(from.1, to.1, source.1),
                ))
            }
        })
        .collect()
}

const FORESIGHT: i64 = 107;

struct Foresight {
    offset: (f64, f64),
    visible: bool,
    blend: Option<(i64, i64)>,
}

/// `HGSSMoveForesightTracks.frame` (sprite native 8): the lens searches six line segments, then fades.
fn foresight(age: i64) -> Option<Foresight> {
    if !(0..FORESIGHT).contains(&age) {
        return None;
    }
    let segments = [
        (40, 40),
        (0, -80),
        (-80, 80),
        (0, -80),
        (80, 80),
        (-40, -40),
    ];
    let (segment, local) = ((age / 14).min(5) as usize, age % 14);
    let (mut x, mut y) = (0, 0);
    for s in &segments[..segment] {
        x += s.0;
        y += s.1;
    }
    let step = if age >= 84 {
        8
    } else {
        (local - 4).clamp(0, 8)
    };
    x += segments[segment].0 * step / 8;
    y += segments[segment].1 * step / 8;
    let fade = (age - 82).clamp(0, 16);
    Some(Foresight {
        offset: ((x * 2) as f64, (y * 2) as f64),
        visible: age < 100,
        blend: (age >= 83).then_some((16 - fade, fade)),
    })
}

fn baton_opening(duration: i64) -> i64 {
    ((duration + 1) / 2).max(1)
}

fn torment_starts(animation: i64) -> [i64; 6] {
    let phase = ((animation - 55 + 1) / 2).max(0).max(9);
    let mut starts = [0; 6];
    for i in 0..5 {
        starts[i + 1] = starts[i] + phase + if i < 2 { 10 } else { 2 };
    }
    starts
}

fn mean_look_fade_out(animation: i64) -> i64 {
    // The managed sprite advances the NANR by two ticks per callback.
    (52 + ((animation + 1) / 2).max(1)).max(98)
}

fn fake_out_fade_out(animation: i64) -> i64 {
    ((animation + 1) / 2 + 1).max(11)
}

/// (scale, alpha, EVB) for Mean Look's first 51 callbacks.
fn mean_look_intro() -> &'static [(f64, f64, i64)] {
    static TABLE: OnceLock<Vec<(f64, f64, i64)>> = OnceLock::new();
    TABLE.get_or_init(|| {
        let (mut time, mut upper, mut lower) = (400, 1500, 1000);
        let mut result: Vec<(f64, f64, i64)> = Vec::new();
        for _ in 0..4 {
            let count = time / 100;
            let (a, b) = (((upper / 100) * 256) / 10, ((lower / 100) * 256) / 10);
            let start = result.len();
            let mut last = a as f64 / 256.0;
            // The alpha subtask runs one callback ahead of the scale pulse and restarts on its last callback.
            let append = |result: &mut Vec<(f64, f64, i64)>, scale: f64, restart: bool| {
                let tick = if restart {
                    0
                } else {
                    (count * 2).min((result.len() - start + 1) as i64)
                };
                let fixed = 16 * 4096 - (6 * 4096 / (count * 2)) * tick;
                let beta = ((6 * 4096 / (count * 2)) * tick) >> 12;
                result.push((scale, (fixed >> 12) as f64 / 16.0, beta));
            };
            for phase in 0..4 {
                let (from, to) = if phase % 2 == 0 { (a, b) } else { (b, a) };
                for step in 1..=count {
                    last =
                        ((from * 4096 + increment(to - from, count) * step) >> 12) as f64 / 256.0;
                    append(&mut result, last, false);
                }
                // The scale interpolator's separate completion callback.
                append(&mut result, last, false);
            }
            // The subtask alpha completion seen by the outer pulse callback.
            append(&mut result, last, true);
            time -= time / 3;
            upper -= upper / 3;
            lower -= lower / 3;
        }
        result
    })
}

/// Task 3 (Trick): the two items drop in, swap five times on arcs and fade.
fn trick_frames() -> &'static [Vec<Sample>] {
    static TABLE: OnceLock<Vec<Vec<Sample>>> = OnceLock::new();
    TABLE.get_or_init(|| {
        let mut positions = [(100.0, 54.0), (180.0, 39.0)];
        let mut starts = positions;
        let signs = [(1, -1), (-1, 1), (1, -1), (1, -1), (1, -1)];
        let mut result = Vec::new();
        for age in 0..120i64 {
            if (21..=46).contains(&age) {
                positions[0].1 += 2.0;
                positions[1].1 += 2.0;
            }
            if (50..110).contains(&age) {
                let (cycle, local) = (((age - 50) / 12) as usize, (age - 50) % 12);
                if local == 0 {
                    starts = positions;
                } else if local <= 10 {
                    let angle = (0x3fff + (0x8000 / 10) * local) & 65535;
                    for i in 0..2 {
                        let (from, to) = (starts[i], starts[1 - i]);
                        let linear = |a: f64, b: f64| {
                            ((a as i64 * 4096 + increment((b - a) as i64, 10) * local) >> 12) as f64
                        };
                        let sign = if i == 0 {
                            signs[cycle].0
                        } else {
                            signs[cycle].1
                        };
                        let arc = (cosine(angle) * (sign * 40) as f64 / 4096.0).floor();
                        positions[i] = (linear(from.0, to.0), linear(from.1, to.1) + arc);
                    }
                }
            }
            if age >= 117 {
                result.push(Vec::new());
                continue;
            }
            // The items show one tick before the first exchange wait ends; the fade starts after the last arc.
            let alpha = if age < 47 {
                0.0
            } else if age < 109 {
                1.0
            } else {
                ((116 - age) as f64 / 8.0).max(0.0)
            };
            result.push(
                positions
                    .iter()
                    .map(|p| Sample {
                        tick: (age - 46).max(0),
                        opacity: alpha,
                        behind_actor: p.1 >= 80.0 && p.0 <= 128.0,
                        ..Sample::at((p.0 * 2.0, p.1 * 2.0))
                    })
                    .collect(),
            );
        }
        result
    })
}

/// Swallow (task 26880): a literal horizontal displacement table, then six fixed-point rotation legs.
fn swallow_frames() -> &'static [(f64, f64)] {
    static TABLE: OnceLock<Vec<(f64, f64)>> = OnceLock::new();
    TABLE.get_or_init(|| {
        let deltas = [
            5, 5, 5, 5, 4, 4, 4, 3, 3, 3, 0, -3, -3, -3, -4, -4, -4, -5, -5, -5, -5, -5, -5, -5,
            -5, -4, -4, -4, -3, -3, -3, 0, 3, 3, 3, 4, 4, 4, 5, 5, 5, 5,
        ];
        let mut x = 0;
        let mut result = Vec::new();
        for delta in deltas {
            x += delta;
            result.push((x as f64, 0.0));
        }
        // Sentinel that initialises the affine interpolation.
        result.push((x as f64, 0.0));
        let legs = [
            (0, 3640, 4),
            (3640, -3640, 4),
            (-3640, 3640, 4),
            (3640, -3640, 4),
            (-3640, 3640, 4),
            (3640, 0, 2),
        ];
        for (from, to, count) in legs {
            let step_size = increment(to - from, count);
            for step in 1..=count {
                result.push((x as f64, ((from * 4096 + step_size * step) >> 12) as f64));
            }
            // The interpolator's completion callback.
            result.push((x as f64, to as f64));
        }
        // Rotation counter 6, then cleanup.
        result.push((x as f64, 0.0));
        result
    })
}

#[derive(Clone)]
struct Orbit {
    status: i64,
    active: bool,
    visible: bool,
    x_angle: i64,
    y_angle: i64,
    speed: i64,
    y_increment: i64,
    remaining: i64,
    drift_angle: i64,
    drift_increment: i64,
    drift_remaining: i64,
    position: (f64, f64),
}

impl Orbit {
    fn new(position: (f64, f64), active: bool) -> Orbit {
        Orbit {
            status: 0,
            active,
            visible: active,
            x_angle: 0x3fff,
            y_angle: 0x3fff,
            speed: 1820,
            y_increment: 1724,
            remaining: 19,
            drift_angle: 0,
            drift_increment: 65535 / 19,
            drift_remaining: 19,
            position,
        }
    }

    fn step(&mut self, actor: (f64, f64), side: i64) -> bool {
        if !self.active {
            return true;
        }
        if self.status >= 2 {
            return false;
        }
        if self.remaining > 0 {
            self.x_angle = (self.x_angle + self.speed) & 65535;
            self.y_angle = (self.y_angle + self.y_increment) & 65535;
            self.remaining -= 1;
            let x = (sine(self.x_angle) * (-32 * side) as f64 / 4096.0).floor();
            let y = (cosine(self.y_angle) * -8.0 / 4096.0).floor();
            if self.drift_remaining > 0 {
                self.drift_angle = (self.drift_angle + self.drift_increment) & 65535;
                self.drift_remaining -= 1;
            }
            // C214 rewrites the angular speed from the stored 1820 baseline, even in the reversed second ellipse.
            self.speed = 1820 + (-cosine(self.drift_angle) / 4096.0).floor() as i64;
            self.position = (actor.0 + x * 2.0, actor.1 + y * 2.0);
        } else {
            if self.status == 0 {
                let difference = 0x7fff - self.x_angle;
                self.speed = if difference < 0 { -1820 } else { 1820 };
                self.remaining = ((difference.abs() + 1819) / 1820).max(1);
                self.y_angle = self.x_angle;
                self.y_increment = difference / self.remaining;
                self.drift_angle = 0;
                self.drift_increment = 65535 / self.remaining;
                self.drift_remaining = self.remaining;
            }
            self.status += 1;
        }
        true
    }
}

/// Task 2 (Kinesis): a spoon fades in, two more orbit it, then it bends and fades out.
fn kinesis_frames(actor: (f64, f64), player: bool, animation: i64) -> Vec<Vec<Sample>> {
    let side = if player { 1 } else { -1 };
    let mut orbits = [
        Orbit::new(actor, true),
        Orbit::new(actor, false),
        Orbit::new(actor, false),
    ];
    let (mut stage, mut alpha, mut spawn_wait, mut spawned, mut tick) = (0, 0, 8, 0, 0);
    let (mut root_blend, mut register_a, mut register_b) = (true, 0, 31);
    let mut frames: Vec<([Orbit; 3], i64, bool, i64, i64)> = Vec::new();
    // The blend registers show one callback ahead of the OBJ positions (move 134 fades).
    let samples = |frames: &[([Orbit; 3], i64, bool, i64, i64)]| -> Vec<Vec<Sample>> {
        (0..frames.len())
            .map(|index| {
                let frame = &frames[index];
                let blend = &frames[(index + 1).min(frames.len() - 1)];
                frame
                    .0
                    .iter()
                    .enumerate()
                    .filter(|(_, o)| o.visible)
                    .map(|(i, orbit)| {
                        let blended = i != 0 || frame.2;
                        Sample {
                            tick: if i == 0 { frame.1 } else { 0 },
                            opacity: if blended {
                                blend.3.min(16) as f64 / 16.0
                            } else {
                                1.0
                            },
                            blend: blended.then_some((blend.3, blend.4)),
                            ..Sample::at(orbit.position)
                        }
                    })
                    .collect()
            })
            .collect()
    };
    for _ in 0..512 {
        match stage {
            0 => {
                orbits[0].step(actor, side);
                stage = 1;
            }
            1 => {
                alpha += 1;
                register_a = alpha;
                register_b = 31 - alpha;
                if alpha >= 31 {
                    root_blend = false;
                    stage = 2;
                }
            }
            2 => {
                register_a = 31;
                register_b = 31;
                stage = 3;
            }
            3 => {
                if spawn_wait <= 0 {
                    orbits[spawned + 1].active = true;
                    orbits[spawned + 1].visible = true;
                    spawned += 1;
                    spawn_wait = 8;
                }
                if spawned < 2 {
                    spawn_wait -= 1;
                }
                let mut active = orbits[0].step(actor, side);
                for orbit in orbits.iter_mut().skip(1) {
                    let running = orbit.step(actor, side);
                    if !running {
                        orbit.visible = false;
                    }
                    active = active || running;
                }
                if !active {
                    stage = 4;
                }
            }
            4 => {
                tick += 1;
                if tick >= animation.max(1) {
                    root_blend = true;
                    stage = 5;
                }
            }
            5 => {
                alpha -= 1;
                register_a = alpha;
                register_b = 31 - alpha;
                if alpha <= 0 {
                    stage = 6;
                }
            }
            _ => {
                let mut result = samples(&frames);
                result.push(Vec::new());
                return result;
            }
        }
        frames.push((orbits.clone(), tick, root_blend, register_a, register_b));
    }
    samples(&frames)
}

/// Task 21 (Assist): twelve paws with random delays and flights, released together by a controller.
fn assist_frames(seed: u32) -> Vec<Vec<Sample>> {
    struct Paw {
        state: i64,
        counter: i64,
        delay: i64,
        goal: usize,
        x: i64,
        y: i64,
        scale: f32,
        visible: bool,
        flag: i64,
        remaining: i64,
        fixed: (i64, i64),
        delta: (i64, i64),
    }
    let mut random = seed;
    let mut next = || {
        random = random.wrapping_mul(1_103_515_245).wrapping_add(24_691);
        i64::from(random >> 16)
    };
    let regions = [(30, 40), (30, 93), (30, 146), (80, 40), (80, 93), (80, 146)];
    let goals = [(0, 0), (128, 0), (256, 0), (0, 170), (128, 170), (256, 170)];
    let mut paws: Vec<Paw> = (0..12)
        .map(|i| {
            let delay = next() % 10 + 10 + i;
            let goal = (next() % 6) as usize;
            let region = regions[i as usize % 6];
            let x = region.1 + next() % 53;
            let y = region.0 + next() % 50;
            Paw {
                state: 0,
                counter: 0,
                delay,
                goal,
                x,
                y,
                scale: 1.0,
                visible: false,
                flag: 0,
                remaining: 0,
                fixed: (0, 0),
                delta: (0, 0),
            }
        })
        .collect();
    let mut controller = 0;
    let mut result = Vec::new();
    for frame in 0..256i64 {
        for paw in paws.iter_mut().filter(|p| p.state < 8) {
            match paw.state {
                0 | 4 => {
                    paw.delay = (paw.delay - 1) & 255;
                    if paw.delay <= 10 {
                        if paw.state == 0 {
                            paw.state = 1;
                        } else {
                            paw.flag = 1;
                            paw.counter = 0;
                            paw.state = 5;
                        }
                    }
                }
                1 => {
                    paw.counter += 1;
                    if paw.counter >= 3 {
                        paw.visible = true;
                        paw.counter = 0;
                        paw.state = 2;
                    }
                }
                2 | 3 => {
                    paw.counter += 1;
                    if paw.counter <= 3 {
                        paw.scale += if paw.state == 2 { 0.1 } else { -0.1 };
                    } else {
                        paw.counter = 0;
                        paw.state += 1;
                    }
                }
                5 => {
                    paw.counter += 1;
                    if paw.counter > 30 {
                        paw.counter = 0;
                        paw.state = 6;
                    } else if paw.flag == 2 {
                        paw.state = 6;
                    }
                }
                6 => {
                    let count = next() % 10 + 10;
                    let goal = goals[paw.goal];
                    paw.fixed = (paw.x * 4096, paw.y * 4096);
                    paw.delta = (
                        increment(goal.0 - paw.x, count),
                        increment(goal.1 - paw.y, count),
                    );
                    paw.remaining = count;
                    paw.state = 7;
                }
                _ => {
                    if paw.remaining > 0 {
                        paw.fixed.0 += paw.delta.0;
                        paw.fixed.1 += paw.delta.1;
                        paw.remaining -= 1;
                        paw.x = paw.fixed.0 >> 12;
                        paw.y = paw.fixed.1 >> 12;
                    } else {
                        paw.visible = false;
                        paw.flag = 3;
                        paw.state = 8;
                    }
                }
            }
        }
        match controller {
            0 => {
                if paws.iter().all(|p| p.flag == 1) {
                    controller = 1;
                }
            }
            1 => {
                for paw in &mut paws {
                    paw.flag = 2;
                }
                controller = 2;
            }
            2 => {
                if paws.iter().all(|p| p.flag == 3) {
                    controller = 3;
                }
            }
            3 => {
                result.push(Vec::new());
                controller = 4;
                continue;
            }
            _ => {
                // The move VM checks the task count before this controller releases it.
                result.push(Vec::new());
                result.push(Vec::new());
                return result;
            }
        }
        result.push(
            paws.iter()
                .filter(|p| p.visible)
                .map(|p| Sample {
                    tick: frame + 1,
                    scale: (f64::from(p.scale), f64::from(p.scale)),
                    ..Sample::at(((p.x * 2) as f64, (p.y * 2) as f64))
                })
                .collect(),
        );
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    fn task(frame: i64, id: i64, arguments: &[i64]) -> TaskEvent {
        TaskEvent {
            frame,
            id,
            arguments: arguments.to_vec(),
            sprite: true,
            ..TaskEvent::default()
        }
    }

    fn at(
        task: &TaskEvent,
        frame: i64,
        actor: (f64, f64),
        target: (f64, f64),
        animation: i64,
    ) -> Vec<Sample> {
        samples(
            task,
            frame,
            actor,
            target,
            true,
            animation,
            &|_| animation,
            0,
            &[],
        )
    }

    /// `clawsUseFourCopiesAndDelayedRightHandAnimation`.
    #[test]
    fn claws_use_four_copies() {
        let claws = task(4, 22, &[4]);
        let s = at(&claws, 9, (0.0, 0.0), (300.0, 100.0), 20);
        assert_eq!(s.len(), 4);
        assert_eq!((s[0].position.0, s[2].position.0), (236.0, 364.0));
        assert_eq!((s[0].scale.0, s[2].scale.0), (-1.0, 1.0));
        assert_eq!((s[0].tick, s[2].tick), (6, 0));
        assert!(at(&claws, 44, (0.0, 0.0), (0.0, 0.0), 20).is_empty());
    }

    /// `icicleSpearUsesSourceArcAndDurationRatherThanGenericTypeMotion`.
    #[test]
    fn icicles_arc_and_end_a_frame_early() {
        let icicle = task(0, 17, &[-15, -5, 10, 32]);
        let s = at(&icicle, 4, (100.0, 200.0), (300.0, 100.0), 1);
        assert_eq!(s.len(), 1);
        assert!(s[0].position.1 < 145.0);
        assert!(s[0].rotation != 0.0);
        assert_eq!(duration(&icicle, 100, &|_| 100, 0), Some(10));
        assert!(at(&icicle, 10, (100.0, 200.0), (300.0, 100.0), 1).is_empty());
    }

    /// `angryMarkPopsOnBothSidesWithSourceHold`.
    #[test]
    fn the_angry_mark_pops_on_both_sides() {
        let mark = task(0, 10, &[]);
        let target = (300.0, 100.0);
        assert_eq!(at(&mark, 1, (0.0, 0.0), target, 1)[0].position.0, 348.0);
        assert!(at(&mark, 10, (0.0, 0.0), target, 1).is_empty());
        assert_eq!(at(&mark, 14, (0.0, 0.0), target, 1)[0].position.0, 252.0);
    }

    /// `frenzyPlantUsesEightStationaryStaggeredVines`.
    #[test]
    fn frenzy_plant_places_eight_staggered_vines() {
        let vines = task(0, 24, &[8]);
        let first = at(&vines, 0, (0.0, 0.0), (400.0, 200.0), 4);
        assert_eq!(first.len(), 8);
        assert_eq!(first[0].position, (40.0, 20.0));
        assert_eq!(first[7].position, (320.0, 160.0));
        assert_eq!((first[0].tick, first[7].tick), (1, 0));
        assert_eq!(
            at(&vines, 30, (0.0, 0.0), (400.0, 200.0), 4)[0].position,
            first[0].position
        );
        assert!(at(&vines, 155, (0.0, 0.0), (0.0, 0.0), 4).is_empty());
        assert_eq!(duration(&vines, 4, &|_| 4, 0), Some(156));
    }

    /// `swallowUsesLiteralSideToSideThenRotationAtFixedHeight`.
    #[test]
    fn swallow_slides_then_rotates() {
        let swallow = task(0, 26, &[0, 24, 0]);
        let target = (300.0, 100.0);
        assert_eq!(
            at(&swallow, 0, (0.0, 0.0), target, 1)[0].position,
            (310.0, 124.0)
        );
        let rotate = &at(&swallow, 43, (0.0, 0.0), target, 1)[0];
        assert_eq!(rotate.position.1, 124.0);
        assert!(rotate.rotation > 0.0);
        assert_eq!(duration(&swallow, 1, &|_| 1, 0), Some(72));
    }

    /// `batonPassUsesBothOriginalSequenceDurationsThenShrinksAndDeparts`.
    #[test]
    fn baton_pass_opens_closes_and_departs() {
        let baton = task(0, 13, &[]);
        let durations = |s: usize| if s == 0 { 3 } else { 4 };
        assert_eq!(duration(&baton, 3, &durations, 0), Some(26));
        let actor = (100.0, 200.0);
        let pose = |f| samples(&baton, f, actor, (0.0, 0.0), true, 3, &durations, 0, &[]);
        assert_eq!((pose(1)[0].sequence, pose(1)[0].tick), (0, 2));
        assert_eq!((pose(12)[0].sequence, pose(12)[0].position), (1, actor));
        assert_eq!(pose(24)[0].position, (100.0, 0.0));
    }

    /// `helpingHandUsesOriginalScreenCoordinatesAndPairedSequences`.
    #[test]
    fn helping_hand_meets_in_the_middle() {
        let hands = task(0, 20, &[6]);
        let initial = at(&hands, 0, (0.0, 0.0), (0.0, 0.0), 1);
        assert_eq!(initial[0].position, (160.0, 100.0));
        assert_eq!(initial[1].position, (360.0, 200.0));
        assert_eq!((initial[0].tick, initial[0].opacity), (9, 2.0 / 16.0));
        assert!(at(&hands, 21, (0.0, 0.0), (0.0, 0.0), 1).is_empty());
        let last = at(&hands, 39, (0.0, 0.0), (0.0, 0.0), 1);
        assert_eq!(last[0].position, (174.0, 160.0));
        assert_eq!(last[1].position, (336.0, 160.0));
        assert_eq!(
            (last[0].sequence, last[1].sequence, last[0].tick),
            (2, 3, 87)
        );
    }

    /// `ingrainUsesSourceGroundRootsPalettePulseAndSeededStagger`.
    #[test]
    fn ingrain_roots_pulse_white() {
        let roots = task(0, 23, &[4]);
        let s = samples(
            &roots,
            55,
            (100.0, 200.0),
            (0.0, 0.0),
            true,
            1,
            &|_| 1,
            123,
            &[],
        );
        assert_eq!(s.len(), 4);
        assert_eq!(s[0].position, (36.0, 280.0));
        assert_eq!(s[1].position, (180.0, 288.0));
        assert_eq!((s[1].scale.0, s[2].scale.0), (-1.0, -1.0));
        assert!(s.iter().all(|x| x.tint == Some((32767, 10.0 / 16.0))));
        assert!(at(&roots, 123, (0.0, 0.0), (0.0, 0.0), 1).is_empty());
    }

    /// `assistRunsSeededTwelvePawBarrierAndFlightStateMachines`.
    #[test]
    fn assist_paws_follow_the_seed() {
        let paws = task(0, 21, &[12]);
        assert_eq!(duration(&paws, 1, &|_| 1, 0), Some(51));
        let run = |seed| {
            samples(
                &paws,
                23,
                (0.0, 0.0),
                (0.0, 0.0),
                true,
                1,
                &|_| 1,
                seed,
                &[],
            )
        };
        let first = run(123);
        assert_eq!(first.len(), 12);
        assert!(first.iter().all(|s| s.sequence == 0 && s.tick == 24));
        let positions = |s: &[Sample]| s.iter().map(|x| x.position).collect::<Vec<_>>();
        assert_eq!(positions(&first), positions(&run(123)));
        assert_ne!(positions(&first), positions(&run(124)));
        let length = duration(&paws, 1, &|_| 1, 123).unwrap();
        assert!(length > 40 && length < 100);
        let last = samples(
            &paws,
            length - 1,
            (0.0, 0.0),
            (0.0, 0.0),
            true,
            1,
            &|_| 1,
            123,
            &[],
        );
        assert!(last.is_empty());
    }

    /// `constrictRevealsFourBandsThenSqueezesOnlyTheirWidth`, `bonemerangTravelsOutAboveAndReturnsBelow…`,
    /// `foresightSearchesSixSourceLineSegments` and `tormentStaggersSixSymbols…` (the sample halves).
    #[test]
    fn constrict_bonemerang_foresight_and_torment() {
        let constrict = task(0, 5, &[]);
        let early = at(&constrict, 4, (0.0, 0.0), (0.0, 0.0), 1);
        assert_eq!((early.len(), early[0].position.1), (1, 32.0));
        let squeezed = at(&constrict, 29, (0.0, 0.0), (0.0, 0.0), 1);
        assert_eq!((squeezed.len(), squeezed[0].scale.0), (4, 204.0 / 256.0));
        assert!(squeezed[1].scale.0 < 0.0 && squeezed[1].scale.1 == 1.0);

        let bone = task(0, 6, &[]);
        let (actor, target) = ((100.0, 200.0), (300.0, 100.0));
        let outward = at(&bone, 12, actor, target, 1);
        assert!(
            outward[0].position.1 < 150.0 && at(&bone, 23, actor, target, 1)[0].position.1 > 150.0
        );
        assert!(at(&bone, 7, actor, target, 1).is_empty());
        assert_eq!(outward[0].tick, 8);

        let lens = task(0, 8, &[]);
        assert_eq!(at(&lens, 4, (0.0, 0.0), target, 1)[0].position, target);
        assert_eq!(
            at(&lens, 12, (0.0, 0.0), target, 1)[0].position,
            (380.0, 180.0)
        );
        assert_eq!(at(&lens, 83, (0.0, 0.0), target, 1)[0].position, target);

        assert_eq!(torment_starts(69), [0, 19, 38, 49, 60, 71]);
        let torment = task(0, 12, &[]);
        assert_eq!(duration(&torment, 69, &|_| 69, 0), Some(91));
        let early = at(&torment, 9, (0.0, 0.0), (0.0, 0.0), 69);
        assert_eq!((early.len(), early[0].sequence, early[0].tick), (1, 1, 0));
        let all = at(&torment, 82, (0.0, 0.0), (0.0, 0.0), 69);
        assert!(all.len() == 6 && all.iter().all(|s| s.sequence == 0 && s.tick == 55));
    }

    /// `meanLookPulsesThenPlaysEye…`, `trickUsesOriginalItems…` and `kinesisRunsSourceEllipses…` (sample halves).
    #[test]
    fn mean_look_trick_and_kinesis() {
        let look = task(0, 11, &[]);
        let pulse = &at(&look, 0, (0.0, 0.0), (0.0, 0.0), 120)[0];
        assert_eq!((pulse.scale.0, pulse.tick), (1.375, 62));
        let open = &at(&look, 52, (0.0, 0.0), (0.0, 0.0), 120)[0];
        assert_eq!((open.tick, open.opacity), (2, 0.5));
        assert_eq!(duration(&look, 120, &|_| 120, 0), Some(124));

        let trick = task(0, 3, &[2]);
        let visible = at(&trick, 48, (0.0, 0.0), (0.0, 0.0), 1);
        assert_eq!(visible[0].position, (200.0, 212.0));
        assert_eq!(visible[1].position, (360.0, 182.0));
        assert_eq!((visible[0].opacity, visible[0].tick), (1.0, 2));
        assert!(visible[0].behind_actor && !visible[1].behind_actor);
        let swap = at(&trick, 60, (0.0, 0.0), (0.0, 0.0), 1);
        assert_eq!((swap[0].position.0, swap[1].position.0), (360.0, 200.0));

        let kinesis = task(0, 2, &[]);
        let actor = (100.0, 200.0);
        assert_eq!(duration(&kinesis, 96, &|_| 96, 0), Some(209));
        let first = at(&kinesis, 41, actor, (0.0, 0.0), 96);
        let second = at(&kinesis, 49, actor, (0.0, 0.0), 96);
        assert_eq!((first.len(), second.len()), (2, 3));
        assert_ne!(second[1].position, second[2].position);
        assert_eq!(second[1].blend, Some((31, 31)));
        let animation = at(&kinesis, 81, actor, (0.0, 0.0), 96);
        assert_eq!((animation.len(), animation[0].tick), (1, 1));
        assert_eq!(
            at(&kinesis, 176, actor, (0.0, 0.0), 96)[0].blend,
            Some((30, 1))
        );
    }

    #[test]
    fn the_catalog_reads_cells_and_their_durations() {
        let folder = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources/HGSSMoveSprites");
        let Some(catalog) = Catalog::read(&folder) else {
            return; // private assets not checked out
        };
        let resource = catalog
            .resource(&[0, 0, 0, 0, 0, 0])
            .expect("resource 0-0-0-0");
        assert_eq!(resource.duration(0), 4);
        let cell = resource.frame(10, 1).expect("cell");
        assert_eq!((cell.origin_x, cell.width), (-87, 190));
        assert!(folder.join(format!("{}.png", cell.image)).exists());
    }

    /// `HGSSMoveAssetNativeTasksTests`: native 49's slots, coordinates and two twelve-update phases.
    #[test]
    fn native_49_moves_the_water_column() {
        let (slot, player) = water_column(0, true).expect("visible");
        assert_eq!(
            (slot, player.position, player.sequence),
            (0, (152.0, 286.0), 0)
        );
        assert!(player.behind_actor);
        let (slot, opponent) = water_column(0, false).expect("visible");
        assert_eq!(
            (slot, opponent.position, opponent.sequence),
            (1, (288.0, 174.0), 1)
        );
        assert!(!opponent.behind_actor);
        let pose = |age| water_column(age, true).expect("visible").1;
        assert_eq!(pose(0).scale, (1.0, 12.0 / 256.0));
        assert_eq!(pose(0).blend, Some((1, 30)));
        assert_eq!(pose(12).blend, Some((12, 19)));
        assert_eq!(pose(12).scale, pose(17).scale);
        assert_ne!(pose(18).scale, pose(17).scale);
        assert_eq!(pose(29).blend, Some((0, 31)));
        assert!(water_column(30, true).is_some() && water_column(31, true).is_none());
        assert_eq!(crate::particle::script::task_duration(49, &[]), Some(33));
    }
}
