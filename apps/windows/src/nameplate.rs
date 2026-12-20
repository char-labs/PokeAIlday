//! macOS `PetNameplate` and `PetView.desktopPet`: the desktop pet's picture with the name (Galmuri9 pixel art,
//! white with a 1-pixel ink outline) and the EXP bar under its feet, composed into one bitmap so the window
//! keeps a single picture. Sizes are in macOS pet points; each part lands on whole screen pixels.

use crate::sprite::Bitmap;
use ab_glyph::{Font, FontRef, PxScale, ScaleFont, point};

const INK: [u8; 4] = [0x40, 0x3D, 0x33, 255]; // HGSS.ink, BGRA
const WHITE: [u8; 4] = [255, 255, 255, 255];
const BAR_TRACK: [u8; 4] = [0x7A, 0x7A, 0x7A, 255]; // Color(white: 0.48)
const BAR_FILL: [u8; 4] = [224, 112, 48, 255]; // rgb(48, 112, 224)
/// `PetNameplate.barWidth`, `barHeight`, `footGap`, and the 1-point gap between name and bar.
const BAR_WIDTH: u32 = 52;
const BAR_HEIGHT: u32 = 4;
const FOOT_GAP: f64 = 4.0;
/// Points per Galmuri9 font pixel (`PetNameplate.namePixel`).
pub const NAME_PIXEL: f64 = 0.8;

/// The name in Galmuri9 at 10 px, one bitmap pixel per font pixel, no anti-aliasing, cropped to its visible
/// outline (`PetNameplate.nameImage`): the font's side bearings would set it off the pet's centre.
/// `None` for an empty name or an unreadable font.
pub fn name_image(galmuri9: &[u8], name: &str) -> Option<Bitmap> {
    let image = glyphs(galmuri9, name, WHITE, Some(INK))?;
    let (width, height) = (image.width as usize, image.height as usize);
    let column_has_ink = |x: usize| (0..height).any(|y| image.pixels[(y * width + x) * 4 + 3] > 0);
    let left = (0..width).find(|&x| column_has_ink(x))?;
    let right = (0..width).rev().find(|&x| column_has_ink(x))?;
    let pixels = (0..height)
        .flat_map(|y| {
            image.pixels[(y * width + left) * 4..(y * width + right + 1) * 4]
                .iter()
                .copied()
        })
        .collect();
    Some(Bitmap {
        width: (right - left + 1) as u32,
        height: image.height,
        pixels,
    })
}

/// `name` in Galmuri9 at 10 px on the font's own pixel grid, in `fill` with an optional 1-pixel `outline`,
/// cropped to its ink rows. A pixel font drawn larger is these pixels enlarged, as Core Text draws it.
pub fn glyphs(
    galmuri9: &[u8],
    name: &str,
    fill: [u8; 4],
    outline: Option<[u8; 4]>,
) -> Option<Bitmap> {
    let font = FontRef::try_from_slice(galmuri9).ok()?;
    if name.is_empty() {
        return None;
    }
    let units = font.units_per_em().unwrap_or(1000.0);
    let scaled = font.as_scaled(PxScale::from(10.0 * font.height_unscaled() / units));
    let advance: f32 = name
        .chars()
        .map(|c| scaled.h_advance(scaled.glyph_id(c)))
        .sum();
    let (width, height) = (
        advance.ceil() as usize + 2,
        (scaled.ascent() - scaled.descent()).ceil() as usize + 2,
    );
    let mut glyphs = vec![false; width * height];
    let mut pen = 1.0;
    for c in name.chars() {
        let id = scaled.glyph_id(c);
        let glyph = id.with_scale_and_position(scaled.scale, point(pen, 1.0 + scaled.ascent()));
        if let Some(outline) = font.outline_glyph(glyph) {
            let bounds = outline.px_bounds();
            outline.draw(|gx, gy, v| {
                let (x, y) = (
                    bounds.min.x as i64 + i64::from(gx),
                    bounds.min.y as i64 + i64::from(gy),
                );
                if v >= 0.5 && x >= 0 && y >= 0 && (x as usize) < width && (y as usize) < height {
                    glyphs[y as usize * width + x as usize] = true;
                }
            });
        }
        pen += scaled.h_advance(id);
    }
    let at = |x: i64, y: i64| {
        x >= 0
            && y >= 0
            && (x as usize) < width
            && (y as usize) < height
            && glyphs[y as usize * width + x as usize]
    };
    let mut pixels = vec![0u8; width * height * 4];
    for y in 0..height as i64 {
        for x in 0..width as i64 {
            let edge = at(x - 1, y) || at(x + 1, y) || at(x, y - 1) || at(x, y + 1);
            let colour = match outline {
                _ if at(x, y) => fill,
                Some(ink) if edge => ink,
                _ => continue,
            };
            let i = (y as usize * width + x as usize) * 4;
            pixels[i..i + 4].copy_from_slice(&colour);
        }
    }
    let row_has_ink = |y: usize| {
        pixels[y * width * 4..(y + 1) * width * 4]
            .chunks(4)
            .any(|p| p[3] > 0)
    };
    let top = (0..height).find(|&y| row_has_ink(y))?;
    let bottom = (0..height).rev().find(|&y| row_has_ink(y))?;
    Some(Bitmap {
        width: width as u32,
        height: (bottom - top + 1) as u32,
        pixels: pixels[top * width * 4..(bottom + 1) * width * 4].to_vec(),
    })
}

/// What goes under the pet.
pub struct Plate<'a> {
    pub name: Option<&'a Bitmap>,
    /// EXP progress inside the level, 0...1 (`HGSSBattleHUDMetrics.experienceFraction`), or `None` when hidden.
    pub experience: Option<f64>,
}

/// macOS `PetPixelGrid.unit` with the Windows rule (whole pixels, at least one) for `design` points.
pub fn pixels(design: f64, pixels_per_point: f64) -> u32 {
    (design * pixels_per_point).round().max(1.0) as u32
}

/// The sprite enlarged `sprite_pixels` times with the plate centred `FOOT_GAP` points under its lowest opaque row.
pub fn compose(
    sprite: &Bitmap,
    sprite_pixels: u32,
    pixels_per_point: f64,
    plate: &Plate,
) -> Bitmap {
    let sprite = sprite.scaled(sprite_pixels);
    let name = plate
        .name
        .map(|n| n.scaled(pixels(NAME_PIXEL, pixels_per_point)));
    let unit = pixels(1.0, pixels_per_point);
    let bar = plate.experience.map(|e| bar(e, unit));
    if name.is_none() && bar.is_none() {
        return sprite;
    }
    let width = [Some(&sprite), name.as_ref(), bar.as_ref()]
        .into_iter()
        .flatten()
        .map(|b| b.width)
        .max()
        .unwrap_or(0);
    let feet = sprite.height - sprite.empty_rows_below();
    let mut y = feet + pixels(FOOT_GAP, pixels_per_point);
    let mut parts = vec![(&sprite, 0)];
    if let Some(name) = &name {
        parts.push((name, y));
        y += name.height + unit;
    }
    if let Some(bar) = &bar {
        parts.push((bar, y));
        y += bar.height;
    }
    let height = y.max(sprite.height);
    let mut out = Bitmap {
        width,
        height,
        pixels: vec![0; (width * height * 4) as usize],
    };
    for (part, top) in parts {
        let left = (width - part.width) / 2;
        for row in 0..part.height {
            let from = (row * part.width * 4) as usize;
            let to = (((top + row) * width + left) * 4) as usize;
            for (target, source) in out.pixels[to..to + (part.width * 4) as usize]
                .as_chunks_mut::<4>()
                .0
                .iter_mut()
                .zip(
                    part.pixels[from..from + (part.width * 4) as usize]
                        .as_chunks::<4>()
                        .0
                        .iter(),
                )
            {
                if source[3] > 0 {
                    target.copy_from_slice(source);
                }
            }
        }
    }
    out
}

/// `PetExperienceGauge` at rest: an ink frame, a grey track and the blue fill in whole `unit`s.
pub fn bar(fraction: f64, unit: u32) -> Bitmap {
    let (w, h) = (BAR_WIDTH * unit, BAR_HEIGHT * unit);
    let filled = ((f64::from(BAR_WIDTH - 2)) * fraction.clamp(0.0, 1.0)).floor() as u32 * unit;
    let mut pixels = Vec::with_capacity((w * h * 4) as usize);
    for y in 0..h {
        for x in 0..w {
            let inside = x >= unit && x < w - unit && y >= unit && y < h - unit;
            pixels.extend_from_slice(match () {
                _ if !inside => &INK,
                _ if x - unit < filled => &BAR_FILL,
                _ => &BAR_TRACK,
            });
        }
    }
    Bitmap {
        width: w,
        height: h,
        pixels,
    }
}

/// The opaque bounding box's size, for sizing the mini icon against the regular sprite.
pub fn visible_size(bitmap: &Bitmap) -> (u32, u32) {
    let (mut left, mut right, mut top, mut bottom) = (u32::MAX, 0, u32::MAX, 0);
    for (i, p) in bitmap.pixels.as_chunks::<4>().0.iter().enumerate() {
        if p[3] > 0 {
            let (x, y) = (i as u32 % bitmap.width, i as u32 / bitmap.width);
            (left, right, top, bottom) = (left.min(x), right.max(x), top.min(y), bottom.max(y));
        }
    }
    if left > right {
        (0, 0)
    } else {
        (right - left + 1, bottom - top + 1)
    }
}

/// macOS `DesktopPetLayout.halfSizeScale`: the mini icon at most half the regular sprite's visible size, in
/// screen pixels per icon pixel.
pub fn mini_pixels(regular: &Bitmap, regular_pixels: f64, icon: &Bitmap) -> f64 {
    let (rw, rh) = visible_size(regular);
    let (iw, ih) = visible_size(icon);
    if iw == 0 || ih == 0 {
        return 1.0;
    }
    let half = (f64::from(rw) / (2.0 * f64::from(iw)))
        .min(f64::from(rh) / (2.0 * f64::from(ih)))
        .min(1.0);
    let pixels = regular_pixels * half;
    if pixels >= 1.5 {
        pixels.round()
    } else {
        pixels
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn block(width: u32, height: u32) -> Bitmap {
        Bitmap {
            width,
            height,
            pixels: [10, 20, 30, 255].repeat((width * height) as usize),
        }
    }

    #[test]
    fn the_bar_fills_whole_units_inside_its_frame() {
        let b = bar(0.5, 2);
        assert_eq!((b.width, b.height), (104, 8));
        let at = |x: u32, y: u32| &b.pixels[((y * b.width + x) * 4) as usize..][..4];
        assert_eq!(at(0, 0), INK);
        assert_eq!(at(2, 2), BAR_FILL);
        assert_eq!(at(2 + 25 * 2 - 1, 2), BAR_FILL);
        assert_eq!(at(2 + 25 * 2, 2), BAR_TRACK);
        assert_eq!(at(103, 7), INK);
    }

    #[test]
    fn the_plate_sits_under_the_feet_and_is_centred() {
        // A 10×6 sprite with two empty rows under the feet, doubled: feet at row 8.
        let mut sprite = block(10, 6);
        for p in sprite.pixels[10 * 4 * 4..]
            .as_chunks_mut::<4>()
            .0
            .iter_mut()
        {
            p.copy_from_slice(&[0; 4]);
        }
        let name = block(5, 3);
        let out = compose(
            &sprite,
            2,
            1.0,
            &Plate {
                name: Some(&name),
                experience: Some(0.0),
            },
        );
        // Bar 52 wide sets the width; name 4 px under the feet (row 12), bar after 3 + 1 rows.
        assert_eq!(out.width, 52);
        assert_eq!(out.height, 8 + 4 + 3 + 1 + 4);
        let alpha = |x: u32, y: u32| out.pixels[((y * out.width + x) * 4 + 3) as usize];
        assert_eq!(alpha(16, 0), 255); // sprite starts at (52 - 20) / 2
        assert_eq!(alpha(15, 0), 0);
        assert_eq!(alpha(24, 12), 255); // name starts at (52 - 5) / 2 = 23
        assert_eq!(alpha(22, 12), 0);
        assert_eq!(alpha(0, 16), 255);
    }

    #[test]
    fn hiding_both_keeps_the_plain_sprite() {
        let sprite = block(3, 2);
        let out = compose(
            &sprite,
            3,
            1.0,
            &Plate {
                name: None,
                experience: None,
            },
        );
        assert_eq!(out, sprite.scaled(3));
    }

    #[test]
    fn the_mini_icon_is_at_most_half_the_sprite() {
        // A 40×40 sprite at 2 px is 80 px; a 20×20 icon at 2 px is 40 px, half of it.
        assert_eq!(mini_pixels(&block(40, 40), 2.0, &block(20, 20)), 2.0);
        // A 20×20 sprite (40 px) leaves 20 px for the icon: 1 px per icon pixel.
        assert_eq!(mini_pixels(&block(20, 20), 2.0, &block(20, 20)), 1.0);
        // Never larger than the sprite's own pixel size.
        assert_eq!(mini_pixels(&block(80, 80), 2.0, &block(20, 20)), 2.0);
    }

    #[test]
    fn names_render_as_white_pixels_with_an_ink_outline() {
        let font = std::fs::read(
            std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../macos/Projects/App/Resources/Fonts/Galmuri9.ttf"),
        )
        .expect("Galmuri9 in the checkout");
        let image = name_image(&font, "파이리").expect("an image");
        assert!(
            image.height <= 12 && image.width > 20,
            "{}x{}",
            image.width,
            image.height
        );
        let colours: std::collections::HashSet<_> = image
            .pixels
            .as_chunks::<4>()
            .0
            .iter()
            .filter(|p| p[3] > 0)
            .map(|p| [p[0], p[1], p[2]])
            .collect();
        assert_eq!(colours.len(), 2, "only white and ink, no anti-aliasing");
        assert!(name_image(&font, "").is_none());
    }
    /// macOS `PetNameplate.nameImage("파이리")`, rendered with Core Text (2026-12-12): W white, I ink.
    #[test]
    fn the_name_matches_the_macos_render() {
        let font = std::fs::read(
            std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../macos/Projects/App/Resources/Fonts/Galmuri9.ttf"),
        )
        .expect("Galmuri9 in the checkout");
        let image = name_image(&font, "파이리").expect("an image");
        let rows: Vec<String> = (0..image.height)
            .map(|y| {
                (0..image.width)
                    .map(
                        |x| match &image.pixels[((y * image.width + x) * 4) as usize..][..4] {
                            [_, _, _, 0] => '.',
                            [255, ..] => 'W',
                            _ => 'I',
                        },
                    )
                    .collect()
            })
            .collect();
        let macos = [
            ".IIIIII.I...III...I..IIIII..I.",
            "IWWWWWWIWI.IWWWI.IWIIWWWWWIIWI",
            ".IWIIWIIWIIWIIIWIIWI.IIIIWIIWI",
            ".IWIIWIIWIIWI.IWIIWI.IIIIWIIWI",
            ".IWIIWIIWIIWI.IWIIWIIWWWWWIIWI",
            ".IWIIWIIWWIWI.IWIIWIIWIIII.IWI",
            ".IWIIWIIWIIWI.IWIIWIIWI....IWI",
            ".IWIIWIIWIIWIIIWIIWIIWIIII.IWI",
            "IWWWWWWIWI.IWWWI.IWIIWWWWWIIWI",
            ".IIIIIIIWI..III..IWI.IIIII.IWI",
            "........I.........I.........I.",
        ];
        assert_eq!(rows, macos);
    }

    /// `nameBitmapHasNoEmptySideColumns`: the first and last columns hold ink.
    #[test]
    fn the_name_has_no_empty_side_columns() {
        let font = std::fs::read(
            std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../macos/Projects/App/Resources/Fonts/Galmuri9.ttf"),
        )
        .expect("Galmuri9 in the checkout");
        for name in ["이상해씨", "리자드", "아보크", "Bulbasaur"] {
            let image = name_image(&font, name).expect("an image");
            let inked = |x: u32| {
                (0..image.height)
                    .any(|y| image.pixels[((y * image.width + x) * 4 + 3) as usize] > 0)
            };
            assert!(inked(0) && inked(image.width - 1), "{name}");
        }
    }
}
