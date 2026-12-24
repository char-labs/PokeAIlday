//! macOS `HGSSEvolutionTimeline` (a pure function of the 30 Hz frame, after pret/pokeheartgold
//! `sub_02075E14`) and `HGSSEvolutionScene` with its SPL particles.

use super::hgss::{self, Rect};
use super::text::{self, Face, Fonts, Style};
use super::{Assets, field};
use crate::canvas::{Canvas, Image};
use crate::particle::{self, EmitterInstance, Program, Projection, Sample, Vector, raster};
use std::collections::HashMap;
use std::path::PathBuf;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Message {
    Evolving,
    Congratulations,
    Stopped,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Frame {
    /// BG window rows (top inclusive, bottom exclusive); only the message box shows outside them.
    pub window_top: i32,
    pub window_bottom: i32,
    /// Affine scales, 0x100 = 1.0.
    pub source_scale: i32,
    pub target_scale: i32,
    /// Pokepic blend towards white, 0…16.
    pub sprite_white: i32,
    /// BG blend towards white, 0…16.
    pub background_white: i32,
    /// Whole-screen blend towards black, 0…16.
    pub black: i32,
    pub message: Option<Message>,
    pub message_elapsed: i32,
    pub particle_frame: Option<i32>,
    /// Tick of the front animation the source or evolved Pokémon is playing.
    pub source_tick: Option<i32>,
    pub target_tick: Option<i32>,
}

impl Default for Frame {
    fn default() -> Frame {
        Frame {
            window_top: 0,
            window_bottom: WINDOW_HEIGHT,
            source_scale: FULL_SCALE,
            target_scale: 0,
            sprite_white: 0,
            background_white: 0,
            black: 0,
            message: None,
            message_elapsed: 0,
            particle_frame: None,
            source_tick: None,
            target_tick: None,
        }
    }
}

pub const FRAMES_PER_SECOND: i32 = 30;
const FULL_SCALE: i32 = 0x100;
/// Both Pokepics sit at (128, 80) on the main screen.
const SPRITE_CENTRE: (i32, i32) = (128, 80);
const WINDOW_HEIGHT: i32 = 160;
const WINDOW_CLAMP: i32 = 40;
const FADE_LEVELS: i32 = 16;
/// `HGSSEvolutionArtwork` lengths from the SPL simulation of `HGSSEvolutionEffects.json` (macOS reference export).
pub const SWIRL_LENGTH: i32 = 201;
pub const FINALE_LENGTH: i32 = 72;
/// `HGSSEvolutionScreen`: a Pokémon's front animation lasts 40…120 frames, a message settles for 10.
const MINIMUM_ANIMATION: i32 = 40;
const MAXIMUM_ANIMATION: i64 = 120;
const MESSAGE_SETTLE: i32 = 10;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Timeline {
    pub intro_length: i32,
    pub swirl_length: i32,
    pub finale_length: i32,
    pub reveal_length: i32,
    /// Reduced motion keeps the messages and swaps the Pokémon without flashes, bars or particles.
    pub reduced: bool,
}

/// `PaletteData_BeginPaletteFade`: the first level at once, then two levels every `wait + 1` frames.
pub fn palette_fade_length(wait: i32) -> i32 {
    1 + (FADE_LEVELS / 2 - 1) * (wait + 1)
}

fn palette_fade(elapsed: i32, wait: i32, rising: bool) -> i32 {
    let steps = if elapsed <= 0 {
        0
    } else {
        1 + (elapsed - 1) / (wait + 1)
    };
    let level = FADE_LEVELS.min(steps * 2);
    if rising { level } else { FADE_LEVELS - level }
}

/// `Pokepic_StartPaletteFade`: one level every `delay + 1` frames.
fn sprite_fade(elapsed: i32, delay: i32, rising: bool) -> i32 {
    let level = FADE_LEVELS.min(elapsed.max(0) / (delay + 1));
    if rising { level } else { FADE_LEVELS - level }
}

/// The shrink-and-grow loop: each full cycle doubles the step from 8 up to 64.
fn alternation(elapsed: i32) -> (i32, i32) {
    let (mut source, mut target, mut delta, mut shrinking) = (FULL_SCALE, 0, 8, true);
    for _ in 0..elapsed.max(0) {
        if shrinking {
            source -= delta;
            target += delta;
            if source == 0 {
                shrinking = false;
            }
        } else {
            source += delta;
            target -= delta;
            if target == 0 {
                shrinking = true;
                if delta < 64 {
                    delta *= 2;
                }
            }
        }
    }
    (source, target)
}

pub const MESSAGE_FRAME: i32 = 1 + (FADE_LEVELS / 2 - 1) * 2;
/// The closing fade to black after the player confirms.
pub const CLOSE_LENGTH: i32 = MESSAGE_FRAME;

impl Timeline {
    /// `HGSSEvolutionScreen.timeline` before the front animations are read (`animate`).
    pub fn new(evolving_message: &str, reduced: bool) -> Timeline {
        Timeline {
            intro_length: MINIMUM_ANIMATION
                .max(evolving_message.chars().count() as i32 + MESSAGE_SETTLE),
            swirl_length: SWIRL_LENGTH,
            finale_length: FINALE_LENGTH,
            reveal_length: MINIMUM_ANIMATION,
            reduced,
        }
    }

    /// Both front animations play whole, up to 120 frames each.
    pub fn animate(&mut self, source: i64, target: i64) {
        let length = |frames: i64| frames.clamp(0, MAXIMUM_ANIMATION) as i32;
        self.intro_length = self.intro_length.max(length(source));
        self.reveal_length = self.reveal_length.max(length(target));
    }

    pub fn intro_end(&self) -> i32 {
        MESSAGE_FRAME + self.intro_length
    }
    pub fn playback_tick(&self, proposed: i32, opening_confirmed: bool) -> i32 {
        if opening_confirmed {
            proposed
        } else {
            proposed.min(self.intro_end())
        }
    }
    fn whiten(&self) -> i32 {
        self.intro_end() + 20
    }
    fn alternate(&self) -> i32 {
        self.whiten() + if self.reduced { 0 } else { 40 }
    }
    fn flash(&self) -> i32 {
        self.alternate() + if self.reduced { 0 } else { self.swirl_length }
    }
    fn restore(&self) -> i32 {
        self.flash()
            + if self.reduced {
                0
            } else {
                palette_fade_length(2) + 8
            }
    }
    fn reveal(&self) -> i32 {
        self.restore()
            + if self.reduced {
                0
            } else {
                palette_fade_length(4).max(self.finale_length)
            }
    }
    /// The species changes and the congratulations message prints.
    pub fn commit(&self) -> i32 {
        self.reveal() + self.reveal_length
    }
    /// The scene waits for the player.
    pub fn end(&self) -> i32 {
        self.commit() + 40
    }
    /// B only works while the Pokémon alternate, so an earlier request waits for that state.
    pub fn cancel_frame(&self, requested: i32) -> Option<i32> {
        (requested < self.flash()).then(|| requested.max(self.alternate()))
    }
    fn cancel_restore(&self, cancel: i32) -> i32 {
        cancel
            + if self.reduced {
                0
            } else {
                palette_fade_length(0)
            }
    }
    fn cancel_message(&self, cancel: i32) -> i32 {
        self.cancel_restore(cancel)
            + if self.reduced { 0 } else { FADE_LEVELS }
            + self.reveal_length
    }
    pub fn cancel_end(&self, cancel: i32) -> i32 {
        self.cancel_message(cancel) + 60 + palette_fade_length(1)
    }

    pub fn frame(&self, tick: i32, cancelled: Option<i32>, closed: Option<i32>) -> Frame {
        let mut frame = Frame {
            black: palette_fade(tick, 1, false),
            ..Frame::default()
        };
        if tick >= MESSAGE_FRAME {
            frame.message = Some(Message::Evolving);
            frame.message_elapsed = tick - MESSAGE_FRAME;
            frame.source_tick = (tick < self.intro_end()).then_some(tick - MESSAGE_FRAME);
        }
        if let Some(cancel) = cancelled.filter(|&c| tick >= c) {
            return self.cancelled(frame, tick, cancel);
        }
        if self.reduced {
            if tick >= self.flash() {
                (frame.source_scale, frame.target_scale) = (0, FULL_SCALE);
            }
        } else if tick >= self.whiten() {
            frame.particle_frame = Some(tick - self.whiten());
            frame.sprite_white = sprite_fade(tick - self.whiten(), 4, true);
            frame.window_top = WINDOW_CLAMP.min(2 * (tick - self.whiten()));
            if tick >= self.alternate() {
                (frame.source_scale, frame.target_scale) = alternation(tick - self.alternate());
            }
            if tick >= self.flash() {
                (frame.source_scale, frame.target_scale) = (0, FULL_SCALE);
                frame.window_top = (WINDOW_CLAMP - 2 * (tick - self.flash())).max(0);
                frame.background_white = palette_fade(tick - self.flash(), 2, true);
            }
            if tick >= self.restore() {
                frame.background_white = palette_fade(tick - self.restore(), 4, false);
                frame.sprite_white = sprite_fade(tick - self.restore(), 3, false);
            }
            frame.window_bottom = WINDOW_HEIGHT - frame.window_top;
        }
        if (self.reveal()..self.commit()).contains(&tick) {
            frame.target_tick = Some(tick - self.reveal());
        }
        if tick >= self.commit() {
            frame.message = Some(Message::Congratulations);
            frame.message_elapsed = tick - self.commit();
        }
        if let Some(close) = closed.filter(|&c| tick >= c) {
            frame.black = palette_fade(tick - close, 1, true);
        }
        frame
    }

    fn cancelled(&self, current: Frame, tick: i32, cancel: i32) -> Frame {
        let restore = self.cancel_restore(cancel);
        let message = self.cancel_message(cancel);
        if tick < restore {
            let mut live = self.frame(tick, None, None);
            live.background_white = palette_fade(tick - cancel, 0, true);
            return live;
        }
        let mut frame = current;
        if !self.reduced {
            frame.background_white = palette_fade(tick - restore, 0, false);
            frame.sprite_white = sprite_fade(tick - restore, 0, false);
        }
        let animation = tick - restore - if self.reduced { 0 } else { FADE_LEVELS };
        if animation >= 0 && tick < message {
            frame.source_tick = Some(animation);
        }
        if tick >= message {
            frame.message = Some(Message::Stopped);
            frame.message_elapsed = tick - message;
            frame.black = palette_fade(tick - (message + 60), 1, true);
        }
        frame
    }
}

/// The three messages of the scene.
pub struct Messages {
    pub evolving: String,
    pub congratulations: String,
    pub stopped: String,
}

impl Messages {
    fn text(&self, message: Message) -> &str {
        match message {
            Message::Evolving => &self.evolving,
            Message::Congratulations => &self.congratulations,
            Message::Stopped => &self.stopped,
        }
    }
}

pub const MANIFEST: &str = "HGSSEvolutionArtwork/HGSSEvolutionEffects.json";

/// `HGSSEvolutionArtwork`'s particles: the 13-emitter SPA simulated once, frame 0 being the whitening.
pub struct Particles {
    pub program: Program,
    timeline: particle::Timeline,
    pub swirl_length: i32,
    pub finale_length: i32,
    /// Its textures, read by the worker that simulated it.
    textures: std::cell::RefCell<raster::Textures>,
}

impl Particles {
    /// Emitter 0 starts with the white fade; these join when the Pokémon start alternating, 40 frames later.
    const SWIRL: [usize; 6] = [1, 2, 7, 8, 9, 11];
    const SWIRL_DELAY: i64 = 40;
    const FLASH: [usize; 5] = [3, 4, 5, 6, 10];
    const FINALE: usize = 12;

    /// Simulates the manifest's program (`sub_0207C854` moves every emitter to (0, 8 · 172, 0)).
    pub fn from_manifest(bytes: &[u8]) -> Option<Particles> {
        #[derive(serde::Deserialize)]
        struct Manifest {
            version: i64,
            program: Program,
        }
        let manifest: Manifest = serde_json::from_slice(bytes).ok()?;
        let program = manifest.program;
        if manifest.version != 1 || program.emitters.len() <= Self::FINALE {
            return None;
        }
        let instance = |emitter: usize, start: i64| EmitterInstance {
            emitter_index: emitter,
            start_frame: start,
            position: Vector::new(0.0, 8.0 * 172.0, 0.0),
            ..Default::default()
        };
        let programs = HashMap::from([(0, &program)]);
        // The flash starts on the frame after the last swirl emitter dies, so the swirl is simulated first.
        let mut all: Vec<EmitterInstance> = std::iter::once(instance(0, 0))
            .chain(Self::SWIRL.iter().map(|&e| instance(e, Self::SWIRL_DELAY)))
            .collect();
        let swirl = particle::simulate(&programs, &all, 1, 200, None);
        let swirl_end = (0..all.len())
            .filter_map(|i| swirl.emitter_end_frames.get(&i))
            .max()?;
        let swirl_length = swirl_end + 1 - Self::SWIRL_DELAY;
        let flash = Self::SWIRL_DELAY + swirl_length;
        let restore = flash + i64::from(palette_fade_length(2)) + 8;
        all.extend(Self::FLASH.iter().map(|&e| instance(e, flash)));
        all.push(instance(Self::FINALE, restore));
        let timeline = particle::simulate(&programs, &all, 1, 200, None);
        let finale_end = *timeline.emitter_end_frames.get(&(all.len() - 1))?;
        let textures = std::cell::RefCell::new(raster::Textures::new(PathBuf::new()));
        Some(Particles {
            swirl_length: swirl_length as i32,
            finale_length: (finale_end + 1 - restore) as i32,
            program,
            timeline,
            textures,
        })
    }

    /// Reads the program's textures from `folder` (on the worker), so drawing opens no files.
    pub fn read_textures(&mut self, folder: &std::path::Path) {
        self.textures =
            std::cell::RefCell::new(raster::Textures::preloaded(folder, &self.program.textures));
    }

    pub fn samples(&self, frame: i32) -> &[Sample] {
        usize::try_from(frame)
            .ok()
            .and_then(|f| self.timeline.frames.get(f))
            .map_or(&[], Vec::as_slice)
    }

    /// The 256 × 192 particle plane of a frame (neutral orthographic camera), premultiplied ARGB.
    pub fn plane(&self, frame: i32) -> Option<Image> {
        let programs = HashMap::from([(0, &self.program)]);
        let pixels = raster::render(
            self.samples(frame),
            &programs,
            &|_| Projection::orthographic(),
            &[],
            &mut self.textures.borrow_mut(),
        )?;
        Some(Image {
            width: raster::WIDTH as u32,
            height: raster::HEIGHT as u32,
            pixels,
        })
    }
}

/// `HGSSEvolutionArtwork.messageForeground` from the manifest a worker read.
pub fn ink(manifest: &[u8]) -> u32 {
    #[derive(serde::Deserialize)]
    struct Manifest {
        #[serde(rename = "textColors")]
        text_colors: std::collections::HashMap<String, Vec<u8>>,
    }
    serde_json::from_slice::<Manifest>(manifest)
        .ok()
        .and_then(|m| m.text_colors.get("messageForeground").cloned())
        .filter(|rgb| rgb.len() == 3)
        .map_or(hgss::INK, |rgb| {
            u32::from(rgb[0]) << 16 | u32::from(rgb[1]) << 8 | u32::from(rgb[2])
        })
}

/// The pictures the scene reads (the Pokémon are `HGSSPokemonEntry` front sheets, cropped to 80).
pub fn files() -> [&'static str; 2] {
    [
        "HGSSEvolutionArtwork/evolution-background.png",
        "HGSSEvolutionArtwork/evolution-message-window.png",
    ]
}

/// `HGSSEvolutionScene`: one frame on the 512 × 384 main screen. `source` and `target` are the 80 × 80 front
/// pictures in the pose of their sample; `printed` shows every character at once; `prompt` draws the ▼.
#[allow(clippy::too_many_arguments)]
pub fn draw(
    canvas: &mut Canvas,
    fonts: &Fonts,
    assets: &Assets,
    frame: &Frame,
    messages: &Messages,
    source: (Option<&Image>, crate::entry::Sample),
    target: (Option<&Image>, crate::entry::Sample),
    ink: u32,
    particles: Option<&Particles>,
    printed: bool,
    prompt: bool,
    k: f64,
) {
    hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), 0x000000, 1.0, k);
    let mut plane = Canvas::new(canvas.width, (384.0 * k).round() as u32, 0xFF00_0000);
    if let Some(background) = assets.image(files()[0]).as_deref() {
        plane.draw_picture(background, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
    }
    if frame.background_white > 0 {
        plane.tint_rect(
            0.0,
            0.0,
            f64::from(plane.width),
            f64::from(plane.height),
            0xFFFFFF,
            f64::from(frame.background_white) / f64::from(FADE_LEVELS),
        );
    }
    for ((picture, sample), scale) in [(source, frame.source_scale), (target, frame.target_scale)] {
        let Some(picture) = picture else { continue };
        // `PokepicManager_DrawAll`: an integer quad (size · scale) >> 8 wide, from centre − size / 2.
        let side =
            |size: u32, stretch: f64| (f64::from((size as i32 * scale) >> 8) * stretch) as i32;
        let (w, h) = (
            side(picture.width, sample.scale_x),
            side(picture.height, sample.scale_y),
        );
        if w <= 0 || h <= 0 {
            continue;
        }
        let centre = (
            (f64::from(SPRITE_CENTRE.0) + sample.x) * 2.0,
            (f64::from(SPRITE_CENTRE.1) + sample.y) * 2.0,
        );
        let left = centre.0 - f64::from(w / 2) * 2.0;
        let top = centre.1 - f64::from(h / 2) * 2.0;
        let whitened = whiten(
            picture,
            f64::from(frame.sprite_white) / f64::from(FADE_LEVELS),
        );
        plane.draw_affine(
            &whitened,
            (left * k, top * k),
            (f64::from(w) * 2.0 * k, f64::from(h) * 2.0 * k),
            (1.0, 1.0),
            sample.rotation,
            (centre.0 * k, centre.1 * k),
            1.0,
        );
    }
    // The SPL particles in front of the pictures.
    // ponytail: drawn over the pictures instead of depth-tested with them as Pokepic quads; the scene's
    // particles sit in front of both pictures, so only a particle behind a picture would differ.
    if let Some(plane_image) = frame
        .particle_frame
        .and_then(|f| particles.and_then(|p| p.plane(f)))
    {
        plane.draw_picture(&plane_image, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
    }
    // The clamping window: the plane shows only between its rows.
    let (top, bottom) = (
        (f64::from(frame.window_top) * 2.0 * k).round() as usize,
        (f64::from(frame.window_bottom) * 2.0 * k).round() as usize,
    );
    let width = canvas.width as usize;
    for row in top..bottom.min(plane.height as usize) {
        let at = row * width;
        canvas.pixels[at..at + width].copy_from_slice(&plane.pixels[at..at + width]);
    }
    if let Some(window) = assets.image(files()[1]).as_deref() {
        field::symmetric_artwork(canvas, window, 288.0, k);
    }
    if let Some(message) = frame.message {
        let text = messages.text(message);
        // One character a frame; a line never reflows, since lines break only at "\n".
        let shown: String = if printed {
            text.to_owned()
        } else {
            text.chars()
                .take(frame.message_elapsed.max(0) as usize)
                .collect()
        };
        field::dialogue_text(canvas, fonts, &shown, (32.0, 304.0), ink, k);
    }
    if prompt {
        let arrow = Style::new(Face::Secondary, 18.0, ink);
        text::draw(fonts, canvas, arrow, "▼", (474.0, 342.0), k, 1.0);
    }
    if frame.black > 0 {
        canvas.tint_rect(
            0.0,
            0.0,
            f64::from(canvas.width),
            f64::from(canvas.height),
            0,
            f64::from(frame.black) / f64::from(FADE_LEVELS),
        );
    }
}

/// `HGSSSpritePalette.image(tint: 0x7FFF, amount:)`: each colour moved towards white.
fn whiten(picture: &Image, amount: f64) -> Image {
    if amount <= 0.0 {
        return Image {
            width: picture.width,
            height: picture.height,
            pixels: picture.pixels.clone(),
        };
    }
    let pixels = picture
        .pixels
        .iter()
        .map(|&p| {
            let a = p >> 24;
            if a == 0 {
                return p;
            }
            let channel = |shift: u32| {
                let c = f64::from((p >> shift) & 0xFF);
                ((c + (f64::from(a) - c) * amount).round() as u32).min(a) << shift
            };
            a << 24 | channel(16) | channel(8) | channel(0)
        })
        .collect();
    Image {
        width: picture.width,
        height: picture.height,
        pixels,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_scene_runs_through_its_states() {
        let timeline = Timeline::new("오잉..? 파이리의 상태가...!", false);
        let start = timeline.frame(0, None, None);
        assert_eq!((start.black, start.message), (16, None));
        let shown = timeline.frame(MESSAGE_FRAME, None, None);
        assert_eq!((shown.black, shown.message), (0, Some(Message::Evolving)));
        // The opening waits at its end until the player confirms.
        assert_eq!(timeline.playback_tick(999, false), timeline.intro_end());
        let swapped = timeline.frame(timeline.commit(), None, None);
        assert_eq!(
            (swapped.source_scale, swapped.target_scale, swapped.message),
            (0, 0x100, Some(Message::Congratulations))
        );
        assert_eq!(swapped.background_white, 0);
        // Stopping during the alternation restores the source and prints the stopped message.
        let cancel = timeline.cancel_frame(timeline.intro_end()).unwrap();
        let stopped = timeline.frame(timeline.cancel_end(cancel) - 20, Some(cancel), None);
        assert_eq!(stopped.message, Some(Message::Stopped));
        assert_eq!(timeline.cancel_frame(timeline.commit()), None);
        // The source plays in the opening, the evolved one before the congratulations, each to its end.
        assert_eq!((shown.source_tick, shown.target_tick), (Some(0), None));
        let mut longer = Timeline::new("오잉..? 파이리의 상태가...!", false);
        longer.animate(70, 500);
        assert_eq!((longer.intro_length, longer.reveal_length), (70, 120));
        let last = longer.frame(longer.commit() - 1, None, None);
        assert_eq!((last.source_tick, last.target_tick), (None, Some(119)));
        let restored = timeline.frame(timeline.cancel_message(cancel) - 1, Some(cancel), None);
        assert_eq!(restored.source_tick, Some(timeline.reveal_length - 1));
        assert_eq!(alternation(32), (0, 0x100));
        assert_eq!(alternation(64), (0x100, 0));
    }
}
