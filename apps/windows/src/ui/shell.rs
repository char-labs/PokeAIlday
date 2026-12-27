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

/// Use whole DS pixels and keep the initial menu within 45% of the work height where possible.
pub fn menu_scale(dpi: f64, height: f64) -> f64 {
    let fit = (0.45 * height / (size(false).1 / 2.0)).floor();
    dpi.round().min(fit).max(1.0) / 2.0
}

/// Zoom relative to the initial scale.
pub const ZOOM_RANGE: (f64, f64) = (0.8, 2.4);

/// `PetDisplayPreferences.zoomLimits` for a panel `panel` device pixels big at zoom 1 in a work area `area`:
/// `ZOOM_RANGE` narrowed so the panel is at most 90% of the area each way and at least 20% of the area's shorter
/// side tall (997f5ee1: a portrait display's height does not push the minimum up).
pub fn zoom_range((w, h): (f64, f64), (aw, ah): (f64, f64)) -> (f64, f64) {
    let upper = ZOOM_RANGE.1.min(0.9 * (aw / w).min(ah / h));
    let lower = ZOOM_RANGE.0.max(0.2 * aw.min(ah) / h).min(upper);
    (lower, upper)
}

/// `PetDisplayPreferences.steppedZoom`: Ctrl+ and Ctrl− (`steps`) move one screen pixel per DS pixel from the
/// whole step nearest `k`, inside `low..=high` as `whole_pixels` keeps them.
pub fn stepped(k: f64, steps: i8, low: f64, high: f64) -> f64 {
    let lo = (2.0 * low - 1e-6).ceil().max(1.0);
    let hi = (2.0 * high + 1e-6).floor().max(lo);
    ((2.0 * k).round().clamp(lo, hi) + f64::from(steps)).clamp(lo, hi) / 2.0
}

/// `PetDisplayPreferences.edgeResizeFrame`'s slide (dca31b20) for a Windows `WMSZ_*` `edge`: the axis a side
/// edge (1, 2) or the top or bottom (3, 6) does not move slides back inside `area` (left, top, right, bottom)
/// instead of leaving it, so a panel resting on the taskbar grows upward when its side is dragged.
pub fn slide_inside(edge: u32, rect: &mut [i32; 4], area: [i32; 4]) {
    let axis = match edge {
        1 | 2 => 1,
        3 | 6 => 0,
        _ => return,
    };
    let (lo, hi) = (area[axis], area[axis + 2]);
    let len = rect[axis + 2] - rect[axis];
    let start = rect[axis].min(hi - len).max(lo);
    rect[axis] = start;
    rect[axis + 2] = start + len;
}

#[cfg(test)]
mod tests {
    use super::{slide_inside, stepped, whole_pixels, zoom_range};

    /// dca31b20: dragging the right edge of a panel on the taskbar slides it up as its height grows; the top or
    /// bottom slides it sideways; corners and a frame inside the area stay where they are.
    #[test]
    fn an_edge_drag_slides_the_other_axis_inside() {
        let area = [0, 0, 1920, 1040];
        let mut rect = [100, 700, 700, 1100];
        slide_inside(2, &mut rect, area);
        assert_eq!(rect, [100, 640, 700, 1040]);
        let mut rect = [1500, 100, 2000, 500];
        slide_inside(6, &mut rect, area);
        assert_eq!(rect, [1420, 100, 1920, 500]);
        let mut rect = [100, 700, 700, 1100];
        slide_inside(8, &mut rect, area);
        assert_eq!(rect, [100, 700, 700, 1100]);
    }

    #[test]
    fn compact_menu_keeps_whole_pixels_and_allows_zoom() {
        for (dpi, height, expected) in [
            (1.0, 720., 0.5),
            (1.25, 800., 0.5),
            (1.5, 840., 0.5),
            (2., 1440., 1.),
        ] {
            let base = super::menu_scale(dpi, height);
            let (low, high) = zoom_range((532. * base, 432. * base), (1920., height));
            assert_eq!(whole_pixels(base, base * low, base * high, false), expected);
            assert!(stepped(base, 1, base * low, base * high) > base);
        }
    }

    /// 997f5ee1: a 1440×2535 portrait area takes its 20% minimum from the width, so the menu (0.625 × 532×432 at
    /// zoom 1) can shrink to 288 points tall instead of 507; landscape keeps the height's 20%.
    #[test]
    fn a_portrait_display_lets_the_panel_shrink() {
        let menu = (532.0 * 0.625, 432.0 * 0.625);
        let (lower, _) = zoom_range(menu, (1440.0, 2535.0));
        assert!((menu.1 * lower - 288.0).abs() < 1e-9);
        let (lower, _) = zoom_range(menu, (2560.0, 1400.0));
        assert!((menu.1 * lower - 280.0).abs() < 1e-9);
        // A small display lowers the maximum to 90% of the area.
        let (_, upper) = zoom_range((532.0 * 0.5, 816.0 * 0.5), (1280.0, 700.0));
        assert!((816.0 * 0.5 * upper - 630.0).abs() < 1e-9);
    }

    /// Ctrl+ and Ctrl− step one screen pixel per DS pixel and stop at the limits; a dragged size starts from
    /// its nearest step.
    #[test]
    fn zoom_keys_step_whole_pixels() {
        assert_eq!(stepped(1.0, 1, 0.5, 1.5), 1.5);
        assert_eq!(stepped(1.0, -1, 0.5, 1.5), 0.5);
        assert_eq!(stepped(1.5, 1, 0.5, 1.5), 1.5);
        assert_eq!(stepped(0.5, -1, 0.5, 1.5), 0.5);
        assert_eq!(stepped(1.2, 1, 0.5, 2.0), 1.5);
    }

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
