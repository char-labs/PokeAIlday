//! macOS `HGSSEncounterField`, `WildWaitScene` and `WildWaitSky` (spec 2026-12-02-wild-waiting-field-and-party): the
//! app's own one-screen waiting meadow, drawn on a 2-point pixel grid, with the party tray or the encounter question
//! below. App colours and shapes, no HGSS source.

use super::hgss::{self, Rect};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image, over};
use crate::l10n::Language;

const UNIT: f64 = 2.0;
const HORIZON: f64 = 66.0;
const LEAD_FEET: (f64, f64) = (80.0, 94.0);
const WILD_X: f64 = 186.0;
pub const SCENE_HEIGHT: f64 = 192.0;
const GAP: f64 = 8.0;
const SLOT: (f64, f64) = ((512.0 - GAP * 4.0) / 3.0, 84.0);

// `WildWaitPalette`.
const MOON: u32 = 0xF4EFC8;
const STAR: u32 = 0xFFFFFF;
const HILL: u32 = 0x6FB57C;
const HILL_SHADE: u32 = 0x5FA56E;
const CANOPY: u32 = 0x2E6E42;
const CANOPY_LIGHT: u32 = 0x4C9358;
const CANOPY_SHADE: u32 = 0x24593A;
const TRUNK: u32 = 0x6B4A2E;
const MEADOW: u32 = 0x5BAA5C;
const MEADOW_STRIPE: u32 = 0x64B363;
const PATCH: u32 = 0x4A9A50;
const FLOWERS: [u32; 4] = [0xF25C5C, 0xFFE15A, 0xFFFFFF, 0xE58BE0];
const FLOWER_HEART: u32 = 0xFFC93F;
const BLADE: u32 = 0x2F7A3E;
const BLADE_MID: u32 = 0x3F9150;
const BLADE_TIP: u32 = 0x8BD06A;
const BUSH: u32 = 0x1E5A33;
const BUSH_LIGHT: u32 = 0x3C8F4E;
const LEAF: u32 = 0xB7E36B;
const SHADOW: u32 = 0x1A3D25;
pub const TRAY: u32 = 0x22303F;
const PLATE: u32 = 0x31465A;
const PLATE_EDGE: u32 = 0x0F1821;
const PLATE_LIGHT: u32 = 0x4C6680;
const INK: u32 = 0xF2F6FA;
const DIM: u32 = 0x8EA3B6;
const CURSOR: u32 = 0xFFD23F;
const LIVE: u32 = 0x5BE37D;
const REST: u32 = 0x7D8C99;
const ALERT: u32 = 0xE8483B;
const MALE: u32 = 0x7DB4FF;
const FEMALE: u32 = 0xFF8A80;
const HP_LOW: u32 = 0xEF5B4C;

/// `WildWaitSky`: the meadow's sky and light for one moment of the day.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Sky {
    bands: [u32; 6],
    cloud: u32,
    cloud_shade: u32,
    mountain: u32,
    mountain_light: u32,
    snow: u32,
    sun: (f64, f64, f64, f64),
    sun_color: u32,
    sun_glow: u32,
    moon: f64,
    stars: f64,
    tint: u32,
    tint_amount: f64,
}

const DAY: Sky = Sky {
    bands: [0x4F97DA, 0x5FA6E2, 0x74B5E8, 0x8DC4EC, 0xA9D3EF, 0xC7E3F1],
    cloud: 0xF6FBFF,
    cloud_shade: 0xD6E7F3,
    mountain: 0x8EAFCF,
    mountain_light: 0xAAC5DE,
    snow: 0xF2F7FB,
    sun: (132.0, 18.0, 8.0, 1.0),
    sun_color: 0xFFF3B0,
    sun_glow: 0xFFF8D8,
    moon: 0.0,
    stars: 0.0,
    tint: 0x000000,
    tint_amount: 0.0,
};
const DUSK: Sky = Sky {
    bands: [0x3B3F7A, 0x6A4C8C, 0xB45A7E, 0xE8786A, 0xF5A15E, 0xFAC66E],
    cloud: 0xF7B58A,
    cloud_shade: 0xC9707A,
    mountain: 0x6C5A86,
    mountain_light: 0x8A6C92,
    snow: 0xF3C6B4,
    sun: (136.0, 40.0, 11.0, 1.0),
    sun_color: 0xFF9A3C,
    sun_glow: 0xFFD27A,
    moon: 0.0,
    stars: 0.0,
    tint: 0xE0683A,
    tint_amount: 0.22,
};
const NIGHT: Sky = Sky {
    bands: [0x0B1030, 0x111A40, 0x18244F, 0x1F2E5C, 0x283A68, 0x324670],
    cloud: 0x3A4A74,
    cloud_shade: 0x2A365C,
    mountain: 0x25304F,
    mountain_light: 0x2E3B5C,
    snow: 0x8C9BBE,
    sun: (128.0, 84.0, 10.0, 0.0),
    sun_color: 0xFF9A3C,
    sun_glow: 0xFFD27A,
    moon: 1.0,
    stars: 1.0,
    tint: 0x0A1238,
    tint_amount: 0.55,
};
const DAWN: Sky = Sky {
    bands: [0x1E2A5A, 0x2E3F78, 0x4C5C96, 0x7F86B4, 0xC9A9C0, 0xF6CDB0],
    cloud: 0xD8D4EC,
    cloud_shade: 0x9C9CC4,
    mountain: 0x4E5E8C,
    mountain_light: 0x6A79A6,
    snow: 0xC9D2EA,
    sun: (128.0, 50.0, 9.0, 1.0),
    sun_color: 0xFFD9A0,
    sun_glow: 0xFFE9C8,
    moon: 0.0,
    stars: 0.5,
    tint: 0x2A3A7A,
    tint_amount: 0.35,
};
/// HGSS time-of-day hours with the first two morning hours as dawn; skies mix a quarter hour either side.
const SCHEDULE: [(f64, Sky); 4] = [(4.0, DAWN), (6.0, DAY), (17.0, DUSK), (20.0, NIGHT)];
const FADE: f64 = 0.25;

impl Sky {
    pub fn at(hour: f64) -> Sky {
        for (i, (start, sky)) in SCHEDULE.iter().enumerate() {
            if (hour - start).abs() < FADE {
                let before = SCHEDULE[(i + SCHEDULE.len() - 1) % SCHEDULE.len()].1;
                return before.mixed(sky, (hour - start + FADE) / (2.0 * FADE));
            }
        }
        SCHEDULE
            .iter()
            .rev()
            .find(|(s, _)| *s <= hour)
            .map_or(NIGHT, |e| e.1)
    }

    fn mixed(&self, other: &Sky, f: f64) -> Sky {
        let d = |a: f64, b: f64| a + (b - a) * f;
        let c = |a: u32, b: u32| {
            [16, 8, 0].iter().fold(0, |r, &s| {
                r | (d(f64::from(a >> s & 255), f64::from(b >> s & 255)).round() as u32) << s
            })
        };
        Sky {
            bands: std::array::from_fn(|i| c(self.bands[i], other.bands[i])),
            cloud: c(self.cloud, other.cloud),
            cloud_shade: c(self.cloud_shade, other.cloud_shade),
            mountain: c(self.mountain, other.mountain),
            mountain_light: c(self.mountain_light, other.mountain_light),
            snow: c(self.snow, other.snow),
            sun: (
                d(self.sun.0, other.sun.0),
                d(self.sun.1, other.sun.1),
                d(self.sun.2, other.sun.2),
                d(self.sun.3, other.sun.3),
            ),
            sun_color: c(self.sun_color, other.sun_color),
            sun_glow: c(self.sun_glow, other.sun_glow),
            moon: d(self.moon, other.moon),
            stars: d(self.stars, other.stars),
            tint: c(self.tint, other.tint),
            tint_amount: d(self.tint_amount, other.tint_amount),
        }
    }
}

/// A party card's facts (`WildWaitSlot`).
pub struct Member<'a> {
    pub name: String,
    pub level: u32,
    pub hp: u32,
    pub max_hp: u32,
    pub active: bool,
    pub icon: Option<&'a Image>,
}

/// The lead's facts for its sprite and the question's card (`WildWaitLeadCard`).
pub struct Lead<'a> {
    /// The front sprite's first 80×80 pose.
    pub sprite: Option<&'a Image>,
    pub female: Option<bool>,
    pub status: Option<String>,
    pub held: Option<String>,
}

/// `HGSSEncounterQuestion`: 0 배틀하기, 1 나중에.
pub struct Question {
    pub cursor: usize,
    pub can_battle: bool,
    pub trainer: Option<String>,
}

pub struct Field<'a> {
    pub progress: f64,
    pub working: bool,
    pub question: Option<Question>,
    pub members: Vec<Member<'a>>,
    pub lead: Lead<'a>,
    /// `members.len()` is 돌아가기.
    pub cursor: usize,
    pub trainer_next: bool,
    /// Seconds on the scene's clock, and the hour of day.
    pub t: f64,
    pub hour: f64,
    /// When each progress gain arrived, on the same clock.
    pub gains: Vec<f64>,
}

/// A stable per-seed value in 0..<n.
fn hash(x: i64, n: i64) -> i64 {
    i64::from((x as u32).wrapping_mul(2_654_435_761) >> 9) % n.max(1)
}

/// `bushX(progress:)`: from the right edge to where the wild Pokémon comes out.
fn bush_x(progress: f64) -> f64 {
    252.0 - (252.0 - WILD_X) * progress.clamp(0.0, 1.0)
}

struct Grid<'c> {
    canvas: &'c mut Canvas,
    k: f64,
}

impl Grid<'_> {
    fn px(&mut self, x: f64, y: f64, w: f64, h: f64, color: u32, opacity: f64) {
        let (x, y) = (x.floor() * UNIT, y.floor() * UNIT);
        hgss::fill_rect(
            self.canvas,
            Rect::new(x, y, w * UNIT, h * UNIT),
            color,
            opacity,
            self.k,
        );
    }

    fn disc(&mut self, cx: f64, cy: f64, r: f64, color: u32, opacity: f64) {
        let ri = r as i64;
        for dy in -ri..=ri {
            let half = (r * r - (dy * dy) as f64).sqrt().round();
            self.px(
                cx - half,
                cy + dy as f64,
                half * 2.0 + 1.0,
                1.0,
                color,
                opacity,
            );
        }
    }
}

impl Field<'_> {
    fn shown_progress(&self) -> f64 {
        if self.question.is_some() {
            1.0
        } else {
            self.progress
        }
    }

    fn sway(&self) -> f64 {
        0.3 + self.shown_progress() * 1.2 + if self.working { 0.5 } else { 0.0 }
    }

    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), TRAY, 1.0, k);
        let sky = Sky::at(self.hour);
        let mut grid = Grid { canvas, k };
        self.back(&mut grid, &sky);
        self.tinted(grid.canvas, &sky, |g| self.ground(g));
        self.lead_sprite(grid.canvas, k);
        self.tinted(grid.canvas, &sky, |g| self.front(g));
        if self.question.is_some() {
            self.alert(canvas, fonts, k);
        }
        self.hud(canvas, fonts, language, k);
        match &self.question {
            None => {
                let title = language.s("돌아가기");
                let style = Style::new(Face::Bold, 12.0, INK);
                let w = fonts.width(style, &title) + 24.0;
                let rect = Rect::new(504.0 - w, SCENE_HEIGHT - 8.0 - 28.0, w, 28.0);
                plate(canvas, rect, self.cursor == self.members.len(), k);
                centred(canvas, fonts, style, &title, rect, k);
                self.tray(canvas, fonts, language, k);
            }
            Some(question) => self.question_box(canvas, fonts, language, question, k),
        }
    }

    /// Draws into a layer, then lays the hour's tint over only what was drawn (`tinted`).
    fn tinted(&self, canvas: &mut Canvas, sky: &Sky, draw: impl Fn(&mut Grid)) {
        let k = self.k(canvas);
        if sky.tint_amount <= 0.0 {
            draw(&mut Grid { canvas, k });
            return;
        }
        let mut layer = Canvas::new(canvas.width, canvas.height, 0);
        draw(&mut Grid {
            canvas: &mut layer,
            k,
        });
        let amount = (sky.tint_amount * 255.0).round() as u32;
        for (target, &p) in canvas.pixels.iter_mut().zip(&layer.pixels) {
            let alpha = p >> 24;
            if alpha == 0 {
                continue;
            }
            // Source-atop: the tint at `amount` over the drawn pixel, keeping its alpha.
            let channel = |shift: u32| {
                let tint = ((sky.tint >> shift) & 255) * alpha / 255;
                let base = (p >> shift) & 255;
                ((tint * amount + base * (255 - amount) + 127) / 255) << shift
            };
            *target = over(alpha << 24 | channel(16) | channel(8) | channel(0), *target);
        }
    }

    /// The canvas's scale: the field always fills 512 points.
    fn k(&self, canvas: &Canvas) -> f64 {
        f64::from(canvas.width) / 512.0
    }

    fn back(&self, g: &mut Grid, sky: &Sky) {
        for (i, &band) in sky.bands.iter().enumerate() {
            let top = i as f64 * 11.0;
            g.px(0.0, top, 256.0, 11.0, band, 1.0);
            if i > 0 {
                for x in (0..256).step_by(2) {
                    g.px(f64::from(x), top, 1.0, 1.0, sky.bands[i - 1], 1.0);
                }
            }
        }
        // Stars that twinkle and a crescent moon, faded in by the hour.
        let moon = (200.0, 17.0);
        if sky.stars > 0.0 {
            for i in 0..36i64 {
                let (x, y) = (hash(i * 17 + 3, 256) as f64, hash(i * 31 + 7, 46) as f64);
                if (x - moon.0).abs() < 10.0 && y < 27.0 {
                    continue;
                }
                let twinkle = if (self.t * 1.3 + i as f64 * 2.1).sin() > 0.55 {
                    0.35
                } else {
                    1.0
                };
                let o = sky.stars * twinkle * if i % 3 == 0 { 1.0 } else { 0.7 };
                g.px(x, y, 1.0, 1.0, STAR, o);
                if i % 9 == 0 {
                    g.px(x - 1.0, y, 3.0, 1.0, STAR, o);
                    g.px(x, y - 1.0, 1.0, 3.0, STAR, o);
                }
            }
        }
        if sky.moon > 0.0 {
            g.disc(moon.0, moon.1, 6.0, MOON, sky.moon);
            g.disc(moon.0 + 3.0, moon.1 - 1.0, 5.0, sky.bands[1], sky.moon);
        }
        let (sx, sy, sr, amount) = sky.sun;
        if amount > 0.0 {
            let r = sr.round();
            g.disc(sx, sy, r + 4.0, sky.sun_glow, 0.5 * amount);
            g.disc(sx, sy, r, sky.sun_color, amount);
            g.disc(sx - 2.0, sy - 2.0, (r / 2.0).floor(), sky.sun_glow, amount);
        }
        for (offset, y, scale) in [(0.0, 12.0, 1.0), (110.0, 28.0, 0.7), (190.0, 8.0, 0.8)] {
            let x = (self.t * 2.0 + offset) % 320.0 - 40.0;
            let w = 28.0 * scale;
            g.px(x + 6.0, y - 4.0, w * 0.45, 4.0, sky.cloud, 1.0);
            g.px(x + w * 0.4, y - 7.0, w * 0.35, 7.0, sky.cloud, 1.0);
            g.px(x, y, w, 5.0, sky.cloud, 1.0);
            g.px(x + 2.0, y + 5.0, w - 4.0, 2.0, sky.cloud_shade, 1.0);
        }
        // Mountains with lit left faces and snow caps.
        let peaks = [
            (18.0, 34.0),
            (62.0, 26.0),
            (108.0, 36.0),
            (152.0, 24.0),
            (200.0, 32.0),
            (244.0, 28.0),
        ];
        for x in 0..256 {
            let fx = f64::from(x);
            let (mut top, mut owner) = (HORIZON, peaks[0]);
            for peak in peaks {
                let y = peak.1 + (fx - peak.0).abs() * 0.9;
                if y < top {
                    (top, owner) = (y, peak);
                }
            }
            let face = if fx < owner.0 {
                sky.mountain_light
            } else {
                sky.mountain
            };
            g.px(fx, top, 1.0, HORIZON - top, face, 1.0);
            if top < owner.1 + 5.0 {
                g.px(fx, top, 1.0, owner.1 + 5.0 - top, sky.snow, 1.0);
            }
        }
    }

    fn ground(&self, g: &mut Grid) {
        for x in 0..256 {
            let fx = f64::from(x);
            let y = (54.0 + 3.0 * (fx * 0.05).sin() + 2.0 * (fx * 0.13).sin()).round();
            g.px(fx, y, 1.0, HORIZON - y, HILL, 1.0);
            g.px(fx, y + 6.0, 1.0, HORIZON - y - 6.0, HILL_SHADE, 1.0);
        }
        // The tree line, far trees first.
        for i in 0..22i64 {
            let (x, r, base) = (
                (i * 12 + hash(i, 7)) as f64,
                (4 + hash(i + 40, 3)) as f64,
                HORIZON + 2.0,
            );
            g.px(x - 1.0, base - 4.0, 2.0, 5.0, TRUNK, 1.0);
            g.disc(x, base - 4.0 - r, r, CANOPY, 1.0);
            g.disc(x - 2.0, base - 6.0 - r, r - 3.0, CANOPY_LIGHT, 1.0);
            g.px(
                x - r + 2.0,
                base - 4.0,
                r * 2.0 - 3.0,
                1.0,
                CANOPY_SHADE,
                1.0,
            );
        }
        // Meadow and flowers.
        g.px(0.0, HORIZON, 256.0, 192.0 - HORIZON, MEADOW, 1.0);
        for y in (HORIZON as i64 + 4..192).step_by(6) {
            g.px(0.0, y as f64, 256.0, 1.0, MEADOW_STRIPE, 1.0);
        }
        for i in 0..26i64 {
            let x = hash(i * 13 + 5, 250) as f64 + 3.0;
            let y = HORIZON + 4.0 + hash(i * 29 + 1, 14) as f64;
            let color = FLOWERS[i as usize % FLOWERS.len()];
            g.px(x - 1.0, y, 3.0, 1.0, color, 1.0);
            g.px(x, y - 1.0, 1.0, 3.0, color, 1.0);
            g.px(x, y, 1.0, 1.0, FLOWER_HEART, 1.0);
        }
        // The tall-grass patch the lead stands in, its back rows behind the lead.
        for y in 76..192i64 {
            let inset = (82 - y).max(0) as f64 * 4.0;
            g.px(28.0 + inset, y as f64, 228.0 - inset, 1.0, PATCH, 1.0);
        }
        self.grass_row(g, 84.0, 32);
        self.grass_row(g, 90.0, 26);
        g.px(
            LEAD_FEET.0 - 16.0,
            LEAD_FEET.1 - 2.0,
            32.0,
            3.0,
            SHADOW,
            0.4,
        );
        if self.shown_progress() > 0.0 {
            self.bush(g);
        }
    }

    fn front(&self, g: &mut Grid) {
        self.grass_row(g, 97.0, 20);
        self.gains(g);
    }

    /// Tufts of three blades: a dark base, a lighter body and pale tips that lean with the wind.
    fn grass_row(&self, g: &mut Grid, baseline: f64, start: i64) {
        let sway = self.sway();
        let mut x = start;
        while x < 260 {
            let seed = x * 7 + baseline as i64 * 31;
            let height = (7 + hash(seed, 5)) as f64;
            let lean = ((self.t * (1.6 + sway) + x as f64 * 0.3 + baseline).sin() * sway).round();
            for (dx, scale) in [(-2i64, 0.7), (0, 1.0), (2, 0.8)] {
                let h = (height * scale).round();
                let bx = (x + dx) as f64;
                g.px(bx, baseline - h / 2.0, 2.0, h / 2.0, BLADE, 1.0);
                let shift = if dx == 0 { lean } else { (lean / 2.0).round() };
                g.px(bx + shift, baseline - h, 2.0, h / 2.0, BLADE_MID, 1.0);
                g.px(bx + lean, baseline - h, 1.0, 2.0, BLADE_TIP, 1.0);
            }
            x += 6 + hash(seed + 3, 3);
        }
    }

    /// The bush shakes harder as it nears; leaves hop off its top.
    fn bush(&self, g: &mut Grid) {
        let progress = self.shown_progress();
        let wild = self.question.is_some();
        let (x, base) = (bush_x(progress), LEAD_FEET.1 - 2.0);
        let rate = 6.0 + progress * 10.0 + if wild { 8.0 } else { 0.0 };
        let shake = if (self.t * rate) as i64 % 2 == 0 {
            0.0
        } else if wild {
            3.0
        } else if progress > 0.5 {
            2.0
        } else {
            1.0
        };
        g.px(x - 18.0, base - 2.0, 36.0, 3.0, SHADOW, 0.5);
        for (dx, h) in [
            (-16.0, 14.0),
            (-11.0, 22.0),
            (-6.0, 28.0),
            (-1.0, 31.0),
            (4.0, 27.0),
            (9.0, 22.0),
            (14.0, 15.0),
        ] {
            let lean = if dx < 0.0 { -shake } else { shake } * if h > 20.0 { 1.0 } else { 0.0 };
            g.px(x + dx, base - h, 5.0, h, BUSH, 1.0);
            g.px(x + dx + lean, base - h, 3.0, 5.0, BUSH_LIGHT, 1.0);
            g.px(x + dx + lean + 1.0, base - h, 1.0, 2.0, BLADE_TIP, 1.0);
        }
        for i in 0..(1.0 + progress * 5.0) as i64 {
            let phase = (self.t * 1.4 + i as f64 * 0.37) % 1.0;
            let lx = x - 12.0 + hash(i * 7 + (self.t * 1.4) as i64, 25) as f64;
            g.px(
                lx,
                base - 33.0 - (phase * 14.0).round(),
                2.0,
                2.0,
                LEAF,
                1.0 - phase,
            );
        }
    }

    /// Each progress gain sends four leaves from the lead into the bush.
    fn gains(&self, g: &mut Grid) {
        let target = (bush_x(self.shown_progress()), LEAD_FEET.1 - 24.0);
        let start = (LEAD_FEET.0 + 16.0, LEAD_FEET.1 - 36.0);
        for gain in &self.gains {
            let age = self.t - gain;
            if !(0.0..0.9).contains(&age) {
                continue;
            }
            for i in 0..4 {
                let f = (age / 0.9 - f64::from(i) * 0.08).clamp(0.0, 1.0);
                let x = start.0 + (target.0 - start.0) * f;
                let y = start.1 + (target.1 - start.1) * f
                    - (f * std::f64::consts::PI).sin() * f64::from(26 + i * 5);
                g.px(x, y, 3.0, 3.0, LEAF, 1.0);
            }
        }
    }

    /// The lead hops while the agent works and breathes while it rests; its feet stand on `LEAD_FEET`.
    fn lead_sprite(&self, canvas: &mut Canvas, k: f64) {
        let Some(sheet) = self.lead.sprite else {
            return;
        };
        // `HGSSBattleSpriteStore`: the entry sheet's first 80 × 80 pose, not both frames.
        let image = &sheet.crop(0, 0, sheet.width.min(80), sheet.height.min(80));
        let (w, h) = (f64::from(image.width) * 2.0, f64::from(image.height) * 2.0);
        let hop = if self.working {
            if (self.t * 4.0) as i64 % 2 == 0 {
                -4.0
            } else {
                0.0
            }
        } else if (self.t * 1.2) as i64 % 2 == 0 {
            0.0
        } else {
            -2.0
        };
        let top = LEAD_FEET.1 * UNIT - foot_row(image) * 2.0 + hop;
        canvas.draw_picture(
            image,
            ((LEAD_FEET.0 * UNIT - w / 2.0) * k, top * k),
            (w * k, h * k),
            1.0,
        );
    }

    /// "!" over the bush the hidden wild Pokémon shakes, bobbing.
    fn alert(&self, canvas: &mut Canvas, fonts: &Fonts, k: f64) {
        let bob = if (self.t * 3.0) as i64 % 2 == 0 {
            0.0
        } else {
            -4.0
        };
        let rect = Rect::new(
            WILD_X * UNIT + 8.0 - 18.0,
            (LEAD_FEET.1 - 44.0) * UNIT - 18.0 + bob,
            36.0,
            36.0,
        );
        hgss::fill_frame(canvas, rect, hgss::RADIUS_PANEL, 0.0, 0xFFFFFF, 1.0, k);
        hgss::stroke_frame(
            canvas,
            rect,
            hgss::RADIUS_PANEL,
            1.5,
            3.0,
            PLATE_EDGE,
            1.0,
            k,
        );
        centred(
            canvas,
            fonts,
            Style::new(Face::Bold, 24.0, ALERT),
            "!",
            rect,
            k,
        );
    }

    fn hud(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let small = Style::new(Face::Bold, 12.0, INK);
        let label = if self.working {
            language.s("작업 중")
        } else {
            language.s("쉬는 중")
        };
        let w = 10.0 + 10.0 + 6.0 + fonts.width(small, &label) + 10.0;
        let pill = Rect::new(504.0 - w, 8.0, w, 28.0);
        hgss::fill_frame(canvas, pill, hgss::RADIUS_PANEL, 0.0, TRAY, 0.85, k);
        let blink = if self.working && (self.t * 2.0) as i64 % 2 == 1 {
            0.35
        } else {
            1.0
        };
        let dot = if self.working { LIVE } else { REST };
        hgss::fill_rect(
            canvas,
            Rect::new(pill.x + 10.0, pill.y + 9.0, 10.0, 10.0),
            dot,
            blink,
            k,
        );
        let y = pill.y + (28.0 - fonts.line_height(small.face, small.size)) / 2.0;
        text::draw(fonts, canvas, small, &label, (pill.x + 26.0, y), k, 1.0);
        if self.question.is_some() {
            return;
        }
        let percent = format!(
            "{}%",
            (self.progress.clamp(0.0, 1.0) * 100.0).floor() as i64
        );
        let big = Style::new(Face::Bold, 24.0, INK);
        let caption_style = Style::new(Face::Regular, 12.0, INK);
        let caption = language.s(if self.progress <= 0.0 {
            "작업을 시작하면 풀숲이 움직여요"
        } else if self.progress < 0.75 {
            "풀숲에서 무언가 다가오고 있어요"
        } else if self.trainer_next {
            "곧 트레이너가 승부를 걸어와요!"
        } else {
            "곧 야생 포켓몬이 나와요!"
        });
        let (bw, cw) = (
            fonts.width(big, &percent),
            fonts.width(caption_style, &caption),
        );
        let (bh, ch) = (
            fonts.line_height(big.face, big.size),
            fonts.line_height(caption_style.face, caption_style.size),
        );
        let w = bw.max(cw) + 20.0;
        let rect = Rect::new(504.0 - w, pill.y + 28.0 + GAP, w, 6.0 + bh + 2.0 + ch + 6.0);
        hgss::fill_frame(canvas, rect, hgss::RADIUS_PANEL, 0.0, TRAY, 0.85, k);
        let right = rect.x + rect.w - 10.0;
        text::draw(
            fonts,
            canvas,
            big,
            &percent,
            (right - bw, rect.y + 6.0),
            k,
            1.0,
        );
        text::draw(
            fonts,
            canvas,
            caption_style,
            &caption,
            (right - cw, rect.y + 8.0 + bh),
            k,
            1.0,
        );
    }

    /// `WildWaitPartyTray`: three columns of two.
    fn tray(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        for i in 0..6 {
            let rect = Rect::new(
                GAP + (i % 3) as f64 * (SLOT.0 + GAP),
                SCENE_HEIGHT + GAP + (i / 3) as f64 * (SLOT.1 + GAP),
                SLOT.0,
                SLOT.1,
            );
            match self.members.get(i) {
                Some(m) => slot(canvas, fonts, language, m, rect, self.cursor == i, k),
                None => {
                    hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 2.0, PLATE_EDGE, 0.6, k)
                }
            }
        }
    }

    /// `WildWaitQuestionBox`: the lead's card, then the question and 배틀하기 / 나중에.
    fn question_box(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        question: &Question,
        k: f64,
    ) {
        if let Some(m) = self.members.first() {
            self.lead_card(
                canvas,
                fonts,
                language,
                m,
                Rect::new(GAP, SCENE_HEIGHT + GAP, 512.0 - 2.0 * GAP, 84.0),
                k,
            );
        }
        let top = SCENE_HEIGHT + GAP + 84.0 + GAP;
        let height = 384.0 - GAP - top;
        let title = match &question.trainer {
            Some(name) => language.t("{name|이/가} 승부를 걸어왔어요!", &[("name", name)]),
            None => language.s("풀숲에서 야생 포켓몬이 나타났어요!"),
        };
        let sub = language.s(if question.can_battle {
            "지금 배틀할까요?"
        } else {
            "대표 포켓몬이 기절해서 배틀할 수 없어요"
        });
        let (ts, ss) = (
            Style::new(Face::Bold, 16.0, INK),
            Style::new(Face::Regular, 12.0, DIM),
        );
        let (th, sh) = (
            fonts.line_height(ts.face, ts.size),
            fonts.line_height(ss.face, ss.size),
        );
        let y = top + (height - th - 6.0 - sh) / 2.0;
        text::draw(fonts, canvas, ts, &title, (2.0 * GAP, y), k, 1.0);
        text::draw(fonts, canvas, ss, &sub, (2.0 * GAP, y + th + 6.0), k, 1.0);
        let buttons = top + (height - 78.0) / 2.0;
        for (i, title) in [language.s("배틀하기"), language.s("나중에")]
            .iter()
            .enumerate()
        {
            let rect = Rect::new(
                512.0 - 2.0 * GAP - 128.0,
                buttons + i as f64 * 42.0,
                128.0,
                36.0,
            );
            plate(canvas, rect, question.cursor == i, k);
            centred(
                canvas,
                fonts,
                Style::new(Face::Bold, 16.0, INK),
                title,
                rect,
                k,
            );
        }
    }

    /// `WildWaitLeadCard`: icon, name, gender, ★, level, HP, status and held item.
    fn lead_card(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        m: &Member,
        rect: Rect,
        k: f64,
    ) {
        card(canvas, rect, false, k);
        icon(canvas, m.icon, (rect.x + 12.0, rect.y + 10.0), m.hp == 0, k);
        let (name, small) = (
            Style::new(Face::Bold, 16.0, INK),
            Style::new(Face::Regular, 12.0, INK),
        );
        let (nh, sh) = (stacked(fonts, name), stacked(fonts, small));
        let x = rect.x + 12.0 + 64.0 + GAP;
        let right = rect.x + rect.w - 12.0;
        let row2 = 14f64.max(sh);
        // The gender mark comes from a fallback font on macOS (Galmuri11 Bold has no ♂♀), one point taller.
        let row1 = nh + if self.lead.female.is_some() { 1.0 } else { 0.0 };
        let top = rect.y + (rect.h - (row1 + 4.0 + row2 + 4.0 + sh)) / 2.0;
        text::draw(fonts, canvas, name, &m.name, (x, top), k, 1.0);
        let mut after = x + fonts.width(name, &m.name) + 4.0;
        if let Some(female) = self.lead.female {
            let mark = Style::new(Face::Bold, 16.0, if female { FEMALE } else { MALE });
            let s = if female { "♀" } else { "♂" };
            text::draw(fonts, canvas, mark, s, (after, top), k, 1.0);
            after += fonts.width(mark, s) + 4.0;
        }
        let star = Style::new(Face::Regular, 12.0, CURSOR);
        text::draw(
            fonts,
            canvas,
            star,
            "★",
            (after, top + (nh - sh) / 2.0),
            k,
            1.0,
        );
        let level = format!("Lv.{}", m.level);
        text::draw(
            fonts,
            canvas,
            name,
            &level,
            (right - fonts.width(name, &level), top),
            k,
            1.0,
        );
        let y2 = top + row1 + 4.0;
        let hp = format!("{}/{}", m.hp, m.max_hp);
        let fainted = m.hp == 0;
        let badge = if fainted || self.lead.status.is_some() {
            48.0 + GAP
        } else {
            0.0
        };
        let hp_w = fonts.width(small, &hp);
        let bar_w = right - x - GAP - hp_w - badge;
        hp_bar(
            canvas,
            fonts,
            Rect::new(x, y2 + (row2 - 14.0) / 2.0, bar_w, 14.0),
            m.hp,
            m.max_hp,
            k,
        );
        text::draw(
            fonts,
            canvas,
            small,
            &hp,
            (x + bar_w + GAP, y2 + (row2 - sh) / 2.0 + 2.0),
            k,
            1.0,
        );
        if badge > 0.0 {
            let label = if fainted {
                language.c("기절", "status-badge")
            } else {
                self.lead
                    .status
                    .as_deref()
                    .map(|s| status_label(s, language))
                    .unwrap_or_default()
            };
            status_badge(
                canvas,
                fonts,
                &label,
                self.lead.status.as_deref(),
                fainted,
                (right - 48.0, y2 + (row2 - 20.0) / 2.0),
                k,
            );
        }
        let held = match &self.lead.held {
            Some(item) => language.t("지닌 도구 {item}", &[("item", item)]),
            None => language.s("지닌 도구 없음"),
        };
        text::draw(
            fonts,
            canvas,
            Style::new(Face::Regular, 12.0, DIM),
            &held,
            (x, y2 + row2 + 4.0),
            k,
            1.0,
        );
    }
}

/// `HGSSBattleSpriteStore.footRow`: the row under the lowest drawn pixel.
fn foot_row(image: &Image) -> f64 {
    let w = image.width as usize;
    (0..image.height as usize)
        .rev()
        .find(|&y| {
            image.pixels[y * w..(y + 1) * w]
                .iter()
                .any(|p| p >> 24 > 25)
        })
        .map_or(f64::from(image.height), |y| (y + 1) as f64)
}

/// `WildWaitIcon`: a 32 × 32 menu icon at 2×, shifted so its drawn pixels sit in the middle of the 64 pt square.
fn icon(canvas: &mut Canvas, image: Option<&Image>, at: (f64, f64), fainted: bool, k: f64) {
    let Some(image) = image else {
        return;
    };
    let w = image.width as usize;
    let (mut x0, mut y0, mut x1, mut y1) = (usize::MAX, usize::MAX, 0, 0);
    let mut any = false;
    for y in 0..image.height as usize {
        for x in 0..w {
            if image.pixels[y * w + x] >> 24 > 25 {
                (x0, x1, y0, y1, any) = (x0.min(x), x1.max(x), y0.min(y), y1.max(y), true);
            }
        }
    }
    let scale = 64.0 / f64::from(image.width);
    let (dx, dy) = if any {
        (
            ((f64::from(image.width) - (x0 + x1 + 1) as f64) / 2.0 * scale).round(),
            ((f64::from(image.height) - (y0 + y1 + 1) as f64) / 2.0 * scale).round(),
        )
    } else {
        (0.0, 0.0)
    };
    let (x, y) = (at.0 + dx, at.1 + dy);
    if fainted {
        // `.saturation(0).opacity(0.5)`.
        let grey = Image {
            width: image.width,
            height: image.height,
            pixels: image
                .pixels
                .iter()
                .map(|p| {
                    let (r, g, b) = (p >> 16 & 255, p >> 8 & 255, p & 255);
                    let l = (r * 54 + g * 183 + b * 19) / 256;
                    p & 0xFF00_0000 | l << 16 | l << 8 | l
                })
                .collect(),
        };
        canvas.draw_picture(&grey, (x * k, y * k), (64.0 * k, 64.0 * k), 0.5);
    } else {
        canvas.draw_picture(image, (x * k, y * k), (64.0 * k, 64.0 * k), 1.0);
    }
}

/// A party card's frame: the plate, its 4-point edge, and the cursor's yellow edge.
fn card(canvas: &mut Canvas, rect: Rect, selected: bool, k: f64) {
    hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 2.0, PLATE, 1.0, k);
    let edge = if selected { CURSOR } else { PLATE_EDGE };
    hgss::stroke_frame(
        canvas,
        rect,
        hgss::RADIUS_CONTROL,
        2.0,
        4.0,
        PLATE_EDGE,
        1.0,
        k,
    );
    if selected {
        hgss::stroke_frame(canvas, rect, hgss::RADIUS_CONTROL, 2.0, 4.0, edge, 1.0, k);
    }
}

/// `WildWaitSlot`.
fn slot(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    m: &Member,
    rect: Rect,
    selected: bool,
    k: f64,
) {
    card(canvas, rect, false, k);
    let fainted = m.hp == 0;
    icon(canvas, m.icon, (rect.x + 12.0, rect.y + 10.0), fainted, k);
    let name = Style::new(Face::Bold, 16.0, INK);
    let small = Style::new(Face::Regular, 12.0, if fainted { HP_LOW } else { DIM });
    let (nh, sh) = (stacked(fonts, name), stacked(fonts, small));
    let x = rect.x + 12.0 + 64.0 + GAP;
    let width = SLOT.0 - 64.0 - GAP - 24.0;
    let top = rect.y + (rect.h - (nh + 4.0 + sh + 4.0 + 14.0)) / 2.0;
    text::draw(fonts, canvas, name, &m.name, (x, top), k, 1.0);
    if m.active {
        let star = Style::new(Face::Regular, 12.0, CURSOR);
        text::draw(
            fonts,
            canvas,
            star,
            "★",
            (x + fonts.width(name, &m.name) + 2.0, top + (nh - sh) / 2.0),
            k,
            1.0,
        );
    }
    let level = if fainted {
        language.s("기절")
    } else {
        format!("Lv.{}", m.level)
    };
    text::draw(fonts, canvas, small, &level, (x, top + nh + 4.0), k, 1.0);
    hp_bar(
        canvas,
        fonts,
        Rect::new(x, top + nh + 4.0 + sh + 4.0, width, 14.0),
        m.hp,
        m.max_hp,
        k,
    );
    if selected {
        hgss::stroke_frame(canvas, rect, hgss::RADIUS_CONTROL, 2.0, 4.0, CURSOR, 1.0, k);
    }
}

/// `HGSSHPBar` in `rect` (its height is 14).
pub fn hp_bar(canvas: &mut Canvas, fonts: &Fonts, rect: Rect, current: u32, maximum: u32, k: f64) {
    hgss::fill_frame(canvas, rect, 2.0, 0.0, hgss::INK, 1.0, k);
    let label = Style::new(Face::Bold, 12.0, 0xFFCC00);
    let lw = fonts.width(label, "HP");
    let ly = rect.y + (14.0 - fonts.line_height(label.face, label.size)) / 2.0;
    text::draw(fonts, canvas, label, "HP", (rect.x + 4.0, ly), k, 1.0);
    let bar = Rect::new(
        rect.x + 4.0 + lw + 3.0,
        rect.y + 2.0,
        rect.w - 8.0 - lw - 3.0,
        10.0,
    );
    hgss::fill_frame(canvas, bar, 2.0, 0.0, 0x21382E, 1.0, k);
    let ratio = (f64::from(current) / f64::from(maximum.max(1))).clamp(0.0, 1.0);
    let fill = ((bar.w - 4.0).max(0.0) * ratio / 2.0).floor() * 2.0;
    let color = if current * 5 <= maximum {
        0xF2362B
    } else if current * 2 <= maximum {
        0xFFC40D
    } else {
        0x45F236
    };
    hgss::fill_rect(
        canvas,
        Rect::new(bar.x + 2.0, bar.y + 2.0, fill, 6.0),
        color,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(bar.x + 2.0, bar.y + 2.0, fill, 2.0),
        0xFFFFFF,
        0.65,
        k,
    );
}

/// `HGSSStatusBadge`'s plate abbreviation.
pub fn status_label(status: &str, language: Language) -> String {
    let source = match status {
        "sleep" => "잠듦",
        "freeze" => "얼음",
        "paralysis" => "마비",
        "burn" => "화상",
        _ => "독",
    };
    language.c(source, "status-badge")
}

/// `HGSSStatusBadge`: 48 × 20 with a light top and dark bottom line.
pub fn status_badge(
    canvas: &mut Canvas,
    fonts: &Fonts,
    label: &str,
    status: Option<&str>,
    fainted: bool,
    at: (f64, f64),
    k: f64,
) {
    let color = if fainted {
        0x993D33
    } else {
        match status {
            Some("poison") => 0x8C3DA8,
            Some("paralysis") => 0x7A4D05,
            Some("burn") => 0xBF3B21,
            Some("freeze") => 0x1F6185,
            _ => 0x525252,
        }
    };
    let rect = Rect::new(at.0, at.1, 48.0, 20.0);
    hgss::fill_frame(canvas, rect, 2.0, 0.0, color, 1.0, k);
    hgss::fill_rect(
        canvas,
        Rect::new(rect.x + 2.0, rect.y, 44.0, 2.0),
        0xFFFFFF,
        0.35,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(rect.x + 2.0, rect.y + 18.0, 44.0, 2.0),
        0x000000,
        0.25,
        k,
    );
    centred(
        canvas,
        fonts,
        Style::new(Face::Secondary, 18.0, 0xFFFFFF),
        label,
        rect,
        k,
    );
}

/// `WildWaitPlateBackground`: dark edge (yellow under the cursor), the plate 3 points in, a light line on top.
fn plate(canvas: &mut Canvas, rect: Rect, selected: bool, k: f64) {
    hgss::fill_frame(
        canvas,
        rect,
        hgss::RADIUS_PANEL,
        0.0,
        if selected { CURSOR } else { PLATE_EDGE },
        1.0,
        k,
    );
    hgss::fill_frame(
        canvas,
        rect.inset(3.0),
        hgss::RADIUS_PANEL,
        0.0,
        PLATE,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(rect.x + 10.0, rect.y + 6.0, rect.w - 20.0, 2.0),
        PLATE_LIGHT,
        1.0,
        k,
    );
}

/// A `Text`'s height in a `VStack`, measured against the macOS render: SwiftUI keeps the font's leading there.
fn stacked(fonts: &Fonts, style: Style) -> f64 {
    let extra = match (style.face, style.size as i64) {
        (Face::Regular, 12) => 2.0,
        (Face::Bold, 16) => 1.0,
        _ => 0.0,
    };
    fonts.line_height(style.face, style.size) + extra
}

fn centred(canvas: &mut Canvas, fonts: &Fonts, style: Style, s: &str, rect: Rect, k: f64) {
    let x = rect.x + (rect.w - fonts.width(style, s)) / 2.0;
    let y = rect.y + (rect.h - fonts.line_height(style.face, style.size)) / 2.0;
    text::draw(fonts, canvas, style, s, (x, y), k, 1.0);
}

/// 돌아가기 over the meadow's bottom-right corner.
pub fn back_rect(fonts: &Fonts, language: Language) -> Rect {
    let w = fonts.width(Style::new(Face::Bold, 12.0, INK), &language.s("돌아가기")) + 24.0;
    Rect::new(504.0 - w, SCENE_HEIGHT - 8.0 - 28.0, w, 28.0)
}

/// 배틀하기 (0) and 나중에 (1).
pub fn answer_rect(index: usize) -> Rect {
    let top = SCENE_HEIGHT + GAP + 84.0 + GAP;
    let buttons = top + (384.0 - GAP - top - 78.0) / 2.0;
    Rect::new(
        512.0 - 2.0 * GAP - 128.0,
        buttons + index as f64 * 42.0,
        128.0,
        36.0,
    )
}

/// The party tray's hit targets: each member's card, then 돌아가기.
pub fn slot_rect(index: usize) -> Rect {
    Rect::new(
        GAP + (index % 3) as f64 * (SLOT.0 + GAP),
        SCENE_HEIGHT + GAP + (index / 3) as f64 * (SLOT.1 + GAP),
        SLOT.0,
        SLOT.1,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_sky_follows_the_hour() {
        assert_eq!(Sky::at(12.0), DAY);
        assert_eq!(Sky::at(22.0), NIGHT);
        assert_eq!(Sky::at(2.0), NIGHT);
        assert_eq!(Sky::at(5.0), DAWN);
        let edge = Sky::at(17.0);
        assert_eq!(edge.bands[0], DAY.mixed(&DUSK, 0.5).bands[0]);
        assert!(edge.tint_amount > 0.0 && edge.tint_amount < DUSK.tint_amount);
    }
}
