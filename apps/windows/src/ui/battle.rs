//! The wild battle's two screens from macOS: the top `HGSSBattleScene` (backdrop, both pictures, HUDs and the
//! message window) and the lower `HGSSBattleCommandScreen` (싸운다 / 가방 / 도망 / 포켓몬, the move grid).

use super::entrance;
use super::feedback::{self, Look, OPPONENT_TARGET, PLAYER_TARGET};
use super::field;
use super::field_wait;
use super::hgss::{self, INK, Rect};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image, Point};
use crate::l10n::Language;

/// `HGSSPokemonPictureMetadata.Record`: the original picture's alignment and shadow.
#[derive(Clone, Copy, Debug, Default, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Picture {
    pub shadow_height: i32,
    pub shadow_x_offset: i32,
    pub shadow_size: Option<i32>,
    pub back_female_y_offset: Option<i32>,
    pub back_male_y_offset: Option<i32>,
    pub front_female_y_offset: Option<i32>,
    pub front_male_y_offset: Option<i32>,
}

impl Picture {
    pub fn y_offset(&self, back: bool, female: bool) -> Option<i32> {
        match (back, female) {
            (true, true) => self.back_female_y_offset,
            (true, false) => self.back_male_y_offset,
            (false, true) => self.front_female_y_offset,
            (false, false) => self.front_male_y_offset,
        }
    }

    /// `HGSSPokemonPictureMetadata.bodyCenter`: the original 80 × 80 picture's centre in points.
    pub fn body_center(&self, back: bool, female: bool) -> Option<Point> {
        let offset = self.y_offset(back, female)?;
        Some(if back {
            (128.0, f64::from(112 + offset) * 2.0)
        } else {
            (384.0, f64::from(50 + offset - self.shadow_height) * 2.0)
        })
    }

    /// `HGSSPokemonPictureMetadata.picturePoint`: the original picture's anchor in points.
    pub fn point(&self, back: bool, female: bool) -> Option<Point> {
        let offset = self.y_offset(back, female)?;
        let y = if back { 112 } else { 50 } + offset;
        Some((if back { 128.0 } else { 384.0 }, f64::from(y * 2)))
    }
}

/// One side of the battle as the HUD and the stage show it.
pub struct Fighter<'a> {
    pub name: String,
    pub level: u32,
    pub hp: u32,
    /// `frame.playerX`/`opponentX`: the picture's horizontal offset in points (a lunge).
    pub dx: f64,
    pub max_hp: u32,
    /// `None` for genderless.
    pub female: Option<bool>,
    pub status: Option<String>,
    /// The 80 × 80 pose from the `HGSSPokemonEntry` sheet.
    pub picture: Option<&'a Image>,
    pub metrics: Option<Picture>,
    /// `HGSSPokemonEntry.Sample` while the entry animation plays (its pose already picked in `picture`).
    pub entry: crate::entry::Sample,
    /// A move's task transform (`HGSSMoveTaskVisuals`): shake, slide, stretch, palette fade, hiding.
    pub task: crate::particle::visuals::Picture,
    /// The substitute doll stands here: its picture has its own height and a small shadow.
    pub doll: bool,
}

/// The `PartyUI` number art the HUDs print levels and HP with.
pub struct Numbers<'a> {
    pub digits: Vec<Option<&'a Image>>,
    pub level: Option<&'a Image>,
    pub slash: Option<&'a Image>,
}

/// `HGSSBattleScene` at rest.
pub struct Scene<'a> {
    pub player: Fighter<'a>,
    pub opponent: Fighter<'a>,
    /// Empty: "{pokemon}은/는 무엇을 할까?".
    pub message: String,
    pub experience: f64,
    pub backdrop: Option<&'a Image>,
    /// `HGSSPictureEffects/shadow.png`: three 64 × 16 rows by shadow size.
    pub shadow: Option<&'a Image>,
    pub numbers: Numbers<'a>,
    /// `fallbackEffects` while a move's generic effect plays.
    pub effect: Option<Effect>,
    /// The original move animation's 256 × 192 SPL plane on this frame.
    pub particles: Option<&'a Image>,
    /// The move's background scroll, palette fade and grayscale (`HGSSMoveTaskVisuals`).
    pub background: crate::particle::visuals::Background,
    /// A move's own background composited over the battle background (`HGSSMoveBackgroundCompositor`), 256 × 192;
    /// it replaces the backdrop and already carries `background`'s scroll, fade and grayscale.
    pub move_background: Option<&'a Image>,
    /// The move's 2D sprites, back to front (`HGSSBattleScene.spriteCommands`).
    pub sprites: &'a [crate::particle::moves::SpriteDraw<'a>],
    /// The move's copies of the pictures, back to front (`HGSSBattleScene.cloneCommands`).
    pub clones: &'a [crate::particle::moves::CloneDraw],
    /// The move's OBJ window and what fills it (`HGSSBattleScene.nativeBG2Layer`).
    pub window: Option<&'a crate::particle::moves::WindowDraw<'a>>,
    /// The move's white brightness (0…1) and the planes it lightens (`HGSSBattleScene.brightness`).
    pub brightness: (f64, i64),
    /// Native 76's BG3 line shifts in DS pixels.
    pub raster: Option<&'a [i64]>,
    /// Opcode 31's BG2 copy of a picture and its body centre in points.
    pub picture_copy: Option<(&'a crate::particle::moves::PictureCopy, Point)>,
    /// `BattleEntranceTimeline` while the battle starts.
    pub intro: Option<Intro<'a>>,
    /// The page's feedback on this frame, and who has left the field.
    pub look: Look,
    /// The balls `look.ball` can show, by item id and cell (`HGSSBattleBallSprite`).
    pub balls: &'a dyn Fn(&str, usize) -> Option<&'a Image>,
    /// The ball the player's and the opponent's Pokémon were caught in.
    pub caught_in: [&'a str; 2],
    /// `HGSSMovePresentationFlags` of the move playing: no HP bars, no shadow.
    pub hides_hud: bool,
    pub hides_shadow: bool,
}

/// The battle start's frame and the pictures it names (`HGSSBattleIntroPlatforms`, `HGSSTrainerBackSprite`,
/// the leader's front cells, `HGSSSwitchEffects` and `HGSSPartyGaugeView`).
pub struct Intro<'a> {
    pub frame: &'a entrance::Frame,
    /// Pictures by resource path, e.g. `CaptureBalls/capture-pokeBall-00.png`.
    pub art: &'a dyn Fn(&str) -> Option<&'a Image>,
    pub female: bool,
    /// The leader's front cells, and `HGSSPartyGauge`'s.
    pub leader: &'a [entrance::Cell],
    pub gauge: &'a [entrance::Cell],
    /// The ball the player's Pokémon was caught in; the leader always throws a Poké Ball.
    pub ball: &'a str,
    /// The shiny sparkle's 256 × 192 SPL plane on this frame.
    pub sparkle: Option<&'a Image>,
}

/// `LocalTrainerVictoryPresentation.slideFrames`: the trainer slides in from x 336 to 224, 5 DS pixels a
/// VBlank (ov12_0225D990, ov07_022377DC).
pub const TRAINER_SLIDE_FRAMES: i64 = 23;

/// `exitFrames`: after a mid-battle line the trainer leaves right at the same speed, gone at x 296 (ov12_0225D890).
pub const TRAINER_EXIT_FRAMES: i64 = 15;

/// The trainer slides in on this page (`TrainerAppearance.slidesIn`).
pub fn trainer_slides(appearance: crate::battle::TrainerAppearance) -> bool {
    use crate::battle::TrainerAppearance::{Entering, WonBattle};
    matches!(appearance, Entering | WonBattle)
}

/// `LocalTrainerVictoryPresentation.frame(step:tick:)` as a battle-start frame: the trainer's front cell 0 and
/// what stays of both sides at 60 Hz `tick`. A fainted side is gone (`LocalBattleIdlePresentation`); field
/// dialogue and a trainer who won hide both Pokémon and their HUDs. The message is blank while it slides.
pub fn trainer_stage(
    appearance: crate::battle::TrainerAppearance,
    (player_hp, opponent_hp): (u32, u32),
    tick: i64,
) -> (entrance::Frame, bool) {
    use crate::battle::TrainerAppearance::{FieldDialogue, Leaving, WonBattle, WonStanding};
    let hides_both = matches!(appearance, FieldDialogue | WonBattle | WonStanding);
    let player_gone = hides_both || player_hp == 0;
    let opponent_gone = hides_both || opponent_hp == 0;
    let slide = if trainer_slides(appearance) {
        tick.clamp(0, TRAINER_SLIDE_FRAMES)
    } else {
        TRAINER_SLIDE_FRAMES
    };
    // The pre-battle lines stand where a leader's intro does; 224 is the victory position.
    let x = if appearance == FieldDialogue {
        entrance::LEADER.0
    } else {
        (336 - 5 * slide).max(224) as f64
    };
    let x = if appearance == Leaving {
        (224 + 5 * tick.max(0)) as f64
    } else {
        x
    };
    let frame = entrance::Frame {
        message: entrance::Message::Blank,
        platforms: None,
        opponent_dx: 0.0,
        opponent_darkness: 0.0,
        opponent_opacity: if opponent_gone { 0.0 } else { 1.0 },
        player_opacity: if player_gone { 0.0 } else { 1.0 },
        opponent_hud_x: if opponent_gone { -256.0 } else { 0.0 },
        player_hud_x: if player_gone { 256.0 } else { 0.0 },
        trainer: None,
        leader: (x < 296.0 || appearance != Leaving).then_some((0, x, entrance::LEADER.1)),
        gauges: Vec::new(),
        send_out: None,
        sparkle: None,
        player_entry: None,
        opponent_entry: None,
    };
    (frame, slide < TRAINER_SLIDE_FRAMES)
}

/// `HGSSTrainerBackPose.origin(cell:appearance:)`.
const BACK_ORIGIN_MALE: [(f64, f64); 8] = [
    (-40.0, -40.0),
    (-40.0, -40.0),
    (-40.0, -40.0),
    (-24.0, -40.0),
    (-24.0, -40.0),
    (-25.0, -39.0),
    (-26.0, -38.0),
    (-27.0, -37.0),
];
const BACK_ORIGIN_FEMALE: [(f64, f64); 8] = [
    (-40.0, -40.0),
    (-40.0, -40.0),
    (-40.0, -40.0),
    (-24.0, -40.0),
    (-30.0, -40.0),
    (-29.0, -39.0),
    (-28.0, -38.0),
    (-28.0, -37.0),
];

impl Intro<'_> {
    /// `HGSSArtworkCell`: a cell with its NCER origin at a DS position.
    fn cell(
        &self,
        canvas: &mut Canvas,
        cell: &entrance::Cell,
        (x, y): Point,
        opacity: f64,
        k: f64,
    ) {
        if let Some(image) = (self.art)(&format!("HGSSGymLeaderArtwork/{}.png", cell.image)) {
            let at = ((x + cell.origin_x) * 2.0 * k, (y + cell.origin_y) * 2.0 * k);
            canvas.draw_picture(
                image,
                at,
                (cell.width * 2.0 * k, cell.height * 2.0 * k),
                opacity,
            );
        }
    }

    fn platforms(&self, canvas: &mut Canvas, k: f64) {
        let Some((opponent, player)) = self.frame.platforms else {
            return;
        };
        for (name, x, y, w, h) in [
            ("player", player - 128.0, 120.0, 256.0, 32.0),
            ("opponent", opponent - 64.0, 56.0, 128.0, 64.0),
        ] {
            if let Some(image) = (self.art)(&format!(
                "HGSSBattlefieldArtwork/platform-grass-{name}-0.png"
            )) {
                canvas.draw_picture(
                    image,
                    (x * 2.0 * k, y * 2.0 * k),
                    (w * 2.0 * k, h * 2.0 * k),
                    1.0,
                );
            }
        }
    }

    fn trainers(&self, canvas: &mut Canvas, k: f64) {
        if let Some((cell, x)) = self.frame.trainer {
            let who = if self.female { "female" } else { "male" };
            let origins = if self.female {
                BACK_ORIGIN_FEMALE
            } else {
                BACK_ORIGIN_MALE
            };
            if let Some(image) = (self.art)(&format!(
                "HGSSTrainerBackArtwork/trainer-back-{who}-{cell}.png"
            )) {
                let o = origins[cell.min(7)];
                let at = ((x + o.0) * 2.0 * k, (112.0 + o.1) * 2.0 * k);
                let size = (
                    f64::from(image.width) * 2.0 * k,
                    f64::from(image.height) * 2.0 * k,
                );
                canvas.draw_picture(image, at, size, 1.0);
            }
        }
        if let Some((index, x, y)) = self.frame.leader
            && let Some(cell) = self.leader.get(index)
        {
            self.cell(canvas, cell, (x, y), 1.0, k);
        }
    }

    /// `HGSSSwitchEffects`: the ball, then the ring of white sparks around the Pokémon.
    fn send_out(&self, canvas: &mut Canvas, k: f64) {
        let Some(visual) = &self.frame.send_out else {
            return;
        };
        let ball = if visual.player { self.ball } else { "pokeBall" };
        if let Some((cell, (x, y), rotation, white)) = visual.ball
            && let Some(image) = (self.art)(&format!("CaptureBalls/capture-{ball}-{cell:02}.png"))
                .or_else(|| (self.art)(&format!("CaptureBalls/capture-pokeBall-{cell:02}.png")))
        {
            let centre = ((x / 2.0).floor() * 2.0, (y / 2.0).floor() * 2.0);
            let size = f64::from(image.width) * 2.0;
            let whitened = (white > 0.0).then(|| tinted(image, 0xFFFFFF, white));
            super::badges::rotated(
                canvas,
                whitened.as_ref().unwrap_or(image),
                centre,
                size,
                rotation,
                1.0,
                k,
            );
        }
        if visual.flash > 0.0 {
            let distance = 16.0 + (1.0 - visual.flash) * 28.0;
            spark_ring(canvas, visual.player, 10, distance, visual.flash, k);
        }
    }

    fn gauges(&self, canvas: &mut Canvas, k: f64) {
        for side in &self.frame.gauges {
            let arrow = if side.player { 26 } else { 25 };
            if let Some(cell) = self.gauge.get(arrow) {
                self.cell(
                    canvas,
                    cell,
                    (side.arrow_x, entrance::gauge::arrow_y(side.player)),
                    side.alpha,
                    k,
                );
            }
            for &(x, index) in &side.balls {
                if let Some(cell) = self.gauge.get(index) {
                    self.cell(
                        canvas,
                        cell,
                        (x, entrance::gauge::ball_y(side.player)),
                        side.alpha,
                        k,
                    );
                }
            }
        }
    }
}

/// White sparks around a side's target: a ball opening or closing.
fn spark_ring(canvas: &mut Canvas, player: bool, count: u32, distance: f64, amount: f64, k: f64) {
    let centre = if player {
        PLAYER_TARGET
    } else {
        OPPONENT_TARGET
    };
    for index in 0..count {
        let angle = f64::from(index) * std::f64::consts::TAU / f64::from(count);
        let (px, py) = (
            centre.0 + angle.cos() * distance,
            centre.1 + angle.sin() * distance,
        );
        let r = Rect::new((px / 2.0).floor() * 2.0, (py / 2.0).floor() * 2.0, 6.0, 6.0);
        hgss::fill_rect(canvas, r, 0xFFFFFF, amount, k);
    }
}

/// The picture's opaque pixels blended `amount` toward `rgb` (a palette fade), alpha kept.
fn tinted(image: &Image, rgb: u32, amount: f64) -> Image {
    let pixels = image
        .pixels
        .iter()
        .map(|&p| {
            let a = p >> 24;
            if a == 0 {
                return 0;
            }
            let mix = |shift: u32| {
                let c = f64::from((p >> shift) & 255);
                let t = f64::from((rgb >> shift) & 255) * f64::from(a) / 255.0;
                ((c + (t - c) * amount).round() as u32).min(a) << shift
            };
            a << 24 | mix(16) | mix(8) | mix(0)
        })
        .collect();
    Image {
        width: image.width,
        height: image.height,
        pixels,
    }
}

/// The 256 × 192 screen of a background map scrolled by (`sx`, `sy`) DS pixels, wrapping at its edges.
fn scrolled(map: &Image, sx: i64, sy: i64) -> Image {
    let (w, h) = (i64::from(map.width), i64::from(map.height));
    let mut pixels = Vec::with_capacity(256 * 192);
    for y in 0..192 {
        let row = (y + sy).rem_euclid(h.max(1)) * w;
        for x in 0..256 {
            pixels.push(
                map.pixels
                    .get((row + (x + sx).rem_euclid(w.max(1))) as usize)
                    .copied()
                    .unwrap_or(0),
            );
        }
    }
    Image {
        width: 256,
        height: 192,
        pixels,
    }
}

/// `HGSSMovePaletteTracks.grayscaleRGB555` on five-bit levels, alpha kept.
fn grayscaled(image: &Image) -> Image {
    let pixels = image
        .pixels
        .iter()
        .map(|&p| {
            let five = |shift: u32| ((p >> shift) & 255) * 31 / 255;
            let v = (76 * five(16) + 151 * five(8) + 29 * five(0)) >> 8;
            let c = v * 255 / 31;
            (p & 0xFF00_0000) | c << 16 | c << 8 | c
        })
        .collect();
    Image {
        width: image.width,
        height: image.height,
        pixels,
    }
}

/// RGB555 as 0xRRGGBB.
/// `HGSSSpritePalette.tone`: each pixel's RGB555 gray scaled by `tone`/256.
fn toned(image: &Image, tone: i64) -> Image {
    let pixels = image
        .pixels
        .iter()
        .map(|&p| {
            if p >> 24 == 0 {
                return p;
            }
            let five = |shift: u32| i64::from((p >> shift) & 255) * 31 / 255;
            let gray = (76 * five(16) + 151 * five(8) + 29 * five(0)) >> 8;
            let value = ((gray * tone) >> 8).min(31) as u32 * 255 / 31;
            (p & 0xFF00_0000) | value << 16 | value << 8 | value
        })
        .collect();
    Image {
        width: image.width,
        height: image.height,
        pixels,
    }
}

fn rgb555(c: u16) -> u32 {
    let ch = |v: u16| u32::from(v & 31) * 255 / 31;
    ch(c) << 16 | ch(c >> 5) << 8 | ch(c >> 10)
}

/// One frame of `HGSSBattleScene.fallbackEffects`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Effect {
    pub kind: &'static str,
    pub progress: f64,
    pub targets_player: bool,
}

impl Effect {
    /// The generic effect squares, as `fallbackEffects` fills them.
    pub fn draw(&self, canvas: &mut Canvas, k: f64) {
        let (target, source) = if self.targets_player {
            (PLAYER_TARGET, OPPONENT_TARGET)
        } else {
            (OPPONENT_TARGET, PLAYER_TARGET)
        };
        let p = self.progress;
        let mut fill = |x: f64, y: f64, w: f64, h: f64, color: u32| {
            hgss::fill_rect(canvas, Rect::new(x, y, w, h), color, 1.0, k);
        };
        let pixel = |v: f64| (v / 2.0).floor() * 2.0;
        match self.kind {
            "electric" => {
                for index in 0..48 {
                    let t = f64::from(index) / 48.0;
                    if t > (p * 2.0).min(1.0) {
                        break;
                    }
                    let x = pixel(source.0 + (target.0 - source.0) * t);
                    let zig = if (index / 4 + (p * 12.0) as i32) % 2 == 0 {
                        -8.0
                    } else {
                        8.0
                    };
                    let y = pixel(source.1 + (target.1 - source.1) * t + zig);
                    fill(x, y, 6.0, 6.0, 0xFFCC00);
                    fill(x + 2.0, y + 2.0, 2.0, 2.0, 0xFFFFFF);
                }
            }
            "flame" | "water" | "leaf" | "ice" | "psychic" => {
                // SwiftUI .orange, .blue, .green, .cyan, .purple.
                let color = match self.kind {
                    "flame" => 0xFF9500,
                    "water" => 0x007AFF,
                    "leaf" => 0x34C759,
                    "ice" => 0x32ADE6,
                    _ => 0xAF52DE,
                };
                for index in 0..7 {
                    let t = (p * 1.5 - f64::from(index) * 0.08).clamp(0.0, 1.0);
                    if t <= 0.0 {
                        continue;
                    }
                    let x = pixel(source.0 + (target.0 - source.0) * t);
                    let arc = (t * std::f64::consts::PI).sin() * f64::from(index % 2 * 12);
                    let y = pixel(source.1 + (target.1 - source.1) * t - arc);
                    let width = if self.kind == "leaf" { 18.0 } else { 10.0 };
                    fill(x - width / 2.0, y - 4.0, width, 8.0, color);
                    fill(x - 2.0, y - 8.0, 4.0, 16.0, color);
                    fill(x, y - 2.0, 4.0, 4.0, 0xFFFFFF);
                }
            }
            "wing" => {
                let sweep = ((p * 24.0) as i32 / 2 * 2) as f64;
                for side in [-1.0, 1.0] {
                    for feather in 0..5 {
                        let f = f64::from(feather);
                        let x = target.0 + side * (40.0 - sweep + f * 4.0);
                        let y = target.1 - 24.0 + f * 10.0;
                        fill(x, y, 6.0, 24.0 - f * 2.0, INK);
                        fill(x + 2.0, y, 4.0, 20.0 - f * 2.0, 0xFFFFFF);
                    }
                }
            }
            "impact" => {
                let radius: i32 = if p < 0.5 { 7 } else { 5 };
                for y in -radius..=radius {
                    for x in -radius..=radius {
                        if x.abs() + y.abs() < radius || x == 0 || y == 0 || x.abs() == y.abs() {
                            let color = if x.abs() + y.abs() < radius - 2 {
                                0xFFFFFF
                            } else {
                                0xFFCC00
                            };
                            let (px, py) =
                                (target.0 + f64::from(x * 4), target.1 + f64::from(y * 4));
                            fill(px, py, 4.0, 4.0, color);
                        }
                    }
                }
            }
            "recovery" => {
                for index in 0..8 {
                    let x = target.0 + f64::from((index * 17) % 64 - 32);
                    let rise = ((p * 64.0) as i32 / 2 * 2) as f64;
                    let y = target.1 + 40.0 - rise + f64::from(index % 3 * 8);
                    fill(x, y, 4.0, 12.0, 0x34C759);
                    fill(x - 4.0, y + 4.0, 12.0, 4.0, 0x34C759);
                }
            }
            _ => {}
        }
    }
}

const CREAM: u32 = 0xEBEBEB; // white 0.92
const OUTLINE: u32 = 0x404840;
const STAGE_HEIGHT: f64 = 288.0;

impl Scene<'_> {
    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let background = self.background;
        // Texels outside the artwork show colour 0 of the faded background palette.
        let fade = background
            .tint
            .filter(|t| t.amount > 0.0)
            .map(|t| (rgb555(t.rgb555 as u16), t.amount));
        let backdrop_color = fade.map_or(0, |(rgb, amount)| {
            tinted(
                &Image {
                    width: 1,
                    height: 1,
                    pixels: vec![0xFF00_0000],
                },
                rgb,
                amount,
            )
            .pixels[0]
                & 0xFF_FFFF
        });
        let backdrop_color = self
            .lit(
                &Image {
                    width: 1,
                    height: 1,
                    pixels: vec![0xFF00_0000 | backdrop_color],
                },
                32,
            )
            .map_or(backdrop_color, |p| p.pixels[0] & 0xFF_FFFF);
        hgss::fill_rect(
            canvas,
            Rect::new(0.0, 0.0, 512.0, 384.0),
            backdrop_color,
            1.0,
            k,
        );
        // The platform-less intro background while the platforms slide.
        let intro_backdrop = self
            .intro
            .as_ref()
            .filter(|i| i.frame.platforms.is_some())
            .and_then(|i| (i.art)("HGSSBattlefieldArtwork/battlefield-general-0-intro.png"));
        if let Some(screen) = self.move_background {
            let lit = self.lit(screen, 8);
            canvas.draw_picture(
                lit.as_ref().unwrap_or(screen),
                (0.0, 0.0),
                (512.0 * k, 384.0 * k),
                1.0,
            );
        } else if let Some(backdrop) = intro_backdrop.or(self.backdrop) {
            // `HGSSNativeBackgroundSampler`: 256 × 192 of the map from the scroll, wrapping, at 2×.
            let (ox, oy) = (
                (background.offset.0 / 2.0).floor() as i64,
                (background.offset.1 / 2.0).floor() as i64,
            );
            let mut screen = scrolled(backdrop, ox, oy);
            for (y, &shift) in self.raster.unwrap_or_default().iter().enumerate().take(192) {
                if shift != 0 {
                    let line = scrolled(backdrop, ox + shift, oy + y as i64);
                    screen.pixels[y * 256..y * 256 + 256].copy_from_slice(&line.pixels[..256]);
                }
            }
            if background.grayscale {
                screen = grayscaled(&screen);
            }
            if let Some((rgb, amount)) = fade {
                screen = tinted(&screen, rgb, amount);
            }
            if let Some(lit) = self.lit(&screen, 8) {
                screen = lit;
            }
            canvas.draw_picture(&screen, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if let Some(intro) = &self.intro {
            intro.platforms(canvas, k);
        }
        // Tasks 80–83's window also keeps BG0 (the pictures and particles) out.
        let window = self.window.and_then(|w| {
            let mask = self.fill_window(canvas, w, fade, background, k)?;
            let hides = matches!(
                w.layer,
                crate::particle::clone_tasks::WindowLayer::Artwork { .. }
            );
            Some((mask, hides.then(|| canvas.pixels.clone())))
        });
        self.picture_copy(canvas, false, k);
        self.sprites(canvas, true, k);
        self.clones(canvas, true, k);
        self.shadow_under(canvas, k);
        self.picture(canvas, &self.player, true, k);
        self.picture(canvas, &self.opponent, false, k);
        self.picture_copy(canvas, true, k);
        if let Some(intro) = &self.intro {
            intro.trainers(canvas, k);
        }
        if let Some(effect) = &self.effect {
            effect.draw(canvas, k);
        }
        // ponytail: the SPL plane overlays the pictures instead of depth-testing them as BG0 does.
        if let Some(plane) = self.particles {
            canvas.draw_picture(plane, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if let Some((mask, Some(below))) = &window {
            for (i, inside) in mask.iter().enumerate() {
                if *inside {
                    canvas.pixels[i] = below[i];
                }
            }
        }
        self.clones(canvas, false, k);
        self.sprites(canvas, false, k);
        if let Some(intro) = &self.intro {
            intro.send_out(canvas, k);
            // ponytail: the SPL plane overlays the pictures instead of depth-testing them as BG0 does; the
            // sparkle sits in front of its Pokémon, so only a particle behind a picture would differ.
            if let Some(plane) = intro.sparkle {
                canvas.draw_picture(plane, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
            }
        }
        self.feedback(canvas, k);
        let (opponent_hud, player_hud) = self.intro.as_ref().map_or((0.0, 0.0), |i| {
            (i.frame.opponent_hud_x, i.frame.player_hud_x)
        });
        let (opponent_hud, player_hud) = (
            opponent_hud.min(self.look.hud_x[1]),
            player_hud.max(self.look.hud_x[0]),
        );
        if !self.hides_hud {
            hud(
                canvas,
                fonts,
                language,
                &self.opponent,
                false,
                &self.numbers,
                self.experience,
                (opponent_hud, 40.0),
                k,
            );
            hud(
                canvas,
                fonts,
                language,
                &self.player,
                true,
                &self.numbers,
                self.experience,
                (256.0 + player_hud, 192.0),
                k,
            );
        }
        if let Some(intro) = &self.intro {
            intro.gauges(canvas, k);
        }
        let message = if self.message.is_empty() {
            language.t(
                "{pokemon|은/는} 무엇을 할까?",
                &[("pokemon", &self.player.name)],
            )
        } else {
            self.message.clone()
        };
        field::dialogue_panel(canvas, fonts, &message, STAGE_HEIGHT, 512.0, k);
    }

    /// `HGSSSwitchEffects` and `HGSSCaptureEffects`: the ball with its shadow, the recall beam and the sparks.
    fn feedback(&self, canvas: &mut Canvas, k: f64) {
        let look = &self.look;
        if let Some((player, ball)) = &look.ball {
            let item = ball
                .item
                .as_deref()
                .unwrap_or(self.caught_in[feedback::side(*player)]);
            if ball.shadow {
                let points = (0..24)
                    .map(|i| {
                        let a = f64::from(i) * std::f64::consts::TAU / 24.0;
                        (ball.point.0 + a.cos() * 12.0, 184.0 + a.sin() * 3.0)
                    })
                    .collect();
                fill(canvas, points, 0, 0.22 * ball.opacity, k);
            }
            if let Some(image) =
                (self.balls)(item, ball.cell).or_else(|| (self.balls)("pokeBall", ball.cell))
            {
                let size = f64::from(image.width) * 2.0;
                let (x, y) = (
                    (ball.point.0 / 2.0).floor() * 2.0,
                    (ball.point.1 / 2.0).floor() * 2.0,
                );
                // It rocks about its bottom edge.
                let (sin, cos) = ball.angle.to_radians().sin_cos();
                let centre = (x + sin * size / 2.0, y + (1.0 - cos) * size / 2.0);
                let dark = ball.locked.then(|| tinted(image, 0, 0.35));
                super::badges::rotated(
                    canvas,
                    dark.as_ref().unwrap_or(image),
                    centre,
                    size,
                    ball.angle,
                    ball.opacity,
                    k,
                );
            }
        }
        if let Some((player, amount)) = look.beam {
            let (from, to_x) = if player {
                (PLAYER_TARGET, 0.0)
            } else {
                (OPPONENT_TARGET, 512.0)
            };
            let to = (to_x, from.1 + 12.0);
            let (dx, dy) = (to.0 - from.0, to.1 - from.1);
            let length = dx.hypot(dy);
            let (nx, ny) = (-dy / length * 2.0, dx / length * 2.0);
            let line = vec![
                (from.0 + nx, from.1 + ny),
                (to.0 + nx, to.1 + ny),
                (to.0 - nx, to.1 - ny),
                (from.0 - nx, from.1 - ny),
            ];
            fill(canvas, line, 0xFF5980, amount, k);
        }
        if let Some((player, count, distance, amount)) = look.flash {
            spark_ring(canvas, player, count, distance, amount, k);
        }
        if look.sparkle > 0.0 {
            // SwiftUI .yellow.
            for (x, y) in [(354.0, 140.0), (384.0, 128.0), (414.0, 140.0)] {
                for r in [
                    Rect::new(x - 2.0, y - 6.0, 4.0, 12.0),
                    Rect::new(x - 6.0, y - 2.0, 12.0, 4.0),
                ] {
                    hgss::fill_rect(canvas, r, 0xFFCC00, look.sparkle, k);
                }
            }
        }
    }

    /// The front picture's shadow stays on the ground at 64 × 16 (`nativePokepicCommands`).
    fn shadow_under(&self, canvas: &mut Canvas, k: f64) {
        let Some(sheet) = self.shadow else {
            return;
        };
        let (size, x_offset) = match self.opponent.metrics {
            _ if self.opponent.doll => (1, 0),
            Some(m) => (m.shadow_size.unwrap_or(0), m.shadow_x_offset),
            None => return,
        };
        // A cropped picture (Dig, Nightmare) hides its shadow.
        if self.hides_shadow
            || !(1..=3).contains(&size)
            || self.opponent.picture.is_none()
            || self.opponent.task.crop.is_some()
        {
            return;
        }
        let row = sheet.crop(0, (size as u32 - 1) * 16, 64, 16);
        let opacity = self
            .intro
            .as_ref()
            .map_or(1.0, |i| i.frame.opponent_opacity)
            * self.look.opacity[1];
        if opacity <= 0.0 {
            return;
        }
        let x = 384.0 + self.opponent.dx + f64::from(x_offset * 2);
        // centre y = sourceY + (36 − yOffset + shadowHeight) × 2 with sourceY = (50 + yOffset − shadowHeight) × 2.
        let y = 172.0;
        canvas.draw_picture(
            &row,
            ((x - 64.0) * k, (y - 16.0) * k),
            (128.0 * k, 32.0 * k),
            opacity,
        );
    }

    /// `PokepicManager_DrawAll`'s integer quad: the 80 × 80 picture at 2× around the body centre.
    /// Fills the OBJ window's copies' shapes with its BG2 layer over a black backdrop (BG3 is not shown inside
    /// the window) and returns the window mask, one entry per canvas pixel.
    fn fill_window(
        &self,
        canvas: &mut Canvas,
        window: &crate::particle::moves::WindowDraw,
        fade: Option<(u32, f64)>,
        background: crate::particle::visuals::Background,
        k: f64,
    ) -> Option<Vec<bool>> {
        use crate::particle::clone_tasks::WindowLayer;
        let mut shapes = Canvas::new(canvas.width, canvas.height, 0);
        for copy in &window.copies {
            let fighter = if copy.player {
                &self.player
            } else {
                &self.opponent
            };
            let Some(image) = fighter.picture else {
                continue;
            };
            let (w, h) = (f64::from(image.width), f64::from(image.height));
            shapes.draw_object(
                image,
                copy.center,
                (-w, -h),
                (w * 2.0, h * 2.0),
                copy.pivot,
                copy.scale,
                0.0,
                (16, 0),
                k,
            );
        }
        let mask: Vec<bool> = shapes.pixels.iter().map(|p| p >> 24 != 0).collect();
        // The layer as a 256 × 192 screen in DS pixels.
        let (screen, (a, _)) = match &window.layer {
            WindowLayer::Artwork { scroll, blend, .. } => {
                (scrolled(window.artwork?, 0, *scroll), *blend)
            }
            WindowLayer::Battlefield { rows } => {
                let map = self.backdrop?;
                let (ox, oy) = (
                    (background.offset.0 / 2.0).floor() as i64,
                    (background.offset.1 / 2.0).floor() as i64,
                );
                let mut screen = scrolled(map, ox, oy);
                for (y, &shift) in rows.iter().enumerate().take(192) {
                    let line = scrolled(map, ox + shift, oy + y as i64);
                    screen.pixels[y * 256..y * 256 + 256].copy_from_slice(&line.pixels[..256]);
                }
                if background.grayscale {
                    screen = grayscaled(&screen);
                }
                if let Some((rgb, amount)) = fade {
                    screen = tinted(&screen, rgb, amount);
                }
                (screen, (16, 0))
            }
        };
        let a = a.clamp(0, 16) as u32;
        let width = canvas.width as usize;
        for (i, _) in mask.iter().enumerate().filter(|(_, inside)| **inside) {
            let (x, y) = ((i % width) as f64 / k / 2.0, (i / width) as f64 / k / 2.0);
            let source = screen.pixels[(y as usize).min(191) * 256 + (x as usize).min(255)];
            let channel = |shift: u32| ((((source >> shift) & 255) * a) / 16).min(255) << shift;
            canvas.pixels[i] = if source >> 24 == 0 {
                0xFF00_0000
            } else {
                0xFF00_0000 | channel(16) | channel(8) | channel(0)
            };
        }
        Some(mask)
    }

    /// `HGSSNativeBackgroundSampler.picture`: the 80 × 80 picture on BG2 at its body centre, each line
    /// shifted by its row offset and wrapped at 512, inside Nightmare's window when one is on.
    fn picture_copy(&self, canvas: &mut Canvas, front: bool, k: f64) {
        let Some((copy, center)) = self.picture_copy.filter(|(c, _)| c.spite == front) else {
            return;
        };
        let fighter = if copy.player {
            &self.player
        } else {
            &self.opponent
        };
        let Some(image) = fighter.picture else {
            return;
        };
        // Spite blends the copy's palette halfway to black when it starts.
        let dark = copy.spite.then(|| tinted(image, 0, 0.5));
        let image = dark.as_ref().unwrap_or(image);
        let origin = (
            (center.0 / 2.0 - 40.0).floor() as i64,
            (center.1 / 2.0 - 40.0).floor() as i64,
        );
        let inside = |p: i64, start: i64, end: i64| {
            if start < end {
                p >= start && p < end
            } else {
                start > end && (p >= start || p < end)
            }
        };
        let (a, b) = (
            copy.blend.0.clamp(0, 16) as u32,
            copy.blend.1.clamp(0, 16) as u32,
        );
        let size = (image.width.min(80) as i64, image.height.min(80) as i64);
        let width = canvas.width as usize;
        for i in 0..canvas.pixels.len() {
            let (x, y) = (
                ((i % width) as f64 / k / 2.0) as i64,
                ((i / width) as f64 / k / 2.0) as i64,
            );
            if let Some((l, r, t, bottom)) = copy.window
                && !(inside(x, l, r) && inside(y, t, bottom))
            {
                continue;
            }
            let shift = copy
                .rows
                .as_ref()
                .and_then(|rows| rows.get(y as usize))
                .copied()
                .unwrap_or(0);
            let (sx, sy) = match copy.lines.as_ref().and_then(|l| l.get(y as usize)) {
                Some(&(lx, ly)) => ((x + lx) & 511, (y + ly) & 511),
                None => ((x - origin.0 + shift) & 511, (y - origin.1) & 511),
            };
            if sx >= size.0 || sy >= size.1 {
                continue;
            }
            let source = image.pixels[(sy * i64::from(image.width) + sx) as usize];
            if source >> 24 == 0 {
                continue;
            }
            let below = canvas.pixels[i];
            let channel = |shift: u32| {
                ((((source >> shift) & 255) * a + ((below >> shift) & 255) * b) / 16).min(255)
                    << shift
            };
            canvas.pixels[i] = 0xFF00_0000 | channel(16) | channel(8) | channel(0);
        }
    }

    /// The image lightened by the move's brightness when it covers `plane`.
    fn lit(&self, image: &Image, plane: i64) -> Option<Image> {
        let (amount, planes) = self.brightness;
        (amount > 0.0 && planes & plane != 0).then(|| tinted(image, 0xFF_FFFF, amount))
    }

    /// The move's copies of the pictures behind (BG priority above 1) or in front of the particles.
    fn clones(&self, canvas: &mut Canvas, behind: bool, k: f64) {
        for clone in self.clones.iter().filter(|c| c.behind == behind) {
            let fighter = if clone.player {
                &self.player
            } else {
                &self.opponent
            };
            let Some(image) = fighter.picture else {
                continue;
            };
            let toned = clone.tone.map(|t| toned(image, t));
            let image = toned.as_ref().unwrap_or(image);
            let shown = clone
                .tint
                .map(|(rgb, amount)| tinted(image, rgb555(rgb as u16), amount));
            let image = shown.as_ref().unwrap_or(image);
            let lit = self.lit(image, 16);
            let image = lit.as_ref().unwrap_or(image);
            let (w, h) = (f64::from(image.width), f64::from(image.height));
            canvas.draw_masked_object(
                image,
                clone.center,
                (-w, -h),
                (w * 2.0, h * 2.0),
                clone.pivot,
                clone.scale,
                0.0,
                clone.blend,
                k,
                clone.mask,
            );
        }
    }

    /// The move's sprites in front of or behind the pictures.
    fn sprites(&self, canvas: &mut Canvas, behind: bool, k: f64) {
        for sprite in self.sprites.iter().filter(|s| s.behind_actor == behind) {
            let tinted_image = sprite
                .tint
                .map(|(rgb, amount)| tinted(sprite.image, rgb555(rgb as u16), amount));
            let image = tinted_image.as_ref().unwrap_or(sprite.image);
            let lit = self.lit(image, 16);
            canvas.draw_object(
                lit.as_ref().unwrap_or(image),
                sprite.position,
                sprite.origin,
                sprite.size,
                sprite.pivot,
                sprite.scale,
                sprite.rotation,
                sprite.blend,
                k,
            );
        }
    }

    fn picture(&self, canvas: &mut Canvas, f: &Fighter, back: bool, k: f64) {
        let Some(image) = f.picture else {
            return;
        };
        let (cx, cy) = body_center(f, back);
        let (w, h) = (f64::from(image.width), f64::from(image.height));
        let left = cx + f.dx - (w / 2.0).floor() * 2.0;
        let on = feedback::side(back);
        let top = cy - (h / 2.0).floor() * 2.0 + self.look.dy[on];
        let task = f.task;
        let intro = self.intro.as_ref();
        let frame = intro.map(|i| i.frame);
        let opacity = task.opacity
            * self.look.opacity[on]
            * frame.map_or(1.0, |fr| {
                if back {
                    fr.player_opacity
                } else {
                    fr.opponent_opacity
                }
            });
        if opacity <= 0.0 {
            return;
        }
        // The send-out grows the picture from its centre in the ball's colour; the wild one fades from dark.
        let send_out = frame.and_then(|fr| fr.send_out.as_ref().filter(|v| v.player == back));
        let scale = send_out.map_or(1.0, |v| v.scale) * self.look.scale[on];
        let entry = f.entry;
        let darkness = frame.map_or(0.0, |fr| fr.opponent_darkness);
        let tint = match send_out {
            _ if entry.tint > 0 => Some((rgb555(entry.color as u16), entry.tint as f64 / 16.0)),
            Some(v) if v.tint > 0.0 => {
                let ball = if back {
                    intro.map_or("pokeBall", |i| i.ball)
                } else {
                    "pokeBall"
                };
                Some((rgb555(entrance::fade_color(ball)), v.tint))
            }
            _ if self.look.tint[on].is_some_and(|t| t.1 > 0.0) => {
                self.look.tint[on].map(|(rgb, amount)| (rgb555(rgb), amount))
            }
            _ if !back && darkness > 0.0 => Some((0, darkness)),
            // A move's palette fade (task 34).
            _ => task
                .tint
                .filter(|t| t.amount > 0.0)
                .map(|t| (rgb555(t.rgb555 as u16), t.amount)),
        };
        // Tasks 67 and 79 show only part of the texture, where it lies.
        let cropped = task.crop.map(|(x, y, cw, ch)| {
            let mut part = Image {
                width: image.width,
                height: image.height,
                pixels: image.pixels.clone(),
            };
            for (i, pixel) in part.pixels.iter_mut().enumerate() {
                let (px, py) = (
                    (i % image.width as usize) as i64,
                    (i / image.width as usize) as i64,
                );
                if px < x || px >= x + cw || py < y || py >= y + ch {
                    *pixel = 0;
                }
            }
            part
        });
        let image: &Image = match &cropped {
            Some(part) => part,
            None => image,
        };
        let shown = tint.map(|(rgb, amount)| tinted(image, rgb, amount));
        let shown = self.lit(shown.as_ref().unwrap_or(image), 1).or(shown);
        // The entry track moves the picture in DS pixels and rotates it about its centre + pivot x; a move's
        // task adds its own rotation about its pivot (`originalRotation`, `originalRotationAnchor`).
        let (ex, ey) = (
            left + entry.x * 2.0 + task.offset.0,
            top + entry.y * 2.0 + task.offset.1,
        );
        let pivot = (
            ex + w + entry.pivot_x * 2.0 + task.pivot.0,
            ey + h + task.pivot.1,
        );
        canvas.draw_affine(
            shown.as_ref().unwrap_or(image),
            (ex * k, ey * k),
            (w * 2.0 * k, h * 2.0 * k),
            (
                scale * entry.scale_x * task.scale.0,
                scale * entry.scale_y * task.scale.1,
            ),
            entry.rotation + task.rotation,
            (pivot.0 * k, pivot.1 * k),
            opacity,
        );
    }
}

/// `HGSSBattleHUD`'s tapered panel, mirrored for the player.
fn panel(origin: Point, height: f64, inset: f64, player: bool) -> Vec<Point> {
    let points = [
        (0.0, 0.0),
        (232.0, 0.0),
        (236.0, 4.0),
        (244.0, height - 10.0),
        (256.0, height - 4.0),
        (256.0, height),
        (0.0, height),
    ];
    points
        .iter()
        .map(|&(px, py)| {
            let x = inset + px * (256.0 - inset * 2.0) / 256.0;
            let y = inset + py * (height - inset * 2.0) / height;
            (origin.0 + if player { 256.0 - x } else { x }, origin.1 + y)
        })
        .collect()
}

/// The part of `polygon` between `top` and `bottom` (one Sutherland–Hodgman pass per edge).
fn clip_rows(polygon: &[Point], top: f64, bottom: f64) -> Vec<Point> {
    let pass = |points: &[Point], inside: &dyn Fn(f64) -> bool, edge: f64| {
        let mut out = Vec::new();
        for i in 0..points.len() {
            let (a, b) = (points[i], points[(i + 1) % points.len()]);
            let cross = || (a.0 + (edge - a.1) / (b.1 - a.1) * (b.0 - a.0), edge);
            match (inside(a.1), inside(b.1)) {
                (true, true) => out.push(b),
                (true, false) => out.push(cross()),
                (false, true) => {
                    out.push(cross());
                    out.push(b);
                }
                (false, false) => {}
            }
        }
        out
    };
    let upper = pass(polygon, &|y| y >= top, top);
    pass(&upper, &|y| y <= bottom, bottom)
}

fn fill(canvas: &mut Canvas, points: Vec<Point>, color: u32, opacity: f64, k: f64) {
    hgss::fill_path(canvas, points, color, opacity, k);
}

fn scaled_points(points: &[Point], dx: f64, dy: f64) -> Vec<Point> {
    points.iter().map(|&(x, y)| (x + dx, y + dy)).collect()
}

/// `colorInvert().colorMultiply(white 0.65)` on number art.
fn inverted(image: &Image) -> Image {
    let pixels = image
        .pixels
        .iter()
        .map(|&p| {
            let a = p >> 24;
            let channel = |shift: u32| {
                let c = (p >> shift) & 255;
                // Premultiplied: invert against alpha, then multiply.
                ((a - c.min(a)) * 166 + 127) / 255
            };
            (a << 24) | (channel(16) << 16) | (channel(8) << 8) | channel(0)
        })
        .collect();
    Image {
        width: image.width,
        height: image.height,
        pixels,
    }
}

/// A row of number art (`HGSSPartyNumber`), inverted and dimmed, scaled by `scale` about its right edge.
/// `HGSSBattleHUD.nameRow`: the original row reserves 76 points, 4 left of a two-digit level ("Lv" 32 + 2 × 16,
/// × 1.125). A three-digit level grows the slot by what it adds, keeping that gap from the gender mark.
fn level_slot(level_width: f64) -> f64 {
    let two_digit_slack = 76.0 - (32.0 + 16.0 * 2.0) * 1.125;
    (level_width + two_digit_slack).max(76.0)
}

/// The digits' scale: macOS's 1.125, taken down to whole screen pixels per art pixel (2 pt) so the strokes stay even.
/// A dragged window whose size falls between keeps 1.125, as whole pixels there would nearly halve the digits.
fn number_scale(k: f64) -> f64 {
    let whole = (2.0 * 1.125 * k + 1e-6).floor() / (2.0 * k);
    if whole >= 0.95 { whole } else { 1.125 }
}

fn number_row(
    canvas: &mut Canvas,
    parts: &[Option<&Image>],
    right: f64,
    centre_y: f64,
    scale: f64,
    k: f64,
) -> f64 {
    let widths: Vec<f64> = parts
        .iter()
        .map(|p| p.map_or(16.0, |i| f64::from(i.width) * 2.0))
        .collect();
    let total: f64 = widths.iter().sum::<f64>() * scale;
    let mut x = right - total;
    let top = centre_y - 8.0 * scale;
    for (part, w) in parts.iter().zip(&widths) {
        if let Some(image) = part {
            let art = inverted(image);
            canvas.draw_picture(
                &art,
                ((x * k).round(), (top * k).round()),
                (w * scale * k, 16.0 * scale * k),
                1.0,
            );
        }
        x += w * scale;
    }
    total
}

#[allow(clippy::too_many_arguments)]
fn hud(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    f: &Fighter,
    player: bool,
    numbers: &Numbers,
    experience: f64,
    origin: Point,
    k: f64,
) {
    let height = if player { 86.0 } else { 64.0 };
    let outer = panel(origin, height, 0.0, player);
    fill(canvas, scaled_points(&outer, 0.0, 4.0), 0x595959, 1.0, k);
    fill(canvas, outer, 0xFFFFFF, 1.0, k);
    fill(canvas, panel(origin, height, 2.0, player), OUTLINE, 1.0, k);
    let inner = panel(origin, height, 4.0, player);
    fill(canvas, inner.clone(), CREAM, 1.0, k);
    let (ox, oy) = origin;
    fill(
        canvas,
        clip_rows(&inner, oy + 4.0, oy + 14.0),
        0x595959,
        1.0,
        k,
    );
    fill(
        canvas,
        clip_rows(
            &inner,
            oy + 48.0,
            oy + 48.0 + if player { 96.0 } else { 64.0 },
        ),
        0xC2C2C2,
        1.0,
        k,
    );
    fill(
        canvas,
        clip_rows(&inner, oy + 48.0, oy + 50.0),
        0xFFFFFF,
        1.0,
        k,
    );

    // The name row: name, gender, then Lv and digits in 76 points at the right.
    let (row_x, row_w) = if player {
        (ox + 48.0, 200.0)
    } else {
        (ox + 18.0, 210.0)
    };
    let row_y = oy + if player { 18.0 } else { 14.0 };
    let centre = row_y + 13.0;
    let right = row_x + row_w;
    let mut parts = vec![numbers.level];
    parts.extend(
        f.level
            .to_string()
            .bytes()
            .map(|d| numbers.digits.get(usize::from(d - b'0')).copied().flatten()),
    );
    let level_width = number_row(canvas, &parts, right, centre, number_scale(k), k);
    let name = Style::new(Face::Regular, 22.0, OUTLINE);
    let shadow = Style::new(Face::Regular, 22.0, 0xA6A6A6);
    let ny = centre - fonts.line_height(name.face, name.size) / 2.0;
    text::draw(
        fonts,
        canvas,
        shadow,
        &f.name,
        (row_x + 2.0, ny + 2.0),
        k,
        1.0,
    );
    text::draw(fonts, canvas, name, &f.name, (row_x, ny), k, 1.0);
    if let Some(female) = f.female {
        let (mark, color) = if female {
            ("♀", 0xE65C4D)
        } else {
            ("♂", 0x4D75C7)
        };
        let style = Style::new(Face::Regular, 20.0, color);
        let gx = right - level_slot(level_width) - 4.0 - 16.0;
        let w = fonts.width(style, mark);
        let gy = centre - fonts.line_height(style.face, style.size) / 2.0;
        text::draw(
            fonts,
            canvas,
            style,
            mark,
            (gx + (16.0 - w) / 2.0, gy),
            k,
            1.0,
        );
    }

    let bar = if player {
        (ox + 116.0, oy + 46.0)
    } else {
        (ox + 70.0, oy + 44.0)
    };
    health_bar(canvas, f, bar, k);
    if f.hp == 0 || f.status.is_some() {
        let at = if player {
            (ox + 32.0, oy + 46.0)
        } else {
            (ox + 10.0, oy + 44.0)
        };
        let label = if f.hp == 0 {
            language.c("기절", "status-badge")
        } else {
            field_wait::status_label(f.status.as_deref().unwrap_or(""), language)
        };
        field_wait::status_badge(canvas, fonts, &label, f.status.as_deref(), f.hp == 0, at, k);
    }
    if player {
        let rect = Rect::new(ox + 120.0, oy + 64.0, 128.0, 18.0);
        hgss::fill_frame(canvas, rect, 2.0, 0.0, CREAM, 1.0, k);
        let mut parts: Vec<Option<&Image>> = digit_parts(numbers, f.hp);
        parts.push(numbers.slash);
        parts.extend(digit_parts(numbers, f.max_hp));
        let scale = number_scale(k);
        let width = parts.len() as f64 * 16.0 * scale;
        number_row(
            canvas,
            &parts,
            rect.x + (128.0 + width) / 2.0,
            rect.y + 9.0,
            scale,
            k,
        );
        experience_rail(canvas, (ox + 44.0, oy + 84.0), experience, k);
    }
}

fn digit_parts<'a>(numbers: &Numbers<'a>, value: u32) -> Vec<Option<&'a Image>> {
    value
        .to_string()
        .bytes()
        .map(|d| numbers.digits.get(usize::from(d - b'0')).copied().flatten())
        .collect()
}

fn experience_rail(canvas: &mut Canvas, (x, y): Point, fraction: f64, k: f64) {
    hgss::fill_frame(
        canvas,
        Rect::new(x, y, 208.0, 12.0),
        2.0,
        0.0,
        0xFFFFFF,
        1.0,
        k,
    );
    let r = |dx: f64, dy: f64, w: f64, h: f64, c: u32, canvas: &mut Canvas| {
        hgss::fill_rect(canvas, Rect::new(x + dx, y + dy, w, h), c, 1.0, k);
    };
    r(2.0, 0.0, 204.0, 10.0, 0x4D4D4D, canvas);
    r(4.0, 2.0, 200.0, 6.0, 0x7A7A7A, canvas);
    r(4.0, 2.0, 200.0, 2.0, 0xB3B3B3, canvas);
    r(4.0, 8.0, 200.0, 2.0, 0xD1D1D1, canvas);
    let width = (fraction.clamp(0.0, 1.0) * 100.0).floor() * 2.0;
    if width > 0.0 {
        r(4.0, 2.0, width, 6.0, 0x3070E0, canvas);
        r(4.0, 2.0, width, 2.0, 0x80B8F8, canvas);
        r(4.0, 6.0, width, 2.0, 0x2858B8, canvas);
    }
}

/// `healthPixels`: 48 DS pixels, at least one while any HP is left.
pub fn health_pixels(current: u32, maximum: u32) -> u32 {
    if maximum == 0 || current == 0 {
        return 0;
    }
    ((48 * current) / maximum).clamp(1, 48)
}

fn health_bar(canvas: &mut Canvas, f: &Fighter, (x, y): Point, k: f64) {
    let r = |dx: f64, dy: f64, w: f64, h: f64, c: u32, o: f64, canvas: &mut Canvas| {
        hgss::fill_rect(canvas, Rect::new(x + dx, y + dy, w, h), c, o, k);
    };
    // The 134 × 20 frame clips its 2-point corners: the grey plate keeps its top corners cut.
    r(2.0, 0.0, 130.0, 2.0, 0x8C8C8C, 1.0, canvas);
    r(0.0, 2.0, 134.0, 14.0, 0x8C8C8C, 1.0, canvas);
    r(2.0, 2.0, 130.0, 12.0, 0x474747, 1.0, canvas);
    r(32.0, 4.0, 98.0, 10.0, 0xB3B3B3, 1.0, canvas);
    r(34.0, 4.0, 96.0, 8.0, 0xFFFFFF, 1.0, canvas);
    let width = f64::from(health_pixels(f.hp, f.max_hp) * 2);
    if width > 0.0 {
        let color = if f.hp * 5 <= f.max_hp {
            0xF85838
        } else if f.hp * 2 <= f.max_hp {
            0xF8C830
        } else {
            0x48D058
        };
        r(34.0, 4.0, width, 8.0, color, 1.0, canvas);
        r(34.0, 4.0, width, 2.0, 0xFFFFFF, 0.4, canvas);
    }
    hp_label(canvas, (x + 2.0, y + 2.0), k);
}

/// "HP:" in 9 × 5 cells of 3 pt, each a whole number of screen pixels, centred in the 27 × 15 pt they take.
fn hp_label(canvas: &mut Canvas, (x, y): Point, k: f64) {
    const ROWS: [&str; 5] = [
        "101011100",
        "101010101",
        "111011100",
        "101010001",
        "101010000",
    ];
    let cell = (3.0 * k + 1e-6).floor().max(1.0);
    let left = ((x + 13.5) * k - 4.5 * cell).round();
    let top = ((y + 7.5) * k - 2.5 * cell).round();
    for (row, line) in ROWS.iter().enumerate() {
        for (column, _) in line.bytes().enumerate().filter(|(_, c)| *c == b'1') {
            let (x, y) = (left + column as f64 * cell, top + row as f64 * cell);
            canvas.tint_rect(x, y, x + cell, y + cell, 0xFFD633, 1.0);
        }
    }
}

/// What the lower screen offers.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Mode {
    Main,
    Moves,
    /// Text plays: the backdrop alone.
    Waiting,
    /// `HGSSBadgeAwardScreen`: 관장 선택 and 메뉴.
    BadgeAwarded,
}

pub struct MoveButton {
    pub name: String,
    pub type_id: String,
    pub type_name: String,
    pub pp: u32,
    pub max_pp: u32,
}

/// `HGSSBattleCommandScreen` for a wild battle.
pub struct Commands<'a> {
    pub mode: Mode,
    pub selected: usize,
    pub party_count: usize,
    pub moves: &'a [MoveButton],
    pub can_run: bool,
    /// A gym battle: 도망 reads 포기 (`runTitle`).
    pub gym: bool,
    pub backdrop: Option<&'a Image>,
}

const RED: u32 = 0xD62933;
const YELLOW: u32 = 0xF0AD29;
const BLUE: u32 = 0x3687C4;
const GREEN: u32 = 0x5CA845;

impl Commands<'_> {
    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        if let Some(backdrop) = self.backdrop {
            canvas.draw_picture(backdrop, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
        if self.mode == Mode::Waiting {
            return;
        }
        for i in 0..6 {
            let x = 16.0 + i as f64 * 24.0;
            if i < self.party_count.min(6) {
                hgss::ball_mark(canvas, (x, 16.0), 2.0, k);
            } else {
                hgss::fill_rect(
                    canvas,
                    Rect::new(x + 4.0, 24.0, 12.0, 4.0),
                    0xADB5AD,
                    1.0,
                    k,
                );
            }
        }
        match self.mode {
            Mode::Moves => self.moves(canvas, fonts, language, k),
            _ => self.main(canvas, fonts, language, k),
        }
    }

    fn main(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let fight = Rect::new(68.0, 76.0, 376.0, 144.0);
        command_button(canvas, fight, RED, self.selected == 0, true, k);
        let awarded = self.mode == Mode::BadgeAwarded;
        let title = language.s(if awarded {
            "관장 선택"
        } else {
            "싸운다"
        });
        let style = Style::new(Face::Bold, 32.0, 0xFFFFFF);
        let tw = fonts.width(style, &title);
        let x = fight.x + (fight.w - (30.0 + 12.0 + tw)) / 2.0;
        hgss::ball_mark(canvas, (x, fight.y + (fight.h - 30.0) / 2.0), 3.0, k);
        let ty = fight.y + (fight.h - fonts.line_height(style.face, style.size)) / 2.0;
        text::draw(fonts, canvas, style, &title, (x + 42.0, ty), k, 1.0);
        let buttons = [
            (language.s("가방"), YELLOW, true, INK),
            (
                language.s(if self.gym { "포기" } else { "도망" }),
                BLUE,
                self.can_run,
                0xFFFFFF,
            ),
            (language.s("포켓몬"), GREEN, true, 0xFFFFFF),
        ];
        let footer = Style::new(Face::Secondary, 18.0, INK);
        if awarded {
            let rect = Rect::new(180.0, 270.0, 152.0, 76.0);
            command_button(canvas, rect, BLUE, self.selected == 1, true, k);
            let style = Style::new(Face::Regular, 22.0, 0xFFFFFF);
            centred(canvas, fonts, style, &language.s("메뉴"), rect, k);
            let line = language.s("Enter 관장 선택 · Esc 메뉴");
            centred(
                canvas,
                fonts,
                footer,
                &line,
                Rect::new(16.0, 354.0, 480.0, 24.0),
                k,
            );
            return;
        }
        for (i, (title, color, enabled, ink)) in buttons.iter().enumerate() {
            let rect = Rect::new(16.0 + i as f64 * 164.0, 270.0, 152.0, 76.0);
            command_button(canvas, rect, *color, self.selected == i + 1, *enabled, k);
            let ink = if *enabled { *ink } else { 0x6E6E6E };
            centred(
                canvas,
                fonts,
                Style::new(Face::Regular, 22.0, ink),
                title,
                rect,
                k,
            );
        }
        centred(
            canvas,
            fonts,
            footer,
            &language.s("방향키 · Enter 선택"),
            Rect::new(16.0, 354.0, 480.0, 24.0),
            k,
        );
    }

    fn moves(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let secondary = Style::new(Face::Secondary, 18.0, INK);
        for i in 0..4 {
            let rect = move_rect(i);
            match self.moves.get(i) {
                Some(m) => {
                    let enabled = m.pp > 0;
                    command_button(
                        canvas,
                        rect,
                        type_color(&m.type_id),
                        self.selected == i,
                        enabled,
                        k,
                    );
                    let ink = if enabled { INK } else { 0x6E6E6E };
                    centred(
                        canvas,
                        fonts,
                        Style::new(Face::Regular, 22.0, ink),
                        &m.name,
                        Rect::new(rect.x + 20.0, rect.y + 20.0, 192.0, 44.0),
                        k,
                    );
                    let row = Rect::new(rect.x + 20.0, rect.y + 70.0, 192.0, 22.0);
                    let style = Style::new(Face::Secondary, 18.0, ink);
                    let ty = row.y + (row.h - fonts.line_height(style.face, style.size)) / 2.0;
                    text::draw(fonts, canvas, style, &m.type_name, (row.x, ty), k, 1.0);
                    let pp = format!("PP {}/{}", m.pp, m.max_pp);
                    let w = fonts.width(style, &pp);
                    text::draw(fonts, canvas, style, &pp, (row.x + row.w - w, ty), k, 1.0);
                }
                None => {
                    hgss::fill_rect(canvas, rect, 0xDBDBDB, 1.0, k);
                    hgss::stroke_frame(
                        canvas,
                        rect,
                        hgss::RADIUS_CONTROL,
                        2.0,
                        2.0,
                        0x999999,
                        1.0,
                        k,
                    );
                    centred(
                        canvas,
                        fonts,
                        Style::new(Face::Regular, 22.0, INK),
                        "—",
                        rect,
                        k,
                    );
                }
            }
        }
        let help = match self.moves.get(self.selected) {
            Some(m) if m.pp == 0 => language.s("PP가 부족합니다"),
            Some(m) => language.t("{move} · B / Esc 취소", &[("move", &m.type_name)]),
            None => language.s("B · Esc 취소"),
        };
        let hy = 300.0 + (68.0 - fonts.line_height(secondary.face, secondary.size)) / 2.0;
        text::draw(fonts, canvas, secondary, &help, (16.0, hy), k, 1.0);
        let cancel = cancel_rect();
        command_button(
            canvas,
            cancel,
            BLUE,
            self.selected >= self.moves.len().min(4).max(self.moves.len()),
            true,
            k,
        );
        centred(
            canvas,
            fonts,
            Style::new(Face::Regular, 22.0, 0xFFFFFF),
            &language.s("취소"),
            cancel,
            k,
        );
    }
}

pub fn move_rect(index: usize) -> Rect {
    Rect::new(
        16.0 + (index % 2) as f64 * 248.0,
        52.0 + (index / 2) as f64 * 124.0,
        232.0,
        112.0,
    )
}

pub fn cancel_rect() -> Rect {
    Rect::new(364.0, 308.0, 132.0, 52.0)
}

/// The main screen's four buttons: 싸운다, 가방, 도망, 포켓몬.
pub fn command_rect(index: usize) -> Rect {
    match index {
        0 => Rect::new(68.0, 76.0, 376.0, 144.0),
        i => Rect::new(16.0 + (i - 1) as f64 * 164.0, 270.0, 152.0, 76.0),
    }
}

fn centred(canvas: &mut Canvas, fonts: &Fonts, style: Style, title: &str, rect: Rect, k: f64) {
    let w = fonts.width(style, title);
    let y = rect.y + (rect.h - fonts.line_height(style.face, style.size)) / 2.0;
    text::draw(
        fonts,
        canvas,
        style,
        title,
        (rect.x + (rect.w - w) / 2.0, y),
        k,
        1.0,
    );
}

/// `HGSSCommandButtonStyle`.
pub(super) fn command_button(
    canvas: &mut Canvas,
    rect: Rect,
    color: u32,
    selected: bool,
    enabled: bool,
    k: f64,
) {
    let body = hgss::frame_path(rect, hgss::RADIUS_CONTROL, 2.0);
    fill(
        canvas,
        body.clone(),
        if enabled { color } else { 0xC7C7C7 },
        1.0,
        k,
    );
    let lower = clip_rows(&body, rect.y + 28.0, rect.y + rect.h);
    fill(
        canvas,
        lower,
        0x000000,
        if enabled { 0.14 } else { 0.04 },
        k,
    );
    let band = clip_rows(&body, rect.y + 4.0, rect.y + 12.0)
        .into_iter()
        .map(|(x, y)| (x.clamp(rect.x + 8.0, rect.x + rect.w - 8.0), y))
        .collect();
    fill(canvas, band, 0xFFFFFF, 0.26, k);
    hgss::stroke_frame(
        canvas,
        rect,
        hgss::RADIUS_CONTROL,
        2.0,
        4.0,
        0x404040,
        1.0,
        k,
    );
    hgss::stroke_frame(
        canvas,
        rect.inset(6.0),
        hgss::RADIUS_CONTROL,
        2.0,
        2.0,
        0xFFFFFF,
        0.7,
        k,
    );
    if selected && enabled {
        hgss::stroke_frame(
            canvas,
            rect.inset(10.0),
            hgss::RADIUS_CONTROL,
            2.0,
            4.0,
            0xFFFFFF,
            1.0,
            k,
        );
    }
}

/// `HGSSNicknameQuestion` on both screens (512 × 768): the intro battlefield without platforms, the caught
/// Pokémon centred at (256, 144) in a 160-point box (`sprite` with its fitted size), the question, and 예 / 아니요
/// on the command backdrop (DS (8, 40) and (8, 112), 240 × 56).
#[allow(clippy::too_many_arguments)]
pub fn nickname_question(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    name: &str,
    backdrop: Option<&Image>,
    sprite: Option<(&Image, f64, f64)>,
    commands: Option<&Image>,
    cursor: usize,
    k: f64,
) {
    hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), 0x000000, 1.0, k);
    if let Some(backdrop) = backdrop {
        let screen = backdrop.crop(0, 0, 256, 192);
        canvas.draw_picture(&screen, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
    }
    if let Some((image, w, h)) = sprite {
        canvas.draw_picture(
            image,
            ((256.0 - w / 2.0) * k, (144.0 - h / 2.0) * k),
            (w * k, h * k),
            1.0,
        );
    }
    let line = language.t("{pokemon}에게 이름을 붙이겠습니까?", &[("pokemon", name)]);
    super::field::dialogue_panel(canvas, fonts, &line, 288.0, 512.0, k);
    if let Some(commands) = commands {
        canvas.draw_picture(commands, (0.0, 384.0 * k), (512.0 * k, 384.0 * k), 1.0);
    }
    for (i, title) in [language.s("예"), language.s("아니요")].iter().enumerate() {
        let rect = nickname_answer(i);
        command_button(canvas, rect, BLUE, cursor == i, true, k);
        centred(
            canvas,
            fonts,
            Style::new(Face::Bold, 32.0, 0xFFFFFF),
            title,
            rect,
            k,
        );
    }
}

/// 예 (0) and 아니요 (1) in the 768-point canvas.
pub fn nickname_answer(index: usize) -> Rect {
    Rect::new(
        16.0,
        384.0 + if index == 0 { 80.0 } else { 224.0 },
        480.0,
        112.0,
    )
}

fn type_color(id: &str) -> u32 {
    let (r, g, b) = match id {
        "fire" => (0.91, 0.43, 0.24),
        "water" => (0.35, 0.61, 0.83),
        "grass" => (0.43, 0.69, 0.29),
        "electric" => (0.92, 0.72, 0.20),
        "ice" => (0.48, 0.77, 0.81),
        "fighting" => (0.74, 0.38, 0.29),
        "poison" => (0.64, 0.39, 0.68),
        "ground" => (0.74, 0.61, 0.36),
        "flying" => (0.57, 0.61, 0.83),
        "psychic" => (0.85, 0.39, 0.55),
        "bug" => (0.62, 0.68, 0.26),
        "rock" => (0.67, 0.61, 0.38),
        "ghost" => (0.49, 0.43, 0.67),
        "dragon" => (0.47, 0.41, 0.77),
        "dark" => (0.43, 0.39, 0.36),
        "steel" => (0.61, 0.65, 0.69),
        _ => (0.65, 0.64, 0.55),
    };
    let c = |v: f64| (v * 255.0).round() as u32;
    (c(r) << 16) | (c(g) << 8) | c(b)
}

/// `.monospacedDigit()` text ending at `right`: each digit centred in a cell as wide as "0".
fn tabular(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    number: &str,
    (right, y): Point,
    k: f64,
) {
    let cell = fonts.width(style, "0");
    let start = right - cell * number.chars().count() as f64;
    for (i, digit) in number.chars().enumerate() {
        let glyph = digit.to_string();
        let x = start + cell * i as f64 + (cell - fonts.width(style, &glyph)) / 2.0;
        text::draw(fonts, canvas, style, &glyph, (x, y), k, 1.0);
    }
}

/// `HGSSLevelUpStats`: the six-row increase (`+N`, two right-aligned digits) or total window, 256 × 224 points with
/// its top right at the upper screen's right edge, 96 points down.
pub fn level_up_window(
    canvas: &mut Canvas,
    fonts: &Fonts,
    language: Language,
    values: &[i64; 6],
    totals: bool,
    k: f64,
) {
    let window = Rect::new(256.0, 96.0, 256.0, 224.0);
    hgss::fill_frame(
        canvas,
        window,
        hgss::RADIUS_CONTROL,
        1.0,
        hgss::WHITE,
        1.0,
        k,
    );
    hgss::stroke_frame(canvas, window, hgss::RADIUS_CONTROL, 1.0, 2.0, INK, 1.0, k);
    let style = field::dialogue_style(INK);
    let (x, y) = (window.x + 16.0, window.y + 16.0);
    let labels = ["HP", "공격", "방어", "특수공격", "특수방어", "스피드"];
    for (i, (label, value)) in labels.iter().zip(values).enumerate() {
        let row = y + 32.0 * i as f64;
        text::draw(fonts, canvas, style, &language.s(label), (x, row), k, 1.0);
        let number = value.to_string();
        let right = if totals {
            x + 144.0 + 72.0
        } else {
            let plus = fonts.width(style, "+");
            text::draw(fonts, canvas, style, "+", (x + 160.0, row), k, 1.0);
            x + 160.0 + plus + 2.0 * fonts.width(style, "0")
        };
        tabular(canvas, fonts, style, &number, (right, row), k);
    }
}

/// `HGSSDefeatScene` (blackout.c): a white upper screen with the unframed 200 × 120 DS-pixel text block, centred
/// and 8 points left, ▼ at (472, 352), over a black lower screen. Draws into a 512 × 768 content canvas.
pub fn defeat_scene(canvas: &mut Canvas, fonts: &Fonts, message: &str, k: f64) {
    hgss::fill_rect(
        canvas,
        Rect::new(0.0, 0.0, 512.0, 384.0),
        hgss::WHITE,
        1.0,
        k,
    );
    hgss::fill_rect(canvas, Rect::new(0.0, 384.0, 512.0, 384.0), 0, 1.0, k);
    let style = field::dialogue_style(INK);
    let widest = message
        .split('\n')
        .map(|row| fonts.width(style, row))
        .fold(0.0, f64::max)
        .min(400.0);
    let x = 64.0 + (400.0 - widest) / 2.0 - 8.0;
    for (i, row) in message.split('\n').enumerate() {
        text::draw(
            fonts,
            canvas,
            style,
            row,
            (x, 80.0 + field::DIALOGUE_LINE * i as f64),
            k,
            1.0,
        );
    }
    let arrow = Style::new(Face::Secondary, 18.0, INK);
    let (w, h) = (
        fonts.width(arrow, "▼"),
        fonts.line_height(arrow.face, arrow.size),
    );
    text::draw(
        fonts,
        canvas,
        arrow,
        "▼",
        (472.0 - w / 2.0, 352.0 - h / 2.0),
        k,
        1.0,
    );
}

/// The fighter's picture centre in points (`HGSSPokemonPictureMetadata.bodyCenter`), or the layout's default.
pub fn body_center(f: &Fighter, back: bool) -> Point {
    if f.doll {
        // Measured on the reference capture: the doll has its own offsets.
        return if back { (128.0, 256.0) } else { (384.0, 148.0) };
    }
    f.metrics
        .and_then(|m| m.body_center(back, f.female == Some(true)))
        .unwrap_or(if back { (128.0, 224.0) } else { (384.0, 120.0) })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Lv and HP digits: every art pixel is a whole square at each size the window opens in or steps to.
    #[test]
    fn the_digits_keep_even_pixels() {
        for (k, pixel) in [(0.5, 1), (1.0, 2), (1.5, 3), (2.0, 4)] {
            assert!(
                (number_scale(k) * 2.0 * k - f64::from(pixel)).abs() < 1e-9,
                "{k}"
            );
            let art = Image {
                width: 8,
                height: 8,
                pixels: (0..64)
                    .map(|i| if i % 2 == 0 { 0xFF00_0000 } else { 0xFFFF_FFFF })
                    .collect(),
            };
            let mut canvas = Canvas::new(60, 60, 0xFF80_8080);
            number_row(&mut canvas, &[Some(&art)], 25.3, 12.7, number_scale(k), k);
            let row = canvas
                .pixels
                .chunks(60)
                .find(|r| r.iter().any(|p| *p != 0xFF80_8080));
            let runs: Vec<i32> = row
                .expect("the digit is drawn")
                .chunk_by(|a, b| a == b)
                .filter(|run| run[0] != 0xFF80_8080)
                .map(|run| run.len() as i32)
                .collect();
            assert_eq!(runs, [pixel; 8], "{k}");
        }
    }

    /// Every cell of "HP:" is the same whole square at every zoom, also at the battle's 0.5 on a 100 % display.
    #[test]
    fn the_hp_label_keeps_even_pixels() {
        for (k, cell) in [(0.5, 1), (0.75, 2), (1.0, 3), (1.5, 4), (2.0, 6)] {
            let mut canvas = Canvas::new(80, 60, 0xFF00_0000);
            hp_label(&mut canvas, (2.0, 2.0), k);
            let inked: Vec<usize> = (0..canvas.pixels.len())
                .filter(|&i| canvas.pixels[i] == 0xFFFF_D633)
                .collect();
            assert_eq!(inked.len(), 23 * cell * cell, "{k}");
            assert!(
                canvas
                    .pixels
                    .iter()
                    .all(|p| *p == 0xFFFF_D633 || *p == 0xFF00_0000),
                "{k}"
            );
        }
    }

    #[test]
    fn health_keeps_a_pixel_until_zero() {
        assert_eq!(health_pixels(1, 200), 1);
        assert_eq!(health_pixels(0, 20), 0);
        assert_eq!(health_pixels(20, 20), 48);
        assert_eq!(health_pixels(13, 20), 31);
    }

    /// `LocalTrainerVictoryPresentation`: a winner slides 336 → 224 over 23 VBlanks with both sides and the
    /// line hidden; a defeated trainer keeps the living side; field dialogue stands at the leader's spot.
    #[test]
    fn the_trainer_stage_follows_the_victory_presentation() {
        use crate::battle::TrainerAppearance::*;
        let (start, blank) = trainer_stage(WonBattle, (20, 20), 0);
        assert_eq!(start.leader, Some((0, 336.0, 50.0)));
        assert!(blank, "no line while sliding");
        assert_eq!((start.player_opacity, start.opponent_opacity), (0.0, 0.0));
        assert_eq!((start.player_hud_x, start.opponent_hud_x), (256.0, -256.0));
        assert_eq!(
            trainer_stage(WonBattle, (20, 20), 10).0.leader,
            Some((0, 286.0, 50.0))
        );
        let (end, blank) = trainer_stage(WonBattle, (20, 20), 23);
        assert_eq!((end.leader, blank), (Some((0, 224.0, 50.0)), false));
        assert_eq!(
            trainer_stage(WonStanding, (20, 20), 0),
            (end, false),
            "stays"
        );
        let (entering, blank) = trainer_stage(Entering, (12, 0), 5);
        assert_eq!(entering.leader, Some((0, 311.0, 50.0)));
        assert!(blank);
        assert_eq!(
            (entering.player_opacity, entering.player_hud_x),
            (1.0, 0.0),
            "the winner stays"
        );
        assert_eq!(
            (entering.opponent_opacity, entering.opponent_hud_x),
            (0.0, -256.0)
        );
        let (standing, blank) = trainer_stage(Standing, (12, 0), 0);
        assert_eq!((standing.leader, blank), (Some((0, 224.0, 50.0)), false));
        let (field, blank) = trainer_stage(FieldDialogue, (20, 20), 0);
        assert_eq!((field.leader, blank), (Some((0, 192.0, 50.0)), false));
        assert_eq!((field.player_opacity, field.opponent_hud_x), (0.0, -256.0));
        let at = |tick| trainer_stage(Leaving, (20, 20), tick);
        assert_eq!(at(0).0.leader, Some((0, 224.0, 50.0)));
        assert_eq!(at(14).0.leader, Some((0, 294.0, 50.0)));
        assert_eq!(at(TRAINER_EXIT_FRAMES).0.leader, None);
        assert!(!at(0).1, "the line stays while the trainer leaves");
        assert!(trainer_slides(Entering) && trainer_slides(WonBattle));
        assert!(
            !trainer_slides(Standing)
                && !trainer_slides(WonStanding)
                && !trainer_slides(FieldDialogue)
        );
    }

    /// The staged trainer draws its front cell through the battle start's leader drawing.
    #[test]
    fn the_staged_trainer_draws_its_front_cell() {
        use crate::battle::TrainerAppearance::WonBattle;
        let red = Image {
            width: 8,
            height: 8,
            pixels: vec![0xFFFF_0000; 64],
        };
        let art = |name: &str| (name == "HGSSGymLeaderArtwork/x.png").then_some(&red);
        let cells = [entrance::Cell {
            image: "x".into(),
            origin_x: -4.0,
            origin_y: -4.0,
            width: 8.0,
            height: 8.0,
        }];
        let frames =
            [0, TRAINER_SLIDE_FRAMES].map(|tick| trainer_stage(WonBattle, (20, 20), tick).0);
        let draw = |frame| {
            let intro = Intro {
                frame,
                art: &art,
                female: false,
                leader: &cells,
                gauge: &[],
                ball: "pokeBall",
                sparkle: None,
            };
            let mut canvas = Canvas::new(512, 384, 0);
            intro.trainers(&mut canvas, 1.0);
            canvas
        };
        // (224 − 4) × 2 = 440, (50 − 4) × 2 = 92, 16 points square.
        let settled = draw(&frames[1]);
        assert_eq!(settled.pixels[100 * 512 + 448] & 0xFF_FFFF, 0xFF_0000);
        assert_eq!(settled.pixels[100 * 512 + 420] & 0xFF_FFFF, 0);
        assert!(
            draw(&frames[0]).pixels.iter().all(|p| p & 0xFF_FFFF == 0),
            "off the right edge before it slides"
        );
    }

    #[test]
    fn the_hud_clip_keeps_a_band_inside_the_panel() {
        let p = panel((0.0, 0.0), 64.0, 4.0, false);
        let band = clip_rows(&p, 4.0, 14.0);
        assert!(band.iter().all(|&(_, y)| (4.0..=14.0).contains(&y)));
        assert!(band.len() >= 4);
    }

    /// `genderMarkKeepsTheTwoDigitGapFromAThreeDigitLevel`: Lv.100 keeps the two-digit gap from the gender mark.
    #[test]
    fn gender_mark_keeps_the_two_digit_gap_from_a_three_digit_level() {
        let width = |digits: f64| (32.0 + 16.0 * digits) * 1.125;
        let gap = |digits: f64| level_slot(width(digits)) - width(digits);
        assert_eq!(level_slot(width(2.0)), 76.0, "the original slot");
        assert_eq!(gap(2.0), 4.0);
        assert_eq!(gap(3.0), gap(2.0));
        assert_eq!(
            level_slot(width(1.0)),
            76.0,
            "a one-digit level keeps the slot"
        );
    }
}
