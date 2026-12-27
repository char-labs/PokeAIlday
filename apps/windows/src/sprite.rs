//! The desktop pet's picture: the first frame of `PokemonSprites/<dex>.png` + `<dex>.json`,
//! as macOS `PokemonSpriteLoader` uses it. Only that frame is kept; the sheet is dropped after decoding.

use serde::Deserialize;
use std::io::Cursor;

/// Premultiplied BGRA, top-down rows: the layout `UpdateLayeredWindow` takes.
#[derive(Debug, PartialEq, Eq)]
pub struct Bitmap {
    pub width: u32,
    pub height: u32,
    pub pixels: Vec<u8>,
}

#[derive(Deserialize)]
struct Sheet {
    textures: Option<Vec<Texture>>,
    frames: Option<Vec<Frame>>,
}

#[derive(Deserialize)]
struct Texture {
    frames: Vec<Frame>,
}

#[derive(Deserialize)]
struct Frame {
    frame: Rect,
}

#[derive(Deserialize, Clone, Copy)]
struct Rect {
    x: u32,
    y: u32,
    w: u32,
    h: u32,
}

/// Reads `<key>.png` and `<key>.json` from `folder`, the key a dex number or `unown::file_key`. `None` when
/// either is missing or unreadable.
pub fn load(folder: &std::path::Path, key: impl std::fmt::Display) -> Option<Bitmap> {
    let read =
        |extension: &str| crate::assets::read(folder.join(format!("{key}.{extension}"))).ok();
    first_frame(&read("png")?, &read("json")?)
}

pub fn first_frame(png_bytes: &[u8], sheet_json: &[u8]) -> Option<Bitmap> {
    let sheet: Sheet = serde_json::from_slice(sheet_json).ok()?;
    let rect = match (&sheet.textures, &sheet.frames) {
        (Some(t), _) if !t.is_empty() => t[0].frames.first()?.frame,
        (_, Some(f)) => f.first()?.frame,
        _ => return None,
    };
    crop(png_bytes, rect.x, rect.y, rect.w, rect.h)
}

/// Reads the `width`×`height` region at (`x`, `y`) of a PNG file, e.g. one pose of an `HGSSPokemonEntry` sheet.
pub fn load_region(
    path: &std::path::Path,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) -> Option<Bitmap> {
    crop(&crate::assets::read(path).ok()?, x, y, width, height)
}

/// A whole PNG, premultiplied.
pub fn load_png(path: &std::path::Path) -> Option<Bitmap> {
    let bytes = crate::assets::read(path).ok()?;
    if path.extension().is_some_and(|e| e == "webp") {
        return decode_webp(&bytes);
    }
    let info = png::Decoder::new(Cursor::new(&bytes))
        .read_info()
        .ok()?
        .info()
        .clone();
    crop(&bytes, 0, 0, info.width, info.height)
}

/// Lossless WebP (the starter case plates, private-assets `744451e`) as premultiplied BGRA.
fn decode_webp(bytes: &[u8]) -> Option<Bitmap> {
    let mut decoder = image_webp::WebPDecoder::new(Cursor::new(bytes)).ok()?;
    let (width, height) = decoder.dimensions();
    let channels = if decoder.has_alpha() { 4 } else { 3 };
    let mut buffer = vec![0; decoder.output_buffer_size()?];
    decoder.read_image(&mut buffer).ok()?;
    let mut pixels = Vec::with_capacity(width as usize * height as usize * 4);
    for p in buffer.chunks_exact(channels) {
        let a = if channels == 4 { p[3] } else { 255 };
        let premultiply = |c: u8| ((u16::from(c) * u16::from(a) + 127) / 255) as u8;
        pixels.extend_from_slice(&[premultiply(p[2]), premultiply(p[1]), premultiply(p[0]), a]);
    }
    Some(Bitmap {
        width,
        height,
        pixels,
    })
}

fn crop(png_bytes: &[u8], x: u32, y: u32, w: u32, h: u32) -> Option<Bitmap> {
    let rect = Rect { x, y, w, h };
    let mut decoder = png::Decoder::new(Cursor::new(png_bytes));
    decoder.set_transformations(png::Transformations::normalize_to_color8());
    let mut reader = decoder.read_info().ok()?;
    let mut buffer = vec![0; reader.output_buffer_size()?];
    let info = reader.next_frame(&mut buffer).ok()?;
    let channels = match info.color_type {
        png::ColorType::Rgba => 4,
        png::ColorType::Rgb => 3,
        png::ColorType::GrayscaleAlpha => 2,
        png::ColorType::Grayscale => 1,
        png::ColorType::Indexed => return None,
    };
    if rect.w == 0 || rect.h == 0 || rect.x + rect.w > info.width || rect.y + rect.h > info.height {
        return None;
    }
    let mut pixels = Vec::with_capacity((rect.w * rect.h * 4) as usize);
    for row in rect.y..rect.y + rect.h {
        for column in rect.x..rect.x + rect.w {
            let at = row as usize * info.line_size + column as usize * channels;
            let p = &buffer[at..at + channels];
            let (r, g, b, a) = match channels {
                4 => (p[0], p[1], p[2], p[3]),
                3 => (p[0], p[1], p[2], 255),
                2 => (p[0], p[0], p[0], p[1]),
                _ => (p[0], p[0], p[0], 255),
            };
            let premultiply = |c: u8| ((u16::from(c) * u16::from(a) + 127) / 255) as u8;
            pixels.extend_from_slice(&[premultiply(b), premultiply(g), premultiply(r), a]);
        }
    }
    Some(Bitmap {
        width: rect.w,
        height: rect.h,
        pixels,
    })
}

/// `EvolutionSpriteSizing.scale`: the shrink applied to a pet sprite fitted into `canvas`, so a species never looks
/// bigger than its evolution. `chain` holds (width, height, opaque pixels) of the species, then of each level
/// evolution; it stops at the first picture that did not load.
pub fn evolution_scale(chain: &[(f64, f64, f64)], canvas: (f64, f64)) -> f64 {
    let areas = |&(w, h, opaque): &(f64, f64, f64)| {
        (w > 0.0 && h > 0.0 && opaque > 0.0).then(|| {
            let fit = (canvas.0 / w).min(canvas.1 / h);
            (w * h * fit * fit, opaque * fit * fit, fit)
        })
    };
    let Some(source) = chain.first().and_then(areas) else {
        return 1.0;
    };
    let native = (canvas.0.min(canvas.1) / 96.0 / source.2).min(1.0);
    let Some(target) = chain.get(1).and_then(areas) else {
        return native;
    };
    let evolved = evolution_scale(&chain[1..], canvas);
    let factor = evolved * evolved / 1.10;
    native
        .min((target.0 * factor / source.0).sqrt())
        .min((target.1 * factor / source.1).sqrt())
}

impl Bitmap {
    /// A `side`×`side` square for a notification icon: the opaque bounds, enlarged by the largest whole factor
    /// that fits (sharp pixels) or shrunk to fit when larger, centred, in straight (not premultiplied) BGRA as icons take it.
    pub fn icon(&self, side: u32) -> Vec<u8> {
        let mut out = vec![0u8; (side * side * 4) as usize];
        let opaque = |x: u32, y: u32| self.pixels[((y * self.width + x) * 4 + 3) as usize] > 0;
        let (mut left, mut top, mut right, mut bottom) = (self.width, self.height, 0, 0);
        for y in 0..self.height {
            for x in 0..self.width {
                if opaque(x, y) {
                    (left, top) = (left.min(x), top.min(y));
                    (right, bottom) = (right.max(x + 1), bottom.max(y + 1));
                }
            }
        }
        if right <= left || side == 0 {
            return out;
        }
        let (w, h) = (right - left, bottom - top);
        // Small pictures grow by a whole factor; larger ones shrink to fit, nearest pixel.
        let big = w.max(h);
        let (out_w, out_h) = if big <= side {
            (w * (side / big), h * (side / big))
        } else {
            ((w * side / big).max(1), (h * side / big).max(1))
        };
        let (x0, y0) = (
            (side as i64 - out_w as i64) / 2,
            (side as i64 - out_h as i64) / 2,
        );
        for y in 0..side {
            for x in 0..side {
                let (sx, sy) = (x as i64 - x0, y as i64 - y0);
                if sx < 0 || sy < 0 {
                    continue;
                }
                let (sx, sy) = (sx as u32, sy as u32);
                if sx >= out_w || sy >= out_h {
                    continue;
                }
                let (sx, sy) = (
                    left + (2 * sx + 1) * w / (2 * out_w),
                    top + (2 * sy + 1) * h / (2 * out_h),
                );
                let at = ((sy * self.width + sx) * 4) as usize;
                let p = &self.pixels[at..at + 4];
                let a = p[3];
                let straight = |c: u8| {
                    if a == 0 {
                        0
                    } else {
                        ((u16::from(c) * 255 + u16::from(a) / 2) / u16::from(a)).min(255) as u8
                    }
                };
                let to = ((y * side + x) * 4) as usize;
                out[to..to + 4].copy_from_slice(&[
                    straight(p[0]),
                    straight(p[1]),
                    straight(p[2]),
                    a,
                ]);
            }
        }
        out
    }

    /// Nearest-neighbour enlargement, so the pixel art stays sharp.
    pub fn scaled(&self, factor: u32) -> Bitmap {
        let factor = factor.max(1);
        let (width, height) = (self.width * factor, self.height * factor);
        let mut pixels = Vec::with_capacity((width * height * 4) as usize);
        for row in 0..height {
            let source_row = (row / factor * self.width * 4) as usize;
            for column in 0..width {
                let at = source_row + (column / factor * 4) as usize;
                pixels.extend_from_slice(&self.pixels[at..at + 4]);
            }
        }
        Bitmap {
            width,
            height,
            pixels,
        }
    }

    /// Rows of transparent pixels under the feet, so the pet can stand on the window's lower edge.
    pub fn empty_rows_below(&self) -> u32 {
        let row_bytes = (self.width * 4) as usize;
        self.pixels
            .chunks(row_bytes)
            .rev()
            .take_while(|row| row.iter().skip(3).step_by(4).all(|&a| a == 0))
            .count() as u32
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_notification_icon_fills_the_square_with_the_opaque_pixels() {
        // A 2x1 opaque pair (half-alpha red, white) in a 6x4 transparent picture.
        let mut pixels = vec![0u8; 6 * 4 * 4];
        pixels[(6 + 2) * 4..(6 + 2) * 4 + 4].copy_from_slice(&[0, 0, 64, 128]);
        pixels[(6 + 3) * 4..(6 + 3) * 4 + 4].copy_from_slice(&[255, 255, 255, 255]);
        let icon = Bitmap {
            width: 6,
            height: 4,
            pixels,
        }
        .icon(8);
        let at = |x: usize, y: usize| &icon[(y * 8 + x) * 4..(y * 8 + x) * 4 + 4];
        // Factor 4: the pair spans x 0..8, rows 2..6.
        assert_eq!(at(0, 2), &[0, 0, 128, 128]);
        assert_eq!(at(3, 5), &[0, 0, 128, 128]);
        assert_eq!(at(4, 2), &[255, 255, 255, 255]);
        assert_eq!(at(0, 1), &[0, 0, 0, 0]);
        assert_eq!(at(7, 6), &[0, 0, 0, 0]);
    }

    /// A sprite larger than the icon is shrunk to fit, not cut to its middle (Charmeleon's 50 px in 32 px).
    #[test]
    fn a_large_picture_shrinks_into_the_notification_icon() {
        // A fully opaque 4x4 picture: columns red, black, black, green.
        let column = [
            [0, 0, 255, 255],
            [0, 0, 0, 255],
            [0, 0, 0, 255],
            [0, 255, 0, 255],
        ];
        let pixels: Vec<u8> = (0..4).flat_map(|_| column.concat()).collect();
        let icon = Bitmap {
            width: 4,
            height: 4,
            pixels,
        }
        .icon(2);
        // Every second column from the whole width; the middle crop gave black, black.
        let row = [[0, 0, 0, 255], [0, 255, 0, 255]].concat();
        assert_eq!(icon, [row.clone(), row].concat());
    }

    use super::*;

    #[test]
    fn a_species_never_outgrows_its_evolution() {
        let canvas = (160.0, 160.0);
        // Small pictures keep their pixels: 48 px fits 160 at 3.33×, the native size is 160 / 96.
        assert!((evolution_scale(&[(48.0, 48.0, 900.0)], canvas) - 0.5).abs() < 1e-9);
        assert_eq!(evolution_scale(&[(200.0, 200.0, 900.0)], canvas), 1.0);
        // A larger, fuller first stage shrinks to 1/1.1 of its evolution's area.
        let scale = evolution_scale(&[(96.0, 96.0, 4000.0), (96.0, 96.0, 2000.0)], canvas);
        assert!((scale - (0.5f64 / 1.1).sqrt()).abs() < 1e-9);
        assert_eq!(evolution_scale(&[], canvas), 1.0);
    }

    /// A 3×2 RGBA sheet: one opaque red pixel at (1, 0), one half-transparent white at (2, 1).
    fn sheet_png() -> Vec<u8> {
        let mut out = Vec::new();
        let mut encoder = png::Encoder::new(&mut out, 3, 2);
        encoder.set_color(png::ColorType::Rgba);
        let mut writer = encoder.write_header().unwrap();
        #[rustfmt::skip]
        writer.write_image_data(&[
            0, 0, 0, 0,   255, 0, 0, 255,   0, 0, 0, 0,
            0, 0, 0, 0,   0, 0, 0, 0,       255, 255, 255, 128,
        ]).unwrap();
        drop(writer);
        out
    }

    #[test]
    fn crops_the_first_frame_into_premultiplied_bgra() {
        let json = br#"{"textures":[{"frames":[{"frame":{"x":1,"y":0,"w":2,"h":2}},{"frame":{"x":0,"y":0,"w":1,"h":1}}]}]}"#;
        let bitmap = first_frame(&sheet_png(), json).unwrap();
        assert_eq!((bitmap.width, bitmap.height), (2, 2));
        #[rustfmt::skip]
        assert_eq!(bitmap.pixels, vec![
            0, 0, 255, 255,   0, 0, 0, 0,
            0, 0, 0, 0,       128, 128, 128, 128,
        ]);
    }

    #[test]
    fn a_frame_outside_the_sheet_is_rejected() {
        let json = br#"{"frames":[{"frame":{"x":2,"y":0,"w":2,"h":2}}]}"#;
        assert_eq!(first_frame(&sheet_png(), json), None);
    }

    #[test]
    fn scaling_repeats_each_pixel_and_finds_the_feet() {
        let bitmap = Bitmap {
            width: 1,
            height: 2,
            pixels: vec![1, 2, 3, 255, 0, 0, 0, 0],
        };
        let big = bitmap.scaled(2);
        assert_eq!((big.width, big.height), (2, 4));
        assert_eq!(&big.pixels[..8], &[1, 2, 3, 255, 1, 2, 3, 255]);
        assert_eq!(big.empty_rows_below(), 2);
    }

    /// Runs only where the private assets are checked out: the three starters decode.
    #[test]
    fn the_starter_sheets_decode_when_the_assets_are_present() {
        let folder = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources/PokemonSprites");
        if !folder.is_dir() {
            return;
        }
        for dex in [1, 4, 7] {
            let bitmap = load(&folder, dex).expect("starter sheet decodes");
            assert!(bitmap.width > 0 && bitmap.pixels.iter().skip(3).step_by(4).any(|&a| a > 0));
        }
    }
}

#[cfg(test)]
mod webp_tests {
    /// The starter case plates are lossless WebP; all eight decode.
    #[test]
    fn the_starter_case_plates_decode_from_webp() {
        let folder = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources/StarterBriefcaseArtwork");
        let Ok(entries) = std::fs::read_dir(&folder) else {
            return; // private-assets not checked out
        };
        let mut count = 0;
        for path in entries.flatten().map(|e| e.path()) {
            let Some(bitmap) = super::load_png(&path) else {
                panic!("{path:?} did not decode");
            };
            assert_eq!(
                bitmap.pixels.len(),
                (bitmap.width * bitmap.height * 4) as usize
            );
            count += 1;
        }
        assert_eq!(count, 8);
    }
}
