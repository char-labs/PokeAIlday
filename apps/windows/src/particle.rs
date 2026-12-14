//! The original SPL particle engine, ported from macOS `HGSSParticleSimulation`, `HGSSParticleCamera` and
//! `HGSSParticleProjection` (pret/pokeheartgold e1d5a460). Coordinates stay in Nitro's 20.12 fixed-point units
//! (held in `f64` like the Swift code, so every `floor` and truncation matches) until projection.

pub mod backgrounds;
pub mod callback;
pub mod clone_tasks;
pub mod clones;
pub mod moves;
pub mod picture_tasks;
pub mod raster;
pub mod script;
pub mod sprites;
#[cfg(test)]
mod tests;
pub mod visuals;

use serde::Deserialize;
use std::collections::HashMap;
use std::sync::OnceLock;

/// One SPA emitter resource (`HGSSOriginalMoveEffects.Emitter`).
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Emitter {
    pub texture: i64,
    pub delay: i64,
    pub life: i64,
    pub particle_life: i64,
    pub scale: f64,
    pub alpha: f64,
    pub interval: i64,
    pub flags: i64,
    pub color: i64,
    pub emission_count: f64,
    pub color_curve: Option<Vec<i64>>,
    pub scale_curve: Option<Vec<i64>>,
    pub alpha_curve: Option<Vec<i64>>,
    pub texture_frames: Option<Vec<i64>>,
    pub texture_step: Option<i64>,
    pub base_position: Vec<i64>,
    pub radius: i64,
    pub length: i64,
    pub axis: Vec<i64>,
    pub velocity_position: i64,
    pub velocity_axis: i64,
    pub aspect_ratio: i64,
    pub rotation: Vec<i64>,
    pub attenuation: Vec<i64>,
    pub air_resistance: i64,
    pub loop_frames: i64,
    pub scale_flags: i64,
    pub texture_flags: i64,
    pub alpha_flags: i64,
    pub polygon_offset: Vec<i64>,
    pub scale_direction: i64,
    pub flip_s: bool,
    pub flip_t: bool,
    pub behaviors: Vec<Vec<i64>>,
    pub child: Option<Vec<i64>>,
    pub child_texture: Option<Vec<i64>>,
    pub dbb_scale: i64,
    pub tile_s: i64,
    pub tile_t: i64,
    pub face_emitter: bool,
}

/// One SPA resource: its texture names and emitters.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Program {
    pub textures: Vec<String>,
    #[serde(default)]
    pub texture_parameters: Option<Vec<i64>>,
    pub emitters: Vec<Emitter>,
}

/// `FX_MUL`, rounded.
pub fn fixed_multiply(a: f64, b: f64) -> f64 {
    (((a as i64) * (b as i64) + 2048) >> 12) as f64
}

pub fn integer_square_root(value: u64) -> u64 {
    if value == 0 {
        return 0;
    }
    let mut root = (value as f64).sqrt() as u64;
    while root > value / root {
        root -= 1;
    }
    while root < value / (root + 1) {
        root += 1;
    }
    root
}

/// Nitro's 4096-entry table, indexed in steps of 16.
fn sine_table() -> &'static [f64] {
    static TABLE: OnceLock<Vec<f64>> = OnceLock::new();
    TABLE.get_or_init(|| {
        (0..4096)
            .map(|i| ((i as f64 * 2.0 * std::f64::consts::PI / 4096.0).sin() * 4096.0).round())
            .collect()
    })
}

pub fn sine(index: i64) -> f64 {
    sine_table()[((index & 65535) >> 4) as usize]
}

pub fn cosine(index: i64) -> f64 {
    sine(index + 16384)
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Vector {
    pub x: f64,
    pub y: f64,
    pub z: f64,
}

impl std::ops::Add for Vector {
    type Output = Vector;
    fn add(self, b: Vector) -> Vector {
        Vector::new(self.x + b.x, self.y + b.y, self.z + b.z)
    }
}

impl std::ops::Sub for Vector {
    type Output = Vector;
    fn sub(self, b: Vector) -> Vector {
        Vector::new(self.x - b.x, self.y - b.y, self.z - b.z)
    }
}

impl Vector {
    pub const fn new(x: f64, y: f64, z: f64) -> Vector {
        Vector { x, y, z }
    }

    pub fn from_slice(values: &[i64]) -> Vector {
        let at = |i: usize| values.get(i).copied().unwrap_or(0) as f64;
        Vector::new(at(0), at(1), at(2))
    }

    pub fn multiplied(self, value: f64) -> Vector {
        Vector::new(
            (self.x * value).floor(),
            (self.y * value).floor(),
            (self.z * value).floor(),
        )
    }

    /// `VEC_Normalize`: integer division and square root, then the original rounded shift.
    pub fn normalized(self) -> Vector {
        let (xi, yi, zi) = (self.x as i64, self.y as i64, self.z as i64);
        let squared = xi
            .wrapping_mul(xi)
            .wrapping_add(yi.wrapping_mul(yi))
            .wrapping_add(zi.wrapping_mul(zi));
        if squared <= 0 {
            return Vector::default();
        }
        let root = integer_square_root((squared as u64) << 2) as i64;
        let factor = ((1i64 << 56) / squared).wrapping_mul(root);
        let component = |v: i64| (factor.wrapping_mul(v).wrapping_add(1 << 44) >> 45) as f64;
        Vector::new(component(xi), component(yi), component(zi))
    }

    pub fn fx_multiplied(self, value: f64) -> Vector {
        Vector::new(
            fixed_multiply(self.x, value),
            fixed_multiply(self.y, value),
            fixed_multiply(self.z, value),
        )
    }

    pub fn dot(self, o: Vector) -> f64 {
        (((self.x as i64) * (o.x as i64)
            + (self.y as i64) * (o.y as i64)
            + (self.z as i64) * (o.z as i64)
            + 2048)
            >> 12) as f64
    }

    pub fn cross(self, o: Vector) -> Vector {
        let c = |a: f64, b: f64, c: f64, d: f64| {
            (((a as i64) * (b as i64) - (c as i64) * (d as i64) + 2048) >> 12) as f64
        };
        Vector::new(
            c(self.y, o.z, self.z, o.y),
            c(self.z, o.x, self.x, o.z),
            c(self.x, o.y, self.y, o.x),
        )
    }
}

/// SPL's linear congruential generator.
#[derive(Clone, Copy, Debug)]
pub struct Random {
    pub state: u32,
}

impl Random {
    pub fn bits(&mut self, count: u32) -> u32 {
        self.state = self
            .state
            .wrapping_mul(0x5eed_f715)
            .wrapping_add(0x1b0c_b173);
        if count == 0 {
            0
        } else {
            self.state >> (32 - count)
        }
    }

    pub fn range(&mut self, value: f64) -> f64 {
        (value * (self.bits(9) as i64 - 256) as f64 / 256.0).floor()
    }

    pub fn scaled(&mut self, value: f64, attenuation: i64, double: bool) -> f64 {
        let random = self.bits(8) as i64;
        let multiplier = if double {
            255 + attenuation - ((attenuation * random) >> 7)
        } else {
            255 - ((attenuation * random) >> 8)
        };
        (value * multiplier as f64 / 256.0).floor()
    }

    pub fn direction(&mut self, planar: bool) -> Vector {
        fn component(bits: u32) -> f64 {
            (((bits << 8) as i32) >> 8) as f64
        }
        let x = component(self.bits(24));
        let y = component(self.bits(24));
        let z = if planar {
            0.0
        } else {
            component(self.bits(24))
        };
        Vector::new(x, y, z).normalized()
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Particle {
    pub position: Vector,
    pub velocity: Vector,
    pub age: i64,
    pub life: i64,
    pub scale: f64,
    pub rotation: f64,
    pub angular_velocity: f64,
    pub texture: i64,
    pub color: i64,
    pub alpha: f64,
    pub loop_offset: i64,
    pub is_child: bool,
    pub animated_scale: f64,
    pub animated_alpha: f64,
    pub emitter_position: Vector,
    pub polygon_id: i64,
}

impl Particle {
    pub fn opacity(&self) -> f64 {
        (((self.alpha * 31.0) as i64 * ((self.animated_alpha * 31.0) as i64 + 1)) >> 5) as f64
            / 31.0
    }
}

/// One emitter created by a script or scene.
#[derive(Clone, Debug, Default)]
pub struct EmitterInstance {
    pub program_index: i64,
    pub manager_slot: i64,
    pub manager_generation: i64,
    /// Global particle-system index; update and draw walk it ascending.
    pub manager_order: i64,
    pub emitter_index: usize,
    pub start_frame: i64,
    pub position_mode: i64,
    pub position: Vector,
    pub axis: Option<Vector>,
    pub particle_velocity: Vector,
    pub emitter_velocity: Vector,
    /// Absolute frame at which emissions stop; existing particles finish.
    pub stop_frame: Option<i64>,
    /// Destroys the manager and its particles at once.
    pub destroy_frame: Option<i64>,
}

#[derive(Clone, Debug)]
pub struct EmitterState {
    pub position: Vector,
    pub axis: Vector,
    pub particle_velocity: Vector,
    pub emitter_velocity: Vector,
    pub radius: f64,
    pub length: f64,
    pub emission_count: f64,
    pub scale: f64,
    pub particle_life: i64,
    pub terminated: bool,
    pub delete_at_oldest_particle_end: bool,
    pub behavior_parameters: HashMap<i64, Vec<i64>>,
    pub behavior_targets: HashMap<i64, Vector>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Sample {
    pub emitter: usize,
    pub particle: Particle,
    pub program_index: i64,
    pub instance_index: usize,
    pub manager_slot: i64,
    pub manager_generation: i64,
    pub position_mode: i64,
}

#[derive(Clone, Debug, Default)]
pub struct Timeline {
    pub frames: Vec<Vec<Sample>>,
    pub exhausted_pool: bool,
    pub diagnostics: Vec<String>,
    pub random_states: Vec<u32>,
    pub emitter_end_frames: HashMap<usize, i64>,
    /// Emitters removed by a 65/66/72/73 task callback, keyed by instance index.
    pub task_deletion_frames: HashMap<usize, i64>,
}

impl Timeline {
    pub fn duration(&self) -> usize {
        self.frames.len().saturating_sub(1)
    }
}

struct Runtime<'a> {
    instance_index: usize,
    instance: EmitterInstance,
    emitter: &'a Emitter,
    state: EmitterState,
    particles: Vec<Particle>,
    children: Vec<Particle>,
    fractional: i64,
    created: bool,
    finished: bool,
    discarded: bool,
}

type ManagerKey = (i64, i64);
type ResourceKey = (i64, i64, i64, usize);
type Behaviors = (HashMap<i64, Vec<i64>>, HashMap<i64, Vector>);

/// The callback scripts use to move an emitter: `(instance index, local frame, state)`.
pub type Update<'u> = &'u mut dyn FnMut(usize, i64, &mut EmitterState);

fn resource_key(r: &Runtime) -> ResourceKey {
    (
        r.instance.manager_slot,
        r.instance.manager_generation,
        r.instance.program_index,
        r.instance.emitter_index,
    )
}

fn synchronize(r: &mut Runtime, shared: &HashMap<ResourceKey, Behaviors>) {
    if let Some((parameters, targets)) = shared.get(&resource_key(r)) {
        r.state.behavior_parameters = parameters.clone();
        r.state.behavior_targets = targets.clone();
    }
}

fn update_state(
    r: &mut Runtime,
    frame: i64,
    shared: &mut HashMap<ResourceKey, Behaviors>,
    update: &mut Option<Update>,
) {
    synchronize(r, shared);
    if let Some(update) = update {
        update(r.instance_index, frame, &mut r.state);
    }
    shared.insert(
        resource_key(r),
        (
            r.state.behavior_parameters.clone(),
            r.state.behavior_targets.clone(),
        ),
    );
}

/// `SPLEmitter_ComputeOrthogonalAxes`.
pub fn orthogonal_axes(axis: Vector) -> (Vector, Vector) {
    let mul = fixed_multiply;
    let mut up = Vector::new(0.0, 4096.0, 0.0);
    let dot = up.dot(axis);
    if dot == 4096.0 || dot == -4096.0 {
        up = Vector::new(4096.0, 0.0, 0.0);
    }
    let first = Vector::new(
        mul(axis.y, up.z) - mul(axis.z, up.y),
        mul(axis.z, up.x) - mul(axis.x, up.z),
        mul(axis.x, up.y) - mul(axis.y, up.x),
    );
    let second = Vector::new(
        mul(axis.y, first.z) - mul(axis.z, first.y),
        mul(axis.z, first.x) - mul(axis.x, first.z),
        mul(axis.x, first.y) - mul(axis.y, first.x),
    );
    (first.normalized(), second.normalized())
}

fn initial_position(
    emitter: &Emitter,
    index: i64,
    count: i64,
    random: &mut Random,
    state: &EmitterState,
    radial: &mut Option<Vector>,
) -> Vector {
    let kind = emitter.flags & 15;
    let (radius, length) = (state.radius, state.length);
    let axis = match (emitter.flags >> 6) & 3 {
        0 => Vector::new(0.0, 0.0, 4096.0),
        1 => Vector::new(0.0, 4096.0, 0.0),
        2 => Vector::new(4096.0, 0.0, 0.0),
        _ => state.axis.normalized(),
    };
    let (a, b) = orthogonal_axes(axis);
    // SPLUtil_TiltCoordinates tilts with the normalised cross product of the two axes.
    let normal = a.cross(b).normalized();
    let tilt = |p: Vector| a.fx_multiplied(p.x) + b.fx_multiplied(p.y) + normal.fx_multiplied(p.z);
    match kind {
        1 => random.direction(false).fx_multiplied(radius),
        2 | 3 | 5 | 6 | 7 => {
            let mut p = if kind == 3 {
                let angle = (index * 65536) / count.max(1);
                Vector::new(sine(angle), cosine(angle), 0.0)
            } else {
                random.direction(true)
            };
            if kind == 6 {
                *radial = Some(tilt(p));
            }
            p = p.fx_multiplied(radius);
            if kind == 5 || kind == 7 {
                p.x = fixed_multiply(p.x, random.range(4096.0));
                p.y = fixed_multiply(p.y, random.range(4096.0));
            }
            if kind == 6 || kind == 7 {
                p.z = random.range(length);
            }
            tilt(p)
        }
        4 | 8 | 9 => {
            let mut p = random.direction(false);
            let up = a.cross(b);
            if (kind == 8 && p.dot(up) <= 0.0) || (kind == 9 && p.dot(up) < 0.0) {
                p = p.multiplied(-1.0);
            }
            p = p.fx_multiplied(radius);
            if kind == 4 {
                p.x = fixed_multiply(p.x, random.range(4096.0));
                p.y = fixed_multiply(p.y, random.range(4096.0));
                p.z = fixed_multiply(p.z, random.range(4096.0));
            } else if kind == 9 {
                p.x = fixed_multiply(p.x, (random.range(4096.0) / 2.0).floor() + 2048.0);
                p.y = fixed_multiply(p.y, (random.range(4096.0) / 2.0).floor() + 2048.0);
                p.z = fixed_multiply(p.z, (random.range(4096.0) / 2.0).floor() + 2048.0);
            }
            p
        }
        _ => Vector::default(),
    }
}

fn apply_behaviors(
    behaviors: &[Vec<i64>],
    particle: &mut Particle,
    base: Vector,
    random: &mut Random,
) -> Vector {
    let mut acceleration = Vector::default();
    for b in behaviors {
        let at = |i: usize| b.get(i).copied().unwrap_or(0);
        match at(0) {
            24 => acceleration = acceleration + Vector::from_slice(&b[1.min(b.len())..]),
            25 => {
                if particle.age % at(4).max(1) == 0 {
                    let x = random.range(at(1) as f64);
                    let y = random.range(at(2) as f64);
                    let z = random.range(at(3) as f64);
                    acceleration = acceleration + Vector::new(x, y, z);
                }
            }
            26 => {
                let target = Vector::from_slice(&b[1.min(b.len())..]);
                acceleration = acceleration
                    + (target - particle.position - particle.velocity)
                        .multiplied(at(4) as f64 / 4096.0);
            }
            27 => {
                let (c, s, p) = (
                    cosine(at(1)) / 4096.0,
                    sine(at(1)) / 4096.0,
                    particle.position,
                );
                particle.position = match at(2) {
                    0 => Vector::new(
                        p.x,
                        (p.y * c - p.z * s).floor(),
                        (p.y * s + p.z * c).floor(),
                    ),
                    1 => Vector::new(
                        (p.x * c + p.z * s).floor(),
                        p.y,
                        (-p.x * s + p.z * c).floor(),
                    ),
                    _ => Vector::new(
                        (p.x * c - p.y * s).floor(),
                        (p.x * s + p.y * c).floor(),
                        p.z,
                    ),
                };
            }
            28 => {
                let plane = at(1) as f64;
                let y = base.y + particle.position.y;
                if (base.y < plane && y > plane) || (base.y >= plane && y < plane) {
                    particle.position.y = plane - base.y;
                    if at(3) & 3 == 0 {
                        particle.age = particle.life;
                    } else {
                        particle.velocity.y = -fixed_multiply(particle.velocity.y, at(2) as f64);
                    }
                }
            }
            29 => {
                let target = Vector::from_slice(&b[1.min(b.len())..]);
                particle.position =
                    particle.position + (target - particle.position).fx_multiplied(at(4) as f64);
            }
            _ => {}
        }
    }
    acceleration
}

/// Simulates every emitter of one program from frame 0.
pub fn simulate_program(program: &Program) -> Timeline {
    let instances: Vec<EmitterInstance> = (0..program.emitters.len())
        .map(|i| EmitterInstance {
            emitter_index: i,
            ..Default::default()
        })
        .collect();
    simulate(&HashMap::from([(0, program)]), &instances, 1, 200, None)
}

/// The game's particle manager: 20 emitters and one shared pool of `particle_limit` particles per manager.
/// `update` supplies task-controlled emitter transforms before each update.
pub fn simulate(
    programs: &HashMap<i64, &Program>,
    instances: &[EmitterInstance],
    seed: u32,
    particle_limit: i64,
    mut update: Option<Update>,
) -> Timeline {
    let mut diagnostics = Vec::new();
    let mut runtimes: Vec<Runtime> = Vec::new();
    for (index, instance) in instances.iter().enumerate() {
        let Some(program) = programs.get(&instance.program_index) else {
            diagnostics.push(format!("Invalid emitter instance {index}"));
            continue;
        };
        let Some(emitter) = program.emitters.get(instance.emitter_index) else {
            diagnostics.push(format!("Invalid emitter instance {index}"));
            continue;
        };
        if instance.start_frame < 0 {
            diagnostics.push(format!("Invalid emitter instance {index}"));
            continue;
        }
        if instance
            .stop_frame
            .is_some_and(|s| s < instance.start_frame)
            || instance
                .destroy_frame
                .is_some_and(|d| d < instance.start_frame)
        {
            diagnostics.push(format!("Emitter ends before creation for instance {index}"));
            continue;
        }
        let state = EmitterState {
            position: instance.position + Vector::from_slice(&emitter.base_position),
            axis: instance
                .axis
                .unwrap_or_else(|| Vector::from_slice(&emitter.axis)),
            particle_velocity: instance.particle_velocity,
            emitter_velocity: instance.emitter_velocity,
            radius: emitter.radius as f64,
            length: emitter.length as f64,
            emission_count: emitter.emission_count,
            scale: emitter.scale,
            particle_life: emitter.particle_life,
            terminated: false,
            delete_at_oldest_particle_end: false,
            behavior_parameters: HashMap::new(),
            behavior_targets: HashMap::new(),
        };
        runtimes.push(Runtime {
            instance_index: index,
            instance: instance.clone(),
            emitter,
            state,
            particles: Vec::new(),
            children: Vec::new(),
            fractional: 0,
            created: false,
            finished: false,
            discarded: false,
        });
    }
    let child_tail = |e: &Emitter| {
        e.child
            .as_ref()
            .and_then(|c| c.get(3).copied())
            .unwrap_or(0)
    };
    let duration = runtimes
        .iter()
        .map(|r| {
            let e = r.emitter;
            let end = r
                .instance
                .stop_frame
                .unwrap_or(r.instance.start_frame + e.delay + e.life.max(1));
            let tail = end + e.particle_life + child_tail(e) + 2;
            r.instance.destroy_frame.map_or(tail, |d| tail.min(d))
        })
        .max()
        .unwrap_or(0)
        .max(0);
    let mut frames: Vec<Vec<Sample>> = vec![Vec::new(); duration as usize + 1];
    let mut random_states = Vec::new();
    let mut random = Random { state: seed };
    let mut emitter_end_frames: HashMap<usize, i64> = HashMap::new();
    let mut task_deletion_frames: HashMap<usize, i64> = HashMap::new();
    let mut exhausted = false;
    let mut live_counts: HashMap<ManagerKey, i64> = HashMap::new();
    let mut polygon_ids: HashMap<ManagerKey, i64> = HashMap::new();
    let mut saturated: std::collections::BTreeSet<i64> = Default::default();
    let mut shared: HashMap<ResourceKey, Behaviors> = HashMap::new();
    // Newly created emitters go to the manager list's front.
    let mut order: Vec<usize> = (0..runtimes.len()).collect();
    order.sort_by(|&l, &r| {
        let (a, b) = (&runtimes[l], &runtimes[r]);
        a.instance
            .manager_order
            .cmp(&b.instance.manager_order)
            .then(a.instance.manager_slot.cmp(&b.instance.manager_slot))
            .then(
                a.instance
                    .manager_generation
                    .cmp(&b.instance.manager_generation),
            )
            .then(if a.instance.start_frame == b.instance.start_frame {
                b.instance_index.cmp(&a.instance_index)
            } else {
                b.instance.start_frame.cmp(&a.instance.start_frame)
            })
    });
    let limit = particle_limit.max(0);
    for frame in 0..=duration {
        for r in runtimes.iter_mut() {
            let Some(destroy) = r.instance.destroy_frame else {
                continue;
            };
            if frame < destroy || r.finished {
                continue;
            }
            let manager = (r.instance.manager_slot, r.instance.manager_generation);
            *live_counts.entry(manager).or_default() -=
                (r.particles.len() + r.children.len()) as i64;
            r.particles.clear();
            r.children.clear();
            r.finished = true;
            emitter_end_frames.insert(r.instance_index, frame);
        }
        for index in 0..runtimes.len() {
            if runtimes[index].instance.start_frame != frame || runtimes[index].finished {
                continue;
            }
            let (slot, generation) = (
                runtimes[index].instance.manager_slot,
                runtimes[index].instance.manager_generation,
            );
            let active = runtimes
                .iter()
                .filter(|r| {
                    r.instance.manager_slot == slot
                        && r.instance.manager_generation == generation
                        && r.created
                        && !r.finished
                })
                .count();
            if active == 20 {
                runtimes[index].discarded = true;
                emitter_end_frames.insert(runtimes[index].instance_index, frame);
                diagnostics.push(format!(
                    "Shared emitter pool exhausted (limit 20) in slot {slot}"
                ));
            } else {
                runtimes[index].created = true;
                update_state(&mut runtimes[index], 0, &mut shared, &mut update);
            }
        }
        for &ri in &order {
            let runtime = &mut runtimes[ri];
            if !runtime.created || runtime.finished || runtime.discarded {
                continue;
            }
            let emitter = runtime.emitter;
            let local = frame - runtime.instance.start_frame;
            if local > 0 {
                update_state(runtime, local, &mut shared, &mut update);
            } else {
                synchronize(runtime, &shared);
            }
            let slot = runtime.instance.manager_slot;
            let manager = (slot, runtime.instance.manager_generation);
            if runtime.instance.stop_frame.is_some_and(|s| frame >= s) {
                runtime.state.terminated = true;
            }
            if runtime.state.delete_at_oldest_particle_end
                && runtime.particles.last().is_some_and(|p| p.age == p.life)
            {
                *live_counts.entry(manager).or_default() -=
                    (runtime.particles.len() + runtime.children.len()) as i64;
                runtime.particles.clear();
                runtime.children.clear();
                runtime.finished = true;
                emitter_end_frames.insert(runtime.instance_index, frame);
                task_deletion_frames.insert(runtime.instance_index, frame);
                continue;
            }
            let age = local - emitter.delay;
            if age >= 0
                && (emitter.life == 0 || age < emitter.life)
                && !runtime.state.terminated
                && age % emitter.interval.max(1) == 0
            {
                // The original's 12-bit fractional carry.
                let total = (runtime.state.emission_count * 4096.0) as i64 + runtime.fractional;
                let count = (total >> 12).max(0);
                runtime.fractional = total & 4095;
                for emission in 0..count {
                    if *live_counts.entry(manager).or_default() >= limit {
                        exhausted = true;
                        saturated.insert(slot);
                        break;
                    }
                    let particle = emit(emitter, &runtime.state, emission, count, &mut random);
                    runtime.particles.insert(0, particle);
                    *live_counts.entry(manager).or_default() += 1;
                }
            }
            let mut parents = Vec::with_capacity(runtime.particles.len());
            for mut particle in std::mem::take(&mut runtime.particles) {
                animate(emitter, &mut particle, &mut random);
                if emitter.flags & (1 << 15) != 0 {
                    particle.emitter_position = runtime.state.position;
                }
                advance(&mut particle, emitter, &runtime.state, true, &mut random);
                if let Some(child) = &emitter.child {
                    let c = |i: usize| child.get(i).copied().unwrap_or(0);
                    let delay = particle.age * 4096 - ((particle.life * c(8) * 4096) >> 8);
                    if delay >= 0 && (delay >> 12) % c(9).max(1) == 0 {
                        for _ in 0..c(7) {
                            if *live_counts.entry(manager).or_default() >= limit {
                                exhausted = true;
                                saturated.insert(slot);
                                break;
                            }
                            runtime
                                .children
                                .insert(0, emit_child(child, &particle, &mut random));
                            *live_counts.entry(manager).or_default() += 1;
                        }
                    }
                }
                // The 6-bit polygon ID counter runs through all 64 IDs; a dying particle still takes one.
                if emitter.flags & (1 << 30) != 0 {
                    particle.polygon_id = 5;
                } else {
                    let id = *polygon_ids.get(&manager).unwrap_or(&6);
                    particle.polygon_id = id;
                    polygon_ids.insert(manager, (id + 1) & 63);
                }
                particle.age += 1;
                if particle.age <= particle.life {
                    parents.push(particle);
                } else {
                    *live_counts.entry(manager).or_default() -= 1;
                }
            }
            runtime.particles = parents;
            let child_flags = emitter
                .child
                .as_ref()
                .and_then(|c| c.first().copied())
                .unwrap_or(0);
            let mut children = Vec::with_capacity(runtime.children.len());
            for mut particle in std::mem::take(&mut runtime.children) {
                if let Some(child) = &emitter.child {
                    let rate = (particle.age << 8) / particle.life.max(1);
                    if child_flags & 2 != 0 {
                        let end = child.get(2).copied().unwrap_or(0);
                        particle.animated_scale =
                            (end + ((end - 4096) * (rate - 255)) / 255) as f64 / 4096.0;
                    }
                    if child_flags & 4 != 0 {
                        particle.animated_alpha = (((255 - rate) * 31) / 255) as f64 / 31.0;
                    }
                    if child_flags & (1 << 5) != 0 {
                        particle.emitter_position = runtime.state.position;
                    }
                }
                advance(
                    &mut particle,
                    emitter,
                    &runtime.state,
                    child_flags & 1 != 0,
                    &mut random,
                );
                if emitter.flags & (1 << 31) != 0 {
                    particle.polygon_id = 5;
                } else {
                    let id = *polygon_ids.get(&manager).unwrap_or(&6);
                    particle.polygon_id = id;
                    polygon_ids.insert(manager, (id + 1) & 63);
                }
                particle.age += 1;
                if particle.age <= particle.life {
                    children.push(particle);
                } else {
                    *live_counts.entry(manager).or_default() -= 1;
                }
            }
            runtime.children = children;
            let automatic =
                emitter.flags & (1 << 14) != 0 && emitter.life != 0 && age + 1 > emitter.life;
            if (runtime.state.terminated || automatic)
                && runtime.particles.is_empty()
                && runtime.children.is_empty()
            {
                runtime.finished = true;
            }
            if runtime.finished {
                emitter_end_frames.insert(runtime.instance_index, frame);
            }
        }
        random_states.push(random.state);
        // SPL's reverse drawing order follows the newest-first emitter list.
        for &ri in &order {
            let r = &runtimes[ri];
            let parents: &[Particle] = if r.emitter.flags & (1 << 22) == 0 {
                &r.particles
            } else {
                &[]
            };
            let (first, second): (&[Particle], &[Particle]) = if r.emitter.flags & (1 << 21) != 0 {
                (&r.children, parents)
            } else {
                (parents, &r.children)
            };
            let samples = &mut frames[frame as usize];
            for particle in first.iter().chain(second) {
                samples.push(Sample {
                    emitter: r.instance.emitter_index,
                    particle: particle.clone(),
                    program_index: r.instance.program_index,
                    instance_index: r.instance_index,
                    manager_slot: r.instance.manager_slot,
                    manager_generation: r.instance.manager_generation,
                    position_mode: r.instance.position_mode,
                });
            }
        }
    }
    for slot in saturated {
        diagnostics.push(format!(
            "Shared particle pool exhausted (limit {particle_limit}) in slot {slot}"
        ));
    }
    if emitter_end_frames.len() == runtimes.len()
        && let Some(&end) = emitter_end_frames.values().max()
        && end < duration
    {
        frames.truncate(end as usize + 1);
        random_states.truncate(end as usize + 1);
    }
    Timeline {
        frames,
        exhausted_pool: exhausted,
        diagnostics,
        random_states,
        emitter_end_frames,
        task_deletion_frames,
    }
}

fn emit(
    emitter: &Emitter,
    state: &EmitterState,
    index: i64,
    count: i64,
    random: &mut Random,
) -> Particle {
    let mut radial = None;
    let position = initial_position(emitter, index, count, random, state, &mut radial);
    let attenuation = |i: usize| emitter.attenuation.get(i).copied().unwrap_or(0);
    let magnitude = random.scaled(emitter.velocity_position as f64, attenuation(2), true);
    let axis_magnitude = random.scaled(emitter.velocity_axis as f64, attenuation(2), true);
    // Cylinders use their radial direction even when their sampled position is zero.
    let direction = match radial {
        Some(r) => r.normalized(),
        None if position == Vector::default() => random.direction(false),
        None => position.normalized(),
    };
    let velocity = direction.fx_multiplied(magnitude)
        + state.axis.fx_multiplied(axis_magnitude)
        + state.particle_velocity;
    let scale = random.scaled(state.scale * 4096.0, attenuation(0), true) / 4096.0;
    let mut color = emitter.color;
    if let Some(curve) = &emitter.color_curve
        && curve.get(5).is_some_and(|f| f & 1 != 0)
    {
        let pick = random.bits(12) as usize % 3;
        color = [curve[0], emitter.color, curve[1]][pick];
    }
    let rotation_at = |i: usize| emitter.rotation.get(i).copied().unwrap_or(0);
    let rotation = if emitter.flags & (1 << 13) != 0 {
        random.bits(32) as u16 as f64
    } else {
        rotation_at(2) as f64
    };
    // The original casts the signed fixed-point product to u32 before shifting.
    let angular_velocity = if emitter.flags & (1 << 12) != 0 {
        let fixed =
            (rotation_at(1) - rotation_at(0)) * random.bits(12) as i64 + rotation_at(0) * 4096;
        ((fixed as u32) >> 12) as u16 as i16 as f64
    } else {
        0.0
    };
    let life = random.scaled(state.particle_life as f64, attenuation(1), false) as i64 + 1;
    let mut texture = emitter.texture;
    if let Some(textures) = &emitter.texture_frames
        && !textures.is_empty()
    {
        texture = if emitter.texture_flags & 1 != 0 {
            textures[random.bits(12) as usize % textures.len()]
        } else {
            textures[0]
        };
    }
    let loop_offset = if emitter.flags & (1 << 20) != 0 {
        random.bits(8) as i64
    } else {
        0
    };
    Particle {
        position,
        velocity,
        age: 0,
        life,
        scale,
        rotation,
        angular_velocity,
        texture,
        color,
        alpha: emitter.alpha,
        loop_offset,
        is_child: false,
        animated_scale: 1.0,
        animated_alpha: 1.0,
        emitter_position: state.position,
        polygon_id: 0,
    }
}

fn advance(
    particle: &mut Particle,
    emitter: &Emitter,
    state: &EmitterState,
    behaviors: bool,
    random: &mut Random,
) {
    let acceleration = if behaviors {
        let list: Vec<Vec<i64>> = emitter
            .behaviors
            .iter()
            .map(|original| {
                let key = original.first().copied().unwrap_or(0);
                let mut b = state
                    .behavior_parameters
                    .get(&key)
                    .cloned()
                    .unwrap_or_else(|| original.clone());
                if let Some(target) = state.behavior_targets.get(&key)
                    && b.len() >= 4
                {
                    (b[1], b[2], b[3]) = (target.x as i64, target.y as i64, target.z as i64);
                }
                b
            })
            .collect();
        let base = particle.emitter_position;
        apply_behaviors(&list, particle, base, random)
    } else {
        Vector::default()
    };
    particle.rotation = ((particle.rotation + particle.angular_velocity) as i64) as u16 as f64;
    particle.velocity = particle
        .velocity
        .multiplied((emitter.air_resistance + 384) as f64 / 512.0)
        + acceleration;
    particle.position = particle.position + particle.velocity + state.emitter_velocity;
}

fn emit_child(child: &[i64], parent: &Particle, random: &mut Random) -> Particle {
    let c = |i: usize| child.get(i).copied().unwrap_or(0);
    let spread = c(1) as f64;
    let (x, y, z) = (
        random.range(spread),
        random.range(spread),
        random.range(spread),
    );
    let velocity = parent.velocity.fx_multiplied((c(4) * 16) as f64) + Vector::new(x, y, z);
    let parent_scale =
        ((parent.scale * 4096.0) as i64 * (parent.animated_scale * 4096.0) as i64) >> 12;
    let scale = ((parent_scale * (c(5) + 1)) >> 6) as f64 / 4096.0;
    let rotation_type = (c(0) >> 3) & 3;
    let base_alpha =
        ((parent.alpha * 31.0) as i64 * ((parent.animated_alpha * 31.0) as i64 + 1)) >> 5;
    Particle {
        position: parent.position,
        velocity,
        age: 0,
        life: c(3).max(1),
        scale,
        rotation: if rotation_type > 0 {
            parent.rotation
        } else {
            0.0
        },
        angular_velocity: if rotation_type == 2 {
            parent.angular_velocity
        } else {
            0.0
        },
        texture: c(10),
        color: if c(0) & 64 != 0 { c(6) } else { parent.color },
        alpha: base_alpha as f64 / 31.0,
        loop_offset: 0,
        is_child: true,
        animated_scale: 1.0,
        animated_alpha: 1.0,
        emitter_position: parent.emitter_position,
        polygon_id: 0,
    }
}

fn animate(emitter: &Emitter, particle: &mut Particle, random: &mut Random) {
    let rate = ((65535 / particle.life.max(1)) * particle.age) >> 8;
    let looped =
        (particle.loop_offset + (((65535 / emitter.loop_frames.max(1)) * particle.age) >> 8)) & 255;
    if emitter.scale_curve.is_some() {
        let phase = if emitter.scale_flags & 1 != 0 {
            looped
        } else {
            rate
        };
        particle.animated_scale =
            animation_curve(emitter.scale_curve.as_deref(), phase as f64 / 255.0, 4096.0);
    }
    if let Some(curve) = &emitter.color_curve
        && curve.len() >= 6
        && curve[5] & 1 == 0
    {
        let age = if curve[5] & 2 != 0 { looped } else { rate };
        if age < curve[2] {
            particle.color = curve[0];
        } else if age >= curve[4] {
            particle.color = curve[1];
        } else {
            let (a, b, from, to) = if age < curve[3] {
                (curve[0], emitter.color, curve[2], curve[3])
            } else {
                (emitter.color, curve[1], curve[3], curve[4])
            };
            if curve[5] & 4 == 0 {
                particle.color = b;
            } else {
                particle.color = 0;
                for shift in [0, 5, 10] {
                    let (start, end) = ((a >> shift) & 31, (b >> shift) & 31);
                    particle.color |=
                        (start + ((age - from) * (end - start)) / (to - from).max(1)) << shift;
                }
            }
        }
    }
    if emitter.alpha_curve.is_some() {
        let phase = if emitter.alpha_flags & 256 != 0 {
            looped
        } else {
            rate
        };
        let value = animation_curve(emitter.alpha_curve.as_deref(), phase as f64 / 255.0, 1.0);
        particle.animated_alpha =
            random.scaled((value as i64) as f64, emitter.alpha_flags & 255, false) / 31.0;
    }
    if let Some(textures) = &emitter.texture_frames
        && !textures.is_empty()
        && emitter.texture_flags & 1 == 0
    {
        let age = if emitter.texture_flags & 2 != 0 {
            looped
        } else {
            rate
        };
        let step = emitter.texture_step.unwrap_or(1);
        if let Some(i) = (0..textures.len()).find(|&i| age < step * (i as i64 + 1)) {
            particle.texture = textures[i];
        }
    }
}

pub fn animation_curve(values: Option<&[i64]>, phase: f64, divisor: f64) -> f64 {
    let Some(v) = values.filter(|v| v.len() >= 5) else {
        return 1.0;
    };
    let age = ((phase * 255.0) as i64).clamp(0, 255);
    let (a, b, c) = (v[0], v[1], v[2]);
    if age < v[3] {
        return (a + age * (b - a) / v[3]) as f64 / divisor;
    }
    if age < v[4] {
        return b as f64 / divisor;
    }
    (c + ((age - 255) * (c - b)) / (255 - v[4]).max(1)) as f64 / divisor
}

/// The particle camera (`camera.c`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Basis {
    pub right: Vector,
    pub up: Vector,
    pub look: Vector,
    pub translation: Vector,
}

impl Basis {
    pub fn direction_to_view(&self, v: Vector) -> Vector {
        let c = |a: Vector| ((v.x * a.x + v.y * a.y + v.z * a.z) / 4096.0).floor();
        Vector::new(c(self.right), c(self.up), c(self.look))
    }

    pub fn to_view(&self, p: Vector) -> Vector {
        self.direction_to_view(p) + self.translation
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Camera {
    pub position: Vector,
    pub target: Vector,
    pub up: Vector,
    pub distance: f64,
    pub angles: [i64; 3],
    pub perspective_angle: i64,
    pub projection_type: Option<i64>,
    pub near: f64,
    pub far: f64,
}

impl Default for Camera {
    fn default() -> Camera {
        Camera {
            position: Vector::new(0.0, 0.0, 16384.0),
            target: Vector::default(),
            up: Vector::new(0.0, 4096.0, 0.0),
            distance: 16384.0,
            angles: [0; 3],
            perspective_angle: 8192,
            projection_type: None,
            near: 4096.0,
            far: 3_686_400.0,
        }
    }
}

impl Camera {
    pub fn has_neutral_pose(&self) -> bool {
        let n = Camera::default();
        self.position == n.position
            && self.target == n.target
            && self.up == n.up
            && self.distance == n.distance
            && self.perspective_angle == n.perspective_angle
            && self.near == n.near
            && self.far == n.far
    }

    /// `MTX_LookAt`'s fixed-point matrix.
    pub fn basis(&self) -> Option<Basis> {
        let look = (self.position - self.target).normalized();
        if look == Vector::default() {
            return None;
        }
        let right = self.up.cross(look).normalized();
        if right == Vector::default() {
            return None;
        }
        let up = look.cross(right);
        let p = self.position;
        Some(Basis {
            right,
            up,
            look,
            translation: Vector::new(-p.dot(right), -p.dot(up), -p.dot(look)),
        })
    }

    pub fn set_angles(&mut self, values: [i64; 3]) {
        self.angles = values.map(|v| (v as u16) as i64);
        let (sin_y, cos_x) = (sine(self.angles[1]), cosine(self.angles[0]));
        let (cos_y, sin_negative_x) = (cosine(self.angles[1]), sine(-self.angles[0]));
        let m = fixed_multiply;
        self.position = self.target
            + Vector::new(
                m(m(sin_y, self.distance), cos_x),
                m(sin_negative_x, self.distance),
                m(m(cos_y, self.distance), cos_x),
            );
    }
}

/// `HGSSParticleProjection`: the 256×192 camera, in 512×384 canvas points.
#[derive(Clone, Copy, Debug)]
pub struct Projection {
    pub perspective: bool,
    pub camera: Option<Camera>,
}

impl Default for Projection {
    fn default() -> Projection {
        Projection {
            perspective: true,
            camera: None,
        }
    }
}

const FIXED_ONE: f64 = 4096.0;
const CENTER: (f64, f64) = (256.0, 192.0);
const VIEWPORT_HEIGHT: f64 = 384.0;

impl Projection {
    /// The neutral camera with `ParticleSystem_SetCameraProjection(…, 1)`: orthographic.
    pub fn orthographic() -> Projection {
        Projection {
            perspective: true,
            camera: Some(Camera {
                projection_type: Some(1),
                ..Camera::default()
            }),
        }
    }

    pub fn is_perspective(&self) -> bool {
        self.camera
            .and_then(|c| c.projection_type)
            .map_or(self.perspective, |t| t == 0)
    }

    fn active(&self) -> Camera {
        self.camera.unwrap_or_default()
    }

    fn focal(&self) -> f64 {
        let angle = self.active().perspective_angle;
        let (s, c) = (sine(angle), cosine(angle));
        if s != 0.0 {
            VIEWPORT_HEIGHT / 2.0 * c / s
        } else {
            f64::INFINITY
        }
    }

    pub fn pixels_per_world_unit(&self, z: f64) -> Option<f64> {
        let state = self.active();
        let view = if self.camera.is_none() || state.has_neutral_pose() {
            Vector::new(0.0, 0.0, z - 16384.0)
        } else {
            state.basis()?.to_view(Vector::new(0.0, 0.0, z))
        };
        let depth = -view.z / FIXED_ONE;
        if !depth.is_finite() || depth < state.near / FIXED_ONE || depth > state.far / FIXED_ONE {
            return None;
        }
        Some(if self.is_perspective() {
            self.focal() / depth
        } else {
            self.focal() / (state.distance / FIXED_ONE)
        })
    }

    pub fn project_view(&self, p: Vector) -> Option<(f64, f64)> {
        let state = self.active();
        let depth = -p.z / FIXED_ONE;
        let focal = self.focal();
        if !p.x.is_finite()
            || !p.y.is_finite()
            || !depth.is_finite()
            || depth < state.near / FIXED_ONE
            || depth > state.far / FIXED_ONE
            || !focal.is_finite()
            || state.distance <= 0.0
        {
            return None;
        }
        let scale = if self.is_perspective() {
            focal / depth
        } else {
            focal / (state.distance / FIXED_ONE)
        };
        Some((
            CENTER.0 + p.x / FIXED_ONE * scale,
            CENTER.1 - p.y / FIXED_ONE * scale,
        ))
    }

    pub fn project(&self, p: Vector) -> Option<(f64, f64)> {
        if self.camera.is_none() || self.active().has_neutral_pose() {
            return self.project_view(Vector::new(p.x, p.y, p.z - 16384.0));
        }
        self.project_view(self.active().basis()?.to_view(p))
    }

    pub fn clip_depths(&self) -> (f64, f64) {
        let c = self.active();
        (c.near, c.far)
    }

    /// X and Y coefficients of the 20.12 projection matrix `Camera_ApplyPerspectiveType` loads.
    pub fn fixed_projection_scale(&self) -> (i64, i64) {
        let state = self.active();
        let s = sine(state.perspective_angle) as i64;
        let c = cosine(state.perspective_angle) as i64;
        let divide = |n: i64, d: i64| {
            if d == 0 {
                0
            } else {
                (((n << 32) / d) + 0x80000) >> 20
            }
        };
        let multiply = |a: i64, b: i64| (a * b + 0x800) >> 12;
        let aspect = 5461;
        if self.is_perspective() {
            let one_tan = divide(c, s);
            return (divide(one_tan, aspect), one_tan);
        }
        let y = multiply(divide(s, c), state.distance as i64);
        let x = multiply(y, aspect);
        if x == 0 || y == 0 {
            return (0, 0);
        }
        let inverse_span = |span: i64| ((((4096i64) << 32) / span) * 8192 + 0x8000_0000) >> 32;
        (inverse_span(2 * x), inverse_span(2 * y))
    }

    /// Screen corners of a particle quad (`quad`), for tests and the clipped fallback.
    #[allow(clippy::too_many_arguments)]
    pub fn quad(&self, q: &Quad) -> Option<Vec<(f64, f64)>> {
        let vertices = self.view_quad(q)?;
        let projected: Vec<_> = vertices
            .iter()
            .filter_map(|v| self.project_view(*v))
            .collect();
        (projected.len() == vertices.len()).then_some(projected)
    }

    /// SPL's draw-type dispatch: types 0/1 are camera-facing billboards, 2 a rotated 3D polygon, 3 a polygon
    /// aligned to its velocity (or towards the emitter). Returns the four view-space corners.
    pub fn view_quad(&self, q: &Quad) -> Option<Vec<Vector>> {
        if q.polygon_offset.len() != 2
            || !q.base_scale.is_finite()
            || !q.animation_scale.is_finite()
        {
            return None;
        }
        let multiply = fixed_multiply;
        let mut raw_y = (q.base_scale * FIXED_ONE).round();
        let mut raw_x = multiply(raw_y, q.aspect_ratio as f64);
        let raw_animation = (q.animation_scale * FIXED_ONE).round();
        if q.scale_direction == 0 || q.scale_direction == 1 {
            raw_x = multiply(raw_x, raw_animation);
        }
        if q.scale_direction == 0
            || q.scale_direction == 2
            || (q.draw_type == 0 && q.scale_direction != 1)
        {
            raw_y = multiply(raw_y, raw_animation);
        }
        // G3_Vtx10 keeps ten bits per coordinate: 1/64 unit steps.
        let dx = ((q.polygon_offset[0] >> 6) << 6) as f64 / FIXED_ONE;
        let dy = ((q.polygon_offset[1] >> 6) << 6) as f64 / FIXED_ONE;
        let corners = [(-1.0, 1.0), (1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)];
        let c = cosine(q.rotation as i64) / FIXED_ONE;
        let s = sine(q.rotation as i64) / FIXED_ONE;
        let basis = self.active().basis()?;
        let mut points = Vec::with_capacity(4);
        for (x, y) in corners {
            let offset = match q.draw_type {
                1 => {
                    let direction =
                        basis.direction_to_view(q.velocity.cross(basis.look).normalized());
                    if direction == Vector::default() {
                        return None;
                    }
                    let unit = q.velocity.normalized();
                    let dot = (multiply(unit.x, -basis.look.x)
                        + multiply(unit.y, -basis.look.y)
                        + multiply(unit.z, -basis.look.z))
                    .abs();
                    let length = multiply(
                        raw_y,
                        multiply(FIXED_ONE - dot, q.dbb_scale as f64) + FIXED_ONE,
                    );
                    Vector::new(
                        multiply(direction.x, raw_x) * (x + dx)
                            + multiply(-direction.y, length) * (y + dy),
                        multiply(direction.y, raw_x) * (x + dx)
                            + multiply(direction.x, length) * (y + dy),
                        0.0,
                    )
                }
                2..=4 => {
                    points.push(self.polygon_vertex(q, &basis, raw_x, raw_y, x, y)?);
                    continue;
                }
                _ => Vector::new(
                    multiply(c * FIXED_ONE, raw_x) * (x + dx)
                        + multiply(-s * FIXED_ONE, raw_y) * (y + dy),
                    multiply(s * FIXED_ONE, raw_x) * (x + dx)
                        + multiply(c * FIXED_ONE, raw_y) * (y + dy),
                    0.0,
                ),
            };
            let center = if q.use_view_space {
                basis.to_view(q.position - q.emitter_base_position) + q.emitter_base_position
            } else {
                basis.to_view(q.position)
            };
            let view = center + Vector::new(offset.x.floor(), offset.y.floor(), offset.z.floor());
            if !view.x.is_finite() || !view.y.is_finite() || !view.z.is_finite() {
                return None;
            }
            points.push(view);
        }
        Some(points)
    }

    /// `SPLDraw_Polygon` / `SPLDraw_DirectionalPolygon`: 20.12 matrices with truncating products.
    fn polygon_vertex(
        &self,
        q: &Quad,
        basis: &Basis,
        raw_x: f64,
        raw_y: f64,
        x: f64,
        y: f64,
    ) -> Option<Vector> {
        type Matrix = [[i64; 3]; 3];
        let concat = |a: &Matrix, b: &Matrix| -> Matrix {
            let mut out = [[0i64; 3]; 3];
            for (r, row) in a.iter().enumerate() {
                for col in 0..3 {
                    out[r][col] =
                        (row[0] * b[0][col] + row[1] * b[1][col] + row[2] * b[2][col]) >> 12;
                }
            }
            out
        };
        let row = |v: Vector| [v.x as i64, v.y as i64, v.z as i64];
        let fixed = |a: i64, b: i64| (a * b + 2048) >> 12;
        let sine_v = sine(q.rotation as i64) as i64;
        let cosine_v = cosine(q.rotation as i64) as i64;
        let mut rotation: Matrix = if q.polygon_rotation_axis == 0 {
            [[cosine_v, 0, -sine_v], [0, 4096, 0], [sine_v, 0, cosine_v]]
        } else {
            // SPLUtil_RotateXYZ: FX32_CONST(1 / 3) = 1365, FX32_SQRT1_3 = 2365.
            let common = fixed(4096 - cosine_v, 1365);
            let sine_part = fixed(sine_v, 2365);
            let (minus, plus, diagonal) =
                (common + sine_part, common - sine_part, common + cosine_v);
            [
                [diagonal, plus, minus],
                [minus, diagonal, plus],
                [plus, minus, diagonal],
            ]
        };
        if q.draw_type != 2 {
            let unit = if q.face_emitter {
                q.local_position
                    .unwrap_or(q.position)
                    .normalized()
                    .multiplied(-1.0)
            } else {
                q.velocity.normalized()
            };
            if unit == Vector::default() {
                return None;
            }
            let axis = if unit.y.abs() > 3277.0 {
                Vector::new(FIXED_ONE, 0.0, 0.0)
            } else {
                Vector::new(0.0, FIXED_ONE, 0.0)
            };
            let first = unit.cross(axis);
            let second = unit.cross(first);
            rotation = concat(&rotation, &[row(first), row(unit), row(second)]);
        }
        let scales = [raw_x as i64, raw_y as i64, raw_y as i64];
        let mut load = [[0i64; 3]; 3];
        for r in 0..3 {
            for c in 0..3 {
                load[r][c] = if q.is_child {
                    (rotation[r][c] * scales[c]) >> 12
                } else {
                    (scales[r] * rotation[r][c]) >> 12
                };
            }
        }
        let view: Matrix = [
            [basis.right.x as i64, basis.up.x as i64, basis.look.x as i64],
            [basis.right.y as i64, basis.up.y as i64, basis.look.y as i64],
            [basis.right.z as i64, basis.up.z as i64, basis.look.z as i64],
        ];
        let model = concat(&load, &view);
        let world = if q.use_view_space {
            q.position - q.emitter_base_position
        } else {
            q.position
        };
        let w = row(world);
        let mut translation = [0i64; 3];
        for (c, t) in translation.iter_mut().enumerate() {
            *t = (w[0] * view[0][c] + w[1] * view[1][c] + w[2] * view[2][c]) >> 12;
        }
        let view_translation = row(if q.use_view_space {
            basis.translation + q.emitter_base_position
        } else {
            basis.translation
        });
        for i in 0..3 {
            translation[i] += view_translation[i];
        }
        let vertex = |corner: f64, offset: i64| (((corner as i64) * 4096 + offset) >> 6) << 6;
        let vx = vertex(x, q.polygon_offset[0]);
        let other = vertex(y, q.polygon_offset[1]);
        let (vy, vz) = if q.reference_plane == 0 {
            (other, 0)
        } else {
            (0, other)
        };
        let t: Vec<f64> = (0..3)
            .map(|c| {
                (((vx * model[0][c] + vy * model[1][c] + vz * model[2][c]) >> 12) + translation[c])
                    as f64
            })
            .collect();
        Some(Vector::new(t[0], t[1], t[2]))
    }
}

/// The inputs of one particle quad (`viewQuad`'s parameters).
#[derive(Clone, Debug)]
pub struct Quad {
    pub position: Vector,
    pub velocity: Vector,
    pub base_scale: f64,
    pub aspect_ratio: i64,
    pub animation_scale: f64,
    pub scale_direction: i64,
    pub rotation: f64,
    pub draw_type: i64,
    pub dbb_scale: i64,
    pub polygon_rotation_axis: i64,
    pub reference_plane: i64,
    pub polygon_offset: Vec<i64>,
    pub face_emitter: bool,
    pub local_position: Option<Vector>,
    pub use_view_space: bool,
    pub emitter_base_position: Vector,
    pub is_child: bool,
}

impl Default for Quad {
    fn default() -> Quad {
        Quad {
            position: Vector::default(),
            velocity: Vector::default(),
            base_scale: 1.0,
            aspect_ratio: 4096,
            animation_scale: 1.0,
            scale_direction: 0,
            rotation: 0.0,
            draw_type: 0,
            dbb_scale: 0,
            polygon_rotation_axis: 0,
            reference_plane: 0,
            polygon_offset: vec![0, 0],
            face_emitter: false,
            local_position: None,
            use_view_space: false,
            emitter_base_position: Vector::default(),
            is_child: false,
        }
    }
}

impl Quad {
    /// `HGSSParticlePainter.prepare`'s geometry for a sample.
    pub fn of(sample: &Sample, emitter: &Emitter) -> Quad {
        let p = &sample.particle;
        let child_flags = if p.is_child {
            emitter
                .child
                .as_ref()
                .and_then(|c| c.first().copied())
                .unwrap_or(0)
        } else {
            0
        };
        let (draw_type, rotation_axis, reference_plane) = if p.is_child {
            (
                (child_flags >> 7) & 3,
                (child_flags >> 9) & 3,
                (child_flags >> 11) & 1,
            )
        } else {
            (
                (emitter.flags >> 4) & 3,
                (emitter.flags >> 17) & 3,
                (emitter.flags >> 19) & 1,
            )
        };
        let texture_options = if p.is_child {
            emitter.child_texture.as_ref()
        } else {
            None
        };
        Quad {
            position: p.emitter_position + p.position,
            velocity: p.velocity,
            base_scale: p.scale,
            aspect_ratio: emitter.aspect_ratio,
            animation_scale: p.animated_scale,
            scale_direction: emitter.scale_direction,
            rotation: p.rotation,
            draw_type,
            dbb_scale: emitter.dbb_scale,
            polygon_rotation_axis: rotation_axis,
            reference_plane,
            polygon_offset: if p.is_child {
                vec![0, 0]
            } else {
                emitter.polygon_offset.clone()
            },
            face_emitter: texture_options
                .and_then(|o| o.get(4))
                .map_or(emitter.face_emitter, |v| *v != 0),
            local_position: Some(p.position),
            use_view_space: emitter.flags & (1 << 23) != 0,
            emitter_base_position: Vector::from_slice(&emitter.base_position),
            is_child: p.is_child,
        }
    }
}

/// Absolute battler anchors (31B90 → 31AD0 → 31A70 / table 3687C): 6 roles × 12 variants × 2 projections.
const BATTLER_VARIANTS: [[[i64; 3]; 24]; 6] = [
    [
        [-9616, -5464, 64],
        [-10240, -6400, 64],
        [-3968, -3328, 64],
        [-6568, -4000, 64],
        [-3968, -3328, 64],
        [-6720, -5792, 64],
        [-8632, -6936, 0],
        [-8632, -6936, 0],
        [-12544, -3840, 0],
        [-12544, -3840, 0],
        [-9632, -5856, 0],
        [-9632, -5856, 0],
        [-4144, -5200, 0],
        [-4144, -5200, 0],
        [-12480, -4288, 0],
        [-12480, -4288, 0],
        [-1792, -4224, 0],
        [-1792, -4224, 0],
        [-8320, -4160, 0],
        [-8320, -4160, 0],
        [9080, 5536, 0],
        [9080, 5536, 0],
        [-6248, -2944, 0],
        [-6248, -2944, 0],
    ],
    [
        [11056, 4400, -5248],
        [10240, 3072, -5248],
        [9344, 2176, -5248],
        [8800, 6464, -5248],
        [9344, 2176, -5248],
        [14528, 8032, -5248],
        [12904, 5108, 0],
        [12904, 5108, 0],
        [5432, 6680, 0],
        [5432, 6680, 0],
        [13144, 11272, 0],
        [13144, 11272, 0],
        [16592, 5168, 0],
        [16592, 5168, 0],
        [13184, 7616, 0],
        [13184, 7616, 0],
        [16896, 3328, 0],
        [16896, 3328, 0],
        [10880, 4480, 0],
        [10880, 4480, 0],
        [-6936, -4832, 0],
        [-6936, -4832, 0],
        [8280, 5432, 0],
        [8280, 5432, 0],
    ],
    [
        [-14936, -5032, 64],
        [-15360, -6272, 64],
        [-9856, -3200, 64],
        [-11400, -2944, 64],
        [-9856, -3200, 64],
        [-9856, -3200, 64],
        [-9456, -3104, 0],
        [-9456, -3104, 0],
        [-17856, -3624, 0],
        [-17856, -3624, 0],
        [-12592, -2976, 0],
        [-12592, -2976, 0],
        [-6366, -3776, 0],
        [-6366, -3776, 0],
        [-14912, -2176, 0],
        [-14912, -2176, 0],
        [-6080, -5504, 0],
        [-6080, -5504, 0],
        [-12032, -3200, 0],
        [-12032, -3200, 0],
        [10824, 7488, 0],
        [10824, 7488, 0],
        [-9856, -3200, 0],
        [-9856, -3200, 0],
    ],
    [
        [7368, 5960, -5248],
        [13568, 2944, -5248],
        [13568, 2944, -5248],
        [12656, 5736, -5248],
        [13568, 2944, -5248],
        [13568, 2944, -5248],
        [17984, 6336, 0],
        [17984, 6336, 0],
        [8024, 6008, 0],
        [8024, 6008, 0],
        [13072, 6208, 0],
        [13072, 6208, 0],
        [17408, 5184, 0],
        [17408, 5184, 0],
        [16128, 7360, 0],
        [16128, 7360, 0],
        [20672, 3480, 0],
        [20672, 3480, 0],
        [13440, 5408, 0],
        [13440, 5408, 0],
        [-9536, -3120, 2728],
        [-9536, -3120, 2728],
        [13568, 2944, 0],
        [13568, 2944, 0],
    ],
    [
        [-5364, -6568, -1024],
        [-7552, -6912, -1024],
        [-2308, -5632, -1024],
        [-2984, -5272, -1024],
        [-2308, -5632, -1024],
        [-2308, -5632, -1024],
        [-2480, -5568, 0],
        [-2480, -5568, 0],
        [-8200, -4776, 0],
        [-8200, -4776, 0],
        [-5600, -6480, 0],
        [-5600, -6480, 0],
        [-632, -5176, 0],
        [-632, -5176, 0],
        [-8448, -8384, 0],
        [-8448, -8384, 0],
        [512, -6528, 0],
        [512, -6528, 0],
        [-6848, -6144, 0],
        [-6848, -6144, 0],
        [5152, 7488, 0],
        [5152, 7488, 0],
        [-2308, -5632, 0],
        [-2308, -5632, 0],
    ],
    [
        [15184, 4424, -7344],
        [6912, 4096, -7344],
        [6912, 4096, -7344],
        [6904, 8264, -7344],
        [6912, 4096, -7344],
        [6912, 4096, -7344],
        [12816, 5600, 0],
        [12816, 5600, 0],
        [2008, 4696, 0],
        [2008, 4696, 0],
        [8024, 6312, 0],
        [8024, 6312, 0],
        [11784, 6152, 0],
        [11784, 6152, 0],
        [9984, 9472, 0],
        [9984, 9472, 0],
        [13888, 3480, 0],
        [13888, 3480, 0],
        [6208, 5440, 0],
        [6208, 5440, 0],
        [-5408, -6000, 0],
        [-5408, -6000, 0],
        [6912, 4096, 0],
        [6912, 4096, 0],
    ],
];

/// `HGSSParticleProjection.Placement`: where an emitter starts and which behaviour it retargets.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Placement {
    pub origin: Vector,
    pub axis: Option<Vector>,
    pub behavior: Option<(i64, Vector)>,
}

impl Projection {
    pub fn variant_position(&self, role: usize, variant: usize) -> Option<Vector> {
        let roles = BATTLER_VARIANTS.get(role)?;
        if variant >= 12 {
            return None;
        }
        let entry = roles[variant * 2 + usize::from(!self.is_perspective())];
        Some(Vector::from_slice(&entry))
    }

    /// Single-battle forms of overlay07's emitter initialisers (mode 17 is `callback17`).
    #[allow(clippy::too_many_arguments)]
    pub fn initial_placement(
        &self,
        mode: i64,
        actor: Vector,
        target: Vector,
        actor_is_player: bool,
        base: Vector,
        blocks: &[Vec<i64>],
        convergence: Option<Vector>,
        magnet: Option<Vector>,
    ) -> Option<Placement> {
        let player = if actor_is_player { actor } else { target };
        let at = |origin| {
            Some(Placement {
                origin,
                ..Default::default()
            })
        };
        match mode {
            0 | 18 | 22 => at(base),
            1 => at(player + base),
            2 | 4 | 20 => at(target + base),
            3 | 19 | 21 => at(actor + base),
            5..=16 => {
                if blocks.len() < 8 || blocks[..8].iter().any(|b| b.len() != 3) {
                    return None;
                }
                let (source, destination) = if mode == 6 {
                    (target, actor)
                } else {
                    (actor, target)
                };
                let source_is_player = if mode == 6 {
                    !actor_is_player
                } else {
                    actor_is_player
                };
                let mut mirror = if source_is_player { 1.0 } else { -1.0 };
                let axis = Vector::from_slice(&blocks[0]).multiplied(mirror);
                let over = Vector::from_slice(&blocks[7]);
                let anchor = if over == Vector::default() {
                    source
                } else {
                    if over.x == 0.0 && over.y == 3200.0 {
                        mirror = 1.0;
                    }
                    Vector::new(over.x * mirror, over.y * mirror, source.z * mirror)
                };
                let mut placement = Placement {
                    origin: anchor + base,
                    axis: Some(axis),
                    behavior: None,
                };
                if mode < 7 {
                    return Some(placement);
                }
                let converges = mode <= 11;
                let goal = match if converges { mode - 6 } else { mode - 11 } {
                    1 => (if converges { convergence } else { magnet })
                        .unwrap_or_default()
                        .multiplied(mirror),
                    2 => Vector::new(0.0, 3200.0 * mirror, 0.0),
                    3 => destination,
                    4 => source,
                    _ => {
                        let b = blocks.get(8).filter(|b| b.len() == 4)?;
                        let mut v = Vector::from_slice(b);
                        if [1, 4, 5, 7].contains(&b[3]) {
                            v.x *= mirror;
                        }
                        if [2, 4, 6, 7].contains(&b[3]) {
                            v.y *= mirror;
                        }
                        if [3, 5, 6, 7].contains(&b[3]) {
                            v.z *= mirror;
                        }
                        v
                    }
                };
                placement.behavior = Some((if converges { 29 } else { 26 }, anchor - goal));
                Some(placement)
            }
            _ => None,
        }
    }
}

impl Camera {
    /// `HGSSParticleCamera.configuration`: the selectors of `ov07_02236444`.
    pub fn configured(
        mut self,
        selector: i64,
        arguments: Option<&[i64]>,
        actor_look_at: Vector,
        target_look_at: Vector,
    ) -> Camera {
        match selector {
            0 => self.set_angles([0, 0, 0]),
            1 => {
                self.projection_type = Some(1);
                self.set_angles([0x2000, 0x2000, 0]);
            }
            2 => {
                if let Some(a) = arguments.filter(|a| a.len() == 4) {
                    self.set_angles([a[1], a[2], a[3]]);
                }
            }
            3 => {
                self.projection_type = Some(1);
                self.set_angles([0xd000, 0x2000, 0x1000]);
            }
            4 => {
                self.projection_type = Some(1);
                self.set_angles([0x2420, 0x0ea0, 0]);
            }
            5 => {
                self.projection_type = Some(1);
                self.set_angles([0xc200, 0x1740, 0x1000]);
            }
            6 => {
                self.projection_type = Some(1);
                self.set_angles([0, 0, 0xe890]);
            }
            7 => self.target = actor_look_at,
            8 => self.target = target_look_at,
            _ => {}
        }
        self
    }
}
