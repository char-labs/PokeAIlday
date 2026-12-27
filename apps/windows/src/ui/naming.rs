//! macOS `HGSSNamingScreen`, `HGSSNamingKeyboard`, `HGSSNamingCursor` and `HGSSNamingArtwork`: the HGSS name
//! entry built from the original layers (`naming_screen.c` coordinates, DS pixels drawn at 2 points each).
//! Single-screen layout only (the trainer's name); time is seconds on the caller's clock, 60 DS frames a second.

use super::Assets;
use super::hangul::HangulComposer;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use serde::Deserialize;
use std::collections::HashMap;

const COLUMNS: i32 = 13;
const ROWS: i32 = 6;
pub const DIRECTORY: &str = "HGSSNamingArtwork";
pub const MANIFEST: &str = "HGSSNamingArtwork/naming-artwork-manifest.json";

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Page {
    Hangul,
    Latin,
    Symbols,
}

const PAGES: [Page; 3] = [Page::Hangul, Page::Latin, Page::Symbols];

impl Page {
    fn index(self) -> i32 {
        self as i32
    }
    fn board(self) -> &'static str {
        ["upper", "lower", "others"][self as usize]
    }
    fn tab(self) -> &'static str {
        ["hangul", "latin", "symbols"][self as usize]
    }
    fn characters(self) -> [&'static str; 5] {
        match self {
            Page::Hangul => [
                "ㅃㅉㄸㄲㅆ!?~ㅒㅖ ♂♀",
                "ㅂㅈㄷㄱㅅㅛㅕㅑㅐㅔ   ",
                "ㅁㄴㅇㄹㅎㅗㅓㅏㅣ/   ",
                "ㅋㅌㅊㅍ ㅠㅜㅡ,.   ",
                "0123456789   ",
            ],
            Page::Latin => [
                "ABCDEFGHIJKLM",
                "NOPQRSTUVWXYZ",
                "abcdefghijklm",
                "nopqrstuvwxyz",
                "0123456789., ",
            ],
            Page::Symbols => [
                "0123456789 !?",
                ",.…·~:;#   ♂♀",
                "“”‘’()+-*/=%@",
                "◉●■▲◆♠♥♦♣★♪  ",
                "☀☁☂☃☺♚♛☹☽↗↘  ",
            ],
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum KeyCap {
    Character(char),
    Space,
    Page(Page),
    Back,
    Ok,
    Skip,
}

const HOME_ROW: [KeyCap; 13] = [
    KeyCap::Page(Page::Hangul),
    KeyCap::Page(Page::Hangul),
    KeyCap::Page(Page::Latin),
    KeyCap::Page(Page::Latin),
    KeyCap::Page(Page::Symbols),
    KeyCap::Page(Page::Symbols),
    KeyCap::Skip,
    KeyCap::Skip,
    KeyCap::Back,
    KeyCap::Back,
    KeyCap::Back,
    KeyCap::Ok,
    KeyCap::Ok,
];

fn key_at(page: Page, x: i32, y: i32) -> KeyCap {
    if y <= 0 {
        return HOME_ROW[x as usize];
    }
    match page.characters()[(y - 1) as usize].chars().nth(x as usize) {
        Some(' ') | None => KeyCap::Space,
        Some(c) => KeyCap::Character(c),
    }
}

/// Where a typed character sits, preferring the current page; ASCII quotes pick the game's typographic ones.
fn locate(c: char, preferring: Page) -> Option<(Page, i32, i32)> {
    let c = match c {
        '\'' => '’',
        '"' => '”',
        other => other,
    };
    if c == ' ' {
        return None;
    }
    let order = std::iter::once(preferring).chain(PAGES.into_iter().filter(|p| *p != preferring));
    for page in order {
        for (row, line) in page.characters().iter().enumerate() {
            if let Some(column) = line.chars().position(|x| x == c) {
                return Some((page, column as i32, row as i32 + 1));
            }
        }
    }
    None
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Direction {
    Up,
    Down,
    Left,
    Right,
}

/// `HGSSNamingCursor`: x wraps over 13 columns, y over the home row and five rows; SKIP cells and further cells
/// of the button just left are skipped.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Cursor {
    pub x: i32,
    pub y: i32,
    delta_x: i32,
}

impl Default for Cursor {
    fn default() -> Cursor {
        Cursor {
            x: 0,
            y: 1,
            delta_x: 1,
        }
    }
}

const OK_CURSOR: Cursor = Cursor {
    x: 12,
    y: 0,
    delta_x: 1,
};

impl Cursor {
    fn key(self, page: Page) -> KeyCap {
        key_at(page, self.x, self.y)
    }

    fn moved(self, direction: Direction, page: Page) -> Cursor {
        let wrap = |v: i32, n: i32| v.rem_euclid(n);
        let previous = self.key(page);
        let (dx, dy) = match direction {
            Direction::Up => (0, -1),
            Direction::Down => (0, 1),
            Direction::Left => (-1, 0),
            Direction::Right => (1, 0),
        };
        let (mut x, mut y) = (wrap(self.x + dx, COLUMNS), wrap(self.y + dy, ROWS));
        let blocked = |key: KeyCap| match key {
            KeyCap::Skip => true,
            KeyCap::Page(_) | KeyCap::Back | KeyCap::Ok => key == previous,
            _ => false,
        };
        let mut guard = 0;
        while blocked(key_at(page, x, y)) && guard < COLUMNS * ROWS {
            guard += 1;
            if self.y == 0 && key_at(page, x, y) == KeyCap::Skip && dy != 0 {
                x = wrap(x + self.delta_x, COLUMNS);
            } else {
                x = wrap(x + dx, COLUMNS);
                y = wrap(y + dy, ROWS);
            }
        }
        Cursor {
            x,
            y,
            delta_x: if dx != 0 { dx } else { self.delta_x },
        }
    }

    fn sprite_position(self) -> (f64, f64) {
        if self.y != 0 {
            return (
                f64::from(self.x * 16 + 26),
                f64::from((self.y - 1) * 19 + 91),
            );
        }
        match HOME_ROW[self.x as usize] {
            KeyCap::Page(Page::Hangul) => (25.0, 68.0),
            KeyCap::Page(Page::Latin) => (57.0, 68.0),
            KeyCap::Page(Page::Symbols) => (89.0, 68.0),
            KeyCap::Back => (158.0, 68.0),
            _ => (198.0, 68.0),
        }
    }

    fn sequence(self) -> &'static str {
        if self.y != 0 {
            "cursor-key"
        } else if matches!(HOME_ROW[self.x as usize], KeyCap::Page(_)) {
            "cursor-tab"
        } else {
            "cursor-button"
        }
    }
}

// MARK: Artwork

#[derive(Deserialize, Clone)]
struct Frame {
    image: String,
    glow: bool,
    x: i32,
    y: i32,
    duration: i64,
    empty: bool,
}

#[derive(Deserialize)]
struct Sequence {
    loops: bool,
    frames: Vec<Frame>,
}

impl Sequence {
    fn frame(&self, tick: i64) -> Option<&Frame> {
        let length: i64 = self.frames.iter().map(|f| f.duration).sum();
        let mut remaining = if self.loops {
            tick.max(0) % length.max(1)
        } else {
            tick.max(0)
        };
        for frame in &self.frames {
            if remaining < frame.duration {
                return Some(frame);
            }
            remaining -= frame.duration;
        }
        self.frames.last()
    }
}

#[derive(Deserialize)]
struct Glyph {
    character: String,
    index: u32,
    width: i32,
}

#[derive(Deserialize)]
struct Manifest {
    sequences: HashMap<String, Sequence>,
    glyphs: Vec<Glyph>,
    #[serde(rename = "textColors")]
    text_colors: HashMap<String, Vec<u8>>,
}

pub struct Artwork {
    manifest: Option<Manifest>,
    glyphs: HashMap<char, (u32, i32)>,
}

impl Artwork {
    pub fn load(assets: &Assets) -> Artwork {
        let bytes = crate::assets::read(assets.root().join(MANIFEST)).unwrap_or_default();
        Artwork::parse(&bytes)
    }

    /// From `naming-artwork-manifest.json` a worker read.
    pub fn parse(bytes: &[u8]) -> Artwork {
        let manifest: Option<Manifest> = serde_json::from_slice(bytes).ok();
        let glyphs = manifest
            .iter()
            .flat_map(|m| &m.glyphs)
            .filter_map(|g| g.character.chars().next().map(|c| (c, (g.index, g.width))))
            .collect();
        Artwork { manifest, glyphs }
    }

    fn sequence(&self, name: &str) -> Option<&Sequence> {
        self.manifest.as_ref()?.sequences.get(name)
    }

    fn color(&self, role: &str, fallback: u32) -> u32 {
        match self.manifest.as_ref().and_then(|m| m.text_colors.get(role)) {
            Some(rgb) if rgb.len() == 3 => {
                u32::from(rgb[0]) << 16 | u32::from(rgb[1]) << 8 | u32::from(rgb[2])
            }
            _ => fallback,
        }
    }
}

// MARK: Screen

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Gender {
    Male,
    Female,
    None,
}

/// One keyboard event: arrows move, Space presses the key under the cursor, Enter confirms OK, Backspace is BACK,
/// Esc cancels, Tab/Shift+Tab switch pages, and a typed character presses its key.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Input {
    Move(Direction),
    Press,
    Ok,
    Delete,
    Cancel,
    Page { forward: bool },
    Character(char),
}

impl Input {
    /// A key press (`vk` is the Windows virtual-key code). Letters in Korean mode are 두벌식 jamo; other
    /// typed characters arrive through `WM_CHAR` as `Input::Character`. Ctrl and Alt combinations are not
    /// naming input.
    pub fn decode(vk: u32, shift: bool, ctrl_or_alt: bool, korean: bool) -> Option<Input> {
        if ctrl_or_alt {
            return None;
        }
        Some(match vk {
            0x25 => Input::Move(Direction::Left),
            0x26 => Input::Move(Direction::Up),
            0x27 => Input::Move(Direction::Right),
            0x28 => Input::Move(Direction::Down),
            0x0D => Input::Ok,
            0x08 => Input::Delete,
            0x1B => Input::Cancel,
            0x09 => Input::Page { forward: !shift },
            0x20 => Input::Press,
            0x41..=0x5A if korean => {
                const PLAIN: &str = "ㅁㅠㅊㅇㄷㄹㅎㅗㅑㅓㅏㅣㅡㅜㅐㅔㅂㄱㄴㅅㅕㅍㅈㅌㅛㅋ";
                let index = (vk - 0x41) as usize;
                let plain = PLAIN.chars().nth(index)?;
                let shifted = match plain {
                    'ㅂ' => 'ㅃ',
                    'ㅈ' => 'ㅉ',
                    'ㄷ' => 'ㄸ',
                    'ㄱ' => 'ㄲ',
                    'ㅅ' => 'ㅆ',
                    'ㅐ' => 'ㅒ',
                    'ㅔ' => 'ㅖ',
                    other => other,
                };
                Input::Character(if shift { shifted } else { plain })
            }
            _ => return None,
        })
    }
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub enum Outcome {
    Commit(String),
    Cancel,
}

pub struct Naming {
    pub prompt: String,
    pub gender: Gender,
    limit: usize,
    /// Some: the picture drifts up and down over this many frames; None hops like a Pokémon icon.
    icon_bob_period: Option<i64>,
    pub reduce_motion: bool,
    composer: HangulComposer,
    page: Page,
    cursor: Cursor,
    opened: f64,
    cursor_moved: f64,
    key_pressed: Option<f64>,
    page_switch: Option<(Page, f64)>,
    button_pressed: Option<(KeyCap, f64)>,
    finishing: Option<(f64, String)>,
    jump_to_ok: Option<f64>,
}

fn ticks(since: Option<f64>, now: f64) -> i64 {
    match since {
        Some(t) => ((now - t) * 60.0).max(0.0) as i64,
        None => i64::MAX,
    }
}

impl Naming {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        prompt: String,
        initial: &str,
        gender: Gender,
        limit: usize,
        icon_bob_period: Option<i64>,
        korean_input: bool,
        reduce_motion: bool,
        now: f64,
    ) -> Naming {
        Naming {
            prompt,
            gender,
            limit,
            icon_bob_period,
            reduce_motion,
            composer: HangulComposer::new(initial, limit),
            page: if korean_input {
                Page::Hangul
            } else {
                Page::Latin
            },
            cursor: Cursor::default(),
            opened: now,
            cursor_moved: now,
            key_pressed: None,
            page_switch: None,
            button_pressed: None,
            finishing: None,
            jump_to_ok: None,
        }
    }

    pub fn text(&self) -> String {
        self.composer.text()
    }

    fn animated(&self, tick: i64) -> i64 {
        if self.reduce_motion { 0 } else { tick }
    }

    /// The input source changed between Korean and another language.
    pub fn input_source_changed(&mut self, korean: bool, now: f64) {
        self.switch_page(if korean { Page::Hangul } else { Page::Latin }, now);
    }

    fn switch_page(&mut self, next: Page, now: f64) {
        if next == self.page {
            return;
        }
        if !self.reduce_motion {
            self.page_switch = Some((self.page, now));
        }
        self.page = next;
    }

    fn move_cursor(&mut self, target: Cursor, now: f64) {
        let same_button = target.y == 0
            && self.cursor.y == 0
            && target.key(self.page) == self.cursor.key(self.page);
        if (target.x == self.cursor.x && target.y == self.cursor.y) || same_button {
            return;
        }
        self.cursor = Cursor {
            x: target.x,
            y: target.y,
            delta_x: self.cursor.delta_x,
        };
        self.cursor_moved = now;
    }

    /// Runs timed steps (the fade's end, the jump to OK); returns the outcome once the fade has finished.
    pub fn tick(&mut self, now: f64) -> Option<Outcome> {
        if let Some(at) = self.jump_to_ok
            && now - at >= if self.reduce_motion { 0.0 } else { 0.3 }
        {
            self.jump_to_ok = None;
            if self.composer.count() >= self.limit {
                self.move_cursor(OK_CURSOR, now);
            }
        }
        if let Some((at, text)) = &self.finishing
            && now - at >= 16.0 / 60.0
        {
            let text = text.clone();
            self.finishing = None;
            return Some(Outcome::Commit(text));
        }
        None
    }

    pub fn input(&mut self, input: Input, now: f64) -> Option<Outcome> {
        if self.finishing.is_some() {
            return None;
        }
        match input {
            Input::Move(direction) => {
                self.cursor = self.cursor.moved(direction, self.page);
                self.cursor_moved = now;
            }
            Input::Press => return self.press(false, now),
            Input::Ok => {
                self.move_cursor(OK_CURSOR, now);
                return self.press(false, now);
            }
            Input::Delete => {
                self.button_pressed = Some((KeyCap::Back, now));
                self.composer.delete_backward();
            }
            Input::Cancel => return Some(Outcome::Cancel),
            Input::Page { forward } => {
                let step = if forward { 1 } else { 2 };
                self.switch_page(PAGES[((self.page.index() + step) % 3) as usize], now);
            }
            Input::Character(' ') => {
                self.composer.input(' ');
            }
            Input::Character(c) => {
                let (page, x, y) = locate(c, self.page)?;
                self.switch_page(page, now);
                self.move_cursor(Cursor { x, y, delta_x: 1 }, now);
                return self.press(true, now);
            }
        }
        None
    }

    fn press(&mut self, typed: bool, now: f64) -> Option<Outcome> {
        match self.cursor.key(self.page) {
            KeyCap::Character(c) => {
                if !self.composer.input(c) {
                    return None;
                }
                self.key_pressed = Some(now);
                if !typed && self.composer.count() >= self.limit {
                    self.jump_to_ok = Some(now);
                }
            }
            KeyCap::Space => {
                if self.composer.input(' ') {
                    self.key_pressed = Some(now);
                }
            }
            KeyCap::Page(next) => self.switch_page(next, now),
            KeyCap::Back => {
                self.button_pressed = Some((KeyCap::Back, now));
                self.composer.delete_backward();
            }
            KeyCap::Ok => {
                self.button_pressed = Some((KeyCap::Ok, now));
                let mut done = self.composer.clone();
                done.commit();
                if self.reduce_motion {
                    return Some(Outcome::Commit(done.text()));
                }
                self.finishing = Some((now, done.text()));
            }
            KeyCap::Skip => {}
        }
        None
    }

    /// Hit areas in points: hovering moves the cursor, clicking presses the key.
    pub fn pointer(&mut self, (x, y): (f64, f64), click: bool, now: f64) -> Option<Outcome> {
        let (dx, dy) = (x / 2.0, y / 2.0);
        let inside =
            |l: f64, t: f64, w: f64, h: f64| dx >= l && dx < l + w && dy >= t && dy < t + h;
        let mut target = None;
        for page in PAGES {
            if inside(f64::from(26 + page.index() * 32), 60.0, 30.0, 22.0) {
                target = Some(Cursor {
                    x: page.index() * 2,
                    y: 0,
                    delta_x: 1,
                });
            }
        }
        if inside(158.0, 60.0, 37.0, 22.0) {
            target = Some(Cursor {
                x: 8,
                y: 0,
                delta_x: 1,
            });
        }
        if inside(198.0, 60.0, 37.0, 22.0) {
            target = Some(Cursor {
                x: 11,
                y: 0,
                delta_x: 1,
            });
        }
        for row in 1..ROWS {
            for column in 0..COLUMNS {
                if inside(
                    f64::from(27 + column * 16),
                    f64::from(88 + (row - 1) * 19),
                    16.0,
                    19.0,
                ) {
                    target = Some(Cursor {
                        x: column,
                        y: row,
                        delta_x: 1,
                    });
                }
            }
        }
        let target = target?;
        if self.finishing.is_some() {
            return None;
        }
        self.move_cursor(target, now);
        if click { self.press(false, now) } else { None }
    }

    /// The screen keeps animating (cursor glow, icon bob) while shown, as the original does at 60 fps.
    pub fn animating(&self) -> bool {
        !self.reduce_motion || self.finishing.is_some()
    }

    fn glow(&self, now: f64) -> u32 {
        let angle = if self.reduce_motion {
            180
        } else {
            (180 + 20 * ticks(Some(self.cursor_moved), now)) % 380
        };
        let green = 15 + ((angle as f64).to_radians().sin() * 10.0) as i64;
        let channel = |v: f64| (v * 255.0).round() as u32;
        channel(29.0 / 31.0) << 16 | channel(green as f64 / 31.0) << 8
    }

    fn icon_offset(&self, tick: i64) -> f64 {
        match self.icon_bob_period {
            None => {
                if tick % 23 >= 20 {
                    2.0
                } else {
                    8.0
                }
            }
            Some(period) => {
                let phase = 2.0 * std::f64::consts::PI * (tick % period) as f64 / period as f64;
                8.0 - (3.0 * (1.0 - phase.cos())).round() / 2.0
            }
        }
    }

    /// Draws the 512×384 bottom screen; `icon` is drawn into a 64-point square (the trainer picture, aspect 0.5).
    #[allow(clippy::too_many_arguments)]
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        artwork: &Artwork,
        icon: Option<&Image>,
        now: f64,
        k: f64,
    ) {
        let pixels = |canvas: &mut Canvas, name: &str, x: f64, y: f64| {
            if let Some(image) = assets.image(&format!("{DIRECTORY}/{name}.png")) {
                let size = (
                    f64::from(image.width) * 2.0 * k,
                    f64::from(image.height) * 2.0 * k,
                );
                canvas.draw_picture(&image, (x * 2.0 * k, y * 2.0 * k), size, 1.0);
            }
        };
        pixels(canvas, "naming-frame", 0.0, 0.0);

        // Boards, hidden above DS y 64 (GX window 0).
        let switch_tick = self
            .page_switch
            .map(|(_, at)| self.animated(ticks(Some(at), now)));
        let mut boards = Canvas::new(canvas.width, canvas.height, 0);
        match (switch_tick, self.page_switch) {
            (Some(tick), Some((from, _))) if tick < 13 => {
                let drop = (10 * (tick - 1).max(0)).min(116) as f64;
                self.board(
                    &mut boards,
                    fonts,
                    assets,
                    artwork,
                    from,
                    11.0,
                    80.0 + drop,
                    k,
                );
                let scroll = if tick <= 1 {
                    238
                } else {
                    238 - 24 * (tick - 1)
                };
                let x = if scroll < -1 { 11.0 } else { -scroll as f64 };
                self.board(&mut boards, fonts, assets, artwork, self.page, x, 80.0, k);
            }
            _ => self.board(
                &mut boards,
                fonts,
                assets,
                artwork,
                self.page,
                11.0,
                80.0,
                k,
            ),
        }
        let top = (128.0 * k).round() as usize * canvas.width as usize;
        for (i, (target, source)) in canvas.pixels.iter_mut().zip(&boards.pixels).enumerate() {
            if i >= top && *source != 0 {
                *target = crate::canvas::over(*source, *target);
            }
        }

        // Panel (22, 56) with its tabs, DEL and END; it wiggles once a new board lands.
        let wiggle = match switch_tick.filter(|_| !self.reduce_motion).map(|t| t - 11) {
            Some(0..=1) => 4.0,
            Some(2..=3) => -3.0,
            Some(4..=5) => 2.0,
            _ => 0.0,
        };
        let px = 22.0 + wiggle;
        self.sprite(canvas, assets, artwork, "panel", (px, 56.0), 0, now, k);
        for page in PAGES {
            let state = if page == self.page { "on" } else { "off" };
            let name = format!("tab-{}-{state}", page.tab());
            self.sprite(
                canvas,
                assets,
                artwork,
                &name,
                (px + 4.0 + f64::from(page.index() * 32), 68.0),
                0,
                now,
                k,
            );
        }
        for (key, name, x) in [
            (KeyCap::Back, "del", px + 136.0),
            (KeyCap::Ok, "end", px + 176.0),
        ] {
            let tick = self
                .button_pressed
                .filter(|(k, _)| *k == key)
                .map_or(i64::MAX, |(_, at)| ticks(Some(at), now));
            if tick < 68 && !self.reduce_motion {
                self.sprite(
                    canvas,
                    assets,
                    artwork,
                    &format!("{name}-press"),
                    (x, 68.0),
                    tick,
                    now,
                    k,
                );
            } else {
                self.sprite(canvas, assets, artwork, name, (x, 68.0), 0, now, k);
            }
        }

        // Entry: characters at (80 + 12i, 24), slots at (80 + 12i, 39), gender mark, and the bobbing picture.
        let tick = self.animated(ticks(Some(self.opened), now));
        for (i, c) in self.composer.text().chars().enumerate() {
            self.character(
                canvas,
                fonts,
                assets,
                artwork,
                c,
                "entry",
                12,
                (80.0 + 12.0 * i as f64, 24.0),
                k,
            );
        }
        for i in 0..self.limit {
            let name = if i == self.composer.count() {
                "entry-slot-current"
            } else {
                "entry-slot"
            };
            self.sprite(
                canvas,
                assets,
                artwork,
                name,
                (80.0 + 12.0 * i as f64, 39.0),
                tick,
                now,
                k,
            );
        }
        if self.gender != Gender::None {
            let name = if self.gender == Gender::Male {
                "gender-male"
            } else {
                "gender-female"
            };
            self.sprite(
                canvas,
                assets,
                artwork,
                name,
                (13.0 * self.limit as f64 + 80.0, 27.0),
                0,
                now,
                k,
            );
        }
        if let Some(icon) = icon {
            // `.aspectRatio(0.5, contentMode: .fit)` in a 32×32 DS frame.
            let (w, h) = (16.0, 32.0);
            let at = (24.0 + (32.0 - w) / 2.0, self.icon_offset(tick));
            canvas.draw_picture(
                icon,
                (at.0 * 2.0 * k, at.1 * 2.0 * k),
                (w * 2.0 * k, h * 2.0 * k),
                1.0,
            );
        }

        // Cursor, or the press burst at 50%.
        let press_tick = ticks(self.key_pressed, now);
        let position = self.cursor.sprite_position();
        if press_tick < 18 && !self.reduce_motion {
            let mut burst = Canvas::new(canvas.width, canvas.height, 0);
            self.sprite(
                &mut burst, assets, artwork, "press", position, press_tick, now, k,
            );
            for (target, source) in canvas.pixels.iter_mut().zip(&burst.pixels) {
                if *source != 0 {
                    let scale =
                        |shift: u32| ((((source >> shift) & 255) * 128 + 127) / 255) << shift;
                    *target =
                        crate::canvas::over(scale(24) | scale(16) | scale(8) | scale(0), *target);
                }
            }
        } else {
            let tick = self.animated(ticks(Some(self.cursor_moved), now));
            self.sprite(
                canvas,
                assets,
                artwork,
                self.cursor.sequence(),
                position,
                tick,
                now,
                k,
            );
        }

        if let Some((at, _)) = &self.finishing {
            let fade = (ticks(Some(*at), now) as f64 / 16.0).min(1.0);
            canvas.tint_rect(
                0.0,
                0.0,
                f64::from(canvas.width),
                f64::from(canvas.height),
                0,
                fade,
            );
        }
    }

    /// `topScreen` for the two-screen naming (a Pokémon's nickname after a battle): `naming-top` with its
    /// bottom-right 24 × 48 pixels mirrored from the left (`hgssSymmetricDialogueArtwork`), the prompt in
    /// window 9 at DS (16, 152), and the closing fade.
    pub fn draw_top(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        artwork: &Artwork,
        now: f64,
        k: f64,
    ) {
        if let Some(image) = assets.image(&format!("{DIRECTORY}/naming-top.png")) {
            super::field::symmetric_artwork(canvas, &image, 0.0, k);
        }
        let ink = artwork.color("messageForeground", super::hgss::INK);
        super::field::dialogue_text(canvas, fonts, &self.prompt, (32.0, 304.0), ink, k);
        if let Some((at, _)) = &self.finishing {
            let fade = (ticks(Some(*at), now) as f64 / 16.0).min(1.0);
            canvas.tint_rect(0.0, 0.0, 512.0 * k, 384.0 * k, 0, fade);
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn board(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        artwork: &Artwork,
        page: Page,
        x: f64,
        y: f64,
        k: f64,
    ) {
        if let Some(image) = assets.image(&format!("{DIRECTORY}/naming-board-{}.png", page.board()))
        {
            let size = (
                f64::from(image.width) * 2.0 * k,
                f64::from(image.height) * 2.0 * k,
            );
            canvas.draw_picture(&image, (x * 2.0 * k, y * 2.0 * k), size, 1.0);
        }
        for (row, line) in page.characters().iter().enumerate() {
            for (column, c) in line.chars().enumerate() {
                if c != ' ' {
                    let at = (
                        x + 16.0 + 16.0 * column as f64,
                        y + 12.0 + 19.0 * row as f64,
                    );
                    self.character(canvas, fonts, assets, artwork, c, "keyboard", 16, at, k);
                }
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn sprite(
        &self,
        canvas: &mut Canvas,
        assets: &Assets,
        artwork: &Artwork,
        name: &str,
        (x, y): (f64, f64),
        tick: i64,
        now: f64,
        k: f64,
    ) {
        let Some(frame) = artwork.sequence(name).and_then(|s| s.frame(tick)) else {
            return;
        };
        if frame.empty {
            return;
        }
        let Some(image) = assets.image(&format!("{DIRECTORY}/{}.png", frame.image)) else {
            return;
        };
        let at = (
            (x + f64::from(frame.x)) * 2.0 * k,
            (y + f64::from(frame.y)) * 2.0 * k,
        );
        let size = (
            f64::from(image.width) * 2.0 * k,
            f64::from(image.height) * 2.0 * k,
        );
        canvas.draw_picture(&image, at, size, 1.0);
        if frame.glow
            && let Some(mask) = assets.image(&format!("{DIRECTORY}/{}-glow.png", frame.image))
        {
            // `.renderingMode(.template)`: the mask's alpha in the glow colour.
            let color = self.glow(now);
            let tinted = Image {
                width: mask.width,
                height: mask.height,
                pixels: mask
                    .pixels
                    .iter()
                    .map(|p| {
                        let a = p >> 24;
                        let c = |shift: u32| ((((color >> shift) & 255) * a + 127) / 255) << shift;
                        a << 24 | c(16) | c(8) | c(0)
                    })
                    .collect(),
            };
            canvas.draw_picture(&tinted, at, size, 1.0);
        }
    }

    /// The original system-font glyph centred in its cell, or Galmuri with the same 1-pixel shadow for Hangul.
    #[allow(clippy::too_many_arguments)]
    fn character(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        assets: &Assets,
        artwork: &Artwork,
        c: char,
        scheme: &str,
        cell: i32,
        (x, y): (f64, f64),
        k: f64,
    ) {
        if let Some(&(index, width)) = artwork.glyphs.get(&c)
            && let Some(atlas) = assets.image(&format!("{DIRECTORY}/naming-glyphs-{scheme}.png"))
        {
            let (gx, gy) = (index % 16 * 16, index / 16 * 16);
            let pixels: Vec<u32> = (gy..gy + 16)
                .flat_map(|row| (gx..gx + 16).map(move |column| (row, column)))
                .map(|(row, column)| {
                    atlas
                        .pixels
                        .get((row * atlas.width + column) as usize)
                        .copied()
                        .unwrap_or(0)
                })
                .collect();
            let offset = f64::from((cell - width) / 2);
            canvas.draw_scaled(
                &pixels,
                16,
                16,
                ((x + offset) * 2.0 * k, y * 2.0 * k),
                (32.0 * k, 32.0 * k),
                1.0,
            );
            return;
        }
        let foreground = artwork.color(&format!("{scheme}Foreground"), super::hgss::INK);
        let shadow = artwork.color(&format!("{scheme}Shadow"), 0x808080);
        let style = |color| Style::new(Face::Regular, 22.0, color);
        let line = c.to_string();
        // Centred in a cell × 16 DS box.
        let tx = x * 2.0 + (f64::from(cell) * 2.0 - fonts.width(style(foreground), &line)) / 2.0;
        let ty = y * 2.0 + (32.0 - fonts.line_height(Face::Regular, 22.0)) / 2.0;
        for (dx, dy) in [(2.0, 0.0), (0.0, 2.0), (2.0, 2.0)] {
            text::draw(
                fonts,
                canvas,
                style(shadow),
                &line,
                (tx + dx, ty + dy),
                k,
                1.0,
            );
        }
        text::draw(fonts, canvas, style(foreground), &line, (tx, ty), k, 1.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cursor_skips_like_the_original() {
        let c = Cursor {
            x: 5,
            y: 1,
            delta_x: 1,
        }
        .moved(Direction::Up, Page::Hangul);
        assert_eq!((c.x, c.y), (5, 0));
        // From a tab rightwards the SKIP cells are passed over to BACK.
        let c = c.moved(Direction::Right, Page::Hangul);
        assert_eq!((c.x, c.y), (8, 0));
        let c = c.moved(Direction::Right, Page::Hangul);
        assert_eq!((c.x, c.y), (11, 0));
        assert_eq!(locate('A', Page::Hangul), Some((Page::Latin, 0, 1)));
        assert_eq!(locate('ㄱ', Page::Latin), Some((Page::Hangul, 3, 2)));
    }

    #[test]
    fn keys_decode_to_dubeolsik_in_korean_mode() {
        assert_eq!(
            Input::decode(0x52, false, false, true),
            Some(Input::Character('ㄱ'))
        );
        assert_eq!(
            Input::decode(0x52, true, false, true),
            Some(Input::Character('ㄲ'))
        );
        assert_eq!(
            Input::decode(0x4B, false, false, true),
            Some(Input::Character('ㅏ'))
        );
        assert_eq!(
            Input::decode(0x4D, false, false, true),
            Some(Input::Character('ㅡ'))
        );
        assert_eq!(Input::decode(0x52, false, false, false), None);
        assert_eq!(
            Input::decode(0x09, true, false, false),
            Some(Input::Page { forward: false })
        );
        assert_eq!(Input::decode(0x52, false, true, true), None);
    }

    #[test]
    fn typing_and_ok_commit_after_the_fade() {
        let mut naming = Naming::new(
            String::new(),
            "",
            Gender::Male,
            7,
            Some(150),
            true,
            false,
            0.0,
        );
        for c in "ㄱㅗㄹㄷㅡ".chars() {
            naming.input(Input::Character(c), 0.0);
        }
        assert_eq!(naming.text(), "골드");
        assert_eq!(naming.input(Input::Ok, 1.0), None);
        assert_eq!(naming.tick(1.1), None);
        assert_eq!(naming.tick(1.3), Some(Outcome::Commit("골드".into())));
    }
}
