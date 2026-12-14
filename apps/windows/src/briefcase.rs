//! The first-launch starter briefcase, ported from macOS `StarterBriefcaseArtwork`, `StarterBallMotion`,
//! `StarterSceneReveal` and `StarterSelectionState`. The macOS code is the reference: the shapes, colours,
//! timings and rules below are copied from it, and the drawing is checked against its renders.
//! Everything here is plain computation so it runs and is tested on any OS.

pub use crate::canvas::{Canvas, Mask, over};

/// Maps the artwork's 256×142 grid onto the canvas: device = art × scale + offset.
#[derive(Clone, Copy)]
pub struct Place {
    pub scale: f64,
    pub x: f64,
    pub y: f64,
}

pub const ART_WIDTH: f64 = 256.0;
pub const ART_HEIGHT: f64 = 142.0;
/// macOS `StarterBriefcaseArtwork.ballCenters`, in art pixels.
pub const BALL_CENTERS: [(f64, f64); 3] = [(78.0, 96.0), (128.0, 118.0), (180.0, 94.0)];

/// macOS `StarterBallMotion.frame`: a soft lift and damped wobble, then a pause between invitations.
pub fn ball_motion(elapsed: f64, selected: bool, reduced_motion: bool) -> (f64, f64) {
    if !selected || reduced_motion || !elapsed.is_finite() || elapsed < 0.0 {
        return (0.0, 0.0);
    }
    let phase = (elapsed % 2.4) / 2.4;
    if phase >= 0.65 {
        return (0.0, 0.0);
    }
    let progress = phase / 0.65;
    let envelope = (progress * std::f64::consts::PI).sin().powi(2);
    let tilt = (progress * std::f64::consts::PI * 4.0).sin() * 9.0 * envelope;
    (tilt, 4.0 * envelope)
}

/// macOS `StarterSceneReveal.visibleHeight`: the open briefcase appears from the bottom in four 75 ms steps.
/// Returns the visible fraction of the artwork's height.
pub fn reveal_fraction(elapsed: f64, reduced_motion: bool) -> f64 {
    if reduced_motion || !elapsed.is_finite() {
        return 1.0;
    }
    let step = ((elapsed.clamp(0.0, 0.3) / 0.075) as i32).clamp(0, 4);
    f64::from(step) / 4.0
}

/// Draws the briefcase. `selected` is the ball under the cursor (or -1 for none).
pub fn draw_artwork(
    canvas: &mut Canvas,
    at: Place,
    selected: i32,
    elapsed: f64,
    reduced_motion: bool,
    backdrop: bool,
) {
    let point = |x: f64, y: f64| (x * at.scale + at.x, y * at.scale + at.y);
    let boxed = |canvas: &mut Canvas, x: f64, y: f64, w: f64, h: f64, color: u32| {
        let (l, t) = point(x, y);
        let (r, b) = point(x + w, y + h);
        canvas.fill_rect(l, t, r, b, color);
    };
    let polygon = |canvas: &mut Canvas, points: &[(i32, i32)], color: u32| {
        let device: Vec<(f64, f64)> = points
            .iter()
            .map(|&(x, y)| point(f64::from(x), f64::from(y)))
            .collect();
        canvas.fill_polygon(&device, color);
    };
    if backdrop {
        boxed(canvas, 0.0, 0.0, 256.0, 142.0, 0x193B30);
        boxed(canvas, 0.0, 0.0, 256.0, 37.0, 0x173D16);
        polygon(
            canvas,
            &[
                (27, 112),
                (39, 101),
                (43, 108),
                (53, 93),
                (66, 111),
                (194, 108),
                (208, 96),
                (214, 110),
                (228, 105),
                (239, 142),
                (17, 142),
            ],
            0x76985D,
        );
    }
    // Upright leather-lined lid: a deep inset, warm brass bevel and silver clasps.
    polygon(
        canvas,
        &[(48, 8), (208, 8), (216, 16), (203, 78), (54, 78), (40, 16)],
        0x514125,
    );
    polygon(
        canvas,
        &[(49, 9), (207, 9), (213, 16), (201, 76), (56, 76), (43, 16)],
        0xB29545,
    );
    polygon(
        canvas,
        &[(49, 10), (207, 10), (210, 14), (46, 14)],
        0xF3D98A,
    );
    polygon(
        canvas,
        &[(46, 16), (209, 16), (198, 72), (59, 72)],
        0x352420,
    );
    polygon(
        canvas,
        &[(51, 18), (204, 18), (195, 68), (62, 68)],
        0x59332C,
    );
    polygon(
        canvas,
        &[(55, 20), (201, 20), (193, 65), (64, 65)],
        0x693D33,
    );
    polygon(
        canvas,
        &[(58, 23), (198, 23), (191, 62), (66, 62)],
        0x714438,
    );
    polygon(canvas, &[(47, 16), (52, 20), (62, 68), (59, 72)], 0x42261F);
    polygon(
        canvas,
        &[(62, 68), (195, 68), (198, 72), (59, 72)],
        0x97624C,
    );
    boxed(canvas, 89.0, 39.0, 78.0, 23.0, 0x4C2A24);
    boxed(canvas, 92.0, 41.0, 72.0, 18.0, 0x62382E);
    for x in (94..=158).step_by(9) {
        let x = f64::from(x);
        boxed(canvas, x, 43.0, 5.0, 14.0, 0x774B3B);
        boxed(canvas, x, 43.0, 2.0, 12.0, 0x8A5944);
        boxed(canvas, x + 5.0, 44.0, 2.0, 14.0, 0x512E26);
        boxed(canvas, x, 42.0, 4.0, 2.0, 0x9E7052);
    }
    for x in [54, 190] {
        polygon(
            canvas,
            &[(x, 9), (x + 2, 5), (x + 10, 4), (x + 15, 8), (x + 15, 10)],
            0x68716A,
        );
        let x = f64::from(x);
        boxed(canvas, x + 3.0, 6.0, 8.0, 2.0, 0xE8EBDC);
        boxed(canvas, x + 1.0, 9.0, 13.0, 2.0, 0x919C8D);
    }
    // Open lower shell, with taller rear walls and a foreshortened floor.
    polygon(
        canvas,
        &[
            (54, 77),
            (203, 77),
            (230, 132),
            (224, 141),
            (28, 141),
            (24, 132),
        ],
        0x59472B,
    );
    polygon(
        canvas,
        &[(55, 78), (201, 78), (226, 131), (28, 131)],
        0xD1B463,
    );
    polygon(
        canvas,
        &[(57, 81), (199, 81), (219, 127), (35, 127)],
        0x774438,
    );
    polygon(
        canvas,
        &[(60, 83), (196, 83), (211, 119), (43, 119)],
        0x4C302B,
    );
    polygon(
        canvas,
        &[(64, 93), (192, 93), (207, 125), (47, 125)],
        0x857D79,
    );
    polygon(
        canvas,
        &[(60, 83), (64, 93), (47, 125), (35, 127)],
        0x61382D,
    );
    polygon(
        canvas,
        &[(196, 83), (192, 93), (207, 125), (219, 127)],
        0x59332B,
    );
    // Packed cloth, folded map, and teal field notebook.
    polygon(
        canvas,
        &[(62, 96), (118, 96), (111, 109), (55, 109)],
        0xA3B9B7,
    );
    for x in [70, 89, 108] {
        polygon(
            canvas,
            &[(x, 97), (x + 9, 97), (x + 5, 108), (x - 4, 108)],
            0x478AA8,
        );
    }
    polygon(
        canvas,
        &[(59, 111), (116, 110), (126, 127), (47, 127)],
        0x676082,
    );
    polygon(
        canvas,
        &[(61, 112), (112, 112), (119, 124), (53, 124)],
        0x8A81A2,
    );
    polygon(
        canvas,
        &[(122, 95), (175, 96), (186, 122), (116, 122)],
        0xC0C5B7,
    );
    for y in [99.0, 103.0, 107.0, 111.0] {
        boxed(canvas, 128.0, y, 31.0, 1.0, 0x909E97);
    }
    polygon(
        canvas,
        &[(170, 99), (202, 108), (211, 126), (157, 127)],
        0x315978,
    );
    polygon(
        canvas,
        &[(166, 98), (200, 106), (181, 128), (144, 120)],
        0x28565C,
    );
    polygon(
        canvas,
        &[(165, 96), (199, 104), (180, 124), (144, 116)],
        0x468084,
    );
    polygon(
        canvas,
        &[(163, 98), (195, 105), (179, 120), (148, 114)],
        0x548F91,
    );
    polygon(
        canvas,
        &[(172, 102), (184, 105), (181, 108), (169, 105)],
        0xC3D6CC,
    );
    polygon(
        canvas,
        &[(151, 112), (180, 119), (179, 121), (149, 114)],
        0x30646A,
    );
    boxed(canvas, 31.0, 130.0, 191.0, 3.0, 0xF2DA8B);
    polygon(
        canvas,
        &[(30, 134), (224, 134), (221, 139), (33, 139)],
        0xA98B45,
    );
    boxed(canvas, 34.0, 134.0, 185.0, 2.0, 0xD2B566);
    // Back-row balls precede the foreground ball for correct depth ordering.
    for index in [0usize, 2, 1] {
        let (center, baseline) = BALL_CENTERS[index];
        let (tilt, lift) = ball_motion(elapsed, selected == index as i32, reduced_motion);
        let inset = (lift / 2.0).trunc();
        boxed(
            canvas,
            center - 10.0 + inset,
            baseline + 10.0,
            23.0 - inset * 2.0,
            4.0,
            0x42504A,
        );
        boxed(
            canvas,
            center - 6.0 + inset,
            baseline + 9.0,
            16.0 - inset * 2.0,
            6.0,
            0x31433D,
        );
        draw_ball(canvas, at, center, baseline - lift, tilt);
        if selected == index as i32 {
            let (c, tip) = (center as i32, baseline as i32 - 19);
            polygon(
                canvas,
                &[
                    (c - 5, tip - 5),
                    (c + 5, tip - 5),
                    (c + 5, tip - 2),
                    (c + 1, tip + 2),
                    (c - 1, tip + 2),
                    (c - 5, tip - 2),
                ],
                0x352420,
            );
            boxed(
                canvas,
                center - 4.0,
                f64::from(tip) - 4.0,
                8.0,
                2.0,
                0xFFE59B,
            );
            boxed(
                canvas,
                center - 2.0,
                f64::from(tip) - 2.0,
                4.0,
                2.0,
                0xF4C765,
            );
        }
    }
}

/// macOS `drawBall`: a 25-pixel sphere with quantised Lambert light, rotated by `tilt` degrees.
fn draw_ball(canvas: &mut Canvas, at: Place, x: f64, y: f64, tilt: f64) {
    const REDS: [u32; 5] = [0x762E38, 0xAE3540, 0xDA4245, 0xF66058, 0xFF9180];
    const WHITES: [u32; 5] = [0x657C80, 0x98ACA5, 0xC8D5BF, 0xEDF0D6, 0xFFFFEC];
    let angle = tilt * std::f64::consts::PI / 180.0;
    for row in -12i32..=12 {
        for column in -12i32..=12 {
            let distance = f64::from(column * column + row * row) * 225.0 / 144.0;
            if distance > 225.0 {
                continue;
            }
            let (c, r) = (f64::from(column), f64::from(row));
            let u = (c * angle.cos() + r * angle.sin()) * 1.25;
            let v = (-c * angle.sin() + r * angle.cos()) * 1.25;
            let z = (1.0 - distance / 225.0).max(0.0).sqrt();
            let light = (-0.45 * c / 12.0 - 0.55 * r / 12.0 + 0.7 * z).max(0.0);
            let band = v - 3.5 * z;
            let button = u * u + (v - 3.5) * (v - 3.5);
            let shade = if distance > 200.0 {
                if column < 0 && row < 0 {
                    0x63726A
                } else {
                    0x263C3D
                }
            } else if button < 25.0 {
                if button > 14.0 {
                    0x293E40
                } else if button > 7.0 {
                    if v < 3.5 { 0xFFFFFF } else { 0x91AAA7 }
                } else {
                    0xE8F6E7
                }
            } else if band.abs() < 1.7 {
                if light > 0.7 { 0x536A69 } else { 0x293E40 }
            } else if (column + 4) * (column + 4) + (row + 6) * (row + 6) < 5 {
                0xFFF1D7
            } else {
                let level = ((light * 5.0) as usize).min(4);
                if band < 0.0 {
                    REDS[level]
                } else {
                    WHITES[level]
                }
            };
            let (left, top) = ((x + c) * at.scale + at.x, (y + r) * at.scale + at.y);
            canvas.fill_rect(left, top, left + at.scale, top + at.scale, shade);
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    Choosing,
    Preview,
    Submitting,
}

/// macOS `StarterSelectionState`. No Pokémon exists until `confirm` returns one.
#[derive(Clone, Debug, PartialEq)]
pub struct Selection {
    pub index: usize,
    pub phase: Phase,
    pub previewed_at: f64,
    pub confirmation: usize,
}

pub const STARTER_SPECIES: [&str; 3] = ["Bulbasaur", "Charmander", "Squirtle"];

impl Default for Selection {
    fn default() -> Self {
        Selection {
            index: 0,
            phase: Phase::Choosing,
            previewed_at: 0.0,
            confirmation: 0,
        }
    }
}

impl Selection {
    pub fn move_to(&mut self, index: i32) {
        if self.phase == Phase::Choosing {
            self.index = index.clamp(0, 2) as usize;
        }
    }
    pub fn preview(&mut self, time: f64) {
        if self.phase == Phase::Choosing {
            self.phase = Phase::Preview;
            self.confirmation = 0;
            self.previewed_at = time;
        }
    }
    pub fn back(&mut self) {
        if self.phase == Phase::Preview {
            self.phase = Phase::Choosing;
        }
    }
    pub fn move_confirmation(&mut self, index: i32) {
        if self.phase == Phase::Preview {
            self.confirmation = index.clamp(0, 1) as usize;
        }
    }
    /// A deliberate confirmation: half a second after the preview opens, so a double click or second
    /// Enter does not choose by accident.
    pub fn can_confirm(&self, time: f64) -> bool {
        self.phase == Phase::Preview && time.is_finite() && time - self.previewed_at >= 0.5
    }
    pub fn confirm(&mut self, time: f64) -> Option<&'static str> {
        if !self.can_confirm(time) {
            return None;
        }
        self.phase = Phase::Submitting;
        Some(STARTER_SPECIES[self.index])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn selection_follows_the_macos_rules() {
        let mut s = Selection::default();
        s.move_to(5);
        assert_eq!(s.index, 2);
        s.move_to(-1);
        assert_eq!(s.index, 0);
        s.move_to(1);
        s.preview(10.0);
        assert_eq!(s.phase, Phase::Preview);
        s.move_to(2);
        assert_eq!(s.index, 1, "the choice is fixed while previewing");
        assert_eq!(s.confirm(10.3), None, "too soon after the preview opened");
        s.move_confirmation(1);
        assert_eq!(s.confirmation, 1);
        s.back();
        assert_eq!(s.phase, Phase::Choosing);
        s.preview(20.0);
        assert_eq!(s.confirmation, 0);
        assert_eq!(s.confirm(20.5), Some("Charmander"));
        assert_eq!(s.phase, Phase::Submitting);
        assert_eq!(s.confirm(30.0), None);
    }

    #[test]
    fn motion_and_reveal_match_macos() {
        assert_eq!(ball_motion(0.5, false, false), (0.0, 0.0));
        assert_eq!(ball_motion(0.5, true, true), (0.0, 0.0));
        assert_eq!(
            ball_motion(2.0, true, false),
            (0.0, 0.0),
            "pause after 65% of the 2.4 s cycle"
        );
        let (_, lift) = ball_motion(0.78, true, false);
        assert!((lift - 4.0).abs() < 1e-9, "the lift peaks mid-wobble");
        assert_eq!(reveal_fraction(0.0, false), 0.0);
        assert_eq!(reveal_fraction(0.15, false), 0.5);
        assert_eq!(reveal_fraction(1.0, false), 1.0);
        assert_eq!(reveal_fraction(0.0, true), 1.0);
    }

    #[test]
    fn fills_sample_pixel_centres() {
        let mut c = Canvas::new(4, 4, 0);
        c.fill_rect(1.0, 0.0, 3.0, 1.0, 0xFF0000);
        assert_eq!(
            c.pixels[0..4],
            [0, 0xFFFF_0000, 0xFFFF_0000, 0],
            "whole-pixel edges cover fully"
        );
        c.fill_rect(0.0, 1.5, 1.0, 3.0, 0xFFFFFF);
        assert_eq!(
            c.pixels[4], 0x8080_8080,
            "half a pixel is blended at half coverage"
        );
        assert_eq!(c.pixels[8], 0xFFFF_FFFF);
        let mut c = Canvas::new(4, 4, 0);
        c.fill_polygon(&[(0.0, 0.0), (4.0, 0.0), (0.0, 4.0)], 0xABCDEF);
        assert_eq!(
            c.pixels.iter().filter(|&&p| p != 0).count(),
            6,
            "the lower-left triangle of a 4×4 square"
        );
    }

    /// Compares the artwork with the macOS render of the same state (`StarterBriefcaseVisualTests`
    /// `starter-choice-<n>.png`, 512×384 at 1×). Set POKEAILDAY_STARTER_REFERENCE to the folder of those PNGs;
    /// without it this check is skipped.
    #[test]
    fn artwork_matches_the_macos_render() {
        let Some(folder) = std::env::var_os("POKEAILDAY_STARTER_REFERENCE") else {
            return;
        };
        for index in 0..3 {
            let path = std::path::Path::new(&folder).join(format!("starter-choice-{index}.png"));
            let reference = read_png(&path);
            let mut canvas = Canvas::new(512, 284, 0);
            draw_artwork(
                &mut canvas,
                Place {
                    scale: 2.0,
                    x: 0.0,
                    y: 0.0,
                },
                index,
                0.5,
                false,
                true,
            );
            let differing = canvas
                .pixels
                .iter()
                .zip(&reference)
                .filter(|(a, b)| {
                    let channel = |p: u32, s: u32| ((p >> s) & 255) as i32;
                    (0..3).any(|k| (channel(**a, k * 8) - channel(**b, k * 8)).abs() > 8)
                })
                .count();
            eprintln!("choice {index}: {differing} pixels differ from the macOS render");
            assert_eq!(differing, 0, "choice {index}");
        }
    }

    fn read_png(path: &std::path::Path) -> Vec<u32> {
        let mut decoder = png::Decoder::new(std::io::Cursor::new(std::fs::read(path).unwrap()));
        decoder.set_transformations(png::Transformations::normalize_to_color8());
        let mut reader = decoder.read_info().unwrap();
        let mut buffer = vec![0; reader.output_buffer_size().unwrap()];
        let info = reader.next_frame(&mut buffer).unwrap();
        let channels = info.line_size / info.width as usize;
        (0..284usize)
            .flat_map(|y| (0..512usize).map(move |x| (y, x)))
            .map(|(y, x)| {
                let p = &buffer[y * info.line_size + x * channels..];
                0xFF00_0000 | u32::from(p[0]) << 16 | u32::from(p[1]) << 8 | u32::from(p[2])
            })
            .collect()
    }
}
