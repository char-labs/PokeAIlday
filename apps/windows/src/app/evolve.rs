//! `HGSSEvolutionScreen` in the game panel (`PetView+Evolution`): plays at 30 Hz over the main menu or the
//! meadow when a party member waits to evolve. Enter confirms, Ctrl+C (macOS ⌘C) or the corner button stops it.

use super::fight;
use super::starter::resource_root;
use pokeailday::canvas::{Canvas, Image};
use pokeailday::entry::{Animation, Catalog, Sample};
use pokeailday::l10n::Language;
use pokeailday::ui::Assets;
use pokeailday::ui::evolution::{self, Messages, Timeline};
use pokeailday::ui::hgss::{self, Rect};
use pokeailday::ui::text::{self, Face, Fonts, Style};

/// The timer's period: one 30 Hz frame.
pub const FRAME_MS: u32 = 33;

pub struct Files {
    images: Vec<(String, Option<Image>)>,
    manifest: Vec<u8>,
    particles: Option<evolution::Particles>,
    /// The source's and the evolved Pokémon's front animations.
    animations: [Animation; 2],
}

pub enum Event {
    /// The congratulations frame: the species changes.
    Commit,
    /// The scene closed; true when it evolved.
    Finish(bool),
    /// The evolved Pokémon has a move to learn: the learning panel opens over the scene.
    OpenLearning,
}

pub struct Evolution {
    pub index: usize,
    /// `EvolutionStonePanel`: the stone used at the congratulations; B cannot stop it (`allowsCancel: false`).
    pub stone: Option<String>,
    source_dex: u32,
    target_dex: u32,
    shiny: bool,
    messages: Messages,
    timeline: Timeline,
    reduced: bool,
    /// Clock seconds at frame 0; moved when the scene resumes after waiting.
    start: f64,
    tick: i32,
    opening_confirmed: bool,
    cancelled: Option<i32>,
    closed: Option<i32>,
    committed: bool,
    pub learning_opened: bool,
    art: Option<(Assets, u32)>,
    /// The SPL particles; `None` without the artwork or with reduced motion.
    particles: Option<evolution::Particles>,
    animations: [Animation; 2],
}

impl Evolution {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        index: usize,
        name: &str,
        target_name: &str,
        (source_dex, target_dex): (u32, u32),
        shiny: bool,
        language: Language,
        reduced: bool,
        now: f64,
    ) -> Evolution {
        let messages = Messages {
            evolving: language.t("오잉..? {pokemon}의 상태가...!", &[("pokemon", name)]),
            congratulations: language.t(
                "축하합니다! {pokemon|으로/로} 진화했습니다!",
                &[("pokemon", target_name)],
            ),
            stopped: language.t("어라…? {pokemon}의 변화가 멈췄다!", &[("pokemon", name)]),
        };
        Evolution {
            index,
            stone: None,
            source_dex,
            target_dex,
            shiny,
            timeline: Timeline::new(&messages.evolving, reduced),
            messages,
            reduced,
            start: now,
            tick: 0,
            opening_confirmed: false,
            cancelled: None,
            closed: None,
            committed: false,
            learning_opened: false,
            art: None,
            particles: None,
            animations: Default::default(),
        }
    }

    fn sheet(&self, dex: u32) -> String {
        let shiny = if self.shiny { "-shiny" } else { "" };
        format!("HGSSPokemonEntry/{dex:03}-front-male{shiny}.png")
    }

    /// Reads the scene's pictures on a worker and posts `message` with a `Box<Files>`.
    pub fn fetch(&self, window: usize, message: u32) {
        let mut names: Vec<String> = evolution::files().iter().map(|&n| n.to_owned()).collect();
        let species = [self.source_dex, self.target_dex];
        names.extend(species.map(|dex| self.sheet(dex)));
        std::thread::spawn(move || {
            let Some(root) = resource_root() else {
                return;
            };
            let files = Files {
                images: names
                    .into_iter()
                    .map(|n| {
                        let image = fight::read(&root, &n);
                        (n, image)
                    })
                    .collect(),
                manifest: pokeailday::assets::read(root.join(evolution::MANIFEST))
                    .unwrap_or_default(),
                particles: None,
                animations: pokeailday::assets::read(
                    root.join("HGSSPokemonEntry/HGSSPokemonEntry.json"),
                )
                .ok()
                .and_then(|bytes| Catalog::parse(&bytes))
                .map(|c| species.map(|dex| c.animation(dex, false).cloned().unwrap_or_default()))
                .unwrap_or_default(),
            };
            let mut files = files;
            // The SPL simulation and its textures, here so the UI thread only draws.
            files.particles = evolution::Particles::from_manifest(&files.manifest).map(|mut p| {
                p.read_textures(&root.join("HGSSEvolutionArtwork"));
                p
            });
            let files = Box::into_raw(Box::new(files));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if windows_sys::Win32::UI::WindowsAndMessaging::PostMessageW(
                    window as windows_sys::Win32::Foundation::HWND,
                    message,
                    0,
                    files as isize,
                ) == 0
                {
                    drop(Box::from_raw(files));
                }
            }
        });
    }

    /// The pictures arrived: the scene starts from its first frame.
    pub fn ready(&mut self, files: Files, now: f64) {
        let ink = evolution::ink(&files.manifest);
        self.art = Some((Assets::preloaded(files.images), ink));
        self.particles = files.particles.filter(|_| !self.reduced);
        let [source, target] = &files.animations;
        self.timeline.animate(source.duration(), target.duration());
        self.animations = files.animations;
        self.start = now;
        self.tick = 0;
    }

    fn released(&self) -> bool {
        self.opening_confirmed || self.cancelled.is_some()
    }
    fn waits_to_start(&self) -> bool {
        !self.released() && self.tick == self.timeline.intro_end()
    }
    fn waits_for_confirm(&self) -> bool {
        self.cancelled.is_none() && self.closed.is_none() && self.tick >= self.timeline.end()
    }
    /// The corner button and Ctrl+C work while the Pokémon have not finished alternating.
    pub fn can_cancel(&self) -> bool {
        self.stone.is_none()
            && self.cancelled.is_none()
            && self.timeline.cancel_frame(self.tick).is_some()
    }

    /// The frame timer runs while the scene moves: not before its pictures, not while the opening waits.
    pub fn playing(&self) -> bool {
        self.art.is_some() && !self.waits_to_start()
    }

    /// One timer beat: the frame the wall clock reached (slow frames are dropped, as `play` does).
    pub fn advance(&mut self, now: f64) -> Option<Event> {
        self.art.as_ref()?;
        let elapsed = ((now - self.start) * f64::from(evolution::FRAMES_PER_SECOND)) as i32;
        self.tick = self
            .timeline
            .playback_tick(elapsed.max(self.tick), self.released());
        if self.waits_to_start() {
            return None;
        }
        if let Some(cancel) = self.cancelled {
            return (self.tick >= self.timeline.cancel_end(cancel)).then_some(Event::Finish(false));
        }
        if !self.committed && self.tick >= self.timeline.commit() {
            self.committed = true;
            return Some(Event::Commit);
        }
        self.closed
            .filter(|&close| self.tick >= close + evolution::CLOSE_LENGTH)
            .map(|_| Event::Finish(true))
    }

    /// Resumes the clock from the current frame after a wait.
    fn resume(&mut self, now: f64) {
        self.start = now - f64::from(self.tick) / f64::from(evolution::FRAMES_PER_SECOND);
    }

    /// Enter or a click: starts the evolution after the opening, or closes the finished scene (first offering
    /// a move to learn when `learning`).
    pub fn confirm(&mut self, learning: bool, now: f64) -> Option<Event> {
        if self.waits_to_start() {
            self.opening_confirmed = true;
            self.resume(now);
        } else if self.waits_for_confirm() && !self.learning_opened {
            if learning {
                self.learning_opened = true;
                return Some(Event::OpenLearning);
            }
            self.closed = Some(self.tick);
        }
        None
    }

    /// The learning panel over the scene finished: the scene closes.
    pub fn learning_done(&mut self) {
        self.learning_opened = false;
        self.closed = Some(self.tick);
    }

    pub fn cancel(&mut self, now: f64) {
        if !self.can_cancel() {
            return;
        }
        self.cancelled = if self.opening_confirmed {
            self.timeline.cancel_frame(self.tick)
        } else {
            Some(self.tick.max(self.timeline.intro_end()))
        };
        self.resume(now);
    }

    /// "진화 취소  Ctrl+C" at the top right, padded 6 × 2 inside 4 points.
    fn cancel_button(&self, fonts: &Fonts, language: Language) -> (Rect, String, Style) {
        let label = language.s("진화 취소  Ctrl+C");
        let style = Style::new(Face::Secondary, 18.0, 0xFFFFFF);
        let w = fonts.width(style, &label) + 12.0;
        let h = fonts.line_height(Face::Secondary, 18.0) + 4.0;
        (Rect::new(512.0 - 4.0 - w, 4.0, w, h), label, style)
    }

    pub fn hits_cancel(&self, fonts: &Fonts, language: Language, point: (f64, f64)) -> bool {
        self.can_cancel() && self.cancel_button(fonts, language).0.contains(point)
    }

    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let Some((assets, ink)) = &self.art else {
            hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), 0, 1.0, k);
            return;
        };
        let frame = self.timeline.frame(self.tick, self.cancelled, self.closed);
        let samples = [
            self.animations[0].sample(frame.source_tick.map(i64::from)),
            self.animations[1].sample(frame.target_tick.map(i64::from)),
        ];
        let pose = |dex: u32, sample: &Sample| {
            assets
                .image(&self.sheet(dex))
                .map(|sheet| sheet.crop(sample.pose * 80, 0, 80, 80))
        };
        let (source, target) = (
            pose(self.source_dex, &samples[0]),
            pose(self.target_dex, &samples[1]),
        );
        let prompt = self.waits_to_start()
            || (self.waits_for_confirm() && !self.learning_opened && self.tick / 8 % 2 == 0);
        evolution::draw(
            canvas,
            fonts,
            assets,
            &frame,
            &self.messages,
            (source.as_ref(), samples[0]),
            (target.as_ref(), samples[1]),
            *ink,
            self.particles.as_ref(),
            self.reduced,
            prompt,
            k,
        );
        if self.can_cancel() {
            let (rect, label, style) = self.cancel_button(fonts, language);
            hgss::fill_rect(canvas, rect, 0, 0.55, k);
            text::draw(
                fonts,
                canvas,
                style,
                &label,
                (rect.x + 6.0, rect.y + 2.0),
                k,
                1.0,
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scene() -> Evolution {
        let mut scene = Evolution::new(
            0,
            "파이리",
            "리자드",
            (4, 5),
            false,
            Language::Korean,
            false,
            0.0,
        );
        scene.art = Some((Assets::preloaded(Vec::new()), 0));
        scene
    }

    #[test]
    fn the_scene_waits_commits_then_closes() {
        let mut s = scene();
        let fps = f64::from(evolution::FRAMES_PER_SECOND);
        assert!(s.advance(100.0).is_none() && !s.playing());
        s.confirm(false, 100.0);
        assert!(s.playing());
        let commit = f64::from(s.timeline.commit() - s.timeline.intro_end());
        assert!(matches!(
            s.advance(100.0 + commit / fps + 0.001),
            Some(Event::Commit)
        ));
        let end = f64::from(s.timeline.end() - s.timeline.intro_end());
        s.advance(100.0 + end / fps + 0.001);
        assert!(matches!(s.confirm(true, 101.0), Some(Event::OpenLearning)));
        s.learning_done();
        let close = end + f64::from(evolution::CLOSE_LENGTH);
        assert!(matches!(
            s.advance(100.0 + close / fps + 0.001),
            Some(Event::Finish(true))
        ));
    }

    #[test]
    fn ctrl_c_stops_it_before_the_flash() {
        let mut s = scene();
        s.advance(100.0);
        s.cancel(100.0);
        assert!(!s.can_cancel());
        let end = f64::from(s.timeline.cancel_end(s.cancelled.unwrap()) - s.tick);
        assert!(matches!(
            s.advance(100.0 + end / f64::from(evolution::FRAMES_PER_SECOND) + 0.001),
            Some(Event::Finish(false))
        ));
    }
}
