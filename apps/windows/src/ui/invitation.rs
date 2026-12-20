//! macOS `StarterInvitationView`: the small open briefcase on the desktop with "첫 포켓몬 고르기", in a
//! 180×136 window where the pet will stand. It floats up to 3 points and back every 4 seconds; the caller
//! stops the frame timer when the display sleeps, the session locks or reduced motion is on.

use super::text::{self, Face, Fonts, Style};
use crate::briefcase::{Place, draw_artwork};
use crate::canvas::{Canvas, Image, over};
use crate::l10n::Language;

pub const SIZE: (f64, f64) = (180.0, 136.0);

/// `(1 - cos(t·π/2)) · 1.5`.
pub fn lift(elapsed: f64, reduced_motion: bool) -> f64 {
    if reduced_motion {
        0.0
    } else {
        (1.0 - (elapsed * std::f64::consts::FRAC_PI_2).cos()) * 1.5
    }
}

/// Separable Gaussian blur of an alpha channel (`sigma` in device pixels).
fn gaussian(alpha: &[f64], width: usize, height: usize, sigma: f64) -> Vec<f64> {
    if sigma <= 0.0 {
        return alpha.to_vec();
    }
    let reach = (sigma * 3.0).ceil() as i64;
    let kernel: Vec<f64> = (-reach..=reach)
        .map(|i| (-(i * i) as f64 / (2.0 * sigma * sigma)).exp())
        .collect();
    let total: f64 = kernel.iter().sum();
    let pass = |source: &[f64], horizontal: bool| -> Vec<f64> {
        let mut out = vec![0.0; source.len()];
        for y in 0..height as i64 {
            for x in 0..width as i64 {
                let mut sum = 0.0;
                for (j, weight) in kernel.iter().enumerate() {
                    let d = j as i64 - reach;
                    let (sx, sy) = if horizontal { (x + d, y) } else { (x, y + d) };
                    if sx >= 0 && sy >= 0 && sx < width as i64 && sy < height as i64 {
                        sum += source[(sy * width as i64 + sx) as usize] * weight;
                    }
                }
                out[(y * width as i64 + x) as usize] = sum / total;
            }
        }
        out
    };
    pass(&pass(alpha, true), false)
}

/// `.shadow(color: black.opacity(opacity), radius:, x:, y:)` under `layer`. A Gaussian with sigma = radius
/// fits the macOS render best (measured 2026-12-12). Fractional offsets are interpolated.
fn with_shadow(layer: &Canvas, opacity: f64, radius: f64, (dx, dy): (f64, f64), k: f64) -> Canvas {
    let (w, h) = (layer.width as usize, layer.height as usize);
    let alpha: Vec<f64> = layer
        .pixels
        .iter()
        .map(|p| f64::from(p >> 24) / 255.0)
        .collect();
    let blurred = gaussian(&alpha, w, h, radius * k);
    let sample = |x: f64, y: f64| -> f64 {
        let (x0, y0) = (x.floor(), y.floor());
        let (fx, fy) = (x - x0, y - y0);
        let at = |xi: f64, yi: f64| {
            if xi < 0.0 || yi < 0.0 || xi >= w as f64 || yi >= h as f64 {
                0.0
            } else {
                blurred[yi as usize * w + xi as usize]
            }
        };
        at(x0, y0) * (1.0 - fx) * (1.0 - fy)
            + at(x0 + 1.0, y0) * fx * (1.0 - fy)
            + at(x0, y0 + 1.0) * (1.0 - fx) * fy
            + at(x0 + 1.0, y0 + 1.0) * fx * fy
    };
    let mut out = Canvas::new(layer.width, layer.height, 0);
    for y in 0..h {
        for x in 0..w {
            let a = (sample(x as f64 - dx * k, y as f64 - dy * k) * opacity * 255.0)
                .round()
                .clamp(0.0, 255.0) as u32;
            out.pixels[y * w + x] = over(layer.pixels[y * w + x], a << 24);
        }
    }
    out
}

/// The whole 180×136 picture on a transparent canvas.
pub fn draw(
    fonts: &Fonts,
    language: Language,
    elapsed: f64,
    reduced_motion: bool,
    k: f64,
) -> Canvas {
    draw_with(fonts, language, None, elapsed, reduced_motion, k)
}

/// `draw` with Johto on: `cases` (the 640×360 two-case picture) fits the 160×89 frame in place of the
/// briefcase; without it (no private-assets) the briefcase stays.
pub fn draw_with(
    fonts: &Fonts,
    language: Language,
    cases: Option<&Image>,
    elapsed: f64,
    reduced_motion: bool,
    k: f64,
) -> Canvas {
    let (width, height) = ((SIZE.0 * k).round() as u32, (SIZE.1 * k).round() as u32);
    let label = language.s("첫 포켓몬 고르기");
    let style = Style::new(Face::Regular, 14.0, super::hgss::WHITE);
    let label_height = fonts.line_height(Face::Regular, 14.0);
    let top = ((SIZE.1 - (89.0 + 6.0 + label_height)) / 2.0).round();
    let lift = lift(elapsed, reduced_motion);

    // The briefcase at 0.3125× in a 160×89 frame (its 88.75-point height centred), with its shadow.
    let mut art = Canvas::new(width, height, 0);
    let scale = 0.625 * k;
    // When the art lands on whole screen pixels (the app's `k`), it also moves by whole pixels, so the bob
    // never resamples it.
    let snap = |v: f64| if scale.fract() == 0.0 { v.round() } else { v };
    let place = Place {
        scale,
        x: snap(10.0 * k),
        y: snap((top + 0.125 - lift) * k),
    };
    match cases {
        Some(image) if image.width > 0 && image.height > 0 => {
            let fit = (160.0 / f64::from(image.width)).min(89.0 / f64::from(image.height));
            let (w, h) = (f64::from(image.width) * fit, f64::from(image.height) * fit);
            let at = (
                (10.0 + (160.0 - w) / 2.0) * k,
                (top - lift + (89.0 - h) / 2.0) * k,
            );
            art.draw_picture(image, at, (w * k, h * k), 1.0);
        }
        _ => draw_artwork(&mut art, place, 0, elapsed, reduced_motion, false),
    }
    let art = with_shadow(
        &art,
        0.28 - lift * 0.02,
        3.0 + lift / 2.0,
        (1.0, 3.0 + lift),
        k,
    );

    // The label: white, then three shadows, each under everything drawn so far.
    let mut label_layer = Canvas::new(width, height, 0);
    let x = (SIZE.0 - fonts.width(style, &label)) / 2.0;
    text::draw(
        fonts,
        &mut label_layer,
        style,
        &label,
        (x, top + 89.0 + 6.0),
        k,
        1.0,
    );
    let label_layer = with_shadow(&label_layer, 1.0, 1.0, (-1.0, -1.0), k);
    let label_layer = with_shadow(&label_layer, 1.0, 1.0, (1.0, 1.0), k);
    let label_layer = with_shadow(&label_layer, 0.8, 2.0, (0.0, 2.0), k);

    let mut canvas = art;
    for (target, source) in canvas.pixels.iter_mut().zip(&label_layer.pixels) {
        *target = over(*source, *target);
    }
    canvas
}

#[cfg(test)]
mod tests {
    #[test]
    fn lift_floats_one_and_a_half_points() {
        assert_eq!(super::lift(0.0, false), 0.0);
        assert!((super::lift(2.0, false) - 3.0).abs() < 1e-9);
        assert_eq!(super::lift(2.0, true), 0.0);
    }
}
