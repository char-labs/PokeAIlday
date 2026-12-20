//! macOS `HGSSTrainerCardScreen`: the HGSS Trainer Card (front, back with the flip) or the League Badges case,
//! with the hint and the 배지·이름 바꾸기·돌아가기 buttons under it.

use super::Assets;
use super::hgss::{self, ButtonState, Rect, WHITE};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use std::rc::Rc;

const INK: u32 = 0x484850;
const SHADOW: u32 = 0xD0A096;
/// `flipHalf`: each half of the flip, in seconds.
pub const FLIP_HALF: f64 = 0.14;

/// What the card prints.
pub struct CardData {
    pub id_text: String,
    pub name: String,
    pub male: bool,
    pub money: u32,
    pub dex_count: usize,
    /// Kanto badges earned (in order).
    pub badges: usize,
    /// Johto badges earned once the Johto Gyms are open (after the eighth Kanto badge), else None.
    pub johto: Option<usize>,
    /// The local date the adventure started, as year, month and day.
    pub started: Option<(i32, u32, u32)>,
    /// `linkBattleTotals`: nearby battle wins and losses.
    pub link: (u32, u32),
}

/// `TrainerProfile.idText`: the UUID's first 32 bits as six Crockford-style characters.
pub fn id_text(uuid: &str) -> String {
    const ALPHABET: &[u8] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    let hex: String = uuid
        .chars()
        .filter(char::is_ascii_hexdigit)
        .take(8)
        .collect();
    let bits = u32::from_str_radix(&hex, 16).unwrap_or(0);
    (0..6)
        .map(|i| char::from(ALPHABET[((bits >> (27 - 5 * i)) & 31) as usize]))
        .collect()
}

/// `dateText`: "yyyy. M. d." in Korean, "MMM d, yyyy" in English, dashes before the day exists.
pub fn date_text(date: Option<(i32, u32, u32)>, language: Language) -> String {
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    match (date, language) {
        (None, _) => "--- --, ----".to_owned(),
        (Some((y, m, d)), Language::Korean) => format!("{y}. {m}. {d}."),
        (Some((y, m, d)), Language::English) => {
            format!("{} {d}, {y}", MONTHS[(m.clamp(1, 12) - 1) as usize])
        }
    }
}

/// The proleptic Gregorian date `days` after 1970-01-01 (Howard Hinnant's `civil_from_days`).
pub fn civil(days: i64) -> (i32, u32, u32) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let month = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    let year = (yoe + era * 400 + i64::from(month <= 2)) as i32;
    (year, month, day)
}

/// What a key or click asks the panel to do.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Close,
    Edit,
    /// Start turning the card over.
    Flip,
}

pub struct TrainerCard {
    /// 0 the card, 1 배지/카드, 2 이름 바꾸기, 3 돌아가기.
    pub cursor: usize,
    pub shows_back: bool,
    pub shows_badges: bool,
    art: Vec<(&'static str, Option<Rc<Image>>)>,
    /// `gym-badge-<id>` in `GymBadge` order.
    badges: Vec<Option<Rc<Image>>>,
    /// The same in `JohtoGymBadge` order.
    johto: Vec<Option<Rc<Image>>>,
}

fn johto_ids() -> impl Iterator<Item = &'static str> {
    crate::battle::johto::JohtoGymBadge::ALL
        .into_iter()
        .map(|b| b.raw())
}

const ART: [&str; 6] = [
    "lower-background",
    "card-front-0",
    "card-back-0",
    "card-trainer-male",
    "card-trainer-female",
    "badge-case-johto-kanto",
];

/// The pictures the card reads, for a worker to read ahead.
pub fn files() -> Vec<String> {
    ART.iter()
        .map(|n| art_file(n))
        .chain(super::badges::IDS.iter().map(|id| badge_file(id)))
        .chain(johto_ids().map(badge_file))
        .collect()
}

fn badge_file(id: &str) -> String {
    format!("MenuUIIcons/gym-badge-{id}.png")
}

fn art_file(name: &str) -> String {
    format!("HGSSTrainerCardArtwork/{name}.png")
}

/// The buttons under the card, right-aligned in the 496-point strip at (8, 340).
fn buttons(fonts: &Fonts, language: Language, shows_badges: bool) -> [(String, Rect); 3] {
    let titles = [
        language.s(if shows_badges { "카드" } else { "배지" }),
        language.t("이름 바꾸기", &[]),
        language.s("돌아가기"),
    ];
    let mut right = 504.0;
    let mut rects = [Rect::new(0.0, 0.0, 0.0, 0.0); 3];
    for i in (0..3).rev() {
        let w = hgss::button_width(fonts, &titles[i]);
        rects[i] = Rect::new(right - w, 342.0, w, 36.0);
        right -= w + 8.0;
    }
    let [a, b, c] = titles;
    [(a, rects[0]), (b, rects[1]), (c, rects[2])]
}

impl TrainerCard {
    pub fn load(assets: &Assets) -> TrainerCard {
        TrainerCard {
            cursor: 0,
            shows_back: false,
            shows_badges: false,
            art: ART
                .iter()
                .map(|&n| (n, assets.image(&art_file(n))))
                .collect(),
            badges: super::badges::IDS
                .iter()
                .map(|id| assets.image(&badge_file(id)))
                .collect(),
            johto: johto_ids()
                .map(|id| assets.image(&badge_file(id)))
                .collect(),
        }
    }

    fn picture(&self, canvas: &mut Canvas, name: &str, k: f64) {
        if let Some((_, Some(image))) = self.art.iter().find(|(n, _)| *n == name) {
            canvas.draw_picture(image, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        }
    }

    /// The card's `gameKeyboard`.
    pub fn key(&mut self, key: Key) -> Option<Action> {
        match key {
            Key::Confirm => return self.select(self.cursor),
            Key::Left => self.cursor = self.cursor.saturating_sub(1).max(1),
            Key::Right => {
                self.cursor = if self.cursor == 0 {
                    1
                } else {
                    (self.cursor + 1).min(3)
                }
            }
            Key::Up if !self.shows_badges => self.cursor = 0,
            Key::Down if self.cursor == 0 => self.cursor = 1,
            Key::Cancel | Key::Back => return Some(Action::Close),
            _ => {}
        }
        None
    }

    fn select(&mut self, index: usize) -> Option<Action> {
        match index {
            0 => Some(Action::Flip),
            1 => {
                self.shows_badges = !self.shows_badges;
                self.cursor = 1;
                None
            }
            2 => Some(Action::Edit),
            _ => Some(Action::Close),
        }
    }

    /// Hover moves the cursor (`onHover`); a click also picks.
    pub fn pointer(
        &mut self,
        point: (f64, f64),
        click: bool,
        fonts: &Fonts,
        language: Language,
    ) -> Option<Action> {
        let hit = buttons(fonts, language, self.shows_badges)
            .iter()
            .position(|(_, r)| r.contains(point))
            .map(|i| i + 1)
            .or_else(|| {
                let on_card = !self.shows_badges && point.1 >= 0.0 && point.1 < 336.0;
                on_card.then_some(0)
            })?;
        self.cursor = hit;
        if click { self.select(hit) } else { None }
    }

    /// `squeeze` is the card's horizontal scale during the flip (1 at rest).
    #[allow(clippy::too_many_arguments)]
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        data: &CardData,
        squeeze: f64,
        k: f64,
    ) {
        self.picture(canvas, "lower-background", k);
        if self.shows_badges {
            self.badge_case(canvas, data.badges, data.johto, k);
        } else {
            let mut card = Canvas::new(canvas.width, canvas.height, 0);
            self.card(&mut card, fonts, language, data, k);
            let w = f64::from(card.width) * squeeze;
            let x = (f64::from(card.width) - w) / 2.0;
            let height = f64::from(card.height);
            canvas.draw_scaled(
                &card.pixels,
                card.width,
                card.height,
                (x, 0.0),
                (w, height),
                1.0,
            );
            if self.cursor == 0 {
                let ring = Rect::new(4.0, 4.0, 504.0, 328.0);
                hgss::stroke_frame(canvas, ring, 6.0, 1.0, 2.0, WHITE, 1.0, k);
            }
        }

        // The strip under the card: the hint (card only) and the three buttons.
        let strip = buttons(fonts, language, self.shows_badges);
        if !self.shows_badges {
            // `hgssFit()`: the hint shrinks (to 70% at most) to end 8 points before the first button.
            let text = language.s("카드를 클릭하면 뒤집혀요.");
            let room = strip[0].1.x - 8.0 - 8.0;
            let full = Style::new(Face::Regular, 18.0, WHITE);
            let scale = (room / fonts.width(full, &text)).clamp(0.7, 1.0);
            let hint = Style {
                size: 18.0 * scale,
                ..full
            };
            let y = 340.0 + (40.0 - fonts.line_height(hint.face, hint.size)) / 2.0;
            text::draw(
                fonts,
                canvas,
                Style { color: INK, ..hint },
                &text,
                (10.0, y + 2.0),
                k,
                1.0,
            );
            text::draw(fonts, canvas, hint, &text, (8.0, y), k, 1.0);
        }
        for (i, (title, rect)) in buttons(fonts, language, self.shows_badges)
            .iter()
            .enumerate()
        {
            let state = if self.cursor == i + 1 {
                ButtonState::Selected
            } else {
                ButtonState::Normal
            };
            hgss::button(canvas, fonts, title, *rect, state, false, k);
        }
    }

    fn card(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        data: &CardData,
        k: f64,
    ) {
        if self.shows_back {
            self.picture(canvas, "card-back-0", k);
            row(
                canvas,
                fonts,
                &language.s("배지를 모두 모은 때"),
                &date_text(None, language),
                (22.0, 9.0, 242.0),
                k,
            );
            row(
                canvas,
                fonts,
                &language.s("첫 배지를 받은 때"),
                &date_text(None, language),
                (22.0, 25.0, 242.0),
                k,
            );
            // LINK BATTLES: W at +130 with the wins right to +178, L at +194 with the losses right to +242.
            // Each capped at 9999.
            let y = 130.0 + band_offset(fonts);
            let (wins, losses) = (data.link.0.min(9999), data.link.1.min(9999));
            label(canvas, fonts, &language.s("통신 배틀"), (44.0, y), k);
            label(canvas, fonts, &language.s("승"), (260.0, y), k);
            label_right(canvas, fonts, &wins.to_string(), (356.0, y), k);
            label(canvas, fonts, &language.s("패"), (388.0, y), k);
            label_right(canvas, fonts, &losses.to_string(), (484.0, y), k);
        } else {
            self.picture(canvas, "card-front-0", k);
            self.picture(
                canvas,
                if data.male {
                    "card-trainer-male"
                } else {
                    "card-trainer-female"
                },
                k,
            );
            row(
                canvas,
                fonts,
                "ID No.",
                &data.id_text,
                (14.0, 24.0, 114.0),
                k,
            );
            row(
                canvas,
                fonts,
                &language.s("이름"),
                &data.name,
                (134.0, 24.0, 242.0),
                k,
            );
            let money = language.t("{money}원", &[("money", &data.money.to_string())]);
            row(
                canvas,
                fonts,
                &language.s("용돈"),
                &money,
                (14.0, 49.0, 154.0),
                k,
            );
            row(
                canvas,
                fonts,
                &language.s("포켓몬 도감"),
                &data.dex_count.to_string(),
                (14.0, 73.0, 154.0),
                k,
            );
            row(
                canvas,
                fonts,
                &language.s("배지"),
                &(data.badges + data.johto.unwrap_or(0)).to_string(),
                (14.0, 105.0, 154.0),
                k,
            );
            let started = date_text(data.started, language);
            row(
                canvas,
                fonts,
                &language.s("모험을 시작한 때"),
                &started,
                (14.0, 145.0, 242.0),
                k,
            );
        }
    }

    /// The title rows (DS 0…16) and the Kanto strip (DS 104…192) moved up under it; once the Johto Gyms open, the
    /// Johto strip (DS 16…104) and the Kanto strip stack from the top instead, the title making way.
    fn badge_case(&self, canvas: &mut Canvas, earned: usize, johto: Option<usize>, k: f64) {
        let Some((_, Some(case))) = self
            .art
            .iter()
            .find(|(n, _)| *n == "badge-case-johto-kanto")
        else {
            return;
        };
        // Screen 52 face cells, 40 × 36 at (56 + 48·column, top + 40·row): an earned badge sits 48 × 48 on the lower
        // right of its leader's 80 × 72 cell. Badges are earned in order, so the first `earned` are.
        let cells = |canvas: &mut Canvas, badges: &[Option<Rc<Image>>], earned: usize, top: f64| {
            for (i, badge) in badges.iter().enumerate().take(earned) {
                let Some(badge) = badge else { continue };
                let at = (
                    112.0 + 96.0 * (i % 4) as f64 + 32.0,
                    2.0 * top + 80.0 * (i / 4) as f64 + 24.0,
                );
                canvas.draw_picture(badge, (at.0 * k, at.1 * k), (48.0 * k, 48.0 * k), 1.0);
            }
        };
        match johto {
            Some(johto) => {
                let strips = case.crop(0, 16, case.width, 176);
                canvas.draw_picture(&strips, (0.0, 0.0), (512.0 * k, 352.0 * k), 1.0);
                cells(canvas, &self.johto, johto, 6.0);
                cells(canvas, &self.badges, earned, 94.0);
            }
            None => {
                let title = case.crop(0, 0, case.width, 16);
                canvas.draw_picture(&title, (0.0, 0.0), (512.0 * k, 32.0 * k), 1.0);
                let strip = case.crop(0, 104, case.width, 88);
                canvas.draw_picture(&strip, (0.0, 32.0 * k), (512.0 * k, 176.0 * k), 1.0);
                cells(canvas, &self.badges, earned, 22.0);
            }
        }
    }
}

/// The text's top inside a 28-point band.
fn band_offset(fonts: &Fonts) -> f64 {
    (28.0 - fonts.line_height(Face::Regular, 22.0)) / 2.0
}

fn label(canvas: &mut Canvas, fonts: &Fonts, text: &str, (x, y): (f64, f64), k: f64) {
    let style = Style::new(Face::Regular, 22.0, INK);
    text::draw(
        fonts,
        canvas,
        Style {
            color: SHADOW,
            ..style
        },
        text,
        (x + 2.0, y + 2.0),
        k,
        1.0,
    );
    text::draw(fonts, canvas, style, text, (x, y), k, 1.0);
}

fn label_right(canvas: &mut Canvas, fonts: &Fonts, text: &str, (right, y): (f64, f64), k: f64) {
    let width = fonts.width(Style::new(Face::Regular, 22.0, INK), text);
    label(canvas, fonts, text, (right - width, y), k);
}

/// `row`: the label at the band's left and the value right-aligned to its end, both in DS pixels.
fn row(
    canvas: &mut Canvas,
    fonts: &Fonts,
    title: &str,
    value: &str,
    (x, y, right): (f64, f64, f64),
    k: f64,
) {
    let top = y * 2.0 + band_offset(fonts);
    label(canvas, fonts, title, (x * 2.0, top), k);
    label_right(canvas, fonts, value, (right * 2.0, top), k);
}

/// SwiftUI's `easeIn`/`easeOut` (cubic Bézier 0.42/0.58) at `t` in 0…1.
fn ease(t: f64, ease_in: bool) -> f64 {
    let (x1, x2) = if ease_in { (0.42, 1.0) } else { (0.0, 0.58) };
    let (y1, y2) = (0.0, 1.0);
    let bezier = |a: f64, b: f64, s: f64| {
        3.0 * (1.0 - s).powi(2) * s * a + 3.0 * (1.0 - s) * s * s * b + s.powi(3)
    };
    let (mut low, mut high) = (0.0, 1.0);
    for _ in 0..30 {
        let mid = (low + high) / 2.0;
        if bezier(x1, x2, mid) < t {
            low = mid;
        } else {
            high = mid;
        }
    }
    bezier(y1, y2, (low + high) / 2.0)
}

/// The flip `elapsed` seconds in: the squeeze, whether the side has turned, and whether it is over.
pub fn flip_at(elapsed: f64) -> (f64, bool, bool) {
    let t = elapsed / FLIP_HALF;
    if t < 1.0 {
        (1.0 - ease(t.max(0.0), true), false, false)
    } else if t < 2.0 {
        (ease(t - 1.0, false), true, false)
    } else {
        (1.0, true, true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_id_and_dates_print_like_macos() {
        // `TrainerProfile.idText` of 12345678-…: 0x12345678 in five-bit groups from the top.
        assert_eq!(id_text("12345678-9ABC-4DEF-8123-456789ABCDEF"), "28T5CY");
        assert_eq!(
            date_text(Some((2026, 12, 3)), Language::Korean),
            "2026. 12. 3."
        );
        assert_eq!(
            date_text(Some((2026, 12, 3)), Language::English),
            "Dec 3, 2026"
        );
        assert_eq!(date_text(None, Language::Korean), "--- --, ----");
        // The macOS export's 818,000,000 s after 2001 is 2026-12-02 15:33 UTC, 12-03 in Korea.
        assert_eq!(
            civil((978_307_200 + 818_000_000 + 9 * 3_600) / 86_400),
            (2026, 12, 3)
        );
        assert_eq!(civil(0), (1970, 1, 1));
    }

    #[test]
    fn the_flip_squeezes_then_opens() {
        assert_eq!(flip_at(0.0), (1.0, false, false));
        let (mid, turned, _) = flip_at(FLIP_HALF * 0.999);
        assert!(mid < 0.01 && !turned);
        assert!(flip_at(FLIP_HALF * 1.5).1);
        assert_eq!(flip_at(FLIP_HALF * 2.0), (1.0, true, true));
    }
}
