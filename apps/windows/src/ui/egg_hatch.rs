//! macOS `HGSSEggHatchScreen`: HGSS overlay 95 `HatchEggApp` states 3–7, frame by frame from
//! `HGSSEggArtwork/HGSSEggHatchTimeline.json` (pret/pokeheartgold e1d5a46), on the one 512 × 384 screen. At the cry
//! frame the scene stops and asks whether to name the baby.

use super::Assets;
use super::field;
use super::hgss::{self, Rect};
use super::keys::Key;
use super::text::Fonts;
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use serde::Deserialize;

pub const TIMELINE: &str = "HGSSEggArtwork/HGSSEggHatchTimeline.json";
const BACKGROUND: &str = "HGSSEvolutionArtwork/evolution-background.png";

#[derive(Clone, Debug, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Frame {
    pub x: f64,
    pub y: f64,
    pub cell: u32,
    pub sx: f64,
    pub sy: f64,
    pub show: bool,
    /// The black bars' top edges (each 48 tall).
    pub top: f64,
    pub bottom: f64,
    /// Screen and Pokémon brightness toward white, 0…16.
    pub white: u32,
    pub pokemon: bool,
    pub sprite_white: u32,
}

#[derive(Clone, Debug, Deserialize)]
struct Emitter {
    emitter: i32,
    frame: i32,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Timeline {
    pub frames_per_second: u32,
    emitters: Vec<Emitter>,
    pub cry: i32,
    frames: Vec<Frame>,
}

/// One shell bit of a burst: its texture, centre in DS pixels and opacity.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Particle {
    pub texture: usize,
    pub x: f64,
    pub y: f64,
    pub alpha: f64,
}

impl Timeline {
    pub fn parse(bytes: &[u8]) -> Option<Timeline> {
        serde_json::from_slice::<Timeline>(bytes)
            .ok()
            .filter(|t| !t.frames.is_empty() && t.frames_per_second > 0)
    }

    pub fn frame(&self, tick: i32) -> Option<&Frame> {
        let last = self.frames.len().checked_sub(1)?;
        self.frames.get((tick.max(0) as usize).min(last))
    }

    /// The shell bits of each burst. ponytail: macOS's straight fling with gravity and a fade, not the SPA
    /// program in `HGSSEggEffects.json`; port the SPA emitters if the bursts need to match captures.
    pub fn particles(&self, tick: i32) -> Vec<Particle> {
        self.emitters
            .iter()
            .flat_map(|burst| {
                let age = tick - burst.frame;
                let life = if burst.emitter == 0 { 19 } else { 23 };
                let big = burst.emitter >= 2;
                let count = if big { 8 } else { 4 };
                (0..count)
                    .filter(move |_| (0..life).contains(&age))
                    .map(move |index| {
                        let spread = if big { 0.45 } else { 0.6 };
                        let angle = -std::f64::consts::FRAC_PI_2
                            + (f64::from(index) - f64::from(count - 1) / 2.0) * spread;
                        let speed = if big { 2.6 } else { 1.8 };
                        let t = f64::from(age);
                        Particle {
                            texture: if big { index as usize % 3 } else { 0 },
                            x: 128.0 + angle.cos() * speed * t,
                            y: 112.0 + angle.sin() * speed * t + 0.08 * t * t,
                            alpha: 1.0 - t / f64::from(life),
                        }
                    })
            })
            .collect()
    }
}

/// The scene's pictures; `sprite` is the baby's 80 × 80 front picture.
pub fn files() -> Vec<String> {
    let mut names = vec![BACKGROUND.to_owned()];
    names.extend((0..6).map(|c| format!("HGSSEggArtwork/egg-hatch-{c}.png")));
    names.extend((0..3).map(|i| format!("HGSSEggArtwork/hgss-egg-spa-{i:02}.png")));
    names
}

pub struct Hatch {
    /// The baby's id, for the nickname that follows.
    pub id: String,
    name: String,
    /// The `HGSSPokemonEntry` front sheet, cropped to its first pose by the reader.
    pub sprite: String,
    timeline: Option<Timeline>,
    art: Option<Assets>,
    /// Clock seconds at frame 0.
    start: f64,
    pub tick: i32,
    asking: bool,
    yes: bool,
}

impl Hatch {
    pub fn new(id: String, name: String, sprite: String) -> Hatch {
        Hatch {
            id,
            name,
            sprite,
            timeline: None,
            art: None,
            start: 0.0,
            tick: 0,
            asking: false,
            yes: true,
        }
    }

    /// The pictures and timeline arrived: the scene plays from frame 0, or from the cry when `reduced`.
    pub fn ready(&mut self, art: Assets, timeline: Option<Timeline>, reduced: bool, now: f64) {
        self.art = Some(art);
        self.timeline = timeline;
        self.start = now;
        self.tick = if reduced { self.end() } else { 0 };
    }

    /// The cry frame, where the scene stops and talks; 0 without a timeline.
    pub fn end(&self) -> i32 {
        self.timeline.as_ref().map_or(0, |t| t.cry)
    }

    pub fn ended(&self) -> bool {
        self.art.is_some() && self.tick >= self.end()
    }

    /// The frame timer runs while the scene moves.
    pub fn playing(&self) -> bool {
        self.art.is_some() && !self.ended()
    }

    /// One timer beat: the frame the wall clock reached. True when it changed.
    pub fn advance(&mut self, now: f64) -> bool {
        let Some(t) = &self.timeline else {
            return false;
        };
        let tick =
            (((now - self.start) * f64::from(t.frames_per_second)) as i32).clamp(self.tick, t.cry);
        let changed = tick != self.tick;
        self.tick = tick;
        changed
    }

    fn confirm(&mut self) -> Option<bool> {
        if !self.ended() {
            return None;
        }
        if self.asking {
            return Some(self.yes);
        }
        self.asking = true;
        None
    }

    /// The scene takes every key while it plays; then Enter reads on, ↑↓ pick and Esc says no. `Some(true)` names
    /// the baby, `Some(false)` does not.
    pub fn key(&mut self, key: Key) -> Option<bool> {
        if !self.ended() {
            return None;
        }
        match key {
            Key::Up | Key::Down if self.asking => self.yes = !self.yes,
            Key::Confirm => return self.confirm(),
            Key::Cancel | Key::Back if self.asking => return Some(false),
            Key::Cancel | Key::Back => return self.confirm(),
            _ => {}
        }
        None
    }

    /// A click: a choice when asking, else reads on.
    pub fn click(&mut self, point: (f64, f64), fonts: &Fonts, language: Language) -> Option<bool> {
        if self.asking {
            let (_, rows) = self.choices(fonts, language);
            if let Some(i) = rows.iter().position(|r| r.contains(point)) {
                return Some(i == 0);
            }
            return None;
        }
        self.confirm()
    }

    fn choices(&self, fonts: &Fonts, language: Language) -> ([String; 2], Vec<Rect>) {
        let titles = [language.s("예"), language.s("아니요")];
        let refs = [titles[0].as_str(), titles[1].as_str()];
        let (w, h) = field::choices_size(fonts, &refs);
        let at = (504.0 - w, 384.0 - field::DIALOGUE_HEIGHT - 8.0 - h);
        let rows = (0..2)
            .map(|i| {
                Rect::new(
                    at.0,
                    at.1 + 16.0 + f64::from(i) * field::DIALOGUE_LINE,
                    w,
                    field::DIALOGUE_LINE,
                )
            })
            .collect();
        (titles, rows)
    }

    pub fn line(&self, language: Language) -> String {
        if self.asking {
            language.t(
                "태어난 {pokemon}에게\n이름을 붙이겠습니까?",
                &[("pokemon", &self.name)],
            )
        } else {
            language.t(
                "알에서 {pokemon|이/가} 태어났다!",
                &[("pokemon", &self.name)],
            )
        }
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        window: Option<&Image>,
        k: f64,
    ) {
        let full = Rect::new(0.0, 0.0, 512.0, 384.0);
        // `HatchEggApp` shows the evolution scene's BG3; the panel behind never shows through.
        hgss::fill_rect(canvas, full, 0, 1.0, k);
        let Some(art) = &self.art else {
            return;
        };
        if let Some(background) = art.image(BACKGROUND) {
            canvas.draw_picture(&background, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if let Some(frame) = self.timeline.as_ref().and_then(|t| t.frame(self.tick)) {
            if frame.show
                && let Some(egg) =
                    art.image(&format!("HGSSEggArtwork/egg-hatch-{}.png", frame.cell))
            {
                let (w, h) = (64.0 * frame.sx, 64.0 * frame.sy);
                let at = (frame.x * 2.0 - w / 2.0, frame.y * 2.0 - h / 2.0);
                canvas.draw_picture(&egg, (at.0 * k, at.1 * k), (w * k, h * k), 1.0);
            }
            for bit in self
                .timeline
                .as_ref()
                .map(|t| t.particles(self.tick))
                .unwrap_or_default()
            {
                let file = format!("HGSSEggArtwork/hgss-egg-spa-{:02}.png", bit.texture);
                if let Some(image) = art.image(&file) {
                    let at = (bit.x * 2.0 - 16.0, bit.y * 2.0 - 16.0);
                    canvas.draw_picture(
                        &image,
                        (at.0 * k, at.1 * k),
                        (32.0 * k, 32.0 * k),
                        bit.alpha,
                    );
                }
            }
            for top in [frame.top, frame.bottom] {
                hgss::fill_rect(canvas, Rect::new(0.0, top * 2.0, 512.0, 96.0), 0, 1.0, k);
            }
            if frame.white > 0 {
                hgss::fill_rect(canvas, full, 0xFFFFFF, f64::from(frame.white) / 16.0, k);
            }
            if frame.pokemon
                && let Some(sprite) = art.image(&self.sprite)
            {
                // The front sprite stands on the egg's base line (DS y 136): 80 × 80 centred on (128, 96).
                let (at, size) = ((96.0 * k, 112.0 * k), (160.0 * k, 160.0 * k));
                canvas.draw_picture(&sprite, at, size, 1.0);
                if frame.sprite_white > 0 {
                    canvas.draw_picture(
                        &whitened(&sprite),
                        at,
                        size,
                        f64::from(frame.sprite_white) / 16.0,
                    );
                }
            }
        }
        if self.ended() {
            if self.asking {
                let (titles, _) = self.choices(fonts, language);
                let refs = [titles[0].as_str(), titles[1].as_str()];
                let (w, h) = field::choices_size(fonts, &refs);
                let at = (504.0 - w, 384.0 - field::DIALOGUE_HEIGHT - 8.0 - h);
                field::choices(canvas, fonts, window, &refs, usize::from(!self.yes), at, k);
            }
            field::continue_window(canvas, fonts, &self.line(language), !self.asking, k);
        }
    }
}

/// The picture's shape in white (premultiplied: each channel takes the alpha).
fn whitened(image: &Image) -> Image {
    Image {
        width: image.width,
        height: image.height,
        pixels: image
            .pixels
            .iter()
            .map(|p| {
                let a = p >> 24;
                a << 24 | a << 16 | a << 8 | a
            })
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn timeline() -> Timeline {
        let folder = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        let bytes = std::fs::read(folder.join(TIMELINE)).expect("the hatch timeline");
        Timeline::parse(&bytes).expect("it parses")
    }

    /// The scene runs at 30 Hz up to the cry frame, then stops and talks; keys wait until then.
    #[test]
    fn the_scene_stops_at_the_cry_then_asks_for_a_name() {
        let t = timeline();
        assert_eq!((t.frames_per_second, t.cry), (30, 187));
        assert!(t.frame(t.cry).is_some_and(|f| f.pokemon));
        assert!(t.frame(0).is_some_and(|f| f.show && !f.pokemon));
        assert!(t.particles(55).is_empty() && t.particles(56).len() == 4);
        assert_eq!(t.particles(113).len(), 16);

        let mut hatch = Hatch::new("id".into(), "피츄".into(), String::new());
        hatch.ready(Assets::preloaded(Vec::new()), Some(t), false, 10.0);
        assert!(hatch.playing());
        assert_eq!(hatch.key(Key::Confirm), None);
        assert!(hatch.advance(11.0));
        assert_eq!(hatch.tick, 30);
        assert!(!hatch.advance(10.5)); // The clock never runs back.
        hatch.advance(100.0);
        assert_eq!(hatch.tick, 187);
        assert!(hatch.ended() && !hatch.playing());
        assert_eq!(hatch.line(Language::Korean), "알에서 피츄가 태어났다!");
        assert_eq!(hatch.key(Key::Confirm), None);
        assert_eq!(
            hatch.line(Language::Korean),
            "태어난 피츄에게\n이름을 붙이겠습니까?"
        );
        hatch.key(Key::Down);
        assert_eq!(hatch.key(Key::Confirm), Some(false));
        hatch.key(Key::Up);
        assert_eq!(hatch.key(Key::Confirm), Some(true));
        assert_eq!(hatch.key(Key::Cancel), Some(false));
    }

    /// Reduced motion starts at the cry; every frame draws without the pictures it lacks.
    #[test]
    fn every_frame_draws() {
        let fonts = crate::ui::reference::fonts();
        let assets = crate::ui::reference::assets();
        let t = timeline();
        let mut hatch = Hatch::new(
            "id".into(),
            "피츄".into(),
            "HGSSPokemonEntry/172-front-male.png".into(),
        );
        hatch.ready(Assets::preloaded(Vec::new()), Some(t.clone()), true, 0.0);
        assert!(hatch.ended());
        let mut pictures: Vec<(String, Option<Image>)> = files()
            .into_iter()
            .map(|f| {
                let image = assets.image(&f).map(|i| i.crop(0, 0, i.width, i.height));
                (f, image)
            })
            .collect();
        let sprite = assets.image(&hatch.sprite).map(|i| i.crop(0, 0, 80, 80));
        assert!(sprite.is_some());
        pictures.push((hatch.sprite.clone(), sprite));
        hatch.ready(Assets::preloaded(pictures), Some(t), false, 0.0);
        let mut previous = Vec::new();
        let mut changes = 0;
        for tick in (0..=187).step_by(11) {
            hatch.tick = tick;
            let mut canvas = Canvas::new(512, 384, 0);
            hatch.draw(&mut canvas, &fonts, Language::Korean, None, 1.0);
            changes += usize::from(canvas.pixels != previous);
            previous = canvas.pixels;
        }
        assert!(changes > 5);
        hatch.tick = 187;
        let mut canvas = Canvas::new(512, 384, 0);
        hatch.draw(&mut canvas, &fonts, Language::Korean, None, 1.0);
        crate::ui::reference::save("egg-hatch", &canvas);
    }
}
