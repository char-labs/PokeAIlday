//! macOS `HGSSMoveScript`: overlay_07 battle-animation scripts, reduced to their control flow and particle
//! commands. Sounds are not played on Windows (spec P6), so sound waits take no time; sprite, background, clone
//! and picture commands are recorded only as tasks with a duration.

use super::{Program, Vector};
use serde::Deserialize;
use std::collections::HashMap;

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Command {
    pub offset: i64,
    pub opcode: i64,
    pub arguments: Vec<i64>,
    #[serde(default)]
    pub callback: Vec<Vec<i64>>,
    pub next_offset: i64,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Script {
    pub commands: Vec<Command>,
    #[serde(default)]
    pub target_range: Option<i64>,
}

impl Script {
    pub fn targets_actor(&self) -> bool {
        matches!(self.target_range, Some(16 | 32))
    }
}

#[derive(Clone, Debug, Default)]
pub struct Context {
    pub attacker_is_player: bool,
    pub animation_flags: i64,
    pub target_is_actor: bool,
}

#[derive(Clone, Debug)]
pub struct EmitterEvent {
    pub resource_index: i64,
    pub emitter_index: usize,
    pub slot: i64,
    pub frame: i64,
    pub position_mode: i64,
    pub projection_type: i64,
    pub mirror_y: bool,
    pub callback: Vec<Vec<i64>>,
    pub stop_frame: Option<i64>,
    pub manager_generation: i64,
    pub manager_order: i64,
}

#[derive(Clone, Debug, Default)]
pub struct TaskEvent {
    pub frame: i64,
    pub id: i64,
    pub arguments: Vec<i64>,
    pub duration: i64,
    pub sprite: bool,
    pub emitter_event_index: Option<usize>,
    /// Opcode 78's NCGR/NCLR/NCER/NANR ids (arguments 2…7), keying `HGSSMoveSpriteEffects`.
    pub sprite_resources: Vec<i64>,
    pub sprite_manager: i64,
    /// Opcode 80 stopped the sprite's manager on this frame.
    pub stop_frame: Option<i64>,
    /// Opcode 79's asset slot (task id -1).
    pub sprite_slot: i64,
}

#[derive(Clone, Debug, Default)]
pub struct Playback {
    pub emitters: Vec<EmitterEvent>,
    pub tasks: Vec<TaskEvent>,
    pub duration: i64,
    pub diagnostics: Vec<String>,
    pub completed: bool,
    /// Opcodes 16, 17, 18, 21 and 86 (34 as 16), for `HGSSMoveBackgrounds.sample`.
    pub backgrounds: Vec<super::backgrounds::Event>,
    /// Opcode 85's (frame, step count): the screen brightens and returns (`HGSSMoveScreenTracks`).
    pub brightness: Vec<(i64, i64)>,
    /// Pokepic swaps and BG2 picture copies (opcodes 31, 32, 61, 68, 69).
    pub pictures: Vec<super::picture_tasks::Event>,
    /// Opcodes 56–61 and 81–83 and the copy tasks, for `HGSSMoveCloneTracks.sample`.
    pub clones: Vec<super::clones::Event>,
}

/// `HGSSMoveFixedMath.increment`: FX_Div's 64/32 quotient with positive-half rounding.
pub fn increment(delta: i64, count: i64) -> i64 {
    let quotient = (delta << 32) / count.max(1);
    (quotient + (1 << 19)) >> 20
}

impl TaskEvent {
    /// Tasks 65/66/72 move their emitter: interpolate in DS pixels, then restore SPL units (172 per pixel).
    pub fn emitter_position(
        &self,
        global_frame: i64,
        actor: Vector,
        target: Vector,
        attacker_is_player: bool,
    ) -> Option<Vector> {
        let mut a = self.arguments.clone();
        a.resize(a.len().max(10), 0);
        let age = global_frame - self.frame;
        if age < 0 {
            return None;
        }
        let trig = |angle: i64, cosine: bool| {
            let index = ((angle & 65535) >> 4) & 4095;
            let radians = index as f64 * 2.0 * std::f64::consts::PI / 4096.0;
            (if cosine { radians.cos() } else { radians.sin() } * 4096.0).round() / 4096.0
        };
        let pixel = |v: f64| (v / 172.0) as i64;
        let linear = |start: i64, end: i64, count: i64, step: i64| {
            let inc = increment(end - start, count.max(1));
            ((start * 4096 + inc * count.min(step.max(0))) as f64 / 4096.0).floor() as i64
        };
        if self.id == 72 && self.arguments.len() >= 10 {
            let count = a[7].max(1);
            let step = count.min(age + 1);
            let (x0, x1) = (a[1] * 65535 / 360, a[2] * 65535 / 360);
            let (y0, y1) = (a[3] * 65535 / 360, a[4] * 65535 / 360);
            let x_angle = x0 + ((x1 - x0) / count) * step;
            let y_angle = y0 + ((y1 - y0) / count) * step;
            let center = if a[8] == 0 { actor } else { target };
            return Some(Vector::new(
                center.x + (trig(x_angle, false) * a[5] as f64).floor() * 172.0,
                center.y + (trig(y_angle, true) * a[6] as f64).floor() * 172.0,
                center.z,
            ));
        }
        if !(self.id == 65 || self.id == 66) || self.arguments.len() < 9 {
            // ponytail: task 73 (Fly's emitter path, `HGSSMoveFlyEmitterTracks`) is not ported; its emitter stays.
            return None;
        }
        let count = a[4].max(1);
        let packed = a[7] as u32;
        let last_write = packed & 65535;
        let previous_steps = (packed >> 16) as i64;
        let holds_initial = self.id == 65 && last_write != 0 && last_write != 255;
        let elapsed = if holds_initial {
            0
        } else {
            (age - if self.id == 65 { a[3].max(0) } else { 0 }).max(0)
        };
        let step = count.min(previous_steps + elapsed);
        let (start, end) = if a[6] == 1 {
            (target, actor)
        } else {
            (actor, target)
        };
        let sign = if attacker_is_player { 1 } else { -1 };
        let x = linear(pixel(start.x), pixel(end.x) + a[1] * sign, count, step);
        let mut y = linear(pixel(start.y), pixel(end.y) + a[2] * sign, count, step);
        if self.id == 66 && step > 0 {
            let angle = 0x3fff + ((0xbfff - 0x3fff) / count) * step;
            let repeats = 1 + (previous_steps + elapsed - count).max(0);
            y += (-(a[5] as f64) * trig(angle, true)).floor() as i64 * repeats;
        }
        let wave = if self.id == 65 && a[8] != 0 {
            let degrees = ((360 / count) * elapsed) % 360;
            super::sine(degrees * 65536 / 360)
        } else {
            0.0
        };
        Some(Vector::new(
            (x * 172) as f64,
            (y * 172) as f64 + wave,
            start.z,
        ))
    }
}

/// `HGSSMoveScript.taskDuration` for the tasks whose length is plain arithmetic.
// ponytail: tasks whose length comes from visual tracks not ported yet (clones, palette 33, sprites, …) take
// 0 frames; the script then moves on without waiting for them.
pub fn task_duration(id: i64, a: &[i64]) -> Option<i64> {
    let at = |i: usize| a.get(i).copied().unwrap_or(0);
    match id {
        13 => Some(33),
        49 => Some(33),
        76 => super::backgrounds::raster_duration(a),
        20 => Some(85),
        37 => Some(56),
        79 => Some(158),
        // ponytail: the script does not know the picture's foot distance; 22 is a typical one (move 91).
        67 => super::picture_tasks::crop_duration(a, 22.0),
        7 => Some(89),
        22 => Some(71),
        14 => Some(31),
        16 => Some(44),
        74 => Some(0),
        60 if a.len() >= 3 => Some(at(1).max(0) * at(2).max(0) + 1),
        65 if a.len() >= 5 => Some(at(3).max(0) + at(4).max(0) + 1),
        66 if a.len() >= 5 => Some(at(4).max(0) + 1),
        73 if a.len() >= 5 => Some(at(3).max(0) + at(4).max(0) + 2),
        72 if a.len() >= 8 => Some(at(7).max(0) + 1),
        34 if a.len() >= 5 => {
            let hold = if a.len() > 5 { at(5).max(0) } else { 0 };
            Some(at(2).max(1) * (2 * at(4).abs() * (at(1).max(0) + 1) + 4) + hold + 1)
        }
        68 if a.len() >= 4 => {
            let repeats = if a.len() > 4 { at(4).max(0) + 1 } else { 1 };
            Some((4 * at(2).max(1) * at(3).max(0) + 1) * repeats + 1)
        }
        52 | 57 if !a.is_empty() => Some((at(0) & 65535).max(0) + 2),
        17 | 26 | 32 | 35 | 38 | 55 | 56 | 58 | 59 | 63 | 69 | 70 | 75 | 80..=83 => {
            super::clones::duration(id, a)
        }
        78 => Some(if a.first() == Some(&0) {
            3
        } else {
            a.first().copied().unwrap_or(2).max(0) + 1
        }),
        _ => super::visuals::duration(id, a),
    }
}

const SIX_DIRECTION: [[i64; 6]; 6] = [
    [255, 1, 255, 255, 255, 255],
    [4, 255, 255, 255, 255, 255],
    [255, 255, 255, 3, 255, 1],
    [255, 255, 6, 255, 4, 255],
    [255, 255, 255, 1, 255, 2],
    [255, 255, 4, 255, 5, 255],
];

/// Runs `script` for its emitter and task events. `particle_end` simulates an event prefix and returns each
/// emitter's last frame (macOS `particleCompletion`).
pub fn playback(
    script: &Script,
    programs: &HashMap<i64, &Program>,
    mut context: Context,
    particle_end: &dyn Fn(&Playback) -> HashMap<usize, i64>,
    sprite_duration: &dyn Fn(&TaskEvent) -> Option<i64>,
) -> Playback {
    if script.targets_actor() {
        context.target_is_actor = true;
    }
    let attacker = if context.attacker_is_player { 0 } else { 1 };
    let target = if context.target_is_actor {
        attacker
    } else {
        1 - attacker
    };
    let instructions: HashMap<i64, &Command> =
        script.commands.iter().map(|c| (c.offset, c)).collect();
    let mut result = Playback::default();
    let (mut offset, mut frame, mut steps) = (0i64, 0i64, 0);
    let mut generations: HashMap<i64, i64> = HashMap::new();
    let mut manager_orders: HashMap<i64, i64> = HashMap::new();
    let mut handles: HashMap<i64, usize> = HashMap::new();
    let (mut slots, mut projection, mut mirrors) = (HashMap::new(), HashMap::new(), HashMap::new());
    let mut variables: HashMap<i64, i64> = HashMap::new();
    let mut loops: Vec<(i64, i64)> = Vec::new();
    let mut returns: Vec<i64> = Vec::new();
    let note = |result: &mut Playback, message: String| {
        if !result.diagnostics.contains(&message) {
            result.diagnostics.push(message);
        }
    };
    let end_frame = |event: &EmitterEvent| -> i64 {
        let Some(emitter) = programs
            .get(&event.resource_index)
            .and_then(|p| p.emitters.get(event.emitter_index))
        else {
            return event.frame;
        };
        let child = emitter
            .child
            .as_ref()
            .and_then(|c| c.get(3).copied())
            .unwrap_or(0);
        let end = event.frame + emitter.delay + emitter.life + emitter.particle_life + child + 2;
        event.stop_frame.unwrap_or(end).min(end)
    };
    let completion = |result: &Playback, frame: i64, retirement: bool, lag: i64| -> (i64, i64) {
        let ends = particle_end(result);
        let emitters = result
            .emitters
            .iter()
            .enumerate()
            .map(|(i, e)| {
                ends.get(&i).map_or_else(
                    || end_frame(e),
                    |&end| end + if e.stop_frame.is_none() { lag } else { 0 },
                )
            })
            .max()
            .unwrap_or(frame);
        let tasks = result
            .tasks
            .iter()
            .map(|t| {
                let linked = t.emitter_event_index.and_then(|l| ends.get(&l));
                match (linked, task_duration(t.id, &t.arguments)) {
                    (Some(&end), Some(travel)) => (t.frame + travel).max(end + 1),
                    _ => {
                        let end = t.frame + t.duration;
                        if retirement
                            && t.sprite
                            && [1, 7, 12, 19, 24].contains(&t.id)
                            && t.duration > 0
                        {
                            return end + 1;
                        }
                        if !retirement || t.sprite || t.duration <= 0 {
                            return end;
                        }
                        let palette = ![4, 16].contains(&t.arguments.first().copied().unwrap_or(0));
                        let observes = [
                            4, 5, 6, 10, 11, 13, 14, 15, 19, 20, 30, 31, 36, 50, 51, 53, 55, 60, 68,
                        ]
                        .contains(&t.id)
                            || (t.id == 34 && palette);
                        end + i64::from(observes)
                    }
                }
            })
            .max()
            .unwrap_or(frame);
        (emitters, tasks)
    };
    while steps < 20_000 && frame <= 3600 {
        let Some(command) = instructions.get(&offset) else {
            note(
                &mut result,
                format!("Invalid script target at word {offset}"),
            );
            break;
        };
        steps += 1;
        let args = &command.arguments;
        let arg = |i: usize| args.get(i).copied().unwrap_or(0);
        offset = command.next_offset;
        match command.opcode {
            0 => frame += (arg(0) & 255).max(0) + 2,
            1 => frame = frame.max(completion(&result, frame, true, 1).1),
            2 => loops.push((offset, arg(0) & 255)),
            3 => {
                if let Some((start, remaining)) = loops.pop()
                    && remaining > 1
                {
                    loops.push((start, remaining - 1));
                    offset = start;
                }
            }
            4 => {
                result.completed = true;
                let (emitters, tasks) = completion(&result, frame, false, 0);
                result.duration = frame.max(emitters).max(tasks);
                return result;
            }
            10 => {
                returns.push(offset);
                offset = command.offset + 1 + arg(0);
            }
            11 => {
                if let Some(back) = returns.pop() {
                    offset = back;
                }
            }
            12 => {
                variables.insert(arg(0), arg(1));
            }
            13 => {
                let arm = i64::from(context.animation_flags & 1 != 0);
                offset = command.offset + 1 + arm + arg(arm as usize);
            }
            14 => {
                if context.animation_flags == arg(0) {
                    offset = command.offset + 2 + arg(1);
                }
            }
            15 => offset = command.offset + 1 + arg(0),
            16..=18 | 21 | 86 => result.backgrounds.push(super::backgrounds::Event {
                frame,
                opcode: command.opcode,
                arguments: args.clone(),
                variables: variables.clone(),
            }),
            34 => {
                // The background group follows the target's side.
                let target_is_player = if context.target_is_actor {
                    context.attacker_is_player
                } else {
                    !context.attacker_is_player
                };
                result.backgrounds.push(super::backgrounds::Event {
                    frame,
                    opcode: 16,
                    arguments: vec![arg(if target_is_player { 1 } else { 0 }), 0],
                    variables: variables.clone(),
                });
            }
            // D374 starts the brightness task and returns to the script at once.
            85 => result.brightness.push((frame, arg(0))),
            31 | 32 | 68 | 69 => result.pictures.push(super::picture_tasks::Event {
                frame,
                opcode: command.opcode,
                args: args.to_vec(),
            }),
            19 | 20 => {
                if let Some(timing) = result
                    .backgrounds
                    .iter()
                    .rev()
                    .find(|b| [16, 18, 86].contains(&b.opcode))
                    .and_then(|b| {
                        super::backgrounds::timing(b, if command.opcode == 19 { 2 } else { 0 })
                            .map(|t| b.frame + t)
                    })
                {
                    frame = frame.max(timing);
                }
            }
            30 => {
                if variables.get(&arg(0)).copied().unwrap_or(0) == arg(1) {
                    offset = arg(2);
                }
            }
            45 => {
                let id = arg(0);
                let values: Vec<i64> = args.iter().skip(2).copied().collect();
                variables = values
                    .iter()
                    .take(10)
                    .enumerate()
                    .map(|(i, v)| (i as i64, *v))
                    .collect();
                let linked = [65, 66, 72, 73]
                    .contains(&id)
                    .then(|| handles.get(&values.first().copied().unwrap_or(0)).copied())
                    .flatten();
                if super::clones::is_event(id, &values) {
                    result.clones.push(super::clones::Event {
                        frame,
                        opcode: id,
                        args: values.clone(),
                        native: true,
                    });
                }
                let mut duration = task_duration(id, &values);
                if let (Some(l), Some(known)) = (linked, duration) {
                    duration = Some(known.max(end_frame(&result.emitters[l]) - frame));
                }
                result.tasks.push(TaskEvent {
                    frame,
                    id,
                    arguments: values,
                    duration: duration.unwrap_or(0),
                    sprite: false,
                    emitter_event_index: linked,
                    ..TaskEvent::default()
                });
            }
            46..=49 => {
                let slot = arg(0);
                let Some(&resource) = slots.get(&slot) else {
                    note(&mut result, format!("Missing SPA resource in slot {slot}"));
                    continue;
                };
                let Some(program) = programs.get(&resource) else {
                    note(&mut result, format!("Missing SPA resource {resource}"));
                    continue;
                };
                let mut emitter = arg(1);
                let mut mode = args.last().copied().unwrap_or(0);
                if command.opcode == 47 {
                    emitter = arg(2);
                    mode = arg(3);
                } else if command.opcode == 48 {
                    let table = SIX_DIRECTION[attacker][target];
                    if table == 255 {
                        continue;
                    }
                    emitter = arg(table as usize);
                } else if command.opcode == 49 {
                    // Four-direction emitters need double-battle positions.
                    continue;
                }
                let Ok(index) = usize::try_from(emitter) else {
                    continue;
                };
                if index >= program.emitters.len() {
                    note(
                        &mut result,
                        format!("Emitter {emitter} outside SPA {resource}"),
                    );
                    continue;
                }
                result.emitters.push(EmitterEvent {
                    resource_index: resource,
                    emitter_index: index,
                    slot,
                    frame,
                    position_mode: mode,
                    projection_type: *projection.get(&slot).unwrap_or(&1),
                    mirror_y: *mirrors.get(&slot).unwrap_or(&false),
                    callback: command.callback.clone(),
                    stop_frame: None,
                    manager_generation: *generations.get(&slot).unwrap_or(&0),
                    manager_order: *manager_orders.get(&slot).unwrap_or(&0),
                });
                handles.insert(
                    if command.opcode == 47 { arg(1) } else { 0 },
                    result.emitters.len() - 1,
                );
            }
            50 => frame = frame.max(completion(&result, frame, false, 1).0),
            51 => {
                slots.insert(arg(0), arg(1));
                *generations.entry(arg(0)).or_default() += 1;
                // sub_02014DB4 takes the first free of 16 global entries.
                manager_orders.remove(&arg(0));
                let free = (0..16)
                    .find(|o| !manager_orders.values().any(|v| v == o))
                    .unwrap_or(0);
                manager_orders.insert(arg(0), free);
                frame += 4;
            }
            53 => {
                for e in result.emitters.iter_mut() {
                    if e.slot == arg(0) && e.stop_frame.is_none() {
                        e.stop_frame = Some(frame);
                    }
                }
                slots.remove(&arg(0));
                manager_orders.remove(&arg(0));
            }
            62 => {
                projection.insert(arg(0), arg(1) & 255);
            }
            63 => {
                mirrors.insert(arg(0), arg(1) != 0);
            }
            64 => {
                let selected_player = if arg(0) == 0 || context.target_is_actor {
                    context.attacker_is_player
                } else {
                    !context.attacker_is_player
                };
                let arm = if selected_player { 0 } else { 1 };
                offset = command.offset + 2 + arm + arg(1 + arm as usize);
            }
            67 => variables.clear(),
            70 => offset = command.offset + 1 + arg(0),
            72 => {
                if context.target_is_actor {
                    offset = command.offset + 1 + arg(0);
                }
            }
            78 => {
                // A managed 2D sprite task; its length comes from the sprite catalog's NANR durations.
                let mut task = TaskEvent {
                    frame,
                    id: arg(1),
                    arguments: args.iter().skip(9).copied().collect(),
                    sprite: true,
                    sprite_resources: args.iter().skip(2).take(6).copied().collect(),
                    sprite_manager: arg(0),
                    ..TaskEvent::default()
                };
                task.duration = sprite_duration(&task).unwrap_or(0);
                result.tasks.push(task);
            }
            // An asset slot that native task 49 moves (`HGSSMoveAssetNativeTasks`).
            79 => result.tasks.push(TaskEvent {
                frame,
                id: -1,
                sprite: true,
                sprite_resources: args.iter().skip(2).take(6).copied().collect(),
                sprite_manager: arg(0),
                sprite_slot: arg(1),
                ..TaskEvent::default()
            }),
            80 => {
                for task in result
                    .tasks
                    .iter_mut()
                    .filter(|t| t.sprite && t.sprite_manager == arg(0) && t.stop_frame.is_none())
                {
                    task.stop_frame = Some(frame);
                }
            }
            56..=61 | 81..=83 => {
                if command.opcode == 61 {
                    result.pictures.push(super::picture_tasks::Event {
                        frame,
                        opcode: 61,
                        args: args.to_vec(),
                    });
                }
                result.clones.push(super::clones::Event {
                    frame,
                    opcode: command.opcode,
                    args: args.to_vec(),
                    native: false,
                });
            }
            // Branches on contest, reversed or double battles never apply to the app's single battles.
            33 | 71 | 87 => {}
            _ => {}
        }
    }
    let (emitters, tasks) = completion(&result, frame, false, 1);
    result.duration = frame.max(emitters).max(tasks);
    result
}
