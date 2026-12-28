//! macOS `PetView.desktopPet`: the desktop pet's surface (`PetSurfaceMetrics`, 144 × 156 pt or 84 × 108 pt for
//! the mini pet) with the sprite, the nameplate and one alert, placed by `pet_layout` and drawn at `ppp` screen
//! pixels per point. The dance, the jump and the faint act on the sprite only, as `desktopPetSprite` does.

use crate::canvas::{Canvas, Image};
use crate::nameplate;
use crate::pet_layout::{self as layout, Layout, Point, pt};
use crate::sprite::Bitmap;
use crate::ui::hgss::{self, Rect};

/// What floats over the pet (`desktopPet`'s alerts, at most one).
#[derive(Clone, Copy)]
pub enum Alert<'a> {
    None,
    /// `HGSSFieldExclamation`: the 16 × 16 `hgss-field-exclamation.png`.
    Encounter(&'a Image),
    /// `evolutionAlert`: "오잉..?" in Galmuri9 font pixels.
    Evolution(&'a Image),
}

/// The sprite's motion: `dance_bounce` 0…1 and the jump's width and height scale.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    pub bounce: f64,
    pub squash: (f64, f64),
}

impl Pose {
    pub const STILL: Pose = Pose {
        bounce: 0.0,
        squash: (1.0, 1.0),
    };
}

#[derive(Clone, Copy)]
pub struct Pet<'a> {
    /// The sprite or the mini icon, unscaled.
    pub art: &'a Image,
    /// Screen pixels per art pixel (`pet_layout::art_pixels`).
    pub pixels: f64,
    /// Screen pixels per point.
    pub ppp: f64,
    pub mini: bool,
    pub mirrored: bool,
    pub name: Option<&'a Bitmap>,
    pub experience: Option<f64>,
    /// `showsFainted`: grey, 55 %, with the 기절 plate (`label` in font pixels).
    pub fainted: Option<&'a Image>,
    pub alert: Alert<'a>,
    pub pose: Pose,
}

/// The surface and the standing sprite's and plate's opaque bounds (for walking and the feet).
pub struct Surface {
    pub bitmap: Bitmap,
    pub body: Option<(f64, f64, f64, f64)>,
}

fn alpha(image: &Image, x: u32, y: u32) -> f64 {
    f64::from(image.pixels[(y * image.width + x) as usize] >> 24) / 255.0
}

impl Pet<'_> {
    fn layout(&self) -> Layout {
        let image = (f64::from(self.art.width), f64::from(self.art.height));
        let fit_only =
            (layout::canvas(self.mini).0 / image.0).min(layout::canvas(self.mini).1 / image.1);
        let rows = self.art.height;
        let foot_row = (0..rows)
            .rev()
            .find(|&y| (0..self.art.width).any(|x| alpha(self.art, x, y) > 0.1))
            .map_or(image.1, |y| f64::from(y + 1));
        let nameplate_height =
            layout::nameplate_height(self.name.is_some(), self.experience.is_some());
        // The body's mean column as shown, moved to the centre in whole screen pixels.
        let (mut sum, mut count) = (0.0, 0.0);
        for y in 0..rows {
            for x in 0..self.art.width {
                if alpha(self.art, x, y) > 0.1 {
                    sum += f64::from(x) + 0.5;
                    count += 1.0;
                }
            }
        }
        let body = if count > 0.0 {
            sum / count
        } else {
            image.0 / 2.0
        };
        let body = if self.mirrored { image.0 - body } else { body };
        let mut layout = Layout {
            mini: self.mini,
            image,
            // `PetPixelGrid.spriteUnit`: screen pixels per art pixel.
            image_scale: self.pixels / self.ppp / fit_only,
            foot_row,
            nameplate_height,
            shift: 0.0,
            body_x: Some(body),
            nudge_y: 0.0,
        };
        // Only as far as the whole frame stays on the surface: a wide sprite is not cut at the edge.
        let room = ((layout.surface().0 * self.ppp - image.0 * self.pixels) / 2.0)
            .floor()
            .max(0.0);
        layout.shift = ((image.0 / 2.0 - body) * self.pixels)
            .round()
            .clamp(-room, room)
            / self.ppp;
        // `centringBody`: the picture's top-left on a screen pixel, so its pixels stay even (macOS 2026-12-19).
        let origin = layout.on_surface(pt(0.0, 0.0));
        let snap = |v: f64| ((v * self.ppp).round() - v * self.ppp) / self.ppp;
        layout.shift += snap(origin.x);
        layout.nudge_y = snap(origin.y);
        layout
    }

    pub fn draw(&self) -> Surface {
        let layout = self.layout();
        let (sw, sh) = layout.surface();
        let k = self.ppp;
        let (w, h) = ((sw * k).round() as u32, (sh * k).round() as u32);
        let mut canvas = Canvas::new(w, h, 0);
        let (tops, body) = layout::column_profile(self.art.width, self.art.height, |x, y| {
            alpha(self.art, x, y)
        });
        let (tops, body) = if self.mirrored {
            let width = f64::from(self.art.width);
            (
                layout::mirror_columns(&tops, width),
                layout::mirror_columns(&body, width),
            )
        } else {
            (tops, body)
        };
        self.sprite(&mut canvas, &layout);
        let standing = sprite_bounds(&layout, self.art, k);
        let plate = self.nameplate(&mut canvas, &layout);
        if let Some(label) = self.fainted
            && let Some((centre, scale)) = layout.faint_badge(&tops)
        {
            faint_badge(&mut canvas, label, centre, scale, k);
        }
        match self.alert {
            Alert::None => {}
            Alert::Encounter(image) => {
                let o = layout.encounter_origin(&tops, &body);
                let side = layout::EXCLAMATION_SIDE * k;
                canvas.draw_picture(image, (o.x * k, o.y * k), (side, side), 1.0);
            }
            Alert::Evolution(text) => evolution_alert(&mut canvas, text, &layout, &tops, k),
        }
        let body = match (standing, plate) {
            (Some(a), Some(b)) => Some((a.0.min(b.0), a.1.min(b.1), a.2.max(b.2), a.3.max(b.3))),
            (a, b) => a.or(b),
        };
        let pixels = canvas.pixels.iter().flat_map(|p| p.to_le_bytes()).collect();
        Surface {
            bitmap: Bitmap {
                width: w,
                height: h,
                pixels,
            },
            body,
        }
    }

    /// `desktopPetSprite`: squashed about the feet, lifted by the bounce and turned about the surface centre,
    /// each screen pixel sampling the nearest art pixel so the pixel art stays sharp.
    fn sprite(&self, canvas: &mut Canvas, layout: &Layout) {
        let k = self.ppp;
        let (sw, sh) = layout.surface();
        let centre = pt(sw / 2.0, sh / 2.0);
        let feet = layout.feet();
        let lift = self.pose.bounce * layout.bounce();
        let sign = if self.mirrored { -1.0 } else { 1.0 };
        let angle = (sign * self.pose.bounce * layout::TILT).to_radians();
        let (sin, cos) = angle.sin_cos();
        let (sx, sy) = self.pose.squash;
        let fit = layout.fit();
        let (iw, ih) = layout.image;
        let origin = layout.on_surface(pt(0.0, 0.0));
        let grey = self.fainted.is_some();
        // The posed sprite stays inside its standing box grown by the dance's reach.
        let reach = (iw.max(ih) * fit * 0.5 + layout.bounce()) * k;
        let (bx0, by0) = (
            ((origin.x * k) - reach).max(0.0),
            ((origin.y * k) - reach).max(0.0),
        );
        let (bx1, by1) = (
            ((origin.x + iw * fit) * k + reach).min(f64::from(canvas.width)),
            ((origin.y + ih * fit) * k + reach).min(f64::from(canvas.height)),
        );
        for ty in by0 as u32..by1.ceil() as u32 {
            for tx in bx0 as u32..bx1.ceil() as u32 {
                // Undo the turn, the lift and the squash, then find the art pixel.
                let p = pt(
                    (f64::from(tx) + 0.5) / k - centre.x,
                    (f64::from(ty) + 0.5) / k - centre.y,
                );
                let s2 = pt(
                    centre.x + p.x * cos + p.y * sin,
                    centre.y - p.x * sin + p.y * cos,
                );
                let s1 = pt(s2.x, s2.y + lift);
                let s = pt(feet.x + (s1.x - feet.x) / sx, feet.y + (s1.y - feet.y) / sy);
                let mut ax = (s.x - origin.x) / fit;
                let ay = (s.y - origin.y) / fit;
                if self.mirrored {
                    ax = iw - ax;
                }
                if ax < 0.0 || ay < 0.0 || ax >= iw || ay >= ih {
                    continue;
                }
                let mut source = self.art.pixels[(ay as u32 * self.art.width + ax as u32) as usize];
                if source >> 24 == 0 {
                    continue;
                }
                if grey {
                    source = faded(source);
                }
                let target = &mut canvas.pixels[(ty * canvas.width + tx) as usize];
                *target = crate::canvas::over(source, *target);
            }
        }
    }

    /// `PetNameplate` under the feet: the name (0.8 pt font pixels) and the EXP bar, centred.
    fn nameplate(&self, canvas: &mut Canvas, layout: &Layout) -> Option<(f64, f64, f64, f64)> {
        if layout.nameplate_height <= 0.0 {
            return None;
        }
        let k = self.ppp;
        let mut y = (layout.nameplate().1 * k).round();
        let centre = f64::from(canvas.width) / 2.0;
        let unit = nameplate::pixels(1.0, k);
        let mut bounds: Option<(f64, f64, f64, f64)> = None;
        let mut place = |canvas: &mut Canvas, part: &Bitmap, y: f64| {
            let left = (centre - f64::from(part.width) / 2.0).round();
            let image = Image::from_bitmap(Bitmap {
                width: part.width,
                height: part.height,
                pixels: part.pixels.clone(),
            });
            let size = (f64::from(part.width), f64::from(part.height));
            canvas.draw_picture(&image, (left, y), size, 1.0);
            let b = (left, y, left + size.0, y + size.1);
            bounds = Some(bounds.map_or(b, |a| {
                (a.0.min(b.0), a.1.min(b.1), a.2.max(b.2), a.3.max(b.3))
            }));
        };
        if let Some(name) = self.name {
            let scaled = name.scaled(nameplate::pixels(nameplate::NAME_PIXEL, k));
            place(canvas, &scaled, y);
            y += f64::from(scaled.height + unit);
        }
        if let Some(fraction) = self.experience {
            place(canvas, &nameplate::bar(fraction, unit), y);
        }
        bounds
    }
}

/// The standing sprite's opaque box on the surface, in screen pixels.
fn sprite_bounds(layout: &Layout, art: &Image, k: f64) -> Option<(f64, f64, f64, f64)> {
    let (mut x0, mut y0, mut x1, mut y1) = (u32::MAX, u32::MAX, 0, 0);
    for y in 0..art.height {
        for x in 0..art.width {
            if art.pixels[(y * art.width + x) as usize] >> 24 != 0 {
                (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x + 1), y1.max(y + 1));
            }
        }
    }
    if x0 >= x1 {
        return None;
    }
    let a = layout.on_surface(pt(f64::from(x0), f64::from(y0)));
    let b = layout.on_surface(pt(f64::from(x1), f64::from(y1)));
    Some((a.x * k, a.y * k, b.x * k, b.y * k))
}

/// `.saturation(0).opacity(0.55)`: Rec. 709 luminance, then 55 %.
fn faded(source: u32) -> u32 {
    let a = f64::from(source >> 24);
    let c = |shift: u32| f64::from((source >> shift) & 255);
    let luma = 0.2126 * c(16) + 0.7152 * c(8) + 0.0722 * c(0);
    let (a, l) = ((a * 0.55).round() as u32, (luma * 0.55).round() as u32);
    a << 24 | l << 16 | l << 8 | l
}

/// `HGSSStatusBadge(fainted: true)` scaled by `scale` about `centre`: the 48 × 20 plate with its light top and
/// dark bottom lines and "기절" in Galmuri9 18.
fn faint_badge(canvas: &mut Canvas, label: &Image, centre: Point, scale: f64, k: f64) {
    // Galmuri9 at 18 pt is 1.8 pt a font pixel, drawn in whole screen pixels or the strokes turn uneven. A plate too
    // small for one pixel each grows upwards around the text.
    let bottom = centre.y + layout::BADGE.1 * scale / 2.0;
    let unit = (1.8 * scale * k).floor().max(1.0);
    let scale = scale.max(unit / (1.8 * k));
    let (w, h) = (layout::BADGE.0 * scale, layout::BADGE.1 * scale);
    let rect = Rect::new(centre.x - w / 2.0, (bottom - h).max(0.0), w, h);
    hgss::fill_frame(canvas, rect, 2.0 * scale, 0.0, 0x993D33, 1.0, k);
    let line = 2.0 * scale;
    // ponytail: the lines skip the stepped corners instead of clipping to them; under one pixel at this size.
    let inner = Rect::new(rect.x + line, rect.y, rect.w - 2.0 * line, line);
    hgss::fill_rect(canvas, inner, hgss::WHITE, 0.35, k);
    let bottom = Rect::new(
        rect.x + line,
        rect.y + rect.h - line,
        rect.w - 2.0 * line,
        line,
    );
    hgss::fill_rect(canvas, bottom, 0, 0.25, k);
    let (lw, lh) = (
        f64::from(label.width) * unit,
        f64::from(label.height) * unit,
    );
    let at = (
        (centre.x * k - lw / 2.0).round(),
        ((rect.y + h / 2.0) * k - lh / 2.0).round(),
    );
    canvas.draw_picture(label, at, (lw, lh), 1.0);
}

/// `PetView.evolutionAlert`: the text on white in an `HGSSFrame` with a 2 pt black outline, 7 × 5 pt padding,
/// scaled from its top-right corner at `evolutionAnchor`.
fn evolution_alert(canvas: &mut Canvas, text: &Image, layout: &Layout, tops: &[Point], k: f64) {
    let anchor = layout.evolution_anchor(tops);
    let scale = layout.evolution_alert_scale();
    // ponytail: Galmuri9 at 11 pt stands in for the system monospaced black face, which Windows lacks.
    // Whole screen pixels per font pixel, as the nameplate, or the strokes turn uneven.
    let unit = f64::from(nameplate::pixels(1.1 * scale, k));
    let (tw, th) = (f64::from(text.width) * unit, f64::from(text.height) * unit);
    let (w, h) = (tw / k + 14.0 * scale, th / k + 10.0 * scale);
    let rect = Rect::new(anchor.x - w, anchor.y, w, h);
    hgss::fill_frame(
        canvas,
        rect,
        hgss::RADIUS_PANEL * scale,
        scale,
        hgss::WHITE,
        1.0,
        k,
    );
    hgss::stroke_frame(
        canvas,
        rect,
        hgss::RADIUS_PANEL * scale,
        scale,
        2.0 * scale,
        0,
        1.0,
        k,
    );
    let at = (
        ((rect.x + 7.0 * scale) * k).round(),
        ((rect.y + 5.0 * scale) * k).round(),
    );
    canvas.draw_picture(text, at, (tw, th), 1.0);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn block(w: u32, h: u32) -> Image {
        let mut pixels = vec![0; (w * h) as usize];
        for y in h / 4..h {
            for x in w / 4..w * 3 / 4 {
                pixels[(y * w + x) as usize] = 0xFFCC_3322;
            }
        }
        Image {
            width: w,
            height: h,
            pixels,
        }
    }

    /// The body (as `block`) on the right of a long, low tail: the frame's centre is far left of the body.
    fn tailed(w: u32, h: u32) -> Image {
        let mut art = block(w, h);
        for y in h * 3 / 4..h * 7 / 8 {
            for x in 0..w / 4 {
                art.pixels[(y * w + x) as usize] = 0xFFCC_3322;
            }
        }
        art
    }

    /// The opaque pixels' mean x on the surface, in screen pixels.
    fn centroid(surface: &Surface) -> f64 {
        let b = &surface.bitmap;
        let (mut sum, mut n) = (0.0, 0.0);
        for (i, p) in b.pixels.chunks(4).enumerate() {
            let a = f64::from(p[3]) / 255.0;
            if a > 0.1 {
                sum += (i as u32 % b.width) as f64 + 0.5;
                n += 1.0;
            }
        }
        sum / n
    }

    /// `docs/specs/2026-12-15-pet-horizontal-centring.md`: the body, not the trimmed frame, sits at the centre.
    #[test]
    fn the_body_sits_at_the_centre_however_the_sprite_faces() {
        let art = tailed(60, 40);
        for mirrored in [false, true] {
            let surface = Pet {
                mirrored,
                ..pet(&art, Pose::STILL)
            }
            .draw();
            let centre = f64::from(surface.bitmap.width) / 2.0;
            let off = centroid(&surface) - centre;
            assert!(off.abs() <= 1.0, "mirrored {mirrored}: {off}");
        }
        // As wide as the surface (72 art pixels × 2): no room to move, and nothing is cut.
        let wide = tailed(72, 40);
        let opaque = |s: &Surface| s.bitmap.pixels.chunks(4).filter(|p| p[3] > 0).count();
        let shown = opaque(&pet(&wide, Pose::STILL).draw());
        let drawn = wide.pixels.iter().filter(|p| *p >> 24 != 0).count() * 4;
        assert_eq!(shown, drawn);
    }

    fn pet(art: &Image, pose: Pose) -> Pet<'_> {
        Pet {
            art,
            pixels: 2.0,
            ppp: 1.0,
            mini: false,
            mirrored: false,
            name: None,
            experience: None,
            fainted: None,
            alert: Alert::None,
            pose,
        }
    }

    /// `theDesktopPetSpriteStartsOnAScreenPixel`: at 125% DPI each art pixel spans the same whole number of
    /// screen pixels, across and down, so the picture's top-left sits on a pixel boundary.
    #[test]
    fn the_sprite_starts_on_a_screen_pixel() {
        let (w, h) = (21, 19);
        let mut art = block(w, h);
        for y in 0..h {
            for x in 0..w {
                art.pixels[(y * w + x) as usize] = if (x + y) % 2 == 1 {
                    0xFF22_33CC
                } else {
                    0xFFCC_3322
                };
            }
        }
        for ppp in [1.25, 1.5, 1.75] {
            let surface = Pet {
                pixels: 3.0,
                ppp,
                ..pet(&art, Pose::STILL)
            }
            .draw();
            let b = &surface.bitmap;
            let at = |x: u32, y: u32| {
                let i = ((y * b.width + x) * 4) as usize;
                (b.pixels[i + 3] > 0).then(|| b.pixels[i])
            };
            let runs = |cells: Vec<Option<u8>>| {
                let mut runs: Vec<usize> = Vec::new();
                let mut last = None;
                for c in cells.into_iter().flatten() {
                    if Some(c) == last {
                        *runs.last_mut().unwrap() += 1;
                    } else {
                        runs.push(1);
                        last = Some(c);
                    }
                }
                runs
            };
            let (l, t, _, _) = surface.body.expect("a body");
            let row = (t * ppp) as u32 + 4;
            let column = (l * ppp) as u32 + 4;
            let across = runs((0..b.width).map(|x| at(x, row)).collect());
            let down = runs((0..b.height).map(|y| at(column, y)).collect());
            assert!(across.iter().all(|&r| r == 3), "{ppp}: {across:?}");
            assert!(down.iter().all(|&r| r == 3), "{ppp}: {down:?}");
        }
    }

    /// "오잉..?" and "기절": every font pixel spans the same whole number of screen pixels, and nothing is cut.
    #[test]
    fn pixel_text_keeps_even_pixels() {
        even_text(28, false);
        even_text(17, true);
    }

    fn even_text(w: u32, faints: bool) {
        // A checkerboard shows an uneven or shifted font pixel anywhere; as large as the real text.
        let h = 9;
        let text = Image {
            width: w,
            height: h,
            pixels: (0..w * h)
                .map(|i| match (i % w + i / w) % 2 {
                    0 => 0xFF00_00FF,
                    _ => 0xFF00_FF00,
                })
                .collect(),
        };
        for (mini, side) in [(false, 64), (true, 32)] {
            let art = block(side, side);
            for ppp in [1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0] {
                let bitmap = Pet {
                    ppp,
                    mini,
                    fainted: faints.then_some(&text),
                    alert: if faints {
                        Alert::None
                    } else {
                        Alert::Evolution(&text)
                    },
                    ..pet(&art, Pose::STILL)
                }
                .draw()
                .bitmap;
                let pixels = bitmap.pixels.as_chunks::<4>().0;
                let ink = |p: &[u8; 4]| *p == [255, 0, 0, 255] || *p == [0, 255, 0, 255];
                let row = pixels
                    .chunks(bitmap.width as usize)
                    .find(|row| row.iter().any(ink))
                    .expect("text");
                let runs: Vec<usize> = row
                    .chunk_by(|a, b| a == b)
                    .filter(|run| ink(&run[0]))
                    .map(<[_]>::len)
                    .collect();
                assert_eq!(runs.len(), w as usize, "mini {mini} {ppp}: {runs:?}");
                assert!(
                    runs.iter().all(|r| *r == runs[0]),
                    "mini {mini} {ppp}: {runs:?}"
                );
                let count = pixels.iter().filter(|p| ink(p)).count();
                assert_eq!(count, (w * h) as usize * runs[0] * runs[0], "{mini} {ppp}");
                // Room is left beside the text, so nothing left the surface.
                assert!(row[0][3] == 0, "mini {mini} {ppp}: cut at the left");
            }
        }
    }

    #[test]
    fn the_surface_is_the_macos_size_and_the_body_stands_on_it() {
        let art = block(64, 64);
        let surface = pet(&art, Pose::STILL).draw();
        assert_eq!((surface.bitmap.width, surface.bitmap.height), (144, 156));
        let (l, t, r, b) = surface.body.expect("a body");
        assert_eq!(
            (r - l, b - t),
            (64.0, 96.0),
            "two screen pixels per art pixel"
        );
        let icon = block(32, 32);
        let mini = Pet {
            mini: true,
            ..pet(&icon, Pose::STILL)
        }
        .draw();
        assert_eq!((mini.bitmap.width, mini.bitmap.height), (84, 108));
    }

    #[test]
    fn the_dance_lifts_the_sprite_but_not_the_body() {
        let art = block(64, 64);
        let still = pet(&art, Pose::STILL).draw();
        let up = pet(
            &art,
            Pose {
                bounce: 1.0,
                squash: (1.0, 1.0),
            },
        )
        .draw();
        assert_eq!(still.body, up.body, "walking keeps the standing box");
        let top = |s: &Surface| {
            s.bitmap
                .pixels
                .chunks(4 * s.bitmap.width as usize)
                .position(|row| row.chunks(4).any(|p| p[3] > 0))
        };
        assert!(top(&up) < top(&still), "the sprite rises");
    }

    #[test]
    fn a_fainted_pet_is_grey_and_faded() {
        assert_eq!(faded(0xFFFF_0000), 0x8C1E_1E1E);
    }
}

#[cfg(test)]
mod preview {
    use super::*;
    use crate::canvas::Canvas;

    /// Writes the surfaces to `POKEAILDAY_MACOS_REFERENCE` for a look; does nothing without it.
    #[test]
    fn render_previews() {
        let res = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        let Some(art) = Image::first_frame(&res.join("PokemonSprites"), 4) else {
            return;
        };
        let Some(icon) = crate::sprite::load_png(&res.join("PokemonMenuIcons/menu-4.png")) else {
            return;
        };
        let icon = Image::from_bitmap(icon);
        let font = std::fs::read(
            std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .join("../macos/Projects/App/Resources/Fonts/Galmuri9.ttf"),
        )
        .expect("font");
        let name = nameplate::name_image(&font, "파이리").expect("name");
        let ex = Image::from_bitmap(
            crate::sprite::load_png(&res.join("MenuUIIcons/hgss-field-exclamation.png"))
                .expect("!"),
        );
        let faint =
            Image::from_bitmap(nameplate::glyphs(&font, "기절", [255; 4], None).expect("faint"));
        let evo = Image::from_bitmap(
            nameplate::glyphs(&font, "오잉..?", [0, 0, 0, 255], None).expect("evo"),
        );
        let base = Pet {
            art: &art,
            pixels: 2.0,
            ppp: 2.0,
            mini: false,
            mirrored: false,
            name: Some(&name),
            experience: Some(0.4),
            fainted: None,
            alert: Alert::None,
            pose: Pose::STILL,
        };
        let shots: Vec<(&str, Pet)> = vec![
            ("pet-still", Pet { ..base }),
            (
                "pet-dance",
                Pet {
                    pose: Pose {
                        bounce: 1.0,
                        squash: (1.0, 1.0),
                    },
                    ..base
                },
            ),
            (
                "pet-encounter",
                Pet {
                    alert: Alert::Encounter(&ex),
                    mirrored: true,
                    ..base
                },
            ),
            (
                "pet-evolution",
                Pet {
                    alert: Alert::Evolution(&evo),
                    ..base
                },
            ),
            (
                "pet-faint",
                Pet {
                    fainted: Some(&faint),
                    ..base
                },
            ),
            (
                "pet-mini",
                Pet {
                    art: &icon,
                    pixels: 2.0,
                    mini: true,
                    alert: Alert::Encounter(&ex),
                    ..base
                },
            ),
        ];
        for (n, p) in shots {
            let s = p.draw();
            let c = Canvas {
                width: s.bitmap.width,
                height: s.bitmap.height,
                pixels: s
                    .bitmap
                    .pixels
                    .as_chunks::<4>()
                    .0
                    .iter()
                    .map(|p| u32::from_le_bytes(*p))
                    .collect(),
            };
            crate::ui::reference::save(n, &c);
        }
    }
}
