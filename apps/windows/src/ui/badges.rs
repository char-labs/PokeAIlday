//! macOS `HGSSGymChallengeView` in the popover: the 관동 배지 header, the velvet badge case, the next (or a
//! beaten) leader's card with 도전, and the prompt bar with 돌아가기.

use super::Assets;
use super::hgss::{self, ButtonState, CORAL, INK, PAPER, Rect, SLATE, WHITE};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use std::rc::Rc;

/// `HGSS.badgeCase`.
const CASE: u32 = 0x212B54;
const GOLD: u32 = 0xF2BF2E;
const PROMPT_GOLD: u32 = 0xE8A308;
/// The ids the badge, the leader sprite and the badge order share (`GymBadge.rawValue`).
pub const IDS: [&str; 8] = [
    "boulder", "cascade", "thunder", "rainbow", "soul", "marsh", "volcano", "earth",
];
/// The first slot after the eight badges: the complete card.
const COMPLETE: usize = 8;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Focus {
    Badges,
    Challenge,
    Back,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Close,
    /// Start the gym at this badge index.
    Challenge(usize),
}

/// One leader as the card shows them.
#[derive(Clone)]
pub struct Leader {
    pub name: String,
    pub city: String,
    pub count: usize,
    /// The representative: the highest level, the later one on a tie.
    pub ace: String,
    pub ace_level: u32,
    pub prize: u32,
    /// After the eighth badge: the rematch party's card, with "재대결 {weekday} {hours}".
    pub schedule: Option<String>,
}

pub struct Badges {
    pub tier: usize,
    /// `GymBadge.shortName` in badge order.
    pub short_names: Vec<String>,
    pub leaders: Vec<Leader>,
    pub lead_level: u32,
    /// `challengeHint` when the button is disabled; None can challenge.
    pub hint: Option<String>,
    /// The beaten leader whose rematch slot is now (`canRematch(_:at:)` when the screen opened).
    pub open: Option<usize>,
    pub selection: Option<usize>,
    pub focus: Focus,
    images: Vec<Option<Rc<Image>>>,
    portraits: Vec<Option<Rc<Image>>>,
    icon: Option<Rc<Image>>,
    ball: Option<Rc<Image>>,
}

/// The pictures the screen draws, for the worker to read.
pub fn files() -> Vec<String> {
    let mut files: Vec<String> = IDS
        .iter()
        .flat_map(|id| {
            [
                format!("MenuUIIcons/gym-badge-{id}.png"),
                format!("TrainerSprites/{id}.png"),
            ]
        })
        .collect();
    files.push("MenuUIIcons/hgss-menu-badge-boulder.png".into());
    files
}

impl Badges {
    pub fn load(assets: &Assets) -> Badges {
        let image = |f: String| assets.image(&f);
        Badges {
            tier: 0,
            short_names: Vec::new(),
            leaders: Vec::new(),
            lead_level: 0,
            hint: None,
            open: None,
            selection: None,
            focus: Focus::Badges,
            images: IDS
                .iter()
                .map(|id| image(format!("MenuUIIcons/gym-badge-{id}.png")))
                .collect(),
            portraits: IDS
                .iter()
                .map(|id| image(format!("TrainerSprites/{id}.png")).map(|p| Rc::new(trimmed(&p))))
                .collect(),
            icon: image("MenuUIIcons/hgss-menu-badge-boulder.png".into()),
            ball: image("PartyUI/party-ball.png".into()),
        }
    }

    /// Badge `index`'s picture (`gym-badge-<id>.png`).
    pub fn badge_image(&self, index: usize) -> Option<Rc<Image>> {
        self.images.get(index).cloned().flatten()
    }

    /// Back to the badges with the cursor on the current challenge (`onDisappear`).
    pub fn reset(&mut self) {
        self.selection = None;
        self.focus = Focus::Badges;
    }

    fn selectable(&self) -> Vec<usize> {
        (0..=self.tier.min(COMPLETE)).collect()
    }

    /// `slot(_:game:)`: the selection when selectable, else the current challenge.
    pub fn slot(&self) -> usize {
        let slots = self.selectable();
        match self.selection {
            Some(s) if slots.contains(&s) => s,
            _ => slots.last().copied().unwrap_or(0),
        }
    }

    /// `challengeAction != nil`: the next leader's slot, or a beaten leader in their rematch slot.
    fn challenge(&self) -> Option<usize> {
        let slot = self.slot();
        ((slot == self.tier && slot < COMPLETE) || self.open == Some(slot)).then_some(slot)
    }

    /// 재대결 on a beaten leader's card, otherwise 도전.
    fn button_label(&self, language: Language) -> String {
        language.s(if self.slot() < self.tier {
            "재대결"
        } else {
            "도전"
        })
    }

    fn enabled(&self) -> bool {
        self.hint.is_none() && self.challenge().is_some()
    }

    /// `handle(_:)`.
    pub fn key(&mut self, key: Key) -> Option<Action> {
        let action_focus = if self.enabled() {
            Focus::Challenge
        } else {
            Focus::Back
        };
        let slot = self.slot();
        match (self.focus, key) {
            (_, Key::Cancel | Key::Back) => return Some(Action::Close),
            (Focus::Badges, Key::Down) if self.enabled() => self.focus = Focus::Challenge,
            (Focus::Badges, Key::Left) => {
                if let Some(&t) = self.selectable().iter().rev().find(|&&s| s < slot) {
                    self.selection = Some(t);
                }
            }
            (Focus::Badges, Key::Right) => {
                if let Some(&t) = self.selectable().iter().find(|&&s| s > slot) {
                    self.selection = Some(t);
                }
            }
            (Focus::Badges, Key::Up | Key::Down) => {
                let target = grid_move(key, slot, &self.selectable());
                if target != slot {
                    self.selection = Some(target);
                } else if key == Key::Down {
                    self.focus = action_focus;
                }
            }
            (Focus::Badges, Key::Confirm) => self.focus = action_focus,
            (Focus::Challenge, Key::Up | Key::Left) => self.focus = Focus::Badges,
            (Focus::Challenge, Key::Down | Key::Right) => self.focus = Focus::Back,
            (Focus::Challenge, Key::Confirm) => {
                if self.hint.is_none() {
                    return self.challenge().map(Action::Challenge);
                }
            }
            (Focus::Back, Key::Up | Key::Left) => {
                self.focus = if action_focus == Focus::Challenge {
                    Focus::Challenge
                } else {
                    Focus::Badges
                }
            }
            (Focus::Back, Key::Confirm) => return Some(Action::Close),
            _ => {}
        }
        None
    }

    /// Hover follows nothing (macOS has no hover here); a click picks a badge, 도전 or 돌아가기.
    pub fn click(
        &mut self,
        fonts: &Fonts,
        language: Language,
        point: (f64, f64),
    ) -> Option<Action> {
        if back_rect().contains(point) {
            return Some(Action::Close);
        }
        if let Some(rect) = self.button_rect(fonts, language)
            && rect.contains(point)
            && self.enabled()
        {
            return self.challenge().map(Action::Challenge);
        }
        let i = (0..8).find(|&i| slot_rect(i).contains(point))?;
        if i <= self.tier {
            self.selection = Some(i);
            self.focus = Focus::Badges;
        }
        None
    }

    /// The card's 도전 button, or None when the card shows 승리 or the complete card.
    fn button_rect(&self, fonts: &Fonts, language: Language) -> Option<Rect> {
        self.challenge()?;
        let w = hgss::button_width(fonts, &self.button_label(language));
        Some(Rect::new(502.0 - w, CARD.y + 6.0 + 104.0 - 44.0, w, 44.0))
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        prompt: &str,
        k: f64,
    ) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);

        // HGSSMenuHeading, as the main menu draws it.
        let heading = Style::medium(20.0, INK);
        let row = fonts.line_height(heading.face, heading.size).max(26.0);
        if let Some(icon) = &self.icon {
            let y = 4.0 + (row - 26.0) / 2.0;
            canvas.draw_picture(icon, (10.0 * k, y * k), (40.0 * k, 32.0 * k), 1.0);
        }
        let title_y = 4.0 + (row - fonts.line_height(heading.face, heading.size)) / 2.0 + 1.0;
        text::draw(
            fonts,
            canvas,
            heading,
            &language.s("배지"),
            (62.0, title_y),
            k,
            1.0,
        );

        self.draw_header(canvas, fonts, language, k);
        self.draw_case(canvas, fonts, k);
        let slot = self.slot();
        if slot < COMPLETE {
            self.draw_leader(canvas, fonts, language, slot, k);
        } else {
            self.draw_complete(canvas, fonts, language, k);
        }

        // HGSSPromptBar with 돌아가기, under 4 points of padding.
        let back = back_rect();
        let bar = Rect::new(8.0, back.y, back.x - 8.0 - 8.0, 44.0);
        hgss::fill_frame(canvas, bar, hgss::RADIUS_PANEL, 1.0, WHITE, 1.0, k);
        hgss::stroke_frame(
            canvas,
            bar,
            hgss::RADIUS_CONTROL,
            1.0,
            4.0,
            PROMPT_GOLD,
            1.0,
            k,
        );
        let style = Style::medium(18.0, INK);
        let y = bar.y + (bar.h - fonts.line_height(style.face, style.size)) / 2.0;
        text::draw(fonts, canvas, style, prompt, (bar.x + 8.0, y), k, 1.0);
        let state = if self.focus == Focus::Back {
            ButtonState::Selected
        } else {
            ButtonState::Normal
        };
        hgss::button(
            canvas,
            fonts,
            &language.s("돌아가기"),
            back,
            state,
            false,
            k,
        );

        hgss::stroke_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, 2.0, SLATE, 1.0, k);
    }

    /// 관동 배지, eight progress bars and "n/8".
    fn draw_header(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let title = Style::new(Face::Bold, 18.0, INK);
        let count = Style::new(Face::Bold, 16.0, INK);
        let height = fonts
            .line_height(title.face, title.size)
            .max(fonts.line_height(count.face, count.size));
        let y = CASE_RECT.y - 4.0 - height;
        let centre = |s: Style| y + (height - fonts.line_height(s.face, s.size)) / 2.0;
        text::draw(
            fonts,
            canvas,
            title,
            &language.s("관동 배지"),
            (4.0, centre(title)),
            k,
            1.0,
        );
        let label = format!("{}/8", self.tier);
        let x = 508.0 - fonts.width(count, &label);
        text::draw(fonts, canvas, count, &label, (x, centre(count)), k, 1.0);
        let bars = x - 8.0 - (8.0 * 10.0 + 7.0 * 3.0);
        for i in 0..8 {
            let r = Rect::new(bars + i as f64 * 13.0, y + (height - 6.0) / 2.0, 10.0, 6.0);
            if i < self.tier {
                hgss::fill_rect(canvas, r, GOLD, 1.0, k);
            } else {
                hgss::fill_rect(canvas, r, SLATE, 0.35, k);
            }
        }
    }

    fn draw_case(&self, canvas: &mut Canvas, fonts: &Fonts, k: f64) {
        hgss::fill_frame(canvas, CASE_RECT, hgss::RADIUS_PANEL, 1.0, CASE, 1.0, k);
        hgss::stroke_frame(canvas, CASE_RECT, hgss::RADIUS_PANEL, 1.0, 2.0, INK, 1.0, k);
        let slot = self.slot();
        for i in 0..8 {
            let cell = slot_rect(i);
            let (earned, upcoming) = (i < self.tier, i == self.tier);
            let zone = Rect::new(cell.x + (cell.w - 50.0) / 2.0, cell.y, 50.0, 38.0);
            let ellipse = Rect::new(zone.x + 5.0, zone.y + 2.0, 40.0, 34.0);
            fill_ellipse(canvas, ellipse, 0x000000, 0.28, k);
            if let Some(Some(image)) = self.images.get(i) {
                let opacity = if earned {
                    1.0
                } else if upcoming {
                    0.75
                } else {
                    0.55
                };
                let image = if earned {
                    image.clone()
                } else {
                    Rc::new(multiplied(image, 0.08))
                };
                canvas.draw_picture(
                    &image,
                    ((zone.x + 9.0) * k, (zone.y + 3.0) * k),
                    (32.0 * k, 32.0 * k),
                    opacity,
                );
            }
            if self.focus == Focus::Badges && i == slot {
                // ponytail: the 0.5 s blink is left out (no timer at rest); add a coalesced timer while the case shows if wanted.
                stroke_rect(canvas, zone, 2.0, GOLD, k);
            }
            let bright = earned || upcoming;
            let style = Style::new(
                if bright { Face::Bold } else { Face::Regular },
                12.0,
                if bright { PAPER } else { SLATE },
            );
            let name = self.short_names.get(i).map(String::as_str).unwrap_or("");
            let x = cell.x + (cell.w - fonts.width(style, name)) / 2.0;
            text::draw(fonts, canvas, style, name, (x, zone.y + 41.0), k, 1.0);
        }
    }

    fn draw_leader(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        slot: usize,
        k: f64,
    ) {
        let Some(leader) = self.leaders.get(slot) else {
            return;
        };
        let cleared = slot < self.tier;
        hgss::fill_frame(canvas, CARD, hgss::RADIUS_PANEL, 1.0, PAPER, 1.0, k);
        hgss::stroke_frame(canvas, CARD, hgss::RADIUS_PANEL, 1.0, 2.0, SLATE, 1.0, k);
        let top = CARD.y + 6.0;
        let portrait = Rect::new(10.0, top, 78.0, 104.0);
        hgss::fill_frame(
            canvas,
            portrait,
            hgss::RADIUS_CONTROL,
            1.0,
            hgss::AQUA,
            0.45,
            k,
        );
        if let Some(Some(image)) = self.portraits.get(slot) {
            fit(canvas, image, portrait, 1.0, k);
        }

        // The right column: the prize, then 도전 (or 승리) at the bottom.
        let small = Style::new(Face::Regular, 12.0, INK);
        let prize = language.t("상금 ¥{prize}", &[("prize", &leader.prize.to_string())]);
        let prize_w = fonts.width(small, &prize);
        text::draw(fonts, canvas, small, &prize, (502.0 - prize_w, top), k, 1.0);
        let button_w = match self.button_rect(fonts, language) {
            Some(rect) => {
                let state = match (self.focus == Focus::Challenge, self.hint.is_none()) {
                    (_, false) => ButtonState::Disabled,
                    (true, true) => ButtonState::Selected,
                    _ => ButtonState::Normal,
                };
                hgss::button(
                    canvas,
                    fonts,
                    &self.button_label(language),
                    rect,
                    state,
                    false,
                    k,
                );
                rect.w
            }
            None => {
                let won = Style::new(Face::Bold, 16.0, GOLD);
                let label = language.s("승리");
                let w = fonts.width(won, &label);
                let h = fonts.line_height(won.face, won.size);
                text::draw(
                    fonts,
                    canvas,
                    won,
                    &label,
                    (502.0 - w, top + 104.0 - h),
                    k,
                    1.0,
                );
                w
            }
        };
        let column = 502.0 - prize_w.max(button_w);

        // The badge at stake, 72 points turned −14° in an 84×104 column; dark until won.
        let stake = Rect::new(column - 10.0 - 84.0, top, 84.0, 104.0);
        if let Some(Some(image)) = self.images.get(slot) {
            let (image, opacity) = if cleared {
                (image.clone(), 0.9)
            } else {
                (Rc::new(multiplied(image, 0.08)), 0.12)
            };
            rotated(
                canvas,
                &image,
                (stake.x + 42.0, stake.y + 52.0),
                72.0,
                -14.0,
                opacity,
                k,
            );
        }

        // The text column: caption, title, the closed balls and count, then the ace between two spacers.
        let x = 98.0;
        let caption = Style::new(Face::Regular, 12.0, SLATE);
        let title = Style::new(Face::Bold, 18.0, INK);
        let lh = |s: Style| fonts.line_height(s.face, s.size);
        let caption_text = match (&leader.schedule, cleared) {
            (_, false) => language.s("다음 관장"),
            (None, true) => language.s("이긴 관장"),
            (Some(_), true) if self.open == Some(slot) => language.s("지금 재대결할 수 있어요"),
            (Some(schedule), true) => schedule.clone(),
        };
        text::draw(fonts, canvas, caption, &caption_text, (x, top), k, 1.0);
        let mut y = top + lh(caption) + 3.0;
        let name = format!("{} · {}", leader.name, leader.city);
        text::draw(fonts, canvas, title, &name, (x, y), k, 1.0);
        y += lh(title) + 3.0;
        for i in 0..leader.count {
            if let Some(ball) = &self.ball {
                let at = ((x + i as f64 * 16.0) * k, y * k);
                canvas.draw_picture(ball, at, (16.0 * k, 16.0 * k), 1.0);
            }
        }
        let count = language.t(
            "포켓몬 {count}마리",
            &[("count", &leader.count.to_string())],
        );
        text::draw(fonts, canvas, small, &count, (x, y + 18.0), k, 1.0);
        y += 18.0 + lh(small) + 3.0;
        // Two spacers share what is left; the ace line sits between them.
        let challengeable = self.challenge().is_some();
        let (ace, style) = if let (true, Some(hint)) = (challengeable, &self.hint) {
            (hint.clone(), Style::new(Face::Regular, 12.0, CORAL))
        } else {
            let behind = challengeable && self.lead_level < leader.ace_level;
            let line = language.t(
                if leader.schedule.is_some() {
                    "재대결 대표 {pokemon} Lv.{level}"
                } else {
                    "대표 {pokemon} Lv.{level}"
                },
                &[
                    ("pokemon", &leader.ace),
                    ("level", &leader.ace_level.to_string()),
                ],
            );
            let style = if behind {
                Style::new(Face::Bold, 12.0, CORAL)
            } else {
                small
            };
            (line, style)
        };
        let free = (top + 104.0 - y - 3.0 - lh(style) - 3.0).max(0.0);
        text::draw(
            fonts,
            canvas,
            style,
            &ace,
            (x, y + free / 2.0 + 3.0),
            k,
            1.0,
        );
    }

    /// `completeCard`: all eight leaders in a gold-edged card.
    fn draw_complete(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let title = Style::new(Face::Bold, 18.0, INK);
        let body = Style::new(Face::Regular, 14.0, INK);
        let lh = |s: Style| fonts.line_height(s.face, s.size);
        let h = 8.0 + lh(title) + 6.0 + lh(body) + 6.0 + 52.0 + 8.0;
        let card = Rect::new(4.0, CARD.y, 504.0, h);
        hgss::fill_frame(canvas, card, hgss::RADIUS_PANEL, 1.0, GOLD, 0.25, k);
        hgss::stroke_frame(canvas, card, hgss::RADIUS_PANEL, 1.0, 2.0, GOLD, 1.0, k);
        let mut y = card.y + 8.0;
        text::draw(
            fonts,
            canvas,
            title,
            &language.s("관동 배지 완성!"),
            (12.0, y),
            k,
            1.0,
        );
        y += lh(title) + 6.0;
        let line = language.s("관동의 관장 8명을 모두 이겼어요.");
        text::draw(fonts, canvas, body, &line, (12.0, y), k, 1.0);
        y += lh(body) + 6.0;
        let w = (card.w - 16.0) / 8.0;
        for i in 0..8 {
            if let Some(Some(image)) = self.portraits.get(i) {
                fit(
                    canvas,
                    image,
                    Rect::new(12.0 + i as f64 * w, y, w, 52.0),
                    1.0,
                    k,
                );
            }
        }
    }
}

const CASE_RECT: Rect = Rect {
    x: 4.0,
    y: 59.0,
    w: 504.0,
    h: 126.0,
};
const CARD: Rect = Rect {
    x: 4.0,
    y: 189.0,
    w: 504.0,
    h: 116.0,
};

fn back_rect() -> Rect {
    Rect::new(408.0, 332.0, 96.0, 44.0)
}

/// Badge `i`'s cell in the 4-column case: 6 points in, 4 apart, 55 tall.
fn slot_rect(i: usize) -> Rect {
    let w = (CASE_RECT.w - 12.0 - 12.0) / 4.0;
    Rect::new(
        CASE_RECT.x + 6.0 + (i % 4) as f64 * (w + 4.0),
        CASE_RECT.y + 6.0 + (i / 4) as f64 * 59.0,
        w,
        55.0,
    )
}

/// `GameGridNavigation.move` with selectable slots, 4 columns.
fn grid_move(key: Key, current: usize, available: &[usize]) -> usize {
    let (row, column) = ((current / 4) as i64, (current % 4) as i64);
    let candidates = available.iter().copied().filter(|&t| {
        let (r, c) = ((t / 4) as i64, (t % 4) as i64);
        match key {
            Key::Up => r < row,
            Key::Down => r > row,
            Key::Left => c < column,
            Key::Right => c > column,
            _ => false,
        }
    });
    let score = |t: usize| {
        let (rows, cols) = (
            ((t / 4) as i64 - row).abs(),
            ((t % 4) as i64 - column).abs(),
        );
        if matches!(key, Key::Up | Key::Down) {
            rows * 1000 + cols
        } else {
            cols * 1000 + rows
        }
    };
    candidates.min_by_key(|&t| (score(t), t)).unwrap_or(current)
}

/// `HGSSGymChallengeView.trimmed`: the picture cropped to its opaque pixels.
fn trimmed(image: &Image) -> Image {
    let (mut x0, mut y0, mut x1, mut y1) = (image.width, image.height, 0, 0);
    for y in 0..image.height {
        for x in 0..image.width {
            if image.pixels[(y * image.width + x) as usize] >> 24 != 0 {
                (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x + 1), y1.max(y + 1));
            }
        }
    }
    if x1 <= x0 {
        return image.crop(0, 0, image.width, image.height);
    }
    image.crop(x0, y0, x1 - x0, y1 - y0)
}

/// `colorMultiply(Color(white:))` on premultiplied pixels.
fn multiplied(image: &Image, white: f64) -> Image {
    let scale =
        |p: u32, shift: u32| ((((p >> shift) & 255) as f64 * white).round() as u32) << shift;
    Image {
        width: image.width,
        height: image.height,
        pixels: image
            .pixels
            .iter()
            .map(|&p| (p & 0xFF00_0000) | scale(p, 16) | scale(p, 8) | scale(p, 0))
            .collect(),
    }
}

/// `scaledToFit` with no interpolation, centred in `rect`.
fn fit(canvas: &mut Canvas, image: &Image, rect: Rect, opacity: f64, k: f64) {
    if image.width == 0 || image.height == 0 {
        return;
    }
    let s = (rect.w / f64::from(image.width)).min(rect.h / f64::from(image.height));
    let (w, h) = (f64::from(image.width) * s, f64::from(image.height) * s);
    let at = (
        (rect.x + (rect.w - w) / 2.0) * k,
        (rect.y + (rect.h - h) / 2.0) * k,
    );
    canvas.draw_picture(image, at, (w * k, h * k), opacity);
}

/// The picture `size` points square, centred at `centre` and turned `degrees`, nearest-sampled.
pub(crate) fn rotated(
    canvas: &mut Canvas,
    image: &Image,
    centre: (f64, f64),
    size: f64,
    degrees: f64,
    opacity: f64,
    k: f64,
) {
    if image.width == 0 || image.height == 0 {
        return;
    }
    let (sin, cos) = degrees.to_radians().sin_cos();
    let (cx, cy) = (centre.0 * k, centre.1 * k);
    let half = size * k / 2.0;
    let reach = half * std::f64::consts::SQRT_2;
    let alpha = (opacity.clamp(0.0, 1.0) * 255.0).round() as u32;
    let y0 = (cy - reach).floor().max(0.0) as i64;
    let y1 = ((cy + reach).ceil() as i64).min(i64::from(canvas.height));
    let x0 = (cx - reach).floor().max(0.0) as i64;
    let x1 = ((cx + reach).ceil() as i64).min(i64::from(canvas.width));
    for ty in y0..y1 {
        for tx in x0..x1 {
            let (dx, dy) = (tx as f64 + 0.5 - cx, ty as f64 + 0.5 - cy);
            // Inverse rotation back into the upright square.
            let (u, v) = (dx * cos + dy * sin + half, -dx * sin + dy * cos + half);
            if u < 0.0 || v < 0.0 || u >= 2.0 * half || v >= 2.0 * half {
                continue;
            }
            let sx = ((u / (2.0 * half)) * f64::from(image.width)) as u32;
            let sy = ((v / (2.0 * half)) * f64::from(image.height)) as u32;
            let source = image.pixels
                [(sy.min(image.height - 1) * image.width + sx.min(image.width - 1)) as usize];
            let s = |shift: u32| ((((source >> shift) & 255) * alpha + 127) / 255) << shift;
            let source = s(24) | s(16) | s(8) | s(0);
            let target = &mut canvas.pixels[(ty * i64::from(canvas.width) + tx) as usize];
            *target = crate::canvas::over(source, *target);
        }
    }
}

fn fill_ellipse(canvas: &mut Canvas, rect: Rect, color: u32, opacity: f64, k: f64) {
    let (cx, cy) = ((rect.x + rect.w / 2.0) * k, (rect.y + rect.h / 2.0) * k);
    let (rx, ry) = (rect.w / 2.0 * k, rect.h / 2.0 * k);
    let points: Vec<(f64, f64)> = (0..64)
        .map(|i| {
            let a = i as f64 / 64.0 * std::f64::consts::TAU;
            (cx + rx * a.cos(), cy + ry * a.sin())
        })
        .collect();
    canvas.fill_rings(&[points], color, opacity);
}

fn stroke_rect(canvas: &mut Canvas, r: Rect, line: f64, color: u32, k: f64) {
    hgss::fill_rect(
        canvas,
        Rect::new(r.x - line / 2.0, r.y - line / 2.0, r.w + line, line),
        color,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(r.x - line / 2.0, r.y + r.h - line / 2.0, r.w + line, line),
        color,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(r.x - line / 2.0, r.y + line / 2.0, line, r.h - line),
        color,
        1.0,
        k,
    );
    hgss::fill_rect(
        canvas,
        Rect::new(r.x + r.w - line / 2.0, r.y + line / 2.0, line, r.h - line),
        color,
        1.0,
        k,
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    fn case(tier: usize) -> Badges {
        let mut b = Badges::load(&Assets::preloaded(Vec::new()));
        b.tier = tier;
        b
    }

    #[test]
    fn keys_follow_the_macos_badge_case() {
        let mut b = case(2);
        assert_eq!(b.slot(), 2, "the cursor starts on the next leader");
        b.key(Key::Right);
        assert_eq!(b.slot(), 2, "later badges stay locked");
        b.key(Key::Left);
        assert_eq!(b.slot(), 1);
        b.key(Key::Down);
        assert_eq!(
            b.focus,
            Focus::Back,
            "a beaten leader has no 도전 before the eighth badge"
        );
        b.focus = Focus::Badges;
        b.key(Key::Right);
        b.key(Key::Down);
        assert_eq!(
            b.focus,
            Focus::Challenge,
            "↓ from the next leader goes to 도전"
        );
        assert_eq!(b.key(Key::Confirm), Some(Action::Challenge(2)));
        b.key(Key::Down);
        assert_eq!(b.focus, Focus::Back);
        assert_eq!(b.key(Key::Confirm), Some(Action::Close));

        let mut hurt = case(0);
        hurt.hint = Some("포켓몬을 먼저 회복해 주세요.".into());
        hurt.key(Key::Down);
        assert_eq!(hurt.focus, Focus::Back, "a disabled 도전 is skipped");
    }

    /// After the eighth badge a beaten leader offers 재대결 only in their slot (`challengeAction`).
    #[test]
    fn a_beaten_leader_offers_a_rematch_in_their_slot() {
        let mut b = case(8);
        b.open = Some(3);
        b.selection = Some(2);
        assert_eq!(b.challenge(), None, "Misty's slot is not now");
        b.selection = Some(3);
        assert_eq!(b.challenge(), Some(3));
        b.focus = Focus::Challenge;
        assert_eq!(b.key(Key::Confirm), Some(Action::Challenge(3)));
        assert_eq!(b.button_label(Language::Korean), "재대결");
    }

    #[test]
    fn grid_moves_by_rows_across_the_locked_badges() {
        let all: Vec<usize> = (0..=8).collect();
        assert_eq!(grid_move(Key::Down, 1, &all), 5);
        assert_eq!(grid_move(Key::Down, 5, &all), 8);
        assert_eq!(grid_move(Key::Down, 2, &[0, 1, 2]), 2);
    }
}
