//! macOS `PetPage`, `PetMenu`, `PetSizeSlider` and `PetStageWalk` (spec 2026-12-17-pet-menu-discoverability):
//! the main menu's 펫 page, laid out like a dressing room. The pet stands on a stage as the desktop draws it (the
//! shell renders that picture; this lays it out), beside one options window whose switch lines and size slider
//! change it. Unpinned, the pet walks the stage and now and then hops.

use super::github as github_window;
use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::{self, Key};
use super::options;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::github::coordinator as github;
use crate::l10n::Language;
use crate::save::Display;

/// `PetMenuItem`: the pet's own controls, the same from the right-click menu, the tray menu and this page.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Item {
    Open,
    Pin,
    Mini,
    Name,
    Experience,
    Larger,
    Smaller,
    GitHub,
    Quit,
}

impl Item {
    /// `pet_menu_used`'s `item`.
    pub fn raw(self) -> &'static str {
        match self {
            Item::Open => "open",
            Item::Pin => "pin",
            Item::Mini => "mini",
            Item::Name => "name",
            Item::Experience => "experience",
            Item::Larger => "larger",
            Item::Smaller => "smaller",
            Item::GitHub => "github",
            Item::Quit => "quit",
        }
    }

    /// The Korean source title, translated through `localization-en.json`.
    pub fn title(self) -> &'static str {
        match self {
            Item::Open => "게임 열기",
            Item::Pin => "펫 고정",
            Item::Mini => "미니 펫",
            Item::Name => "이름 표시",
            Item::Experience => "경험치 표시",
            Item::Larger => "크게",
            Item::Smaller => "작게",
            Item::GitHub => "GitHub 프로필에 펫 올리기",
            Item::Quit => "종료",
        }
    }

    /// Whether a switch is on; None for an action. Pinning is the walking setting turned the other way.
    pub fn is_on(self, display: &Display) -> Option<bool> {
        match self {
            Item::Pin => Some(display.pinned),
            Item::Mini => Some(display.mini),
            Item::Name => Some(display.shows_name),
            Item::Experience => Some(display.shows_experience),
            _ => None,
        }
    }
}

/// `PetMenuSource`: where an item was pressed, `pet_menu_used`'s `from`. The tray icon's menu is macOS's menu bar
/// icon's counterpart and sends `menuBar`.
pub mod from {
    pub const PET: &str = "pet";
    pub const PAGE: &str = "page";
    pub const MENU_BAR: &str = "menuBar";
}

/// The page's lines, top to bottom, one cursor stop each; `BACK` is 돌아가기.
pub const ROWS: [Item; 6] = [
    Item::Pin,
    Item::Mini,
    Item::Name,
    Item::Experience,
    Item::Larger,
    Item::GitHub,
];
pub const BACK: usize = ROWS.len();
const SIZE_ROW: usize = 4;
const GITHUB_ROW: usize = 5;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    /// Run the item as the menus do (and record it from the page).
    Perform(Item),
    /// The slider is being dragged onto this scale (in quarters); nothing is recorded yet.
    SetScale(u8),
    /// A slider drag ended on `to`, having started at `from`: recorded once as 크게 or 작게.
    Resized {
        from: u8,
        to: u8,
    },
    /// A button of the GitHub window.
    GitHub(github::Action),
    /// 돌아가기 from the GitHub window to the options; a disconnect question does not outlive it.
    CloseGitHub,
    Back,
}

/// `PetPage.item(for:right:)`: ← (`right == false`) or → on a line: a switch turns off or on, the size steps.
pub fn item_for(row: usize, right: bool) -> Option<(Item, Option<bool>)> {
    match ROWS.get(row)? {
        Item::Larger => Some((if right { Item::Larger } else { Item::Smaller }, None)),
        Item::GitHub => Some((Item::GitHub, None)),
        &item => Some((item, Some(right))),
    }
}

/// `PetSizeSlider.snapped`: a place along the track as a scale on the 25% steps, in quarters.
pub fn snapped(fraction: f64) -> u8 {
    let (low, high) = (
        *Display::SCALE_QUARTERS.start(),
        *Display::SCALE_QUARTERS.end(),
    );
    (f64::from(low) + fraction.clamp(0.0, 1.0) * f64::from(high - low)).round() as u8
}

/// `PetStageWalk.position`: back and forth across `range`, centred on the stage, right first from the middle.
pub fn walk_position(elapsed: f64, range: f64, speed: f64) -> (f64, Option<bool>) {
    if range <= 0.0 || speed <= 0.0 {
        return (0.0, None);
    }
    let leg = range / speed;
    let phase = (elapsed + leg / 2.0).rem_euclid(2.0 * leg);
    let right = phase < leg;
    let travelled = if right { phase } else { 2.0 * leg - phase } * speed;
    (travelled - range / 2.0, Some(right))
}

/// `PetStageWalk`'s desktop numbers: 30 points a second, a hop every 8–20 s, 28 points high, 0.08 s to crouch and
/// 0.4 s in the air.
pub const WALK_SPEED: f64 = 30.0;
const HOP_HEIGHT: f64 = 28.0;
const CROUCH: f64 = 0.08;
const AIR: f64 = 0.4;

/// `PetStageWalk.lift`: the height through a hop, `since` seconds after it began.
pub fn hop_lift(since: f64) -> f64 {
    let t = (since - CROUCH) / AIR;
    if t > 0.0 && t < 1.0 {
        HOP_HEIGHT * 4.0 * t * (1.0 - t)
    } else {
        0.0
    }
}

/// Where the figure stands on the stage now.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct StagePose {
    /// Panel points right of the stage's middle.
    pub x: f64,
    /// The walking direction (true is right), None standing.
    pub facing: Option<bool>,
    /// Panel points above the floor.
    pub lift: f64,
}

const STAGE: Rect = Rect::new(12.0, 38.0, 208.0, 282.0);
pub const OPTIONS: Rect = Rect::new(232.0, 38.0, 268.0, 282.0);
const BACK_RECT: Rect = Rect::new(408.0, 332.0, 96.0, 44.0);
const PROMPT_GOLD: u32 = 0xE8A308;
/// `HGSS.shopBlue`, the slider's filled part.
const SHOP_BLUE: u32 = 0x3098FF;
/// How much of the stage's height a 100% pet window fills.
const STAGE_FILL: f64 = 0.85;
const FLOOR: f64 = 12.0;

/// Line `i` of the options window: four switch lines, the taller size line, then the GitHub line.
fn row_rect(i: usize) -> Rect {
    let tall = 60.0 - options::ROW_HEIGHT;
    let y = OPTIONS.y + 8.0 + i as f64 * (options::ROW_HEIGHT + 4.0);
    let (y, h) = match i {
        SIZE_ROW => (y, 60.0),
        GITHUB_ROW => (y + tall, options::ROW_HEIGHT),
        _ => (y, options::ROW_HEIGHT),
    };
    Rect::new(OPTIONS.x + 8.0, y, OPTIONS.w - 16.0, h)
}

fn slider_rect() -> Rect {
    let line = row_rect(SIZE_ROW);
    Rect::new(line.x + 10.0, line.y + 30.0, line.w - 20.0, 26.0)
}

const KNOB: f64 = 14.0;

fn slider_fraction(x: f64) -> f64 {
    let track = slider_rect();
    (x - track.x - KNOB / 2.0) / (track.w - KNOB).max(1.0)
}

pub struct PetPage {
    pub cursor: usize,
    /// The GitHub window in place of the options while it is open, with its state.
    pub github: Option<github::View>,
    /// The scale a slider drag started from, while it lasts.
    drag_from: Option<u8>,
    /// When the walk began, on the panel's clock.
    walk_start: f64,
    /// The next hop and the one going on, on the panel's clock.
    next_hop: f64,
    hop: Option<f64>,
    random: u32,
}

impl PetPage {
    pub fn new(now: f64, seed: u32) -> PetPage {
        let mut page = PetPage {
            cursor: 0,
            github: None,
            drag_from: None,
            walk_start: now,
            next_hop: now,
            hop: None,
            random: seed,
        };
        page.schedule_hop(now);
        page
    }

    fn schedule_hop(&mut self, after: f64) {
        let wait = 8.0 + (crate::lounge::field::roll(&mut self.random) % 1201) as f64 / 100.0;
        self.next_hop = after + wait;
    }

    /// Opens the GitHub window on `view`; its buttons start at the top.
    pub fn open_github(&mut self, view: github::View) {
        self.github = Some(view);
        self.cursor = 0;
    }

    /// A new state may have fewer buttons, or a question whose answers start at the top.
    pub fn show_github(&mut self, view: github::View) {
        if let Some(old) = &mut self.github {
            let asks = github::Status::ConfirmingDisconnect;
            if (view.status == asks) != (old.status == asks) {
                self.cursor = 0;
            }
            self.cursor = self.cursor.min(github_window::actions(&view).len());
            *old = view;
        }
    }

    fn close_github(&mut self) -> Action {
        self.github = None;
        self.cursor = GITHUB_ROW;
        Action::CloseGitHub
    }

    /// 돌아가기's cursor stop: under the options, or under the GitHub window's buttons.
    fn back_stop(&self) -> usize {
        self.github
            .as_ref()
            .map_or(BACK, |view| github_window::actions(view).len())
    }

    /// Starts the walk over from the middle (it was pinned, or the page just opened).
    pub fn restart_walk(&mut self, now: f64) {
        self.walk_start = now;
        self.hop = None;
        self.schedule_hop(now);
    }

    /// Panel points per desktop pet point on the stage: a 100% pet fills most of its height, other sizes keep
    /// their ratio to it, and only a size too big for the stage is shrunk to fit.
    pub fn stage_fit(display: &Display) -> f64 {
        let base = crate::pet_layout::surface(false);
        let figure = figure_size(display);
        let room = (STAGE.w, STAGE.h - FLOOR);
        (room.1 * STAGE_FILL / base.1)
            .min(room.0 / figure.0.max(1.0))
            .min(room.1 / figure.1.max(1.0))
    }

    /// The figure's place now; `walks` is false while pinned or with animations off.
    pub fn pose(&mut self, display: &Display, now: f64, walks: bool) -> StagePose {
        if !walks {
            return StagePose {
                x: 0.0,
                facing: None,
                lift: 0.0,
            };
        }
        let fit = Self::stage_fit(display);
        // The window's transparent margins may pass the stage edge; the body and the EXP bar stay whole.
        let body = (figure_size(display).0 * 0.6).max(60.0);
        let range = (STAGE.w - body * fit).max(0.0);
        let (x, facing) = walk_position(now - self.walk_start, range, WALK_SPEED * fit);
        if now >= self.next_hop {
            self.hop = Some(self.next_hop);
            self.schedule_hop(now);
        }
        let lift = match self.hop {
            Some(start) if now - start < CROUCH + AIR => hop_lift(now - start) * fit,
            _ => {
                self.hop = None;
                0.0
            }
        };
        StagePose { x, facing, lift }
    }

    /// `handlePetPageKey`: ↑/↓ walk the lines then 돌아가기; Enter flips a switch, grows the size or goes back;
    /// ←/→ set a switch off/on (only when it is not already so) and step the size.
    pub fn key(&mut self, key: Key, display: &Display) -> Option<Action> {
        match key {
            Key::Up | Key::Down => {
                let stops: Vec<i32> = (0..=self.back_stop() as i32).collect();
                self.cursor = keys::list_move(key, self.cursor as i32, &stops) as usize;
                None
            }
            Key::Cancel | Key::Back if self.github.is_some() => Some(self.close_github()),
            Key::Confirm if self.github.is_some() && self.cursor == self.back_stop() => {
                Some(self.close_github())
            }
            _ if self.github.is_some() => {
                let view = self.github.as_ref()?;
                github_window::key(view, self.cursor, key).map(Action::GitHub)
            }
            Key::Left | Key::Right => {
                let (item, turns_on) = item_for(self.cursor, key == Key::Right)?;
                if turns_on.is_some() && item.is_on(display) == turns_on {
                    return None;
                }
                Some(Action::Perform(item))
            }
            Key::Confirm => Some(match ROWS.get(self.cursor) {
                Some(&item) => Action::Perform(item),
                None => Action::Back,
            }),
            Key::Cancel | Key::Back => Some(Action::Back),
            _ => None,
        }
    }

    /// The mouse in content points: `held` while the left button is down, `click` on its release. A switch line
    /// flips on release; the slider follows a drag and records once when it ends.
    pub fn pointer(
        &mut self,
        point: (f64, f64),
        held: bool,
        click: bool,
        display: &Display,
    ) -> Option<Action> {
        if let Some(view) = &self.github {
            if !click {
                return None;
            }
            if BACK_RECT.contains(point) {
                return Some(self.close_github());
            }
            self.cursor = github_window::hit(view, OPTIONS, point)?;
            return github_window::key(view, self.cursor, Key::Confirm).map(Action::GitHub);
        }
        let current = display.scale_quarters;
        let on_slider = slider_rect().inset(-4.0).contains(point);
        if click {
            let from = self.drag_from.take();
            if from.is_some() || on_slider {
                self.cursor = SIZE_ROW;
                return Some(Action::Resized {
                    from: from.unwrap_or(current),
                    to: snapped(slider_fraction(point.0)),
                });
            }
            if BACK_RECT.contains(point) {
                return Some(Action::Back);
            }
            let row = (0..ROWS.len()).find(|&i| row_rect(i).contains(point))?;
            self.cursor = row;
            return Some(Action::Perform(ROWS[row]));
        }
        if held && (self.drag_from.is_some() || on_slider) {
            self.drag_from.get_or_insert(current);
            self.cursor = SIZE_ROW;
            let to = snapped(slider_fraction(point.0));
            return (to != current).then_some(Action::SetScale(to));
        }
        None
    }

    #[allow(clippy::too_many_arguments)]
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        display: &Display,
        icon: Option<&Image>,
        figure: Option<&Image>,
        pose: StagePose,
        k: f64,
    ) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);

        // HGSSMenuHeading with the pet's party icon.
        let heading = Style::medium(20.0, INK);
        let row = fonts.line_height(heading.face, heading.size).max(26.0);
        if let Some(icon) = icon {
            let (cx, cy) = super::main_menu::ink_centre(icon);
            let at = (30.0 - cx, 4.0 + row / 2.0 - cy);
            let size = (f64::from(icon.width) * k, f64::from(icon.height) * k);
            canvas.draw_picture(icon, (at.0 * k, at.1 * k), size, 1.0);
        }
        let title_y = 4.0 + (row - fonts.line_height(heading.face, heading.size)) / 2.0 + 1.0;
        text::draw(
            fonts,
            canvas,
            heading,
            &language.s("펫"),
            (62.0, title_y),
            k,
            1.0,
        );

        self.draw_stage(canvas, figure, pose, k);

        // The options window.
        hgss::fill_frame(
            canvas,
            OPTIONS,
            hgss::RADIUS_PANEL,
            1.0,
            hgss::PAPER,
            1.0,
            k,
        );
        hgss::stroke_frame(canvas, OPTIONS, hgss::RADIUS_PANEL, 1.0, 2.0, INK, 1.0, k);
        if let Some(view) = &self.github {
            github_window::draw(canvas, fonts, language, view, OPTIONS, self.cursor, k);
        } else {
            for (i, item) in ROWS.iter().enumerate().take(SIZE_ROW) {
                let on = item.is_on(display).unwrap_or(false);
                let title = language.s(item.title());
                options::switch_row(canvas, fonts, row_rect(i), &title, on, self.cursor == i, k);
            }
            self.draw_size(canvas, fonts, language, display, k);
            let line = row_rect(GITHUB_ROW);
            if self.cursor == GITHUB_ROW {
                options::focus(canvas, line, k);
            }
            let title = language.s(Item::GitHub.title());
            let style = Style::new(Face::Bold, 16.0, INK);
            let style = super::trade::fit(fonts, style, &title, line.w - 20.0);
            let y = line.y + (line.h - fonts.line_height(style.face, style.size)) / 2.0;
            text::draw(fonts, canvas, style, &title, (line.x + 10.0, y), k, 1.0);
        }

        // HGSSPromptBar with 돌아가기.
        let bar = Rect::new(8.0, BACK_RECT.y, BACK_RECT.x - 16.0, 44.0);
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
        let prompt = language.s(if self.github.is_some() {
            "GitHub 프로필 README에 대표 펫을 올려요."
        } else {
            "바탕화면의 펫을 우클릭해도 바꿀 수 있어요."
        });
        options::prompt(canvas, fonts, bar, &prompt, k);
        let state = if self.cursor == self.back_stop() {
            ButtonState::Selected
        } else {
            ButtonState::Normal
        };
        hgss::button(
            canvas,
            fonts,
            &language.s("돌아가기"),
            BACK_RECT,
            state,
            false,
            k,
        );
        hgss::stroke_frame(
            canvas,
            panel,
            hgss::RADIUS_PANEL,
            1.0,
            2.0,
            hgss::SLATE,
            1.0,
            k,
        );
    }

    /// The stage: paper fading to aqua, the figure standing `FLOOR` points above the bottom, clipped to the frame.
    fn draw_stage(&self, canvas: &mut Canvas, figure: Option<&Image>, pose: StagePose, k: f64) {
        let (w, h) = ((STAGE.w * k).round() as u32, (STAGE.h * k).round() as u32);
        let mut layer = Canvas::new(w, h, 0);
        for row in 0..h {
            let t = f64::from(row) / f64::from(h.max(1));
            let colour = mix(hgss::PAPER, mix(hgss::PAPER, hgss::AQUA, 0.55), t);
            layer.tint_rect(
                0.0,
                f64::from(row),
                f64::from(w),
                f64::from(row + 1),
                colour,
                1.0,
            );
        }
        if let Some(figure) = figure {
            // Its drawn size: small scales can grow the surface past `figure_size`.
            let (fw, fh) = (f64::from(figure.width) / k, f64::from(figure.height) / k);
            let x = (STAGE.w - fw) / 2.0 + pose.x;
            let y = STAGE.h - FLOOR - fh - pose.lift;
            // On whole screen pixels, so the figure's art pixels stay even.
            let at = ((x * k).round(), (y * k).round());
            let size = (f64::from(figure.width), f64::from(figure.height));
            layer.draw_picture(figure, at, size, 1.0);
        }
        let image = Image {
            width: w,
            height: h,
            pixels: layer.pixels,
        };
        canvas.draw_picture(
            &image,
            (STAGE.x * k, STAGE.y * k),
            (f64::from(w), f64::from(h)),
            1.0,
        );
        hgss::stroke_frame(canvas, STAGE, hgss::RADIUS_PANEL, 1.0, 2.0, INK, 1.0, k);
    }

    /// 크기 and its percentage on one line, the slider across the whole window under them.
    fn draw_size(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        display: &Display,
        k: f64,
    ) {
        let line = row_rect(SIZE_ROW);
        if self.cursor == SIZE_ROW {
            options::focus(canvas, line, k);
        }
        let title = Style::new(Face::Bold, 16.0, INK);
        text::draw(
            fonts,
            canvas,
            title,
            &language.s("크기"),
            (line.x + 10.0, line.y + 6.0),
            k,
            1.0,
        );
        let percent = format!("{}%", (display.scale() * 100.0).round());
        let style = Style::new(Face::Bold, 14.0, INK);
        let x = line.x + line.w - 10.0 - fonts.width(style, &percent);
        text::draw(fonts, canvas, style, &percent, (x, line.y + 7.0), k, 1.0);

        let track = slider_rect();
        let low = f64::from(*Display::SCALE_QUARTERS.start());
        let high = f64::from(*Display::SCALE_QUARTERS.end());
        let fraction = (f64::from(display.scale_quarters.clamp(2, 12)) - low) / (high - low);
        let travel = track.w - KNOB;
        let pill = Rect::new(track.x, track.y + (track.h - 8.0) / 2.0, track.w, 8.0);
        let filled = Rect::new(pill.x, pill.y, KNOB / 2.0 + travel * fraction, pill.h);
        let ring = |r: Rect| -> Vec<(f64, f64)> {
            hgss::rounded_path(r, r.h / 2.0)
                .into_iter()
                .map(|(x, y)| (x * k, y * k))
                .collect()
        };
        canvas.fill_rings(&[ring(pill)], hgss::SLATE, 0.45);
        hgss::stroke_rounded(canvas, pill, 4.0, 2.0, INK, k);
        canvas.fill_rings(&[ring(filled)], SHOP_BLUE, 1.0);
        hgss::stroke_rounded(canvas, filled, 4.0, 2.0, INK, k);
        let knob = Rect::new(
            track.x + travel * fraction,
            track.y + (track.h - 18.0) / 2.0,
            KNOB,
            18.0,
        );
        let knob_ring: Vec<(f64, f64)> = hgss::rounded_path(knob, 4.0)
            .into_iter()
            .map(|(x, y)| (x * k, y * k))
            .collect();
        canvas.fill_rings(&[knob_ring], WHITE, 1.0);
        hgss::stroke_rounded(canvas, knob, 4.0, 2.0, INK, k);
    }
}

/// The desktop pet window's size at the current scale, in desktop points (`PetSurfaceMetrics.size`).
pub fn figure_size(display: &Display) -> (f64, f64) {
    let (w, h) = crate::pet_layout::surface(display.mini);
    (w * display.scale(), h * display.scale())
}

fn mix(a: u32, b: u32, t: f64) -> u32 {
    let channel = |shift: u32| {
        let (x, y) = (f64::from((a >> shift) & 255), f64::from((b >> shift) & 255));
        ((x + (y - x) * t).round() as u32) << shift
    };
    channel(16) | channel(8) | channel(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn display() -> Display {
        Display::default()
    }

    /// `handlePetPageKey`: ↑/↓ walk six lines and 돌아가기; ←/→ only change what is not already so; Enter flips,
    /// grows or goes back.
    #[test]
    fn keys_walk_the_lines_and_set_switches_by_direction() {
        let mut page = PetPage::new(0.0, 1);
        let d = display(); // pinned, name and EXP on, mini off.
        assert_eq!(page.key(Key::Right, &d), None);
        assert_eq!(page.key(Key::Left, &d), Some(Action::Perform(Item::Pin)));
        assert_eq!(page.key(Key::Confirm, &d), Some(Action::Perform(Item::Pin)));
        page.key(Key::Down, &d);
        assert_eq!(page.key(Key::Right, &d), Some(Action::Perform(Item::Mini)));
        assert_eq!(page.key(Key::Left, &d), None);
        for _ in 0..3 {
            page.key(Key::Down, &d);
        }
        assert_eq!(page.cursor, 4);
        assert_eq!(
            page.key(Key::Left, &d),
            Some(Action::Perform(Item::Smaller))
        );
        assert_eq!(
            page.key(Key::Right, &d),
            Some(Action::Perform(Item::Larger))
        );
        assert_eq!(
            page.key(Key::Confirm, &d),
            Some(Action::Perform(Item::Larger))
        );
        page.key(Key::Down, &d);
        for key in [Key::Left, Key::Right, Key::Confirm] {
            assert_eq!(page.key(key, &d), Some(Action::Perform(Item::GitHub)));
        }
        page.key(Key::Down, &d);
        assert_eq!(page.cursor, BACK);
        assert_eq!(page.key(Key::Left, &d), None);
        assert_eq!(page.key(Key::Confirm, &d), Some(Action::Back));
        page.key(Key::Down, &d);
        assert_eq!(page.cursor, 0);
        assert_eq!(page.key(Key::Cancel, &d), Some(Action::Back));
    }

    /// The slider snaps to the 25% steps; a drag changes the size as it goes and is recorded once at the end.
    #[test]
    fn the_slider_snaps_and_records_a_drag_once() {
        assert_eq!(snapped(-1.0), 2);
        assert_eq!(snapped(0.0), 2);
        assert_eq!(snapped(0.2), 4);
        assert_eq!(snapped(1.0), 12);
        let track = slider_rect();
        let mid = track.y + track.h / 2.0;
        let mut page = PetPage::new(0.0, 1);
        let d = display();
        let end = (track.x + track.w, mid);
        assert_eq!(
            page.pointer(end, true, false, &d),
            Some(Action::SetScale(12))
        );
        assert_eq!(page.cursor, 4);
        // Past the track the drag goes on.
        assert_eq!(
            page.pointer((track.x - 40.0, mid + 60.0), true, false, &d),
            Some(Action::SetScale(2))
        );
        assert_eq!(
            page.pointer((track.x - 40.0, mid + 60.0), false, true, &d),
            Some(Action::Resized { from: 3, to: 2 })
        );
        // A plain click on a switch line flips it; on 돌아가기 goes back.
        let line = row_rect(1);
        assert_eq!(
            page.pointer((line.x + 20.0, line.y + 10.0), false, true, &d),
            Some(Action::Perform(Item::Mini))
        );
        assert_eq!(page.cursor, 1);
        assert_eq!(
            page.pointer((450.0, 350.0), false, true, &d),
            Some(Action::Back)
        );
        assert_eq!(
            page.pointer((line.x + 20.0, line.y + 10.0), true, false, &d),
            None
        );
    }

    /// `handleGitHubPetKey`: the window has its own stops, and leaving it returns to its line of the options.
    #[test]
    fn the_github_window_opens_over_the_options_and_returns() {
        let mut page = PetPage::new(0.0, 1);
        let d = display();
        page.open_github(super::super::github::tests::connected());
        assert_eq!(
            page.key(Key::Confirm, &d),
            Some(Action::GitHub(github::Action::PublishNow))
        );
        page.key(Key::Up, &d);
        assert_eq!(page.cursor, 8);
        // Fewer buttons while it works: the cursor stays on one that is there.
        page.show_github(github::View {
            status: github::Status::Working,
            ..page.github.clone().unwrap()
        });
        assert_eq!(page.cursor, 0);
        assert_eq!(page.key(Key::Confirm, &d), Some(Action::CloseGitHub));
        assert!(page.github.is_none() && page.cursor == GITHUB_ROW);
        page.open_github(super::super::github::tests::connected());
        assert_eq!(
            page.pointer((OPTIONS.x + 20.0, OPTIONS.y + 266.0), false, true, &d),
            Some(Action::GitHub(github::Action::Remove))
        );
        assert_eq!(page.key(Key::Cancel, &d), Some(Action::CloseGitHub));
        assert_eq!(page.key(Key::Cancel, &d), Some(Action::Back));
        assert!(row_rect(GITHUB_ROW).y + row_rect(GITHUB_ROW).h < OPTIONS.y + OPTIONS.h);
    }

    /// `PetStageWalkTests`: right first from the middle, turning at each end; a hop rises and lands.
    #[test]
    fn the_stage_walk_goes_back_and_forth_and_hops() {
        assert_eq!(walk_position(0.0, 100.0, 50.0), (0.0, Some(true)));
        assert_eq!(walk_position(1.0, 100.0, 50.0), (50.0, Some(false)));
        let (x, right) = walk_position(2.0, 100.0, 50.0);
        assert!((x - 0.0).abs() < 1e-9 && right == Some(false));
        assert_eq!(walk_position(3.0, 100.0, 50.0).0, -50.0);
        assert_eq!(walk_position(1.0, 0.0, 50.0), (0.0, None));
        assert_eq!(hop_lift(0.0), 0.0);
        assert!((hop_lift(CROUCH + AIR / 2.0) - HOP_HEIGHT).abs() < 1e-9);
        assert_eq!(hop_lift(CROUCH + AIR), 0.0);
        let mut page = PetPage::new(0.0, 7);
        let d = display();
        assert_eq!(page.pose(&d, 5.0, false).facing, None);
        let first = page.next_hop;
        assert!((8.0..=20.0).contains(&first), "{first}");
        let pose = page.pose(&d, first + CROUCH + AIR / 2.0, true);
        assert!(pose.lift > 0.0 && pose.facing.is_some());
        assert!(page.next_hop > first + 8.0 - 1e-9);
    }

    /// `PetPage.stage`'s fit: 85% of the room's height for a 100% pet, never past the stage, so smaller sizes
    /// read smaller and a big one is shrunk to fit.
    #[test]
    fn the_stage_fits_the_pet_by_its_size() {
        let drawn = |quarters: u8| {
            let d = Display {
                scale_quarters: quarters,
                ..display()
            };
            let (w, h) = figure_size(&d);
            let fit = PetPage::stage_fit(&d);
            assert!(w * fit <= STAGE.w + 1e-9 && h * fit <= STAGE.h - FLOOR + 1e-9);
            assert!(
                fit <= (STAGE.h - FLOOR) * STAGE_FILL / crate::pet_layout::surface(false).1 + 1e-9
            );
            w * fit
        };
        assert!(drawn(2) < drawn(3) && drawn(3) < drawn(4));
        assert!(drawn(12) <= STAGE.w + 1e-9);
    }

    /// With the fonts, the page draws in both languages without the figure and with one.
    #[test]
    fn the_page_draws() {
        let fonts = crate::ui::reference::fonts();
        let page = PetPage::new(0.0, 1);
        let figure = Image {
            width: 40,
            height: 40,
            pixels: vec![0xFFCC_3322; 1600],
        };
        for language in [Language::Korean, Language::English] {
            // Two 14-point lines at most fit the bar.
            let prompt = language.s("바탕화면의 펫을 우클릭해도 바꿀 수 있어요.");
            let small = Style::medium(14.0, INK);
            assert!(
                text::wrap(&fonts, small, &prompt, BACK_RECT.x - 32.0).len() <= 2,
                "{prompt}"
            );
            for (k, figure) in [(1.0, None), (1.5, Some(&figure))] {
                let mut canvas = Canvas::new((512.0 * k) as u32, (384.0 * k) as u32, 0xFF00_0000);
                let pose = StagePose {
                    x: 10.0,
                    facing: Some(true),
                    lift: 4.0,
                };
                page.draw(
                    &mut canvas,
                    &fonts,
                    language,
                    &display(),
                    None,
                    figure,
                    pose,
                    k,
                );
                // The options window's paper shows inside it.
                let (x, y) = (
                    ((OPTIONS.x + 4.0) * k) as u32,
                    ((OPTIONS.y + 300.0 - 40.0) * k) as u32,
                );
                assert_eq!(
                    canvas.pixels[(y * canvas.width + x) as usize] & 0xFF_FFFF,
                    hgss::PAPER
                );
            }
        }
        if let Some(folder) = std::env::var_os("PET_PAGE_PNG") {
            let mut pages = vec![("options", None)];
            pages.extend(
                super::super::github::tests::states()
                    .into_iter()
                    .map(|(n, v)| (n, Some(v))),
            );
            for language in [Language::Korean, Language::English] {
                for (name, view) in &pages {
                    let mut page = PetPage::new(0.0, 1);
                    page.github = view.clone();
                    let mut canvas = Canvas::new(1024, 768, 0xFF00_0000);
                    let pose = StagePose {
                        x: 0.0,
                        facing: None,
                        lift: 0.0,
                    };
                    let figure = Some(&figure);
                    page.draw(
                        &mut canvas,
                        &fonts,
                        language,
                        &display(),
                        None,
                        figure,
                        pose,
                        2.0,
                    );
                    let path =
                        std::path::Path::new(&folder).join(format!("{name}-{language:?}.png"));
                    let file = std::fs::File::create(path).unwrap();
                    let mut encoder = png::Encoder::new(file, 1024, 768);
                    encoder.set_color(png::ColorType::Rgb);
                    let bytes: Vec<u8> = canvas
                        .pixels
                        .iter()
                        .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, *p as u8])
                        .collect();
                    encoder
                        .write_header()
                        .unwrap()
                        .write_image_data(&bytes)
                        .unwrap();
                }
            }
        }
    }
}
