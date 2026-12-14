//! Shared HGSS look from macOS `HGSSInterface.swift` and `HGSSFrame.swift`: colours, the stepped frame,
//! the ball mark and the standard button. Coordinates are macOS points; `k` converts to device pixels.

use crate::canvas::{Canvas, Point};

pub const INK: u32 = 0x333D40;
pub const AQUA: u32 = 0x8CDBDE;
pub const PAPER: u32 = 0xE5F0F2;
pub const CORAL: u32 = 0xF55E57;
pub const SLATE: u32 = 0x7D94A1;
pub const DARK_GREEN: u32 = 0x006626;
pub const BUTTON_BLUE: u32 = 0x0D4FBA;
pub const WHITE: u32 = 0xFFFFFF;
pub const BLACK: u32 = 0x000000;

pub const RADIUS_CONTROL: f64 = 4.0;
pub const RADIUS_PANEL: f64 = 4.0;
pub const RADIUS_SHELL: f64 = 8.0;

/// A rectangle in points.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl Rect {
    pub const fn new(x: f64, y: f64, w: f64, h: f64) -> Rect {
        Rect { x, y, w, h }
    }
    pub fn inset(self, d: f64) -> Rect {
        Rect::new(self.x + d, self.y + d, self.w - 2.0 * d, self.h - 2.0 * d)
    }
    pub const fn offset(self, dx: f64, dy: f64) -> Rect {
        Rect::new(self.x + dx, self.y + dy, self.w, self.h)
    }
    pub fn contains(self, (x, y): Point) -> bool {
        x >= self.x && x < self.x + self.w && y >= self.y && y < self.y + self.h
    }
}

/// `HGSSFrame(radius:insetAmount:).path(in: rect)`: the rectangle inset, with 2-point stepped corners.
pub fn frame_path(rect: Rect, radius: f64, inset: f64) -> Vec<Point> {
    let b = rect.inset(inset);
    if b.w <= 0.0 || b.h <= 0.0 {
        return Vec::new();
    }
    let r = (radius.min(b.w / 2.0).min(b.h / 2.0).max(0.0) / 2.0).floor() * 2.0;
    let (x, y, w, h) = (b.x, b.y, b.x + b.w, b.y + b.h);
    if r <= 0.0 {
        return vec![(x, y), (w, y), (w, h), (x, h)];
    }
    let s = 2.0;
    simplify(vec![
        (x + r, y),
        (w - r, y),
        (w - r, y + s),
        (w - s, y + s),
        (w - s, y + r),
        (w, y + r),
        (w, h - r),
        (w - s, h - r),
        (w - s, h - s),
        (w - r, h - s),
        (w - r, h),
        (x + r, h),
        (x + r, h - s),
        (x + s, h - s),
        (x + s, h - r),
        (x, h - r),
        (x, y + r),
        (x + s, y + r),
        (x + s, y + s),
        (x + r, y + s),
    ])
}

/// `frame_path` with each stepped corner cut as one 45° edge through the steps' middle: how the live macOS panel draws `pixelPanel` frames.
pub fn chamfer_path(rect: Rect, radius: f64, inset: f64) -> Vec<Point> {
    let b = rect.inset(inset);
    // The cut runs through the middle of the 2-point steps: r + 1 from the corner along each edge.
    let r = (radius.min(b.w / 2.0).min(b.h / 2.0).max(0.0) / 2.0).floor() * 2.0 + 1.0;
    let (x, y, w, h) = (b.x, b.y, b.x + b.w, b.y + b.h);
    vec![
        (x + r, y),
        (w - r, y),
        (w, y + r),
        (w, h - r),
        (w - r, h),
        (x + r, h),
        (x, h - r),
        (x, y + r),
    ]
}

/// Drops repeated and collinear points so every corner is a right angle.
fn simplify(points: Vec<Point>) -> Vec<Point> {
    let mut out: Vec<Point> = Vec::with_capacity(points.len());
    for p in points {
        if out.last() != Some(&p) {
            out.push(p);
        }
    }
    while out.len() > 1 && out.first() == out.last() {
        out.pop();
    }
    loop {
        let n = out.len();
        let collinear = (0..n).find(|&i| {
            let (a, b, c) = (out[(i + n - 1) % n], out[i], out[(i + 1) % n]);
            ((b.0 - a.0) * (c.1 - b.1) - (b.1 - a.1) * (c.0 - b.0)).abs() < 1e-9
        });
        match collinear {
            Some(i) if n > 3 => {
                out.remove(i);
            }
            _ => return out,
        }
    }
}

/// Moves every edge of a clockwise (y down) ring outward by `d` (inward when negative), with mitred corners:
/// the outline Core Graphics strokes. A 45° edge moves `d·√2`: the live macOS renderer strokes a chamfer as
/// wide across a row as the steps it stands for (see `chamfer_path`).
fn offset(ring: &[Point], d: f64) -> Vec<Point> {
    let n = ring.len();
    // The unit normal of a → b and how far that edge moves.
    let edge = |a: Point, b: Point| {
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let length = (dx * dx + dy * dy).sqrt();
        let diagonal = dx.abs() > 1e-9 && dy.abs() > 1e-9;
        (
            dy / length,
            -dx / length,
            if diagonal { d * 2f64.sqrt() } else { d },
        )
    };
    (0..n)
        .map(|i| {
            let (a, b, c) = (ring[(i + n - 1) % n], ring[i], ring[(i + 1) % n]);
            let ((x1, y1, d1), (x2, y2, d2)) = (edge(a, b), edge(b, c));
            // The point p with p·n1 = d1 and p·n2 = d2.
            let det = x1 * y2 - y1 * x2;
            (
                b.0 + (d1 * y2 - d2 * y1) / det,
                b.1 + (x1 * d2 - x2 * d1) / det,
            )
        })
        .collect()
}

fn scaled(ring: Vec<Point>, k: f64) -> Vec<Point> {
    ring.into_iter().map(|(x, y)| (x * k, y * k)).collect()
}

/// `HGSSFrame(...).fill(color.opacity(opacity))`.
pub fn fill_frame(
    canvas: &mut Canvas,
    rect: Rect,
    radius: f64,
    inset: f64,
    color: u32,
    opacity: f64,
    k: f64,
) {
    fill_path(canvas, frame_path(rect, radius, inset), color, opacity, k);
}

pub fn fill_path(canvas: &mut Canvas, path: Vec<Point>, color: u32, opacity: f64, k: f64) {
    if !path.is_empty() {
        canvas.fill_rings(&[scaled(path, k)], color, opacity);
    }
}

/// `HGSSFrame(...).stroke(color.opacity(opacity), lineWidth:)`: centred on the path.
#[allow(clippy::too_many_arguments)]
pub fn stroke_frame(
    canvas: &mut Canvas,
    rect: Rect,
    radius: f64,
    inset: f64,
    line: f64,
    color: u32,
    opacity: f64,
    k: f64,
) {
    stroke_path(
        canvas,
        &frame_path(rect, radius, inset),
        line,
        color,
        opacity,
        k,
    );
}

/// A path stroked `line` points wide, centred on it, with mitred corners.
pub fn stroke_path(
    canvas: &mut Canvas,
    path: &[Point],
    line: f64,
    color: u32,
    opacity: f64,
    k: f64,
) {
    if path.is_empty() {
        return;
    }
    let outer = scaled(offset(path, line / 2.0), k);
    let inner = scaled(offset(path, -line / 2.0), k);
    canvas.fill_rings(&[outer, inner], color, opacity);
}

/// SwiftUI `RoundedRectangle(cornerRadius:)` as a ring of points, 12 segments a corner.
pub fn rounded_path(rect: Rect, radius: f64) -> Vec<Point> {
    let r = radius.min(rect.w / 2.0).min(rect.h / 2.0).max(0.0);
    let corners = [
        (rect.x + rect.w - r, rect.y + r, -90.0),
        (rect.x + rect.w - r, rect.y + rect.h - r, 0.0),
        (rect.x + r, rect.y + rect.h - r, 90.0),
        (rect.x + r, rect.y + r, 180.0),
    ];
    corners
        .iter()
        .flat_map(|&(cx, cy, start): &(f64, f64, f64)| {
            (0..=12).map(move |i| {
                let a = (start + 90.0 * f64::from(i) / 12.0).to_radians();
                (cx + r * a.cos(), cy + r * a.sin())
            })
        })
        .collect()
}

/// `RoundedRectangle(cornerRadius:).stroke(color, lineWidth:)`, centred on the edge.
pub fn stroke_rounded(canvas: &mut Canvas, rect: Rect, radius: f64, line: f64, color: u32, k: f64) {
    let half = line / 2.0;
    let outer = rounded_path(rect.inset(-half), radius + half);
    let inner = rounded_path(rect.inset(half), (radius - half).max(0.0));
    canvas.fill_rings(&[scaled(outer, k), scaled(inner, k)], color, 1.0);
}

pub fn fill_rect(canvas: &mut Canvas, rect: Rect, color: u32, opacity: f64, k: f64) {
    canvas.tint_rect(
        rect.x * k,
        rect.y * k,
        (rect.x + rect.w) * k,
        (rect.y + rect.h) * k,
        color,
        opacity,
    );
}

/// `HGSSBallMark(pixelScale:)` at its top-left.
pub fn ball_mark(canvas: &mut Canvas, (x, y): Point, pixel: f64, k: f64) {
    const ROWS: [&str; 10] = [
        "...kkkk...",
        "..krrrrk..",
        ".krrrrrrk.",
        "krrrrrrrrk",
        "kkkkwwkkkk",
        "kwwwkkwwwk",
        "kwwwwwwwwk",
        ".kwwwwwwk.",
        "..kwwwwk..",
        "...kkkk...",
    ];
    for (row, line) in ROWS.iter().enumerate() {
        for (column, cell) in line.chars().enumerate() {
            let color = match cell {
                'k' => INK,
                'r' => CORAL,
                'w' => WHITE,
                _ => continue,
            };
            let cell = Rect::new(
                x + column as f64 * pixel,
                y + row as f64 * pixel,
                pixel,
                pixel,
            );
            fill_rect(canvas, cell, color, 1.0, k);
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub enum ButtonState {
    #[default]
    Normal,
    Selected,
    Disabled,
    /// Drawn disabled but still pressable; selected shows a coral edge.
    Dimmed {
        selected: bool,
    },
}

/// `HGSSButtonStyle` width for a label: the text plus 8 points each side.
pub fn button_width(fonts: &super::text::Fonts, label: &str) -> f64 {
    fonts.width(super::text::Style::medium(20.0, WHITE), label) + 16.0
}

/// `HGSSButtonStyle` drawn in `rect` (at least 44 points tall), label centred.
pub fn button(
    canvas: &mut Canvas,
    fonts: &super::text::Fonts,
    label: &str,
    rect: Rect,
    state: ButtonState,
    pressed: bool,
    k: f64,
) {
    button_shifted(canvas, fonts, label, rect, state, pressed, k, 0.0);
}

/// `button` whose label is `label_shift` points off: SwiftUI snaps the button's frame to the pixel grid but
/// not its label, so a button at a fractional y (inside a stack of fractional text heights) shows the label
/// shifted by that fraction.
#[allow(clippy::too_many_arguments)]
pub fn button_shifted(
    canvas: &mut Canvas,
    fonts: &super::text::Fonts,
    label: &str,
    rect: Rect,
    state: ButtonState,
    pressed: bool,
    k: f64,
    label_shift: f64,
) {
    let rect = if pressed {
        Rect {
            y: rect.y + 2.0,
            ..rect
        }
    } else {
        rect
    };
    let enabled = matches!(state, ButtonState::Normal | ButtonState::Selected);
    let fill = match state {
        ButtonState::Selected => CORAL,
        ButtonState::Normal => BUTTON_BLUE,
        _ => SLATE,
    };
    // The fill and its 20% white top band share the frame's clip; the band is 20 points from 3 points in.
    let mut layer = Canvas::new(canvas.width, canvas.height, 0);
    fill_frame(&mut layer, rect, RADIUS_CONTROL, 1.0, fill, 1.0, k);
    fill_rect(
        &mut layer,
        Rect::new(rect.x + 3.0, rect.y + 3.0, rect.w - 6.0, 20.0),
        WHITE,
        0.2,
        k,
    );
    let mut clip = Canvas::new(canvas.width, canvas.height, 0);
    fill_frame(&mut clip, rect, RADIUS_CONTROL, 1.0, 0, 1.0, k);
    for ((target, &source), &shape) in canvas
        .pixels
        .iter_mut()
        .zip(&layer.pixels)
        .zip(&clip.pixels)
    {
        let cover = shape >> 24;
        if cover == 0 || source == 0 {
            continue;
        }
        let scale = |shift: u32| ((((source >> shift) & 255) * cover + 127) / 255) << shift;
        *target = crate::canvas::over(scale(24) | scale(16) | scale(8) | scale(0), *target);
    }
    stroke_frame(canvas, rect, RADIUS_CONTROL, 1.0, 2.0, INK, 1.0, k);
    stroke_frame(
        canvas,
        rect.inset(3.0),
        RADIUS_CONTROL,
        1.0,
        1.0,
        WHITE,
        0.65,
        k,
    );
    if state == (ButtonState::Dimmed { selected: true }) {
        stroke_frame(canvas, rect, RADIUS_CONTROL, 1.0, 4.0, CORAL, 1.0, k);
    }
    let style = super::text::Style::medium(20.0, if enabled { WHITE } else { INK });
    let x = rect.x + (rect.w - fonts.width(style, label)) / 2.0;
    // The label's 23-point line box is centred in the 44-point button, 10.5 points in (off the pixel grid).
    let y = rect.y + (rect.h - 44.0) / 2.0 + 10.5 + label_shift;
    super::text::draw_unsnapped(fonts, canvas, style, label, (x, y), k, 1.0);
}
