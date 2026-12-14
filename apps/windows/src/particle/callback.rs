//! macOS `HGSSParticleCallback`: native single-battle initialisation callback 17 (`ov07_022215B4`), run once
//! when an emitter is created. Returns the camera selector for the scene.

use super::{Emitter, EmitterState, Vector};
use std::collections::HashMap;

pub struct Context {
    pub actor: Vector,
    pub target: Vector,
    pub actor_is_player: bool,
    pub target_is_actor: bool,
    pub actor_variants: HashMap<usize, Vector>,
    pub target_variants: HashMap<usize, Vector>,
}

pub struct Configuration {
    pub camera_selector: i64,
    pub camera_arguments: Option<Vec<i64>>,
}

const AXIS_CONSTANTS: [i64; 4] = [3176, 1960, -296, 0];

fn axis_table(key: i64) -> Option<[[i64; 3]; 2]> {
    Some(match key {
        1 => [[3776, 2112, 1532], [-4228, -2728, 1532]],
        8 => [[2408, 1248, 0], [-1544, -936, 0]],
        10 => [[1408, 1248, 0], [-1208, -936, 0]],
        12 => [[2528, 1588, 0], [-4264, -5056, 0]],
        14 => [[1952, 1096, 0], [-2016, -968, 0]],
        16 => [[3200, 1720, 0], [-3520, -1976, 0]],
        18 => [[1600, -64, 0], [-1856, -1608, 0]],
        20 => [[3584, 2048, 0], [-3392, -1776, 0]],
        24 => [[2864, 3752, 0], [-2944, 1456, 0]],
        _ => return None,
    })
}

fn position_table(key: i64) -> [[i64; 3]; 2] {
    match key {
        30 => [[-11020, -3488, 0], [10880, 7656, 0]],
        31 => [[-5760, -4352, 0], [9488, -1984, 0]],
        _ => [[-4608, -4480, 0], [7624, 2248, 0]],
    }
}

pub fn configure(
    emitter: &Emitter,
    blocks: &[Vec<i64>],
    context: &Context,
    state: &mut EmitterState,
) -> Configuration {
    let mut cursor = 0;
    let mut read = |count: usize| -> Option<Vec<i64>> {
        let block = blocks.get(cursor).filter(|b| b.len() == count)?;
        cursor += 1;
        Some(block.iter().map(|v| *v as i32 as i64).collect())
    };
    let Some(config) = read(6) else {
        return Configuration {
            camera_selector: 0,
            camera_arguments: None,
        };
    };
    let swapped = config[1] == 1 || config[1] == 3;
    let first_is_player = if swapped {
        !context.actor_is_player
    } else {
        context.actor_is_player
    };
    let (first, second) = if swapped {
        (context.target, context.actor)
    } else {
        (context.actor, context.target)
    };
    let (first_variants, second_variants) = if swapped {
        (&context.target_variants, &context.actor_variants)
    } else {
        (&context.actor_variants, &context.target_variants)
    };
    let sign = if first_is_player { 1.0 } else { -1.0 };
    let base = Vector::from_slice(&emitter.base_position);
    let position = |actor: bool, variant: usize| -> Vector {
        let variants = if actor {
            first_variants
        } else {
            second_variants
        };
        variants
            .get(&variant)
            .copied()
            .unwrap_or(if actor { first } else { second })
    };
    let mirrored = |v: Vector, absolute: bool, include_z: bool| {
        let f = if absolute { 1.0 } else { sign };
        Vector::new(v.x * f, v.y * f, v.z * if include_z { f } else { 1.0 })
    };
    let side = usize::from(!first_is_player);
    let selector = config[2];
    let origin = match selector {
        1 | 34 => position(true, 0),
        2 => position(false, 0),
        3 => read(4).map_or_else(Vector::default, |a| {
            mirrored(Vector::from_slice(&a[1..]), a[0] == 1, false)
        }),
        4 | 12 | 5 | 13 => {
            let offset = read(4).map_or_else(Vector::default, |a| {
                mirrored(Vector::from_slice(&a[1..]), a[0] == 1, true)
            });
            position(selector == 4 || selector == 12, 0) + offset
        }
        6 | 7 => position(selector == 6, 1),
        8 | 9 => position(selector == 8, 11),
        10 | 11 => position(selector == 10, 2),
        14..=27 => position(selector % 2 == 0, ((selector - 14) / 2 + 3) as usize),
        28 => Vector::new(11488.0, 0.0, 0.0),
        30..=32 => Vector::from_slice(&position_table(selector)[side]),
        33 => Vector::new(-5000.0, -6000.0, 0.0),
        100 | 101 => {
            let use_actor = selector == 100;
            let chosen = if use_actor == first_is_player { 0 } else { 1 };
            let mut offset = Vector::default();
            for index in 0..6 {
                if let Some(a) = read(4)
                    && index == chosen
                {
                    offset = mirrored(Vector::from_slice(&a[1..]), a[0] == 1, true);
                }
            }
            position(use_actor, 0) + offset
        }
        _ => state.position - base,
    };
    state.position = base + origin;
    let table = |key: i64| axis_table(key).map(|t| Vector::from_slice(&t[side]));
    match config[3] {
        1 | 2 => {
            state.axis = if context.target_is_actor {
                Vector::default()
            } else {
                table(1).unwrap_or_default()
            };
        }
        4 | 5 => state.axis = table(1).unwrap_or_default(),
        3 => state.axis = Vector::new(-800.0, 1200.0, 500.0),
        6 | 7 => {
            let factor = if first_is_player || AXIS_CONSTANTS[3] == 1 {
                1.0
            } else {
                -1.0
            };
            state.axis = Vector::from_slice(&AXIS_CONSTANTS[..3]).multiplied(factor);
        }
        8..=21 => state.axis = table(config[3] / 2 * 2).unwrap_or(state.axis),
        22 => state.axis = Vector::new(-3410.0, -2644.0, 0.0),
        24 => state.axis = table(24).unwrap_or(state.axis),
        25 => state.axis = Vector::new(-3440.0, 1952.0, 0.0),
        26 => {
            state.axis = if first_is_player {
                Vector::new(3776.0, 2112.0, 0.0)
            } else {
                Vector::new(-6000.0, -2200.0, 0.0)
            }
        }
        _ => {}
    }
    // Dispatch order follows ov07_022363D8.
    for (mask, kind, scalar) in [
        (2, 24, -1),
        (16, 26, -1),
        (32, 26, 4),
        (64, 27, 1),
        (128, 27, 2),
        (4096, 29, -1),
        (8192, 29, 4),
    ] {
        if config[4] & mask == 0 {
            continue;
        }
        let Some(a) = read(5) else { continue };
        let found = state.behavior_parameters.get(&kind).cloned().or_else(|| {
            emitter
                .behaviors
                .iter()
                .find(|b| b.first() == Some(&kind))
                .cloned()
        });
        // The source setter ignores a behaviour absent from the resource.
        let Some(mut behavior) = found.filter(|b| b.len() >= 4) else {
            continue;
        };
        let (command, absolute) = (a[0], a[1] == 1);
        if scalar >= 0 {
            let s = scalar as usize;
            if s >= behavior.len() {
                continue;
            }
            let f = if absolute { 1 } else { sign as i64 };
            let value = match command {
                0 => behavior[s] * f,
                1 => a[2] * f,
                _ => 0,
            };
            behavior[s] = if kind == 27 {
                value as u16 as i64
            } else {
                value as i16 as i64
            };
        } else {
            let mut value = match command {
                0 => mirrored(Vector::from_slice(&behavior[1..]), absolute, true),
                1 => mirrored(Vector::from_slice(&a[2..]), absolute, true),
                2 if kind != 24 => first,
                3 if kind != 24 => second,
                4 if kind == 29 && a[3] != 0 => Vector::new(
                    ((second.x as i64) * a[2] / a[3]) as f64,
                    ((second.y as i64) * a[2] / a[3]) as f64,
                    ((second.z as i64) * a[2] / a[3]) as f64,
                ),
                _ => Vector::default(),
            };
            // Gravity's direct mode returns before the relative-origin subtraction in 217B4.
            if kind == 26 {
                value = Vector::new(value.x - origin.x, value.y - origin.y, value.z);
            } else if kind != 24 || command != 1 {
                value = value - origin;
            }
            for (i, c) in [value.x, value.y, value.z].into_iter().enumerate() {
                behavior[i + 1] = if kind == 24 {
                    (c as i64) as i16 as i64
                } else {
                    c as i64
                };
            }
        }
        state.behavior_targets.remove(&kind);
        state.behavior_parameters.insert(kind, behavior);
    }
    let camera_arguments = if config[5] == 2 { read(4) } else { None };
    if config[0] == 1 || config[0] == 2 {
        let second_is_player = !first_is_player;
        let z = if config[0] == 1 {
            if second_is_player { 256 } else { -5120 }
        } else if second_is_player {
            0
        } else {
            -5376
        };
        state.position.z = base.z + z as f64;
    }
    Configuration {
        camera_selector: config[5],
        camera_arguments,
    }
}
