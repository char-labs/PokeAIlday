//! macOS `DesktopPetLayout`, `PetSurfaceMetrics`, `PetNameplate` placement, `HGSSFieldExclamation.origin`,
//! `HGSSBattleSpriteStore`'s column profile and `PetJump`: where the desktop pet's sprite, nameplate and alerts
//! sit on its surface, in macOS pet points before the user's zoom. `y` grows downwards.

/// `PetSurfaceMetrics.spriteCanvas`.
const SPRITE_CANVAS: (f64, f64) = (120.0, 112.0);
/// `PetSurfaceMetrics.alertHeadroom`.
pub const ALERT_HEADROOM: f64 = 12.0;
/// `DesktopPetLayout.tilt`, degrees.
pub const TILT: f64 = 4.0;
/// `HGSSFieldExclamation.side`, `inset`, `margin` and `gap`.
pub const EXCLAMATION_SIDE: f64 = 24.0;
const INSET_TOP: f64 = 1.0;
const INSET_TRAILING: f64 = 10.0;
const MARGIN: f64 = 1.5;
const GAP: f64 = 15.0;
/// `HGSSStatusBadge.size`.
pub const BADGE: (f64, f64) = (48.0, 20.0);
const MINIMUM_FAINT_SCALE: f64 = 0.35;
/// `DesktopPetLayout.evolutionBubbleHeight`.
const EVOLUTION_BUBBLE_HEIGHT: f64 = 25.0;
/// `PetNameplate.nameHeight`, `barHeight`, `footGap`, `bottomMargin`.
const NAME_HEIGHT: f64 = 12.0;
const BAR_HEIGHT: f64 = 4.0;
const FOOT_GAP: f64 = 4.0;
const BOTTOM_MARGIN: f64 = 2.0;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

pub const fn pt(x: f64, y: f64) -> Point {
    Point { x, y }
}

/// `PetSurfaceMetrics.canvas(mini:)`.
pub fn canvas(mini: bool) -> (f64, f64) {
    if mini {
        (SPRITE_CANVAS.0 / 2.0, SPRITE_CANVAS.1 / 2.0)
    } else {
        SPRITE_CANVAS
    }
}

/// `petArtwork`'s design size: points per art pixel once the sprite is fitted into the sprite canvas and shrunk by
/// `EvolutionSpriteSizing` (`chain`: the species' and its level evolutions' width, height and opaque pixels).
pub fn design(image: (f64, f64), chain: &[(f64, f64, f64)]) -> f64 {
    if image.0 <= 0.0 || image.1 <= 0.0 {
        return 1.0;
    }
    (SPRITE_CANVAS.0 / image.0).min(SPRITE_CANVAS.1 / image.1)
        * crate::sprite::evolution_scale(chain, SPRITE_CANVAS)
}

/// `PetPixelGrid.pixels`: screen pixels per art pixel at `ppp` screen pixels per point (DPI and the pet's scale),
/// whole and at least one, so a 96 DPI display draws even pixels too (macOS `3ab7c3b2`).
pub fn art_pixels(design: f64, ppp: f64) -> f64 {
    (design * ppp).round().max(1.0)
}

/// The pet scale's range and step (`PetDisplayPreferences.petScaleRange`, `petScaleStep`).
pub const SCALE_RANGE: std::ops::RangeInclusive<f64> = 0.5..=3.0;
pub const SCALE_STEP: f64 = 0.25;

/// `PetPixelGrid.spriteUnit`: screen pixels per art pixel at pet `scale` on `screen` pixels per point (the DPI).
/// Like `art_pixels` it lands on whole pixels, unless a neighbouring 25% step would draw the same size and sits
/// nearer that whole pixel: then it draws its exact size, so every step looks different (macOS 2026-12-20: 75%
/// went straight to 50% because it drew 100%'s picture).
pub fn sprite_pixels(design: f64, scale: f64, screen: f64) -> f64 {
    let exact = |scale: f64| design * scale * screen;
    let whole = art_pixels(design, scale * screen);
    let taken = [scale - SCALE_STEP, scale + SCALE_STEP]
        .iter()
        .any(|&next| {
            SCALE_RANGE.contains(&next)
                && art_pixels(design, next * screen) == whole
                && (exact(next) - whole).abs() < (exact(scale) - whole).abs()
        });
    if taken { exact(scale) } else { whole }
}

/// `PetSurfaceMetrics.size(hasPokemon: true, mini:)`.
pub fn surface(mini: bool) -> (f64, f64) {
    if mini {
        (84.0, 108.0)
    } else {
        (144.0, 144.0 + ALERT_HEADROOM)
    }
}

/// `PetNameplate.height(showsName:showsExperience:)`.
pub fn nameplate_height(name: bool, experience: bool) -> f64 {
    let mut h = 0.0;
    if name {
        h += NAME_HEIGHT;
    }
    if experience {
        h += BAR_HEIGHT;
    }
    if name && experience {
        h += 1.0;
    }
    h
}

/// `DesktopPetLayout`.
#[derive(Clone, Copy, Debug)]
pub struct Layout {
    pub mini: bool,
    /// The picture's size in image points (pixels for these PNGs).
    pub image: (f64, f64),
    /// `imageScale`: the scale after `scaledToFit` into the canvas.
    pub image_scale: f64,
    pub foot_row: f64,
    pub nameplate_height: f64,
    /// Surface points the sprite moves right so its body, not its trimmed frame, is centred
    /// (`docs/specs/2026-12-15-pet-horizontal-centring.md`).
    pub shift: f64,
    /// The shown picture's body centre in image points, already mirrored; the fainted plate sits over it.
    pub body_x: Option<f64>,
    /// Surface points that move the picture's top edge onto a screen pixel (`pixelNudgeY`); the plate stays put.
    pub nudge_y: f64,
}

impl Layout {
    pub fn bounce(&self) -> f64 {
        if self.mini { 3.0 } else { 6.0 }
    }

    pub fn canvas(&self) -> (f64, f64) {
        canvas(self.mini)
    }

    /// `PetSurfaceMetrics.size`, grown only when art on whole pixels (with its plate) would be cut
    /// (Windows only, user decision 2026-12-23).
    pub fn surface(&self) -> (f64, f64) {
        let (base, fit) = (surface(self.mini), self.fit());
        let under = if self.nameplate_height > 0.0 {
            FOOT_GAP + self.nameplate_height + BOTTOM_MARGIN
        } else {
            2.0 * self.sprite_drop()
        };
        (
            base.0.max(self.image.0 * fit),
            base.1.max(self.image.1 * fit + under),
        )
    }

    fn sprite_drop(&self) -> f64 {
        if self.mini {
            6.0
        } else {
            8.0 + ALERT_HEADROOM / 2.0
        }
    }

    /// `scaledToFit` into the canvas.
    fn fit_only(&self) -> f64 {
        let (cw, ch) = self.canvas();
        if self.image.0 <= 0.0 || self.image.1 <= 0.0 {
            return 0.0;
        }
        (cw / self.image.0).min(ch / self.image.1)
    }

    /// Points per image point.
    pub fn fit(&self) -> f64 {
        self.fit_only() * self.image_scale
    }

    /// `PetNameplate.footY` then `placement`: the sprite's lift and the plate's top.
    pub fn nameplate(&self) -> (f64, f64) {
        let (_, ch) = self.canvas();
        let (_, sh) = self.surface();
        let foot = if self.fit_only() <= 0.0 {
            sh / 2.0 + ch / 2.0 + self.sprite_drop()
        } else {
            let fit = self.fit_only();
            let image_top = (ch - self.image.1 * fit) / 2.0;
            let centre = ch / 2.0;
            let foot = centre + (image_top + self.foot_row * fit - centre) * self.image_scale;
            (sh - ch) / 2.0 + self.sprite_drop() + foot
        };
        if self.nameplate_height <= 0.0 {
            return (0.0, sh);
        }
        let top = foot + FOOT_GAP;
        let overflow = (top + self.nameplate_height - (sh - BOTTOM_MARGIN)).max(0.0);
        (overflow, top - overflow)
    }

    pub fn sprite_offset(&self) -> f64 {
        self.sprite_drop() - self.nameplate().0 + self.nudge_y
    }

    fn sprite_centre_y(&self) -> f64 {
        self.surface().1 / 2.0 + self.sprite_offset()
    }

    /// An image point on the surface while standing still.
    pub fn on_surface(&self, p: Point) -> Point {
        let fit = self.fit();
        pt(
            self.surface().0 / 2.0 + self.shift + (p.x - self.image.0 / 2.0) * fit,
            self.sprite_centre_y() + (p.y - self.image.1 / 2.0) * fit,
        )
    }

    /// `footAnchor` in surface points: the squash keeps the feet on the ground.
    pub fn feet(&self) -> Point {
        self.on_surface(pt(self.image.0 / 2.0, self.foot_row))
    }

    /// `encounterOrigin`.
    pub fn encounter_origin(&self, tops: &[Point], body: &[Point]) -> Point {
        let pixel = if tops.len() > 1 {
            tops[1].x - tops[0].x
        } else {
            1.0
        };
        let gap = if self.mini { 9.0 } else { GAP };
        let place = |c: &[Point]| c.iter().map(|&p| self.on_surface(p)).collect::<Vec<_>>();
        exclamation_origin(
            &place(tops),
            &place(body),
            pixel.max(1.0) * self.fit(),
            self.surface().0,
            gap,
        )
    }

    /// `faintBadge`: its centre and scale. Centred on the body (`body_x`, else the visible sprite), in line with
    /// the nameplate however long the tail.
    pub fn faint_badge(&self, tops: &[Point]) -> Option<(Point, f64)> {
        let (first, last) = (tops.first()?, tops.last()?);
        let top = tops.iter().map(|p| p.y).fold(f64::INFINITY, f64::min);
        let fit = self.fit();
        if fit <= 0.0 {
            return None;
        }
        let left = self.on_surface(*first).x;
        let right = left + (last.x - first.x + 1.0) * fit;
        let head = self.on_surface(pt(0.0, top)).y;
        let scale = ((right - left) * 0.6 / BADGE.0).clamp(MINIMUM_FAINT_SCALE, 1.0);
        let height = BADGE.1 * scale;
        let x = self.body_x.map_or((left + right) / 2.0, |body| {
            self.on_surface(pt(body, 0.0)).x
        });
        Some((pt(x, (head - 4.0 - height / 2.0).max(height / 2.0)), scale))
    }

    pub fn evolution_alert_scale(&self) -> f64 {
        if self.mini { 0.7 } else { 1.0 }
    }

    /// `evolutionAnchor`: the bubble's right edge and top.
    pub fn evolution_anchor(&self, tops: &[Point]) -> Point {
        let pixels: Vec<Point> = tops.iter().map(|&p| self.on_surface(p)).collect();
        let (sw, _) = self.surface();
        let (cw, ch) = self.canvas();
        let head = pixels
            .iter()
            .map(|p| p.y)
            .reduce(f64::min)
            .unwrap_or(self.sprite_centre_y() - ch / 2.0);
        let right = pixels.last().map_or((sw + cw) / 2.0, |p| p.x);
        let gap = if self.mini { 9.0 } else { GAP };
        let scale = self.evolution_alert_scale();
        pt(
            (sw - 6.0).min((64.0 * scale).max(right + 12.0 * scale)),
            (head - gap - EVOLUTION_BUBBLE_HEIGHT * scale)
                .floor()
                .max(6.0),
        )
    }
}

/// `HGSSFieldExclamation.origin`: the frame's top-left, anchored to the upper contour of the body.
pub fn exclamation_origin(
    silhouette: &[Point],
    body: &[Point],
    column_width: f64,
    surface_width: f64,
    gap: f64,
) -> Point {
    let side = EXCLAMATION_SIDE;
    let right_limit = (surface_width - INSET_TRAILING - side).max(0.0);
    let anchor = if body.is_empty() { silhouette } else { body };
    let Some(top) = anchor.iter().map(|p| p.y).reduce(f64::min) else {
        return pt(right_limit, INSET_TOP);
    };
    let Some(upper_right) = anchor
        .iter()
        .filter(|p| p.y <= top + side / 3.0)
        .map(|p| p.x)
        .reduce(f64::max)
    else {
        return pt(right_limit, INSET_TOP);
    };
    let x = (upper_right + column_width - side / 2.0)
        .max(0.0)
        .min(right_limit);
    let under = silhouette
        .iter()
        .filter(|p| p.x + column_width > x + MARGIN && p.x < x + side - MARGIN)
        .map(|p| p.y)
        .reduce(f64::min)
        .unwrap_or(top);
    let y = (top.min(under) - gap - (side - MARGIN)).floor();
    pt(x, y.max(INSET_TOP))
}

/// `HGSSBattleSpriteStore.columnTops` and `encounterBodyColumns` for an image of `width` × `height` whose alpha
/// is `alpha(x, y)` (0…1): each visible column's left edge and top row, and the denser middle half of them.
pub fn column_profile(
    width: u32,
    height: u32,
    alpha: impl Fn(u32, u32) -> f64,
) -> (Vec<Point>, Vec<Point>) {
    let mut columns = Vec::new();
    for x in 0..width {
        let mut top = None;
        let mut coverage = 0usize;
        for y in 0..height {
            if alpha(x, y) > 0.1 {
                top.get_or_insert(y);
                coverage += 1;
            }
        }
        if let Some(top) = top {
            columns.push((pt(f64::from(x), f64::from(top)), coverage));
        }
    }
    let peak = columns.iter().map(|c| c.1).max().unwrap_or(0);
    let total: usize = columns.iter().map(|c| c.1).sum();
    let mut covered = 0;
    let body = columns
        .iter()
        .filter(|c| {
            let before = covered;
            covered += c.1;
            covered * 4 >= total && before * 4 <= 3 * total && c.1 * 5 >= peak * 2
        })
        .map(|c| c.0)
        .collect();
    (columns.into_iter().map(|c| c.0).collect(), body)
}

/// `DesktopPetLayout.mirrorColumns`.
pub fn mirror_columns(columns: &[Point], image_width: f64) -> Vec<Point> {
    columns
        .iter()
        .rev()
        .map(|p| pt(image_width - 1.0 - p.x, p.y))
        .collect()
}

/// `PetJump.scale(at:)`: width and height scale `t` seconds into a jump.
pub fn jump_scale(t: f64, crouch: f64, air: f64) -> (f64, f64) {
    let keys = [
        (0.0, 1.0),
        (crouch, 0.82),
        (crouch + 0.07, 1.12),
        (crouch + air * 0.5, 1.0),
        (crouch + air, 1.03),
        (crouch + air + 0.06, 0.86),
        (crouch + air + 0.18, 1.0),
    ];
    if t <= 0.0 {
        return (1.0, 1.0);
    }
    let Some(next) = keys.iter().position(|k| k.0 >= t).filter(|&n| n > 0) else {
        return (1.0, 1.0);
    };
    let (a, b) = (keys[next - 1], keys[next]);
    let v = (t - a.0) / (b.0 - a.0);
    let height = a.1 + (b.1 - a.1) * v * v * (3.0 - 2.0 * v);
    (1.0 / height.sqrt(), height)
}

/// The dance (`desktopPetSprite`): 0…1 of the bounce `t` seconds in, one rise every 0.36 s.
pub fn dance_bounce(t: f64) -> f64 {
    let phase = t.rem_euclid(0.36) / 0.36;
    (1.0 - (phase * 2.0 * std::f64::consts::PI).cos()) / 2.0
}

#[cfg(test)]
mod tests {
    /// The sprite is sized as on macOS and stays inside its surface at every DPI and pet scale: a fixed two points
    /// per art pixel made Charmeleon 160 points wide on a 144-point surface and cut its tail and feet.
    #[test]
    fn the_sprite_fits_its_surface() {
        let sprite = (80.0, 80.0, 2400.0);
        let charmeleon = super::design((80.0, 80.0), &[sprite, sprite]);
        assert!(charmeleon < 1.2, "{charmeleon}");
        for dpi in [96.0, 120.0, 144.0, 168.0, 192.0, 288.0] {
            for quarters in 2..=12 {
                let ppp = dpi / 96.0 * f64::from(quarters) / 4.0;
                let layout = Layout {
                    mini: false,
                    image: (80.0, 80.0),
                    image_scale: super::art_pixels(charmeleon, ppp) / ppp / (112.0 / 80.0),
                    foot_row: 80.0,
                    nameplate_height: super::nameplate_height(true, true),
                    shift: 0.0,
                    body_x: None,
                    nudge_y: 0.0,
                };
                let (w, h) = layout.surface();
                let (a, b) = (
                    layout.on_surface(pt(0.0, 0.0)),
                    layout.on_surface(pt(80.0, 80.0)),
                );
                assert!(
                    a.x >= 0.0 && a.y >= 0.0 && b.x <= w && b.y <= h,
                    "{dpi} {quarters}: {a:?} {b:?} in {w} x {h}"
                );
            }
        }
        // 50% at 96 DPI: 80 px of art on what was a 72 px surface.
        assert_eq!(super::art_pixels(charmeleon, 0.5), 1.0);
    }

    use super::*;

    /// `HGSSFieldExclamationTests.followsTheSpriteSilhouetteAndStaysInTheTopTrailingInset`.
    #[test]
    fn the_alert_follows_the_silhouette_inside_the_inset() {
        let side = EXCLAMATION_SIDE;
        assert_eq!(
            exclamation_origin(&[], &[], 1.0, 144.0, GAP),
            pt(144.0 - 10.0 - side, 1.0)
        );
        let small: Vec<Point> = (60..100).map(|x| pt(f64::from(x), 90.0)).collect();
        assert_eq!(
            exclamation_origin(&small, &[], 1.0, 144.0, GAP),
            pt(100.0 - side / 2.0, 90.0 - 15.0 - 23.0)
        );
        let big: Vec<Point> = (10..140).map(|x| pt(f64::from(x), 20.0)).collect();
        assert_eq!(
            exclamation_origin(&big, &[], 1.0, 144.0, GAP),
            pt(144.0 - 10.0 - side, 1.0)
        );
    }

    /// `longLowTailDoesNotMoveTheAlertAwayFromTheUpperSilhouette`.
    #[test]
    fn a_long_low_tail_does_not_move_the_alert() {
        let upper: Vec<Point> = (36..58).map(|x| pt(f64::from(x), 60.0)).collect();
        let tail: Vec<Point> = (80..120).map(|x| pt(f64::from(x), 93.0)).collect();
        for (scale, width) in [(1.0, 144.0), (0.5, 84.0)] {
            let s = |c: &[Point]| {
                c.iter()
                    .map(|p| pt(p.x * scale, p.y * scale))
                    .collect::<Vec<_>>()
            };
            let upper = s(&upper);
            let full = [upper.clone(), s(&tail)].concat();
            let origin = exclamation_origin(&full, &[], scale, width, 9.0);
            assert_eq!(origin, exclamation_origin(&upper, &[], scale, width, 9.0));
            assert_eq!(origin.x + EXCLAMATION_SIDE / 2.0, 58.0 * scale);
        }
    }

    /// `highThinTailDoesNotOverrideTheBodyAnchor`.
    #[test]
    fn a_high_thin_tail_does_not_override_the_body() {
        let filled = |x: u32, y: u32| {
            // CGContext's y grows upwards: (12, 5, 13, 23) and (38, 38, 6, 3) from the bottom of 48.
            let y = 47 - y;
            let a = (12..25).contains(&x) && (5..28).contains(&y);
            let b = (38..44).contains(&x) && (38..41).contains(&y);
            if a || b { 1.0 } else { 0.0 }
        };
        let (columns, body) = column_profile(48, 48, filled);
        assert!(columns.iter().any(|p| p.x >= 38.0));
        assert!(body.iter().all(|p| (12.0..25.0).contains(&p.x)));
        let origin = exclamation_origin(&columns, &body, 1.0, 84.0, GAP);
        assert!((19.0..=25.0).contains(&(origin.x + EXCLAMATION_SIDE / 2.0)));
    }

    /// `PetDisplayPreferencesTests.mirroringMovesTheVisibleColumnsWithTheSprite`.
    #[test]
    fn mirroring_moves_the_columns() {
        let columns = [pt(3.0, 4.0), pt(5.0, 2.0)];
        let mirrored = mirror_columns(&columns, 12.0);
        assert_eq!(mirrored, vec![pt(6.0, 2.0), pt(8.0, 4.0)]);
        assert_eq!(mirror_columns(&mirrored, 12.0), columns.to_vec());
    }

    #[test]
    fn the_jump_crouches_stretches_and_lands() {
        assert_eq!(jump_scale(0.0, 0.08, 0.4), (1.0, 1.0));
        assert!((jump_scale(0.08, 0.08, 0.4).1 - 0.82).abs() < 1e-9);
        let (w, h) = jump_scale(0.15, 0.08, 0.4);
        assert!((h - 1.12).abs() < 1e-9 && (w * w * h - 1.0).abs() < 1e-9);
        assert_eq!(jump_scale(1.0, 0.08, 0.4), (1.0, 1.0));
    }

    /// `everyPetScaleStepDrawsItsOwnSize`: every 25% step draws a larger sprite than the one before, and the
    /// default size stays on whole screen pixels.
    #[test]
    fn every_pet_scale_step_draws_its_own_size() {
        for design in [1.0, 1.2, 1.5] {
            for screen in [1.0, 1.25, 1.5, 2.0] {
                let drawn: Vec<f64> = (2..=12)
                    .map(|q| sprite_pixels(design, f64::from(q) / 4.0, screen))
                    .collect();
                assert!(
                    drawn.windows(2).all(|w| w[0] < w[1]),
                    "{design} {screen} {drawn:?}"
                );
            }
        }
        assert_eq!(sprite_pixels(1.0, 1.0, 2.0), 2.0);
        assert_eq!(sprite_pixels(1.0, 0.75, 2.0), 1.5);
    }

    #[test]
    fn the_dance_rises_once_every_0_36_s() {
        assert_eq!(dance_bounce(0.0), 0.0);
        assert!((dance_bounce(0.18) - 1.0).abs() < 1e-9);
        assert!(dance_bounce(0.36) < 1e-9);
    }

    #[test]
    fn the_plate_sits_under_the_feet_and_lifts_at_the_edge() {
        for mini in [false, true] {
            let bare = Layout {
                mini,
                image: (32.0, 32.0),
                image_scale: 0.75,
                foot_row: 28.0,
                nameplate_height: 0.0,
                shift: 0.0,
                body_x: None,
                nudge_y: 0.0,
            };
            assert_eq!(bare.nameplate(), (0.0, bare.surface().1));
            let named = Layout {
                nameplate_height: 15.0,
                ..bare
            };
            let (lift, top) = named.nameplate();
            assert!(lift >= 0.0);
            assert!(top + 15.0 <= named.surface().1 - BOTTOM_MARGIN + 1e-9);
        }
    }

    /// The fainted plate follows the body, not the middle of body and tail, so it lines up with the body and
    /// nameplate; where the shift is clamped it stays over the body
    /// (`docs/specs/2026-12-15-pet-horizontal-centring.md`).
    #[test]
    fn the_fainted_plate_sits_over_the_body() {
        // Body over columns 4..=11, a tail out to column 29: the frame's middle is far right of the body.
        let tops: Vec<Point> = (4..=29)
            .map(|x| pt(f64::from(x), if x < 12 { 6.0 } else { 20.0 }))
            .collect();
        for (mini, width, shift) in [(false, 32.0, 9.0), (false, 120.0, 12.0), (true, 32.0, 4.5)] {
            let layout = Layout {
                mini,
                image: (width, 32.0),
                image_scale: 0.75,
                foot_row: 28.0,
                nameplate_height: 15.0,
                shift,
                body_x: Some(8.0),
                nudge_y: 0.0,
            };
            let body = layout.on_surface(pt(8.0, 0.0)).x;
            let (centre, _) = layout.faint_badge(&tops).expect("a plate");
            assert!(
                (centre.x - body).abs() < 1e-9,
                "mini {mini}, width {width}: {} vs body {body}",
                centre.x
            );
        }
    }
}
