//! macOS `ProfilePetGIF` and `ProfilePetTimeline`: the profile GIF's staged loop. The pet walks right with a hop,
//! dances at the right end and walks back with a second hop, bobbing all the way like the desktop pet during AI
//! work, on a transparent canvas. The encoder is GIF89a with one palette and only the moving part in each frame.

use crate::canvas::Image;
use crate::pet_layout::{TILT, dance_bounce, jump_scale};
use crate::ui::pet_page::{WALK_SPEED, hop_lift};

/// 0.03 s, near the desktop pet's 30 a second: browsers slow shorter GIF delays to 0.1 s, and a 0.36 s bob takes
/// exactly 12 frames.
const DELAY_CS: u16 = 3;
const BOB: f64 = 0.36;
const FRAMES_PER_BOB: usize = 12;
const FIRST_HOP: f64 = 1.0;
const CROUCH: f64 = 0.08;
const AIR: f64 = 0.4;
/// At 1×; 640 px at 2×, narrower than a README column (about 830 px) so GitHub never shrinks the pixels.
const WIDTH: f64 = 320.0;
const MARGIN: f64 = 4.0;
const HOP_HEIGHT: f64 = 28.0;
const RISE: f64 = 6.0;

/// The HGSS front pictures whose body points right; the others point left or straight ahead (macOS looked at all 251,
/// 2026-12-24). Lapras, Eevee, Meganium, Furret and Houndour only turn their heads left.
const FRONTS_FACING_RIGHT: [u32; 9] = [8, 94, 97, 131, 133, 154, 162, 228, 245];

pub fn front_faces_right(dex: u32) -> bool {
    FRONTS_FACING_RIGHT.contains(&dex)
}

/// `frontPicture`: the picture the game's own screens show (`HGSSPokemonEntry`), trimmed so the feet touch the text.
pub fn front(
    resources: &std::path::Path,
    dex: u32,
    form: Option<&str>,
    female: bool,
    shiny: bool,
) -> Option<Image> {
    let mut names = crate::entry::sheet_names(dex, form, female, shiny, false);
    if shiny {
        names.extend(crate::entry::sheet_names(dex, form, female, false, false));
    }
    let sheet = names.iter().find_map(|n| Image::load(&resources.join(n)))?;
    Some(crate::ui::badges::trimmed(&crate::entry::first_pose(
        &sheet,
    )))
}

/// What the GIF shows besides the pet itself.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct Look {
    pub mini: bool,
    /// 1 small, 2 normal.
    pub scale: u8,
    pub shows_name: bool,
    pub shows_level: bool,
}

/// A line of text under the pet at `scale` GIF pixels per font pixel.
struct Plate {
    art: Image,
    scale: f64,
}

impl Plate {
    fn size(&self) -> (f64, f64) {
        (
            f64::from(self.art.width) * self.scale,
            f64::from(self.art.height) * self.scale,
        )
    }
}

struct Layout<'a> {
    art: &'a Image,
    /// GIF pixels per sprite pixel.
    unit: f64,
    plates: Vec<Plate>,
    margin: f64,
    /// The widest of the sprite and its text.
    body: f64,
    range: f64,
    speed: f64,
    size: (usize, usize),
    faces_right: bool,
    bob: f64,
}

/// Where the pet is at a moment: its place, direction and height, and its squash while hopping.
struct Step {
    x: f64,
    right: bool,
    lift: f64,
    bounce: f64,
    squash: (f64, f64),
}

impl Layout<'_> {
    /// Rounded up to whole bobs, so the last frame's bob runs into the first.
    fn bobs(&self) -> usize {
        ((2.0 * self.range / self.speed + 6.0 * BOB) / BOB).ceil() as usize
    }

    fn step(&self, frame: usize) -> Step {
        let t = frame as f64 * f64::from(DELAY_CS) / 100.0;
        let leg = self.range / self.speed;
        let stay = self.bobs() as f64 * BOB - 2.0 * leg;
        let (x, right, hop) = if t < leg {
            (t * self.speed, true, Some(FIRST_HOP))
        } else if t < leg + stay {
            (self.range, false, None)
        } else {
            let back = t - leg - stay;
            (
                self.range - back * self.speed,
                false,
                Some(leg + stay + leg / 2.0),
            )
        };
        // The dance pauses in the air so the jump's own squash and stretch reads clearly.
        let since = hop
            .map(|start| t - start)
            .filter(|s| (0.0..CROUCH + AIR + 0.18).contains(s));
        Step {
            x,
            right,
            lift: since.map_or(0.0, hop_lift),
            bounce: since.map_or_else(|| dance_bounce(t), |_| 0.0),
            squash: since.map_or((1.0, 1.0), |s| jump_scale(s, CROUCH, AIR)),
        }
    }
}

/// The pet's GIF: `art` (its sprite or, for `look.mini`, its menu icon) with `lines` of Galmuri9 text under it. The
/// full pet's text is one line, the mini pet's one line each. `faces_right`: the art already looks right.
pub fn render(art: &Image, lines: &[Image], look: Look, faces_right: bool) -> Option<Vec<u8>> {
    if art.width == 0 || art.height == 0 {
        return None;
    }
    let scale = f64::from(look.scale.clamp(1, 2));
    let unit = scale.min(if look.mini { 2.0 } else { 1.5 });
    let sprite = (f64::from(art.width) * unit, f64::from(art.height) * unit);
    let room = f64::from(art.width) * 2.0 * 0.75;
    let plates: Vec<Plate> = lines
        .iter()
        .map(|line| Plate {
            art: line.crop(0, 0, line.width, line.height),
            scale: if look.mini {
                (room / f64::from(line.width.max(1))).min(1.0)
            } else {
                scale
            },
        })
        .collect();
    let text: f64 = plates.iter().map(|p| p.size().1).sum();
    let body = plates.iter().fold(sprite.0, |w, p| w.max(p.size().0));
    let bob = if look.mini { RISE / 2.0 } else { RISE };
    let (width, margin) = (WIDTH * scale, MARGIN * scale);
    let height = sprite.1 + text + (HOP_HEIGHT + bob) * unit + 2.0 * margin;
    let layout = Layout {
        art,
        unit,
        plates,
        margin,
        body,
        range: (width - body - 2.0 * margin).max(1.0),
        speed: WALK_SPEED * scale,
        size: (width as usize, height.ceil() as usize),
        faces_right,
        bob,
    };
    Some(encode(&layout))
}

/// The picture's opaque colour, or None where it is see-through.
fn opaque(pixel: u32) -> Option<u32> {
    let a = pixel >> 24;
    let full = |shift: u32| ((pixel >> shift & 255) * 255 / a.max(1)).min(255) << shift;
    (a >= 128).then(|| full(16) | full(8) | full(0))
}

/// At most 255 colours, so index 0 stays the see-through one. A picture with more loses low bits until it fits.
struct Palette {
    colours: Vec<u32>,
    mask: u32,
}

impl Palette {
    fn of<'a>(images: impl Iterator<Item = &'a Image> + Clone) -> Palette {
        (0..8)
            .map(|bits| {
                let mask = (0xFF << bits & 0xFF) * 0x01_0101;
                let mut colours: Vec<u32> = images
                    .clone()
                    .flat_map(|i| i.pixels.iter())
                    .filter_map(|p| opaque(*p))
                    .map(|c| c & mask)
                    .collect();
                colours.sort_unstable();
                colours.dedup();
                Palette { colours, mask }
            })
            .find(|p| p.colours.len() <= 255)
            .unwrap_or(Palette {
                colours: vec![0],
                mask: 0,
            })
    }

    fn index(&self, pixel: u32) -> u8 {
        opaque(pixel)
            .and_then(|c| self.colours.binary_search(&(c & self.mask)).ok())
            .map_or(0, |i| i as u8 + 1)
    }

    /// Bits a pixel: the table holds `1 << bits` entries.
    fn bits(&self) -> u32 {
        (self.colours.len() as u32 + 1)
            .next_power_of_two()
            .trailing_zeros()
            .max(2)
    }
}

/// An image as palette indexes.
struct Indexed {
    width: usize,
    height: usize,
    pixels: Vec<u8>,
}

impl Indexed {
    fn of(image: &Image, palette: &Palette) -> Indexed {
        Indexed {
            width: image.width as usize,
            height: image.height as usize,
            pixels: image.pixels.iter().map(|p| palette.index(*p)).collect(),
        }
    }

    fn at(&self, x: f64, y: f64) -> u8 {
        if x < 0.0 || y < 0.0 || x >= self.width as f64 || y >= self.height as f64 {
            return 0;
        }
        self.pixels[y as usize * self.width + x as usize]
    }
}

struct Frame {
    width: usize,
    height: usize,
    pixels: Vec<u8>,
}

impl Frame {
    /// Fills the box from `x0`,`y0` to `x1`,`y1`, clipped, with what `colour` gives each pixel's centre.
    fn draw(&mut self, (x0, y0, x1, y1): (f64, f64, f64, f64), colour: impl Fn(f64, f64) -> u8) {
        for y in y0.max(0.0) as usize..(y1.ceil().max(0.0) as usize).min(self.height) {
            for x in x0.max(0.0) as usize..(x1.ceil().max(0.0) as usize).min(self.width) {
                let index = colour(x as f64 + 0.5, y as f64 + 0.5);
                if index != 0 {
                    self.pixels[y * self.width + x] = index;
                }
            }
        }
    }

    /// The drawn part (x, y, width, height); one pixel of an empty frame.
    fn bounds(&self) -> (usize, usize, usize, usize) {
        let (mut x0, mut y0, mut x1, mut y1) = (self.width, self.height, 0, 0);
        for (y, row) in self.pixels.chunks(self.width).enumerate() {
            if let Some(first) = row.iter().position(|p| *p != 0) {
                let last = row.iter().rposition(|p| *p != 0).unwrap_or(first);
                (x0, x1) = (x0.min(first), x1.max(last + 1));
                (y0, y1) = (y0.min(y), y + 1);
            }
        }
        if x1 == 0 {
            (0, 0, 1, 1)
        } else {
            (x0, y0, x1 - x0, y1 - y0)
        }
    }
}

fn draw(layout: &Layout, sprite: &Indexed, plates: &[Indexed], step: &Step, frame: &mut Frame) {
    frame.pixels.fill(0);
    // Whole pixels, so the pixel art never resamples unevenly as it walks.
    let centre = (layout.margin + step.x + layout.body / 2.0).round();
    let mut foot = layout.size.1 as f64 - layout.margin;
    for (plate, art) in layout.plates.iter().zip(plates).rev() {
        let (w, h) = plate.size();
        let (left, top) = ((centre - w / 2.0).round(), (foot - h).round());
        frame.draw((left, top, left + w, top + h), |x, y| {
            art.at((x - left) / plate.scale, (y - top) / plate.scale)
        });
        foot -= h;
    }
    // Around the feet: rise, tilt with the bob, squash, and face the walking direction.
    let sign = if step.right == layout.faces_right {
        1.0
    } else {
        -1.0
    };
    let feet = foot.round() - ((step.lift + layout.bob * step.bounce) * layout.unit).round();
    let (sin, cos) = (sign * step.bounce * TILT).to_radians().sin_cos();
    let (w, h) = (
        f64::from(layout.art.width) * layout.unit,
        f64::from(layout.art.height) * layout.unit,
    );
    let reach = w.hypot(h) * 1.2;
    let area = (centre - reach, feet - reach, centre + reach, feet + reach);
    frame.draw(area, |x, y| {
        let (dx, up) = (x - centre, feet - y);
        let along = (dx * cos - up * sin) / (step.squash.0 * sign);
        let above = (dx * sin + up * cos) / step.squash.1;
        sprite.at((along + w / 2.0) / layout.unit, (h - above) / layout.unit)
    });
}

fn encode(layout: &Layout) -> Vec<u8> {
    let palette =
        Palette::of(std::iter::once(layout.art).chain(layout.plates.iter().map(|p| &p.art)));
    let sprite = Indexed::of(layout.art, &palette);
    let plates: Vec<Indexed> = layout
        .plates
        .iter()
        .map(|p| Indexed::of(&p.art, &palette))
        .collect();
    let (width, height) = layout.size;
    let bits = palette.bits();
    let mut out = b"GIF89a".to_vec();
    let word = |out: &mut Vec<u8>, v: usize| out.extend((v as u16).to_le_bytes());
    word(&mut out, width);
    word(&mut out, height);
    out.extend([0xF0 | (bits - 1) as u8, 0, 0]);
    for i in 0..1usize << bits {
        let c = i
            .checked_sub(1)
            .and_then(|i| palette.colours.get(i))
            .copied()
            .unwrap_or(0);
        out.extend([(c >> 16) as u8, (c >> 8) as u8, c as u8]);
    }
    out.extend(b"\x21\xFF\x0BNETSCAPE2.0\x03\x01\x00\x00\x00");
    let mut frame = Frame {
        width,
        height,
        pixels: vec![0; width * height],
    };
    for index in 0..layout.bobs() * FRAMES_PER_BOB {
        draw(layout, &sprite, &plates, &layout.step(index), &mut frame);
        let (x, y, w, h) = frame.bounds();
        // Disposal 2 clears the frame before the next one; index 0 is see-through.
        out.extend([0x21, 0xF9, 4, 0b1001]);
        out.extend(DELAY_CS.to_le_bytes());
        out.extend([0, 0, 0x2C]);
        for v in [x, y, w, h] {
            word(&mut out, v);
        }
        out.push(0);
        let pixels = (y..y + h).flat_map(|row| {
            let start = row * width + x;
            frame.pixels[start..start + w].iter().copied()
        });
        lzw(pixels, bits, &mut out);
    }
    out.push(0x3B);
    out
}

/// GIF's LZW, in its 255-byte blocks.
fn lzw(pixels: impl Iterator<Item = u8>, bits: u32, out: &mut Vec<u8>) {
    let clear = 1u16 << bits;
    out.push(bits as u8);
    let mut data: Vec<u8> = Vec::new();
    let (mut buffer, mut held) = (0u32, 0u32);
    let mut emit = |code: u16, size: u32| {
        buffer |= u32::from(code) << held;
        held += size;
        while held >= 8 {
            data.push(buffer as u8);
            buffer >>= 8;
            held -= 8;
        }
    };
    // `table[prefix << bits | pixel]`: the code for that run, 0 when it has none.
    let mut table = vec![0u16; 4096 << bits];
    let (mut next, mut size) = (clear + 2, bits + 1);
    emit(clear, size);
    let mut run: Option<u16> = None;
    for pixel in pixels {
        let Some(prefix) = run else {
            run = Some(u16::from(pixel));
            continue;
        };
        let slot = usize::from(prefix) << bits | usize::from(pixel);
        if table[slot] != 0 {
            run = Some(table[slot]);
            continue;
        }
        emit(prefix, size);
        if next < 4096 {
            table[slot] = next;
            // The decoder is one entry behind, so codes widen after `next` itself needs the bit.
            if next == 1 << size {
                size += 1;
            }
            next += 1;
        } else {
            emit(clear, size);
            table.fill(0);
            (next, size) = (clear + 2, bits + 1);
        }
        run = Some(u16::from(pixel));
    }
    if let Some(prefix) = run {
        emit(prefix, size);
        // The decoder adds one more entry on this code.
        if next == 1 << size && size < 12 {
            size += 1;
        }
    }
    emit(clear + 1, size);
    emit(0, 7);
    for block in data.chunks(255) {
        out.push(block.len() as u8);
        out.extend(block);
    }
    out.push(0);
}

#[cfg(test)]
pub mod tests {
    use super::*;

    pub const LOOK: Look = Look {
        mini: false,
        scale: 2,
        shows_name: true,
        shows_level: true,
    };

    /// A left-facing pet: a red block with a blue nose on its left.
    pub fn pet(side: u32) -> Image {
        let pixels = (0..side * side)
            .map(|i| {
                if i % side < 4 {
                    0xFF00_00FF
                } else {
                    0xFFFF_0000
                }
            })
            .collect();
        Image {
            width: side,
            height: side,
            pixels,
        }
    }

    type Bounds = (usize, usize, usize, usize);

    struct Decoded {
        size: (usize, usize),
        /// Each frame's place and palette indexes.
        frames: Vec<(Bounds, Vec<u8>)>,
        table: Vec<u32>,
    }

    /// A GIF reader written from the format, not from the encoder.
    fn decode(gif: &[u8]) -> Decoded {
        assert_eq!(&gif[..6], b"GIF89a");
        let word = |i: usize| usize::from(u16::from_le_bytes([gif[i], gif[i + 1]]));
        let entries = 2usize << (gif[10] & 7);
        let table = gif[13..13 + entries * 3]
            .chunks(3)
            .map(|c| u32::from(c[0]) << 16 | u32::from(c[1]) << 8 | u32::from(c[2]))
            .collect();
        let mut i = 13 + entries * 3;
        let mut frames = Vec::new();
        let blocks = |i: &mut usize| {
            let mut data = Vec::new();
            while gif[*i] != 0 {
                let n = usize::from(gif[*i]);
                data.extend(&gif[*i + 1..*i + 1 + n]);
                *i += n + 1;
            }
            *i += 1;
            data
        };
        loop {
            match gif[i] {
                0x21 => {
                    if gif[i + 1] == 0xF9 {
                        assert_eq!((gif[i + 3], word(i + 4), gif[i + 6]), (0b1001, 3, 0));
                    } else {
                        assert_eq!(&gif[i + 3..i + 14], b"NETSCAPE2.0");
                        assert_eq!(word(i + 16), 0, "loops forever");
                    }
                    i += 2;
                    blocks(&mut i);
                }
                0x2C => {
                    let at = (word(i + 1), word(i + 3), word(i + 5), word(i + 7));
                    let bits = u32::from(gif[i + 10]);
                    i += 11;
                    let pixels = unpack(&blocks(&mut i), bits);
                    assert_eq!(pixels.len(), at.2 * at.3);
                    frames.push((at, pixels));
                }
                0x3B => break,
                other => panic!("{other:#x} at {i}"),
            }
        }
        assert_eq!(i, gif.len() - 1);
        Decoded {
            size: (word(6), word(8)),
            frames,
            table,
        }
    }

    fn unpack(data: &[u8], bits: u32) -> Vec<u8> {
        let (clear, end) = (1usize << bits, (1usize << bits) + 1);
        let fresh = || -> Vec<Vec<u8>> {
            (0..end + 1)
                .map(|i| if i < clear { vec![i as u8] } else { vec![] })
                .collect()
        };
        let (mut out, mut table, mut size) = (Vec::new(), fresh(), bits + 1);
        let mut previous: Option<usize> = None;
        let mut at = 0usize;
        loop {
            let code = (0..size as usize).fold(0usize, |code, b| {
                let bit = at + b;
                code | usize::from(data[bit / 8] >> (bit % 8) & 1) << b
            });
            at += size as usize;
            if code == clear {
                (table, size, previous) = (fresh(), bits + 1, None);
                continue;
            }
            if code == end {
                assert!(at.div_ceil(8) <= data.len());
                return out;
            }
            if let Some(p) = previous
                && table.len() < 4096
            {
                let mut run = table[p].clone();
                run.push(if code < table.len() {
                    table[code][0]
                } else {
                    run[0]
                });
                table.push(run);
            }
            out.extend(&table[code]);
            previous = Some(code);
            if table.len() == 1 << size && size < 12 {
                size += 1;
            }
        }
    }

    #[test]
    fn lzw_round_trips_flat_noisy_and_long_pictures() {
        for bits in [2u32, 4, 8] {
            for noise in [false, true] {
                let mut random = 7u32;
                let pixels: Vec<u8> = (0..60_000)
                    .map(|i: u32| {
                        random = random.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                        let v = if noise { random >> 16 } else { i / 900 };
                        (v % (1 << bits)) as u8
                    })
                    .collect();
                for length in [0, 1, 2, 5, 254, 255, 256, 4093, 60_000] {
                    let mut out = Vec::new();
                    lzw(pixels[..length].iter().copied(), bits, &mut out);
                    let (mut data, mut i) = (Vec::new(), 1);
                    while out[i] != 0 {
                        let n = usize::from(out[i]);
                        data.extend(&out[i + 1..i + 1 + n]);
                        i += n + 1;
                    }
                    assert!(unpack(&data, bits) == pixels[..length], "{bits} {length}");
                }
            }
        }
    }

    /// Spec §1: whole bobs, both directions, two hops, a transparent canvas, and the last frame running into the first.
    #[test]
    fn the_pet_walks_hops_and_turns_in_a_loop() {
        let gif = decode(&render(&pet(80), &[pet(20)], LOOK, false).unwrap());
        assert_eq!(gif.size.0, 640);
        assert_eq!(gif.frames.len() % FRAMES_PER_BOB, 0);
        let (first, last) = (gif.frames[0].0, gif.frames.last().unwrap().0);
        assert!(first.0.abs_diff(last.0) <= 3, "{first:?} {last:?}");
        // The nose leads: on the right while walking right, on the left after the turn.
        let nose_is_left = |((_, _, w, _), pixels): &(Bounds, Vec<u8>)| {
            let blue = gif.table.iter().position(|c| *c == 0xFF).unwrap() as u8;
            let row = &pixels[..w * 60];
            let mean = |c: u8| {
                let at: Vec<usize> = (0..row.len())
                    .filter(|i| row[*i] == c)
                    .map(|i| i % w)
                    .collect();
                at.iter().sum::<usize>() / at.len().max(1)
            };
            mean(blue) < w / 2
        };
        assert!(!nose_is_left(&gif.frames[24]));
        assert!(nose_is_left(&gif.frames[gif.frames.len() - 24]));
        let tops: Vec<usize> = gif.frames.iter().map(|f| f.0.1).collect();
        let rest = tops[0];
        let highest = |range: std::ops::Range<usize>| rest - tops[range].iter().min().unwrap();
        assert!(highest(33..52) > 30, "a hop in the first two seconds");
        assert!(highest(tops.len() / 2..tops.len()) > 30, "a hop back");
        assert!(highest(0..30) >= 6, "bobs while walking");
        assert!(
            gif.frames
                .iter()
                .all(|f| { f.0.0 + f.0.2 <= gif.size.0 && f.0.1 + f.0.3 <= gif.size.1 })
        );
    }

    #[test]
    fn the_small_and_mini_pets_have_their_own_sizes() {
        let size = |look: Look| {
            let g = decode(&render(&pet(32), &[pet(10)], look, false).unwrap());
            (g.size, g.frames[0].0.2)
        };
        let small = size(Look { scale: 1, ..LOOK });
        assert_eq!((small.0.0, small.1), (320, 32));
        assert_eq!(size(LOOK).1, 48);
        let mini = Look { mini: true, ..LOOK };
        assert_eq!(size(mini).1, 64);
        assert_eq!(size(Look { scale: 1, ..mini }).1, 32);
    }

    /// Too many colours lose low bits rather than failing; half-transparent edges are kept or dropped whole.
    #[test]
    fn the_palette_always_fits() {
        let rainbow = Image {
            width: 64,
            height: 64,
            pixels: (0..4096u32).map(|i| 0xFF00_0000 | (i * 4001)).collect(),
        };
        let palette = Palette::of(std::iter::once(&rainbow));
        assert!(palette.colours.len() <= 255 && palette.colours.len() > 60);
        assert!(rainbow.pixels.iter().all(|p| palette.index(*p) != 0));
        assert_eq!(opaque(0x7F00_0000), None);
        assert_eq!(opaque(0x8080_0000), Some(0xFF_0000));
    }

    /// With `PROFILE_GIF` set to a folder, writes real pets there for a look; always checks the 3 MB limit and that
    /// a real sprite keeps its colours (spec 2026-12-21-github-readme-pet-gif §1).
    #[test]
    fn real_pets_stay_small_and_keep_their_colours() {
        use crate::nameplate::name_image;
        let assets = crate::ui::reference::assets();
        let resources = assets.root();
        let font = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../macos/Projects/App/Resources/Fonts/Galmuri9.ttf"
        );
        let font = std::fs::read(font).unwrap();
        let line = |t: &str| Image::from_bitmap(name_image(&font, t).unwrap());
        for (dex, name) in [
            (6, "리자몽"),
            (25, "Pikachu"),
            (249, "루기아"),
            (95, "롱스톤"),
        ] {
            let sprite = front(resources, dex, None, false, dex == 249).unwrap();
            assert!(sprite.width <= 80 && sprite.height <= 80);
            assert_eq!(Palette::of(std::iter::once(&sprite)).mask, 0xFF_FFFF);
            let icon = resources.join(format!("PokemonMenuIcons/menu-{dex}.png"));
            let icon = Image::load(&icon).unwrap();
            for scale in [1, 2] {
                let look = Look { scale, ..LOOK };
                let mini = Look { mini: true, ..look };
                let full = render(&sprite, &[line(&format!("{name} Lv.36"))], look, false);
                let small = render(&icon, &[line(name), line("Lv.36")], mini, false);
                for (kind, gif) in [("full", full.unwrap()), ("mini", small.unwrap())] {
                    assert!(gif.len() < 3_000_000, "{dex} {kind} {}", gif.len());
                    if let Some(folder) = std::env::var_os("PROFILE_GIF") {
                        let file = format!("{dex}-{kind}-{scale}x.gif");
                        std::fs::write(std::path::Path::new(&folder).join(file), gif).unwrap();
                    }
                }
            }
        }
    }
}
