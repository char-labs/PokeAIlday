//! Software drawing shared by every screen: 0xAARRGGBB premultiplied pixels, plain computation so it is
//! tested on any OS. Shapes follow SwiftUI/Core Graphics coverage so renders compare with macOS.

/// 0xAARRGGBB pixels, top-down rows: the layout of a 32-bit top-down DIB. 0 is transparent.
pub struct Canvas {
    pub width: u32,
    pub height: u32,
    pub pixels: Vec<u32>,
}

const OPAQUE: u32 = 0xFF00_0000;

impl Canvas {
    pub fn new(width: u32, height: u32, fill: u32) -> Canvas {
        Canvas {
            width,
            height,
            pixels: vec![fill; (width * height) as usize],
        }
    }

    /// Fills the rectangle with area coverage, as the macOS canvas does for rectangles (its antialiasing is
    /// on except for the polygons). Whole-pixel edges cover pixels fully; fractional edges blend.
    pub fn fill_rect(&mut self, left: f64, top: f64, right: f64, bottom: f64, color: u32) {
        self.tint_rect(left, top, right, bottom, color, 1.0);
    }

    /// `fill_rect` at the given opacity, e.g. the 20% white highlight on HGSS buttons.
    pub fn tint_rect(
        &mut self,
        left: f64,
        top: f64,
        right: f64,
        bottom: f64,
        color: u32,
        opacity: f64,
    ) {
        let (x0, x1) = (
            left.floor().max(0.0) as i64,
            right.ceil().min(f64::from(self.width)) as i64,
        );
        let (y0, y1) = (
            top.floor().max(0.0) as i64,
            bottom.ceil().min(f64::from(self.height)) as i64,
        );
        for y in y0..y1 {
            let cover_y = (bottom.min(y as f64 + 1.0) - top.max(y as f64)).clamp(0.0, 1.0);
            let row = y as usize * self.width as usize;
            for x in x0..x1 {
                let cover = opacity
                    * cover_y
                    * (right.min(x as f64 + 1.0) - left.max(x as f64)).clamp(0.0, 1.0);
                let target = &mut self.pixels[row + x as usize];
                *target = blend(color, *target, cover);
            }
        }
    }

    /// Even-odd scanline fill of a polygon given in device coordinates, sampled at pixel centres.
    pub fn fill_polygon(&mut self, points: &[(f64, f64)], color: u32) {
        let top = points.iter().map(|p| p.1).fold(f64::MAX, f64::min);
        let bottom = points.iter().map(|p| p.1).fold(f64::MIN, f64::max);
        let first = |edge: f64| (edge - 0.5).ceil().max(0.0) as i64;
        let mut crossings = Vec::with_capacity(points.len());
        for y in first(top)..first(bottom).min(i64::from(self.height)) {
            let center = y as f64 + 0.5;
            crossings.clear();
            for (i, &(ax, ay)) in points.iter().enumerate() {
                let (bx, by) = points[(i + 1) % points.len()];
                if (ay <= center && center < by) || (by <= center && center < ay) {
                    crossings.push(ax + (center - ay) * (bx - ax) / (by - ay));
                }
            }
            crossings.sort_by(f64::total_cmp);
            for &[a, b] in crossings.as_chunks::<2>().0 {
                let (x0, x1) = (first(a), first(b).min(i64::from(self.width)));
                let row = y as usize * self.width as usize;
                for x in x0..x1 {
                    self.pixels[row + x as usize] = color | OPAQUE;
                }
            }
        }
    }

    /// Nearest-neighbour copy of premultiplied BGRA `pixels` (`width`×`height`) into the rectangle,
    /// blended over what is there.
    pub fn draw_image(
        &mut self,
        pixels: &[u8],
        width: u32,
        height: u32,
        left: f64,
        top: f64,
        size: (f64, f64),
    ) {
        let first = |edge: f64| (edge - 0.5).ceil().max(0.0) as i64;
        let (x0, x1) = (first(left), first(left + size.0).min(i64::from(self.width)));
        let (y0, y1) = (first(top), first(top + size.1).min(i64::from(self.height)));
        for y in y0..y1 {
            let sy = (((y as f64 + 0.5 - top) / size.1 * f64::from(height)) as u32).min(height - 1);
            for x in x0..x1 {
                let sx =
                    (((x as f64 + 0.5 - left) / size.0 * f64::from(width)) as u32).min(width - 1);
                let at = ((sy * width + sx) * 4) as usize;
                let (b, g, r, a) = (pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]);
                let target = &mut self.pixels[y as usize * self.width as usize + x as usize];
                *target = over(u32::from_le_bytes([b, g, r, a]), *target);
            }
        }
    }

    /// A filled circle with smoothed edges (coverage from the distance to the edge), like Core Graphics.
    pub fn fill_circle(&mut self, cx: f64, cy: f64, radius: f64, color: u32) {
        let top = (cy - radius - 1.0).floor().max(0.0) as i64;
        let bottom = ((cy + radius + 1.0).ceil() as i64).min(i64::from(self.height));
        let left = (cx - radius - 1.0).floor().max(0.0) as i64;
        let right = ((cx + radius + 1.0).ceil() as i64).min(i64::from(self.width));
        for y in top..bottom {
            for x in left..right {
                let distance = (x as f64 + 0.5 - cx).hypot(y as f64 + 0.5 - cy);
                let cover = (radius - distance + 0.5).clamp(0.0, 1.0);
                if cover > 0.0 {
                    let target = &mut self.pixels[(y * i64::from(self.width) + x) as usize];
                    *target = blend(color, *target, cover);
                }
            }
        }
    }
}

/// Coverage per pixel (0–255), e.g. text drawn by GDI or a shadow.
pub struct Mask {
    pub width: u32,
    pub height: u32,
    pub alpha: Vec<u8>,
}

impl Mask {
    /// Two box-blur passes in each direction: a cheap stand-in for a soft shadow of this radius.
    pub fn blurred(&self, radius: u32) -> Mask {
        let (w, h) = (self.width as i64, self.height as i64);
        let pad = 2 * i64::from(radius);
        let (pw, ph) = (w + 2 * pad, h + 2 * pad);
        let mut values: Vec<f64> = vec![0.0; (pw * ph) as usize];
        for y in 0..h {
            for x in 0..w {
                values[((y + pad) * pw + x + pad) as usize] =
                    f64::from(self.alpha[(y * w + x) as usize]);
            }
        }
        let r = i64::from(radius);
        for _ in 0..2 {
            for (step, count, lines, stride) in [(1, pw, ph, pw), (pw, ph, pw, 1)] {
                for line in 0..lines {
                    let start = line * stride;
                    let source: Vec<f64> = (0..count)
                        .map(|i| values[(start + i * step) as usize])
                        .collect();
                    for i in 0..count {
                        let (a, b) = ((i - r).max(0), (i + r).min(count - 1));
                        let sum: f64 = source[a as usize..=b as usize].iter().sum();
                        values[(start + i * step) as usize] = sum / (2 * r + 1) as f64;
                    }
                }
            }
        }
        Mask {
            width: pw as u32,
            height: ph as u32,
            alpha: values
                .iter()
                .map(|v| v.round().clamp(0.0, 255.0) as u8)
                .collect(),
        }
    }
}

impl Canvas {
    /// Paints `color` through the mask placed at (`x`, `y`), scaled by `opacity`.
    pub fn draw_mask(&mut self, mask: &Mask, x: i64, y: i64, color: u32, opacity: f64) {
        for my in 0..i64::from(mask.height) {
            let ty = y + my;
            if ty < 0 || ty >= i64::from(self.height) {
                continue;
            }
            for mx in 0..i64::from(mask.width) {
                let tx = x + mx;
                let cover = f64::from(mask.alpha[(my * i64::from(mask.width) + mx) as usize])
                    / 255.0
                    * opacity;
                if cover <= 0.0 || tx < 0 || tx >= i64::from(self.width) {
                    continue;
                }
                let target = &mut self.pixels[(ty * i64::from(self.width) + tx) as usize];
                *target = blend(color, *target, cover);
            }
        }
    }

    /// The alpha of every pixel, for a shadow of what is drawn.
    pub fn alpha_mask(&self) -> Mask {
        Mask {
            width: self.width,
            height: self.height,
            alpha: self.pixels.iter().map(|p| (p >> 24) as u8).collect(),
        }
    }

    /// A rounded rectangle with 4×4 supersampled edges.
    pub fn fill_round_rect(
        &mut self,
        left: f64,
        top: f64,
        right: f64,
        bottom: f64,
        radius: f64,
        color: u32,
    ) {
        let radius = radius
            .min((right - left) / 2.0)
            .min((bottom - top) / 2.0)
            .max(0.0);
        let inside = |x: f64, y: f64| {
            if x < left || x >= right || y < top || y >= bottom {
                return false;
            }
            let cx = x.clamp(left + radius, right - radius);
            let cy = y.clamp(top + radius, bottom - radius);
            (x - cx).powi(2) + (y - cy).powi(2) <= radius * radius
        };
        let (x0, x1) = (
            left.floor().max(0.0) as i64,
            right.ceil().min(f64::from(self.width)) as i64,
        );
        let (y0, y1) = (
            top.floor().max(0.0) as i64,
            bottom.ceil().min(f64::from(self.height)) as i64,
        );
        for y in y0..y1 {
            for x in x0..x1 {
                let hits = (0..16)
                    .filter(|i| {
                        inside(
                            x as f64 + (f64::from(i % 4) + 0.5) / 4.0,
                            y as f64 + (f64::from(i / 4) + 0.5) / 4.0,
                        )
                    })
                    .count();
                if hits > 0 {
                    let target = &mut self.pixels[y as usize * self.width as usize + x as usize];
                    *target = blend(color, *target, hits as f64 / 16.0);
                }
            }
        }
    }
}

/// `color` (opaque RGB) over `target` with the given coverage.
pub(crate) fn blend(color: u32, target: u32, cover: f64) -> u32 {
    if cover >= 1.0 {
        return color | OPAQUE;
    }
    let alpha = (cover * 255.0).round() as u32;
    let premultiplied = |shift: u32| ((((color >> shift) & 255) * alpha + 127) / 255) << shift;
    over(
        alpha << 24 | premultiplied(16) | premultiplied(8) | premultiplied(0),
        target,
    )
}

/// Source-over for premultiplied 0xAARRGGBB.
pub fn over(source: u32, target: u32) -> u32 {
    let alpha = source >> 24;
    if alpha == 255 {
        return source;
    }
    let keep = 255 - alpha;
    let channel = |shift: u32| {
        let s = (source >> shift) & 255;
        let t = (target >> shift) & 255;
        (s + (t * keep + 127) / 255).min(255) << shift
    };
    channel(24) | channel(16) | channel(8) | channel(0)
}

/// A point in device pixels.
pub type Point = (f64, f64);

impl Canvas {
    /// Even-odd fill of closed rings with 8×4 supersampled coverage: exact for edges on quarter pixels, which is
    /// where every HGSS shape lands at 1×, so it matches Core Graphics' antialiased fill there. Eight columns
    /// keep every sample off a 45° edge through pixel corners, so such an edge covers exactly half a pixel.
    pub fn fill_rings(&mut self, rings: &[Vec<Point>], color: u32, opacity: f64) {
        let points = rings.iter().flatten();
        let (mut top, mut bottom) = (f64::MAX, f64::MIN);
        let (mut left, mut right) = (f64::MAX, f64::MIN);
        for &(x, y) in points {
            (left, right, top, bottom) = (left.min(x), right.max(x), top.min(y), bottom.max(y));
        }
        if left > right {
            return;
        }
        let x0 = left.floor().max(0.0) as usize;
        let x1 = (right.ceil().min(f64::from(self.width)).max(0.0)) as usize;
        let y0 = top.floor().max(0.0) as usize;
        let y1 = (bottom.ceil().min(f64::from(self.height)).max(0.0)) as usize;
        if x0 >= x1 {
            return;
        }
        let mut hits = vec![0u8; x1 - x0];
        let mut crossings = Vec::new();
        for y in y0..y1 {
            hits.iter_mut().for_each(|h| *h = 0);
            for sub_y in 0..4 {
                let sy = y as f64 + (f64::from(sub_y) + 0.5) / 4.0;
                crossings.clear();
                for ring in rings {
                    for (i, &(ax, ay)) in ring.iter().enumerate() {
                        let (bx, by) = ring[(i + 1) % ring.len()];
                        if (ay <= sy) != (by <= sy) {
                            crossings.push(ax + (sy - ay) / (by - ay) * (bx - ax));
                        }
                    }
                }
                crossings.sort_by(f64::total_cmp);
                let samples = (x1 - x0) * 8;
                let sx = |s: usize| x0 as f64 + (s as f64 + 0.5) / 8.0;
                // The first sample at or past `v`, found from an estimate and settled with the exact test.
                let first = |v: f64, from: usize| {
                    let guess =
                        (((v - x0 as f64) * 8.0 - 0.5).ceil() - 1.0).clamp(0.0, samples as f64);
                    let mut s = (guess as usize).max(from);
                    while s > from && sx(s - 1) >= v {
                        s -= 1;
                    }
                    while s < samples && sx(s) < v {
                        s += 1;
                    }
                    s
                };
                for &[a, b] in crossings.as_chunks::<2>().0 {
                    let start = first(a, 0);
                    let end = first(b, start);
                    let mut s = start;
                    while s < end {
                        let next = ((s / 8 + 1) * 8).min(end);
                        hits[s / 8] += (next - s) as u8;
                        s = next;
                    }
                }
            }
            for (i, &h) in hits.iter().enumerate() {
                if h > 0 {
                    let target = &mut self.pixels[y * self.width as usize + x0 + i];
                    *target = blend(color, *target, opacity * f64::from(h) / 32.0);
                }
            }
        }
    }

    /// Copies premultiplied pixels with nearest-neighbour scaling, clipped to the canvas, at the given opacity.
    #[allow(clippy::too_many_arguments)]
    pub fn draw_scaled(
        &mut self,
        pixels: &[u32],
        width: u32,
        height: u32,
        (x, y): Point,
        (w, h): Point,
        opacity: f64,
    ) {
        if width == 0 || height == 0 || w <= 0.0 || h <= 0.0 {
            return;
        }
        let x0 = x.round().max(0.0) as i64;
        let y0 = y.round().max(0.0) as i64;
        let x1 = ((x + w).round() as i64).min(i64::from(self.width));
        let y1 = ((y + h).round() as i64).min(i64::from(self.height));
        let alpha = (opacity.clamp(0.0, 1.0) * 255.0).round() as u32;
        // Core Graphics without interpolation samples a shrunk picture at the pixel's start, not its centre.
        for ty in y0..y1 {
            // Core Graphics images are bottom-up: the centre is measured from the bottom edge, which picks the
            // upper pixel of each pair when a picture is shrunk 2:1 (same result as top-down when enlarging).
            let from_bottom = ((y + h - (ty as f64 + 0.5)) / h * f64::from(height)) as i64;
            let sy = (i64::from(height) - 1 - from_bottom).clamp(0, i64::from(height) - 1);
            for tx in x0..x1 {
                let sx = (((tx as f64 + 0.5 - x) / w * f64::from(width)) as i64)
                    .clamp(0, i64::from(width) - 1);
                let mut source = pixels[(sy * i64::from(width) + sx) as usize];
                if alpha < 255 {
                    let scale =
                        |shift: u32| ((((source >> shift) & 255) * alpha + 127) / 255) << shift;
                    source = scale(24) | scale(16) | scale(8) | scale(0);
                }
                let target = &mut self.pixels[(ty * i64::from(self.width) + tx) as usize];
                *target = over(source, *target);
            }
        }
    }
}

/// A decoded picture as premultiplied 0xAARRGGBB.
pub struct Image {
    pub width: u32,
    pub height: u32,
    pub pixels: Vec<u32>,
}

impl Image {
    pub fn load(path: &std::path::Path) -> Option<Image> {
        crate::sprite::load_png(path).map(Image::from_bitmap)
    }

    /// A pet sprite's first frame (`PokemonSprites/<key>.png` with its sheet; the key a dex or `unown::file_key`).
    pub fn first_frame(folder: &std::path::Path, key: impl std::fmt::Display) -> Option<Image> {
        crate::sprite::load(folder, key).map(Image::from_bitmap)
    }

    pub fn from_bitmap(bitmap: crate::sprite::Bitmap) -> Image {
        let pixels = bitmap
            .pixels
            .as_chunks::<4>()
            .0
            .iter()
            .map(|p| u32::from_le_bytes(*p))
            .collect();
        Image {
            width: bitmap.width,
            height: bitmap.height,
            pixels,
        }
    }

    /// Pixels with any alpha, for `SpriteDisplayMetrics.opaquePixels`.
    pub fn opaque_pixels(&self) -> usize {
        self.pixels.iter().filter(|p| *p >> 24 != 0).count()
    }
}

impl Image {
    /// The `w`×`h` block at (`x`, `y`), clamped to the picture.
    pub fn crop(&self, x: u32, y: u32, w: u32, h: u32) -> Image {
        let (w, h) = (
            w.min(self.width.saturating_sub(x)),
            h.min(self.height.saturating_sub(y)),
        );
        let pixels = (y..y + h)
            .flat_map(|row| {
                let start = (row * self.width + x) as usize;
                self.pixels[start..start + w as usize].iter().copied()
            })
            .collect();
        Image {
            width: w,
            height: h,
            pixels,
        }
    }
}

impl Canvas {
    /// SwiftUI `scaleEffect` about the picture's centre, then `rotationEffect` (clockwise `degrees`) about
    /// `pivot`, without interpolation. `at`/`size` place the unscaled picture; nearest source pixel per target.
    #[allow(clippy::too_many_arguments)]
    pub fn draw_affine(
        &mut self,
        image: &Image,
        (x, y): Point,
        (w, h): Point,
        (sx, sy): Point,
        degrees: f64,
        (px, py): Point,
        opacity: f64,
    ) {
        if degrees == 0.0 {
            let (cx, cy) = (x + w / 2.0, y + h / 2.0);
            let (dw, dh) = (w * sx.abs(), h * sy.abs());
            return self.draw_picture(image, (cx - dw / 2.0, cy - dh / 2.0), (dw, dh), opacity);
        }
        if image.width == 0 || image.height == 0 || w <= 0.0 || h <= 0.0 || sx == 0.0 || sy == 0.0 {
            return;
        }
        let (sin, cos) = degrees.to_radians().sin_cos();
        let (cx, cy) = (x + w / 2.0, y + h / 2.0);
        // Forward: scale about the centre, then rotate about the pivot.
        let forward = |u: f64, v: f64| {
            let (qx, qy) = (cx + (u - cx) * sx - px, cy + (v - cy) * sy - py);
            (px + qx * cos - qy * sin, py + qx * sin + qy * cos)
        };
        let corners = [
            forward(x, y),
            forward(x + w, y),
            forward(x, y + h),
            forward(x + w, y + h),
        ];
        let left = corners
            .iter()
            .map(|c| c.0)
            .fold(f64::MAX, f64::min)
            .floor()
            .max(0.0) as i64;
        let right = (corners.iter().map(|c| c.0).fold(f64::MIN, f64::max).ceil() as i64)
            .min(i64::from(self.width));
        let top = corners
            .iter()
            .map(|c| c.1)
            .fold(f64::MAX, f64::min)
            .floor()
            .max(0.0) as i64;
        let bottom = (corners.iter().map(|c| c.1).fold(f64::MIN, f64::max).ceil() as i64)
            .min(i64::from(self.height));
        let alpha = (opacity.clamp(0.0, 1.0) * 255.0).round() as u32;
        for ty in top..bottom {
            for tx in left..right {
                // Inverse: unrotate about the pivot, then unscale about the centre.
                let (qx, qy) = (tx as f64 + 0.5 - px, ty as f64 + 0.5 - py);
                let (rx, ry) = (px + qx * cos + qy * sin, py - qx * sin + qy * cos);
                let (u, v) = (cx + (rx - cx) / sx, cy + (ry - cy) / sy);
                let (fu, fv) = ((u - x) / w, (v - y) / h);
                if !(0.0..1.0).contains(&fu) || !(0.0..1.0).contains(&fv) {
                    continue;
                }
                let sxp = (fu * f64::from(image.width)) as usize;
                let syp = (fv * f64::from(image.height)) as usize;
                let mut source = image.pixels[syp * image.width as usize + sxp];
                if source >> 24 == 0 {
                    continue;
                }
                if alpha < 255 {
                    let scale =
                        |shift: u32| ((((source >> shift) & 255) * alpha + 127) / 255) << shift;
                    source = scale(24) | scale(16) | scale(8) | scale(0);
                }
                let target = &mut self.pixels[(ty * i64::from(self.width) + tx) as usize];
                *target = over(source, *target);
            }
        }
    }

    /// A DS OBJ (`HGSSSpritePlaneCompositor`): `image` covers `origin`..`origin + size` relative to `position`, is
    /// scaled about `pivot` and turned clockwise by `degrees` about `position + pivot`, all in points; `k` maps
    /// points to pixels. `blend` is BLDALPHA (EVA, EVB): each channel becomes min(255, (OBJ·EVA + below·EVB) / 16).
    #[allow(clippy::too_many_arguments)]
    pub fn draw_object(
        &mut self,
        image: &Image,
        position: Point,
        origin: Point,
        size: Point,
        pivot: Point,
        scale: Point,
        degrees: f64,
        blend: (i64, i64),
        k: f64,
    ) {
        self.draw_masked_object(
            image,
            position,
            origin,
            size,
            pivot,
            scale,
            degrees,
            blend,
            k,
            ObjectMask::default(),
        );
    }

    /// `draw_object` with OBJ mosaic and a window that hides OBJ.
    #[allow(clippy::too_many_arguments)]
    pub fn draw_masked_object(
        &mut self,
        image: &Image,
        (x, y): Point,
        (ox, oy): Point,
        (w, h): Point,
        (px, py): Point,
        (sx, sy): Point,
        degrees: f64,
        (eva, evb): (i64, i64),
        k: f64,
        mask: ObjectMask,
    ) {
        if image.width == 0 || image.height == 0 || w <= 0.0 || h <= 0.0 || sx == 0.0 || sy == 0.0 {
            return;
        }
        let (sin, cos) = degrees.to_radians().sin_cos();
        let forward = |u: f64, v: f64| {
            let (dx, dy) = ((u - px) * sx, (v - py) * sy);
            (
                (x + px + dx * cos - dy * sin) * k,
                (y + py + dx * sin + dy * cos) * k,
            )
        };
        let corners = [
            forward(ox, oy),
            forward(ox + w, oy),
            forward(ox, oy + h),
            forward(ox + w, oy + h),
        ];
        let bound = |pick: fn(&(f64, f64)) -> f64, low: bool| {
            let values = corners.iter().map(pick);
            if low {
                values.fold(f64::MAX, f64::min).floor()
            } else {
                values.fold(f64::MIN, f64::max).ceil()
            }
        };
        let left = bound(|c| c.0, true).max(0.0) as i64;
        let right = (bound(|c| c.0, false) as i64).min(i64::from(self.width));
        let top = bound(|c| c.1, true).max(0.0) as i64;
        let bottom = (bound(|c| c.1, false) as i64).min(i64::from(self.height));
        let (a, b) = (eva.clamp(0, 16) as u32, evb.clamp(0, 16) as u32);
        // The opaque texel at a screen point (in points), if any.
        let texel = |qx: f64, qy: f64| {
            let (qx, qy) = (qx - x - px, qy - y - py);
            let (rx, ry) = (qx * cos + qy * sin, -qx * sin + qy * cos);
            let (u, v) = (px + rx / sx, py + ry / sy);
            let (fu, fv) = ((u - ox) / w, (v - oy) / h);
            if !(0.0..1.0).contains(&fu) || !(0.0..1.0).contains(&fv) {
                return None;
            }
            let source = image.pixels[(fv * f64::from(image.height)) as usize
                * image.width as usize
                + (fu * f64::from(image.width)) as usize];
            (source >> 24 != 0).then_some(source)
        };
        for ty in top..bottom {
            for tx in left..right {
                let (qx, qy) = ((tx as f64 + 0.5) / k, (ty as f64 + 0.5) / k);
                if mask.hidden.is_some_and(|(hx, hy, hw, hh)| {
                    qx >= hx && qx < hx + hw && qy >= hy && qy < hy + hh
                }) {
                    continue;
                }
                let Some(own) = texel(qx, qy) else {
                    continue;
                };
                // GPU2D's OBJ mosaic: screen-aligned DS blocks copy their first texel; a transparent one hides.
                let source = match mask.mosaic {
                    Some((bw, bh)) => {
                        let (dx, dy) = ((qx / 2.0).floor() as i64, (qy / 2.0).floor() as i64);
                        let (bx, by) =
                            (dx - dx.rem_euclid(bw.max(1)), dy - dy.rem_euclid(bh.max(1)));
                        let Some(block) = texel(bx as f64 * 2.0 + 1.0, by as f64 * 2.0 + 1.0)
                        else {
                            continue;
                        };
                        block
                    }
                    None => own,
                };
                let target = &mut self.pixels[(ty * i64::from(self.width) + tx) as usize];
                let mix = |shift: u32| {
                    let (s, d) = ((source >> shift) & 255, (*target >> shift) & 255);
                    ((s * a + d * b) / 16).min(255) << shift
                };
                *target = OPAQUE | mix(16) | mix(8) | mix(0);
            }
        }
    }

    pub fn draw_picture(&mut self, image: &Image, at: Point, size: Point, opacity: f64) {
        self.draw_scaled(&image.pixels, image.width, image.height, at, size, opacity);
    }

    /// SwiftUI `resizable(capInsets:)` with `.interpolation(.none)`: corners of `cap` source pixels kept,
    /// edges and centre stretched, every source pixel drawn `scale` device pixels wide at the corners.
    pub fn draw_nine_slice(
        &mut self,
        image: &Image,
        cap: u32,
        scale: f64,
        (x, y): Point,
        (w, h): Point,
    ) {
        let c = f64::from(cap) * scale;
        let columns = [
            (0, cap, x, c),
            (cap, image.width - 2 * cap, x + c, w - 2.0 * c),
            (image.width - cap, cap, x + w - c, c),
        ];
        let rows = [
            (0, cap, y, c),
            (cap, image.height - 2 * cap, y + c, h - 2.0 * c),
            (image.height - cap, cap, y + h - c, c),
        ];
        for &(sy, sh, dy, dh) in &rows {
            for &(sx, sw, dx, dw) in &columns {
                let part: Vec<u32> = (sy..sy + sh)
                    .flat_map(|row| (sx..sx + sw).map(move |column| (row, column)))
                    .map(|(row, column)| image.pixels[(row * image.width + column) as usize])
                    .collect();
                self.draw_scaled(&part, sw, sh, (dx, dy), (dw, dh), 1.0);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A 2 × 1 picture turned 90° clockwise about its centre stands upright: left pixel on top.
    #[test]
    fn affine_turns_clockwise_about_the_pivot() {
        let image = Image {
            width: 2,
            height: 1,
            pixels: vec![0xFFFF_0000, 0xFF00_00FF],
        };
        let mut canvas = Canvas::new(4, 4, 0);
        canvas.draw_affine(
            &image,
            (1.0, 1.5),
            (2.0, 1.0),
            (1.0, 1.0),
            90.0,
            (2.0, 2.0),
            1.0,
        );
        assert_eq!(canvas.pixels[4 + 2], 0xFFFF_0000);
        assert_eq!(canvas.pixels[2 * 4 + 2], 0xFF00_00FF);
        // Doubling the width before turning makes it two pixels tall per source pixel.
        let mut wide = Canvas::new(4, 6, 0);
        wide.draw_affine(
            &image,
            (1.0, 2.5),
            (2.0, 1.0),
            (2.0, 1.0),
            90.0,
            (2.0, 3.0),
            1.0,
        );
        let red = (0..6)
            .filter(|r| wide.pixels[r * 4 + 2] == 0xFFFF_0000)
            .count();
        assert_eq!(red, 2);
    }
}

/// `HGSSSpritePlaneCompositor`'s per-OBJ extras: MOSAIC block size (DS pixels) and a window rectangle (points)
/// inside which OBJ are not shown.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct ObjectMask {
    pub mosaic: Option<(i64, i64)>,
    pub hidden: Option<(f64, f64, f64, f64)>,
}

#[cfg(test)]
mod object_tests {
    use super::*;

    /// BLDALPHA: (OBJ·EVA + below·EVB) / 16 per channel; a flipped OBJ samples mirrored columns.
    #[test]
    fn objects_blend_with_the_layer_below() {
        let mut canvas = Canvas::new(4, 1, 0xFF20_2020);
        let image = Image {
            width: 2,
            height: 1,
            pixels: vec![0xFFFF_0000, 0xFF00_00FF],
        };
        canvas.draw_object(
            &image,
            (0.0, 0.0),
            (0.0, 0.0),
            (2.0, 1.0),
            (0.0, 0.0),
            (1.0, 1.0),
            0.0,
            (8, 8),
            1.0,
        );
        assert_eq!(canvas.pixels[0], 0xFF8F_1010);
        assert_eq!(canvas.pixels[2], 0xFF20_2020);
        let mut flipped = Canvas::new(4, 1, 0xFF00_0000);
        flipped.draw_object(
            &image,
            (2.0, 0.0),
            (0.0, 0.0),
            (2.0, 1.0),
            (0.0, 0.0),
            (-1.0, 1.0),
            0.0,
            (16, 0),
            1.0,
        );
        assert_eq!(flipped.pixels[0], 0xFF00_00FF);
        assert_eq!(flipped.pixels[1], 0xFFFF_0000);
    }

    /// OBJ mosaic copies each screen-aligned DS block's first texel; a window hides the OBJ inside it.
    #[test]
    fn objects_take_mosaic_blocks_and_windows() {
        let image = Image {
            width: 4,
            height: 1,
            pixels: vec![0xFFFF_0000, 0xFF00_FF00, 0xFF00_00FF, 0xFFFF_FFFF],
        };
        let mut canvas = Canvas::new(8, 2, 0xFF00_0000);
        let draw = |canvas: &mut Canvas, mask| {
            canvas.draw_masked_object(
                &image,
                (0.0, 0.0),
                (0.0, 0.0),
                (8.0, 2.0),
                (0.0, 0.0),
                (1.0, 1.0),
                0.0,
                (16, 0),
                1.0,
                mask,
            )
        };
        draw(
            &mut canvas,
            ObjectMask {
                mosaic: Some((2, 1)),
                hidden: None,
            },
        );
        assert_eq!(
            &canvas.pixels[..8],
            [
                0xFFFF_0000,
                0xFFFF_0000,
                0xFFFF_0000,
                0xFFFF_0000,
                0xFF00_00FF,
                0xFF00_00FF,
                0xFF00_00FF,
                0xFF00_00FF
            ]
        );
        let mut windowed = Canvas::new(8, 2, 0xFF00_0000);
        draw(
            &mut windowed,
            ObjectMask {
                mosaic: None,
                hidden: Some((0.0, 0.0, 4.0, 2.0)),
            },
        );
        assert_eq!(windowed.pixels[0], 0xFF00_0000);
        assert_eq!(windowed.pixels[4], 0xFF00_00FF);
    }
}
