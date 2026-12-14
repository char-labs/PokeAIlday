//! macOS `HGSSGameShell`: the bezel, title bar and its ? and close buttons around the 512-point DS canvas.

use super::hgss::{self, AQUA, CORAL, DARK_GREEN, INK, PAPER, RADIUS_SHELL, Rect};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::Canvas;

const BEZEL: u32 = 0x144A4D;

/// `HGSSGameShellMetrics`, in points before the display scale.
pub fn size(dual_screen: bool) -> (f64, f64) {
    (532.0, canvas_height(dual_screen) + 48.0)
}

pub fn canvas_height(dual_screen: bool) -> f64 {
    if dual_screen { 768.0 } else { 384.0 }
}

pub const CONTENT: (f64, f64) = (8.0, 36.0);

/// The ? and close buttons.
pub fn help_button() -> Rect {
    let close = close_button();
    Rect::new(close.x - 8.0 - 28.0, 8.0, 28.0, 28.0)
}

pub fn close_button() -> Rect {
    Rect::new(8.0 + 512.0 - 44.0, 8.0, 44.0, 28.0)
}

/// The title bar strip that drags the panel (everything left of the ? button).
pub fn drag_region() -> Rect {
    Rect::new(0.0, 0.0, help_button().x, 36.0)
}

#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub enum Button {
    #[default]
    None,
    Help,
    Close,
}

/// Draws the shell; the caller draws the content into `CONTENT` afterwards and clips it with `clip_content`.
pub fn draw(
    canvas: &mut Canvas,
    fonts: &Fonts,
    hint: &str,
    dual_screen: bool,
    hovered: Button,
    pressed: Button,
    k: f64,
) {
    let height = canvas_height(dual_screen) + 44.0;
    hgss::fill_frame(
        canvas,
        Rect::new(4.0, 4.0, 528.0, height),
        RADIUS_SHELL,
        1.0,
        0,
        0.32,
        k,
    );
    let bezel = Rect::new(0.0, 0.0, 528.0, height);
    hgss::fill_frame(canvas, bezel, RADIUS_SHELL, 1.0, BEZEL, 1.0, k);
    hgss::stroke_frame(canvas, bezel, RADIUS_SHELL, 1.0, 2.0, INK, 1.0, k);
    hgss::stroke_frame(
        canvas,
        bezel.inset(4.0),
        RADIUS_SHELL,
        1.0,
        2.0,
        AQUA,
        0.55,
        k,
    );

    // The title bar: an HStack 512×28 at (8, 8), items centred vertically.
    hgss::ball_mark(canvas, (8.0, 12.0), 2.0, k);
    let title = Style::new(Face::Bold, 18.0, PAPER);
    let middle = |face: Face, size: f64| 8.0 + (28.0 - fonts.line_height(face, size)) / 2.0;
    text::draw(
        fonts,
        canvas,
        title,
        "PokeAIlday",
        (36.0, middle(Face::Bold, 18.0)),
        k,
        1.0,
    );
    let help = help_button();
    let hint_style = Style::new(Face::Regular, 12.0, PAPER);
    let hint_x = help.x - 8.0 - fonts.width(hint_style, hint);
    text::draw(
        fonts,
        canvas,
        hint_style,
        hint,
        (hint_x, middle(Face::Regular, 12.0)),
        k,
        1.0,
    );

    for (button, rect) in [(Button::Help, help), (Button::Close, close_button())] {
        let down = pressed == button;
        let rect = if down {
            Rect {
                y: rect.y + 2.0,
                ..rect
            }
        } else {
            rect
        };
        if down {
            hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, CORAL, 1.0, k);
        } else if hovered == button {
            hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, DARK_GREEN, 1.0, k);
        }
        let ring = if hovered == button { 1.0 } else { 0.4 };
        hgss::stroke_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, 2.0, AQUA, ring, k);
        if button == Button::Help {
            let question = Style::new(Face::Bold, 18.0, PAPER);
            let x = rect.x + (28.0 - fonts.width(question, "?")) / 2.0;
            let y = rect.y + (28.0 - fonts.line_height(Face::Bold, 18.0)) / 2.0;
            text::draw(fonts, canvas, question, "?", (x, y), k, 1.0);
        } else {
            let (x, y) = (rect.x + 17.0, rect.y + 9.0);
            for i in 0..5 {
                for column in [i, 4 - i] {
                    let cell = Rect::new(
                        x + f64::from(column) * 2.0,
                        y + f64::from(i) * 2.0,
                        2.0,
                        2.0,
                    );
                    hgss::fill_rect(canvas, cell, PAPER, 1.0, k);
                }
            }
        }
    }
}

/// `clipShape(HGSSFrame(radius: panel, insetAmount: 0))` on the content: returns the coverage of the content
/// area per device pixel so the caller can composite a separately drawn content canvas.
pub fn content_mask(dual_screen: bool, k: f64) -> crate::canvas::Mask {
    let (w, h) = (
        (512.0 * k).round() as u32,
        (canvas_height(dual_screen) * k).round() as u32,
    );
    let mut shape = Canvas::new(w, h, 0);
    hgss::fill_frame(
        &mut shape,
        Rect::new(0.0, 0.0, 512.0, canvas_height(dual_screen)),
        hgss::RADIUS_PANEL,
        0.0,
        0,
        1.0,
        k,
    );
    shape.alpha_mask()
}

/// Composites `content` (512 × canvas height in device pixels) into the shell through `mask`.
pub fn place_content(canvas: &mut Canvas, content: &Canvas, mask: &crate::canvas::Mask, k: f64) {
    let (ox, oy) = (
        (CONTENT.0 * k).round() as usize,
        (CONTENT.1 * k).round() as usize,
    );
    for y in 0..content.height as usize {
        for x in 0..content.width as usize {
            let cover = u32::from(mask.alpha[y * mask.width as usize + x]);
            if cover == 0 {
                continue;
            }
            let mut source = content.pixels[y * content.width as usize + x];
            if cover < 255 {
                let scale = |shift: u32| ((((source >> shift) & 255) * cover + 127) / 255) << shift;
                source = scale(24) | scale(16) | scale(8) | scale(0);
            }
            let i = (oy + y) * canvas.width as usize + ox + x;
            canvas.pixels[i] = crate::canvas::over(source, canvas.pixels[i]);
        }
    }
}

/// The panel scale nearest `k` (rounded, or up) at which a DS pixel, two panel points, covers whole screen
/// pixels, kept within `low..=high` when such a step exists and never below one pixel.
pub fn whole_pixels(k: f64, low: f64, high: f64, nearest: bool) -> f64 {
    let lo = (2.0 * low - 1e-6).ceil().max(1.0);
    let hi = (2.0 * high + 1e-6).floor().max(lo);
    let n = if nearest {
        (2.0 * k).round()
    } else {
        (2.0 * k - 1e-6).ceil()
    };
    n.clamp(lo, hi) / 2.0
}

#[cfg(test)]
mod tests {
    use super::whole_pixels;

    #[test]
    fn the_panel_scale_covers_whole_screen_pixels() {
        // 96 DPI: macOS 0.625 rounds up to two pixels per DS pixel, inside 0.5...1.5.
        assert_eq!(whole_pixels(0.625, 0.5, 1.5, false), 1.0);
        // Edge drags take the nearest step.
        assert_eq!(whole_pixels(1.2, 0.5, 1.5, true), 1.0);
        assert_eq!(whole_pixels(1.3, 0.5, 1.5, true), 1.5);
        // 150% DPI: 0.9375 becomes 1.
        assert_eq!(whole_pixels(0.9375, 0.75, 2.25, false), 1.0);
        // A tiny screen still gets one pixel per DS pixel.
        assert_eq!(whole_pixels(0.625, 0.1, 0.3, false), 0.5);
    }
}
