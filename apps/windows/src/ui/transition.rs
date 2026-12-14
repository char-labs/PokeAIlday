//! macOS `HGSSWildEncounterTransition`: HGSS's tall-grass battle transition (encounter effect 0 by day, 1 at
//! night). Two master-brightness flashes, then 24 pairs of 32 × 32 cells turn black from their centres. Ticks are
//! 30 Hz game frames; coordinates are on the 256 × 192 DS screen, drawn at 2×.

use super::hgss::{self, Rect};
use crate::canvas::Canvas;

/// `ov01_021EFD3C`'s brightness steps: an idle frame, then two flashes up to 16 and back.
const FLASH: [i32; 21] = [
    0, 0, 0, 5, 10, 16, 16, 16, 11, 6, 0, 0, 0, 5, 10, 16, 16, 16, 11, 6, 0,
];
const BARS_START: u32 = FLASH.len() as u32 + 3;
const PAIRS: u32 = 24;
const GROW: u32 = 4;
const DAY: [u32; 24] = [
    0, 1, 2, 3, 4, 5, 6, 7, 15, 14, 13, 12, 11, 10, 9, 8, 16, 17, 18, 19, 20, 21, 22, 23,
];
const NIGHT: [u32; 24] = [
    7, 6, 5, 4, 3, 2, 1, 0, 8, 9, 10, 11, 12, 13, 14, 15, 23, 22, 21, 20, 19, 18, 17, 16,
];

/// The last bar is full on this tick; the screen is black from here on.
pub const TOTAL: u32 = BARS_START + PAIRS - 1 + GROW;

/// `isNight(hour:)`: 20:00–3:59.
pub fn is_night(hour: u32) -> bool {
    !(4..20).contains(&hour)
}

/// Brightness (−16 black … 16 white) and the black bars in DS pixels at `tick`.
pub fn frame(night: bool, tick: u32) -> (i32, Vec<Rect>) {
    let sign = if night { -1 } else { 1 };
    let brightness = FLASH.get(tick as usize).map_or(0, |b| b * sign);
    let Some(call) = tick.checked_sub(BARS_START) else {
        return (brightness, Vec::new());
    };
    let order = if night { NIGHT } else { DAY };
    let mut bars = Vec::new();
    for pair in 0..PAIRS.min(call + 1) {
        let half = f64::from(GROW.min(call - pair) * 4);
        if half <= 0.0 {
            continue;
        }
        for cell in [order[pair as usize], 47 - order[pair as usize]] {
            let (cx, cy) = (f64::from(cell % 8 * 32 + 16), f64::from(cell / 8 * 32 + 16));
            bars.push(Rect::new(cx - half, cy - 16.0, half * 2.0, 32.0));
        }
    }
    (brightness, bars)
}

/// `HGSSWildEncounterTransitionView` over the 512 × 384 field.
pub fn draw(canvas: &mut Canvas, night: bool, tick: u32, k: f64) {
    let (brightness, bars) = frame(night, tick);
    for bar in bars {
        let r = Rect::new(bar.x * 2.0, bar.y * 2.0, bar.w * 2.0, bar.h * 2.0);
        hgss::fill_rect(canvas, r, 0, 1.0, k);
    }
    if brightness != 0 {
        let color = if brightness > 0 { hgss::WHITE } else { 0 };
        let screen = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_rect(canvas, screen, color, f64::from(brightness.abs()) / 16.0, k);
    }
}

/// macOS `HGSSTrainerEncounterTransition` (spec 2026-12-04-local-trainer-battles item 3): effect 6 by day and 7
/// at night (pret/pokeheartgold e1d5a46 `ov119_0225F37C`, `ov119_0225F020`). Both open with the wild flashes. By
/// day two 64 × 64 Poké Balls roll across, then the upper half closes to the top-left corner and the lower half to
/// the bottom-right; at night a 128 × 128 ball grows and turns at the centre, then it and the field split apart.
/// The field camera's 500-unit move becomes a zoom about the screen centre (app choice: the field is flat).
pub mod trainer {
    use super::*;
    use crate::canvas::Image;

    const BALLS_START: i64 = FLASH.len() as i64 + 3;
    const ROLL_STEPS: i64 = 8;
    const GROW_STEPS: i64 = 10;
    const DAY_WINDOWS_START: i64 = BALLS_START + ROLL_STEPS + 2;
    const DAY_WINDOW_STEPS: i64 = 8;
    const SPLIT_START: i64 = BALLS_START + GROW_STEPS + 1;
    const NIGHT_WINDOW_STEPS: i64 = 6;
    /// Field camera type 0 distance (`ov01_02206478`).
    const CAMERA_DISTANCE: i64 = 0x29AEC1;
    /// Both take their last window step on the same tick; the screen is black on the next.
    pub const TOTAL: u32 = (DAY_WINDOWS_START + DAY_WINDOW_STEPS + 1) as u32;

    /// The pictures (`trainerDayTransition`, `trainerNightTransition` cells).
    pub fn files() -> [&'static str; 4] {
        [
            "HGSSGymLeaderArtwork/trainer-transition-day-0.png",
            "HGSSGymLeaderArtwork/trainer-transition-night-0.png",
            "HGSSGymLeaderArtwork/trainer-transition-night-1.png",
            "HGSSGymLeaderArtwork/trainer-transition-night-2.png",
        ]
    }

    /// One transition Poké Ball cell at a DS position; `degrees` turns clockwise.
    #[derive(Clone, Copy, Debug, PartialEq)]
    pub struct Ball {
        /// 0: the day ball; 1: the night ball; 2, 3: its upper and lower halves.
        pub cell: usize,
        pub x: f64,
        pub y: f64,
        pub scale: f64,
        pub degrees: f64,
    }

    /// The field seen through two windows on black, the upper half shifted left and the lower right by `shift`.
    #[derive(Clone, Copy, Debug, PartialEq)]
    pub struct Halves {
        pub top: Rect,
        pub bottom: Rect,
        pub shift: f64,
    }

    #[derive(Clone, Debug, PartialEq)]
    pub struct Frame {
        pub brightness: i32,
        pub balls: Vec<Ball>,
        pub halves: Option<Halves>,
        pub zoom: f64,
    }

    /// `ov01_021EFEC8` / `ov01_021EFF28` in fx32: start + v·t + a·t²/2 with a = 2(end − start − v·n)/n².
    pub fn eased(start: i64, end: i64, velocity: i64, steps: i64, step: i64) -> i64 {
        let t = step.clamp(0, steps);
        let acceleration = (end - start - velocity * steps) * 2 / (steps * steps);
        start + velocity * t + acceleration * t * t / 2
    }

    /// DS rotation units (65536 a turn, counter-clockwise) as clockwise degrees.
    fn degrees(units: i64) -> f64 {
        -(units as f64) * 360.0 / 65536.0
    }

    fn zoom(steps: i64, step: i64) -> f64 {
        let distance = eased(
            CAMERA_DISTANCE,
            CAMERA_DISTANCE - (500 << 12),
            -10 << 12,
            steps,
            step,
        );
        CAMERA_DISTANCE as f64 / distance as f64
    }

    pub fn frame(night: bool, tick: u32) -> Frame {
        let tick = i64::from(tick);
        let flash = FLASH.get(tick as usize).copied().unwrap_or(0);
        let mut frame = Frame {
            brightness: if night { -flash } else { flash },
            balls: Vec::new(),
            halves: None,
            zoom: 1.0,
        };
        if tick >= i64::from(TOTAL) {
            let none = Rect::new(0.0, 0.0, 0.0, 0.0);
            frame.halves = Some(Halves {
                top: none,
                bottom: none,
                shift: 0.0,
            });
            return frame;
        }
        if night {
            let grow = tick - BALLS_START;
            if (-1..=GROW_STEPS).contains(&grow) {
                let scale = eased(0x29, 1 << 12, 2, GROW_STEPS, grow) as f64 / 4096.0;
                let turn = 0xFFFF * grow.max(0) / GROW_STEPS;
                let back = if grow < 0 { 0 } else { turn - 0x100 };
                let ball = |d| Ball {
                    cell: 1,
                    x: 128.0,
                    y: 96.0,
                    scale,
                    degrees: degrees(d),
                };
                frame.balls = vec![ball(back), ball(turn)];
            }
            let step = tick - SPLIT_START - 1;
            if step >= -1 {
                let apart = (eased(0, 255 << 12, 10 << 12, NIGHT_WINDOW_STEPS, step) >> 12) as f64;
                let half = |cell, x| Ball {
                    cell,
                    x,
                    y: 96.0,
                    scale: 1.0,
                    degrees: 0.0,
                };
                frame.balls = vec![half(3, 128.0 + apart), half(2, 128.0 - apart)];
                frame.halves = Some(Halves {
                    top: Rect::new(0.0, 0.0, 255.0 - apart, 96.0),
                    bottom: Rect::new(apart + 1.0, 96.0, 255.0 - apart, 96.0),
                    shift: apart,
                });
                frame.zoom = if step < 0 {
                    1.0
                } else {
                    zoom(NIGHT_WINDOW_STEPS, step)
                };
            }
        } else {
            let roll = tick - BALLS_START;
            if (0..=ROLL_STEPS).contains(&roll) {
                let position = (-192 + 384 * roll / ROLL_STEPS) as f64;
                let turn = 0x1FFFE * roll / ROLL_STEPS;
                frame.balls = vec![
                    Ball {
                        cell: 0,
                        x: 128.0 - position,
                        y: 64.0,
                        scale: 1.0,
                        degrees: degrees(turn),
                    },
                    Ball {
                        cell: 0,
                        x: 128.0 + position,
                        y: 128.0,
                        scale: 1.0,
                        degrees: degrees(-turn),
                    },
                ];
            }
            let step = tick - DAY_WINDOWS_START;
            if step >= 0 {
                let across = (eased(0, 255 << 12, 1 << 12, DAY_WINDOW_STEPS, step) >> 12) as f64;
                let down = (eased(0, 96 << 12, 1 << 12, DAY_WINDOW_STEPS, step) >> 12) as f64;
                let (w, h) = (255.0 - across, 96.0 - down);
                frame.halves = Some(Halves {
                    top: Rect::new(0.0, 0.0, w, h),
                    bottom: Rect::new(across, 96.0 + down, w, h),
                    shift: 0.0,
                });
                frame.zoom = zoom(DAY_WINDOW_STEPS, step);
            }
        }
        frame
    }

    /// `HGSSEncounterTransitionEffect` over the field already drawn in the top 512 × 384 of `canvas`.
    pub fn draw(
        canvas: &mut Canvas,
        pictures: [Option<&Image>; 4],
        night: bool,
        tick: u32,
        k: f64,
    ) {
        let f = frame(night, tick);
        let (w, h) = (
            canvas.width as usize,
            ((384.0 * k).round() as usize).min(canvas.height as usize),
        );
        let field: Vec<u32> = canvas.pixels[..w * h].to_vec();
        // The camera: a zoom about the centre; the windows: the field through two rectangles, shifted, on black.
        let (cx, cy) = (w as f64 / 2.0, h as f64 / 2.0);
        let scale = 2.0 * k;
        for y in 0..h {
            for x in 0..w {
                let shift = match f.halves {
                    None => Some(0.0),
                    Some(halves) => {
                        let (dx, dy) = (x as f64 / scale, y as f64 / scale);
                        let inside =
                            |r: Rect| dx >= r.x && dx < r.x + r.w && dy >= r.y && dy < r.y + r.h;
                        if inside(halves.top) {
                            Some(-halves.shift)
                        } else if inside(halves.bottom) {
                            Some(halves.shift)
                        } else {
                            None
                        }
                    }
                };
                canvas.pixels[y * w + x] = match shift {
                    None => 0xFF00_0000,
                    Some(shift) => {
                        let sx = ((x as f64 + 0.5 - shift * scale - cx) / f.zoom + cx).floor();
                        let sy = ((y as f64 + 0.5 - cy) / f.zoom + cy).floor();
                        if sx < 0.0 || sy < 0.0 || sx >= w as f64 || sy >= h as f64 {
                            0xFF00_0000
                        } else {
                            field[sy as usize * w + sx as usize]
                        }
                    }
                };
            }
        }
        for ball in &f.balls {
            let Some(image) = pictures.get(ball.cell).copied().flatten() else {
                continue;
            };
            let (x, y) = (ball.x * 2.0, ball.y * 2.0);
            match ball.cell {
                // The night halves: 128 × 64 cells above and below the centre line, never turned.
                2 => canvas.draw_picture(
                    image,
                    ((x - 128.0) * k, (y - 128.0) * k),
                    (256.0 * k, 128.0 * k),
                    1.0,
                ),
                3 => canvas.draw_picture(
                    image,
                    ((x - 128.0) * k, y * k),
                    (256.0 * k, 128.0 * k),
                    1.0,
                ),
                cell => {
                    let side = if cell == 0 { 128.0 } else { 256.0 } * ball.scale;
                    crate::ui::badges::rotated(canvas, image, (x, y), side, ball.degrees, 1.0, k);
                }
            }
        }
        if f.brightness != 0 {
            let color = if f.brightness > 0 { hgss::WHITE } else { 0 };
            let screen = Rect::new(0.0, 0.0, 512.0, 384.0);
            hgss::fill_rect(
                canvas,
                screen,
                color,
                f64::from(f.brightness.abs()) / 16.0,
                k,
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flashes_then_closes_in_pairs() {
        assert_eq!(TOTAL, 51);
        assert_eq!(frame(false, 5).0, 16);
        assert_eq!(frame(true, 5).0, -16);
        assert!(
            frame(false, 24).1.is_empty(),
            "the first pair starts with no width"
        );
        let (_, first) = frame(false, 25);
        // Cell 0 and its partner 47 then reach 4 pixels each side of their centres.
        assert_eq!(
            first,
            vec![
                Rect::new(12.0, 0.0, 8.0, 32.0),
                Rect::new(236.0, 160.0, 8.0, 32.0)
            ]
        );
        let (_, all) = frame(false, TOTAL);
        assert_eq!(all.len(), 48);
        assert!(
            all.iter().all(|r| r.w == 32.0),
            "every cell is black at the end"
        );
    }

    /// macOS `HGSSTrainerEncounterTransitionTests`: the same flashes as the wild one, the day balls rolling across in
    /// opposite turns, the windows closing to the corners, the night ball growing then splitting.
    #[test]
    fn the_trainer_transition_rolls_the_balls_then_closes() {
        use trainer::*;
        assert_eq!(TOTAL, 43);
        for tick in 0..21 {
            assert_eq!(frame(false, tick).brightness, super::frame(false, tick).0);
            assert_eq!(frame(true, tick).brightness, super::frame(true, tick).0);
        }
        let start = frame(false, 24);
        assert_eq!((start.balls[0].x, start.balls[1].x), (320.0, -64.0));
        let mid = frame(false, 28);
        assert_eq!(
            (mid.balls[0].x, mid.balls[0].y, mid.balls[1].y),
            (128.0, 64.0, 128.0)
        );
        assert!(mid.balls[0].degrees < 0.0 && mid.balls[1].degrees > 0.0);
        assert!(frame(false, 33).halves.is_none());
        let closing = frame(false, 38).halves.expect("windows");
        assert!(closing.top.x == 0.0 && closing.top.w < 255.0 && closing.bottom.x > 0.0);
        assert!(frame(false, 38).zoom > 1.0);
        let end = frame(false, 42).halves.expect("windows");
        assert!(end.top.w == 0.0 && end.top.h == 0.0, "{end:?}");
        // Night: the ball grows to full size, then the halves move apart.
        assert!(frame(true, 24).balls[0].scale < frame(true, 30).balls[0].scale);
        // The fx32 easing truncates its acceleration, as `ov01_021EFEC8` does: 4061/4096 at the last step.
        assert_eq!(frame(true, 34).balls[0].scale, 4061.0 / 4096.0);
        let split = frame(true, 38);
        assert_eq!(
            split.balls.iter().map(|b| b.cell).collect::<Vec<_>>(),
            [3, 2]
        );
        assert!(split.balls[0].x > 128.0 && split.halves.is_some_and(|h| h.shift > 0.0));
        assert_eq!(frame(true, 43).halves.map(|h| h.top.w), Some(0.0));
    }

    /// `TRANSITION_PNG=<folder>` writes trainer transition frames over a striped field for review.
    #[test]
    fn renders_the_trainer_transition_for_review() {
        let Some(folder) = std::env::var_os("TRANSITION_PNG") else {
            return;
        };
        let assets = crate::ui::reference::assets();
        let pictures: Vec<_> = trainer::files().iter().map(|f| assets.image(f)).collect();
        for (night, tick) in [(false, 26), (false, 38), (true, 30), (true, 38)] {
            let mut canvas = Canvas::new(512, 384, 0);
            for (i, p) in canvas.pixels.iter_mut().enumerate() {
                *p = if (i % 512 / 32 + i / 512 / 32) % 2 == 0 {
                    0xFF6A_B04A
                } else {
                    0xFF8F_D06B
                };
            }
            trainer::draw(
                &mut canvas,
                [0, 1, 2, 3].map(|i| pictures[i].as_deref()),
                night,
                tick,
                1.0,
            );
            let name = format!("trainer-{}-{tick}.png", if night { "night" } else { "day" });
            let file = std::fs::File::create(std::path::Path::new(&folder).join(name)).unwrap();
            let mut encoder = png::Encoder::new(file, 512, 384);
            encoder.set_color(png::ColorType::Rgb);
            let bytes: Vec<u8> = canvas
                .pixels
                .iter()
                .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, *p as u8])
                .collect();
            encoder
                .write_header()
                .unwrap()
                .write_image_data(&bytes)
                .unwrap();
        }
    }
}
