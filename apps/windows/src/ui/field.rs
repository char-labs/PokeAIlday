//! Field windows from macOS `HGSSDialogueWindow.swift` and `HGSSFieldWindow.swift`: the dialogue box, the
//! 9-slice menu window and the YES/NO choice list.

use super::hgss::{self, INK, Rect};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};

/// `HGSS.Metrics.dialogueLine`: one line of dialogue advances 32 points.
pub const DIALOGUE_LINE: f64 = 32.0;
/// `hgssDialoguePanel()`: two lines plus 16 points above and below.
pub const DIALOGUE_HEIGHT: f64 = DIALOGUE_LINE * 2.0 + 32.0;

pub fn dialogue_style(color: u32) -> Style {
    Style::medium(20.0, color)
}

/// `HGSSFieldDialogueFrame` filling `rect`.
pub fn dialogue_frame(canvas: &mut Canvas, rect: Rect, k: f64) {
    const OUTER: u32 = 0x383838; // white 0.22
    const GOLD: u32 = 0xD8C070;
    const GREY: u32 = 0x6B6B6B; // white 0.42
    hgss::fill_rect(canvas, rect, OUTER, 1.0, k);
    let layers = [
        (rect, OUTER),
        (rect.inset(4.0), GOLD),
        (rect.inset(6.0), GREY),
        (
            Rect::new(rect.x + 14.0, rect.y + 10.0, rect.w - 28.0, rect.h - 20.0),
            hgss::WHITE,
        ),
    ];
    for (r, color) in layers {
        hgss::fill_frame(canvas, r, 2.0, 0.0, color, 1.0, k);
    }
}

/// `HGSSDialogueText`: up to two lines, each line box 32 points apart, starting at (`x`, `y`).
pub fn dialogue_text(
    canvas: &mut Canvas,
    fonts: &Fonts,
    line: &str,
    (x, y): (f64, f64),
    color: u32,
    k: f64,
) {
    for (i, row) in line.split('\n').take(2).enumerate() {
        text::draw(
            fonts,
            canvas,
            dialogue_style(color),
            row,
            (x, y + i as f64 * DIALOGUE_LINE),
            k,
            1.0,
        );
    }
}

/// A full-width dialogue panel whose top is at `top` (`HGSSDialogueText(...).hgssDialoguePanel()`).
pub fn dialogue_panel(
    canvas: &mut Canvas,
    fonts: &Fonts,
    line: &str,
    top: f64,
    width: f64,
    k: f64,
) {
    dialogue_frame(canvas, Rect::new(0.0, top, width, DIALOGUE_HEIGHT), k);
    dialogue_text(canvas, fonts, line, (24.0, top + 16.0), INK, k);
}

/// `HGSSDialogueWindow(text:showsContinue:)` along the bottom of the 384-point content.
pub fn continue_window(canvas: &mut Canvas, fonts: &Fonts, line: &str, waits: bool, k: f64) {
    let top = 384.0 - DIALOGUE_HEIGHT;
    dialogue_panel(canvas, fonts, line, top, 512.0, k);
    if !waits {
        return;
    }
    let arrow = Style::new(Face::Secondary, 18.0, INK);
    text::draw(fonts, canvas, arrow, "▼", (480.0, top + 64.0), k, 1.0);
}

/// A 256-pixel-wide window picture at 2× from `top`, with its bottom-right 24 × 48 pixels mirrored from the
/// left (`hgssSymmetricDialogueArtwork`).
pub fn symmetric_artwork(canvas: &mut Canvas, image: &Image, top: f64, k: f64) {
    let (w, h) = (f64::from(image.width) * 2.0, f64::from(image.height) * 2.0);
    canvas.draw_picture(image, (0.0, top * k), (w * k, h * k), 1.0);
    let corner = image.crop(0, image.height.saturating_sub(48), 24, 48);
    let mirrored = Image {
        pixels: corner
            .pixels
            .chunks(corner.width.max(1) as usize)
            .flat_map(|row| row.iter().rev().copied())
            .collect(),
        ..corner
    };
    let at = ((w - 48.0) * k, (top + h - 96.0) * k);
    canvas.draw_picture(&mirrored, at, (48.0 * k, 96.0 * k), 1.0);
}

/// `hgssFieldWindow()` around `content`: the 24-pixel frame at 2× with 8-pixel corners kept.
pub fn field_window(canvas: &mut Canvas, frame: Option<&Image>, rect: Rect, k: f64) {
    match frame {
        Some(image) => canvas.draw_nine_slice(
            image,
            8,
            2.0 * k,
            (rect.x * k, rect.y * k),
            (rect.w * k, rect.h * k),
        ),
        None => {
            hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, hgss::WHITE, 1.0, k);
            hgss::stroke_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, 2.0, INK, 1.0, k);
        }
    }
}

/// `HGSSFieldChoices` size: rows sized to the longest title.
pub fn choices_size(fonts: &Fonts, titles: &[&str]) -> (f64, f64) {
    let widest = titles
        .iter()
        .map(|t| fonts.width(dialogue_style(INK), t))
        .fold(0.0, f64::max);
    (
        16.0 + 18.0 + 4.0 + widest + 16.0,
        16.0 + DIALOGUE_LINE * titles.len() as f64 + 16.0,
    )
}

/// Draws `HGSSFieldChoices` with its top-left at `at`; returns each row's hit rectangle.
pub fn choices(
    canvas: &mut Canvas,
    fonts: &Fonts,
    frame: Option<&Image>,
    titles: &[&str],
    selected: usize,
    at: (f64, f64),
    k: f64,
) -> Vec<Rect> {
    let (w, h) = choices_size(fonts, titles);
    field_window(canvas, frame, Rect::new(at.0, at.1, w, h), k);
    let arrow = Style::new(Face::Secondary, 18.0, INK);
    let mut rows = Vec::new();
    for (i, title) in titles.iter().enumerate() {
        let top = at.1 + 16.0 + i as f64 * DIALOGUE_LINE;
        if i == selected {
            let ax = at.0 + 16.0 + (18.0 - fonts.width(arrow, "▶")) / 2.0;
            let ay = top + (DIALOGUE_LINE - fonts.line_height(Face::Secondary, 18.0)) / 2.0;
            text::draw(fonts, canvas, arrow, "▶", (ax, ay), k, 1.0);
        }
        let ty = top + (DIALOGUE_LINE - fonts.line_height(Face::Regular, 20.0)) / 2.0;
        text::draw(
            fonts,
            canvas,
            dialogue_style(INK),
            title,
            (at.0 + 16.0 + 22.0, ty),
            k,
            1.0,
        );
        rows.push(Rect::new(at.0 + 16.0, top, w - 32.0, DIALOGUE_LINE));
    }
    rows
}
