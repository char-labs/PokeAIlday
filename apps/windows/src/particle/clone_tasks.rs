//! The native tasks that move the Pokémon copies: `HGSSMoveManagedTasks`, `HGSSMoveDestinyBondTracks`,
//! `HGSSMoveTailGlowTracks`, `HGSSMoveRolePlayTracks`, `HGSSMoveMimicTracks`, `HGSSMoveDarkVoidTracks`,
//! `HGSSMoveSuperpowerTracks`, `HGSSMoveHyperVoiceTracks` and `HGSSMoveObjectWindowTracks` (copy halves only).
//! Offsets are points (2 × DS); blend coefficients keep their raw register values.

use super::script::increment;
use super::{cosine, sine};

/// One copy's pose from a managed task; `None` fields leave the copy as it is.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Managed {
    pub slot: i64,
    pub source_actor: Option<bool>,
    pub hidden: Option<bool>,
    pub scale: Option<(f64, f64)>,
    pub offset: Option<(f64, f64)>,
    pub tint: Option<(i64, f64)>,
    pub blend: Option<(i64, i64)>,
}

fn float(bits: u32) -> f64 {
    f64::from(f32::from_bits(bits))
}

/// Native 32 lasts 51 ticks, 55 155, 56 2, 58 11, 59 22, 70 38, 80–83 38; the managed tasks as listed.
pub fn duration(id: i64, args: &[i64]) -> Option<i64> {
    match id {
        8 => Some(16),
        17 => Some(52),
        23 => Some(85),
        26 => (!args.is_empty()).then_some(22),
        32 => Some(51),
        55 => Some(155),
        56 => Some(2),
        58 => Some(11),
        59 => Some(22),
        70 => Some(38),
        80..=83 => window_duration(id, args),
        69 => mosaic_duration(args),
        35 => {
            if args.len() < 8 || args[4] == 0 {
                return None;
            }
            let packed = args[6] as u32;
            let (outward, backward) = (i64::from(packed >> 16), i64::from(packed & 65535));
            (outward > 0 && backward > 0).then(|| args[5].max(1) * (outward + backward + 4) + 2)
        }
        63 => {
            if args.len() < 6 {
                return None;
            }
            let delta = ((args[4] & 255) - (args[3] & 255)).abs();
            let step = (args[2] as i8 as i64).abs();
            if step == 0 && delta != 0 {
                return None;
            }
            let updates = if delta == 0 {
                0
            } else {
                (delta + step - 1) / step
            };
            // 22F10's first palette callback is immediate; 25810 sees its last completion that frame.
            Some(updates * (args[1] as i8 as i64).max(1) + 1)
        }
        _ => None,
    }
}

pub fn window_duration(id: i64, args: &[i64]) -> Option<i64> {
    ((80..=83).contains(&id)
        && args.len() >= 2
        && (0..=3).contains(&args[0])
        && (args[1] == 0 || args[1] == 1))
        .then_some(38)
}

/// The BG2 layer an OBJ window shows (`HGSSMoveObjectWindowTracks`, `HGSSMoveHyperVoiceTracks`,
/// `HGSSMoveSuperpowerTracks`).
#[derive(Clone, Debug, PartialEq)]
pub enum WindowLayer {
    /// Tasks 80–83: artwork group `group` scrolled down by `scroll` DS pixels, blended (EVA, EVB); `hides_bg0`
    /// keeps the pictures and particles out of the window.
    Artwork {
        group: i64,
        scroll: i64,
        blend: (i64, i64),
    },
    /// Tasks 55 and 56: the battlefield, each line shifted right by its `rows` entry (DS pixels).
    Battlefield { rows: Vec<i64> },
}

/// The window layer of native task `id` at `age`, while its window is enabled.
pub fn window_layer(id: i64, args: &[i64], age: i64) -> Option<WindowLayer> {
    match id {
        80..=83 => {
            window_duration(id, args)?;
            // The constructor's writes reach the display one frame later; cleanup starts at 36.
            if !(1..35).contains(&age) {
                return None;
            }
            let velocity = match id {
                83 => -6,
                81 => -3,
                _ => 3,
            };
            let fade = (age - 23).clamp(0, 12);
            Some(WindowLayer::Artwork {
                group: args[0],
                scroll: velocity * (age + 1),
                blend: (12 - fade, 4 + fade),
            })
        }
        55 if (1..154).contains(&age) => {
            let mut rows = vec![0; 192];
            if (18..136).contains(&age) {
                for (line, row) in rows.iter_mut().enumerate().take(161) {
                    let index = (line as i64 + 191 + (age - 18) * 2) % 192;
                    *row = (sine((364 * index) & 65535) as i64 * (12 << 12) + 2048) >> 24;
                }
            }
            Some(WindowLayer::Battlefield { rows })
        }
        56 if age == 0 => Some(WindowLayer::Battlefield { rows: vec![0; 192] }),
        _ => None,
    }
}

/// `HGSSMoveScreenTracks.brightness85`: opcode 85's brightness (0…16) `age` frames after it starts, for
/// BG2, BG3, OBJ and the backdrop (planes 0x3C).
// ponytail: the capture's late step when a palette transition ends on the same tick (move 224) is not kept.
pub fn brightness(count: i64, age: i64) -> Option<i64> {
    let count = count & 255;
    if age < 0 {
        return None;
    }
    let (integer, fraction) = if count == 0 {
        (0, 0)
    } else {
        (16 / count, 16 % count)
    };
    let (mut current, mut target, mut direction, mut carried) = (0, 16, 1, 0);
    let mut active = count != 0;
    let mut returning = false;
    // Every frame, the creation frame included, advances two steps; the peak shows before the return.
    for index in 0..520 {
        for _ in 0..2 {
            if !active {
                continue;
            }
            let mut finished = false;
            if target != current + direction * integer && current != target {
                current += direction * integer;
                carried += fraction;
                if carried >= count {
                    current += direction;
                    if current != target {
                        carried -= count;
                    } else {
                        finished = true;
                    }
                }
            } else {
                current = target;
                finished = true;
            }
            if finished {
                active = false;
            }
        }
        let completed = !active && returning;
        if index == age {
            return Some(current);
        }
        if completed {
            return None;
        }
        if !active && count != 0 {
            (current, target, direction, carried) = (16, 0, -1, 0);
            active = true;
            returning = true;
        } else if !active {
            returning = true;
        }
    }
    None
}

/// One copy of the actor's picture from native 7 or 22 (`HGSSMoveGhostTracks.Ghost`).
#[derive(Clone, Debug, PartialEq)]
pub struct Ghost {
    /// Points.
    pub offset: (f64, f64),
    pub scale: f64,
    pub blend: (i64, i64),
    pub tone: Option<i64>,
    /// The interpolator's fx accumulator as a scale, for the foot correction.
    pub foot_scale: f64,
}

/// `HGSSMoveGhostTracks.frame`: native 7's four sweeping copies and native 22's three shrinking ones.
pub fn ghosts(id: i64, tick: i64, actor_is_player: bool) -> Vec<Ghost> {
    match id {
        7 if (1..89).contains(&tick) => {
            let fast = [7, 6, 6, 5, 5, 4, 4, 3, 3];
            let slow = [10, 9, 9, 8, 8, 7, 7, 6, 6];
            let (mut age, mut cycle) = (tick - 1, 0);
            while cycle < 9 && age > slow[cycle] {
                age -= slow[cycle] + 1;
                cycle += 1;
            }
            // The capture starts the 7/7 fade on the last tick of the ninth sweep.
            let fade = tick - 79;
            let blend = if fade < 0 {
                (8, 6)
            } else {
                ((7 - fade).max(0), (7 + fade).min(15))
            };
            (0..4)
                .map(|index| {
                    let endpoint = if index % 2 == 0 { -32 } else { 32 };
                    // On the player's side the darker front pair is the fast one.
                    let sweep = cycle.min(8);
                    let count = if (index < 2) == actor_is_player {
                        slow[sweep]
                    } else {
                        fast[sweep]
                    };
                    let (from, to) = if sweep % 2 == 0 {
                        (0, endpoint)
                    } else {
                        (endpoint, 0)
                    };
                    let steps = if cycle < 9 { count.min(age + 1) } else { count };
                    let x = (from * 4096 + increment(to - from, count) * steps) >> 12;
                    Ghost {
                        offset: ((x * 2) as f64, 0.0),
                        scale: 1.0,
                        blend,
                        tone: Some(if index < 2 { 196 } else { 128 }),
                        foot_scale: 1.0,
                    }
                })
                .collect()
        }
        22 if (1..70).contains(&tick) => {
            let shrink =
                |from: i64, to: i64, step: i64| from * 4096 + increment(to - from, 5) * step;
            let ghost = |accumulator: i64, blend| Ghost {
                offset: (0.0, 0.0),
                // ov07_0222260C truncates the 8.8 scale from the fx accumulator.
                scale: (accumulator >> 12) as f64 / 256.0,
                blend,
                tone: None,
                foot_scale: accumulator as f64 / 4096.0 / 256.0,
            };
            if tick < 63 {
                let local = tick % 21;
                // The earliest copy is composited in front (back to front).
                [13, 7, 2]
                    .iter()
                    .map(|delay| ghost(shrink(256, 12, (local - delay - 1).clamp(0, 5)), (12, 6)))
                    .collect()
            } else {
                vec![ghost(shrink(12, 256, (tick - 64).clamp(0, 5)), (16, 0)); 3]
            }
        }
        _ => Vec::new(),
    }
}

/// `HGSSMoveObjectWindowTracks.sample`: (animation tick, copies hidden) from age 1.
pub fn window(id: i64, args: &[i64], age: i64) -> Option<(i64, bool)> {
    window_duration(id, args)?;
    (age >= 1).then(|| ((age + 1).min(36), age >= 36))
}

/// `HGSSMoveManagedTasks.frames` for tasks 8, 17, 23, 26, 35 and 63.
pub fn managed(
    id: i64,
    args: &[i64],
    tick: i64,
    foot: Option<f64>,
    attacker_is_player: bool,
) -> Vec<Managed> {
    if tick < 0 {
        return Vec::new();
    }
    let player_sign = if attacker_is_player { 1.0 } else { -1.0 };
    if id == 26
        && let Some(&selector) = args.first()
    {
        // 28D64: slot 0 is copied from the target for argument 0, the actor otherwise.
        let source_actor = selector != 0;
        let player = if source_actor {
            attacker_is_player
        } else {
            !attacker_is_player
        };
        let side = if player { 1 } else { -1 };
        let step = tick.min(20); // Move 171's capture: the first move shows a frame later.
        let x = increment(-20 * side, 20) * step;
        let y = increment(20 * side, 20) * step;
        // After the creation frame the blend register leads the displayed position by one callback.
        let alpha_step = if tick == 0 { 0 } else { (tick + 1).min(15) };
        let alpha = (increment(31, 15) * alpha_step) >> 12;
        let other = (31 * 4096 + increment(-31, 15) * alpha_step) >> 12;
        return vec![Managed {
            slot: 0,
            source_actor: Some(source_actor),
            offset: Some(((x >> 12) as f64 * 2.0, (y >> 12) as f64 * 2.0)),
            blend: Some((other.max(0), alpha)),
            ..Managed::default()
        }];
    }
    // Task 23's blend register is already written on the creation frame (move 185 tick 17).
    if id == 23 && tick == 0 {
        return vec![Managed {
            blend: Some((15, 0)),
            ..Managed::default()
        }];
    }
    if id == 17 && tick == 0 {
        return vec![Managed {
            hidden: Some(true),
            ..Managed::default()
        }];
    }
    // These copies show every update one frame after the callback.
    let tick = if id == 17 || id == 23 { tick - 1 } else { tick };
    match id {
        23 => {
            // DB14: two loops of the 16-update ellipse.
            let step = (tick + 1).min(32);
            let angle = ((65535 / 16) * step) & 65535;
            let x = ((sine(angle) * 131072.0 * player_sign + 2048.0) / 4096.0 / 4096.0).floor();
            let y = ((cosine(angle) * -32768.0 + 2048.0) / 4096.0 / 4096.0).floor();
            let alpha_tick = tick + 1;
            let alpha = if alpha_tick < 32 {
                ((16 * 4096 + increment(-16, 32) * (alpha_tick + 1)) >> 12).max(0)
            } else if alpha_tick < 50 {
                0
            } else {
                (((alpha_tick - 49) * 2048) >> 12).min(16)
            };
            let other = if alpha_tick < 32 {
                ((increment(16, 32) * (alpha_tick + 1)) >> 12).min(16)
            } else if alpha_tick < 50 {
                16
            } else {
                ((16 * 4096 - (alpha_tick - 49) * 2048) >> 12).max(0)
            };
            vec![Managed {
                hidden: Some(tick >= 83),
                offset: Some((x * 2.0, (8.0 + y) * 2.0)),
                blend: Some((alpha, other)),
                ..Managed::default()
            }]
        }
        17 => {
            // CE10 starts at Float(1.4); CBFC waits 33 hold callbacks before shrinking.
            let alpha = ((tick + 2) * 2).min(16);
            let steps = (tick - 41).clamp(0, 8);
            let scale = if steps == 0 {
                float(0x3fb3_3333)
            } else {
                ((358 * 4096 + increment(256 - 358, 8) * steps) >> 12) as f64 / 256.0
            };
            vec![Managed {
                hidden: Some(tick >= 50),
                scale: Some((scale, scale)),
                blend: Some((alpha, 31 - alpha)),
                ..Managed::default()
            }]
        }
        8 => (0..2)
            .map(|slot| {
                let local = tick - if slot == 0 { 3 } else { 5 };
                if !(0..10).contains(&local) {
                    return Managed {
                        slot,
                        source_actor: Some(true),
                        hidden: Some(true),
                        ..Managed::default()
                    };
                }
                let angle = ((65535 / 10) * (local + 1)) & 65535;
                let x = (sine(angle) * 32.0 * player_sign / 4096.0).floor();
                let y = 8.0 + (cosine(angle) * -8.0 / 4096.0).floor();
                Managed {
                    slot,
                    source_actor: Some(true),
                    hidden: Some(false),
                    offset: Some((x * 2.0, y * 2.0)),
                    blend: Some((16, 5)),
                    ..Managed::default()
                }
            })
            .collect(),
        35 | 63 => managed_frame(id, args, tick, foot).into_iter().collect(),
        _ => Vec::new(),
    }
}

/// `HGSSMoveManagedTasks.frame`: task 63's palette fade (`slot` carries its selector) and task 35's affine.
pub fn managed_frame(id: i64, args: &[i64], tick: i64, foot: Option<f64>) -> Option<Managed> {
    let length = duration(id, args)?;
    if tick < 0 || !(id == 35 || id == 63) {
        return None;
    }
    if id == 63 {
        let (start, end) = (args[3] & 255, args[4] & 255);
        let raw = args[1] as i8 as i64;
        let interval = raw.max(1);
        let step = (args[2] as i8 as i64).abs();
        // A zero interval reaches its first step one callback later (move 92 capture).
        let delay = i64::from(raw == 0);
        let amount = (end - start)
            .abs()
            .min(((tick - delay).max(0) / interval) * step);
        let value = start + if end >= start { amount } else { -amount };
        return Some(Managed {
            slot: args[0],
            tint: Some((args[5] & 32767, value as f64 / 16.0)),
            ..Managed::default()
        });
    }
    let packed = args[6] as u32;
    let (outward, backward) = (i64::from(packed >> 16), i64::from(packed & 65535));
    let from = ((args[2] * 256) / args[4]) as i16 as i64;
    let to = ((args[3] * 256) / args[4]) as i16 as i64;
    let (mut state, mut repeats, mut fixed, mut step, mut remaining) =
        (0, args[5].max(1), from * 4096, 0, 0);
    let mut pose = Managed {
        slot: args[7],
        source_actor: Some(args[0] == 0),
        blend: Some((args[1], 16 - args[1])),
        ..Managed::default()
    };
    // The managed sprite shows each affine update one frame after its callback.
    for _ in 0..=(tick - 1).max(0).min(length - 2) {
        match state {
            0 => {
                fixed = from * 4096;
                step = increment(to - from, outward);
                remaining = outward;
                pose.scale = Some((from as f64 / 256.0, from as f64 / 256.0));
                state = 1;
            }
            1 | 3 => {
                if remaining > 0 {
                    fixed += step;
                    remaining -= 1;
                    let value = (fixed >> 12) as f64 / 256.0;
                    pose.scale = Some((value, value));
                    let raw = fixed as f64 / 4096.0 / 256.0;
                    let correction =
                        ((2.0 * foot.unwrap_or(40.0) * (1.0 - raw) + 0.5).floor() as i64) / 2;
                    pose.offset = Some((0.0, correction as f64 * 2.0));
                } else if state == 1 {
                    state = 2;
                } else {
                    repeats -= 1;
                    state = if repeats > 0 { 0 } else { 4 };
                }
            }
            2 => {
                fixed = to * 4096;
                step = increment(from - to, backward);
                remaining = backward;
                state = 3;
            }
            _ => {}
        }
    }
    Some(pose)
}

/// One copy of Destiny Bond (native 32): offset and pivot in points, black palette amount in 16ths.
#[derive(Clone, Debug, PartialEq)]
pub struct Bond {
    pub visible: bool,
    pub scale: (f64, f64),
    pub offset: (f64, f64),
    pub pivot: (f64, f64),
    pub black: i64,
    pub blend: (i64, i64),
}

/// `HGSSMoveDestinyBondTracks.frames`: slots 0–3; singles keep the partner copies 2 and 3 hidden.
pub fn destiny_bond(age: i64, foot: Option<f64>) -> Option<Vec<Bond>> {
    let distance = foot.filter(|d| d.is_finite())?;
    if age < 0 {
        return None;
    }
    // Every copy pose shows one frame after its callback; the blend register is not delayed.
    let alpha_age = age;
    let age = (age - 1).max(0);
    let fixed = |from: i64, to: i64, count: i64, step: i64| {
        from * 4096 + increment(to - from, count) * step
    };
    let (a, b) = if alpha_age == 0 {
        (0, 16)
    } else if alpha_age < 41 {
        let step = alpha_age.min(8);
        (fixed(0, 8, 8, step) >> 12, fixed(16, 8, 8, step) >> 12)
    } else {
        let step = (alpha_age - 40).min(8);
        (fixed(8, 0, 8, step) >> 12, fixed(8, 16, 8, step) >> 12)
    };
    let (mut actor_x, mut actor_y, mut target_x, mut target_y, mut target_offset) =
        (256, 256 * 4096, 256, 256, 0);
    if age >= 10 {
        actor_y = fixed(256, 512, 8, (age - 9).min(7));
    }
    if age >= 17 {
        actor_x = fixed(256, 25, 4, (age - 16).min(4)) >> 12;
        actor_y = 512 * 4096;
    }
    if age >= 24 {
        target_x = 51;
        target_y = 512;
        // The copy starts 64 px above the target and descends 8 px per frame.
        target_offset = -64 + 8 * (age - 23).min(8);
    }
    if age >= 32 {
        let step = (age - 31).min(8);
        target_x = fixed(51, 256, 8, step) >> 12;
        target_y = fixed(512, 256, 8, step) >> 12;
    }
    let correction =
        ((2.0 * distance * (1.0 - actor_y as f64 / 4096.0 / 256.0) + 0.5).floor() as i64) / 2;
    Some(
        (0..4)
            .map(|slot| {
                let actor = slot == 0;
                Bond {
                    visible: if actor {
                        (9..21).contains(&age)
                    } else {
                        slot == 1 && (24..47).contains(&age)
                    },
                    scale: if actor {
                        (actor_x as f64 / 256.0, (actor_y >> 12) as f64 / 256.0)
                    } else {
                        (target_x as f64 / 256.0, target_y as f64 / 256.0)
                    },
                    offset: if actor {
                        (
                            0.0,
                            if age >= 10 {
                                correction as f64 * 2.0
                            } else {
                                0.0
                            },
                        )
                    } else {
                        (0.0, target_offset as f64 * 2.0)
                    },
                    pivot: if slot == 1 { (0.0, 80.0) } else { (0.0, 0.0) },
                    black: if actor {
                        if age >= 9 { 8 } else { 0 }
                    } else if slot == 1 && age >= 24 {
                        8
                    } else {
                        0
                    },
                    blend: (a, b),
                }
            })
            .collect(),
    )
}

/// `HGSSMoveTailGlowTracks.frame` (native 59): the x offsets in points of the picture and its two copies;
/// the copies use tone 196 and BG priority 2.
pub fn tail_glow(age: i64) -> Option<[f64; 3]> {
    if !(0..22).contains(&age) {
        return None;
    }
    let x = |count: i64| {
        if age <= 10 {
            return (increment(48, count) * count.min(age.max(0))) >> 12;
        }
        let back = if count == 8 { 9 } else { count };
        (48 * 4096 + increment(-48, back) * back.min(age - 10)) >> 12
    };
    Some([(x(3) * 2) as f64, (x(6) * 2) as f64, (x(8) * 2) as f64])
}

/// Role Play's copies (native 70).
#[derive(Clone, Debug, PartialEq)]
pub struct RolePlay {
    pub visible: bool,
    pub scale: (f64, f64),
    pub center: (f64, f64),
    pub fade0: i64,
    pub fade2: i64,
    pub bg_priority: i64,
}

/// `HGSSMoveRolePlayTracks.frame`.
pub fn role_play(
    age: i64,
    actor_is_player: bool,
    actor_center: (f64, f64),
    facing: i64,
) -> Option<RolePlay> {
    if !(0..38).contains(&age) {
        return None;
    }
    let (mut sx, mut sy) = (1f32, 1f32);
    // The final update hides the copy without committing its new matrix.
    for _ in 0..(age - 14).clamp(0, 4) {
        sx += f32::from_bits(0x3e4c_cccd);
        sy -= f32::from_bits(0x3e4c_cccd);
    }
    let actor_sign = if actor_is_player { 1.0 } else { -1.0 };
    let y = (if actor_is_player { 112 } else { 48 } + facing) * 2;
    let fade0 = (age - 1).clamp(0, 15);
    // Both fades reach the display a frame after their callback; the return fade starts at callback 22.
    let fade2 = if age < 22 {
        fade0
    } else {
        (15 - (age - 21)).max(0)
    };
    Some(RolePlay {
        visible: age < 19,
        scale: (f64::from(sx), f64::from(sy)),
        center: (actor_center.0 - 64.0 * actor_sign, y as f64),
        fade0,
        fade2,
        bg_priority: if actor_is_player { 1 } else { 2 },
    })
}

/// Mimic's copies (native 58): slot 0 shrinks onto the target; cleanup hides slots 0 and 1.
#[derive(Clone, Debug, PartialEq)]
pub struct Mimic {
    pub scale: Option<(f64, f64)>,
    /// Relative to the target's picture centre, in points.
    pub y_offset: Option<f64>,
    pub animation_tick: i64,
    pub visible: Option<bool>,
    pub draw_priority: i64,
}

/// `HGSSMoveMimicTracks.frames`.
pub fn mimic(age: i64, foot: Option<f64>, shadow: i64) -> Option<Vec<Mimic>> {
    let distance = foot.filter(|d| d.is_finite())?;
    if age < 0 {
        return None;
    }
    let count = age.min(10);
    let fixed = 256 * 4096 + increment(20 * 256 / 100 - 256, 10) * count;
    let scale = (fixed >> 12) as f64 / 256.0;
    let raw = fixed as f64 / 4096.0 / 256.0;
    let correction = ((2.0 * distance * (1.0 - raw) + 0.5).floor() as i64) / 2;
    Some(
        (0..3)
            .map(|slot| Mimic {
                scale: (slot == 0).then_some((scale, scale)),
                y_offset: (slot == 0).then(|| ((correction + shadow) * 2) as f64),
                animation_tick: count,
                // Source cleanup writes slot 0, slot 1, slot 1 (not slot 2).
                visible: (age >= 11 && slot < 2).then_some(false),
                draw_priority: [60, 70, 50][slot as usize],
            })
            .collect(),
    )
}

pub fn dark_void_duration(args: &[i64]) -> Option<i64> {
    if args.len() < 6 || args[5] == 0 || !(0..=255).contains(&args[1]) {
        return None;
    }
    Some(if args[4] == 2 || args[4] == 3 {
        0
    } else {
        args[1].max(1)
    })
}

/// `HGSSMoveMosaicTracks.duration` (native 69).
pub fn mosaic_duration(args: &[i64]) -> Option<i64> {
    if args.len() < 4 {
        return None;
    }
    let step = args[1] as i16 as i64;
    let bound = if step < 0 { 0 } else { 15 };
    let (mut x, mut y) = (args[2], args[3]);
    for callback in 0..=32 {
        if x == bound || y == bound {
            return Some(callback + 1);
        }
        if step == 0 {
            return None;
        }
        let next = x + step;
        if (step < 0 && next <= 0) || (step > 0 && next >= 15) {
            (x, y) = (bound, bound);
        } else {
            x = next;
            y += step;
        }
    }
    None
}

/// `HGSSMoveMosaicTracks.sample`: the MOSAIC block (width, height) in DS pixels and whether the task runs.
pub fn mosaic(args: &[i64], age: i64) -> Option<((i64, i64), bool)> {
    let length = mosaic_duration(args)?;
    if age < 0 {
        return None;
    }
    let step = args[1] as i16 as i64;
    let bound = if step < 0 { 0 } else { 15 };
    let (mut x, mut y) = (args[2], args[3]);
    for _ in 0..=age.min(length - 1) {
        if x == bound || y == bound {
            break;
        }
        let next = x + step;
        if (step < 0 && next <= 0) || (step > 0 && next >= 15) {
            (x, y) = (bound, bound);
        } else {
            x = next;
            y += step;
        }
    }
    // strb to 0400004D truncates the packed fields.
    let packed = ((y << 4) | x) & 255;
    Some((((packed & 15) + 1, (packed >> 4) + 1), age < length - 1))
}

/// A window in points.
pub type Window = (f64, f64, f64, f64);

/// `HGSSMoveDarkVoidTracks.sample` (native 75's sinking subtype): (y offset in points, visible, WIN0 while
/// enabled; OBJ do not show inside it).
pub fn dark_void(
    args: &[i64],
    age: i64,
    origin_y: f64,
    seed: u32,
) -> Option<(f64, bool, Option<Window>)> {
    let length = dark_void_duration(args).filter(|&d| d > 0)?;
    if age < 0 {
        return None;
    }
    let mut random = seed;
    let mut draw = || {
        random = random.wrapping_mul(1_103_515_245).wrapping_add(24691);
        random >> 16
    };
    let (mut threshold, mut stage, mut offset, mut visible) = (0, 0, 0, true);
    for counter in 0..=age.min(length - 1) {
        match counter {
            0 => threshold = 35 + i64::from(draw() % 5),
            5 | 6 | 10 | 11 | 15 | 16 | 22 | 23 => {
                let wanted = match counter {
                    5 | 6 => 0,
                    10 | 11 => 1,
                    15 | 16 => 2,
                    _ => 3,
                };
                if draw() & 1 != 0 && stage == wanted {
                    stage += 1;
                    offset += if wanted == 3 { 8 } else { 4 };
                }
            }
            7 | 12 | 17 | 24 => {
                let wanted = match counter {
                    7 => 1,
                    12 => 2,
                    17 => 3,
                    _ => 4,
                };
                if stage != wanted {
                    stage += 1;
                    offset += if wanted == 4 { 8 } else { 4 };
                }
            }
            _ => {
                if counter > threshold {
                    if stage < 20 {
                        offset += 4;
                        stage += 1;
                        if (origin_y / 2.0) as i64 + offset > 130 {
                            visible = false;
                        }
                    } else {
                        visible = false;
                    }
                }
            }
        }
    }
    let completed = age >= length - 1;
    let window = if args.get(6).copied().unwrap_or(0) != 0 {
        (256.0, 172.0, 256.0, 212.0)
    } else {
        (0.0, 320.0, 256.0, 64.0)
    };
    Some((
        (offset * 2) as f64,
        visible && !completed,
        (!completed).then_some(window),
    ))
}

/// `HGSSMoveHyperVoiceTracks.sample` (native 55): (EVA, EVB, animation tick) of its translucent copy.
pub fn hyper_voice(age: i64) -> Option<(i64, i64, i64)> {
    if age < 0 {
        return None;
    }
    let alpha =
        |from: i64, to: i64, steps: i64| (from * 4096 + increment(to - from, 16) * steps) >> 12;
    let (a, b) = if age == 0 {
        (16, 0)
    } else if age < 137 {
        let steps = (age + 1).min(16);
        (alpha(16, 2, steps), alpha(2, 16, steps))
    } else {
        let steps = (age - 136).min(16);
        (alpha(2, 16, steps), alpha(16, 2, steps))
    };
    Some((a, b, (age + 1).min(154)))
}

/// `HGSSMoveSuperpowerTracks`: the copy's scale, Float(1.2).
pub fn superpower_scale(age: i64) -> Option<f64> {
    (0..2).contains(&age).then(|| float(0x3f99_999a))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `HGSSMoveScreenTracksTests`: brightness steps, the measured counts and the bounded lifecycle.
    #[test]
    fn brightness_steps_twice_a_frame_and_returns() {
        assert_eq!(brightness(16, 0), Some(2));
        assert_eq!(brightness(16, 1), Some(4));
        assert_eq!(brightness(16, 7), Some(16));
        assert_eq!(brightness(16, 8), Some(14));
        assert!(brightness(16, 15).is_some() && brightness(16, 16).is_none());
        let run = |count, n| (0..n).map(|a| brightness(count, a)).collect::<Vec<_>>();
        assert_eq!(run(6, 6), [5, 10, 16, 11, 6, 0].map(Some));
        assert_eq!(
            run(12, 12),
            [2, 5, 8, 10, 13, 16, 14, 11, 8, 6, 3, 0].map(Some)
        );
        assert_eq!(brightness(0, 1), Some(0));
        assert!(brightness(0, 2).is_none());
        assert_eq!(run(260, 40), run(4, 40));
    }

    /// `HGSSMoveGhostTracksTests.doubleTeamUsesFourCopiesAndFadesWithoutHidingActor`.
    #[test]
    fn double_team_sweeps_four_copies_and_fades() {
        let opening = ghosts(7, 2, true);
        assert_eq!(opening.len(), 4);
        assert!(opening.iter().all(|g| g.blend == (8, 6)));
        assert!(ghosts(7, 0, true).is_empty());
        assert_eq!(ghosts(7, 79, true)[0].blend, (7, 7));
        assert_eq!(ghosts(7, 86, true)[0].blend.1, 14);
        assert_eq!(ghosts(7, 88, true)[0].blend.1, 15);
        let x = |g: &[Ghost]| g.iter().map(|g| g.offset.0).collect::<Vec<_>>();
        assert_eq!(x(&opening), [-14.0, 12.0, -20.0, 18.0]);
        assert_eq!(x(&ghosts(7, 2, false)), [-20.0, 18.0, -14.0, 12.0]);
        let tones: Vec<_> = opening.iter().map(|g| g.tone).collect();
        assert_eq!(tones, [Some(196), Some(196), Some(128), Some(128)]);
        assert!(ghosts(7, 87, true).iter().all(|g| g.blend.0 == 0));
        assert!(ghosts(7, 89, true).is_empty());
        assert_eq!(super::super::script::task_duration(7, &[]), Some(89));
    }

    /// `HGSSMoveGhostTracksTests.minimizeStaggersThreeCopiesThenRestoresActor`.
    #[test]
    fn minimize_staggers_three_copies() {
        assert!(ghosts(22, 0, true).is_empty());
        let shrinking = ghosts(22, 8, true);
        assert_eq!(shrinking.len(), 3);
        assert!(shrinking.iter().all(|g| g.blend == (12, 6)));
        assert!(ghosts(22, 63, true).iter().all(|g| g.blend == (16, 0)));
        assert!(shrinking[0].scale > shrinking[2].scale);
        assert_ne!(ghosts(22, 68, true)[0].scale, 1.0);
        assert_eq!(ghosts(22, 69, true)[0].scale, 1.0);
        assert!(ghosts(22, 70, true).is_empty());
        assert_eq!(super::super::script::task_duration(22, &[]), Some(71));
    }

    /// `HGSSMoveDarkVoidTracksTests`.
    #[test]
    fn dark_void_takes_the_forced_steps() {
        let args = [0, 60, 255, 255, 0, 1, 0];
        let y = |age| dark_void(&args, age, 96.0, 0).unwrap().0;
        assert_eq!(
            (y(4), y(7), y(12), y(17), y(24)),
            (0.0, 8.0, 16.0, 24.0, 40.0)
        );
        assert!(!dark_void(&args, 59, 96.0, 0).unwrap().1);
        assert_eq!(
            dark_void(&args, 24, 96.0, 0).unwrap().2,
            Some((0.0, 320.0, 256.0, 64.0))
        );
        assert!(dark_void(&args, 59, 96.0, 0).unwrap().2.is_none());
        let alternate = [0, 60, 255, 255, 0, 1, 1];
        assert_eq!(
            dark_void(&alternate, 0, 0.0, 0).unwrap().2,
            Some((256.0, 172.0, 256.0, 212.0))
        );
    }

    /// `HGSSMoveDestinyBondTracksTests`.
    #[test]
    fn destiny_bond_copies_the_actor_then_the_target() {
        let frame = |age| destiny_bond(age, Some(22.0)).unwrap();
        assert!(frame(8).iter().all(|b| !b.visible));
        assert!(!frame(9)[0].visible && frame(10)[0].visible && frame(10)[0].black == 8);
        assert_eq!((frame(17)[0].scale.1 * 256.0) as i64, 480);
        assert!(frame(21)[0].visible && !frame(22)[0].visible);
        assert!(!frame(24)[1].visible && frame(25)[1].visible && frame(25)[1].offset.1 == -112.0);
        assert_eq!(frame(24)[1].pivot, (0.0, 80.0));
        assert_eq!(frame(32)[1].offset.1, 0.0);
        assert_eq!((frame(40)[1].scale.0 * 256.0) as i64, 256);
        assert_eq!(frame(49)[1].blend, (0, 16));
        assert!(!frame(49)[2].visible && !frame(49)[3].visible);
        assert_eq!(duration(32, &[]), Some(51));
    }

    /// `HGSSMoveMimicTracksTests`.
    #[test]
    fn mimic_shrinks_the_first_copy() {
        let poses = mimic(1, Some(18.0), -1).unwrap();
        assert_eq!(poses.len(), 3);
        let (w, h) = poses[0].scale.unwrap();
        assert!(w == h && (h * 256.0) as i64 == 235);
        assert_eq!(poses[0].y_offset, Some(0.0));
        assert!(poses[1].scale.is_none() && poses[2].y_offset.is_none());
        assert_eq!(
            poses.iter().map(|p| p.draw_priority).collect::<Vec<_>>(),
            [60, 70, 50]
        );
        assert!(poses.iter().all(|p| p.animation_tick == 1));
        let last = mimic(10, Some(22.0), 0).unwrap();
        assert!(last.iter().all(|p| p.visible.is_none()) && last[0].animation_tick == 10);
        let done = mimic(11, Some(22.0), 0).unwrap();
        assert_eq!(
            done.iter().map(|p| p.visible).collect::<Vec<_>>(),
            [Some(false), Some(false), None]
        );
        assert!(mimic(0, None, 0).is_none());
    }

    /// `HGSSMoveTailGlowTracksTests`.
    #[test]
    fn tail_glow_returns_over_nine_updates() {
        assert_eq!(tail_glow(3), Some([96.0, 48.0, 36.0]));
        assert_eq!(tail_glow(10).unwrap()[1..], [96.0, 96.0]);
        assert_eq!(tail_glow(13), Some([0.0, 48.0, 64.0]));
        assert_eq!(tail_glow(20).unwrap()[2], 0.0);
        assert_eq!(tail_glow(22), None);
    }

    /// `rolePlayRetainsFloat32ThresholdAndIndependentPaletteFade`.
    #[test]
    fn role_play_keeps_the_float_threshold() {
        let near = role_play(18, true, (128.0, 220.0), 5).unwrap();
        assert!(near.visible && near.scale.1 > 0.2);
        assert!(!role_play(19, true, (128.0, 220.0), 5).unwrap().visible);
        assert_eq!(near.center, (64.0, 234.0));
        let end = role_play(36, false, (384.0, 100.0), 0).unwrap();
        assert_eq!((end.fade2, end.center.0, end.bg_priority), (0, 448.0, 2));
    }

    /// `HGSSMoveManagedTasksTests`.
    #[test]
    fn managed_affine_and_palette() {
        let args = [1, 8, 10, 12, 10, 1, 589833, 0];
        assert_eq!(duration(35, &args), Some(24));
        let first = managed_frame(35, &args, 0, Some(30.0)).unwrap();
        assert_eq!(
            (first.slot, first.source_actor, first.scale, first.offset),
            (0, Some(false), Some((1.0, 1.0)), None)
        );
        let peak = managed_frame(35, &args, 10, Some(30.0)).unwrap();
        assert_eq!(peak.scale.unwrap().0, 307.0 / 256.0);
        assert_eq!(
            (peak.offset, peak.blend),
            (Some((0.0, -12.0)), Some((8, 8)))
        );
        assert_eq!(
            managed_frame(35, &args, 50, Some(30.0))
                .unwrap()
                .scale
                .unwrap()
                .0,
            255.0 / 256.0
        );

        let palette = [2, 3, 2, 0, 10, 32767];
        assert_eq!(duration(63, &palette), Some(16));
        let amount = |tick| {
            managed_frame(63, &palette, tick, None)
                .unwrap()
                .tint
                .unwrap()
                .1
        };
        assert_eq!(
            (amount(14), amount(15), amount(100)),
            (8.0 / 16.0, 10.0 / 16.0, 10.0 / 16.0)
        );
        let instant = [2, 0, 1, 14, 14, 6342];
        assert_eq!(duration(63, &instant), Some(1));
        assert_eq!(
            managed_frame(63, &instant, 0, None)
                .unwrap()
                .tint
                .unwrap()
                .0,
            6342
        );
    }

    /// `nightShadeCloneRetainsLiteralScaleUntilItsDelayedAffinePhase`.
    #[test]
    fn night_shade_copy_holds_then_shrinks() {
        let at = |tick| managed(17, &[], tick, None, true).remove(0);
        assert_eq!(at(0).hidden, Some(true));
        let first = at(1);
        assert_eq!(
            (first.scale.unwrap().0, first.blend),
            (float(0x3fb3_3333), Some((4, 27)))
        );
        let hold = at(42);
        assert_eq!((hold.scale, hold.blend), (first.scale, Some((16, 15))));
        assert_eq!(at(43).scale.unwrap().1, 345.0 / 256.0);
        assert_eq!(
            (at(50).scale, at(50).hidden),
            (Some((1.0, 1.0)), Some(false))
        );
        assert_eq!(at(51).hidden, Some(true));
    }

    /// `quickAttackTrailCopiesStartTwoFramesApart`.
    #[test]
    fn quick_attack_copies_start_two_frames_apart() {
        let hidden = |tick| {
            managed(8, &[], tick, None, true)
                .iter()
                .map(|m| m.hidden == Some(true))
                .collect::<Vec<_>>()
        };
        assert_eq!(hidden(2), [true, true]);
        assert_eq!(
            (hidden(3), hidden(4)),
            (vec![false, true], vec![false, true])
        );
        assert_eq!(hidden(5), [false, false]);
        assert_eq!(
            (hidden(12), hidden(13)),
            (vec![false, false], vec![true, false])
        );
        assert_eq!(
            (hidden(14), hidden(15)),
            (vec![true, false], vec![true, true])
        );
    }

    /// `nativeTwentyThreeRunsTwoLoopsAndIndependentAlphaOutAndBack`.
    #[test]
    fn task_23_fades_out_and_back() {
        let at = |tick| managed(23, &[], tick, None, true).remove(0);
        assert_eq!((at(0).hidden, at(0).blend), (None, Some((15, 0))));
        assert_eq!(at(1).blend, Some((15, 1)));
        assert_eq!(at(31).blend.unwrap().0, 0);
        assert_eq!(at(49).blend.unwrap().0, 0);
        assert_eq!(at(50).blend.unwrap().0, 0);
        assert_eq!((at(82).blend.unwrap().0, at(82).hidden), (16, Some(false)));
    }

    /// `nativeTwentySixSelectsPictureAndRetainsSourceLineEndpoint`.
    #[test]
    fn task_26_slides_the_selected_copy() {
        assert_eq!(duration(26, &[0]), Some(22));
        let first = managed(26, &[0], 0, None, true).remove(0);
        assert_eq!(
            (first.source_actor, first.offset),
            (Some(false), Some((0.0, 0.0)))
        );
        let end = managed(26, &[1], 20, None, true).remove(0);
        assert_eq!(
            (end.source_actor, end.offset, end.blend),
            (Some(true), Some((-40.0, 40.0)), Some((0, 30)))
        );
    }

    /// `HGSSMoveMosaicTracksTests`.
    #[test]
    fn mosaic_steps_and_keeps_its_register() {
        let (grow, shrink) = ([0, 1, 0, 0], [1, -1, 15, 15]);
        assert_eq!(mosaic_duration(&grow), Some(16));
        assert_eq!(mosaic(&grow, 0).unwrap().0.0, 2);
        assert_eq!(mosaic(&grow, 14).unwrap().0.0, 16);
        assert!(!mosaic(&grow, 15).unwrap().1);
        assert_eq!(mosaic(&grow, 30).unwrap().0.0, 16);
        assert_eq!(mosaic(&shrink, 15).unwrap().0, (1, 1));
        assert_eq!(mosaic_duration(&[0, 1, 0, 15]), Some(1));
        assert_eq!(mosaic_duration(&[0, 0, 0, 0]), None);
    }
}
