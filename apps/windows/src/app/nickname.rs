//! After a capture: `HGSSNicknameQuestion`, then `HGSSNamingScreen` on both screens (`PetView+Panels`
//! `nicknameQuestion` and `namingOverlay`). The pictures are read on a worker before the screens show.

use super::fight;
use super::starter::resource_root;
use pokeailday::adventure::NicknameOffer;
use pokeailday::battle::fighter::Sex;
use pokeailday::canvas::{Canvas, Image};
use pokeailday::l10n::Language;
use pokeailday::ui::keys::Key;
use pokeailday::ui::naming::{self, Naming};
use pokeailday::ui::text::Fonts;
use pokeailday::ui::trainer_setup::{self, Appearance, Step, TrainerSetup};
use pokeailday::ui::{Assets, battle};

const BACKDROP: &str = "HGSSBattlefieldArtwork/battlefield-general-0-intro.png";
const COMMANDS: &str = "HGSSBattlePartyArtwork/command-backdrop.png";
/// One DS frame.
const FRAME: f64 = 1.0 / 60.0;

/// What a worker read for the two screens.
pub struct Files {
    images: Vec<(String, Option<Image>)>,
    manifest: Vec<u8>,
}

pub enum Outcome {
    /// `renamePokemon` with the entered text.
    Name(String),
    /// 아니요, or the naming cancelled: `dismissNicknameOffer`.
    Dismiss,
    /// The Trainer Card's 이름 바꾸기 committed (`setTrainer(name:appearance:)`).
    Trainer(String, Appearance),
}

impl From<naming::Outcome> for Outcome {
    fn from(outcome: naming::Outcome) -> Outcome {
        match outcome {
            naming::Outcome::Commit(text) => Outcome::Name(text),
            naming::Outcome::Cancel => Outcome::Dismiss,
        }
    }
}

pub struct Nickname {
    pub offer: NicknameOffer,
    cursor: usize,
    /// When the question's fade-in began, and when 예 began its fade-out.
    opened: f64,
    answered: Option<f64>,
    reduce_motion: bool,
    language: Language,
    naming: Option<Box<Naming>>,
    art: Option<(Assets, naming::Artwork)>,
    /// 이름 바꾸기 from the party: the naming screen alone, in the one-screen panel (`dualScreen: false`).
    pub single: bool,
    /// The Trainer Card's 이름 바꾸기: `HGSSTrainerSetupFlow(current:)` instead of a Pokémon.
    setup: Option<TrainerSetup>,
}

impl Nickname {
    pub fn new(
        offer: NicknameOffer,
        language: Language,
        reduce_motion: bool,
        now: f64,
    ) -> Nickname {
        Nickname {
            offer,
            cursor: 0,
            opened: now,
            answered: None,
            reduce_motion,
            language,
            naming: None,
            art: None,
            single: false,
            setup: None,
        }
    }

    /// The Trainer Card's 이름 바꾸기: appearance, name and confirmation, in the one-screen panel.
    pub fn trainer(
        name: &str,
        appearance: Appearance,
        language: Language,
        korean: bool,
        reduce_motion: bool,
        now: f64,
    ) -> Nickname {
        let offer = NicknameOffer {
            id: String::new(),
            name: name.to_owned(),
            shiny: false,
            gender: Sex::Genderless,
            chain: Vec::new(),
        };
        let mut flow = Nickname::new(offer, language, reduce_motion, now);
        flow.single = true;
        // Editing starts on the name entry (`HGSSTrainerSetupFlow(current:)`).
        flow.setup = Some(TrainerSetup::new(Some((name.to_owned(), appearance))));
        flow.setup_outcome(trainer_setup::Outcome::None, korean, now);
        flow
    }

    pub fn is_trainer(&self) -> bool {
        self.setup.is_some()
    }

    /// The party's 이름 바꾸기: straight to the naming screen with the current `nickname`.
    pub fn rename(
        offer: NicknameOffer,
        nickname: &str,
        language: Language,
        korean: bool,
        reduce_motion: bool,
        now: f64,
    ) -> Nickname {
        let mut flow = Nickname::new(offer, language, reduce_motion, now);
        flow.single = true;
        flow.open_naming(nickname, korean, now);
        flow
    }

    fn sprite_name(dex: u32) -> String {
        format!("PokemonSprites/{dex}.png")
    }

    fn icon_name(&self) -> String {
        match (&self.setup, self.offer.chain.first()) {
            (Some(setup), _) => format!(
                "HGSSTrainerCardArtwork/intro-{}.png",
                if setup.appearance == Appearance::Male {
                    "male"
                } else {
                    "female"
                }
            ),
            (None, Some(dex)) => format!("PokemonMenuIcons/menu-{dex}.png"),
            (None, None) => String::new(),
        }
    }

    /// Reads the naming artwork, the backdrops and the sprites on a worker; posts `message` with a `Box<Files>`.
    pub fn fetch(&self, window: usize, message: u32) {
        let mut names: Vec<String> = self
            .offer
            .chain
            .iter()
            .map(|&d| Self::sprite_name(d))
            .collect();
        if self.offer.shiny {
            names.push(format!("PokemonSprites/{}-shiny.png", self.offer.chain[0]));
        }
        names.extend([BACKDROP.to_owned(), COMMANDS.to_owned(), self.icon_name()]);
        if self.setup.is_some() {
            names.extend(
                [
                    "HGSSTrainerCardArtwork/intro-male.png",
                    "HGSSTrainerCardArtwork/intro-female.png",
                    "HGSSTrainerCardArtwork/lower-background.png",
                    "HGSSFieldWindowArtwork/field-window.png",
                ]
                .map(String::from),
            );
        }
        std::thread::spawn(move || {
            let Some(root) = resource_root() else {
                return;
            };
            if let Ok(entries) = std::fs::read_dir(root.join(naming::DIRECTORY)) {
                names.extend(entries.filter_map(|e| {
                    let name = e.ok()?.file_name().into_string().ok()?;
                    name.ends_with(".png")
                        .then(|| format!("{}/{name}", naming::DIRECTORY))
                }));
            }
            let files = Files {
                images: names
                    .into_iter()
                    .map(|n| {
                        let image = fight::read(&root, &n);
                        (n, image)
                    })
                    .collect(),
                manifest: std::fs::read(root.join(naming::MANIFEST)).unwrap_or_default(),
            };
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

    pub fn ready(&mut self, files: Files) {
        let artwork = naming::Artwork::parse(&files.manifest);
        self.art = Some((Assets::preloaded(files.images), artwork));
    }

    pub fn naming(&mut self) -> Option<&mut Naming> {
        self.naming.as_deref_mut()
    }

    /// `SelectedPaletteData_SetTimedFadeParams`: 16 (black) to 0, two levels every two frames.
    fn fade(&self, now: f64) -> f64 {
        if self.reduce_motion {
            return 0.0;
        }
        let level = |since: f64| (((now - since) / FRAME / 2.0).floor() * 2.0).clamp(0.0, 16.0);
        match self.answered {
            Some(at) => level(at) / 16.0,
            None => 1.0 - level(self.opened) / 16.0,
        }
    }

    /// The frame timer runs while a fade or the naming animates.
    pub fn animating(&self, now: f64) -> bool {
        match &self.naming {
            Some(naming) => naming.animating(),
            None => !self.reduce_motion && (self.answered.is_some() || self.fade(now) > 0.0),
        }
    }

    /// 예 once its fade-out ends: the naming screen opens.
    pub fn tick(&mut self, now: f64, korean: bool) -> Option<Outcome> {
        if let Some(naming) = &mut self.naming {
            let outcome = naming.tick(now);
            return self.settle(outcome, korean, now);
        }
        if self.answered.is_some() && self.fade(now) >= 1.0 {
            self.open_naming("", korean, now);
        }
        None
    }

    /// What the naming screen ended with: a Pokémon's name, or back to the trainer setup with the name.
    pub fn settle(
        &mut self,
        outcome: Option<naming::Outcome>,
        korean: bool,
        now: f64,
    ) -> Option<Outcome> {
        let outcome = outcome?;
        let Some(setup) = &mut self.setup else {
            return Some(Outcome::from(outcome));
        };
        match outcome {
            naming::Outcome::Commit(text) => {
                // An empty name stays on the name entry, as on macOS.
                let name = pokeailday::link::message::normalized_name(&text)?;
                setup.named(name);
                self.naming = None;
                None
            }
            naming::Outcome::Cancel => {
                self.naming = None;
                let outcome = setup.naming_cancelled();
                self.setup_outcome(outcome, korean, now)
            }
        }
    }

    fn setup_outcome(
        &mut self,
        outcome: trainer_setup::Outcome,
        korean: bool,
        now: f64,
    ) -> Option<Outcome> {
        let setup = self.setup.as_ref()?;
        match outcome {
            trainer_setup::Outcome::Commit(name, appearance) => {
                return Some(Outcome::Trainer(name, appearance));
            }
            trainer_setup::Outcome::Cancel => return Some(Outcome::Dismiss),
            trainer_setup::Outcome::None => {}
        }
        if setup.step == Step::Name && self.naming.is_none() {
            let gender = if setup.appearance == Appearance::Male {
                naming::Gender::Male
            } else {
                naming::Gender::Female
            };
            self.naming = Some(Box::new(Naming::new(
                setup.line(self.language),
                &setup.name,
                gender,
                7,
                Some(150),
                korean,
                self.reduce_motion,
                now,
            )));
        }
        None
    }

    fn open_naming(&mut self, initial: &str, korean: bool, now: f64) {
        let gender = match self.offer.gender {
            Sex::Male => naming::Gender::Male,
            Sex::Female => naming::Gender::Female,
            Sex::Genderless => naming::Gender::None,
        };
        let prompt = self
            .language
            .t("{pokemon}의 이름은?", &[("pokemon", &self.offer.name)]);
        self.naming = Some(Box::new(Naming::new(
            prompt,
            initial,
            gender,
            10,
            None,
            korean,
            self.reduce_motion,
            now,
        )));
        self.answered = None;
    }

    fn answer(&mut self, index: usize, korean: bool, now: f64) -> Option<Outcome> {
        if self.answered.is_some() {
            return None;
        }
        self.cursor = index;
        if index != 0 {
            return Some(Outcome::Dismiss);
        }
        if self.reduce_motion {
            self.open_naming("", korean, now);
        } else {
            self.answered = Some(now);
        }
        None
    }

    /// The question's keys; the naming takes raw keys through `naming()`.
    pub fn key(&mut self, key: Key, korean: bool, now: f64) -> Option<Outcome> {
        if let Some(setup) = &mut self.setup {
            let outcome = setup.key(key)?;
            return self.setup_outcome(outcome, korean, now);
        }
        match key {
            Key::Up | Key::Down if self.answered.is_none() => self.cursor = 1 - self.cursor,
            Key::Confirm => return self.answer(self.cursor, korean, now),
            Key::Cancel | Key::Back => return self.answer(1, korean, now),
            _ => {}
        }
        None
    }

    /// `point` in the 512 × 768 canvas.
    pub fn pointer(
        &mut self,
        point: (f64, f64),
        click: bool,
        fonts: &Fonts,
        korean: bool,
        now: f64,
    ) -> Option<Outcome> {
        if let Some(naming) = &mut self.naming {
            let top = if self.single { 0.0 } else { 384.0 };
            if point.1 < top {
                return None;
            }
            let outcome = naming.pointer((point.0, point.1 - top), click, now);
            return self.settle(outcome, korean, now);
        }
        if let Some(setup) = &mut self.setup {
            let outcome = setup.pointer(fonts, self.language, point, click)?;
            return self.setup_outcome(outcome, korean, now);
        }
        let index = (0..2).find(|&i| battle::nickname_answer(i).contains(point))?;
        if click {
            self.answer(index, korean, now)
        } else {
            if self.answered.is_none() {
                self.cursor = index;
            }
            None
        }
    }

    /// Both screens into the 512 × 768 `canvas`.
    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, now: f64, k: f64) {
        let Some((assets, artwork)) = &self.art else {
            canvas.tint_rect(
                0.0,
                0.0,
                f64::from(canvas.width),
                f64::from(canvas.height),
                0,
                1.0,
            );
            return;
        };
        if let Some(setup) = &self.setup
            && self.naming.is_none()
        {
            setup.draw(canvas, fonts, assets, language, k);
            return;
        }
        if let Some(naming) = &self.naming
            && self.single
        {
            let icon = assets.image(&self.icon_name());
            naming.draw(canvas, fonts, assets, artwork, icon.as_deref(), now, k);
            return;
        }
        if let Some(naming) = &self.naming {
            naming.draw_top(canvas, fonts, assets, artwork, now, k);
            let mut lower = Canvas::new(canvas.width, (384.0 * k).round() as u32, 0xFF00_0000);
            let icon = assets.image(&self.icon_name());
            naming.draw(&mut lower, fonts, assets, artwork, icon.as_deref(), now, k);
            let top = (384.0 * k).round() as usize * canvas.width as usize;
            let end = (top + lower.pixels.len()).min(canvas.pixels.len());
            canvas.pixels[top..end].copy_from_slice(&lower.pixels[..end - top]);
            return;
        }
        let picture = self
            .offer
            .shiny
            .then(|| assets.image(&format!("PokemonSprites/{}-shiny.png", self.offer.chain[0])))
            .flatten()
            .or_else(|| assets.image(&Self::sprite_name(self.offer.chain[0])));
        // `spriteView(size: 160)`: fitted into 160 × 160, then `EvolutionSpriteSizing`.
        let chain: Vec<(f64, f64, f64)> = self
            .offer
            .chain
            .iter()
            .map_while(|&dex| {
                let image = assets.image(&Self::sprite_name(dex))?;
                Some((
                    f64::from(image.width),
                    f64::from(image.height),
                    image.opaque_pixels() as f64,
                ))
            })
            .collect();
        let scale = pokeailday::sprite::evolution_scale(&chain, (160.0, 160.0));
        let sprite = picture.as_deref().map(|image| {
            let (w, h) = (f64::from(image.width), f64::from(image.height));
            let fit = (160.0 / w).min(160.0 / h) * scale;
            (image, w * fit, h * fit)
        });
        battle::nickname_question(
            canvas,
            fonts,
            language,
            &self.offer.name,
            assets.image(BACKDROP).as_deref(),
            sprite,
            assets.image(COMMANDS).as_deref(),
            self.cursor,
            k,
        );
        let fade = self.fade(now);
        if fade > 0.0 {
            canvas.tint_rect(
                0.0,
                0.0,
                f64::from(canvas.width),
                f64::from(canvas.height),
                0,
                fade,
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The Trainer Card's 이름 바꾸기 opens on the name entry; a new name asks to confirm, then saves.
    #[test]
    fn the_card_edit_names_then_confirms() {
        let mut flow =
            Nickname::trainer("골드", Appearance::Male, Language::Korean, true, true, 0.0);
        assert!(flow.naming.is_some());
        let outcome = flow.settle(Some(naming::Outcome::Commit("레드".into())), true, 0.0);
        assert!(outcome.is_none() && flow.naming.is_none());
        match flow.key(Key::Confirm, true, 0.0) {
            Some(Outcome::Trainer(name, Appearance::Male)) => assert_eq!(name, "레드"),
            _ => panic!("expected the card to save"),
        }
        let mut flow =
            Nickname::trainer("골드", Appearance::Male, Language::Korean, true, true, 0.0);
        let outcome = flow.settle(Some(naming::Outcome::Cancel), true, 0.0);
        assert!(matches!(outcome, Some(Outcome::Dismiss)));
    }

    fn offer() -> NicknameOffer {
        NicknameOffer {
            id: "id".into(),
            name: "구구".into(),
            shiny: false,
            gender: Sex::Female,
            chain: vec![16, 17, 18],
        }
    }

    #[test]
    fn yes_fades_out_then_names_and_no_dismisses() {
        let mut flow = Nickname::new(offer(), Language::Korean, false, 0.0);
        assert!(flow.animating(0.0));
        assert!(!flow.animating(1.0));
        assert!(flow.key(Key::Confirm, true, 1.0).is_none());
        assert!(flow.tick(1.1, true).is_none() && flow.naming().is_none());
        assert!(flow.tick(1.3, true).is_none() && flow.naming().is_some());

        let mut flow = Nickname::new(offer(), Language::Korean, true, 0.0);
        flow.key(Key::Down, true, 0.0);
        assert!(matches!(
            flow.key(Key::Confirm, true, 0.0),
            Some(Outcome::Dismiss)
        ));
        let mut flow = Nickname::new(offer(), Language::Korean, true, 0.0);
        assert!(matches!(
            flow.key(Key::Cancel, true, 0.0),
            Some(Outcome::Dismiss)
        ));
        let mut flow = Nickname::new(offer(), Language::Korean, true, 0.0);
        flow.key(Key::Confirm, true, 0.0);
        assert!(flow.naming().is_some());
    }
}
