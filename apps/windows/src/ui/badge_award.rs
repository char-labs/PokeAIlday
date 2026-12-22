//! macOS `HGSSBadgeAwardScreen`: shown once after a gym victory. The badge drops onto the velvet upper screen with a
//! flash, rays and glints that blink every 2 seconds; the lower screen offers 관장 선택 or 메뉴.

use std::rc::Rc;

use super::battle::{Commands, Mode};
use super::field::dialogue_panel;
use super::hgss::{self, Rect};
use super::keys::Key;
use super::text::Fonts;
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

/// `HGSS.badgeCase`.
const CASE: u32 = 0x212B54;
/// `HGSS.ballGold`.
const BALL_GOLD: u32 = 0xF2BF2E;

pub const DROP_START: u32 = 6;
pub const LANDING: u32 = 24;
/// Reduce motion shows this frame.
pub const SETTLED: u32 = 150;
/// Scale keyframes every 3 frames: grow past full size, then settle.
const DROP: [f64; 8] = [0.2, 0.4, 0.6, 0.8, 1.0, 1.15, 1.1, 1.0];
const GLINTS: [(f64, f64, f64, u32); 3] = [
    (-50.0, -46.0, 32.0, 34),
    (58.0, -22.0, 24.0, 52),
    (-20.0, 58.0, 28.0, 70),
];

pub fn scale(tick: u32) -> f64 {
    if tick < DROP_START {
        return DROP[0];
    }
    DROP[(((tick - DROP_START) / 3) as usize).min(DROP.len() - 1)]
}

/// One white flash as the badge lands.
pub fn flash(tick: u32) -> f64 {
    if !(LANDING..LANDING + 8).contains(&tick) {
        return 0.0;
    }
    [0.7, 0.7, 0.45, 0.45, 0.2, 0.2, 0.1, 0.1][(tick - LANDING) as usize]
}

pub fn rays_opacity(tick: u32) -> f64 {
    if tick < LANDING { 0.0 } else { 0.12 }
}

/// Each glint blinks in 4 steps, then repeats every 2 seconds like a polished badge catching the light.
pub fn glint_opacity(tick: u32, delay: u32) -> f64 {
    if tick < delay {
        return 0.0;
    }
    let phase = (tick - delay) % 120;
    if phase >= 16 {
        return 0.0;
    }
    [1.0, 0.6, 1.0, 0.3][(phase / 4) as usize]
}

/// Whether the picture changes between `tick` and the next frame: the timer runs only for these.
pub fn moving(tick: u32) -> bool {
    tick < LANDING + 8
        || GLINTS
            .iter()
            .any(|g| tick + 1 >= g.3 && (tick + 1 - g.3) % 120 <= 16)
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Gyms,
    Menu,
}

/// `AwardedBadge`: a first-win badge from either region.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Badge {
    Kanto(crate::battle::gym::GymBadge),
    Johto(crate::battle::johto::JohtoGymBadge),
}

impl Badge {
    pub fn from_raw(raw: &str) -> Option<Badge> {
        use crate::battle::{gym::GymBadge, johto::JohtoGymBadge};
        GymBadge::ALL
            .into_iter()
            .find(|b| b.raw() == raw)
            .map(Badge::Kanto)
            .or_else(|| JohtoGymBadge::from_raw(raw).map(Badge::Johto))
    }

    pub fn raw(self) -> &'static str {
        match self {
            Badge::Kanto(b) => b.raw(),
            Badge::Johto(b) => b.raw(),
        }
    }
}

pub struct BadgeAward {
    message: String,
    image: Option<Rc<Image>>,
    pub cursor: usize,
    pub party: usize,
}

impl BadgeAward {
    pub fn new(
        badge: Badge,
        earned: usize,
        party: usize,
        image: Option<Rc<Image>>,
        l: Language,
    ) -> BadgeAward {
        let (leader, name, progress) = match badge {
            Badge::Kanto(b) => (b.leader_name(l), b.badge_name(l), "관동 배지 {count}/8"),
            Badge::Johto(b) => (b.leader_name(l), b.badge_name(l), "성도 배지 {count}/8"),
        };
        let message = l.t(
            "{leaderName}에게서 {badge|을/를} 받았다!",
            &[("leaderName", &leader), ("badge", &name)],
        ) + "\n"
            + &l.t(progress, &[("count", &earned.to_string())]);
        BadgeAward {
            message,
            image,
            cursor: 0,
            party,
        }
    }

    pub fn draw_upper(&self, canvas: &mut Canvas, fonts: &Fonts, tick: u32, k: f64) {
        hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), CASE, 1.0, k);
        // Twelve white rays from the badge, turned one notch every 8 frames.
        let rays = rays_opacity(tick);
        if rays > 0.0 {
            let (cx, cy, r) = (256.0, 144.0, 512.0);
            let offset = f64::from((tick / 8) % 4) * (std::f64::consts::PI / 24.0);
            for i in 0..12 {
                let a = f64::from(i) * std::f64::consts::PI / 6.0 + offset;
                let path = vec![
                    (cx, cy),
                    (cx + r * (a - 0.12).cos(), cy + r * (a - 0.12).sin()),
                    (cx + r * (a + 0.12).cos(), cy + r * (a + 0.12).sin()),
                ];
                // The dialogue box covers what reaches below 288.
                hgss::fill_path(canvas, path, 0xFFFFFF, rays, k);
            }
        }
        if tick >= DROP_START
            && let Some(image) = &self.image
        {
            let side = 144.0 * scale(tick);
            canvas.draw_picture(
                image,
                ((256.0 - side / 2.0) * k, (144.0 - side / 2.0) * k),
                (side * k, side * k),
                1.0,
            );
        }
        for (x, y, size, delay) in GLINTS {
            let opacity = glint_opacity(tick, delay);
            if opacity > 0.0 {
                let (gx, gy, arm) = (256.0 + x, 144.0 + y, (size / 4.0).round());
                let rect = |w: f64, h: f64| Rect::new(gx - w / 2.0, gy - h / 2.0, w, h);
                hgss::fill_rect(canvas, rect(arm, size), 0xFFFFFF, opacity, k);
                hgss::fill_rect(canvas, rect(size, arm), 0xFFFFFF, opacity, k);
                hgss::fill_rect(canvas, rect(arm, arm), BALL_GOLD, opacity, k);
            }
        }
        let flash = flash(tick);
        if flash > 0.0 {
            hgss::fill_rect(
                canvas,
                Rect::new(0.0, 0.0, 512.0, 288.0),
                0xFFFFFF,
                flash,
                k,
            );
        }
        dialogue_panel(canvas, fonts, &self.message, 288.0, 512.0, k);
    }

    /// `HGSSBattleCommandScreen(mode: .badgeAwarded)`.
    pub fn draw_lower(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        backdrop: Option<&Image>,
        l: Language,
        k: f64,
    ) {
        Commands {
            mode: Mode::BadgeAwarded,
            selected: self.cursor,
            party_count: self.party,
            moves: &[],
            can_run: true,
            gym: false,
            backdrop,
        }
        .draw(canvas, fonts, l, k);
    }

    pub fn key(&mut self, key: Key) -> Option<Action> {
        match key {
            Key::Left | Key::Up => self.cursor = 0,
            Key::Right | Key::Down => self.cursor = 1,
            Key::Confirm => {
                return Some(if self.cursor == 0 {
                    Action::Gyms
                } else {
                    Action::Menu
                });
            }
            Key::Cancel | Key::Back => return Some(Action::Menu),
            _ => {}
        }
        None
    }

    /// A click on the lower screen (content points of that screen).
    pub fn click(&mut self, point: (f64, f64)) -> Option<Action> {
        if Rect::new(68.0, 76.0, 376.0, 144.0).contains(point) {
            self.cursor = 0;
            return Some(Action::Gyms);
        }
        if Rect::new(180.0, 270.0, 152.0, 76.0).contains(point) {
            self.cursor = 1;
            return Some(Action::Menu);
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `BadgeAwardTimeline`: the drop grows past full size and settles, one flash on landing, glints every 2 s.
    #[test]
    fn the_award_timeline_matches_macos() {
        assert_eq!(scale(0), 0.2);
        assert_eq!(scale(DROP_START + 15), 1.15);
        assert_eq!(scale(SETTLED), 1.0);
        assert_eq!(flash(LANDING), 0.7);
        assert_eq!(flash(LANDING + 8), 0.0);
        assert_eq!(rays_opacity(LANDING - 1), 0.0);
        assert_eq!(glint_opacity(34, 34), 1.0);
        assert_eq!(glint_opacity(34 + 12, 34), 0.3);
        assert_eq!(glint_opacity(34 + 16, 34), 0.0);
        assert_eq!(glint_opacity(34 + 120, 34), 1.0);
        // The timer sleeps between glints once the badge has landed.
        assert!(moving(0));
        assert!(!moving(100));
        assert!(moving(34 + 119));
    }

    #[test]
    fn keys_pick_the_gyms_or_the_menu() {
        let mut a = BadgeAward::new(
            Badge::Kanto(crate::battle::gym::GymBadge::ALL[0]),
            1,
            2,
            None,
            Language::Korean,
        );
        assert_eq!(a.message, "웅에게서 그레이배지를 받았다!\n관동 배지 1/8");
        let zephyr = Badge::from_raw("zephyr").expect("zephyr");
        let johto = BadgeAward::new(zephyr, 1, 2, None, Language::Korean);
        assert_eq!(johto.message, "비상에게서 윙배지를 받았다!\n성도 배지 1/8");
        assert_eq!(a.key(Key::Confirm), Some(Action::Gyms));
        a.key(Key::Right);
        assert_eq!(a.key(Key::Confirm), Some(Action::Menu));
        assert_eq!(a.key(Key::Cancel), Some(Action::Menu));
    }
}
