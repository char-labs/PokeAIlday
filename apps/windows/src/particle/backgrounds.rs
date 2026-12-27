//! macOS `HGSSMoveBackgrounds`, `HGSSBackgroundPaletteCycles`, `HGSSMoveBackgroundCompositor` and the background
//! parts of `HGSSMoveScreenTracks` (pret/pokeheartgold overlay07 DFB4/E0B4/E664/E914/E9D4/EEBC): a move's BG3
//! picture fading in by palette or alpha over the battle background, with its scroll and palette cycle.

use crate::canvas::Image;
use serde::Deserialize;
use std::collections::HashMap;
use std::path::Path;

/// `HGSSMoveScript.BackgroundEvent`: opcodes 16, 17, 18, 21 and 86 with the script variables when they ran.
#[derive(Clone, Debug)]
pub struct Event {
    pub frame: i64,
    pub opcode: i64,
    pub arguments: Vec<i64>,
    pub variables: HashMap<i64, i64>,
}

impl Event {
    fn id(&self) -> i64 {
        self.arguments.first().copied().unwrap_or(0)
    }
    fn var(&self, key: i64) -> i64 {
        self.variables.get(&key).copied().unwrap_or(0)
    }
    fn loads(&self) -> bool {
        self.opcode == 21
            || [16, 18, 86].contains(&self.opcode)
                && self.arguments.len() >= 2
                && self.arguments[1] & 65535 != 2
    }
}

/// `HGSSMoveScreenTracks.BackgroundConfiguration`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Configuration {
    pub transition: i64,
    pub flags: i64,
    initial: (i64, i64),
    goal: (i64, i64),
    pub fade_in: i64,
    pub fade_out: i64,
}

/// `HGSSMoveScreenTracks.background86`: opcode 86 extends 16 with packed signed palette-fade speed deltas.
fn background86(args: &[i64], preset: i64) -> Option<Configuration> {
    if args.len() != 3 {
        return None;
    }
    let kind = args[1] & 65535;
    let selector = args[2] as i16 as i64;
    let magnitude = (args[2] >> 16) as i16 as i64;
    if !(0..=2).contains(&kind) || !(0..=6).contains(&selector) {
        return None;
    }
    let (mut fade_in, mut fade_out) = (0, 0);
    match selector {
        1 => fade_in += magnitude,
        2 => fade_in -= magnitude,
        3 => fade_out += magnitude,
        4 => fade_out -= magnitude,
        5 => {
            fade_in += magnitude;
            fade_out += magnitude;
        }
        6 => {
            fade_in -= magnitude;
            fade_out -= magnitude;
        }
        _ => {}
    }
    Some(Configuration {
        transition: kind,
        flags: (args[1] >> 16) & 65535,
        initial: if preset == 2 { (7, 15) } else { (0, 31) },
        goal: if preset == 1 { (15, 7) } else { (29, 2) },
        fade_in: fade_in as i8 as i64,
        fade_out: fade_out as i8 as i64,
    })
}

fn configuration(event: &Event) -> Option<Configuration> {
    if event.arguments.len() < 2 {
        return None;
    }
    let args = if event.opcode == 86 {
        event.arguments.clone()
    } else {
        vec![event.id(), event.arguments[1], 0]
    };
    background86(&args, event.var(5))
}

/// `HGSSMoveScreenTracks.AlphaSample`: BLDALPHA's coefficients.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Alpha {
    pub foreground: i64,
    pub underlay: i64,
    complete: bool,
}

/// `alpha0`: DFB4/E0B4 step byte coefficients by 2 towards their goals.
fn alpha0(c: &Configuration, age: i64, returning: bool) -> Alpha {
    let (mut a, mut b) = (c.initial.0 & 255, c.initial.1 & 255);
    let mut complete = false;
    let updates = (age - i64::from(!returning)).max(0);
    for _ in 0..updates.min(512) {
        let mut done = 0;
        if a < c.goal.0 {
            a = (a + 2) & 255
        } else {
            done += 1
        }
        if b > c.goal.1 {
            b = (b - 2) & 255
        } else {
            done += 1
        }
        if done == 2 {
            let lift = if returning { 2 } else { 0 };
            (a, b) = (c.goal.0 + lift, c.goal.1 - lift);
            complete = true;
            break;
        }
    }
    // BLDALPHA uses five coefficient bits; the hardware saturates 16…31.
    Alpha {
        foreground: (a & 31).min(16),
        underlay: (b & 31).min(16),
        complete,
    }
}

fn alpha0_completion(c: &Configuration, returning: bool) -> i64 {
    (0..520)
        .find(|&age| alpha0(c, age, returning).complete)
        .unwrap_or(520)
}

/// (step, interval, updates) of palette transition 1.
fn palette1_parameters(speed: i64) -> (i64, i64, i64) {
    let signed = speed as i8 as i64;
    let step = if signed < 0 { signed.abs() + 2 } else { 2 };
    (step, signed.max(0) + 1, (16 + step - 1) / step)
}

fn palette1_swap(speed: i64) -> i64 {
    let (_, interval, updates) = palette1_parameters(speed);
    3 + (updates - 1) * interval
}

fn palette1_duration(speed: i64) -> i64 {
    let (_, interval, updates) = palette1_parameters(speed);
    6 + 2 * (updates - 1) * interval
}

/// `palette1`: (fade amount 0…16, swapped) at `age`.
fn palette1(speed: i64, age: i64) -> Option<(i64, bool)> {
    if !(0..palette1_duration(speed)).contains(&age) {
        return None;
    }
    let (step, interval, _) = palette1_parameters(speed);
    let swap = palette1_swap(speed);
    let progress = |start: i64| {
        let elapsed = age - start;
        if elapsed < 1 {
            0
        } else {
            ((1 + (elapsed - 1) / interval) * step).min(16)
        }
    };
    Some(if age < swap {
        (progress(1), false)
    } else {
        (16 - progress(swap), true)
    })
}

/// `HGSSMoveBackgrounds.timing`: frames from a transition's start until wait `phase` (19 → 2, 20 → 0) returns.
pub fn timing(event: &Event, phase: i64) -> Option<i64> {
    if ![16, 18, 86].contains(&event.opcode) || event.arguments.len() < 2 {
        return None;
    }
    let returning = event.opcode == 18;
    let config = configuration(event);
    match (event.arguments[1] & 65535, config) {
        (0, Some(c)) => {
            // Type 0 never writes global phase 2; only palette transition 1 does.
            (phase == 0).then(|| alpha0_completion(&c, returning) + if returning { 4 } else { 1 })
        }
        (1, Some(c)) => {
            let speed = if returning { c.fade_out } else { c.fade_in };
            if phase == 2 {
                return (!returning).then(|| palette1_swap(speed) + 1);
            }
            Some(palette1_duration(speed))
        }
        (2, _) if phase == 0 => Some(1),
        _ => None,
    }
}

#[derive(Deserialize)]
struct Variant {
    image: String,
}

#[derive(Deserialize)]
struct Resource {
    variants: Vec<Variant>,
}

#[derive(Deserialize)]
struct Resources {
    version: i64,
    resources: HashMap<String, Resource>,
}

/// One `HGSSBackgroundPaletteCycles.Cycle`.
#[derive(Deserialize)]
struct Cycle {
    sequence: Vec<usize>,
    durations: Vec<i64>,
    palettes: Vec<Vec<u16>>,
    #[serde(rename = "indexImages")]
    index_images: Vec<String>,
}

impl Cycle {
    /// Age 0 is construction; the first callback loads sequence 0, later waits use the next step's duration.
    fn palette(&self, age: i64) -> Option<&[u16]> {
        let n = self.sequence.len();
        if age < 1 || n == 0 || n != self.durations.len() {
            return None;
        }
        let holds: Vec<i64> = (0..n)
            .map(|i| (self.durations[(i + 1) % n] - 1).max(1))
            .collect();
        let total: i64 = holds.iter().sum();
        let mut position = (age - 1) % total;
        for (i, hold) in holds.iter().enumerate() {
            if position < *hold {
                return self.palettes.get(self.sequence[i]).map(Vec::as_slice);
            }
            position -= hold;
        }
        None
    }
}

#[derive(Deserialize)]
struct Cycles {
    version: i64,
    cycles: HashMap<String, Cycle>,
}

/// `HGSSMoveRasterTracks.duration`: native 76 lasts its first argument.
pub fn raster_duration(args: &[i64]) -> Option<i64> {
    let lifetime = *args.first()?;
    (0..=3600).contains(&lifetime).then(|| lifetime.max(1) + 1)
}

/// `HGSSMoveRasterTracks.sample`: native 76's BG3 line shifts (DS) on `age`, while it writes them.
pub fn raster(args: &[i64], age: i64) -> Option<Vec<i64>> {
    let duration = raster_duration(args)?;
    if !(2..duration - 1).contains(&age) {
        return None;
    }
    // The first table shows the next frame; an HBlank write shows on the following line.
    let phase = ((age - 2) * 2) % 192;
    let mut rows = vec![0; 192];
    for (row, value) in rows.iter_mut().enumerate().take(161).skip(1) {
        let index = (phase + row as i64 - 1) % 192;
        // Source 14C60 rounds fx12, then shifts another 12 bits.
        *value = ((super::sine((index * 341) & 65535) * 131072.0 + 2048.0) / 16_777_216.0).floor()
            as i64;
    }
    Some(rows)
}

/// What a frame shows (`HGSSMoveBackgrounds.Sample`, without raster bands: no move sets flag 32).
#[derive(Clone, Debug, PartialEq)]
pub struct Sample {
    resource: Option<i64>,
    variant: usize,
    tint: u16,
    tint_amount: i64,
    /// BG3 scroll in DS pixels.
    scroll: (i64, i64),
    underlay: Option<i64>,
    underlay_variant: usize,
    foreground_is_bg3: bool,
    alpha: Option<Alpha>,
    /// (cycle group, frame for the palette) while a palette cycle runs.
    palette: Option<(i64, i64)>,
    pub scroll_writes: (bool, bool),
}

/// `HGSSMoveBackgrounds`: the catalog and the pictures a turn's moves use, read on a worker.
pub struct Backgrounds {
    resources: HashMap<String, Resource>,
    cycles: HashMap<String, Cycle>,
    images: HashMap<String, Image>,
}

fn mirrored(setting: i64, actor_is_player: bool, target_is_actor: bool) -> bool {
    let actor = if actor_is_player { 3 } else { 4 };
    let target = if target_is_actor {
        actor
    } else if actor_is_player {
        4
    } else {
        3
    };
    if setting == 2 {
        if actor == target {
            target != 3
        } else {
            target == 3
        }
    } else {
        setting != 0 && target == 3
    }
}

impl Backgrounds {
    /// Reads the catalog under `folder` (`HGSSBattleBackgrounds`) and every picture `events` can show.
    pub fn read(folder: &Path, events: &[&Event]) -> Option<Backgrounds> {
        let resources: Resources = serde_json::from_slice(
            &crate::assets::read(folder.join("HGSSMoveBackgrounds.json")).ok()?,
        )
        .ok()?;
        let cycles: Cycles = serde_json::from_slice(
            &crate::assets::read(folder.join("HGSSBackgroundPaletteCycles.json")).ok()?,
        )
        .ok()?;
        if resources.version != 1 || cycles.version != 1 {
            return None;
        }
        let mut names: Vec<&String> = Vec::new();
        for event in events {
            let id = event.id().to_string();
            if let Some(resource) = resources.resources.get(&id) {
                names.extend(resource.variants.iter().map(|v| &v.image));
            }
            if let Some(cycle) = cycles.cycles.get(&id) {
                names.extend(cycle.index_images.iter());
            }
        }
        names.sort();
        names.dedup();
        let images = names
            .into_iter()
            .filter_map(|n| Some((n.clone(), Image::load(&folder.join(format!("{n}.png")))?)))
            .collect();
        Some(Backgrounds {
            resources: resources.resources,
            cycles: cycles.cycles,
            images,
        })
    }

    /// `HGSSMoveBackgrounds.sample(events:at:actorIsPlayer:targetIsActor:)`.
    pub fn sample(
        &self,
        events: &[Event],
        frame: i64,
        actor_is_player: bool,
        target_is_actor: bool,
    ) -> Option<Sample> {
        let started: Vec<&Event> = events.iter().filter(|e| e.frame <= frame).collect();
        if started.is_empty() {
            return None;
        }
        let has = |id: i64| self.resources.contains_key(&id.to_string());
        // Type 2 performs flag actions only; it does not load a new tilemap.
        let loads: Vec<&Event> = started.iter().copied().filter(|e| e.loads()).collect();
        let event = loads.last().copied();
        let elapsed = event.map_or(0, |e| frame - e.frame);
        let kind = event
            .and_then(|e| e.arguments.get(1))
            .map_or(2, |a| a & 65535);
        let returning = event.is_some_and(|e| e.opcode == 18);
        let prior = loads.iter().rev().skip(1).find(|e| e.opcode != 18).copied();
        let old = prior.map(Event::id).filter(|&id| has(id));
        let mut resource = event.map(Event::id).filter(|&id| !returning && has(id));
        let (mut underlay, mut alpha, mut tint_amount) = (None, None, 0);
        if let Some((e, c)) = event.zip(event.and_then(configuration)) {
            if kind == 0 {
                // The capture shows each coefficient update one display frame earlier than the VM clock.
                alpha = Some(alpha0(&c, elapsed + 1, returning));
                underlay = if returning { old } else { None };
                // The new tilemap is not loaded yet, so nothing is blended (move 433 capture).
                if !returning && elapsed < 2 {
                    resource = None;
                    alpha = None;
                }
                if returning && elapsed > alpha0_completion(&c, true) {
                    alpha = None;
                    underlay = None;
                }
            } else if kind == 1 {
                let speed = if returning { c.fade_out } else { c.fade_in };
                if let Some((amount, swapped)) = palette1(speed, elapsed) {
                    resource = match (swapped, returning) {
                        (true, true) => None,
                        (true, false) => Some(e.id()).filter(|&id| has(id)),
                        (false, true) => old,
                        (false, false) => None,
                    };
                    tint_amount = amount;
                }
            }
        }
        let flipped = mirrored(
            event.map_or(0, |e| e.var(7)),
            actor_is_player,
            target_is_actor,
        );
        // A velocity written on VM tick n already moves the step displayed on tick n − 1.
        let motion_events: Vec<&Event> = events
            .iter()
            .filter(|e| {
                e.frame <= frame
                    || e.opcode == 17
                        && e.arguments.len() == 2
                        && e.arguments[0] < 2
                        && e.frame - 1 <= frame
            })
            .collect();
        let (scroll, writes, palette) =
            motion(&motion_events, frame, actor_is_player, target_is_actor);
        let underlay_variant = usize::from(mirrored(
            prior.map_or(0, |e| e.var(7)),
            actor_is_player,
            target_is_actor,
        ));
        let foreground_is_bg3 = !(returning && kind == 0 && alpha.is_some());
        Some(Sample {
            resource,
            variant: usize::from(flipped),
            tint: if event.is_some_and(|e| e.var(4) & 255 != 0) {
                32767
            } else {
                0
            },
            tint_amount,
            scroll,
            underlay,
            underlay_variant,
            foreground_is_bg3,
            alpha,
            palette: palette.map(|(group, start, stop)| {
                (group, stop.map_or(frame, |s| frame.min(s - 1)) - start)
            }),
            scroll_writes: writes,
        })
    }

    fn picture(&self, resource: i64, variant: usize) -> Option<&Image> {
        let resource = self.resources.get(&resource.to_string())?;
        self.images.get(&resource.variants.get(variant)?.image)
    }

    /// `HGSSMoveBackgroundCompositor.render` over the battle background `base` (its map, unscrolled): 256 × 192
    /// premultiplied pixels. `shake` is task 68's offset in 512-point units; `fade` (RGB555, 0…16) and
    /// `grayscale` are bank 0's palette tasks, which only touch the battle background.
    pub fn render(
        &self,
        sample: &Sample,
        base: &Image,
        shake: (f64, f64),
        fade: Option<(u16, i64)>,
        grayscale: bool,
        raster: Option<&[i64]>,
    ) -> Vec<u32> {
        // The move 69 capture shows no task 68 shake on the axis the scroll task is writing.
        let axis = |scroll: i64, writes: bool, shake: f64| {
            ((scroll as f64 * 2.0 + if writes { 0.0 } else { shake }) / 2.0).floor() as i64
        };
        let bg3 = (
            axis(sample.scroll.0, sample.scroll_writes.0, shake.0),
            axis(sample.scroll.1, sample.scroll_writes.1, shake.1),
        );
        let cycle = sample
            .palette
            .and_then(|(group, age)| Some((self.cycles.get(&group.to_string())?, age)));
        let colors = cycle.and_then(|(c, age)| c.palette(age));
        // A layer: its picture, the palette indices when a cycle recolours it, and whether it is BG3.
        let layer = |resource: Option<i64>, variant: usize, bg3: bool| -> Layer {
            let indices = colors.and_then(|_| {
                let (c, _) = cycle?;
                resource?;
                self.images.get(c.index_images.get(variant)?)
            });
            Layer {
                picture: match indices {
                    Some(image) => Some(image),
                    None => resource.and_then(|r| self.picture(r, variant)),
                },
                indexed: indices.is_some(),
                bg3,
            }
        };
        let foreground = layer(sample.resource, sample.variant, sample.foreground_is_bg3);
        let underlay = layer(
            sample.underlay,
            sample.underlay_variant,
            !sample.foreground_is_bg3,
        );
        let mut out = vec![0u32; 256 * 192];
        for y in 0..192i64 {
            for x in 0..256i64 {
                let color = |layer: &Layer| -> Option<u32> {
                    let (ox, oy) = if layer.bg3 {
                        // Task 76's HBlank writes shift BG3 line by line.
                        let line = raster.and_then(|r| r.get(y as usize)).copied().unwrap_or(0);
                        (bg3.0 + line, bg3.1)
                    } else {
                        (0, 0)
                    };
                    let Some(picture) = layer.picture else {
                        // The battle background (BG2's map), with bank 0's palette tasks.
                        let p = at(base, x + ox, y + oy)?;
                        if sample.tint_amount == 0 && fade.is_none() && !grayscale {
                            return Some(p);
                        }
                        let mut five = to_rgb555(p);
                        if grayscale {
                            five = gray(five);
                        }
                        if let Some((rgb, amount)) = fade {
                            five = blend(five, rgb, amount);
                        }
                        return Some(from_rgb555(blend(five, sample.tint, sample.tint_amount)));
                    };
                    let p = at(picture, x + ox, y + oy)?;
                    let five = if layer.indexed {
                        // Index 255 marks filler tilemap entries, which the capture shows black.
                        let index = ((p >> 16) & 255) as usize;
                        if index == 255 {
                            0
                        } else {
                            *colors?.get(index)?
                        }
                    } else {
                        to_rgb555(p)
                    };
                    Some(from_rgb555(blend(five, sample.tint, sample.tint_amount)))
                };
                let a = color(&foreground);
                let shown = match sample.alpha {
                    Some(alpha) => match (a, color(&underlay)) {
                        (Some(f), Some(u)) => {
                            Some(from_rgb555(alpha_blend(to_rgb555(f), to_rgb555(u), alpha)))
                        }
                        (f, u) => f.or(u),
                    },
                    None => a,
                };
                if let Some(p) = shown {
                    out[(y * 256 + x) as usize] = p | 0xFF00_0000;
                }
            }
        }
        out
    }
}

struct Layer<'a> {
    picture: Option<&'a Image>,
    indexed: bool,
    bg3: bool,
}

/// An opaque pixel of a wrapping map.
fn at(image: &Image, x: i64, y: i64) -> Option<u32> {
    let (w, h) = (i64::from(image.width), i64::from(image.height));
    if w == 0 || h == 0 {
        return None;
    }
    let p = image.pixels[(y.rem_euclid(h) * w + x.rem_euclid(w)) as usize];
    (p >> 24 != 0).then_some(p)
}

fn to_rgb555(p: u32) -> u16 {
    let c = |shift: u32| (((p >> shift) & 255) * 31 + 127) / 255;
    (c(16) | c(8) << 5 | c(0) << 10) as u16
}

fn from_rgb555(c: u16) -> u32 {
    let ch = |v: u16| u32::from(v & 31) * 255 / 31;
    0xFF00_0000 | ch(c) << 16 | ch(c >> 5) << 8 | ch(c >> 10)
}

/// `HGSSSpritePalette.blend`: each five-bit channel moves `amount`/16 of the way to `target`, truncated.
fn blend(color: u16, target: u16, amount: i64) -> u16 {
    let amount = amount.clamp(0, 16) as i32;
    if amount == 0 {
        return color;
    }
    [0, 5, 10].iter().fold(0, |result, shift| {
        let (base, end) = (
            i32::from(color >> shift & 31),
            i32::from(target >> shift & 31),
        );
        result | ((base + (((end - base) * amount) >> 4)) as u16) << shift
    })
}

/// `HGSSMovePaletteTracks.grayscaleRGB555`.
fn gray(c: u16) -> u16 {
    let v = (76 * (c & 31) + 151 * (c >> 5 & 31) + 29 * (c >> 10 & 31)) >> 8;
    v | v << 5 | v << 10
}

/// `blendRGB6`: the hardware adds weighted five-bit channels, truncates and clamps.
fn alpha_blend(foreground: u16, underlay: u16, alpha: Alpha) -> u16 {
    let (a, b) = (
        alpha.foreground.clamp(0, 16) as u16,
        alpha.underlay.clamp(0, 16) as u16,
    );
    [0, 5, 10].iter().fold(0, |result, shift| {
        let channel =
            (((foreground >> shift & 31) * a + (underlay >> shift & 31) * b) >> 4).min(31);
        result | channel << shift
    })
}

type PaletteState = (i64, i64, Option<i64>);

/// `HGSSMoveBackgrounds.motion`: BG3's scroll, which axes the scroll task writes, and the palette cycle.
fn motion(
    events: &[&Event],
    frame: i64,
    actor_is_player: bool,
    target_is_actor: bool,
) -> ((i64, i64), (bool, bool), Option<PaletteState>) {
    let (mut x, mut y, mut vx, mut vy, mut actual_x, mut actual_y) = (0i64, 0i64, 0i64, 0i64, 0, 0);
    let mut writes = (false, false);
    let mut scroll_start: Option<i64> = None;
    let mut palette: Option<PaletteState> = None;
    let wrap = |v: i64| v as i16 as i64;
    for tick in 0..=frame.clamp(0, 3600) {
        for event in events
            .iter()
            .filter(|e| e.opcode == 17 && e.arguments.len() == 2)
        {
            // The displayed scroll step already uses a velocity written on this VM tick.
            let shown = if event.arguments[0] < 2 {
                (event.frame - 1).max(0)
            } else {
                event.frame
            };
            if shown != tick {
                continue;
            }
            let value = wrap(event.arguments[1]);
            match event.arguments[0] {
                0 => vx = value,
                1 => vy = value,
                2 | 3 => x = value, // EEBC also writes X for selector 3.
                _ => {}
            }
        }
        for event in events.iter().filter(|e| [16, 18, 86].contains(&e.opcode)) {
            let Some(c) = configuration(event) else {
                continue;
            };
            let entering = event.opcode != 18;
            let delay = match c.transition {
                1 if entering => palette1_swap(c.fade_in),
                0 if entering => 2,
                _ => 1,
            };
            if event.frame + delay != tick {
                continue;
            }
            if c.flags & 2 != 0 {
                let sign = if mirrored(event.var(6), actor_is_player, target_is_actor) {
                    -1
                } else {
                    1
                };
                (vx, vy) = (event.var(0) * sign, event.var(1) * sign);
                (x, y) = (event.var(2) * sign, event.var(3) * sign);
                // Palette transitions publish their first scroll step with the swap.
                scroll_start = Some(tick + i64::from(!(c.transition == 1 && entering)));
            }
            if c.flags & 128 != 0 {
                palette = Some((event.id(), tick, None));
            }
        }
        for event in events.iter().filter(|e| e.opcode == 18) {
            let Some(c) = configuration(event) else {
                continue;
            };
            let reset = match c.transition {
                0 => alpha0_completion(&c, true) + 1,
                1 => palette1_swap(c.fade_out),
                _ => 1,
            };
            if event.frame + reset == tick {
                // E664 stops only the first task this transition owns, in scroll / bands / palette order.
                if c.flags & 6 != 0 {
                    scroll_start = None;
                } else if c.flags & 96 != 0 {
                    // The bands task: no move sets flag 32, so it never runs here.
                } else if c.flags & 384 != 0
                    && let Some(state) = palette.as_mut()
                {
                    state.2 = Some(tick);
                }
                if c.transition != 2 {
                    (actual_x, actual_y) = (0, 0);
                }
            }
        }
        writes = (false, false);
        if scroll_start.is_some_and(|start| tick >= start) {
            (x, y) = (wrap(x + vx), wrap(y + vy));
            if vx != 0 {
                actual_x = x;
            }
            if vy != 0 {
                actual_y = y;
            }
            writes = (vx != 0, vy != 0);
        }
    }
    ((actual_x, actual_y), writes, palette)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `HGSSMoveRasterTracksTests.sourceRasterStartsAfterTwoFramesAndShiftsTwoLines`.
    #[test]
    fn raster_76_waves_bg3_lines() {
        assert_eq!(raster(&[30], 1), None);
        let first = raster(&[30], 2).expect("active");
        assert_eq!(first[0], 0);
        // Nitro sine quantisation reaches 4096 near 90°.
        assert_eq!((first[49], first[145]), (32, -32));
        let next = raster(&[30], 3).expect("active");
        assert_eq!((next[0], next[1]), (0, first[3]));
        assert_eq!(raster_duration(&[30]), Some(31));
        assert_eq!(raster(&[30], 30), None);
    }

    fn event(frame: i64, opcode: i64, arguments: Vec<i64>, variables: &[(i64, i64)]) -> Event {
        Event {
            frame,
            opcode,
            arguments,
            variables: variables.iter().copied().collect(),
        }
    }

    /// `HGSSMoveScreenTracks.palette1`: the old picture fades to white, swaps, then the new one fades back in.
    #[test]
    fn a_palette_transition_fades_out_swaps_and_fades_in() {
        assert_eq!(palette1_parameters(0), (2, 1, 8));
        assert_eq!((palette1_swap(0), palette1_duration(0)), (10, 20));
        assert_eq!(palette1(0, 0), Some((0, false)));
        assert_eq!(palette1(0, 9), Some((16, false)));
        assert_eq!(palette1(0, 10), Some((16, true)));
        assert_eq!(palette1(0, 19), Some((0, true)));
        assert_eq!(palette1(0, 20), None);
        // A positive speed waits longer between steps; a negative one takes bigger steps.
        assert_eq!(palette1_parameters(1), (2, 2, 8));
        assert_eq!(palette1_parameters(-2), (4, 1, 4));
    }

    #[test]
    fn alpha_zero_steps_two_until_both_goals() {
        let c = background86(&[0, 0, 0], 0).unwrap();
        assert_eq!(alpha0(&c, 1, false).foreground, 0);
        assert_eq!(alpha0(&c, 2, false).foreground, 2);
        let done = alpha0_completion(&c, false);
        let end = alpha0(&c, done, false);
        assert!(
            end.complete && end.foreground == 16 && end.underlay == 2,
            "{end:?}"
        );
    }

    /// Opcode 16 kind 1 with flag 2: the picture swaps in at the palette swap and scrolls from there.
    #[test]
    fn a_palette_background_swaps_in_and_scrolls() {
        let backgrounds = Backgrounds {
            resources: [(
                "7".to_string(),
                Resource {
                    variants: vec![Variant { image: "a".into() }, Variant { image: "b".into() }],
                },
            )]
            .into_iter()
            .collect(),
            cycles: HashMap::new(),
            images: HashMap::new(),
        };
        let events = vec![event(
            4,
            16,
            vec![7, 1 | 2 << 16],
            &[(0, 3), (1, 0), (2, 0), (3, 0)],
        )];
        assert!(backgrounds.sample(&events, 3, true, false).is_none());
        let before = backgrounds.sample(&events, 13, true, false).unwrap();
        assert_eq!((before.resource, before.tint_amount), (None, 16));
        let swapped = backgrounds.sample(&events, 14, true, false).unwrap();
        assert_eq!((swapped.resource, swapped.tint_amount), (Some(7), 16));
        assert_eq!(swapped.scroll, (3, 0));
        let later = backgrounds.sample(&events, 30, true, false).unwrap();
        assert_eq!((later.tint_amount, later.scroll), (0, (51, 0)));
        assert!(later.scroll_writes.0 && !later.scroll_writes.1);
        // Variable 7 = 1 flips the picture when the target is on the player's side.
        let mirrored = vec![event(4, 16, vec![7, 1], &[(7, 1)])];
        assert_eq!(
            backgrounds
                .sample(&mirrored, 14, false, false)
                .unwrap()
                .variant,
            1
        );
        assert_eq!(
            backgrounds
                .sample(&mirrored, 14, true, false)
                .unwrap()
                .variant,
            0
        );
    }

    #[test]
    fn a_cycle_holds_each_palette_for_the_next_steps_duration() {
        let cycle = Cycle {
            sequence: vec![0, 1],
            durations: vec![3, 4],
            palettes: vec![vec![1], vec![2]],
            index_images: Vec::new(),
        };
        let firsts: Vec<u16> = (1..9).map(|age| cycle.palette(age).unwrap()[0]).collect();
        assert_eq!(firsts, [1, 1, 1, 2, 2, 1, 1, 1]);
        assert!(cycle.palette(0).is_none());
    }

    fn empty() -> Backgrounds {
        Backgrounds {
            resources: HashMap::new(),
            cycles: HashMap::new(),
            images: HashMap::new(),
        }
    }

    fn resources() -> std::path::PathBuf {
        std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources/HGSSBattleBackgrounds")
    }

    /// macOS `HGSSMoveScreenTracksTests`: palette transition 1 and opcode 86's packed speeds.
    #[test]
    fn palette_transition_one_and_opcode_86_match_macos() {
        assert_eq!((palette1_duration(0), palette1_swap(0)), (20, 10));
        let amount = |age| palette1(0, age).map(|p| p.0);
        assert_eq!(
            (amount(1), amount(2), amount(9), amount(11)),
            (Some(0), Some(2), Some(16), Some(14))
        );
        assert_eq!(palette1(0, 10).map(|p| p.1), Some(true));
        assert_eq!((palette1_duration(-2), palette1_duration(2)), (12, 48));
        let c = background86(&[52, 128 << 16 | 1, 3 << 16 | 5], 0).unwrap();
        assert_eq!(
            (c.transition, c.flags, c.fade_in, c.fade_out),
            (1, 128, 3, 3)
        );
        assert_eq!((c.initial, c.goal), ((0, 31), (29, 2)));
        assert_eq!(
            background86(&[52, 0, 2 << 16 | 6], 2).unwrap().initial,
            (7, 15)
        );
    }

    /// macOS `HGSSMoveBackgroundMotionTests`.
    #[test]
    fn layers_alpha_and_scroll_match_macos() {
        let catalog = empty();
        let enter = event(0, 16, vec![1, 0], &[]);
        let exit = event(20, 18, vec![1, 0], &[]);
        let entry = catalog
            .sample(std::slice::from_ref(&enter), 5, true, false)
            .unwrap();
        let returning = catalog
            .sample(&[enter.clone(), exit], 25, true, false)
            .unwrap();
        assert!(entry.foreground_is_bg3 && !returning.foreground_is_bg3);

        let half = Alpha {
            foreground: 8,
            underlay: 8,
            complete: false,
        };
        assert_eq!(alpha_blend(31, 31 << 10, half), 15 | 15 << 10);
        let full = Alpha {
            foreground: 16,
            underlay: 16,
            complete: true,
        };
        assert_eq!(alpha_blend(32767, 32767, full), 32767);

        let c = background86(&[1, 0, 0], 0).unwrap();
        assert_eq!(alpha0(&c, 1, false).foreground, 0);
        let first = alpha0(&c, 2, false);
        assert_eq!((first.foreground, first.underlay), (2, 16));
        let last = alpha0(&c, 17, false);
        assert!(last.foreground == 16 && last.underlay == 2 && last.complete);
        assert_eq!(timing(&enter, 0), Some(18));
        assert_eq!(timing(&event(0, 18, vec![1, 0], &[]), 0), Some(20));
        assert_eq!(timing(&enter, 2), None);

        // macOS keeps 512-point units: (26, 36) and (38, 28) there.
        let start = event(
            0,
            16,
            vec![1, 2 << 16 | 2],
            &[(0, 3), (1, -2), (2, 10), (3, 20)],
        );
        let stop = event(4, 18, vec![1, 4 << 16 | 2], &[]);
        assert_eq!(
            catalog
                .sample(std::slice::from_ref(&start), 1, true, false)
                .unwrap()
                .scroll,
            (0, 0)
        );
        assert_eq!(
            catalog
                .sample(std::slice::from_ref(&start), 2, true, false)
                .unwrap()
                .scroll,
            (13, 18)
        );
        assert_eq!(
            catalog
                .sample(&[start, stop], 8, true, false)
                .unwrap()
                .scroll,
            (19, 14)
        );
    }

    /// macOS `HGSSBackgroundPaletteCyclesTests` and `HGSSMoveBackgroundsTests`: the real catalogs.
    #[test]
    fn the_original_catalogs_load_and_psychic_cycles_backward() {
        let folder = resources();
        let Ok(bytes) = std::fs::read(folder.join("HGSSMoveBackgrounds.json")) else {
            return;
        };
        let catalog: Resources = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(catalog.resources.len(), 50);
        let cycles: Cycles = serde_json::from_slice(
            &std::fs::read(folder.join("HGSSBackgroundPaletteCycles.json")).unwrap(),
        )
        .unwrap();
        assert_eq!(cycles.cycles.len(), 19);
        for cycle in cycles.cycles.values() {
            assert_eq!(cycle.sequence.len(), cycle.durations.len());
            assert!(cycle.palettes.iter().all(|p| p.len() == 16));
            assert_eq!(cycle.index_images.len(), 3);
        }
        let psychic = &cycles.cycles["52"];
        assert_eq!(psychic.sequence, [6, 5, 4, 3, 2, 1, 0]);
        assert_eq!(psychic.palette(1), Some(psychic.palettes[6].as_slice()));
        assert_eq!(psychic.palette(2), Some(psychic.palettes[5].as_slice()));
        assert_eq!(psychic.palette(8), Some(psychic.palettes[6].as_slice()));
        // Every picture a move can name loads at its catalog size.
        let all: Vec<Event> = (0..60).map(|id| event(0, 16, vec![id, 1], &[])).collect();
        let refs: Vec<&Event> = all.iter().collect();
        let loaded = Backgrounds::read(&folder, &refs).unwrap();
        assert_eq!(loaded.images.len(), 50 * 3 + 19 * 3);
        // A stop freezes the last palette (opcode 21 loads, the flag-only start runs the cycle).
        let events = [
            event(0, 21, vec![52], &[]),
            event(0, 16, vec![52, 128 << 16 | 2], &[]),
            event(4, 18, vec![52, 256 << 16 | 2], &[]),
        ];
        let before = loaded.sample(&events, 4, true, false).unwrap();
        let after = loaded.sample(&events, 20, true, false).unwrap();
        assert!(before.palette.is_some() && before.palette == after.palette);
        assert_eq!(after.resource, Some(52));
    }
}
