//! The party in battle: macOS `HGSSGymPartyPicker` (choose a Pokémon to switch in) and
//! `HGSSBattleSelectPokemonScreen` (교체한다 · 능력치를 본다 · 기술을 본다 · return), with the refusal box.

use super::hgss::{self, ButtonState, INK, PAPER, Rect, WHITE};
use super::keys::{self, Key};
use super::party::Party;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

/// The grid under the 32-point prompt, and the 48-point bar under the grid.
const GRID_TOP: f64 = 32.0;
const GRID_HEIGHT: f64 = 304.0;
const BAR_TOP: f64 = GRID_TOP + GRID_HEIGHT;
const LABEL_SHADOW: u32 = 0x526363;
const MALE: u32 = 0x73B3FF;
const FEMALE: u32 = 0xFF7366;

/// `HGSSGymPartyPicker`: cards `0..count`, then 취소 (not on a forced switch), then 도망.
pub struct Picker {
    pub selected: usize,
    pub forced: bool,
    /// `isGym`: the exit reads 포기.
    pub gym: bool,
}

impl Picker {
    fn buttons(&self, count: usize) -> Vec<i32> {
        let n = if self.forced { 1 } else { 2 };
        (count..count + n).map(|i| i as i32).collect()
    }

    pub fn cancel_index(&self, count: usize) -> Option<usize> {
        (!self.forced).then_some(count)
    }

    pub fn exit_index(&self, count: usize) -> usize {
        count + usize::from(!self.forced)
    }

    /// `HGSSGymPartyPicker.cursor(after:from:count:forced:)`.
    pub fn key(&mut self, key: Key, count: usize) {
        let buttons = self.buttons(count);
        let index = self.selected as i32;
        let (count_i, index) = (count as i32, index);
        self.selected = if matches!(key, Key::Number(_)) {
            keys::party_move(key, index.min(count_i), count_i)
        } else if !buttons.contains(&index) {
            keys::party_move(key, index, count_i)
        } else {
            match key {
                Key::Up => count_i - 1,
                Key::Left | Key::Right => keys::list_move(key, index, &buttons),
                _ => index,
            }
        } as usize;
    }

    fn button_rects(&self, fonts: &Fonts, language: Language) -> Vec<(usize, String, Rect)> {
        // HStack(.padding(.horizontal, 10)): the buttons sit at the right, 8 apart, centred in the 48-point bar.
        let mut titles = Vec::new();
        if !self.forced {
            titles.push(language.s("취소"));
        }
        titles.push(language.s(if self.gym { "포기" } else { "도망" }));
        let mut right = 512.0 - 10.0;
        let mut rects = Vec::new();
        for (i, title) in titles.into_iter().enumerate().rev() {
            let w = hgss::button_width(fonts, &title);
            right -= w;
            rects.push((i, title, Rect::new(right, BAR_TOP + 2.0, w, 44.0)));
            right -= 8.0;
        }
        rects.reverse();
        rects
    }

    /// The control under a content point: a card or a button, as `selected` counts it.
    pub fn hit(
        &self,
        fonts: &Fonts,
        language: Language,
        count: usize,
        (x, y): (f64, f64),
    ) -> Option<usize> {
        if let Some(slot) = (0..count).find(|&s| {
            let r = super::party::card_rect(s);
            Rect {
                y: r.y + GRID_TOP,
                ..r
            }
            .contains((x, y))
        }) {
            return Some(slot);
        }
        self.button_rects(fonts, language)
            .into_iter()
            .find(|(_, _, r)| r.contains((x, y)))
            .map(|(i, _, _)| count + i)
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        party: &Party,
        fonts: &Fonts,
        language: Language,
        k: f64,
    ) {
        hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), PAPER, 1.0, k);
        let prompt = Style::medium(18.0, INK);
        let line = language.s("포켓몬을 선택해 주십시오");
        let w = fonts.width(prompt, &line);
        let y = (GRID_TOP - fonts.line_height(prompt.face, prompt.size)) / 2.0;
        text::draw(fonts, canvas, prompt, &line, ((512.0 - w) / 2.0, y), k, 1.0);

        let count = party.members.len();
        let mut grid = Canvas::new(canvas.width, (GRID_HEIGHT * k).round() as u32, 0);
        let selected = (self.selected < count).then_some(self.selected);
        party.draw_grid(&mut grid, fonts, selected, GRID_HEIGHT, k);
        let (w, h) = (grid.width, grid.height);
        canvas.draw_scaled(
            &grid.pixels,
            w,
            h,
            (0.0, (GRID_TOP * k).round()),
            (f64::from(w), f64::from(h)),
            1.0,
        );

        let hint = if self.forced {
            "강제 교대는 상대의 추가 공격을 받지 않습니다."
        } else {
            "교대하면 상대가 한 번 행동합니다."
        };
        let small = Style::new(Face::Regular, 12.0, 0);
        let y = BAR_TOP + (48.0 - fonts.line_height(small.face, small.size)) / 2.0;
        text::draw(fonts, canvas, small, &language.s(hint), (10.0, y), k, 1.0);
        for (i, title, rect) in self.button_rects(fonts, language) {
            let state = if self.selected == count + i {
                ButtonState::Selected
            } else {
                ButtonState::Normal
            };
            hgss::button(canvas, fonts, &title, rect, state, false, k);
        }
    }
}

/// `HGSSBattleSelectPokemonScreen`: 0 교체한다, 1 능력치를 본다, 2 기술을 본다, 3 return.
pub struct Select {
    pub selected: usize,
    /// The bottom button ↓ from 교체한다 returns to.
    pub last_bottom: Option<usize>,
    /// The refusal from `cantSwitchMessage`, until the next input.
    pub message: Option<String>,
    /// `HGSSBattleSubMenuCursor`'s 0, 1, 2, 1 pulse: how many DS pixels the corners sit out.
    pub step: f64,
}

/// What the select screen asks for.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum SelectAction {
    Shift,
    Summary,
    Moves,
    Back,
}

const CURSOR_RECTS: [(f64, f64, f64, f64); 4] = [
    (16.0, 16.0, 240.0, 136.0),
    (8.0, 160.0, 96.0, 184.0),
    (112.0, 160.0, 200.0, 184.0),
    (224.0, 160.0, 248.0, 184.0),
];
const BUTTONS: [(f64, f64, f64, f64); 4] = [
    (16.0, 16.0, 480.0, 272.0),
    (0.0, 304.0, 208.0, 80.0),
    (208.0, 304.0, 208.0, 80.0),
    (432.0, 304.0, 80.0, 80.0),
];

/// `cantSwitchMessage(for:activeID:)`: fainted first, then already in battle.
pub fn refusal(name: &str, hp: u32, active: bool, language: Language) -> Option<String> {
    let line = if hp == 0 {
        "{name|은/는} 싸우기 위한 기력이 남아있지 않습니다!"
    } else if active {
        "{name|은/는} 이미 배틀에 나가 있습니다"
    } else {
        return None;
    };
    Some(language.t(line, &[("name", name)]))
}

/// `cantSwitchMessage(for:activeID:trappedActive:)`: 77, 76, then 78 naming `held`, the active Pokémon held in
/// on a voluntary switch (`playerSwitchTrapped`).
pub fn shift_refusal(
    name: &str,
    hp: u32,
    active: bool,
    held: Option<&str>,
    language: Language,
) -> Option<String> {
    refusal(name, hp, active, language).or_else(|| {
        held.map(|held| language.t("{name|을/를} 돌아오게 할 수 없습니다!", &[("name", held)]))
    })
}

impl Select {
    pub fn new() -> Select {
        Select {
            selected: 0,
            last_bottom: None,
            message: None,
            step: 0.0,
        }
    }

    pub fn key(&mut self, key: Key) -> Option<SelectAction> {
        if self.message.is_some() {
            if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                self.message = None;
            }
            return None;
        }
        let next = match (key, self.selected) {
            (Key::Confirm, i) => return Some(action(i)),
            (Key::Cancel | Key::Back, _) => return Some(SelectAction::Back),
            (Key::Down, 0) => self.last_bottom.unwrap_or(1),
            (Key::Up, 1..=3) => 0,
            (Key::Left, 2..=3) => self.selected - 1,
            (Key::Right, 1..=2) => self.selected + 1,
            (_, i) => i,
        };
        if self.selected != 0 && next == 0 {
            self.last_bottom = Some(self.selected);
        }
        self.selected = next;
        None
    }

    pub fn hit(&self, point: (f64, f64)) -> Option<usize> {
        BUTTONS
            .iter()
            .position(|&(x, y, w, h)| Rect::new(x, y, w, h).contains(point))
    }

    #[allow(clippy::too_many_arguments)]
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        name: &str,
        female: Option<bool>,
        icon: Option<&Image>,
        art: &SelectArt,
        k: f64,
    ) {
        if let Some(background) = art.background {
            canvas.draw_picture(background, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if let Some(icon) = icon {
            canvas.draw_picture(icon, (224.0 * k, 112.0 * k), (64.0 * k, 64.0 * k), 1.0);
        }
        // The name and its gender mark, centred in a 192 × 48 frame at (160, 64).
        let label = Style::new(Face::Regular, 24.0, WHITE);
        let (mark, color) = match female {
            Some(true) => ("♀", FEMALE),
            Some(false) => ("♂", MALE),
            None => ("", 0),
        };
        let mark_style = Style::new(Face::Regular, 24.0, color);
        let name_w = fonts.width(label, name);
        let mark_w = if mark.is_empty() {
            0.0
        } else {
            4.0 + fonts.width(mark_style, mark)
        };
        let lh = fonts.line_height(label.face, label.size);
        let x = 160.0 + (192.0 - name_w - mark_w) / 2.0;
        let y = 64.0 + (48.0 - lh) / 2.0;
        shadowed(canvas, fonts, label, name, (x, y), k);
        if !mark.is_empty() {
            text::draw(
                fonts,
                canvas,
                mark_style,
                mark,
                (x + name_w + 4.0, y),
                k,
                1.0,
            );
        }
        let centred = |canvas: &mut Canvas, line: &str, x: f64, width: f64, y: f64| {
            let w = fonts.width(label, line);
            shadowed(canvas, fonts, label, line, (x + (width - w) / 2.0, y), k);
        };
        centred(canvas, &language.s("교체한다"), 176.0, 160.0, 204.0);
        centred(canvas, &language.s("능력치를 본다"), 16.0, 176.0, 332.0);
        centred(canvas, &language.s("기술을 본다"), 224.0, 176.0, 332.0);

        // HGSSBattleSubMenuCursor: four 16-pixel corners `step` pixels out, drawn 2×.
        let (x1, y1, x2, y2) = CURSOR_RECTS[self.selected.min(3)];
        let s = self.step;
        for (corner, image) in art.cursor.iter().enumerate() {
            let x = if corner % 2 == 1 { x2 + s } else { x1 - s } - 8.0;
            let y = if corner >= 2 { y2 + s } else { y1 - s } - 8.0;
            if let Some(image) = image {
                canvas.draw_picture(image, (x * 2.0 * k, y * 2.0 * k), (32.0 * k, 32.0 * k), 1.0);
            }
        }
        if let Some(line) = &self.message {
            super::field::dialogue_panel(canvas, fonts, line, 288.0, 512.0, k);
        }
    }
}

impl Default for Select {
    fn default() -> Self {
        Select::new()
    }
}

fn action(index: usize) -> SelectAction {
    match index {
        0 => SelectAction::Shift,
        1 => SelectAction::Summary,
        2 => SelectAction::Moves,
        _ => SelectAction::Back,
    }
}

/// White text over its (2, 2) shadow, `Color(82, 99, 99)`.
fn shadowed(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    line: &str,
    (x, y): (f64, f64),
    k: f64,
) {
    let shadow = Style {
        color: LABEL_SHADOW,
        ..style
    };
    text::draw(fonts, canvas, shadow, line, (x + 2.0, y + 2.0), k, 1.0);
    text::draw(fonts, canvas, style, line, (x, y), k, 1.0);
}

/// `HGSSBattlePartyArtwork` pictures the select screen draws.
pub struct SelectArt<'a> {
    pub background: Option<&'a Image>,
    pub cursor: [Option<&'a Image>; 4],
}

/// The pictures under the resource folder these screens read.
pub fn files() -> Vec<String> {
    let mut names = vec!["HGSSBattlePartyArtwork/select-pokemon-background.png".to_owned()];
    names.extend((0..4).map(|c| format!("HGSSBattlePartyArtwork/cursor-{c}.png")));
    names
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_picker_walks_cards_then_buttons() {
        let mut p = Picker {
            selected: 1,
            forced: false,
            gym: false,
        };
        p.key(Key::Down, 2);
        assert_eq!(p.selected, 2, "past the last card reaches 취소");
        p.key(Key::Right, 2);
        assert_eq!(p.selected, 3);
        p.key(Key::Up, 2);
        assert_eq!(p.selected, 1);
    }

    #[test]
    fn down_from_shift_returns_to_the_last_bottom_button() {
        let mut s = Select::new();
        s.key(Key::Down);
        s.key(Key::Right);
        s.key(Key::Up);
        assert_eq!(s.selected, 0);
        s.key(Key::Down);
        assert_eq!(s.selected, 2);
        assert_eq!(s.key(Key::Confirm), Some(SelectAction::Moves));
    }

    #[test]
    fn shift_names_the_held_in_active_pokemon_last() {
        let ko = Language::Korean;
        assert_eq!(
            shift_refusal("포니타", 20, false, Some("코뿌리"), ko).as_deref(),
            Some("코뿌리를 돌아오게 할 수 없습니다!")
        );
        assert_eq!(
            shift_refusal("포니타", 0, false, Some("코뿌리"), ko).as_deref(),
            Some("포니타는 싸우기 위한 기력이 남아있지 않습니다!")
        );
        assert_eq!(
            shift_refusal("코뿌리", 20, true, Some("코뿌리"), ko).as_deref(),
            Some("코뿌리는 이미 배틀에 나가 있습니다")
        );
        assert_eq!(shift_refusal("포니타", 20, false, None, ko), None);
        assert_eq!(
            shift_refusal("Ponyta", 20, false, Some("Rhyhorn"), Language::English).as_deref(),
            Some("Rhyhorn can’t be switched out!")
        );
    }
}
