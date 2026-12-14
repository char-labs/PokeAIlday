//! `HGSSMoveCloneTracks`: the Pokémon-copy manager (root+0x13c), distinct from opcode 79's asset sprites.
//! Source: overlay07 D874/DA74/DAA0/D4B0/F7F0/DAF4 and 26F80/26F04.

use super::clone_tasks as tasks;
use super::script::{TaskEvent, increment};
use std::collections::BTreeMap;

/// A script opcode (56–61, 81–83) or a native task (opcode 45) that acts on the copies.
#[derive(Clone, Debug, PartialEq)]
pub struct Event {
    pub frame: i64,
    pub opcode: i64,
    pub args: Vec<i64>,
    pub native: bool,
}

/// A battler's picture: the original 80 × 80 picture centre in points, whether it shows its back, its foot
/// distance (DS pixels, `HGSSPokemonPictureMetadata.footDistance`) and shadow height.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    pub center: (f64, f64),
    pub back: bool,
    pub foot: Option<f64>,
    pub shadow: i64,
}

impl Pose {
    pub fn at(center: (f64, f64), back: bool) -> Pose {
        Pose {
            center,
            back,
            foot: None,
            shadow: 0,
        }
    }
}

/// One side's picture for `Effects::clones`: its centre before the move's offsets (points), foot distance
/// and shadow height (DS), and its y offset when it faces the other way (Role Play's target).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Battler {
    pub center: (f64, f64),
    pub foot: Option<f64>,
    pub shadow: i64,
    pub flipped_offset: Option<i64>,
}

#[derive(Clone, Copy, Debug)]
pub struct Context {
    pub actor_is_player: bool,
    pub actor: Pose,
    pub target: Pose,
    pub target_is_actor: bool,
    /// The target's picture y offset facing the actor (DS), for Role Play.
    pub facing: Option<i64>,
    pub seed: u32,
}

impl Context {
    fn pose(&self, actor: bool) -> Pose {
        if actor { self.actor } else { self.target }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Sample {
    pub slot: i64,
    /// Copies the actor's picture (else the target's).
    pub actor: bool,
    pub snapshot_frame: i64,
    pub snapshot_back: bool,
    pub resource: i64,
    pub center: (f64, f64),
    pub draw_priority: i64,
    pub bg_priority: i64,
    pub visible: bool,
    /// Masks a window instead of showing (Hyper Voice, Superpower, tasks 80–83).
    pub object_window: bool,
    pub tone: Option<i64>,
    /// (RGB555, amount) palette blend.
    pub tint: Option<(i64, f64)>,
    pub pivot: (f64, f64),
    pub scale: (f64, f64),
    pub animation_tick: i64,
    /// BLDALPHA (EVA, EVB); `None` is opaque.
    pub blend: Option<(i64, i64)>,
    /// MOSAIC block in DS pixels while OBJ mosaic is enabled.
    pub mosaic: Option<(i64, i64)>,
    /// A window (points) inside which the copy does not show.
    pub hidden: Option<tasks::Window>,
}

#[derive(Clone)]
struct Shake {
    event: Event,
    origin: (f64, f64),
    animation_tick: i64,
}

#[derive(Clone)]
struct Clone {
    sample: Sample,
    follows: bool,
    task_start: Option<i64>,
    hide_frame: Option<i64>,
    translucent: bool,
    window: Option<Event>,
    managed: Option<Event>,
    mimic_start: Option<i64>,
    orbit_start: Option<i64>,
    distortion_start: Option<i64>,
    affine: Option<Event>,
    palette: Option<Event>,
    special: Option<Event>,
    special_origin: Option<(f64, f64)>,
    mosaic: bool,
    shakes: Vec<Shake>,
    extra_draws: Vec<Sample>,
}

/// The game LCG state the reference capture holds when the player's Dark Void starts.
const CAPTURED_DARK_VOID_SEED: u32 = 0x02B3_2A14;

/// The native tasks recorded as copy events (`HGSSMoveScript` opcode 45).
pub fn is_event(id: i64, args: &[i64]) -> bool {
    [
        7, 8, 11, 17, 22, 23, 26, 32, 35, 38, 55, 56, 58, 59, 63, 69, 70, 75,
    ]
    .contains(&id)
        || (80..=83).contains(&id)
        || (id == 36 && !shake_slots(args).is_empty())
}

/// `HGSSMoveCloneTracks.duration` with the copy tasks' own lengths.
pub fn duration(id: i64, args: &[i64]) -> Option<i64> {
    match id {
        38 if args.len() >= 6 => Some((args[5] & 65535).max(0) + 2),
        75 if args.get(5).copied().unwrap_or(0) != 0 => tasks::dark_void_duration(args),
        75 if args.len() >= 5 => {
            if args[4] == 2 || args[4] == 3 {
                Some(0) // Doubles-only copies are hidden in singles.
            } else {
                (0..=255).contains(&args[1]).then(|| args[1].max(1))
            }
        }
        38 | 75 => None,
        _ => tasks::duration(id, args),
    }
}

/// Native 36: the high bit 512 selects packed managed entries in 323FC, not battler slots.
pub fn shake_slots(args: &[i64]) -> Vec<i64> {
    if args.len() < 5 || args[4] & 256 != 0 || args[4] & 512 == 0 {
        return Vec::new();
    }
    (0..[2, 4, 8, 16].iter().filter(|&&b| args[4] & b != 0).count() as i64).collect()
}

/// `HGSSMoveManagedShakeTracks.sample`: (offset in points, animation ticks).
fn shake(args: &[i64], tick: i64) -> Option<((f64, f64), i64)> {
    if args.len() < 5 || tick <= 0 {
        return None;
    }
    let age = tick - 1; // The first callback initialises the motion.
    let short = |v: i64| v as i16 as i64;
    let interval = short(args[2]).max(1);
    let actions = short(args[3]).max(0) * 4;
    let last = if actions > 0 {
        1 + (actions - 1) * interval
    } else {
        0
    };
    if age > last + 1 {
        return None;
    }
    let sign = if age >= 1 && age <= last {
        [1, 0, -1, 0][(((age - 1) / interval) % 4) as usize]
    } else {
        0
    };
    Some((
        (
            (short(args[0]) * sign * 2) as f64,
            (short(args[1]) * sign * 2) as f64,
        ),
        age.min(last),
    ))
}

/// `HGSSMoveCloneDistortion` (native 11, C780/C6A8/C610): (scale, x offset, EVA, EVB).
fn distortion(age: i64) -> ((f64, f64), f64, Option<(i64, i64)>) {
    if !(0..12).contains(&age) {
        return ((1.0, 1.0), 0.0, None);
    }
    let axis = |start: i64, end: i64, count: i64, tick: i64| {
        let (from, to) = (start * 256 / 10, end * 256 / 10);
        let delta = increment(to - from, count);
        ((from * 4096 + delta * count.min(tick)) >> 12) as f64 / 256.0
    };
    let (x, y) = if age <= 7 {
        (axis(10, 12, 7, age + 1), axis(10, 15, 7, age + 1))
    } else {
        (axis(12, 10, 4, age - 7), axis(15, 10, 4, age - 7))
    };
    let wobble = if age % 2 == 0 { 0.1 } else { -0.1 };
    (
        (x + wobble, y),
        [4.0, 0.0, -4.0, 0.0][(age % 4) as usize],
        Some((28, 15)),
    )
}

/// Native tasks whose callback draws the copy manager (root+0x138). Singles has no other pump, so a copy
/// reaches OAM only while one of these runs.
pub fn is_drawn(tasks: &[TaskEvent], frame: i64) -> bool {
    const DRAWING: [i64; 23] = [
        7, 8, 11, 17, 21, 22, 23, 26, 32, 35, 38, 39, 55, 58, 59, 69, 70, 75, 78, 80, 81, 82, 83,
    ];
    tasks.iter().any(|t| {
        if t.sprite || frame < t.frame || frame > t.frame + t.duration {
            return false;
        }
        match t.id {
            // 2AE14 draws on its ten stepping callbacks only (move 102 capture).
            58 => frame > t.frame && frame < t.frame + t.duration,
            // The managed affine task does not draw on its cleanup callback.
            35 => frame < t.frame + t.duration - 1,
            36 => !shake_slots(&t.arguments).is_empty(),
            id => DRAWING.contains(&id),
        }
    })
}

/// The copies on `frame`, by slot; `pose_at` gives the battlers' poses on an earlier frame.
// ponytail: the OBJ windows of 55, 56 and 80–83 are not drawn (those copies only mask), and a falling
// mosaic's torn first frame (line 28) is not reproduced.
pub fn samples(events: &[Event], frame: i64, pose_at: &dyn Fn(i64) -> Context) -> Vec<Sample> {
    let context = pose_at(frame);
    let mut clones: BTreeMap<i64, Clone> = BTreeMap::new();
    let mut alpha: Option<Event> = None;
    let mut mosaic: Option<Event> = None;
    let advance = |clones: &mut BTreeMap<i64, Clone>,
                   alpha: &Option<Event>,
                   mosaic: &Option<Event>,
                   time: i64| {
        let pose = |actor: bool, at: i64| pose_at(at).pose(actor);
        for (&slot, clone) in clones.iter_mut() {
            if let Some(event) = alpha.as_ref().filter(|_| clone.translucent) {
                let age = (time - event.frame).max(0);
                let a = &event.args;
                match event.opcode {
                    32 => {
                        let actor = pose(true, event.frame);
                        if let Some(b) =
                            tasks::destiny_bond(age, actor.foot).and_then(|v| v.into_iter().next())
                        {
                            clone.sample.blend = Some(b.blend);
                        }
                    }
                    55 => {
                        if let Some((ea, eb, _)) = tasks::hyper_voice(age) {
                            clone.sample.blend = Some((ea, eb));
                        }
                    }
                    59 => clone.sample.blend = Some((8, 8)),
                    17 | 23 | 26 => {
                        if let Some(m) = tasks::managed(
                            event.opcode,
                            a,
                            time - event.frame,
                            None,
                            context.actor_is_player,
                        )
                        .into_iter()
                        .next()
                        {
                            clone.sample.blend = m.blend;
                        }
                    }
                    70 => {}
                    _ => {
                        let steps = if event.opcode == 35 {
                            0
                        } else {
                            (a[5] & 65535).max(0)
                        };
                        // Task 38 steps on the frame it is created; the display shows that from the next frame.
                        let age =
                            steps.min(age + i64::from(event.opcode == 38 && time > event.frame));
                        let coefficient = |start: i64, end: i64| {
                            if steps <= 0 {
                                return start.max(0);
                            }
                            ((start * 4096 + increment(end - start, steps) * age) >> 12).max(0)
                        };
                        clone.sample.blend = Some(if event.opcode == 35 {
                            (a[1], 16 - a[1])
                        } else {
                            (coefficient(a[1], a[2]), coefficient(a[3], a[4]))
                        });
                    }
                }
            }
            if clone.follows {
                clone.sample.center = pose(clone.sample.actor, time).center;
            }
            if let Some(event) = clone.special.clone() {
                let age = (time - event.frame).max(0);
                match event.opcode {
                    75 => {
                        let origin = clone.special_origin.unwrap_or(clone.sample.center);
                        // The player-side capture shows every sink step one tick later.
                        let (sink, seed) = if context.actor_is_player {
                            ((age - 1).max(0), CAPTURED_DARK_VOID_SEED)
                        } else {
                            (age, context.seed)
                        };
                        if let Some((dy, visible, window)) =
                            tasks::dark_void(&event.args, sink, origin.1, seed)
                        {
                            let length = tasks::dark_void_duration(&event.args).unwrap_or(0);
                            clone.sample.center = (origin.0, origin.1 + dy);
                            clone.sample.visible = visible && age < length - 1;
                            clone.sample.hidden = window;
                            clone.sample.animation_tick = (age + 1).min(length - 1).max(0);
                        }
                    }
                    32 => {
                        let actor = pose(true, event.frame);
                        if let Some(b) = tasks::destiny_bond(age, actor.foot)
                            .and_then(|v| v.into_iter().nth(slot as usize))
                        {
                            let origin = pose(clone.sample.actor, event.frame).center;
                            clone.sample.center = (origin.0 + b.offset.0, origin.1 + b.offset.1);
                            clone.sample.scale = b.scale;
                            clone.sample.pivot = b.pivot;
                            clone.sample.visible = b.visible;
                            clone.sample.tint = Some((0, b.black as f64 / 16.0));
                            clone.sample.draw_priority = 100;
                            clone.sample.bg_priority = 1;
                        }
                    }
                    55 => {
                        if let Some((_, _, tick)) = tasks::hyper_voice(age) {
                            clone.sample.animation_tick = tick;
                        }
                    }
                    56 => {
                        if let Some(scale) = tasks::superpower_scale(age.min(1)) {
                            clone.sample.scale = (scale, scale);
                        }
                    }
                    59 => {
                        if let Some(offsets) = tasks::tail_glow((age - 1).clamp(0, 21))
                            && let Some(&dx) = offsets.get(slot as usize + 1)
                        {
                            let origin = pose(clone.sample.actor, event.frame).center;
                            clone.sample.center = (origin.0 + dx, origin.1);
                            clone.sample.tone = Some(196);
                            clone.sample.bg_priority = 2;
                        }
                    }
                    70 => {
                        if let Some(facing) = context.facing
                            && let Some(r) = tasks::role_play(
                                age.min(37),
                                context.actor_is_player,
                                pose(true, event.frame).center,
                                facing,
                            )
                        {
                            if slot == 0 {
                                clone.sample.center = r.center;
                                clone.sample.scale = r.scale;
                                clone.sample.visible = r.visible;
                                clone.sample.bg_priority = r.bg_priority;
                                clone.sample.draw_priority = 0;
                                clone.sample.tint = Some((32767, r.fade0 as f64 / 16.0));
                            } else if slot == 2 {
                                clone.sample.tint = Some((32767, r.fade2 as f64 / 16.0));
                            }
                        }
                    }
                    _ => {}
                }
            }
            if let Some(start) = clone.task_start {
                let end = clone.hide_frame.unwrap_or(time + 1);
                clone.sample.animation_tick = (time.min(end - 1) - start + 1).max(0);
            }
            if let Some(event) = &clone.managed
                && let Some(m) = tasks::managed(
                    event.opcode,
                    &event.args,
                    time - event.frame,
                    None,
                    context.actor_is_player,
                )
                .into_iter()
                .find(|m| m.slot == slot)
            {
                if let Some(scale) = m.scale {
                    clone.sample.scale = scale;
                }
                if let Some(offset) = m.offset {
                    let origin =
                        pose(m.source_actor.unwrap_or(clone.sample.actor), event.frame).center;
                    clone.sample.center = (origin.0 + offset.0, origin.1 + offset.1);
                }
                if let Some(hidden) = m.hidden {
                    clone.sample.visible = !hidden;
                }
            }
            if let Some(start) = clone.mimic_start {
                let target = pose(false, time);
                if let Some(m) = tasks::mimic(time - start, target.foot, target.shadow)
                    .and_then(|v| v.into_iter().nth(slot as usize))
                {
                    if let Some(scale) = m.scale {
                        clone.sample.scale = scale;
                    }
                    if let Some(dy) = m.y_offset {
                        clone.sample.center = (target.center.0, target.center.1 + dy);
                    }
                    if let Some(visible) = m.visible {
                        clone.sample.visible = visible;
                    }
                    clone.sample.draw_priority = m.draw_priority;
                    clone.sample.animation_tick = m.animation_tick;
                }
            }
            if let Some(start) = clone.orbit_start
                && let Some(orbit) =
                    tasks::managed(8, &[], time - start, None, context.actor_is_player)
                        .into_iter()
                        .find(|m| m.slot == slot)
            {
                let origin = pose(true, start).center;
                let offset = orbit.offset.unwrap_or((0.0, 0.0));
                clone.sample.center = (origin.0 + offset.0, origin.1 + offset.1);
                clone.sample.visible = orbit.hidden != Some(true);
                clone.sample.blend = orbit.blend;
            }
            if let Some(start) = clone.distortion_start {
                // The constructor prepares the copy; the next callback publishes it.
                if time < start + 14 {
                    clone.sample.visible = time > start;
                }
                let (scale, dx, blend) = distortion(time - start - 1);
                let origin = pose(clone.sample.actor, start).center;
                clone.sample.scale = scale;
                clone.sample.center = (origin.0 + dx, origin.1);
                clone.sample.blend = blend;
            }
            if let Some(event) = &clone.affine {
                let age = time - event.frame;
                if tasks::duration(35, &event.args).is_some_and(|d| age < d) {
                    // The constructor does not submit the copy; `is_drawn` covers retirement.
                    clone.sample.visible = age > 0;
                }
                let origin = pose(event.args[0] == 0, event.frame);
                if let Some(affine) = tasks::managed_frame(35, &event.args, age, origin.foot) {
                    if let Some(scale) = affine.scale {
                        clone.sample.scale = scale;
                    }
                    let offset = affine.offset.unwrap_or((0.0, 0.0));
                    clone.sample.center = (origin.center.0 + offset.0, origin.center.1 + offset.1);
                }
            }
            if let Some(event) = &clone.palette
                && let Some(palette) =
                    tasks::managed_frame(63, &event.args, time - event.frame, None)
            {
                clone.sample.tint = palette.tint;
            }
            // The first queued update follows the constructor before OBJ is displayed.
            if let Some(event) = mosaic.as_ref().filter(|_| clone.mosaic)
                && let Some((size, _)) = tasks::mosaic(&event.args, time - event.frame + 1)
            {
                clone.sample.mosaic = Some(size);
                // The rising task's cleanup frame is captured without the copy (move 144).
                if event.args[1] as i16 > 0
                    && tasks::mosaic_duration(&event.args) == Some(time - event.frame + 1)
                {
                    clone.sample.visible = false;
                }
            }
            if let Some(event) = &clone.window
                && let Some((tick, hidden)) =
                    tasks::window(event.opcode, &event.args, time - event.frame)
            {
                if hidden {
                    clone.sample.visible = false;
                }
                clone.sample.animation_tick = tick;
            }
            clone.extra_draws.clear();
            let mut drew = false;
            for state in &clone.shakes {
                let Some((offset, ticks)) = shake(&state.event.args, time - state.event.frame)
                else {
                    continue;
                };
                // Each native callback submits its own pose even when both use the same packed slot.
                if drew && clone.sample.visible {
                    clone.extra_draws.push(clone.sample.clone());
                }
                clone.sample.center = (state.origin.0 + offset.0, state.origin.1 + offset.1);
                clone.sample.animation_tick = state.animation_tick + ticks;
                drew = true;
            }
            if !drew && let Some(last) = clone.shakes.last().filter(|s| time > s.event.frame) {
                clone.sample.center = last.origin;
            }
            if clone.hide_frame.is_some_and(|end| time >= end) {
                clone.sample.visible = false;
                clone.task_start = None;
                clone.hide_frame = None;
            }
        }
    };
    // Script teardown (59/60) drops the copies before the same main tick's OAM build (move 425 capture).
    let shown = |e: &Event| {
        if !e.native && (e.opcode == 59 || e.opcode == 60) {
            e.frame - 1
        } else {
            e.frame
        }
    };
    let mut order: Vec<&Event> = events.iter().filter(|e| shown(e) <= frame).collect();
    order.sort_by_key(|e| e.frame);
    for event in order {
        advance(&mut clones, &alpha, &mosaic, event.frame);
        let args = &event.args;
        let at = |i: usize| args.get(i).copied().unwrap_or(0);
        if event.native {
            match event.opcode {
                // GhostTracks renders these same source slots.
                7 | 22 => {
                    for slot in 0..if event.opcode == 7 { 4 } else { 3 } {
                        clones.remove(&slot);
                    }
                    continue;
                }
                36 => {
                    for slot in shake_slots(args) {
                        if let Some(clone) = clones.get_mut(&slot) {
                            let (origin, animation_tick) =
                                (clone.sample.center, clone.sample.animation_tick);
                            clone.shakes.push(Shake {
                                event: event.clone(),
                                origin,
                                animation_tick,
                            });
                        }
                    }
                }
                32 | 55 | 56 | 59 | 70 => {
                    if event.opcode != 56 {
                        alpha = Some(event.clone());
                    }
                    let selected: &[i64] = match event.opcode {
                        32 => &[0, 1, 2, 3],
                        55 | 59 => &[0, 1],
                        56 => &[0],
                        _ => &[0, 2],
                    };
                    for slot in selected {
                        if let Some(clone) = clones.get_mut(slot) {
                            clone.special = Some(event.clone());
                            clone.translucent |= event.opcode != 56;
                        }
                    }
                    if (event.opcode == 55 || event.opcode == 56)
                        && let Some(clone) = clones.get_mut(&0)
                    {
                        clone.sample.object_window = true;
                        clone.translucent = false;
                    }
                }
                80..=83 if tasks::window_duration(event.opcode, args).is_some() => {
                    for slot in 0..3 {
                        if let Some(clone) = clones.get_mut(&slot) {
                            match slot {
                                0 => clone.sample.bg_priority = 2,
                                1 => {
                                    clone.sample.bg_priority = 2;
                                    clone.sample.object_window = true;
                                }
                                _ => clone.sample.visible = false,
                            }
                            clone.window = Some(event.clone());
                        }
                    }
                }
                17 | 23 | 26 => {
                    alpha = Some(event.clone());
                    if let Some(clone) = clones.get_mut(&0) {
                        clone.translucent = true;
                        clone.managed = Some(event.clone());
                    }
                }
                69 if args.len() >= 4 => {
                    mosaic = Some(event.clone());
                    if let Some(clone) = clones.get_mut(&args[0]) {
                        clone.mosaic = true;
                    }
                }
                58 => {
                    for slot in 0..3 {
                        if let Some(clone) = clones.get_mut(&slot) {
                            clone.mimic_start = Some(event.frame);
                        }
                    }
                }
                8 => {
                    for slot in 0..2 {
                        if let Some(clone) = clones.get_mut(&slot) {
                            clone.orbit_start = Some(event.frame);
                        }
                    }
                }
                35 if args.len() >= 8 => {
                    alpha = Some(event.clone());
                    if let Some(clone) = clones.get_mut(&args[7]) {
                        clone.affine = Some(event.clone());
                        clone.translucent = true;
                        clone.sample.draw_priority = 100;
                        clone.sample.bg_priority = 1;
                    }
                }
                63 if args.len() >= 6 && args[0] & 30 != 0 => {
                    // 323FC packs selected entries from slot 0; 25838 fades its first palette.
                    let Some(first) = clones.get(&0).map(|c| (c.sample.resource, c.sample.actor))
                    else {
                        continue;
                    };
                    for clone in clones.values_mut() {
                        if (clone.sample.resource, clone.sample.actor) == first {
                            clone.palette = Some(event.clone());
                        }
                    }
                }
                11 => {
                    if let Some(clone) = clones.get_mut(&0) {
                        clone.distortion_start = Some(event.frame);
                        clone.sample.draw_priority = 100;
                        clone.sample.bg_priority = 1;
                    }
                }
                38 if args.len() >= 6 => {
                    alpha = Some(event.clone());
                    for (slot, clone) in clones.iter_mut() {
                        if (0..63).contains(slot) && args[0] & (1 << slot) != 0 {
                            clone.translucent = true;
                        }
                    }
                }
                75 => {
                    let Some(length) = duration(75, args) else {
                        continue;
                    };
                    let Some(clone) = clones.get_mut(&at(0)) else {
                        continue;
                    };
                    if at(2) != 255 {
                        let Some(&priority) = [0, 1, 3, 1].get(at(2) as usize) else {
                            continue;
                        };
                        clone.sample.bg_priority = priority;
                    }
                    if at(3) != 255 {
                        clone.sample.draw_priority = at(3);
                    }
                    if length == 0 {
                        clone.sample.visible = false;
                    } else {
                        if at(5) != 0 {
                            clone.special = Some(event.clone());
                            clone.special_origin = Some(clone.sample.center);
                        }
                        clone.task_start = Some(event.frame);
                        // The copy is still drawn on its last counter callback (move 461 tick 111).
                        clone.hide_frame = Some(event.frame + length);
                    }
                    continue;
                }
                _ => continue,
            }
            advance(&mut clones, &alpha, &mosaic, event.frame);
            continue;
        }
        match event.opcode {
            56 | 59 => clones.clear(),
            58 if args.len() == 4 && (0..5).contains(&args[2]) => {
                let actor = match args[0] {
                    0 | 2 => true,
                    1 | 3 => context.target_is_actor,
                    // D3CC: absent position types 4/5 fall back to battler 0 in singles.
                    4 | 6 | 7 => context.actor_is_player,
                    5 => !context.actor_is_player,
                    _ => continue,
                };
                let snapshot = pose_at(event.frame).pose(actor);
                let sample = Sample {
                    slot: args[2],
                    actor,
                    snapshot_frame: event.frame,
                    snapshot_back: snapshot.back,
                    resource: args[3],
                    center: snapshot.center,
                    draw_priority: 100,
                    bg_priority: 1,
                    visible: true,
                    object_window: false,
                    mosaic: None,
                    hidden: None,
                    tone: None,
                    tint: None,
                    pivot: (0.0, 0.0),
                    scale: (1.0, 1.0),
                    animation_tick: 0,
                    blend: None,
                };
                clones.insert(
                    args[2],
                    Clone {
                        sample,
                        follows: args[1] == 1,
                        task_start: None,
                        hide_frame: None,
                        translucent: false,
                        window: None,
                        managed: None,
                        mimic_start: None,
                        orbit_start: None,
                        distortion_start: None,
                        affine: None,
                        palette: None,
                        special: None,
                        special_origin: None,
                        mosaic: false,
                        shakes: Vec::new(),
                        extra_draws: Vec::new(),
                    },
                );
            }
            60 => {
                clones.remove(&at(0));
            }
            61 => {
                if let Some(clone) = clones.get_mut(&at(0)) {
                    clone.follows = false;
                }
            }
            81 if args.len() == 2 => {
                if let Some(clone) = clones.get_mut(&args[0]) {
                    clone.sample.visible = args[1] != 0;
                }
            }
            // DAF4 clears drawFlag before its doubles-only priority/draw branch.
            82 if args.len() == 3 => {
                if let Some(clone) = clones.get_mut(&args[2]) {
                    clone.sample.visible = false;
                }
            }
            _ => {}
        }
    }
    advance(&mut clones, &alpha, &mosaic, frame);
    // Odor Sleuth capture: a pose submitted by an earlier callback is composited in front of every copy,
    // the last pose behind the other copies.
    clones
        .into_values()
        .flat_map(|clone| {
            if clone.extra_draws.is_empty() {
                return vec![clone.sample];
            }
            let mut last = clone.sample;
            last.draw_priority += 1;
            std::iter::once(last)
                .chain(clone.extra_draws.into_iter().rev())
                .collect()
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn context() -> Context {
        Context {
            actor_is_player: true,
            actor: Pose::at((128.0, 220.0), true),
            target: Pose::at((384.0, 120.0), false),
            target_is_actor: false,
            facing: None,
            seed: 0,
        }
    }

    fn event(frame: i64, opcode: i64, args: &[i64]) -> Event {
        Event {
            frame,
            opcode,
            args: args.to_vec(),
            native: false,
        }
    }

    fn native(frame: i64, opcode: i64, args: &[i64]) -> Event {
        Event {
            native: true,
            ..event(frame, opcode, args)
        }
    }

    fn at(events: &[Event], frame: i64) -> Vec<Sample> {
        samples(events, frame, &|_| context())
    }

    /// `native38InterpolatesIndependentHardwareCoefficientsAndPersists`.
    #[test]
    fn native_38_steps_both_coefficients() {
        let events = [
            event(0, 58, &[0, 0, 0, 0]),
            event(0, 58, &[1, 0, 1, 0]),
            native(2, 38, &[1, 16, 0, 7, 15, 4]),
        ];
        assert_eq!(duration(38, &events[2].args), Some(6));
        let first = at(&events, 2);
        assert_eq!((first[0].blend, first[1].blend), (Some((16, 7)), None));
        assert_eq!(at(&events, 3)[0].blend, Some((8, 11)));
        assert_eq!(at(&events, 40)[0].blend, Some((0, 15)));
    }

    /// `snapshotDoesNotFollowMovementUnlessRequested` and `stopFollowerFreezesCenterAndDeletionIsSeparate`.
    #[test]
    fn copies_follow_only_when_asked() {
        let moving = |time: i64| Context {
            actor: Pose::at((time as f64, 220.0), true),
            ..context()
        };
        let still = samples(&[event(2, 58, &[0, 0, 1, 3])], 20, &moving);
        assert_eq!(
            (
                still[0].center.0,
                still[0].snapshot_frame,
                still[0].resource
            ),
            (2.0, 2, 3)
        );
        assert!(
            still[0].snapshot_back && still[0].draw_priority == 100 && still[0].bg_priority == 1
        );
        let events = [
            event(0, 58, &[0, 1, 0, 0]),
            event(5, 61, &[0]),
            event(9, 60, &[0]),
        ];
        assert_eq!(samples(&events, 7, &moving)[0].center.0, 5.0);
        assert!(samples(&events, 8, &moving).is_empty());
    }

    /// `cloneVisibilityUsesIndependentGraphAndManagerFreeIsImmediate`.
    #[test]
    fn visibility_commands_and_teardown() {
        let events = [
            event(0, 58, &[1, 0, 4, 0]),
            event(2, 82, &[2, 0, 4]),
            event(3, 81, &[4, 1]),
            event(5, 59, &[]),
        ];
        assert_eq!(at(&events, 1).len(), 1);
        assert!(!at(&events, 2)[0].visible);
        assert!(at(&events, 3)[0].visible);
        assert!(at(&events, 4).is_empty());
    }

    /// `basicTask75TicksThenHidesWithoutMovingSnapshot`.
    #[test]
    fn task_75_ticks_then_hides() {
        let args = [0, 3, 2, 20, 0];
        assert_eq!(duration(75, &args), Some(3));
        let events = [event(0, 58, &[0, 0, 0, 0]), native(1, 75, &args)];
        let running = &at(&events, 2)[0];
        assert!(running.visible && running.animation_tick == 2);
        assert_eq!((running.bg_priority, running.draw_priority), (3, 20));
        assert_eq!(running.center, context().actor.center);
        assert!(at(&events, 3)[0].visible);
        assert!(!at(&events, 4)[0].visible);
        assert_eq!(duration(75, &[0, 30, 0, 0, 2]), Some(0));
    }

    /// `singleBattleSelectorsUseSourcePartnerAndMissingTypeFallbacks`.
    #[test]
    fn selectors_fall_back_in_singles() {
        let c = context();
        let enemy = Context {
            actor_is_player: false,
            actor: c.target,
            target: c.actor,
            ..c
        };
        let events = [event(0, 58, &[4, 0, 0, 0]), event(0, 58, &[6, 0, 1, 1])];
        let result = samples(&events, 0, &|_| enemy);
        assert_eq!(result.len(), 2);
        assert!(!result[0].actor && result[0].snapshot_back);
        assert!(!result[1].actor);
    }

    /// `managedShakePacksSelectedCopiesAndTicksWhileHoldingOffset` and the overlapping-shake case.
    #[test]
    fn managed_shakes_move_the_packed_copies() {
        let c = context();
        let events = [
            event(0, 58, &[0, 0, 0, 4]),
            event(0, 58, &[1, 0, 1, 5]),
            native(1, 36, &[3, 2, 2, 1, 520]),
        ];
        let first = at(&events, 3);
        assert_eq!(
            first[0].center,
            (c.actor.center.0 + 6.0, c.actor.center.1 + 4.0)
        );
        assert_eq!(
            (first[0].animation_tick, first[1].center),
            (1, c.target.center)
        );
        let held = &at(&events, 4)[0];
        assert_eq!((held.center, held.animation_tick), (first[0].center, 2));
        let negative = &at(&events, 7)[0];
        assert_eq!(
            (negative.center.0, negative.animation_tick),
            (c.actor.center.0 - 6.0, 5)
        );
        let finish = &at(&events, 10)[0];
        assert_eq!((finish.center, finish.animation_tick), (c.actor.center, 7));
        assert_eq!(shake_slots(&[3, 2, 1, 1, 526]), vec![0, 1, 2]);
        assert!(shake_slots(&[3, 2, 1, 1, 770]).is_empty());

        let both = [
            event(0, 58, &[0, 0, 0, 4]),
            native(0, 36, &[-20, 0, 1, 10, 514]),
            native(0, 36, &[20, 0, 1, 10, 516]),
        ];
        let x: Vec<f64> = at(&both, 2).iter().map(|s| s.center.0).collect();
        assert_eq!(x, vec![c.actor.center.0 + 40.0, c.actor.center.0 - 40.0]);
    }

    /// `copyIsOnlyDrawnWhileADrawingNativeTaskRuns`.
    #[test]
    fn copies_draw_only_while_a_pump_runs() {
        let task = |frame, id, duration, sprite| TaskEvent {
            frame,
            id,
            duration,
            sprite,
            ..TaskEvent::default()
        };
        let tasks = [
            task(10, 35, 5, false),
            task(0, 40, 100, false),
            task(0, 35, 100, true),
        ];
        assert!(!is_drawn(&tasks, 9));
        assert!(is_drawn(&tasks, 10));
        assert!(is_drawn(&tasks, 13));
        assert!(!is_drawn(&tasks, 14));
    }

    /// Native 11 stretches the copy and holds it translucent (C780).
    #[test]
    fn distortion_stretches_and_returns() {
        assert_eq!(distortion(-1), ((1.0, 1.0), 0.0, None));
        let ((x, y), dx, blend) = distortion(0);
        assert!(
            (x - (263.0 / 256.0 + 0.1)).abs() < 1e-9
                && y > 1.0
                && dx == 4.0
                && blend == Some((28, 15))
        );
        assert_eq!(distortion(11).0.1, 1.0);
    }

    /// `destinyBondBindsExistingCopiesAndRetainsImageSnapshots`.
    #[test]
    fn destiny_bond_binds_the_copies() {
        let c = Context {
            actor: Pose {
                foot: Some(30.0),
                shadow: 18,
                ..context().actor
            },
            ..context()
        };
        let events = [
            event(0, 58, &[0, 0, 0, 7]),
            event(0, 58, &[1, 0, 1, 8]),
            native(1, 32, &[]),
        ];
        let result = samples(&events, 26, &|_| c);
        assert!(result[0].resource == 7 && result[0].actor);
        assert!(result[1].resource == 8 && !result[1].actor);
        assert!(!result[0].visible && result[1].visible);
        assert_eq!(result[1].pivot, (0.0, 80.0));
        assert_eq!(result[1].center.1, c.target.center.1 - 112.0);
        assert!(result.iter().all(|s| s.blend == Some((8, 8))));
    }

    /// `tailGlowMovesExistingCopiesAndTintsTheirSharedPalette`.
    #[test]
    fn tail_glow_moves_the_copies() {
        let events = [
            event(0, 58, &[0, 0, 0, 2]),
            event(0, 58, &[0, 0, 1, 3]),
            native(2, 59, &[]),
        ];
        let s = at(&events, 9);
        assert_eq!(s[0].center.0, context().actor.center.0 + 96.0);
        assert!(s[1].center.0 < s[0].center.0);
        assert!(
            s.iter()
                .all(|x| x.tone == Some(196) && x.bg_priority == 2 && x.blend == Some((8, 8)))
        );
    }

    /// `objectWindowNativeCopiesNeverBecomeOrdinaryVisibleArtworkAtCleanup`.
    #[test]
    fn window_copies_stay_windows() {
        let create = [event(0, 58, &[0, 0, 0, 2]), event(0, 58, &[0, 0, 1, 3])];
        let voice = at(&[create.to_vec(), vec![native(1, 55, &[])]].concat(), 200);
        assert!(voice[0].object_window && !voice[1].object_window);
        assert_eq!(voice[1].blend, Some((16, 2)));
        let power = at(&[create.to_vec(), vec![native(1, 56, &[])]].concat(), 10);
        assert!(
            power[0].object_window && power[0].scale.0 == f64::from(f32::from_bits(0x3f99_999a))
        );
        assert_eq!(power[1].scale, (1.0, 1.0));
    }

    /// `rolePlayRequiresTargetFacingOffsetAndPreservesCopyIdentity`.
    #[test]
    fn role_play_moves_the_target_copy() {
        let c = Context {
            facing: Some(6),
            ..context()
        };
        let events = [
            event(0, 58, &[1, 0, 0, 9]),
            event(0, 58, &[0, 0, 1, 10]),
            event(0, 58, &[0, 0, 2, 11]),
            native(1, 70, &[]),
        ];
        let start = samples(&events, 1, &|_| c);
        assert!(start[0].resource == 9 && !start[0].actor);
        assert_eq!((start[0].center.1, start[0].draw_priority), (236.0, 0));
        assert!(!samples(&events, 30, &|_| c)[0].visible);
    }

    /// `darkVoidSubtypeSinksExistingSnapshotAndHidesAtExactTaskCompletion`.
    #[test]
    fn dark_void_sinks_the_copy() {
        let args = [0, 60, 255, 255, 0, 1, 1];
        let events = [event(0, 58, &[1, 0, 0, 7]), native(1, 75, &args)];
        let early = &at(&events, 25)[0];
        assert!(early.resource == 7 && early.snapshot_frame == 0 && early.visible);
        assert_eq!(early.center.1, context().target.center.1 + 40.0);
        assert!(!at(&events, 60)[0].visible);
        assert_eq!(duration(75, &args), Some(60));
    }

    /// `mosaicRegisterIsSharedByEveryPreviouslyEnabledCopy`.
    #[test]
    fn mosaic_register_is_shared() {
        let events = [
            event(0, 58, &[0, 0, 0, 0]),
            event(0, 58, &[0, 0, 1, 1]),
            native(0, 69, &[0, 1, 0, 0]),
            native(5, 69, &[1, -1, 15, 15]),
        ];
        let first = at(&events, 0);
        assert_eq!((first[0].mosaic, first[1].mosaic), (Some((3, 3)), None));
        assert!(at(&events, 5).iter().all(|s| s.mosaic == Some((14, 14))));
        assert!(at(&events, 30).iter().all(|s| s.mosaic == Some((1, 1))));
    }
}
