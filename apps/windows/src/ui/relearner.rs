//! macOS `MoveRelearnerPanel` (Heart Scale, HGSS overlay 68 artwork) on both screens: the Pokémon and its
//! learned moves on top; below, the party cards, then the relearnable list with its details and
//! 떠올리기 / 돌아가기. Remembering a fifth move uses the shared learn panel (`learn::Learn`).

use std::collections::VecDeque;

use super::Assets;
use super::field;
use super::hgss::{INK, Rect, WHITE};
use super::keys::Key;
use super::learn::Row;
use super::party::{Overlay, Party};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

const DIRECTORY: &str = "HGSSMoveRelearnerArtwork";
const ROWS: usize = 4;
/// The party grid is 328 points tall and the prompt bar sits 6 under it (`VStack(spacing: 6)`).
const BAR_Y: f64 = 334.0;

/// One party member as the relearner shows it.
pub struct Member {
    pub name: String,
    pub level: u32,
    pub known: Vec<Row>,
    pub relearnable: Vec<Row>,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    Party,
    Moves,
    Learning,
    Done,
}

/// The D-pad focus below the list, in screen order.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Control {
    NextPage,
    PreviousPage,
    Teach,
    Back,
}
const CONTROLS: [Control; 4] = [
    Control::NextPage,
    Control::PreviousPage,
    Control::Teach,
    Control::Back,
];

pub enum Action {
    /// Back to the bag.
    Close,
    /// The learn panel opens for `moves[index]` of member `recipient`.
    Learn(usize, Row),
}

pub fn files() -> Vec<String> {
    let mut names: Vec<String> = [
        "relearner-top",
        "relearner-bottom",
        "relearner-row-empty",
        "relearner-cursor-move",
        "relearner-cursor-small",
        "relearner-cursor-button",
        "relearner-teach-plate",
        "relearner-arrow-up",
        "relearner-arrow-up-disabled",
        "relearner-arrow-down",
        "relearner-arrow-down-disabled",
    ]
    .iter()
    .map(|n| format!("{DIRECTORY}/{n}.png"))
    .collect();
    names.extend(
        ["physical", "special", "status"]
            .iter()
            .map(|c| format!("HGSSSummaryArtwork/move-category-{c}.png")),
    );
    names
}

pub struct Relearner {
    pub members: Vec<Member>,
    pub phase: Phase,
    pub index: usize,
    first_row: usize,
    pub recipient: Option<usize>,
    pub message: Option<String>,
    control: Option<Control>,
    receipt: VecDeque<String>,
}

impl Relearner {
    pub fn new(members: Vec<Member>) -> Relearner {
        Relearner {
            members,
            phase: Phase::Party,
            index: 0,
            first_row: 0,
            recipient: None,
            message: None,
            control: None,
            receipt: VecDeque::new(),
        }
    }

    fn moves(&self) -> &[Row] {
        self.recipient
            .and_then(|r| self.members.get(r))
            .map_or(&[], |m| m.relearnable.as_slice())
    }

    fn shown(&self) -> Option<&Member> {
        if self.phase == Phase::Party {
            self.members.get(self.index).or(self.members.last())
        } else {
            self.recipient.and_then(|r| self.members.get(r))
        }
    }

    /// Whether the lower screen shows the party cards.
    pub fn on_party(&self) -> bool {
        self.phase == Phase::Party || (self.phase == Phase::Done && self.recipient.is_none())
    }

    /// The party grid's prompt, dimmed cards and line (`HGSSPromptBar`, `HGSSDialogueWindow`).
    pub fn overlay(&self, party: &mut Party, language: Language) {
        party.selected = self.index.min(self.members.len().saturating_sub(1));
        party.back_selected = self.index == self.members.len() && self.message.is_none();
        party.recovery = Some(Overlay {
            prompt: language.s("어느 포켓몬에게 기술을 떠올리게 할까?"),
            bar_y: BAR_Y,
            disabled: self
                .members
                .iter()
                .map(|m| m.relearnable.is_empty())
                .collect(),
            dim: Some(0.55),
            full_background: true,
            compatibility: Vec::new(),
            result: self.message.clone().map(|m| (m, false)),
            ..Overlay::default()
        });
    }

    fn scroll(&mut self, delta: isize) {
        let count = self.moves().len();
        self.first_row = (self.first_row as isize + delta)
            .clamp(0, count.saturating_sub(ROWS) as isize) as usize;
        self.index = self.index.clamp(self.first_row, self.first_row + ROWS - 1);
    }

    fn move_cursor(&mut self, target: isize) {
        if target < 0 || target as usize >= self.moves().len() {
            return;
        }
        self.index = target as usize;
        if self.index < self.first_row {
            self.first_row = self.index;
        }
        if self.index >= self.first_row + ROWS {
            self.first_row = self.index + 1 - ROWS;
        }
    }

    fn select(&mut self, row: usize, language: Language) -> Option<Action> {
        self.message = None;
        match self.phase {
            Phase::Party => {
                let member = self.members.get(row)?;
                self.index = row;
                if member.relearnable.is_empty() {
                    self.message = Some(
                        language
                            .s("미안하구나... 그 포켓몬이 떠올릴 수 있는 기술은 없는 것 같구나."),
                    );
                    return None;
                }
                self.recipient = Some(row);
                self.phase = Phase::Moves;
                self.index = 0;
                self.first_row = 0;
                self.control = None;
                None
            }
            Phase::Moves => {
                let chosen = self.moves().get(row)?.clone();
                self.index = row;
                self.phase = Phase::Learning;
                Some(Action::Learn(self.recipient?, chosen))
            }
            _ => None,
        }
    }

    /// The learn panel gave up or put the move off: back to the list.
    pub fn learning_closed(&mut self) {
        self.phase = Phase::Moves;
    }

    /// The save refused (`onRelearn` false).
    pub fn failed(&mut self, language: Language) {
        self.message =
            Some(language.s("기술을 떠올리지 못했어요. 하트비늘과 포켓몬은 그대로예요."));
        self.phase = Phase::Moves;
    }

    /// The move was remembered: the receipt pages, the last one "remembered" (msg_0747_00014); `member` is
    /// the recipient as it is now.
    pub fn remembered(&mut self, mut pages: Vec<String>, member: Member, language: Language) {
        if let Some(last) = pages.last_mut()
            && let Some(row) = self.moves().get(self.index)
        {
            *last = language.t(
                "{pokemon|은/는}\n잊고 있던 {move|을/를} 떠올렸다!",
                &[("pokemon", &member.name), ("move", &row.name)],
            );
        }
        if let Some(r) = self.recipient
            && let Some(slot) = self.members.get_mut(r)
        {
            *slot = member;
        }
        let mut pages: VecDeque<String> = pages.into();
        self.message = pages.pop_front();
        self.receipt = pages;
        self.phase = Phase::Done;
    }

    fn back(&mut self) -> Option<Action> {
        match self.phase {
            Phase::Done => match self.receipt.pop_front() {
                Some(line) => self.message = Some(line),
                None => return Some(Action::Close),
            },
            Phase::Party | Phase::Moves | Phase::Learning => {
                if self.message.take().is_none() {
                    // Overlay 68's RETURN ends the relearner; here that is back to the bag.
                    return Some(Action::Close);
                }
            }
        }
        None
    }

    fn handle_control(&mut self, key: Key, focused: Control, language: Language) -> Option<Action> {
        let at = CONTROLS.iter().position(|&c| c == focused).unwrap_or(0);
        match key {
            Key::Left => self.control = Some(CONTROLS[at.saturating_sub(1)]),
            Key::Right => self.control = Some(CONTROLS[(at + 1).min(CONTROLS.len() - 1)]),
            Key::Up => self.control = None,
            Key::Confirm => {
                return match focused {
                    Control::NextPage => {
                        self.scroll(1);
                        None
                    }
                    Control::PreviousPage => {
                        self.scroll(-1);
                        None
                    }
                    Control::Teach if !self.moves().is_empty() => self.select(self.index, language),
                    Control::Teach => None,
                    Control::Back => self.back(),
                };
            }
            _ => {}
        }
        None
    }

    /// `handle(_:)`; the learning phase's keys go to the learn panel.
    pub fn key(&mut self, key: Key, language: Language) -> Option<Action> {
        if matches!(key, Key::Back | Key::Cancel) {
            return self.back();
        }
        match self.phase {
            Phase::Party => {
                // Arrows dismiss the "nothing to remember" line and still move the cursor.
                if self.message.take().is_some() && key == Key::Confirm {
                    return None;
                }
                let count = self.members.len();
                match key {
                    Key::Confirm if self.index == count => return self.back(),
                    Key::Confirm => return self.select(self.index, language),
                    _ => {
                        self.index = super::keys::party_move(key, self.index as i32, count as i32)
                            .max(0) as usize
                    }
                }
            }
            Phase::Moves => {
                if self.message.is_some() {
                    if key == Key::Confirm {
                        self.message = None;
                    }
                    return None;
                }
                if let Some(focused) = self.control {
                    return self.handle_control(key, focused, language);
                }
                let (index, count) = (self.index as isize, self.moves().len() as isize);
                match key {
                    Key::Confirm => return self.select(self.index, language),
                    Key::Up => self.move_cursor(index - 1),
                    Key::Down if index >= count - 1 => self.control = Some(Control::Teach),
                    Key::Down => self.move_cursor(index + 1),
                    Key::Left => self.move_cursor((index - ROWS as isize).max(0)),
                    Key::Right => self.move_cursor((index + ROWS as isize).min(count - 1)),
                    _ => {}
                }
            }
            Phase::Done if key == Key::Confirm => return self.back(),
            _ => {}
        }
        None
    }

    /// A click on the lower screen's moves page (`point` in its 512 × 384 points).
    pub fn click(&mut self, point: (f64, f64), language: Language) -> Option<Action> {
        if self.message.is_some() {
            return self.back();
        }
        for row in 0..ROWS {
            let item = self.first_row + row;
            if item < self.moves().len()
                && Rect::new(0.0, row_top(row), 256.0, 64.0).contains(point)
            {
                self.control = None;
                if self.index == item {
                    return self.select(item, language);
                }
                self.index = item;
                return None;
            }
        }
        if Rect::new(0.0, 336.0, 80.0, 48.0).contains(point) {
            self.scroll(1);
        } else if Rect::new(80.0, 336.0, 80.0, 48.0).contains(point) {
            self.scroll(-1);
        } else if !self.moves().is_empty() && Rect::new(240.0, 320.0, 128.0, 64.0).contains(point) {
            return self.select(self.index, language);
        } else if Rect::new(384.0, 332.0, 128.0, 52.0).contains(point) {
            return self.back();
        }
        None
    }

    /// The party page's click: a card selects, a second click chooses; 돌아가기 leaves.
    pub fn click_party(
        &mut self,
        slot: Option<usize>,
        back: bool,
        language: Language,
    ) -> Option<Action> {
        if self.message.take().is_some() {
            return None;
        }
        if back {
            return self.back();
        }
        let slot = slot?;
        if self.index == slot {
            return self.select(slot, language);
        }
        self.index = slot;
        None
    }

    /// The upper screen: the Pokémon and its LEARNED MOVES.
    pub fn draw_top(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        language: Language,
        k: f64,
    ) {
        art(canvas, assets, "relearner-top", (0.0, 0.0, 512.0, 384.0), k);
        label(
            canvas,
            fonts,
            &language.s("배운 기술"),
            Rect::new(16.0, 0.0, 320.0, 48.0),
            INK,
            false,
            k,
        );
        let Some(member) = self.shown() else {
            return;
        };
        label(
            canvas,
            fonts,
            &member.name,
            Rect::new(32.0, 80.0, 144.0, 32.0),
            INK,
            false,
            k,
        );
        let level = language.t("Lv. {level}", &[("level", &member.level.to_string())]);
        label(
            canvas,
            fonts,
            &level,
            Rect::new(32.0, 112.0, 144.0, 32.0),
            INK,
            false,
            k,
        );
        for row in 0..ROWS {
            let y = 80.0 + row as f64 * 64.0;
            match member.known.get(row) {
                Some(m) => {
                    type_icon(canvas, assets, &m.kind, language, (236.0, y), k);
                    label(
                        canvas,
                        fonts,
                        &m.name,
                        Rect::new(304.0, y, 192.0, 32.0),
                        WHITE,
                        false,
                        k,
                    );
                    let pp = format!("{}/{}", m.pp, m.max_pp);
                    label(
                        canvas,
                        fonts,
                        &pp,
                        Rect::new(320.0, y + 32.0, 152.0, 32.0),
                        INK,
                        true,
                        k,
                    );
                }
                None => label(
                    canvas,
                    fonts,
                    "---",
                    Rect::new(304.0, y, 192.0, 32.0),
                    WHITE,
                    false,
                    k,
                ),
            }
        }
    }

    /// The lower screen's moves page; the party page is `Party::draw` with `overlay`.
    pub fn draw_moves(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        language: Language,
        k: f64,
    ) {
        art(
            canvas,
            assets,
            "relearner-bottom",
            (0.0, 0.0, 512.0, 384.0),
            k,
        );
        label(
            canvas,
            fonts,
            &language.s("어느 기술을 떠올릴까?"),
            Rect::new(16.0, 0.0, 480.0, 48.0),
            INK,
            false,
            k,
        );
        let moves = self.moves();
        for row in 0..ROWS {
            let y = row_top(row);
            match moves.get(self.first_row + row) {
                Some(m) => {
                    type_icon(canvas, assets, &m.kind, language, (12.0, y), k);
                    label(
                        canvas,
                        fonts,
                        &m.name,
                        Rect::new(80.0, y, 172.0, 32.0),
                        WHITE,
                        false,
                        k,
                    );
                    label(
                        canvas,
                        fonts,
                        "PP",
                        Rect::new(112.0, y + 32.0, 48.0, 32.0),
                        INK,
                        false,
                        k,
                    );
                    let pp = format!("{}/{}", m.max_pp, m.max_pp);
                    label(
                        canvas,
                        fonts,
                        &pp,
                        Rect::new(160.0, y + 32.0, 80.0, 32.0),
                        INK,
                        true,
                        k,
                    );
                }
                None => art(
                    canvas,
                    assets,
                    "relearner-row-empty",
                    (0.0, y, 256.0, 64.0),
                    k,
                ),
            }
        }
        if let Some(m) = moves.get(self.index) {
            if self.control.is_none() {
                let y = row_top(self.index - self.first_row) - 16.0;
                art(
                    canvas,
                    assets,
                    "relearner-cursor-move",
                    (0.0, y, 256.0, 96.0),
                    k,
                );
            }
            details(canvas, fonts, assets, m, language, k);
        }
        let down = self.first_row + ROWS < moves.len();
        let up = self.first_row > 0;
        let arrow = |up_arrow: bool, enabled: bool| {
            format!(
                "relearner-arrow-{}{}",
                if up_arrow { "up" } else { "down" },
                if enabled { "" } else { "-disabled" }
            )
        };
        art(
            canvas,
            assets,
            &arrow(false, down),
            (0.0, 336.0, 80.0, 48.0),
            k,
        );
        art(
            canvas,
            assets,
            &arrow(true, up),
            (80.0, 336.0, 80.0, 48.0),
            k,
        );
        let compact = Style::medium(18.0, INK);
        if !moves.is_empty() {
            art(
                canvas,
                assets,
                "relearner-teach-plate",
                (240.0, 320.0, 128.0, 64.0),
                k,
            );
            centred(
                canvas,
                fonts,
                compact,
                &language.s("떠올리기"),
                Rect::new(240.0, 328.0, 128.0, 64.0),
                k,
            );
        }
        centred(
            canvas,
            fonts,
            compact,
            &language.s("돌아가기"),
            Rect::new(384.0, 332.0, 128.0, 52.0),
            k,
        );
        if let Some(control) = self.control.filter(|_| self.message.is_none()) {
            let (name, x, y, w) = match control {
                Control::NextPage => ("relearner-cursor-small", 0.0, 336.0, 96.0),
                Control::PreviousPage => ("relearner-cursor-small", 80.0, 336.0, 96.0),
                Control::Teach => ("relearner-cursor-button", 240.0, 320.0, 128.0),
                Control::Back => ("relearner-cursor-button", 384.0, 320.0, 128.0),
            };
            art(canvas, assets, name, (x, y, w, 64.0), k);
        }
        if let Some(line) = &self.message {
            field::continue_window(canvas, fonts, line, self.phase == Phase::Done, k);
        }
    }
}

fn row_top(row: usize) -> f64 {
    64.0 + row as f64 * 64.0
}

fn art(
    canvas: &mut Canvas,
    assets: &Assets,
    name: &str,
    (x, y, w, h): (f64, f64, f64, f64),
    k: f64,
) {
    if let Some(image) = assets.image(&format!("{DIRECTORY}/{name}.png")) {
        canvas.draw_picture(&image, (x * k, y * k), (w * k, h * k), 1.0);
    }
}

fn picture(canvas: &mut Canvas, image: Option<&Image>, (x, y, w, h): (f64, f64, f64, f64), k: f64) {
    if let Some(image) = image {
        canvas.draw_picture(image, (x * k, y * k), (w * k, h * k), 1.0);
    }
}

fn type_icon(
    canvas: &mut Canvas,
    assets: &Assets,
    kind: &str,
    language: Language,
    (x, y): (f64, f64),
    k: f64,
) {
    let suffix = if language == Language::Korean {
        "-ko"
    } else {
        ""
    };
    let image = assets.image(&format!("HGSSBoxArtwork/pc-type-{kind}{suffix}.png"));
    picture(canvas, image.as_deref(), (x, y, 64.0, 32.0), k);
}

/// msg_0747 22–24 and the description, in the purple panel and the page below it.
fn details(
    canvas: &mut Canvas,
    fonts: &Fonts,
    assets: &Assets,
    m: &Row,
    language: Language,
    k: f64,
) {
    let category = if m.damage_class.is_empty() {
        "status"
    } else {
        &m.damage_class
    };
    label(
        canvas,
        fonts,
        &language.s("분류"),
        Rect::new(272.0, 64.0, 144.0, 32.0),
        WHITE,
        false,
        k,
    );
    let image = assets.image(&format!("HGSSSummaryArtwork/move-category-{category}.png"));
    picture(canvas, image.as_deref(), (440.0, 64.0, 64.0, 32.0), k);
    label(
        canvas,
        fonts,
        &language.s("위력"),
        Rect::new(272.0, 96.0, 144.0, 32.0),
        WHITE,
        false,
        k,
    );
    let power = if m.power <= 1 {
        "---".to_owned()
    } else {
        m.power.to_string()
    };
    label(
        canvas,
        fonts,
        &power,
        Rect::new(432.0, 96.0, 64.0, 32.0),
        INK,
        true,
        k,
    );
    label(
        canvas,
        fonts,
        &language.s("명중"),
        Rect::new(272.0, 128.0, 144.0, 32.0),
        WHITE,
        false,
        k,
    );
    let accuracy = m
        .accuracy
        .map_or_else(|| "---".to_owned(), |a| a.to_string());
    label(
        canvas,
        fonts,
        &accuracy,
        Rect::new(432.0, 128.0, 64.0, 32.0),
        INK,
        true,
        k,
    );
    let compact = Style::medium(18.0, INK);
    // `hgssDialogue`'s `lineSpacing(HGSS.ds(2))`.
    let step = fonts.line_height(compact.face, compact.size) + 4.0;
    for (i, line) in text::wrap(fonts, compact, &m.description, 232.0)
        .iter()
        .take(5)
        .enumerate()
    {
        text::draw(
            fonts,
            canvas,
            compact,
            line,
            (276.0, 164.0 + i as f64 * step),
            k,
            1.0,
        );
    }
}

fn centred(canvas: &mut Canvas, fonts: &Fonts, style: Style, line: &str, rect: Rect, k: f64) {
    let w = fonts.width(style, line).min(rect.w);
    let h = fonts.line_height(style.face, style.size);
    text::draw(
        fonts,
        canvas,
        style,
        line,
        (rect.x + (rect.w - w) / 2.0, rect.y + (rect.h - h) / 2.0),
        k,
        1.0,
    );
}

/// `label`: HGSS 22-point text fitted to `rect`, centred vertically, with a 2-point shadow (stronger under
/// white text).
fn label(
    canvas: &mut Canvas,
    fonts: &Fonts,
    line: &str,
    rect: Rect,
    color: u32,
    trailing: bool,
    k: f64,
) {
    let base = Style::new(Face::Regular, 22.0, color);
    let width = fonts.width(base, line);
    let scale = if width > rect.w {
        (rect.w / width).max(0.5)
    } else {
        1.0
    };
    let style = Style {
        size: base.size * scale,
        ..base
    };
    let w = fonts.width(style, line);
    let h = fonts.line_height(style.face, style.size);
    // SwiftUI's trailing frame lands the glyphs one point in from the edge (measured against macOS).
    let x = if trailing {
        rect.x + rect.w - w - 1.0
    } else {
        rect.x
    };
    let y = rect.y + (rect.h - h) / 2.0;
    let shadow = if color == WHITE { 0.5 } else { 0.15 };
    text::draw(
        fonts,
        canvas,
        Style { color: 0, ..style },
        line,
        (x + 2.0, y + 2.0),
        k,
        shadow,
    );
    text::draw(fonts, canvas, style, line, (x, y), k, 1.0);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(id: u16) -> Row {
        Row {
            id,
            name: format!("move {id}"),
            kind: "normal".into(),
            damage_class: "physical".into(),
            power: 40,
            accuracy: Some(100),
            description: String::new(),
            pp: 10,
            max_pp: 10,
            forgettable: true,
        }
    }

    fn member(relearnable: &[u16]) -> Member {
        Member {
            name: "파이리".into(),
            level: 30,
            known: vec![row(10)],
            relearnable: relearnable.iter().map(|&id| row(id)).collect(),
        }
    }

    #[test]
    fn the_flow_picks_a_pokemon_then_a_move_and_closes_with_esc() {
        let korean = Language::Korean;
        let mut screen = Relearner::new(vec![member(&[]), member(&[82, 184, 424, 163, 99])]);
        // Nothing to remember: the line shows and the cursor stays on the party.
        assert!(screen.key(Key::Confirm, korean).is_none());
        assert!(screen.message.is_some() && screen.phase == Phase::Party);
        screen.key(Key::Confirm, korean);
        assert!(screen.message.is_none());
        screen.index = 1;
        screen.key(Key::Confirm, korean);
        assert_eq!((screen.phase, screen.recipient), (Phase::Moves, Some(1)));
        // The fifth move scrolls the list; ↓ past the last goes to 떠올리기.
        for _ in 0..4 {
            screen.key(Key::Down, korean);
        }
        assert_eq!((screen.index, screen.first_row), (4, 1));
        screen.key(Key::Down, korean);
        assert_eq!(screen.control, Some(Control::Teach));
        let chosen = screen.key(Key::Confirm, korean);
        assert!(matches!(chosen, Some(Action::Learn(1, ref r)) if r.id == 99));
        screen.learning_closed();
        screen.remembered(vec!["a".into(), "b".into()], member(&[82]), korean);
        assert_eq!(screen.message.as_deref(), Some("a"));
        assert!(screen.key(Key::Confirm, korean).is_none());
        assert!(
            screen
                .message
                .as_deref()
                .is_some_and(|m| m.contains("떠올렸다"))
        );
        assert!(matches!(
            screen.key(Key::Confirm, korean),
            Some(Action::Close)
        ));
    }
}
