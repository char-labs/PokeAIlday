//! macOS `HGSSTrainerSetupFlow`: "Are you a boy? Or are you a girl?" → "So, you're a … then?" → the name entry
//! (`naming`) → "Your name is …?". The name step itself is drawn by the naming screen.

use super::Assets;
use super::field::{self, DIALOGUE_HEIGHT};
use super::hgss::{self, Rect, WHITE};
use super::keys::Key;
use super::text::Fonts;
use crate::canvas::Canvas;
use crate::l10n::Language;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Step {
    Appearance,
    ConfirmAppearance,
    Name,
    ConfirmName,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Appearance {
    Male,
    Female,
}

/// What the flow asks of its host after a key or click.
#[derive(Clone, PartialEq, Eq, Debug)]
pub enum Outcome {
    None,
    /// Save the card; `confirm_saved(false)` keeps the flow on the name question.
    Commit(String, Appearance),
    Cancel,
}

pub struct TrainerSetup {
    pub step: Step,
    pub appearance: Appearance,
    pub name: String,
    pub answer: usize,
    pub failed: bool,
    /// An existing card only changes its name.
    editing: bool,
}

const ART: [&str; 2] = [
    "HGSSTrainerCardArtwork/intro-male.png",
    "HGSSTrainerCardArtwork/intro-female.png",
];

impl TrainerSetup {
    pub fn new(current: Option<(String, Appearance)>) -> TrainerSetup {
        let editing = current.is_some();
        let (name, appearance) = current.unwrap_or((String::new(), Appearance::Male));
        TrainerSetup {
            step: if editing {
                Step::Name
            } else {
                Step::Appearance
            },
            appearance,
            name,
            answer: 0,
            failed: false,
            editing,
        }
    }

    pub fn line(&self, language: Language) -> String {
        if self.failed {
            return language.s("모험을 저장하지 못해 바꾸지 않았어요.");
        }
        match self.step {
            Step::Appearance => language.s("너는 남자니?\n아니면 여자니?"),
            Step::ConfirmAppearance if self.appearance == Appearance::Male => {
                language.s("그렇구나, 남자구나?")
            }
            Step::ConfirmAppearance => language.s("그렇구나, 여자구나?"),
            Step::Name => language.s("너의 이름을 가르쳐 다오."),
            Step::ConfirmName => {
                language.t("너의 이름은 {name|이구나/구나}?", &[("name", &self.name)])
            }
        }
    }

    /// The name entry finished with a normalized name.
    pub fn named(&mut self, name: String) {
        self.name = name;
        self.answer = 0;
        self.failed = false;
        self.step = Step::ConfirmName;
    }

    /// The name entry was cancelled.
    pub fn naming_cancelled(&mut self) -> Outcome {
        if self.editing {
            Outcome::Cancel
        } else {
            self.answer = 0;
            self.step = Step::Appearance;
            Outcome::None
        }
    }

    /// The host could not save the card.
    pub fn save_failed(&mut self) {
        self.failed = true;
    }

    pub fn key(&mut self, key: Key) -> Option<Outcome> {
        match (key, self.step) {
            (_, Step::Name) => return None,
            (Key::Left, Step::Appearance) => self.appearance = Appearance::Male,
            (Key::Right, Step::Appearance) => self.appearance = Appearance::Female,
            (Key::Up | Key::Down, step) if step != Step::Appearance => {
                self.answer = 1 - self.answer
            }
            (Key::Up | Key::Down, _) => {}
            (Key::Confirm, _) => return Some(self.confirm()),
            (Key::Cancel | Key::Back, _) => return Some(self.back()),
            _ => return None,
        }
        Some(Outcome::None)
    }

    fn confirm(&mut self) -> Outcome {
        match self.step {
            Step::Appearance => {
                self.answer = 0;
                self.step = Step::ConfirmAppearance;
            }
            Step::ConfirmAppearance => {
                self.step = if self.answer == 0 {
                    Step::Name
                } else {
                    Step::Appearance
                };
                self.answer = 0;
            }
            Step::ConfirmName if self.answer == 1 => {
                self.failed = false;
                self.step = Step::Name;
            }
            Step::ConfirmName => return Outcome::Commit(self.name.clone(), self.appearance),
            Step::Name => {}
        }
        Outcome::None
    }

    fn back(&mut self) -> Outcome {
        match self.step {
            Step::Appearance => return Outcome::Cancel,
            Step::ConfirmAppearance => self.step = Step::Appearance,
            Step::ConfirmName => {
                self.failed = false;
                self.step = Step::Name;
            }
            Step::Name => {}
        }
        Outcome::None
    }

    fn pictures(&self) -> Vec<(Appearance, Rect)> {
        // HStack(spacing: 64) of 144-point-wide pictures, centred, 8 points from the top.
        let shown: Vec<Appearance> = match self.step {
            Step::Appearance => vec![Appearance::Male, Appearance::Female],
            _ => vec![self.appearance],
        };
        let width = shown.len() as f64 * 144.0 + (shown.len() as f64 - 1.0) * 64.0;
        let left = (512.0 - width) / 2.0;
        shown
            .into_iter()
            .enumerate()
            .map(|(i, a)| (a, Rect::new(left + i as f64 * 208.0, 8.0, 144.0, 256.0)))
            .collect()
    }

    fn choices_at(&self, fonts: &Fonts, language: Language) -> (f64, f64) {
        let titles = [language.s("예"), language.s("아니요")];
        let (w, h) = field::choices_size(fonts, &[&titles[0], &titles[1]]);
        (512.0 - 8.0 - w, 384.0 - DIALOGUE_HEIGHT - 8.0 - h)
    }

    /// Mouse: hovering a picture or a choice selects it, clicking confirms. `x`, `y` in points.
    pub fn pointer(
        &mut self,
        fonts: &Fonts,
        language: Language,
        (x, y): (f64, f64),
        click: bool,
    ) -> Option<Outcome> {
        if self.step == Step::Appearance {
            let hit = self
                .pictures()
                .into_iter()
                .find(|(_, r)| r.contains((x, y)))?;
            self.appearance = hit.0;
            return Some(if click { self.confirm() } else { Outcome::None });
        }
        if self.step == Step::Name {
            return None;
        }
        let (cx, cy) = self.choices_at(fonts, language);
        let (w, _) = field::choices_size(fonts, &[&language.s("예"), &language.s("아니요")]);
        let row = (0..2).find(|&i| {
            Rect::new(cx + 16.0, cy + 16.0 + i as f64 * 32.0, w - 32.0, 32.0).contains((x, y))
        })?;
        self.answer = row;
        Some(if click { self.confirm() } else { Outcome::None })
    }

    /// The 512×384 question screen (every step but the name entry).
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        language: Language,
        k: f64,
    ) {
        if let Some(background) = assets.image("HGSSTrainerCardArtwork/lower-background.png") {
            canvas.draw_picture(&background, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        for (appearance, rect) in self.pictures() {
            let index = if appearance == Appearance::Male { 0 } else { 1 };
            let dim = self.step == Step::Appearance && appearance != self.appearance;
            if let Some(art) = assets.image(ART[index]) {
                let at = ((rect.x + 8.0) * k, rect.y * k);
                canvas.draw_picture(
                    &art,
                    at,
                    (128.0 * k, 256.0 * k),
                    if dim { 0.55 } else { 1.0 },
                );
            }
            if self.step == Step::Appearance && appearance == self.appearance {
                hgss::stroke_frame(canvas, rect, 6.0, 1.0, 2.0, WHITE, 1.0, k);
            }
        }
        if self.step != Step::Appearance {
            let frame = assets.image("HGSSFieldWindowArtwork/field-window.png");
            let titles = [language.s("예"), language.s("아니요")];
            let at = self.choices_at(fonts, language);
            field::choices(
                canvas,
                fonts,
                frame.as_deref(),
                &[&titles[0], &titles[1]],
                self.answer,
                at,
                k,
            );
        }
        field::dialogue_panel(
            canvas,
            fonts,
            &self.line(language),
            384.0 - DIALOGUE_HEIGHT,
            512.0,
            k,
        );
    }
}
