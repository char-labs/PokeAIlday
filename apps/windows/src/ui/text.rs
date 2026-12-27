//! Galmuri text drawn the way SwiftUI `Text` draws it on macOS: the em size from `.custom(_, fixedSize:)`,
//! glyphs at fractional pen positions, the first baseline one ascent below the top of the line box, and a
//! line box as tall as ascent + descent. Core Text slightly thickens edges; `EDGE_GAMMA` darkens partial
//! coverage to come close (measured against macOS renders on 2026-12-12; edges still differ by up to ~100/255).

use crate::canvas::{Canvas, Mask};
use ab_glyph::{Font, FontVec, PxScale, ScaleFont, point};
use std::cell::RefCell;
use std::collections::HashMap;
use std::path::Path;

const EDGE_GAMMA: f32 = 0.7;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Face {
    /// `Galmuri11-Regular`: `HGSS.font(_)` and `HGSS.text(.body)`.
    Regular,
    /// `Galmuri11-Bold`: `HGSS.font(_, bold: true)`.
    Bold,
    /// `Galmuri9-Regular`: `HGSS.text(.secondary)`.
    Secondary,
}

/// A face at an em size in macOS points, with an ink colour (opaque 0xRRGGBB).
#[derive(Clone, Copy, Debug)]
pub struct Style {
    pub face: Face,
    pub size: f64,
    pub color: u32,
    /// `hgssMediumText`: a copy 0.8 pt to the right at 85% behind the glyphs.
    pub medium: bool,
}

impl Style {
    pub const fn new(face: Face, size: f64, color: u32) -> Style {
        Style {
            face,
            size,
            color,
            medium: false,
        }
    }
    pub const fn medium(size: f64, color: u32) -> Style {
        Style {
            face: Face::Regular,
            size,
            color,
            medium: true,
        }
    }
}

pub struct Fonts {
    regular: FontVec,
    bold: FontVec,
    secondary: FontVec,
    /// GPOS kerning in font units, per face and glyph pair.
    kerning: RefCell<HashMap<(u8, u16, u16), i16>>,
}

impl Fonts {
    /// `Galmuri11.ttf`, `Galmuri11-Bold.ttf` and `Galmuri9.ttf` from one folder.
    pub fn load(folder: &Path) -> Option<Fonts> {
        let read =
            |name: &str| FontVec::try_from_vec(crate::assets::read(folder.join(name)).ok()?).ok();
        Some(Fonts {
            regular: read("Galmuri11.ttf")?,
            bold: read("Galmuri11-Bold.ttf")?,
            secondary: read("Galmuri9.ttf")?,
            kerning: RefCell::new(HashMap::new()),
        })
    }

    /// The GPOS `kern` adjustment between two glyphs, in pixels at `px`.
    fn kern(
        &self,
        face: Face,
        px: PxScale,
        left: ab_glyph::GlyphId,
        right: ab_glyph::GlyphId,
    ) -> f32 {
        let key = (face as u8, left.0, right.0);
        let units = *self.kerning.borrow_mut().entry(key).or_insert_with(|| {
            gpos_kern(
                self.font(face).as_slice(),
                ttf_parser::GlyphId(left.0),
                ttf_parser::GlyphId(right.0),
            )
        });
        let font = self.font(face);
        f32::from(units) * px.x / font.height_unscaled()
    }

    fn font(&self, face: Face) -> &FontVec {
        match face {
            Face::Regular => &self.regular,
            Face::Bold => &self.bold,
            Face::Secondary => &self.secondary,
        }
    }

    /// ab_glyph scales by ascent − descent; SwiftUI sizes by the em.
    fn scale(&self, face: Face, em: f64) -> PxScale {
        let font = self.font(face);
        let units = font.units_per_em().unwrap_or(1000.0);
        PxScale::from(em as f32 * font.height_unscaled() / units)
    }

    pub fn ascent(&self, face: Face, em: f64) -> f64 {
        f64::from(self.font(face).as_scaled(self.scale(face, em)).ascent())
    }

    /// The height of one line box, before any line spacing.
    pub fn line_height(&self, face: Face, em: f64) -> f64 {
        // Matches SwiftUI layout measured on 2026-12-12: ascent and descent are each rounded to whole points.
        let scaled = self.font(face).as_scaled(self.scale(face, em));
        f64::from(scaled.ascent()).round() + f64::from(-scaled.descent()).round()
    }

    /// The face that has `c`: Bold lacks a few symbols (−, ♂, ♀); Core Text substitutes a system font there,
    /// Windows substitutes Galmuri11 Regular.
    fn face_for(&self, face: Face, c: char) -> Face {
        if self.font(face).glyph_id(c).0 == 0 && self.regular.glyph_id(c).0 != 0 {
            Face::Regular
        } else {
            face
        }
    }

    pub fn width(&self, style: Style, text: &str) -> f64 {
        let mut pen = 0.0;
        let mut previous: Option<(Face, ab_glyph::GlyphId)> = None;
        for c in text.chars() {
            let face = self.face_for(style.face, c);
            let scaled = self.font(face).as_scaled(self.scale(face, style.size));
            let id = scaled.glyph_id(c);
            if let Some((_, p)) = previous.filter(|(f, _)| *f == face) {
                pen += self.kern(face, self.scale(face, style.size), p, id);
            }
            pen += scaled.h_advance(id);
            previous = Some((face, id));
        }
        f64::from(pen)
    }

    /// Coverage with the line box's top-left at (`fx`, `fy`) inside a 1-pixel margin.
    pub fn mask_at(&self, style: Style, text: &str, k: f64, fx: f64, fy: f64) -> Mask {
        let scaled = self
            .font(style.face)
            .as_scaled(self.scale(style.face, style.size * k));
        let width = (self.width(style, text) * k).ceil() as u32 + 4;
        let height = (f64::from(scaled.ascent() - scaled.descent())).ceil() as u32 + 3;
        let mut layers = Vec::new();
        for pass in 0..if style.medium { 2 } else { 1 } {
            let mut layer = vec![0f32; (width * height) as usize];
            let mut pen = 1.0 + fx as f32 + if pass == 1 { (0.8 * k) as f32 } else { 0.0 };
            let baseline = 1.0 + fy as f32 + scaled.ascent();
            let mut previous: Option<(Face, ab_glyph::GlyphId)> = None;
            for c in text.chars() {
                let face = self.face_for(style.face, c);
                let glyph_font = self.font(face);
                let glyph_px = self.scale(face, style.size * k);
                let glyph_scaled = glyph_font.as_scaled(glyph_px);
                let id = glyph_scaled.glyph_id(c);
                if let Some((_, p)) = previous.filter(|(f, _)| *f == face) {
                    pen += self.kern(face, glyph_px, p, id);
                }
                let glyph = id.with_scale_and_position(glyph_px, point(pen, baseline));
                if let Some(outline) = glyph_font.outline_glyph(glyph) {
                    let bounds = outline.px_bounds();
                    outline.draw(|gx, gy, v| {
                        let (x, y) = (
                            bounds.min.x as i64 + i64::from(gx),
                            bounds.min.y as i64 + i64::from(gy),
                        );
                        if x >= 0 && y >= 0 && (x as u32) < width && (y as u32) < height {
                            let i = (y as u32 * width + x as u32) as usize;
                            layer[i] = (layer[i] + v).min(1.0);
                        }
                    });
                }
                pen += glyph_scaled.h_advance(id);
                previous = Some((face, id));
            }
            layers.push(layer);
        }
        let mut alpha = vec![0u8; (width * height) as usize];
        for (i, a) in alpha.iter_mut().enumerate() {
            let glyph = layers[0][i].powf(EDGE_GAMMA);
            let mut cover = glyph;
            if let Some(shadow) = layers.get(1) {
                let behind = shadow[i].powf(EDGE_GAMMA) * 0.85;
                cover = glyph + behind * (1.0 - glyph);
            }
            *a = (cover * 255.0).round() as u8;
        }
        Mask {
            width,
            height,
            alpha,
        }
    }
}

/// Draws `text` with its line box's top-left at (`x`, `y`) in points; `k` converts to device pixels.
/// SwiftUI's word wrap: words fill a line up to `width`, a word wider than that gets its own line.
pub fn wrap(fonts: &Fonts, style: Style, text: &str, width: f64) -> Vec<String> {
    let mut lines = Vec::new();
    for paragraph in text.split('\n') {
        let mut line = String::new();
        for word in paragraph.split(' ') {
            let candidate = if line.is_empty() {
                word.to_owned()
            } else {
                format!("{line} {word}")
            };
            if !line.is_empty() && fonts.width(style, &candidate) > width {
                lines.push(std::mem::replace(&mut line, word.to_owned()));
            } else {
                line = candidate;
            }
        }
        lines.push(line);
    }
    lines
}

pub fn draw(
    fonts: &Fonts,
    canvas: &mut Canvas,
    style: Style,
    text: &str,
    (x, y): (f64, f64),
    k: f64,
    opacity: f64,
) {
    // SwiftUI places a Text view's frame on the pixel grid; glyphs inside it keep fractional advances.
    let (ix, iy) = ((x * k).round(), (y * k).round());
    let mask = fonts.mask_at(style, text, k, 0.0, 0.0);
    canvas.draw_mask(&mask, ix as i64 - 1, iy as i64 - 1, style.color, opacity);
}

/// Like `draw`, without snapping the line box to the pixel grid.
pub fn draw_unsnapped(
    fonts: &Fonts,
    canvas: &mut Canvas,
    style: Style,
    text: &str,
    (x, y): (f64, f64),
    k: f64,
    opacity: f64,
) {
    let (dx, dy) = (x * k, y * k);
    let (ix, iy) = (dx.floor(), dy.floor());
    let mask = fonts.mask_at(style, text, k, dx - ix, dy - iy);
    canvas.draw_mask(&mask, ix as i64 - 1, iy as i64 - 1, style.color, opacity);
}

/// Sums the first matching pair adjustment of every lookup under the `kern` feature.
fn gpos_kern(data: &[u8], left: ttf_parser::GlyphId, right: ttf_parser::GlyphId) -> i16 {
    use ttf_parser::gpos::{PairAdjustment, PositioningSubtable};
    let Ok(face) = ttf_parser::Face::parse(data, 0) else {
        return 0;
    };
    let Some(gpos) = face.tables().gpos else {
        return 0;
    };
    let mut seen = Vec::new();
    let mut total = 0i16;
    for feature in gpos.features {
        if feature.tag != ttf_parser::Tag::from_bytes(b"kern") {
            continue;
        }
        for index in feature.lookup_indices {
            if seen.contains(&index) {
                continue;
            }
            seen.push(index);
            let Some(lookup) = gpos.lookups.get(index) else {
                continue;
            };
            for i in 0..lookup.subtables.len() {
                let Some(PositioningSubtable::Pair(pair)) =
                    lookup.subtables.get::<PositioningSubtable>(i)
                else {
                    continue;
                };
                let value = match pair {
                    PairAdjustment::Format1 { coverage, sets } => coverage
                        .get(left)
                        .and_then(|set| sets.get(set))
                        .and_then(|set| set.get(right))
                        .map(|(first, _)| first.x_advance),
                    PairAdjustment::Format2 {
                        coverage,
                        classes,
                        matrix,
                    } => coverage
                        .get(left)
                        .and_then(|_| matrix.get((classes.0.get(left), classes.1.get(right))))
                        .map(|(first, _)| first.x_advance),
                };
                if let Some(value) = value {
                    total = total.saturating_add(value);
                    break;
                }
            }
        }
    }
    total
}
