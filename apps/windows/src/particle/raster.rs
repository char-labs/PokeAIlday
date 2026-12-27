//! macOS `HGSSParticleCompositor` and `HGSSOriginalTextureCache`: the reference core's polygon walk into a
//! 256×192 buffer of RGB6/alpha5 colours with a Z buffer, then the DS display's 5-bit output.

use super::{Program, Projection, Quad, Sample, Vector};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

/// One texel colour: red, green and blue in 6 bits at 0, 8 and 16, alpha in 5 bits at 24.
type Color = u32;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pixel {
    pub color: Color,
    pub depth: i32,
    pub opaque_id: i64,
    pub translucent_id: i64,
    pub back_facing: bool,
    pub last_was_translucent: bool,
}

impl Default for Pixel {
    fn default() -> Pixel {
        Pixel {
            color: 0,
            depth: 0xFF_FFFF,
            opaque_id: 0,
            translucent_id: -1,
            back_facing: false,
            last_was_translucent: false,
        }
    }
}

impl Pixel {
    pub fn plot(
        &mut self,
        source: Color,
        z: i32,
        polygon_id: i64,
        front_facing: bool,
        translucent_depth_write: bool,
    ) -> bool {
        let alpha = (source >> 24) as i64;
        if alpha == 0 {
            return false;
        }
        let equal_front_over_back = front_facing && self.back_facing && !self.last_was_translucent;
        if !(z < self.depth || (equal_front_over_back && z == self.depth)) {
            return false;
        }
        if alpha == 31 {
            self.color = source;
            self.depth = z;
            self.opaque_id = polygon_id;
            // An opaque write keeps the last translucent polygon ID (move 217 tick 36).
            self.last_was_translucent = false;
        } else {
            if self.translucent_id == polygon_id {
                return false;
            }
            let destination_alpha = (self.color >> 24) as i64;
            if destination_alpha == 0 {
                self.color = source;
            } else {
                let weight = alpha + 1;
                let mut result = (alpha.max(destination_alpha) as u32) << 24;
                for shift in [0, 8, 16] {
                    let src = ((source >> shift) & 63) as i64;
                    let dst = ((self.color >> shift) & 63) as i64;
                    result |= (((src * weight + dst * (32 - weight)) >> 5) as u32) << shift;
                }
                self.color = result;
            }
            if translucent_depth_write {
                self.depth = z;
            }
            self.translucent_id = polygon_id;
            self.last_was_translucent = true;
        }
        self.back_facing = !front_facing;
        true
    }
}

/// `NNS_G2dSetupSoftwareSpriteCamera`'s depth for a picture at `z`.
pub fn pokepic_depth(z: i64) -> i32 {
    ((-z * 16 + 0x3FFF) * 0x200).clamp(0, 0xFF_FFFF) as i32
}

/// The SDK's perspective/ortho Z coefficients and the DS viewport Z conversion.
#[derive(Clone, Copy, Debug)]
pub struct DepthTransform {
    zz: i64,
    zw: i64,
    perspective: bool,
}

impl DepthTransform {
    pub fn new(near: f64, far: f64, perspective: bool) -> DepthTransform {
        let (n, f) = (near as i64, far as i64);
        let inverse = (1i64 << 44) / (n - f);
        let multiply = |v: i64| ((v as i128 * inverse as i128 + (1i128 << 31)) >> 32) as i64;
        if perspective {
            DepthTransform {
                zz: multiply(f + n),
                zw: multiply((2 * n * f + 2048) >> 12),
                perspective,
            }
        } else {
            DepthTransform {
                zz: multiply(8192),
                zw: multiply(f + n),
                perspective,
            }
        }
    }

    pub fn project(&self, view_z: f64) -> i32 {
        let z = view_z as i64;
        let clip_z = ((z * self.zz) >> 12) + self.zw;
        let w = if self.perspective { -z } else { 4096 };
        if w == 0 {
            return 0x7F_FE00;
        }
        ((clip_z * 0x4000 / w + 0x3FFF) * 0x200).clamp(0, 0xFF_FFFF) as i32
    }
}

/// A texture in RGB6/alpha5.
#[derive(Clone, Debug)]
pub struct Texture {
    pub width: usize,
    pub height: usize,
    pub pixels: Vec<Color>,
}

impl Texture {
    /// From straight 8-bit RGBA (`HGSSParticleCompositor.Texture`); `palette_alpha` is a Pokepic's polygon alpha.
    pub fn from_rgba(
        width: usize,
        height: usize,
        rgba: &[[u8; 4]],
        palette_alpha: Option<i64>,
    ) -> Texture {
        let pixels = rgba
            .iter()
            .map(|p| {
                let channel = |c: usize| -> u32 {
                    let v = p[c] as i64;
                    if palette_alpha.is_some() {
                        let value5 = (v * 31 + 127) / 255;
                        if value5 == 0 {
                            0
                        } else {
                            ((value5 << 1) + 1) as u32
                        }
                    } else {
                        ((v * 63 + 127) / 255) as u32
                    }
                };
                let mut alpha = (p[3] as i64 * 31 + 127) / 255;
                if let Some(pa) = palette_alpha {
                    alpha = ((alpha + 1) * (pa.clamp(0, 31) + 1) - 1) >> 5;
                }
                channel(0) | (channel(1) << 8) | (channel(2) << 16) | ((alpha as u32) << 24)
            })
            .collect();
        Texture {
            width,
            height,
            pixels,
        }
    }
}

/// Straight RGBA pixels of a PNG.
pub fn load_rgba(path: &Path) -> Option<Source> {
    let bytes = crate::assets::read(path).ok()?;
    let mut decoder = png::Decoder::new(std::io::Cursor::new(&bytes));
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
    let (w, h) = (info.width as usize, info.height as usize);
    let mut out = Vec::with_capacity(w * h);
    for y in 0..h {
        for x in 0..w {
            let at = y * info.line_size + x * channels;
            let p = buffer.get(at..at + channels)?;
            out.push(match channels {
                4 => [p[0], p[1], p[2], p[3]],
                3 => [p[0], p[1], p[2], 255],
                2 => [p[0], p[0], p[0], p[1]],
                _ => [p[0], p[0], p[0], 255],
            });
        }
    }
    Some((w, h, out))
}

/// `HGSSParticleTextureSampler.index`: GX clamp, repeat and mirrored repeat.
pub fn sample_index(
    pixel: i64,
    dimension: i64,
    repeats: bool,
    mirrors: bool,
    negative: bool,
) -> i64 {
    let coordinate = if negative { -pixel - 1 } else { pixel };
    if !repeats {
        return coordinate.clamp(0, dimension - 1);
    }
    let tile = coordinate.div_euclid(dimension);
    let within = coordinate - tile * dimension;
    if mirrors && tile & 1 != 0 {
        dimension - 1 - within
    } else {
        within
    }
}

/// GX_POLYGONMODE_MODULATE in RGB6/alpha5 on an exported RGB5 texel; returns 8-bit RGBA like the macOS cache.
pub fn modulate(texel: [i64; 4], vertex_color: i64, polygon_alpha: i64) -> [i64; 4] {
    let expand = |c: i64| if c == 0 { 0 } else { (c << 1) + 1 };
    let mut out = [0i64; 4];
    for channel in 0..3 {
        let texture5 = (texel[channel] * 31 + 127) / 255;
        let vertex5 = (vertex_color >> (channel * 5)) & 31;
        let value6 = ((expand(texture5) + 1) * (expand(vertex5) + 1) - 1) >> 6;
        out[channel] = (value6 * 255 + 31) / 63;
    }
    let texture_alpha = (texel[3] * 31 + 127) / 255;
    let alpha = ((texture_alpha + 1) * (polygon_alpha + 1) - 1) >> 5;
    out[3] = (alpha * 255 + 15) / 31;
    out
}

/// Every SPL draw function multiplies 5-bit particle and emitter channels, then shifts by 5.
pub fn vertex_color(particle: i64) -> i64 {
    let emitter = 32767;
    let r = ((particle & 31) * (emitter & 31)) >> 5;
    let g = (((particle >> 5) & 31) * ((emitter >> 5) & 31)) >> 5;
    let b = (((particle >> 10) & 31) * ((emitter >> 10) & 31)) >> 5;
    r | (g << 5) | (b << 10)
}

const REFERENCE_ALPHA_3_TO_5: [i64; 8] = [0, 4, 8, 13, 17, 22, 26, 31];

/// Straight RGBA pixels with their size.
type Source = (usize, usize, Vec<[u8; 4]>);
/// Name, vertex colour, tiling, texture parameter, flips and polygon alpha.
type Modulation = (String, i64, i64, i64, i64, bool, bool, i64);

/// Particle textures by name and their modulated forms (`HGSSOriginalTextureCache`), bounded.
pub struct Textures {
    folder: PathBuf,
    sources: HashMap<String, Option<Source>>,
    modulated: HashMap<Modulation, std::rc::Rc<Texture>>,
}

const MODULATED_LIMIT: usize = 512;

impl Textures {
    pub fn new(folder: PathBuf) -> Textures {
        Textures {
            folder,
            sources: HashMap::new(),
            modulated: HashMap::new(),
        }
    }

    /// Reads `names` now; a texture not among them stays missing, so drawing never opens a file.
    pub fn preloaded(folder: &Path, names: &[String]) -> Textures {
        let sources = names
            .iter()
            .map(|n| (n.clone(), load_rgba(&folder.join(format!("{n}.png")))))
            .collect();
        Textures {
            folder: PathBuf::new(),
            sources,
            modulated: HashMap::new(),
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn get(
        &mut self,
        name: &str,
        color: i64,
        tile_s: i64,
        tile_t: i64,
        parameter: Option<i64>,
        flip_s: bool,
        flip_t: bool,
        polygon_alpha: i64,
    ) -> Option<std::rc::Rc<Texture>> {
        let key = (
            name.to_owned(),
            color,
            tile_s,
            tile_t,
            parameter.unwrap_or(-1),
            flip_s,
            flip_t,
            polygon_alpha,
        );
        if let Some(t) = self.modulated.get(&key) {
            return Some(t.clone());
        }
        let folder = &self.folder;
        let reads = !folder.as_os_str().is_empty();
        let source = self
            .sources
            .entry(name.to_owned())
            .or_insert_with(|| {
                reads
                    .then(|| load_rgba(&folder.join(format!("{name}.png"))))
                    .flatten()
            })
            .as_ref()?;
        let (sw, sh, pixels) = (source.0 as i64, source.1 as i64, &source.2);
        let (repeat_s, repeat_t) = (1i64 << tile_s.clamp(0, 3), 1i64 << tile_t.clamp(0, 3));
        let (width, height) = (sw * repeat_s, sh * repeat_t);
        let repeat_mask = parameter.map_or(3, |p| (p >> 12) & 3);
        let mirror_mask = parameter.map_or(0, |p| (p >> 14) & 3);
        let a3i5 = parameter.is_some_and(|p| p & 15 == 1);
        let mut out = Vec::with_capacity((width * height) as usize);
        for y in 0..height {
            for x in 0..width {
                let sx = sample_index(x, sw, repeat_mask & 1 != 0, mirror_mask & 1 != 0, flip_s);
                let sy = sample_index(y, sh, repeat_mask & 2 != 0, mirror_mask & 2 != 0, flip_t);
                let p = pixels[(sy * sw + sx) as usize];
                let mut texel = [p[0] as i64, p[1] as i64, p[2] as i64, p[3] as i64];
                // The reference core widens A3I5's 3-bit alpha with its own table.
                if a3i5 {
                    texel[3] =
                        (REFERENCE_ALPHA_3_TO_5[((texel[3] * 7 + 127) / 255) as usize] * 255 + 15)
                            / 31;
                }
                let m = modulate(texel, color, polygon_alpha);
                out.push([m[0] as u8, m[1] as u8, m[2] as u8, m[3] as u8]);
            }
        }
        let texture = std::rc::Rc::new(Texture::from_rgba(
            width as usize,
            height as usize,
            &out,
            None,
        ));
        if self.modulated.len() >= MODULATED_LIMIT {
            self.modulated.clear();
        }
        self.modulated.insert(key, texture.clone());
        Some(texture)
    }
}

/// A Pokémon picture drawn in the 3D plane (`PokepicCommand`).
pub struct Pokepic<'a> {
    pub width: usize,
    pub height: usize,
    /// Straight 8-bit RGBA.
    pub rgba: &'a [[u8; 4]],
    /// TL, TR, BR, BL in the 512×384 canvas.
    pub corners: [(f64, f64); 4],
    pub z: i64,
    pub polygon_id: i64,
    pub alpha: i64,
    /// Texel origin in the source 240×240 atlas.
    pub atlas_origin: (i64, i64),
}

#[derive(Clone, Copy, Debug)]
struct Point {
    /// 28.4 fixed point.
    x: i64,
    y: i64,
    u: f32,
    v: f32,
    reciprocal: f32,
    z: f32,
}

struct Polygon {
    texture: std::rc::Rc<Texture>,
    polygon_id: i64,
    translucent: bool,
    atlas_origin: (i64, i64),
    points: Vec<Point>,
}

pub const WIDTH: usize = 256;
pub const HEIGHT: usize = 192;

/// Renders one frame of samples (and pictures, drawn after them) into 256×192 premultiplied 0xAARRGGBB.
pub fn render(
    samples: &[Sample],
    programs: &HashMap<i64, &Program>,
    projection: &dyn Fn(&Sample) -> Projection,
    pokepics: &[Pokepic],
    textures: &mut Textures,
) -> Option<Vec<u32>> {
    if samples.is_empty() && pokepics.is_empty() {
        return None;
    }
    let mut buffer = vec![Pixel::default(); WIDTH * HEIGHT];
    let mut polygons: Vec<Polygon> = Vec::new();
    for sample in samples {
        let Some(program) = programs.get(&sample.program_index) else {
            continue;
        };
        let Some(emitter) = program.emitters.get(sample.emitter) else {
            continue;
        };
        let particle = &sample.particle;
        let Some(name) = usize::try_from(particle.texture)
            .ok()
            .and_then(|t| program.textures.get(t))
        else {
            continue;
        };
        if particle.opacity() <= 0.0 {
            continue;
        }
        let camera = projection(sample);
        let Some(vertices) = camera.view_quad(&Quad::of(sample, emitter)) else {
            continue;
        };
        let options = if particle.is_child {
            emitter.child_texture.as_ref()
        } else {
            None
        };
        let option = |i: usize| options.and_then(|o| o.get(i).copied());
        let parameter = program
            .texture_parameters
            .as_ref()
            .and_then(|p| p.get(particle.texture as usize).copied());
        let Some(texture) = textures.get(
            name,
            vertex_color(particle.color),
            option(0).unwrap_or(emitter.tile_s),
            option(1).unwrap_or(emitter.tile_t),
            parameter,
            option(2).map_or(emitter.flip_s, |v| v != 0),
            option(3).map_or(emitter.flip_t, |v| v != 0),
            (particle.opacity() * 31.0).round() as i64,
        ) else {
            continue;
        };
        let (near, far) = camera.clip_depths();
        let depth = DepthTransform::new(near, far, camera.is_perspective());
        let points = reference_points(&vertices, camera.fixed_projection_scale(), &depth, &texture);
        if points.len() < 3 {
            continue;
        }
        // A3I5/A5I3 make the whole polygon translucent.
        let format = parameter.unwrap_or(1) & 15;
        polygons.push(Polygon {
            translucent: format == 1
                || format == 6
                || particle.alpha < 1.0
                || particle.animated_alpha < 1.0,
            texture,
            polygon_id: particle.polygon_id,
            atlas_origin: (0, 0),
            points,
        });
    }
    // The battle renderer submits the pictures after all SPL managers.
    for pic in pokepics {
        if pic.alpha <= 0 || pic.rgba.len() != pic.width * pic.height {
            continue;
        }
        let texture = std::rc::Rc::new(Texture::from_rgba(
            pic.width,
            pic.height,
            pic.rgba,
            Some(pic.alpha),
        ));
        let z = pokepic_depth(pic.z) as f64;
        let uv = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)];
        let points = pokepic_points(
            &pic.corners,
            &uv,
            z,
            -pic.z as f32,
            &texture,
            pic.atlas_origin,
        );
        polygons.push(Polygon {
            translucent: pic.alpha < 31,
            texture,
            polygon_id: pic.polygon_id,
            atlas_origin: pic.atlas_origin,
            points,
        });
    }
    // The DS renders opaque polygons first (by bottom, then top), then translucent ones in submission order.
    let mut opaque: Vec<(usize, &Polygon)> = polygons
        .iter()
        .enumerate()
        .filter(|(_, p)| !p.translucent)
        .collect();
    let ys = |p: &Polygon| -> (f64, f64) {
        let values = p.points.iter().map(|q| q.y as f64 / 16.0);
        (
            values.clone().fold(f64::INFINITY, f64::min),
            values.fold(f64::NEG_INFINITY, f64::max),
        )
    };
    opaque.sort_by(|(li, l), (ri, r)| {
        let ((ltop, lbottom), (rtop, rbottom)) = (ys(l), ys(r));
        lbottom
            .partial_cmp(&rbottom)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then(ltop.partial_cmp(&rtop).unwrap_or(std::cmp::Ordering::Equal))
            .then(li.cmp(ri))
    });
    for polygon in opaque
        .into_iter()
        .map(|(_, p)| p)
        .chain(polygons.iter().filter(|p| p.translucent))
    {
        rasterize(polygon, &mut buffer);
    }
    Some(output(&buffer))
}

/// A picture through the software sprite camera, the single-precision clip against the screen edges and the
/// viewport transform truncated to 1/16 pixel.
fn pokepic_points(
    corners: &[(f64, f64); 4],
    uv: &[(f64, f64); 4],
    _depth: f64,
    clip_z: f32,
    texture: &Texture,
    atlas: (i64, i64),
) -> Vec<Point> {
    #[derive(Clone, Copy)]
    struct Clip {
        c: [f32; 3],
        u: f32,
        v: f32,
    }
    let w: f32 = 1024.0;
    let mut polygon: Vec<Clip> = corners
        .iter()
        .zip(uv)
        .map(|(&(cx, cy), &(u, v))| {
            let x = ((cx / 2.0) * 4096.0).round() as i64;
            let y = ((cy / 2.0) * 4096.0).round() as i64;
            let clip_x = ((x * 32768) >> 12) - 4_194_304;
            let clip_y = ((y * -43691) >> 12) + 4_194_304;
            Clip {
                c: [clip_x as f32 / 4096.0, clip_y as f32 / 4096.0, w],
                u: (u * texture.width as f64) as f32 + atlas.0 as f32,
                v: (v * texture.height as f64) as f32 + atlas.1 as f32,
            }
        })
        .collect();
    for (axis, sign) in [(0usize, -1.0f32), (0, 1.0), (1, -1.0), (1, 1.0)] {
        let outside = |p: &Clip| {
            if sign < 0.0 {
                p.c[axis] < -p.c[2]
            } else {
                p.c[axis] > p.c[2]
            }
        };
        if !polygon.iter().any(outside) {
            continue;
        }
        let intersection = |a: &Clip, b: &Clip| -> Clip {
            let (wa, wb) = if sign < 0.0 {
                (-a.c[2], -b.c[2])
            } else {
                (a.c[2], b.c[2])
            };
            let t = (a.c[axis] - wa) / ((wb - wa) - (b.c[axis] - a.c[axis]));
            let mix = |from: f32, to: f32| from + (to - from) * t;
            let mut r = Clip {
                c: [
                    mix(a.c[0], b.c[0]),
                    mix(a.c[1], b.c[1]),
                    mix(a.c[2], b.c[2]),
                ],
                u: mix(a.u, b.u),
                v: mix(a.v, b.v),
            };
            r.c[axis] = if sign < 0.0 { -r.c[2] } else { r.c[2] };
            r
        };
        let mut clipped = Vec::new();
        for i in 0..polygon.len() {
            let (from, to) = (polygon[i], polygon[(i + 1) % polygon.len()]);
            match (outside(&from), outside(&to)) {
                (false, false) => clipped.push(to),
                (false, true) => clipped.push(intersection(&from, &to)),
                (true, false) => {
                    clipped.push(intersection(&to, &from));
                    clipped.push(to);
                }
                (true, true) => {}
            }
        }
        polygon = clipped;
        if polygon.len() < 3 {
            return Vec::new();
        }
    }
    polygon
        .iter()
        .map(|p| {
            let x = (p.c[0] + p.c[2]) / (2.0 * p.c[2]) * 256.0;
            let y = 192.0 - (p.c[1] + p.c[2]) / (2.0 * p.c[2]) * 192.0;
            Point {
                x: (16.0 * x) as i64,
                y: (16.0 * y) as i64,
                u: p.u / p.c[2],
                v: p.v / p.c[2],
                reciprocal: 1.0 / p.c[2],
                z: (clip_z + p.c[2]) / (2.0 * p.c[2]),
            }
        })
        .collect()
}

/// The reference geometry path after the position matrix: the 20.12 projection multiply, single-precision
/// homogeneous clipping (left, right, bottom, top, near, far), divide and viewport transform.
fn reference_points(
    view: &[Vector],
    scale: (i64, i64),
    depth: &DepthTransform,
    texture: &Texture,
) -> Vec<Point> {
    #[derive(Clone, Copy)]
    struct Clip {
        c: [f32; 4],
        u: f32,
        v: f32,
    }
    let uv = [(0.0f32, 0.0f32), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)];
    let mut polygon: Vec<Clip> = view
        .iter()
        .zip(uv)
        .map(|(p, (u, v))| {
            let (x, y, z) = (p.x.floor() as i64, p.y.floor() as i64, p.z.floor() as i64);
            let w = if depth.perspective { -z } else { 4096 };
            let clip = [
                (x * scale.0) >> 12,
                (y * scale.1) >> 12,
                ((z * depth.zz) >> 12) + depth.zw,
                w,
            ];
            Clip {
                c: clip.map(|c| c as f32 / 4096.0),
                u: u * texture.width as f32,
                v: v * texture.height as f32,
            }
        })
        .collect();
    for (axis, sign) in [
        (0usize, -1.0f32),
        (0, 1.0),
        (1, -1.0),
        (1, 1.0),
        (2, -1.0),
        (2, 1.0),
    ] {
        let outside = |p: &Clip| {
            if sign < 0.0 {
                p.c[axis] < -p.c[3]
            } else {
                p.c[axis] > p.c[3]
            }
        };
        if !polygon.iter().any(outside) {
            continue;
        }
        let intersection = |a: &Clip, b: &Clip| -> Clip {
            let (wa, wb) = if sign < 0.0 {
                (-a.c[3], -b.c[3])
            } else {
                (a.c[3], b.c[3])
            };
            let t = (a.c[axis] - wa) / ((wb - wa) - (b.c[axis] - a.c[axis]));
            let mix = |from: f32, to: f32| from + (to - from) * t;
            let mut r = Clip {
                c: [
                    mix(a.c[0], b.c[0]),
                    mix(a.c[1], b.c[1]),
                    mix(a.c[2], b.c[2]),
                    mix(a.c[3], b.c[3]),
                ],
                u: mix(a.u, b.u),
                v: mix(a.v, b.v),
            };
            r.c[axis] = if sign < 0.0 { -r.c[3] } else { r.c[3] };
            r
        };
        let mut clipped = Vec::new();
        for i in 0..polygon.len() {
            let (from, to) = (polygon[i], polygon[(i + 1) % polygon.len()]);
            match (outside(&from), outside(&to)) {
                (false, false) => clipped.push(to),
                (false, true) => clipped.push(intersection(&from, &to)),
                (true, false) => {
                    clipped.push(intersection(&to, &from));
                    clipped.push(to);
                }
                (true, true) => {}
            }
        }
        polygon = clipped;
        if polygon.len() < 3 {
            return Vec::new();
        }
    }
    polygon
        .iter()
        .map(|p| {
            let w = if p.c[3] != 0.0 { p.c[3] } else { 0.000_000_01 };
            let x = (p.c[0] + w) / (2.0 * w) * 256.0;
            let y = 192.0 - (p.c[1] + w) / (2.0 * w) * 192.0;
            Point {
                x: (16.0 * x) as i64,
                y: (16.0 * y) as i64,
                u: p.u / w,
                v: p.v / w,
                reciprocal: 1.0 / w,
                z: (p.c[2] + w) / (2.0 * w),
            }
        })
        .collect()
}

/// One polygon edge: a 28.4 fixed-point X DDA and single-precision interpolants stepped once per scanline.
#[derive(Clone, Copy, Default)]
struct Edge {
    x: i64,
    x_step: i64,
    numerator: i64,
    denominator: i64,
    error_term: i64,
    y: i64,
    height: i64,
    u: f32,
    v: f32,
    reciprocal: f32,
    u_step: f32,
    v_step: f32,
    reciprocal_step: f32,
    z: f32,
    z_step: f32,
}

fn ceiling(value: i64) -> i64 {
    (value as f64 / 16.0).ceil() as i64
}

fn floor_div_mod(n: i64, d: i64) -> (i64, i64) {
    let (mut q, mut r) = (n / d, n % d);
    if r < 0 {
        q -= 1;
        r += d;
    }
    (q, r)
}

impl Edge {
    fn new(top: &Point, bottom: &Point) -> Edge {
        let mut e = Edge {
            denominator: 1,
            ..Default::default()
        };
        e.y = ceiling(top.y);
        e.height = ceiling(bottom.y) - e.y;
        e.x = ceiling(top.x);
        let width = ceiling(bottom.x) - e.x;
        if e.height == 0 && width == 0 {
            e.x_step = 1;
            e.u = top.u;
            e.v = top.v;
            e.reciprocal = top.reciprocal;
            e.z = top.z;
            return e;
        }
        let mut dn = bottom.y - top.y;
        let dm = bottom.x - top.x;
        if dn != 0 {
            (e.x, e.error_term) = floor_div_mod(
                dm * 16 * e.y - dm * top.y + dn * top.x - 1 + dn * 16,
                dn * 16,
            );
            (e.x_step, e.numerator) = floor_div_mod(dm * 16, dn * 16);
            e.denominator = dn * 16;
        } else {
            e.x_step = width;
            dn = 1;
        }
        let prestep = (e.y * 16 - top.y) as f32 / 16.0;
        let dy = 1.0 / (dn as f32 / 16.0);
        e.u_step = dy * (bottom.u - top.u);
        e.u = top.u + prestep * e.u_step;
        e.v_step = dy * (bottom.v - top.v);
        e.v = top.v + prestep * e.v_step;
        e.reciprocal_step = dy * (bottom.reciprocal - top.reciprocal);
        e.reciprocal = top.reciprocal + prestep * e.reciprocal_step;
        e.z_step = dy * (bottom.z - top.z);
        e.z = top.z + prestep * e.z_step;
        e
    }

    fn step(&mut self) {
        self.x += self.x_step;
        self.y += 1;
        self.height -= 1;
        self.u += self.u_step;
        self.v += self.v_step;
        self.reciprocal += self.reciprocal_step;
        self.z += self.z_step;
        self.error_term += self.numerator;
        if self.error_term >= self.denominator {
            self.x += 1;
            self.error_term -= self.denominator;
        }
    }
}

/// The reference core's convex polygon walk.
fn rasterize(polygon: &Polygon, buffer: &mut [Pixel]) {
    let mut points = polygon.points.clone();
    let count = points.len();
    if count < 3 {
        return;
    }
    let area: f64 = (0..count)
        .map(|i| {
            let (a, b) = (points[i], points[(i + 1) % count]);
            (a.x * b.y - b.x * a.y) as f64
        })
        .sum();
    if area == 0.0 {
        return;
    }
    if area < 0.0 {
        points.reverse();
    }
    let mut rotations = 0;
    while points[1..].iter().any(|p| p.y < points[0].y) && rotations < count {
        points.rotate_left(1);
        rotations += 1;
    }
    rotations = 0;
    while points[0].y == points[1].y && points[0].x > points[1].x && rotations < count {
        points.rotate_left(1);
        rotations += 1;
    }
    let (mut left_index, mut right_index) = (count, 0);
    let mut left = Edge::new(&points[0], &points[count - 1]);
    let mut right = Edge::new(&points[0], &points[1]);
    loop {
        for _ in 0..left.height.min(right.height).max(0) {
            scanline(&left, &right, polygon, area > 0.0, buffer);
            left.step();
            right.step();
        }
        let (right_done, left_done) = (right.height <= 0, left.height <= 0);
        if !right_done && !left_done {
            return;
        }
        if right_done {
            right_index += 1;
        }
        if left_done {
            left_index -= 1;
        }
        if left_index <= right_index + 1 {
            return;
        }
        if left_done {
            left = Edge::new(&points[left_index % count], &points[left_index - 1]);
        }
        if right_done {
            right = Edge::new(&points[right_index], &points[right_index + 1]);
        }
    }
}

/// The reference core's Z value: viewport depth × 0x3FFFFF, truncated, in 24 bits.
fn reference_depth(z: f32) -> i32 {
    let scaled = z * 4_194_303.0;
    if scaled <= -1.0 {
        return i32::MAX;
    }
    (((i32::MAX >> 2) as f32).min(scaled.trunc()) as i32).wrapping_shl(2)
}

fn scanline(
    left: &Edge,
    right: &Edge,
    polygon: &Polygon,
    front_facing: bool,
    buffer: &mut [Pixel],
) {
    if !(0..HEIGHT as i64).contains(&left.y) {
        return;
    }
    let (mut x, mut width) = (left.x, right.x - left.x);
    if width <= 0 {
        return;
    }
    let inverse = 1.0 / width as f32;
    let du = (right.u - left.u) * inverse;
    let dv = (right.v - left.v) * inverse;
    let dr = (right.reciprocal - left.reciprocal) * inverse;
    let dz = (right.z - left.z) * inverse;
    let (mut u, mut v, mut r, mut z) = (left.u, left.v, left.reciprocal, left.z);
    if x < 0 {
        let skipped = -x as f32;
        u += du * skipped;
        v += dv * skipped;
        r += dr * skipped;
        z += dz * skipped;
        width += x;
        x = 0;
    }
    width = width.min(WIDTH as i64 - x);
    let t = &polygon.texture;
    let (ou, ov) = polygon.atlas_origin;
    while width > 0 {
        let w = 1.0 / r;
        let sx = (((u * w).floor() as i64) - ou).clamp(0, t.width as i64 - 1) as usize;
        let sy = (((v * w).floor() as i64) - ov).clamp(0, t.height as i64 - 1) as usize;
        let depth = reference_depth(z);
        buffer[left.y as usize * WIDTH + x as usize].plot(
            t.pixels[sy * t.width + sx],
            depth,
            polygon.polygon_id,
            front_facing,
            false,
        );
        x += 1;
        width -= 1;
        u += du;
        v += dv;
        r += dr;
        z += dz;
    }
}

/// The DS display's 5-bit colour (green widened by its top bit) as premultiplied 0xAARRGGBB.
fn output(pixels: &[Pixel]) -> Vec<u32> {
    pixels
        .iter()
        .map(|p| {
            let alpha = (p.color >> 24) as i64;
            let weight = if alpha == 0 { 0 } else { alpha + 1 };
            let mut channels = [0u32; 3];
            for (i, shift) in [0, 8, 16].into_iter().enumerate() {
                let c5 = ((p.color >> shift) & 63) as i64 >> 1;
                let value = if i == 1 {
                    ((c5 << 1) | (c5 >> 4)) * 255 / 63
                } else {
                    c5 * 255 / 31
                };
                channels[i] = ((value * weight + 16) / 32) as u32;
            }
            let a = ((weight * 255 + 16) / 32) as u32;
            (a << 24) | (channels[0] << 16) | (channels[1] << 8) | channels[2]
        })
        .collect()
}
