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

/// Reads `<dex>.png` and `<dex>.json` from `folder`. `None` when either is missing or unreadable.
pub fn load(folder: &std::path::Path, dex: u32) -> Option<Bitmap> {
    let read = |extension: &str| std::fs::read(folder.join(format!("{dex}.{extension}"))).ok();
    first_frame(&read("png")?, &read("json")?)
}

pub fn first_frame(png_bytes: &[u8], sheet_json: &[u8]) -> Option<Bitmap> {
    let sheet: Sheet = serde_json::from_slice(sheet_json).ok()?;
    let rect = match (&sheet.textures, &sheet.frames) {
        (Some(t), _) if !t.is_empty() => t[0].frames.first()?.frame,
        (_, Some(f)) => f.first()?.frame,
        _ => return None,
    };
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

impl Bitmap {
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
    use super::*;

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
