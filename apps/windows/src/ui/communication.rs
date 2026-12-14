//! macOS `HGSSCommunicationMenu.swift`: 통신 chooses 교환 or 대전 (spec 2026-11-28-local-network-battle, screen 1).

use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::Key;
use super::main_menu::MENU_GREEN;
use super::text::{self, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use std::rc::Rc;

const PROMPT_GOLD: u32 = 0xE8A308;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Choice {
    Trade,
    Battle,
    Back,
}

/// The chooser: the cursor on 교환 (0), 대전 (1) or 돌아가기 (2, reached with the mouse or Esc).
pub struct Communication {
    pub cursor: usize,
    /// The 교환 (통신) and 배틀 menu icons.
    icons: [Option<Rc<Image>>; 2],
}

const ROWS: [Choice; 2] = [Choice::Trade, Choice::Battle];

/// Row `i`: the main menu's button across the panel, 12 points in, `HGSS.Metrics.inset` apart.
fn row_rect(i: usize) -> Rect {
    Rect::new(16.0, 38.0 + i as f64 * 54.0, 480.0, 50.0)
}

/// `HGSSPromptBar`'s 돌아가기, as on the badge case.
fn back_rect() -> Rect {
    Rect::new(408.0, 332.0, 96.0, 44.0)
}

impl Communication {
    pub fn new(trade_icon: Option<Rc<Image>>, battle_icon: Option<Rc<Image>>) -> Communication {
        Communication {
            cursor: 0,
            icons: [trade_icon, battle_icon],
        }
    }

    /// ↑↓ switch the two rows, Enter picks, Esc goes back.
    pub fn key(&mut self, key: Key) -> Option<Choice> {
        match key {
            Key::Up | Key::Down => {
                self.cursor = 1 - self.cursor.min(1);
                None
            }
            Key::Confirm => Some(if self.cursor == 2 {
                Choice::Back
            } else {
                ROWS[self.cursor.min(1)]
            }),
            Key::Cancel | Key::Back => Some(Choice::Back),
            _ => None,
        }
    }

    /// A click picks a row or 돌아가기; moving over one points the cursor at it (`onHover`).
    pub fn pointer(&mut self, point: (f64, f64), click: bool) -> Option<Choice> {
        let hit = (0..2)
            .find(|&i| row_rect(i).contains(point))
            .or_else(|| back_rect().contains(point).then_some(2))?;
        self.cursor = hit;
        click.then(|| if hit == 2 { Choice::Back } else { ROWS[hit] })
    }

    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);
        // HGSSMenuHeading with the 교환 icon, as the main menu draws it.
        let heading = Style::medium(20.0, INK);
        let row = fonts.line_height(heading.face, heading.size).max(26.0);
        if let Some(icon) = &self.icons[0] {
            let y = 4.0 + (row - 26.0) / 2.0;
            canvas.draw_picture(icon, (10.0 * k, y * k), (40.0 * k, 32.0 * k), 1.0);
        }
        let title_y = 4.0 + (row - fonts.line_height(heading.face, heading.size)) / 2.0 + 1.0;
        text::draw(
            fonts,
            canvas,
            heading,
            &language.s("통신"),
            (62.0, title_y),
            k,
            1.0,
        );

        let label = Style::medium(18.0, WHITE);
        let label_height = fonts.line_height(label.face, label.size);
        for (i, title) in [language.s("교환"), language.s("대전")].iter().enumerate() {
            let rect = row_rect(i);
            let fill = if i == self.cursor {
                hgss::DARK_GREEN
            } else {
                MENU_GREEN
            };
            let path = |r: Rect| hgss::chamfer_path(r, hgss::RADIUS_CONTROL, 1.0);
            hgss::fill_path(canvas, path(rect), fill, 1.0, k);
            hgss::stroke_path(canvas, &path(rect), 1.0, INK, 1.0, k);
            hgss::stroke_path(canvas, &path(rect.inset(3.0)), 1.0, WHITE, 0.7, k);
            if let Some(icon) = &self.icons[i] {
                canvas.draw_picture(
                    icon,
                    ((rect.x + 12.0) * k, (rect.y + 12.0) * k),
                    (40.0 * k, 32.0 * k),
                    1.0,
                );
            }
            let y = rect.y + 12.0 + ((26.0 - label_height) / 2.0).floor();
            text::draw(fonts, canvas, label, title, (rect.x + 64.0, y), k, 1.0);
        }

        // HGSSPromptBar with 돌아가기.
        let back = back_rect();
        let bar = Rect::new(8.0, back.y, back.x - 16.0, 44.0);
        hgss::fill_frame(canvas, bar, hgss::RADIUS_PANEL, 1.0, WHITE, 1.0, k);
        hgss::stroke_frame(
            canvas,
            bar,
            hgss::RADIUS_CONTROL,
            1.0,
            4.0,
            PROMPT_GOLD,
            1.0,
            k,
        );
        let style = Style::medium(18.0, INK);
        let y = bar.y + (bar.h - fonts.line_height(style.face, style.size)) / 2.0;
        let prompt = language.s("근처 트레이너와 교환하거나 대전해요.");
        text::draw(fonts, canvas, style, &prompt, (bar.x + 8.0, y), k, 1.0);
        let state = if self.cursor == 2 {
            ButtonState::Selected
        } else {
            ButtonState::Normal
        };
        hgss::button(
            canvas,
            fonts,
            &language.s("돌아가기"),
            back,
            state,
            false,
            k,
        );
        hgss::stroke_frame(
            canvas,
            panel,
            hgss::RADIUS_PANEL,
            1.0,
            2.0,
            hgss::SLATE,
            1.0,
            k,
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ui::reference;

    /// ↑↓ switch 교환 and 대전, Enter picks, Esc and 돌아가기 go back; the prompt fits beside the button in both
    /// languages.
    #[test]
    fn the_chooser_picks_trade_or_battle() {
        let mut menu = Communication::new(None, None);
        assert_eq!(menu.key(Key::Confirm), Some(Choice::Trade));
        assert_eq!(menu.key(Key::Down), None);
        assert_eq!(menu.key(Key::Confirm), Some(Choice::Battle));
        assert_eq!(menu.key(Key::Up), None);
        assert_eq!(menu.cursor, 0);
        assert_eq!(menu.key(Key::Cancel), Some(Choice::Back));
        assert_eq!(menu.pointer((450.0, 350.0), true), Some(Choice::Back));
        assert_eq!(menu.pointer((200.0, 100.0), false), None);
        assert_eq!(menu.cursor, 1);
        let fonts = reference::fonts();
        for language in [Language::Korean, Language::English] {
            let prompt = language.s("근처 트레이너와 교환하거나 대전해요.");
            let width = fonts.width(Style::medium(18.0, INK), &prompt);
            assert!(16.0 + width <= back_rect().x - 8.0, "{prompt}: {width}");
        }
        let assets = reference::assets();
        let icon = |d: crate::ui::main_menu::Destination| {
            assets.image(&format!("MenuUIIcons/{}.png", d.icon()))
        };
        let mut menu = Communication::new(
            icon(crate::ui::main_menu::Destination::Trade),
            icon(crate::ui::main_menu::Destination::Battle),
        );
        for (language, name) in [
            (Language::Korean, "communication-menu-ko"),
            (Language::English, "communication-menu-en"),
        ] {
            let mut canvas = Canvas::new(1024, 768, 0);
            menu.draw(&mut canvas, &fonts, language, 2.0);
            reference::save(name, &canvas);
            if let Some(macos) = reference::load(name) {
                let (count, bounds) = reference::differing(&canvas, &macos, 24);
                eprintln!("{name}: {count} {bounds:?}");
            }
        }
        menu.cursor = 0;
    }
}
