//! macOS `HGSSOptionControls.swift` (spec 2026-12-17-pet-menu-discoverability): ▶ is the HGSS cursor and reads
//! as "play", so a chosen value is never marked with it. An on/off value is a switch line, one of several values
//! a lamp; the cursor marks the whole line with a coral frame.

use super::hgss::{self, INK, PAPER, Rect, SLATE};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::Canvas;
use crate::l10n::Language;

/// `HGSS.selectedGreen`.
pub const SELECTED_GREEN: u32 = 0x1CCC40;
/// `HGSS.ballGold`.
pub const BALL_GOLD: u32 = 0xE8B820;
/// `HGSSSwitch`'s 16 × 9 DS pixels.
pub const SWITCH: (f64, f64) = (32.0, 18.0);
/// `HGSSOptionRow`'s `minHeight: ds(17)` and its `ds(5)` side padding.
pub const ROW_HEIGHT: f64 = 34.0;
const ROW_PADDING: f64 = 10.0;

/// `hgssOptionFocus`: a coral frame on a tinted line.
pub fn focus(canvas: &mut Canvas, rect: Rect, k: f64) {
    hgss::fill_frame(
        canvas,
        rect,
        hgss::RADIUS_CONTROL,
        1.0,
        hgss::CORAL,
        0.16,
        k,
    );
    hgss::stroke_frame(
        canvas,
        rect,
        hgss::RADIUS_CONTROL,
        1.0,
        3.0,
        hgss::CORAL,
        1.0,
        k,
    );
}

/// `HGSSSwitch` in `rect`: an inked track, green on and slate off, with a paper knob at the matching end.
pub fn switch(canvas: &mut Canvas, rect: Rect, on: bool, k: f64) {
    let track = if on { SELECTED_GREEN } else { SLATE };
    canvas.fill_rings(&[scaled(hgss::rounded_path(rect, 4.0), k)], track, 1.0);
    let side = 14.0;
    let x = if on {
        rect.x + rect.w - 2.0 - side
    } else {
        rect.x + 2.0
    };
    let knob = Rect::new(x, rect.y + (rect.h - side) / 2.0, side, side);
    canvas.fill_rings(&[scaled(hgss::rounded_path(knob, 3.0), k)], PAPER, 1.0);
    hgss::stroke_rounded(canvas, knob, 3.0, 2.0, INK, k);
    hgss::stroke_rounded(canvas, rect, 4.0, 2.0, INK, k);
}

/// The switch's place in a line: on the right, inside the padding, centred down.
pub fn switch_rect(line: Rect) -> Rect {
    Rect::new(
        line.x + line.w - ROW_PADDING - SWITCH.0,
        line.y + (line.h - SWITCH.1) / 2.0,
        SWITCH.0,
        SWITCH.1,
    )
}

/// `HGSSSwitchRow`: the name on the left (16-point bold ink), the switch on the right.
pub fn switch_row(
    canvas: &mut Canvas,
    fonts: &Fonts,
    line: Rect,
    title: &str,
    on: bool,
    focused: bool,
    k: f64,
) {
    if focused {
        focus(canvas, line, k);
    }
    let style = Style::new(Face::Bold, 16.0, INK);
    let y = line.y + (line.h - fonts.line_height(style.face, style.size)) / 2.0;
    text::draw(
        fonts,
        canvas,
        style,
        title,
        (line.x + ROW_PADDING, y),
        k,
        1.0,
    );
    switch(canvas, switch_rect(line), on, k);
}

/// `HGSSChoiceButton`'s lamp: lit gold on the value in use, dim ink otherwise, 10 points across.
pub fn lamp(canvas: &mut Canvas, (x, y): (f64, f64), chosen: bool, k: f64) {
    let rect = Rect::new(x, y, 10.0, 10.0);
    let (fill, opacity) = if chosen {
        (BALL_GOLD, 1.0)
    } else {
        (INK, 0.55)
    };
    canvas.fill_rings(&[scaled(hgss::rounded_path(rect, 5.0), k)], fill, opacity);
    hgss::stroke_rounded(canvas, rect, 5.0, 2.0, INK, k);
}

/// A prompt bar's line in `bar` (8 points in from each side): 18 points on one line, or two lines at 14 points
/// when it is longer (English), as `HGSSPromptBar` wraps.
pub fn prompt(canvas: &mut Canvas, fonts: &Fonts, bar: Rect, line: &str, k: f64) {
    let room = bar.w - 16.0;
    let big = Style::medium(18.0, INK);
    let (style, lines) = if fonts.width(big, line) <= room {
        (big, vec![line.to_owned()])
    } else {
        let small = Style::medium(14.0, INK);
        (small, text::wrap(fonts, small, line, room))
    };
    let height = fonts.line_height(style.face, style.size);
    let mut y = bar.y + (bar.h - height * lines.len() as f64) / 2.0;
    for line in lines {
        text::draw(fonts, canvas, style, &line, (bar.x + 8.0, y), k, 1.0);
        y += height;
    }
}

/// `accessibilityValue`'s 켜짐/꺼짐.
pub fn state_label(on: bool, language: Language) -> String {
    language.s(if on { "켜짐" } else { "꺼짐" })
}

fn scaled(ring: Vec<(f64, f64)>, k: f64) -> Vec<(f64, f64)> {
    ring.into_iter().map(|(x, y)| (x * k, y * k)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The knob sits at the right end when on, the left when off, and the track takes the state's colour.
    #[test]
    fn the_switch_shows_its_state_by_knob_and_colour() {
        let rect = Rect::new(4.0, 4.0, SWITCH.0, SWITCH.1);
        let pixel = |c: &Canvas, x: f64, y: f64| {
            c.pixels[(y as u32 * c.width + x as u32) as usize] & 0xFF_FFFF
        };
        for on in [true, false] {
            let mut canvas = Canvas::new(40, 26, 0);
            switch(&mut canvas, rect, on, 1.0);
            let (left, right) = (pixel(&canvas, 11.0, 13.0), pixel(&canvas, 29.0, 13.0));
            let (knob, track) = if on { (right, left) } else { (left, right) };
            assert_eq!(knob, PAPER, "on {on}");
            assert_eq!(track, if on { SELECTED_GREEN } else { SLATE }, "on {on}");
        }
    }
}
