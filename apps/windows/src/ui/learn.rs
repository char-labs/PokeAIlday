//! macOS `MoveLearningPanel.swift` (HGSS battle_command.c 6317–6405): the invitation, Yes/No, the move list
//! to forget from (NARC162 page 1) and the give-up confirmation.

use std::rc::Rc;

use super::Assets;
use super::field::{self, DIALOGUE_HEIGHT};
use super::hgss::{self, CORAL, INK, Rect, WHITE};
use super::keys::{self, Key};
use super::text::{self, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    Invitation,
    Capacity,
    Offer,
    Replacement,
    ConfirmForget(usize),
    ConfirmGiveUp,
    Cancelled,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    /// The slot to put the move in, or -1 to give it up.
    Learn(i32),
    Later,
}

/// `MoveLearningFlow`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Flow {
    pub in_battle: bool,
    pub phase: Phase,
    pub selected: usize,
    pub yes: bool,
}

impl Flow {
    pub fn new(in_battle: bool) -> Flow {
        Flow {
            in_battle,
            phase: Phase::Invitation,
            selected: 0,
            yes: false,
        }
    }

    /// `handle(_:moveCount:)`.
    pub fn handle(&mut self, key: Key, move_count: usize) -> Option<Action> {
        if matches!(key, Key::Cancel | Key::Back) {
            if self.in_battle {
                self.phase = match self.phase {
                    Phase::Replacement | Phase::Offer => Phase::Cancelled,
                    Phase::ConfirmGiveUp => Phase::Invitation,
                    Phase::Invitation => Phase::Capacity,
                    Phase::Capacity => Phase::Offer,
                    Phase::Cancelled => Phase::ConfirmGiveUp,
                    Phase::ConfirmForget(_) => Phase::Replacement,
                };
                self.yes = false;
                return None;
            }
            self.phase = match self.phase {
                Phase::Replacement => Phase::Offer,
                Phase::ConfirmForget(_) => Phase::Replacement,
                Phase::ConfirmGiveUp if move_count >= 4 => Phase::Replacement,
                Phase::ConfirmGiveUp => Phase::Offer,
                _ => return Some(Action::Later),
            };
            self.yes = false;
            return None;
        }
        match self.phase {
            Phase::Replacement => match key {
                Key::Up | Key::Left | Key::Down | Key::Right | Key::Number(_) => {
                    let all: Vec<i32> = (0..=move_count as i32).collect();
                    self.selected = keys::list_move(key, self.selected as i32, &all) as usize;
                }
                Key::Confirm => {
                    if self.in_battle {
                        if self.selected < move_count {
                            return Some(Action::Learn(self.selected as i32));
                        }
                        self.phase = Phase::Cancelled;
                    } else if self.selected < move_count {
                        self.phase = Phase::ConfirmForget(self.selected);
                    } else {
                        self.phase = Phase::ConfirmGiveUp;
                    }
                    self.yes = false;
                }
                _ => {}
            },
            Phase::Offer | Phase::ConfirmForget(_) | Phase::ConfirmGiveUp => match key {
                Key::Up | Key::Left => self.yes = true,
                Key::Down | Key::Right => self.yes = false,
                Key::Confirm => return self.answer(self.yes, move_count),
                _ => {}
            },
            Phase::Invitation if key == Key::Confirm => {
                self.phase = if move_count >= 4 {
                    Phase::Capacity
                } else {
                    Phase::Offer
                };
            }
            Phase::Capacity if key == Key::Confirm => self.phase = Phase::Offer,
            Phase::Cancelled if key == Key::Confirm => self.phase = Phase::ConfirmGiveUp,
            _ => {}
        }
        None
    }

    /// `answer(_:moveCount:)`.
    pub fn answer(&mut self, yes: bool, move_count: usize) -> Option<Action> {
        let previous = self.phase;
        self.yes = yes;
        let action = match self.phase {
            Phase::Offer if yes && move_count < 4 => Some(Action::Learn(move_count as i32)),
            Phase::Offer if yes => {
                self.phase = Phase::Replacement;
                None
            }
            Phase::Offer => {
                self.phase = if self.in_battle {
                    Phase::Cancelled
                } else {
                    Phase::ConfirmGiveUp
                };
                None
            }
            Phase::ConfirmForget(slot) if yes => Some(Action::Learn(slot as i32)),
            Phase::ConfirmForget(_) => {
                self.phase = Phase::Replacement;
                None
            }
            Phase::ConfirmGiveUp if yes => Some(Action::Learn(-1)),
            Phase::ConfirmGiveUp => {
                self.phase = if self.in_battle {
                    Phase::Invitation
                } else {
                    Phase::Offer
                };
                None
            }
            _ => None,
        };
        if self.phase != previous {
            self.yes = false;
        }
        action
    }

    fn shows_answers(&self) -> bool {
        matches!(
            self.phase,
            Phase::Offer | Phase::ConfirmForget(_) | Phase::ConfirmGiveUp
        )
    }
}

/// One move as the panel shows it (`GameMove` with its `MoveInformation`).
#[derive(Clone, Debug, PartialEq)]
pub struct Row {
    pub id: u16,
    pub name: String,
    pub kind: String,
    pub damage_class: String,
    pub power: u32,
    pub accuracy: Option<u32>,
    pub description: String,
    pub pp: u8,
    pub max_pp: u8,
    pub forgettable: bool,
}

impl Row {
    /// Built on a worker: `infos` is `pokemon::move_infos()`.
    pub fn new(
        catalog: &crate::pokemon::Catalog,
        infos: &[crate::pokemon::MoveInfo],
        id: u16,
        pp: u8,
        max_pp: u8,
        language: Language,
    ) -> Option<Row> {
        let m = catalog.move_by_id(id)?;
        let info = infos.iter().find(|i| i.id == id);
        Some(Row {
            id,
            name: match language {
                Language::Korean => m.display_name.clone(),
                Language::English => m.english.clone(),
            },
            kind: if m.kind.is_empty() {
                "normal".to_owned()
            } else {
                m.kind.clone()
            },
            damage_class: m.damage_class.clone(),
            power: m.power,
            accuracy: info.and_then(|i| i.accuracy),
            description: info
                .map(|i| match language {
                    Language::Korean => i.description.clone(),
                    Language::English => i.english_description.clone(),
                })
                .unwrap_or_default(),
            pp,
            max_pp,
            forgettable: crate::pokemon::can_forget(id),
        })
    }
}

const ROW_W: f64 = 248.0;
fn row(slot: usize) -> Rect {
    Rect::new(
        8.0,
        if slot == 4 {
            304.0
        } else {
            16.0 + slot as f64 * 64.0
        },
        ROW_W,
        64.0,
    )
}
const BACK: Rect = Rect::new(380.0, 336.0, 120.0, 32.0);
const ART: [&str; 4] = [
    "HGSSSummaryArtwork/summary-learn-moves.png",
    "HGSSSummaryArtwork/summary-move-details.png",
    "HGSSSummaryArtwork/summary-learn-info.png",
    "HGSSFieldWindowArtwork/field-window.png",
];

/// The pictures the panel reads, for a worker to read ahead.
pub fn files() -> Vec<String> {
    let mut names: Vec<String> = ART.iter().map(|s| s.to_string()).collect();
    names.extend(
        ["physical", "special", "status"]
            .iter()
            .map(|c| format!("HGSSSummaryArtwork/move-category-{c}.png")),
    );
    names
}

/// `MoveLearningPanel`.
pub struct Learn {
    pub flow: Flow,
    pub pokemon: String,
    pub moves: Vec<Row>,
    pub learning: Row,
    pub remembering: bool,
    pictures: Pictures,
}

pub type Pictures = Vec<(String, Option<Rc<Image>>)>;

impl Learn {
    pub fn new(
        pictures: Pictures,
        pokemon: String,
        moves: Vec<Row>,
        learning: Row,
        in_battle: bool,
    ) -> Learn {
        Learn {
            flow: Flow::new(in_battle),
            pokemon,
            moves,
            learning,
            remembering: false,
            pictures,
        }
    }

    /// The panel's pictures from what a worker read (`files`).
    pub fn pictures(assets: &Assets) -> Pictures {
        files()
            .into_iter()
            .map(|f| {
                let image = assets.image(&f);
                (f, image)
            })
            .collect()
    }

    fn picture(&self, file: &str) -> Option<&Image> {
        self.pictures
            .iter()
            .find(|(f, _)| f == file)
            .and_then(|(_, i)| i.as_deref())
    }

    fn can_replace(&self, slot: usize) -> bool {
        self.moves.get(slot).is_none_or(|m| m.forgettable)
    }

    /// Whether the move list is on screen (two screens tall in battle).
    pub fn replacing(&self) -> bool {
        self.flow.phase == Phase::Replacement
    }

    pub fn key(&mut self, key: Key) -> Option<Action> {
        if key == Key::Confirm && self.replacing() && !self.can_replace(self.flow.selected) {
            return None;
        }
        self.flow.handle(key, self.moves.len())
    }

    /// A click at `point` on the 384-point canvas (the lower screen while replacing in battle).
    pub fn click(
        &mut self,
        fonts: &Fonts,
        language: Language,
        point: (f64, f64),
    ) -> Option<Action> {
        let count = self.moves.len();
        if self.replacing() {
            if BACK.contains(point) {
                return self.flow.handle(Key::Cancel, count);
            }
            let slot = (0..=count).find(|&s| row(s).contains(point))?;
            if self.flow.selected == slot {
                return self.key(Key::Confirm);
            }
            self.flow.selected = slot;
            return None;
        }
        if self.flow.shows_answers() {
            let rows = answer_rows(fonts, language);
            let index = rows.iter().position(|r| r.contains(point))?;
            return self.flow.answer(index == 0, count);
        }
        self.flow.handle(Key::Confirm, count)
    }

    fn message(&self, language: Language) -> String {
        let name = |m: &Row| m.name.clone();
        match self.flow.phase {
            Phase::Invitation => {
                let source = if self.remembering {
                    "{pokemon|은/는} {move|을/를} 떠올리고 싶다!"
                } else {
                    "{pokemon|은/는} 새로 {move|을/를} 배우고 싶다!"
                };
                language.t(
                    source,
                    &[("pokemon", &self.pokemon), ("move", &name(&self.learning))],
                )
            }
            Phase::Capacity => {
                language.s("하지만 기술을 4개 알고 있으므로\n더 이상 기술을 배울 수 없다!")
            }
            Phase::Offer if self.moves.len() < 4 => language.s("새로운 기술을 배우겠습니까?"),
            Phase::Offer => language.s("다른 기술을 잊게 하겠습니까?"),
            Phase::Replacement => language.s("어느 기술을 잊게 하겠습니까?"),
            Phase::ConfirmForget(slot) => language.t(
                "{move|을/를}\n잊게 하겠습니까?",
                &[("move", &self.moves.get(slot).map(name).unwrap_or_default())],
            ),
            Phase::Cancelled => language.s("그럼..."),
            Phase::ConfirmGiveUp => language.t(
                "{move|을/를}\n배우는 것을 포기하겠습니까?",
                &[("move", &name(&self.learning))],
            ),
        }
    }

    /// The 512 × 384 panel: the dialogue (over what is behind it) or the move list.
    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        if self.replacing() {
            self.replacement(canvas, fonts, language, k);
            return;
        }
        let line = self.message(language);
        if self.flow.shows_answers() {
            let titles = [language.s("예"), language.s("아니요")];
            let titles = [titles[0].as_str(), titles[1].as_str()];
            let (w, h) = field::choices_size(fonts, &titles);
            let frame = self.picture(ART[3]);
            let at = (504.0 - w, 384.0 - DIALOGUE_HEIGHT - 8.0 - h);
            field::choices(
                canvas,
                fonts,
                frame,
                &titles,
                usize::from(!self.flow.yes),
                at,
                k,
            );
            field::continue_window(canvas, fonts, &line, false, k);
        } else {
            field::continue_window(canvas, fonts, &line, true, k);
        }
    }

    fn replacement(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        if let Some(image) = self.picture(ART[0]) {
            canvas.draw_picture(image, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if let Some(image) = self.picture(ART[1]) {
            canvas.draw_picture(image, (256.0 * k, 12.0 * k), (256.0 * k, 316.0 * k), 1.0);
        }
        let body = Style::medium(20.0, INK);
        let compact = Style::medium(18.0, INK);
        for slot in 0..=self.moves.len().min(4) {
            let value = self.moves.get(slot).unwrap_or(&self.learning);
            let r = row(slot);
            // The type badge: HGSSFrame(radius: 4) in the type colour, a 2-point white 60% border.
            let badge = Rect::new(r.x + 8.0, r.y + 3.0, 68.0, 24.0);
            hgss::fill_frame(canvas, badge, 4.0, 0.0, type_color(&value.kind), 1.0, k);
            hgss::stroke_frame(canvas, badge, 4.0, 1.0, 2.0, WHITE, 0.6, k);
            let kind = crate::adventure::type_name(&value.kind, language);
            fitted(
                canvas,
                fonts,
                Style::medium(18.0, WHITE),
                &kind,
                badge.inset(4.0),
                true,
                0.5,
                k,
            );
            let name = Rect::new(r.x + 88.0, r.y, 144.0, 30.0);
            fitted(canvas, fonts, body, &value.name, name, false, 0.8, k);
            text::draw(
                fonts,
                canvas,
                compact,
                "PP",
                (r.x + 88.0, r.y + 35.0),
                k,
                1.0,
            );
            let pp = format!("{}/{}", value.pp, value.max_pp);
            let x = r.x + 88.0 + 144.0 - fonts.width(compact, &pp);
            text::draw(fonts, canvas, compact, &pp, (x, r.y + 35.0), k, 1.0);
        }
        // The coral cursor corners: 12 × 4 and 4 × 12 at each corner.
        let s = row(self.flow.selected);
        for x in [s.x, s.x + s.w - 12.0] {
            for y in [s.y, s.y + s.h - 4.0] {
                hgss::fill_rect(canvas, Rect::new(x, y, 12.0, 4.0), CORAL, 1.0, k);
            }
        }
        for x in [s.x, s.x + s.w - 4.0] {
            for y in [s.y, s.y + s.h - 12.0] {
                hgss::fill_rect(canvas, Rect::new(x, y, 4.0, 12.0), CORAL, 1.0, k);
            }
        }
        let prompt = language.s("어느 기술을\n잊게 하겠습니까?");
        let step = fonts.line_height(compact.face, compact.size) + 2.0;
        for (i, line) in prompt.split('\n').take(2).enumerate() {
            fitted(
                canvas,
                fonts,
                compact,
                line,
                Rect::new(280.0, 18.0 + i as f64 * step, 216.0, step - 2.0),
                false,
                0.8,
                k,
            );
        }
        self.details(canvas, fonts, language, k);
        let back = language.s("돌아가기");
        let white = Style::medium(20.0, WHITE);
        let lh = fonts.line_height(white.face, white.size);
        let x = BACK.x + (BACK.w - fonts.width(white, &back)) / 2.0;
        text::draw(
            fonts,
            canvas,
            white,
            &back,
            (x, BACK.y + (BACK.h - lh) / 2.0),
            k,
            1.0,
        );
    }

    fn details(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let value = if self.replacing() {
            self.moves.get(self.flow.selected).unwrap_or(&self.learning)
        } else {
            &self.learning
        };
        let compact = Style::medium(18.0, INK);
        text::draw(
            fonts,
            canvas,
            compact,
            &language.s("분류"),
            (288.0, 68.0),
            k,
            1.0,
        );
        let category = match value.damage_class.as_str() {
            c @ ("physical" | "special") => c,
            _ => "status",
        };
        if let Some(image) =
            self.picture(&format!("HGSSSummaryArtwork/move-category-{category}.png"))
        {
            canvas.draw_picture(image, (444.0 * k, 67.0 * k), (48.0 * k, 24.0 * k), 1.0);
        }
        let trailing = |canvas: &mut Canvas, value: &str, y: f64| {
            let x = 436.0 + 56.0 - fonts.width(compact, value);
            text::draw(fonts, canvas, compact, value, (x, y), k, 1.0);
        };
        text::draw(
            fonts,
            canvas,
            compact,
            &language.s("위력"),
            (288.0, 100.0),
            k,
            1.0,
        );
        let power = if value.power <= 1 {
            "—".to_owned()
        } else {
            value.power.to_string()
        };
        trailing(canvas, &power, 100.0);
        text::draw(
            fonts,
            canvas,
            compact,
            &language.s("명중"),
            (288.0, 132.0),
            k,
            1.0,
        );
        let accuracy = value.accuracy.map_or("—".to_owned(), |a| a.to_string());
        trailing(canvas, &accuracy, 132.0);
        let description = if self.can_replace(self.flow.selected) {
            value.description.clone()
        } else {
            language.s("잊을 수 없는 비전 기술")
        };
        let step = fonts.line_height(compact.face, compact.size) + 2.0;
        for (i, line) in text::wrap(fonts, compact, &description, 216.0)
            .iter()
            .take((144.0 / step) as usize)
            .enumerate()
        {
            text::draw(
                fonts,
                canvas,
                compact,
                line,
                (280.0, 168.0 + i as f64 * step),
                k,
                1.0,
            );
        }
    }
}

/// What `replacementPokemonInfo` prints over the upper battle screen.
#[derive(Clone, Debug, Default)]
pub struct Info {
    pub name: String,
    pub level: u32,
    pub hp: u32,
    pub max_hp: u32,
    /// Attack, Defense, Sp. Atk, Sp. Def, Speed.
    pub stats: [u32; 5],
    pub ability: String,
    pub held: String,
}

impl Learn {
    /// `replacementPokemonInfo`: the upper screen while the move list is up in battle; `sprite` is the
    /// front sheet, whose first 80-pixel pose is drawn.
    pub fn draw_info(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        info: &Info,
        sprite: Option<&Image>,
        k: f64,
    ) {
        if let Some(image) = self.picture(ART[2]) {
            canvas.draw_picture(image, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        let compact = Style::medium(18.0, INK);
        let at = |canvas: &mut Canvas, line: &str, x: f64, y: f64| {
            text::draw(fonts, canvas, compact, line, (x, y), k, 1.0);
        };
        let trailing = |canvas: &mut Canvas, line: &str, right: f64, y: f64| {
            text::draw(
                fonts,
                canvas,
                compact,
                line,
                (right - fonts.width(compact, line), y),
                k,
                1.0,
            );
        };
        at(canvas, "HP", 40.0, 50.0);
        trailing(canvas, &format!("{}/{}", info.hp, info.max_hp), 280.0, 50.0);
        super::field_wait::hp_bar(
            canvas,
            fonts,
            Rect::new(136.0, 80.0, 144.0, 12.0),
            info.hp,
            info.max_hp,
            k,
        );
        for (i, title) in ["공격", "방어", "특수공격", "특수방어", "스피드"]
            .iter()
            .enumerate()
        {
            let y = 96.0 + i as f64 * 32.0;
            at(canvas, &language.s(title), 48.0, y);
            trailing(canvas, &info.stats[i].to_string(), 272.0, y);
        }
        let name = Style::medium(20.0, INK);
        let lh = fonts.line_height(name.face, name.size);
        fitted(
            canvas,
            fonts,
            name,
            &info.name,
            Rect::new(320.0, 62.0, 176.0, lh),
            false,
            0.5,
            k,
        );
        at(canvas, &format!("Lv.{}", info.level), 320.0, 94.0);
        if let Some(sheet) = sprite {
            let pose = sheet.crop(0, 0, 80, 80);
            canvas.draw_picture(&pose, (328.0 * k, 130.0 * k), (160.0 * k, 160.0 * k), 1.0);
        }
        let small = Style::medium(16.0, INK);
        let step = fonts.line_height(small.face, small.size);
        for (i, line) in text::wrap(fonts, small, &info.ability, 272.0)
            .iter()
            .take((88.0 / step) as usize)
            .enumerate()
        {
            text::draw(
                fonts,
                canvas,
                small,
                line,
                (16.0, 274.0 + i as f64 * step),
                k,
                1.0,
            );
        }
        let lh = fonts.line_height(small.face, small.size);
        fitted(
            canvas,
            fonts,
            small,
            &info.held,
            Rect::new(320.0, 330.0, 176.0, lh),
            false,
            0.5,
            k,
        );
    }
}

fn answer_rows(fonts: &Fonts, language: Language) -> Vec<Rect> {
    let titles = [language.s("예"), language.s("아니요")];
    let (w, h) = field::choices_size(fonts, &[&titles[0], &titles[1]]);
    let top = 384.0 - DIALOGUE_HEIGHT - 8.0 - h + 16.0;
    (0..2)
        .map(|i| Rect::new(504.0 - w, top + i as f64 * field::DIALOGUE_LINE, w, 32.0))
        .collect()
}

/// `hgssFit`: one line in `rect`, shrunk down to `minimum` to fit its width; centred when `centre`.
#[allow(clippy::too_many_arguments)]
fn fitted(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    line: &str,
    rect: Rect,
    centre: bool,
    minimum: f64,
    k: f64,
) {
    let width = fonts.width(style, line);
    let scale = if width > rect.w {
        (rect.w / width).max(minimum)
    } else {
        1.0
    };
    let style = Style {
        size: style.size * scale,
        ..style
    };
    let w = fonts.width(style, line);
    let lh = fonts.line_height(style.face, style.size);
    let x = if centre {
        rect.x + (rect.w - w) / 2.0
    } else {
        rect.x
    };
    text::draw(
        fonts,
        canvas,
        style,
        line,
        (x, rect.y + (rect.h - lh) / 2.0),
        k,
        1.0,
    );
}

/// `HGSS.typeColor`.
fn type_color(kind: &str) -> u32 {
    let (r, g, b) = match kind {
        "grass" => (0.29, 0.51, 0.16),
        "poison" => (0.56, 0.27, 0.56),
        "fire" => (0.71, 0.29, 0.16),
        "water" => (0.25, 0.43, 0.69),
        "electric" => (0.59, 0.45, 0.08),
        "ice" => (0.22, 0.49, 0.55),
        "fighting" => (0.63, 0.22, 0.16),
        "ground" => (0.59, 0.44, 0.25),
        "flying" => (0.45, 0.38, 0.64),
        "psychic" => (0.67, 0.24, 0.43),
        "bug" => (0.42, 0.47, 0.13),
        "rock" => (0.53, 0.45, 0.22),
        "ghost" => (0.37, 0.33, 0.53),
        "dragon" => (0.35, 0.29, 0.65),
        "dark" => (0.39, 0.34, 0.32),
        "steel" => (0.40, 0.45, 0.50),
        _ => (0.47, 0.45, 0.36),
    };
    let c = |v: f64| (v * 255.0).round() as u32;
    c(r) << 16 | c(g) << 8 | c(b)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_full_move_list_goes_through_capacity_offer_and_replacement() {
        let mut f = Flow::new(false);
        assert_eq!(f.handle(Key::Confirm, 4), None);
        assert_eq!(f.phase, Phase::Capacity);
        f.handle(Key::Confirm, 4);
        assert_eq!(f.phase, Phase::Offer);
        f.handle(Key::Up, 4);
        assert_eq!(f.handle(Key::Confirm, 4), None);
        assert_eq!(f.phase, Phase::Replacement);
        f.handle(Key::Down, 4);
        f.handle(Key::Confirm, 4);
        assert_eq!(f.phase, Phase::ConfirmForget(1));
        assert_eq!(f.answer(true, 4), Some(Action::Learn(1)));
    }

    #[test]
    fn a_short_list_learns_on_yes_and_field_cancel_defers() {
        let mut f = Flow::new(false);
        f.handle(Key::Confirm, 2);
        assert_eq!(f.phase, Phase::Offer);
        assert_eq!(f.answer(true, 2), Some(Action::Learn(2)));
        let mut f = Flow::new(false);
        assert_eq!(f.handle(Key::Cancel, 2), Some(Action::Later));
    }

    #[test]
    fn in_battle_no_leads_to_giving_up() {
        let mut f = Flow::new(true);
        f.handle(Key::Confirm, 4);
        f.handle(Key::Confirm, 4);
        assert_eq!(f.answer(false, 4), None);
        assert_eq!(f.phase, Phase::Cancelled);
        f.handle(Key::Confirm, 4);
        assert_eq!(f.phase, Phase::ConfirmGiveUp);
        assert_eq!(f.answer(true, 4), Some(Action::Learn(-1)));
    }
}
