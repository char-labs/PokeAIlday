//! macOS `StarterBriefcaseView` inside the game panel: the open briefcase with three balls, then the chosen
//! Pokémon over a white circle with "함께하기" / "다시 고르기". Times are seconds on the caller's clock.

use super::hgss::{self, ButtonState, INK, PAPER, RADIUS_PANEL, Rect, SLATE};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::briefcase::{
    BALL_CENTERS, Phase, Place, STARTER_SPECIES, Selection, draw_artwork, reveal_fraction,
};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

const PANEL_FILL: u32 = 0xFAFCFA;
const NAME_RED: u32 = 0xC73829;

pub fn species_name(language: Language, species: &str) -> String {
    match (language, species) {
        (Language::Korean, "Bulbasaur") => "이상해씨".into(),
        (Language::Korean, "Charmander") => "파이리".into(),
        (Language::Korean, "Squirtle") => "꼬부기".into(),
        // Any other species (an evolution, a capture) from the catalog (117 KB, parsed in about a millisecond).
        (Language::Korean, other) => crate::pokemon::Catalog::load()
            .species(other)
            .map_or_else(|| other.to_owned(), |s| s.korean.clone()),
        (_, other) => other.into(),
    }
}

fn classification(language: Language, species: &str) -> String {
    language.s(match species {
        "Bulbasaur" => "씨앗포켓몬",
        "Charmander" => "도롱뇽포켓몬",
        _ => "꼬마거북포켓몬",
    })
}

pub struct StarterScreen {
    pub selection: Selection,
    pub reduced_motion: bool,
    /// When the shown scene appeared (the reveal replays when the phase changes).
    scene_start: f64,
    /// When the highlighted ball last changed; its bounce restarts then.
    motion_start: f64,
    failure: Option<String>,
    buttons: [Rect; 2],
}

impl StarterScreen {
    pub fn new(reduced_motion: bool, now: f64) -> StarterScreen {
        StarterScreen {
            selection: Selection::default(),
            reduced_motion,
            scene_start: now,
            motion_start: now,
            failure: None,
            buttons: [Rect::new(0.0, 0.0, 0.0, 0.0); 2],
        }
    }

    /// Something moves: the reveal, the bouncing ball, or the half-second wait before "함께하기".
    pub fn animating(&self, now: f64) -> bool {
        let revealing = !self.reduced_motion && now - self.scene_start < 0.3;
        let bouncing = self.selection.phase == Phase::Choosing && !self.reduced_motion;
        let waiting = self.selection.phase == Phase::Preview && !self.selection.can_confirm(now);
        revealing || bouncing || waiting
    }

    /// The chosen species could not be kept (the save failed): back to the preview with a message.
    pub fn rejected(&mut self, language: Language) {
        self.selection.phase = Phase::Preview;
        self.failure = Some(language.s("지금은 선택할 수 없어요. 다시 시도해 주세요."));
    }

    fn select(&mut self, index: i32, now: f64) {
        let before = self.selection.index;
        self.selection.move_to(index);
        if self.selection.index != before {
            self.motion_start = now;
        }
    }

    fn preview(&mut self, now: f64) {
        if self.selection.phase == Phase::Choosing {
            self.selection.preview(now);
            self.scene_start = now;
        }
    }

    fn back(&mut self, now: f64) {
        if self.selection.phase == Phase::Preview {
            self.selection.back();
            self.failure = None;
            self.scene_start = now;
            self.motion_start = now;
        }
    }

    fn confirm(&mut self, now: f64) -> Option<&'static str> {
        self.selection.confirm(now)
    }

    /// Returns the species once the choice is confirmed.
    pub fn key(&mut self, key: Key, now: f64) -> Option<&'static str> {
        match (self.selection.phase, key) {
            (Phase::Submitting, _) => {}
            (Phase::Choosing, Key::Confirm) => self.preview(now),
            (Phase::Choosing, Key::Left) => self.select(self.selection.index as i32 - 1, now),
            (Phase::Choosing, Key::Right) => self.select(self.selection.index as i32 + 1, now),
            (Phase::Choosing, Key::Number(n)) if (1..=3).contains(&n) => self.select(n - 1, now),
            (Phase::Preview, Key::Confirm) if self.selection.confirmation == 1 => self.back(now),
            (Phase::Preview, Key::Confirm) => return self.confirm(now),
            (Phase::Preview, Key::Cancel | Key::Back) => self.back(now),
            (Phase::Preview, Key::Left) => self.selection.move_confirmation(0),
            (Phase::Preview, Key::Right) => self.selection.move_confirmation(1),
            _ => {}
        }
        None
    }

    /// Ball hit areas are 80×76 points around each ball, as the macOS buttons.
    pub fn pointer(&mut self, (x, y): (f64, f64), click: bool, now: f64) -> Option<&'static str> {
        match self.selection.phase {
            Phase::Choosing => {
                let index = BALL_CENTERS.iter().position(|&(cx, cy)| {
                    (x - cx * 2.0).abs() <= 40.0 && (y - cy * 2.0).abs() <= 38.0
                })?;
                self.select(index as i32, now);
                if click {
                    self.preview(now);
                }
            }
            Phase::Preview if click => {
                if self.buttons[0].contains((x, y)) && self.selection.can_confirm(now) {
                    self.selection.move_confirmation(0);
                    return self.confirm(now);
                }
                if self.buttons[1].contains((x, y)) {
                    self.back(now);
                }
            }
            _ => {}
        }
        None
    }

    /// The 512×384 screen. `sprites` are the three front pictures (80×80), drawn at 176 points.
    pub fn draw(
        &mut self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        sprites: &[Option<&Image>; 3],
        language: Language,
        now: f64,
        k: f64,
    ) {
        hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), PAPER, 1.0, k);
        let choosing = self.selection.phase == Phase::Choosing;
        let scene_height = if choosing { 284.0 } else { 264.0 };
        if choosing {
            let place = Place {
                scale: 2.0 * k,
                x: 0.0,
                y: 0.0,
            };
            draw_artwork(
                canvas,
                place,
                self.selection.index as i32,
                now - self.motion_start,
                self.reduced_motion,
                true,
            );
        } else {
            // The briefcase scaled 1.18× from the bottom, a white circle and the front picture.
            let place = Place {
                scale: 2.36 * k,
                x: -46.08 * k,
                y: -61.12 * k,
            };
            draw_artwork(canvas, place, -1, 0.0, true, true);
            hgss::fill_rect(
                canvas,
                Rect::new(0.0, scene_height, 512.0, 384.0 - scene_height),
                PAPER,
                1.0,
                k,
            );
            canvas.fill_circle(256.0 * k, 146.0 * k, 108.0 * k, hgss::WHITE);
            let species = STARTER_SPECIES[self.selection.index];
            if let Some(sprite) = sprites[self.selection.index] {
                canvas.draw_picture(sprite, (168.0 * k, 58.0 * k), (176.0 * k, 176.0 * k), 1.0);
            } else {
                let style = Style::new(Face::Secondary, 18.0, INK);
                let name = species_name(language, species);
                text::draw(
                    fonts,
                    canvas,
                    style,
                    &name,
                    (256.0 - fonts.width(style, &name) / 2.0, 136.0),
                    k,
                    1.0,
                );
            }
        }
        // The reveal uncovers the scene from the bottom in four steps of 71 points.
        let visible = 284.0 * reveal_fraction(now - self.scene_start, self.reduced_motion);
        let hidden = (scene_height - visible).max(0.0);
        if hidden > 0.0 {
            hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, hidden), PAPER, 1.0, k);
        }
        self.dialogue(canvas, fonts, language, scene_height, now, k);
    }

    fn dialogue(
        &mut self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        top: f64,
        now: f64,
        k: f64,
    ) {
        let choosing = self.selection.phase == Phase::Choosing;
        hgss::fill_rect(
            canvas,
            Rect::new(0.0, top, 512.0, 384.0 - top),
            SLATE,
            1.0,
            k,
        );
        let panel = Rect::new(4.0, top + 4.0, 504.0, if choosing { 92.0 } else { 112.0 });
        hgss::fill_frame(canvas, panel, RADIUS_PANEL, 0.0, PANEL_FILL, 1.0, k);
        hgss::stroke_frame(
            canvas,
            panel.inset(1.0),
            RADIUS_PANEL,
            0.0,
            2.0,
            INK,
            1.0,
            k,
        );

        let line = Style::medium(20.0, INK);
        let message = self.failure.clone().unwrap_or_else(|| {
            language.s(if choosing {
                "어느 포켓몬과 함께할까요?"
            } else {
                "이 포켓몬으로 하겠습니까?"
            })
        });
        let x = 24.0;
        let line_height = |face, size| fonts.line_height(face, size);
        if choosing {
            let hint = Style::new(Face::Secondary, 18.0, INK);
            let height =
                line_height(Face::Regular, 20.0) + 8.0 + line_height(Face::Secondary, 18.0);
            let y = panel.y + ((panel.h - height) / 2.0).round();
            text::draw(fonts, canvas, line, &message, (x, y), k, 1.0);
            let y2 = y + line_height(Face::Regular, 20.0) + 8.0;
            text::draw(
                fonts,
                canvas,
                hint,
                &language.s("← → 선택   Enter 확인"),
                (x, y2),
                k,
                1.0,
            );
            let count = format!("{} / 3", self.selection.index + 1);
            text::draw(
                fonts,
                canvas,
                hint,
                &count,
                (488.0 - fonts.width(hint, &count), y2),
                k,
                1.0,
            );
            return;
        }
        let species = STARTER_SPECIES[self.selection.index];
        let title = format!(
            "{}  {}",
            classification(language, species),
            species_name(language, species)
        );
        let height =
            line_height(Face::Regular, 18.0) + 3.0 + line_height(Face::Regular, 20.0) + 3.0 + 44.0;
        let y = panel.y + ((panel.h - height) / 2.0).round();
        text::draw(
            fonts,
            canvas,
            Style::medium(18.0, NAME_RED),
            &title,
            (x, y),
            k,
            1.0,
        );
        let y2 = y + line_height(Face::Regular, 18.0) + 3.0;
        text::draw(fonts, canvas, line, &message, (x, y2), k, 1.0);
        let row = y2 + line_height(Face::Regular, 20.0) + 3.0;
        let ready = self.selection.can_confirm(now);
        let labels = [
            language.s(if ready {
                "함께하기"
            } else {
                "잠시만요"
            }),
            language.s("다시 고르기"),
        ];
        let mut bx = x;
        for (i, label) in labels.iter().enumerate() {
            let rect = Rect::new(bx, row, hgss::button_width(fonts, label), 44.0);
            let state = if i == 0 && !ready {
                ButtonState::Disabled
            } else if self.selection.confirmation == i {
                ButtonState::Selected
            } else {
                ButtonState::Normal
            };
            hgss::button(canvas, fonts, label, rect, state, false, k);
            self.buttons[i] = rect;
            bx += rect.w + 12.0;
        }
        let cancel = language.s("Esc/B 취소");
        let small = Style::new(Face::Regular, 12.0, INK);
        let cy = row + ((44.0 - line_height(Face::Regular, 12.0)) / 2.0).round();
        text::draw(
            fonts,
            canvas,
            small,
            &cancel,
            (488.0 - fonts.width(small, &cancel), cy),
            k,
            1.0,
        );
    }
}
