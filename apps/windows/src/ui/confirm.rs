//! macOS `HGSSConfirmationPanel`: a question in the field message box, two lines a page, with the choice window
//! above its right end on the last page (the action on top, the cancel below, where the cursor starts).

use super::field;
use super::hgss::Rect;
use super::keys::Key;
use super::text::Fonts;
use crate::canvas::{Canvas, Image};

/// The field window frame the choices use.
pub const FRAME: &str = "HGSSFieldWindowArtwork/field-window.png";

#[derive(Clone, Debug, PartialEq)]
pub struct Confirmation {
    pages: Vec<String>,
    page: usize,
    /// 1 is the action, 0 the cancel (`confirmationCursor`).
    pub cursor: usize,
    confirm: String,
    cancel: String,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Answer {
    Confirm,
    Cancel,
}

impl Confirmation {
    pub fn new(lines: &[String], confirm: String, cancel: String) -> Confirmation {
        Confirmation {
            pages: lines.chunks(2).map(|c| c.join("\n")).collect(),
            page: 0,
            cursor: 0,
            confirm,
            cancel,
        }
    }

    fn last(&self) -> bool {
        self.page + 1 >= self.pages.len()
    }

    /// `handle(_:)`.
    pub fn key(&mut self, key: Key) -> Option<Answer> {
        match key {
            Key::Cancel | Key::Back => return Some(Answer::Cancel),
            Key::Confirm if !self.last() => self.page += 1,
            Key::Confirm if self.cursor == 1 => return Some(Answer::Confirm),
            Key::Confirm => return Some(Answer::Cancel),
            Key::Up | Key::Down if self.last() => self.cursor = 1 - self.cursor,
            _ => {}
        }
        None
    }

    fn titles(&self) -> [&str; 2] {
        [&self.confirm, &self.cancel]
    }

    fn choices_at(&self, fonts: &Fonts) -> (f64, f64) {
        let (w, h) = field::choices_size(fonts, &self.titles());
        (512.0 - 8.0 - w, 384.0 - field::DIALOGUE_HEIGHT - 8.0 - h)
    }

    /// A click turns the page, or answers on a choice row.
    pub fn click(&mut self, fonts: &Fonts, point: (f64, f64)) -> Option<Answer> {
        if !self.last() {
            self.page += 1;
            return None;
        }
        let (w, _) = field::choices_size(fonts, &self.titles());
        let (x, y) = self.choices_at(fonts);
        let row = (0..2).find(|&i| {
            Rect::new(
                x,
                y + 16.0 + i as f64 * field::DIALOGUE_LINE,
                w,
                field::DIALOGUE_LINE,
            )
            .contains(point)
        })?;
        Some(if row == 0 {
            Answer::Confirm
        } else {
            Answer::Cancel
        })
    }

    /// Over the 512×384 content.
    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, frame: Option<&Image>, k: f64) {
        if self.last() {
            let selected = if self.cursor == 1 { 0 } else { 1 };
            let at = self.choices_at(fonts);
            field::choices(canvas, fonts, frame, &self.titles(), selected, at, k);
        }
        let line = self.pages.get(self.page).map_or("", String::as_str);
        field::continue_window(canvas, fonts, line, !self.last(), k);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pages_then_asks_starting_on_the_cancel() {
        let lines = ["관장전을 포기하시겠습니까?", "배지는 지급되지 않습니다."].map(String::from);
        let mut c = Confirmation::new(&lines, "포기한다".into(), "계속 싸운다".into());
        assert_eq!(
            c.key(Key::Confirm),
            Some(Answer::Cancel),
            "one page: Enter answers the cancel"
        );
        let lines = ["a", "b", "c"].map(String::from);
        let mut c = Confirmation::new(&lines, "예".into(), "아니요".into());
        c.key(Key::Down);
        assert_eq!(c.cursor, 0, "no choice before the last page");
        assert_eq!(c.key(Key::Confirm), None);
        c.key(Key::Up);
        assert_eq!(c.key(Key::Confirm), Some(Answer::Confirm));
    }
}
