//! macOS `HGSSGymCutInTimeline` and `HGSSGymCutInOverlay`: the HGSS Gym Leader cut-in before a gym battle (overlay
//! 115, `ov115_0225F220`). Ticks run at 60 Hz, two per original frame. Cell positions are DS pixels at 2×; the
//! cell data is `HGSSGymLeaderArtwork/gym-leader-artwork-manifest.json` (pokeheartgold e1d5a46).

use super::hgss::{self, Rect};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};

/// Original frames in the cut-in; it runs twice as many 60 Hz ticks.
const LENGTH: u32 = 113;
pub const TOTAL_TICKS: u32 = LENGTH * 2;
const MUGSHOT_END_X: f64 = 214.0;
/// Each gym's mugshot cell `originX` (all 96 × 64, `originY` −32), in badge order.
const MUGSHOT_ORIGIN_X: [f64; 8] = [-48.0, -56.0, -52.0, -48.0, -48.0, -54.0, -48.0, -48.0];
/// `banners[slot]`: 256 × 58 from line 43; a gym's slot is its badge index.
const BANNER_TOP: f64 = 43.0;
const BANNER_HEIGHT: f64 = 58.0;

/// The pictures for gym `index` (0 Boulder … 7 Earth).
pub fn files(index: usize) -> Vec<String> {
    let id = super::badges::IDS.get(index).copied().unwrap_or("boulder");
    vec![
        format!("HGSSGymLeaderArtwork/gym-banner-{index}.png"),
        "HGSSGymLeaderArtwork/gym-vs-0.png".into(),
        "HGSSGymLeaderArtwork/gym-vs-1.png".into(),
        format!("HGSSGymLeaderArtwork/gym-mugshot-{id}-0.png"),
    ]
}

#[derive(Clone, Debug, PartialEq)]
pub struct Frame {
    /// Toward white, 0…1.
    pub white: f64,
    /// The banner window's left edge (256 hides it) and its scroll, in DS pixels.
    pub banner_edge: f64,
    pub banner_scroll: f64,
    /// VS sprites: cell 1 plain, cell 0 with the spark, and the scale.
    pub vs: Vec<(usize, f64)>,
    pub mugshot_x: Option<f64>,
    pub mugshot_dark: bool,
    pub name_visible: bool,
}

/// `HGSSGymCutInTimeline.frame(at:)` without Red's tiles.
pub fn frame(tick: u32, reduced: bool) -> Frame {
    if reduced {
        return Frame {
            white: 0.0,
            banner_edge: 0.0,
            banner_scroll: 0.0,
            vs: vec![(0, 1.0)],
            mugshot_x: Some(MUGSHOT_END_X),
            mugshot_dark: false,
            name_visible: true,
        };
    }
    let f = (tick / 2).min(LENGTH);
    let mut r = Frame {
        white: 0.0,
        banner_edge: 256.0,
        banner_scroll: 0.0,
        vs: Vec::new(),
        mugshot_x: None,
        mugshot_dark: true,
        name_visible: false,
    };
    // States 1–2: one white flash, three steps up and three down.
    if f < 6 {
        r.white = [1.0, 2.0, 3.0, 2.0, 1.0, 0.0][f as usize] / 3.0;
    }
    // States 3–4: the banner opens right to left in six steps, then scrolls 30 px a frame.
    if f >= 14 {
        r.banner_edge = (256.0 - 256.0 * f64::from(f - 13) / 6.0).max(0.0);
        r.banner_scroll = f64::from((30 * (f - 14)) % 256);
    }
    // State 5: four VS sprites three frames apart shrink from 2× to 1× in six steps; only the last stays.
    for index in 0..4u32 {
        let Some(step) = f.checked_sub(33 + 3 * index) else {
            continue;
        };
        if index == 3 || step <= 6 {
            let cell = if index == 3 { 0 } else { 1 };
            r.vs.push((cell, 2.0 - f64::from(step.min(6)) / 6.0));
        }
    }
    // States 6–7: the dark mugshot slides in with an overshoot.
    const SLIDE: [f64; 4] = [272.0, 220.4, 193.5, 191.4];
    if f >= 49 {
        r.mugshot_x = Some(
            SLIDE
                .get((f - 49) as usize)
                .copied()
                .unwrap_or(MUGSHOT_END_X),
        );
    }
    // States 8–11: a white flash reveals the colours and the name.
    if (65..=70).contains(&f) {
        r.white = f64::from(3 - (f as i32 - 67).abs()) / 3.0;
    }
    if f >= 67 {
        r.mugshot_dark = false;
        r.name_visible = true;
    }
    // States 13–14: fade to white before the battle screen.
    if f >= 98 {
        r.white = (f64::from(f - 97) / 15.0).min(1.0);
    }
    r
}

/// The cut-in over the 512 × 288 stage. `images` are `files(index)` in order.
pub fn draw(
    canvas: &mut Canvas,
    fonts: &Fonts,
    frame: &Frame,
    index: usize,
    leader: &str,
    images: &[Option<&Image>],
    k: f64,
) {
    let stage = Rect::new(0.0, 0.0, 512.0, 288.0);
    hgss::fill_rect(canvas, stage, 0, 1.0, k);
    let image = |i: usize| images.get(i).copied().flatten();
    if frame.banner_edge < 256.0
        && let Some(banner) = image(0)
    {
        draw_banner(canvas, banner, frame, k);
    }
    for &(cell, scale) in &frame.vs {
        if let Some(vs) = image(1 + cell) {
            draw_cell(canvas, vs, (72.0, 74.0), (-32.0, -32.0), scale, 1.0, k);
        }
    }
    if let (Some(x), Some(mugshot)) = (frame.mugshot_x, image(3)) {
        let origin = (MUGSHOT_ORIGIN_X.get(index).copied().unwrap_or(-48.0), -32.0);
        // `HGSSSilhouette`: a 14/16 palette blend toward black on the sprite's pixels.
        let shade = if frame.mugshot_dark { 2.0 / 16.0 } else { 1.0 };
        draw_cell(canvas, mugshot, (x, 66.0), origin, 1.0, shade, k);
    }
    if frame.name_visible {
        let style = Style::new(Face::Regular, 20.0, hgss::WHITE);
        let top = 176.0 - fonts.line_height(style.face, style.size) / 2.0;
        let shadow = Style {
            color: 0x4A5252,
            ..style
        };
        text::draw(
            fonts,
            canvas,
            shadow,
            leader,
            (244.0 + 2.0, top + 2.0),
            k,
            1.0,
        );
        text::draw(fonts, canvas, style, leader, (244.0, top), k, 1.0);
    }
    if frame.white > 0.0 {
        hgss::fill_rect(canvas, stage, hgss::WHITE, frame.white, k);
    }
}

/// `HGSSGymLeaderOverlay` in its result phase, after a gym battle: the leader (`TrainerSprites/<id>.png`) at
/// 2× on baseline 236 around x 382, and the line on paper centred at (256, 32).
pub fn draw_result(canvas: &mut Canvas, fonts: &Fonts, leader: Option<&Image>, line: &str, k: f64) {
    if let Some(image) = leader {
        let (w, h) = (f64::from(image.width) * 2.0, f64::from(image.height) * 2.0);
        // `.position(x: 382, y: 236 − height)` centres the 2× picture there.
        let (x, y) = (382.0 - w / 2.0, 236.0 - h);
        canvas.draw_picture(image, (x * k, y * k), (w * k, h * k), 1.0);
    }
    let style = Style::new(Face::Regular, 22.0, hgss::INK);
    let (w, h) = (
        fonts.width(style, line),
        fonts.line_height(style.face, style.size),
    );
    let paper = Rect::new(
        256.0 - w / 2.0 - 12.0,
        32.0 - h / 2.0 - 6.0,
        w + 24.0,
        h + 12.0,
    );
    hgss::fill_rect(canvas, paper, hgss::PAPER, 1.0, k);
    text::draw(
        fonts,
        canvas,
        style,
        line,
        (paper.x + 12.0, paper.y + 6.0),
        k,
        1.0,
    );
}

/// `HGSSArtworkCell`: the cell's origin at DS (`x`, `y`), scaled about that point; `shade` multiplies its colours.
fn draw_cell(
    canvas: &mut Canvas,
    image: &Image,
    (x, y): (f64, f64),
    (ox, oy): (f64, f64),
    scale: f64,
    shade: f64,
    k: f64,
) {
    let (w, h) = (
        f64::from(image.width) * 2.0 * scale,
        f64::from(image.height) * 2.0 * scale,
    );
    let left = (x + ox * scale) * 2.0;
    let top = (y + oy * scale) * 2.0;
    if shade < 1.0 {
        let s =
            |p: u32, shift: u32| ((f64::from((p >> shift) & 255) * shade).round() as u32) << shift;
        let dark = Image {
            width: image.width,
            height: image.height,
            pixels: image
                .pixels
                .iter()
                .map(|&p| (p & 0xFF00_0000) | s(p, 16) | s(p, 8) | s(p, 0))
                .collect(),
        };
        canvas.draw_picture(&dark, (left * k, top * k), (w * k, h * k), 1.0);
    } else {
        canvas.draw_picture(image, (left * k, top * k), (w * k, h * k), 1.0);
    }
}

/// The banner tiled three times and scrolled, shown right of the window edge with its 8-line zigzag.
fn draw_banner(canvas: &mut Canvas, banner: &Image, frame: &Frame, k: f64) {
    let (w, h) = (f64::from(banner.width) * 2.0, BANNER_HEIGHT * 2.0);
    let mut strip = Canvas::new(canvas.width, (h * k).ceil() as u32, 0);
    for i in 0..3 {
        let x = f64::from(i) * w - frame.banner_scroll * 2.0;
        strip.draw_picture(banner, (x * k, 0.0), (w * k, h * k), 1.0);
    }
    let edge = frame.banner_edge * 2.0;
    let top = (BANNER_TOP * 2.0 * k).round() as usize;
    let width = canvas.width as usize;
    for row in 0..strip.height as usize {
        let y = row as f64 / k;
        let zig = if edge == 0.0 {
            0.0
        } else {
            f64::from(((((BANNER_TOP * 2.0 + y) / 2.0) as i32) % 8 - 4).abs()) * 8.0
        };
        let left = (((edge + zig) * k).round().max(0.0) as usize).min(width);
        let target = (top + row) * width;
        if target + width > canvas.pixels.len() {
            break;
        }
        for x in left..width {
            let source = strip.pixels[row * width + x];
            canvas.pixels[target + x] = crate::canvas::over(source, canvas.pixels[target + x]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_cut_in_follows_the_hgss_states() {
        assert_eq!(TOTAL_TICKS, 226);
        assert_eq!(
            frame(4, false).white,
            1.0,
            "the first flash peaks on frame 2"
        );
        assert_eq!(frame(28, false).banner_edge, 256.0 - 256.0 / 6.0);
        assert_eq!(
            frame(92, false).vs,
            vec![(0, 2.0 - 4.0 / 6.0)],
            "only the last VS stays"
        );
        let slid = frame(98, false);
        assert_eq!((slid.mugshot_x, slid.mugshot_dark), (Some(272.0), true));
        let shown = frame(134, false);
        assert!(!shown.mugshot_dark && shown.name_visible);
        assert_eq!(frame(TOTAL_TICKS, false).white, 1.0);
    }
}
