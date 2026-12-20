//! macOS `StarterBriefcaseView` with Johto on (`StarterBriefcaseView+Cases`, `StarterCaseScene`, `StarterDexCard`):
//! choose the Kanto or Johto case, it opens, pick one of its three balls, then the chosen Pokémon over a white
//! circle with "함께하기" / "다시 고르기". Times are seconds on the caller's clock. The case plates come from
//! `CasePictures`; without them (no private-assets) the scene is a flat ground, as on macOS.

use super::Assets;
use super::hgss::{
    self, BUTTON_BLUE, ButtonState, INK, PAPER, RADIUS_CONTROL, RADIUS_PANEL, Rect, SLATE, WHITE,
};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::briefcase::{
    self as case, BALL_LIFT, BALL_SEAT, BALL_SIZE, Candidate, OPEN_LOOPS, Opening, Phase, Place,
    Plate, REGIONS, Region, Selection, reveal_fraction,
};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use std::collections::HashMap;
use std::rc::Rc;

const PANEL_FILL: u32 = 0xFAFCFA;
const NAME_RED: u32 = 0xC73829;
const PROMPT_GOLD: u32 = 0xE8A308;
/// `HGSS.badgeCase` (0.13, 0.17, 0.33).
pub const BADGE_CASE: u32 = 0x212B54;
/// `HGSS.StarterCase` tokens.
pub const CASE_RING: u32 = 0xFFE378;
pub const BALL_RING: u32 = 0x9EF25C;
const DEX_CHIP: u32 = 0x298C3D;

pub fn species_name(language: Language, species: &str) -> String {
    match (language, species) {
        (Language::Korean, "Bulbasaur") => "이상해씨".into(),
        (Language::Korean, "Charmander") => "파이리".into(),
        (Language::Korean, "Squirtle") => "꼬부기".into(),
        (Language::Korean, "Chikorita") => "치코리타".into(),
        (Language::Korean, "Cyndaquil") => "브케인".into(),
        (Language::Korean, "Totodile") => "리아코".into(),
        // Any other species (an evolution, a capture) from the catalog (117 KB, parsed in about a millisecond).
        (Language::Korean, other) => crate::pokemon::Catalog::load()
            .species(other)
            .map_or_else(|| other.to_owned(), |s| s.korean.clone()),
        (_, other) => other.into(),
    }
}

/// `HGSS.typeColor` for the starters' types.
fn type_color(kind: &str) -> u32 {
    match kind {
        "grass" => 0x4A8229,
        "poison" => 0x8F458F,
        "fire" => 0xB54A29,
        "water" => 0x406EB0,
        _ => 0x78735C,
    }
}

/// The plates, the capture ball and the PC hand, read once from `Assets` (missing ones stay missing).
#[derive(Default)]
pub struct CasePictures {
    images: HashMap<String, Rc<Image>>,
}

impl CasePictures {
    /// Every picture the case screens draw (the Red reward reads its own through `Assets`).
    pub fn paths() -> Vec<String> {
        let mut paths = vec![case::plate_path(Plate::Choose, Region::Kanto)];
        for region in REGIONS {
            for kind in [Plate::Opening, Plate::Open] {
                paths.push(case::plate_path(kind, region));
            }
        }
        paths.extend([case::BALL_PATH.to_owned(), case::HAND_PATH.to_owned()]);
        paths
    }

    pub fn load(assets: &Assets) -> CasePictures {
        let images = Self::paths()
            .into_iter()
            .filter_map(|path| assets.image(&path).map(|image| (path, image)))
            .collect();
        CasePictures { images }
    }

    pub fn get(&self, path: &str) -> Option<&Image> {
        self.images.get(path).map(Rc::as_ref)
    }
}

/// One plate in `rect` (points), or its flat stand-in.
pub(super) fn draw_plate(
    canvas: &mut Canvas,
    image: Option<&Image>,
    kind: Plate,
    (x, y, w, h): (f64, f64, f64, f64),
    k: f64,
) {
    match image {
        Some(image) => canvas.draw_picture(image, (x * k, y * k), (w * k, h * k), 1.0),
        None => canvas.fill_rect(
            x.max(0.0) * k,
            y.max(0.0) * k,
            (x + w).min(512.0) * k,
            (y + h).min(384.0) * k,
            case::plate_fallback(kind),
        ),
    }
}

/// `StarterBallRow`: three balls on their loops; the selected one lifts with a ring under it.
#[allow(clippy::too_many_arguments)]
pub(super) fn ball_row(
    canvas: &mut Canvas,
    ball: Option<&Image>,
    loops: &[(f64, f64); 3],
    selected: Option<usize>,
    appear: [f64; 3],
    motion: f64,
    reduced_motion: bool,
    k: f64,
) {
    if let Some(i) = selected.filter(|&i| i < 3) {
        let (x, y) = loops[i];
        // Under the ball's lower edge, at the same distance on every screen.
        let centre = (x, y - BALL_SEAT - BALL_LIFT + 26.0);
        case::ring(canvas, centre, (72.0, 20.0), BALL_RING, None, k);
    }
    // Back balls first so the nearer (lower) ball overlaps them.
    let mut order = [0, 1, 2];
    order.sort_by(|a, b| loops[*a].1.total_cmp(&loops[*b].1));
    for i in order {
        let shown = appear[i];
        if shown <= 0.0 {
            continue;
        }
        let is_selected = selected == Some(i);
        let (tilt, bob) = case::ball_motion(motion, is_selected, reduced_motion);
        let pop = (shown * std::f64::consts::PI).sin() * 6.0; // a small hop as it appears
        let lift = if is_selected { BALL_LIFT + bob } else { 0.0 } + pop;
        let (cx, cy) = (loops[i].0, loops[i].1 - BALL_SEAT - lift);
        let half = BALL_SIZE / 2.0;
        match ball {
            Some(image) => canvas.draw_affine(
                image,
                ((cx - half) * k, (cy - half) * k),
                (BALL_SIZE * k, BALL_SIZE * k),
                (1.0, 1.0),
                tilt,
                (cx * k, cy * k),
                (shown * 2.0).min(1.0),
            ),
            // Without the extracted sprite the app-drawn ball stands in (shown once half faded in).
            None if shown >= 0.25 => {
                let place = Place {
                    scale: 2.0 * k,
                    x: cx * k,
                    y: cy * k,
                };
                case::draw_ball(canvas, place, 0.0, 0.0, tilt);
            }
            None => {}
        }
    }
}

const KEYCAPS: [&str; 6] = ["←", "→", "↑", "↓", "Enter", "Esc"];

fn keycap_width(label: &str) -> f64 {
    match label {
        "Enter" => 64.0,
        "Esc" => 44.0,
        _ => 24.0,
    }
}

/// `HGSSKeycap`: a small blue framed key with a white arrow (2-point pixels) or word.
fn keycap(canvas: &mut Canvas, fonts: &Fonts, label: &str, (x, cy): (f64, f64), k: f64) {
    const LEFT: [&str; 6] = ["..X...", ".XX...", "XXXXXX", "XXXXXX", ".XX...", "..X..."];
    const UP: [&str; 6] = ["..XX..", ".XXXX.", "XXXXXX", "..XX..", "..XX..", "..XX.."];
    let rect = Rect::new(x, cy - 12.0, keycap_width(label), 24.0);
    hgss::fill_frame(canvas, rect, RADIUS_CONTROL, 0.0, BUTTON_BLUE, 1.0, k);
    hgss::fill_rect(
        canvas,
        Rect::new(rect.x + 2.0, rect.y + 2.0, rect.w - 4.0, 8.0),
        WHITE,
        0.2,
        k,
    );
    hgss::stroke_frame(
        canvas,
        rect.inset(1.0),
        RADIUS_CONTROL,
        0.0,
        2.0,
        INK,
        1.0,
        k,
    );
    let cell = |row: usize, column: usize| -> bool {
        let pick = |rows: &[&str; 6], r: usize, c: usize| rows[r].as_bytes()[c] == b'X';
        match label {
            "←" => pick(&LEFT, row, column),
            "→" => pick(&LEFT, row, 5 - column),
            "↑" => pick(&UP, row, column),
            _ => pick(&UP, 5 - row, column),
        }
    };
    if label.chars().count() == 1 {
        let (ox, oy) = (rect.x + 6.0, rect.y + 6.0);
        for row in 0..6 {
            for column in 0..6 {
                if cell(row, column) {
                    let pixel =
                        Rect::new(ox + column as f64 * 2.0, oy + row as f64 * 2.0, 2.0, 2.0);
                    hgss::fill_rect(canvas, pixel, WHITE, 1.0, k);
                }
            }
        }
    } else {
        let style = Style::medium(18.0, WHITE);
        let tx = rect.x + (rect.w - fonts.width(style, label)) / 2.0;
        let ty = cy - fonts.line_height(style.face, style.size) / 2.0;
        text::draw(fonts, canvas, style, label, (tx, ty), k, 1.0);
    }
}

/// `HGSSKeyHint`: the ←, →, ↑, ↓, Enter and Esc words as keycaps, the rest as text, centred on `cy`.
pub(super) fn key_hint(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    hint: &str,
    (x, cy): (f64, f64),
    k: f64,
) {
    let mut at = x;
    for word in hint.split(' ').filter(|w| !w.is_empty()) {
        if KEYCAPS.contains(&word) {
            keycap(canvas, fonts, word, (at, cy), k);
            at += keycap_width(word) + 4.0 + 4.0;
        } else {
            let y = cy - fonts.line_height(style.face, style.size) / 2.0;
            text::draw(fonts, canvas, style, word, (at, y), k, 1.0);
            at += fonts.width(style, word) + 4.0;
        }
    }
}

/// `HGSSPromptBar(keycaps: true)` at the panel's bottom (4 points of padding); returns the back button.
pub(super) fn prompt_bar(
    canvas: &mut Canvas,
    fonts: &Fonts,
    hint: &str,
    back_title: &str,
    back_selected: bool,
    k: f64,
) -> Rect {
    let width = hgss::button_width(fonts, back_title);
    let back = Rect::new(508.0 - width, 336.0, width, 44.0);
    let bar = Rect::new(4.0, back.y, back.x - 8.0 - 4.0, 44.0);
    hgss::fill_frame(canvas, bar, RADIUS_PANEL, 1.0, WHITE, 1.0, k);
    hgss::stroke_frame(canvas, bar, RADIUS_CONTROL, 1.0, 4.0, PROMPT_GOLD, 1.0, k);
    let style = Style::medium(18.0, INK);
    key_hint(canvas, fonts, style, hint, (bar.x + 8.0, bar.y + 22.0), k);
    let state = if back_selected {
        ButtonState::Selected
    } else {
        ButtonState::Normal
    };
    hgss::button(canvas, fonts, back_title, back, state, false, k);
    back
}

/// `StarterRegionLabel`: both regions, the open one highlighted, at the top left.
fn region_label(canvas: &mut Canvas, fonts: &Fonts, language: Language, current: Region, k: f64) {
    let style = Style::new(Face::Secondary, 18.0, INK);
    let item_h = fonts.line_height(style.face, style.size) + 4.0;
    let titles: Vec<String> = REGIONS.iter().map(|r| language.s(r.title())).collect();
    let widths: Vec<f64> = titles
        .iter()
        .map(|t| fonts.width(style, t) + 16.0)
        .collect();
    let outer = Rect::new(8.0, 8.0, widths.iter().sum::<f64>() + 4.0, item_h + 4.0);
    hgss::fill_frame(canvas, outer, RADIUS_PANEL, 0.0, WHITE, 1.0, k);
    hgss::stroke_frame(
        canvas,
        outer.inset(1.0),
        RADIUS_PANEL,
        0.0,
        2.0,
        BADGE_CASE,
        1.0,
        k,
    );
    let mut x = outer.x + 2.0;
    for ((region, title), w) in REGIONS.iter().zip(&titles).zip(&widths) {
        let open = *region == current;
        if open {
            let item = Rect::new(x, outer.y + 2.0, *w, item_h);
            hgss::fill_frame(canvas, item, RADIUS_CONTROL, 0.0, BADGE_CASE, 1.0, k);
        }
        let ink = if open { WHITE } else { INK };
        text::draw(
            fonts,
            canvas,
            Style {
                color: ink,
                ..style
            },
            title,
            (x + 8.0, outer.y + 4.0),
            k,
            1.0,
        );
        x += w;
    }
}

/// `StarterDexCard`: number, name, category, types, size and the entry, at the top right.
fn dex_card(canvas: &mut Canvas, fonts: &Fonts, language: Language, c: Candidate, k: f64) {
    let width = 352.0;
    let (x, y) = (512.0 - 8.0 - width, 8.0);
    let inner = width - 16.0;
    let secondary = Style::new(Face::Secondary, 18.0, INK);
    let body = Style::new(Face::Regular, 22.0, INK);
    let entry_style = Style::new(Face::Regular, 12.0, INK);
    let lh = |s: Style| fonts.line_height(s.face, s.size);
    let dex = case::dex_entry(c.species);
    let lines = dex.map_or_else(Vec::new, |(_, _, entry)| {
        text::wrap(fonts, entry_style, &language.s(entry), inner)
    });
    let row1 = lh(body).max(lh(secondary));
    let row = lh(secondary);
    let mut height = 6.0 + row1 + 4.0 + row + 4.0 + row + 6.0;
    if !lines.is_empty() {
        height += 4.0 + 1.0 + 4.0 + lines.len() as f64 * (lh(entry_style) + 2.0) - 2.0;
    }
    let card = Rect::new(x, y, width, height);
    hgss::fill_frame(canvas, card, RADIUS_PANEL, 0.0, WHITE, 0.96, k);
    hgss::stroke_frame(
        canvas,
        card.inset(1.0),
        RADIUS_PANEL,
        0.0,
        2.0,
        BADGE_CASE,
        1.0,
        k,
    );

    let left = x + 8.0;
    let mut top = y + 6.0;
    // No.152 chip and the name.
    let number = format!("No.{:03}", c.dex);
    let chip = Rect::new(
        left,
        top + (row1 - row) / 2.0,
        fonts.width(secondary, &number) + 12.0,
        row,
    );
    hgss::fill_frame(canvas, chip, RADIUS_CONTROL, 0.0, DEX_CHIP, 1.0, k);
    let white = Style {
        color: WHITE,
        ..secondary
    };
    text::draw(
        fonts,
        canvas,
        white,
        &number,
        (chip.x + 6.0, chip.y),
        k,
        1.0,
    );
    let name = species_name(language, c.species);
    let name_y = top + (row1 - lh(body)) / 2.0;
    text::draw(
        fonts,
        canvas,
        body,
        &name,
        (chip.x + chip.w + 8.0, name_y),
        k,
        1.0,
    );
    top += row1 + 4.0;
    text::draw(
        fonts,
        canvas,
        secondary,
        &language.s(c.classification()),
        (left, top),
        k,
        1.0,
    );
    top += row + 4.0;
    // Type chips, then the size on the right.
    let mut chip_x = left;
    for kind in c.types {
        let title = crate::adventure::type_name(kind, language);
        let w = fonts.width(white, &title) + 12.0;
        hgss::fill_frame(
            canvas,
            Rect::new(chip_x, top, w, row),
            RADIUS_CONTROL,
            0.0,
            type_color(kind),
            1.0,
            k,
        );
        text::draw(fonts, canvas, white, &title, (chip_x + 6.0, top), k, 1.0);
        chip_x += w + 8.0;
    }
    if let Some((height_dm, weight_hg, _)) = dex {
        let size = format!(
            "{:.1}m · {:.1}kg",
            f64::from(height_dm) / 10.0,
            f64::from(weight_hg) / 10.0
        );
        let sx = left + inner - fonts.width(secondary, &size);
        text::draw(fonts, canvas, secondary, &size, (sx, top), k, 1.0);
    }
    top += row + 4.0;
    if lines.is_empty() {
        return;
    }
    hgss::fill_rect(canvas, Rect::new(left, top, inner, 1.0), SLATE, 1.0, k);
    top += 1.0 + 4.0;
    for line in &lines {
        text::draw(fonts, canvas, entry_style, line, (left, top), k, 1.0);
        top += lh(entry_style) + 2.0;
    }
}

pub struct StarterScreen {
    pub selection: Selection,
    pub reduced_motion: bool,
    pub pictures: CasePictures,
    /// When the preview appeared (its reveal plays from here).
    scene_start: f64,
    /// When the case or ball under the cursor last changed; the wobble and the hand's bob restart then.
    motion_start: f64,
    failure: Option<String>,
    /// Inside the case, ↓ moves the cursor to 돌아가기 (the mouse's way back).
    back_focused: bool,
    back: Rect,
    buttons: [Rect; 2],
}

impl StarterScreen {
    pub fn new(reduced_motion: bool, now: f64) -> StarterScreen {
        StarterScreen {
            selection: Selection::default(),
            reduced_motion,
            pictures: CasePictures::default(),
            scene_start: now,
            motion_start: now,
            failure: None,
            back_focused: false,
            back: Rect::new(0.0, 0.0, 0.0, 0.0),
            buttons: [Rect::new(0.0, 0.0, 0.0, 0.0); 2],
        }
    }

    fn transitioning(&self) -> bool {
        matches!(self.selection.phase, Phase::Opening | Phase::Closing)
    }

    /// Ends an opening or closing whose time is up (macOS's sleep task).
    pub fn settle(&mut self, now: f64) {
        if self.transitioning()
            && now - self.selection.transition_started_at >= Opening::duration(self.reduced_motion)
        {
            self.selection.skip_transition();
        }
    }

    /// Something moves: the hand, the case opening or closing, the selected ball, the preview's reveal, or the
    /// half-second wait before "함께하기".
    pub fn animating(&self, now: f64) -> bool {
        match self.selection.phase {
            Phase::Opening | Phase::Closing => true,
            Phase::ChoosingCase | Phase::Choosing => !self.reduced_motion,
            Phase::Preview => {
                (!self.reduced_motion && now - self.scene_start < 0.3)
                    || !self.selection.can_confirm(now)
            }
            Phase::Submitting => false,
        }
    }

    /// Esc on the case choice leaves the screen (the panel closes); everywhere else the screen uses it.
    pub fn leaves_on(&self, key: Key) -> bool {
        key == Key::Cancel && self.selection.phase == Phase::ChoosingCase
    }

    /// The chosen species could not be kept (the save failed): back to the preview with a message.
    pub fn rejected(&mut self, language: Language) {
        self.selection.rejected();
        self.failure = Some(language.s("지금은 선택할 수 없어요. 다시 시도해 주세요."));
    }

    /// The panel closed: it opens again on the case choice with the same case and ball under the cursor.
    pub fn reopen(&mut self) {
        self.selection.reopen();
        self.failure = None;
        self.back_focused = false;
    }

    fn select_case(&mut self, index: i32, now: f64) {
        let before = (self.selection.region_index, self.selection.index);
        self.selection.move_case(index);
        if (self.selection.region_index, self.selection.index) != before {
            self.motion_start = now;
        }
    }

    fn select(&mut self, index: i32, now: f64) {
        self.back_focused = false;
        let before = self.selection.index;
        self.selection.move_to(index);
        if self.selection.index != before {
            self.motion_start = now;
        }
    }

    fn preview(&mut self, now: f64) {
        if self.selection.phase == Phase::Choosing {
            self.selection.preview(now);
            self.scene_start = now;
        }
    }

    fn back(&mut self) {
        self.selection.back();
        self.failure = None;
    }

    fn close_case(&mut self, now: f64) {
        self.back_focused = false;
        self.selection.close_case(now);
    }

    /// Returns the species once the choice is confirmed.
    pub fn key(&mut self, key: Key, now: f64) -> Option<&'static str> {
        self.settle(now);
        let (region, index) = (
            self.selection.region_index as i32,
            self.selection.index as i32,
        );
        match (self.selection.phase, key) {
            (Phase::ChoosingCase, Key::Left) => self.select_case(region - 1, now),
            (Phase::ChoosingCase, Key::Right) => self.select_case(region + 1, now),
            (Phase::ChoosingCase, Key::Number(n)) if (1..=REGIONS.len() as i32).contains(&n) => {
                self.select_case(n - 1, now)
            }
            (Phase::ChoosingCase, Key::Confirm) => self.selection.open_case(now),
            // Input waits for the scene; Enter jumps to its last frame.
            (Phase::Opening | Phase::Closing, Key::Confirm) => self.selection.skip_transition(),
            (Phase::Choosing, Key::Left) => self.select(index - 1, now),
            (Phase::Choosing, Key::Right) => self.select(index + 1, now),
            (Phase::Choosing, Key::Number(n)) if (1..=3).contains(&n) => self.select(n - 1, now),
            (Phase::Choosing, Key::Down) => self.back_focused = true,
            (Phase::Choosing, Key::Up) => self.back_focused = false,
            (Phase::Choosing, Key::Confirm) if self.back_focused => self.close_case(now),
            (Phase::Choosing, Key::Confirm) => self.preview(now),
            (Phase::Choosing, Key::Cancel | Key::Back | Key::Menu) => self.close_case(now),
            (Phase::Preview, Key::Confirm) if self.selection.confirmation == 1 => self.back(),
            (Phase::Preview, Key::Confirm) => return self.selection.confirm(now),
            (Phase::Preview, Key::Cancel | Key::Back) => self.back(),
            (Phase::Preview, Key::Left) => self.selection.move_confirmation(0),
            (Phase::Preview, Key::Right) => self.selection.move_confirmation(1),
            _ => {}
        }
        None
    }

    /// Hover moves the cursor; a click opens a case, opens a ball, presses 돌아가기 or a preview button.
    pub fn pointer(&mut self, (x, y): (f64, f64), click: bool, now: f64) -> Option<&'static str> {
        self.settle(now);
        match self.selection.phase {
            Phase::ChoosingCase => {
                let hit = REGIONS.iter().position(|&region| {
                    let (l, t, w, h) = case::case_footprint(region);
                    x >= l && x < l + w && y >= t && y < t + h
                })?;
                self.select_case(hit as i32, now);
                if click {
                    self.selection.open_case(now);
                }
            }
            Phase::Choosing => {
                if click && self.back.contains((x, y)) {
                    self.close_case(now);
                    return None;
                }
                let half = BALL_SIZE / 2.0;
                let hit = OPEN_LOOPS.iter().position(|&(lx, ly)| {
                    (x - lx).abs() <= half && (y - (ly - BALL_SEAT)).abs() <= half
                })?;
                self.select(hit as i32, now);
                if click {
                    self.preview(now);
                }
            }
            Phase::Preview if click => {
                if self.buttons[0].contains((x, y)) && self.selection.can_confirm(now) {
                    self.selection.move_confirmation(0);
                    return self.selection.confirm(now);
                }
                if self.buttons[1].contains((x, y)) {
                    self.back();
                }
            }
            _ => {}
        }
        None
    }

    /// The 512×384 screen. `sprites` are the open case's three front pictures (80×80), drawn at 176 points.
    pub fn draw(
        &mut self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        sprites: &[Option<&Image>; 3],
        language: Language,
        now: f64,
        k: f64,
    ) {
        self.settle(now);
        hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), PAPER, 1.0, k);
        match self.selection.phase {
            Phase::Preview | Phase::Submitting => {
                self.draw_preview(canvas, fonts, sprites, language, now, k)
            }
            _ => self.draw_cases(canvas, fonts, language, now, k),
        }
    }

    /// The current frame of the case scene.
    pub fn frame(&self, now: f64) -> Opening {
        let elapsed = now - self.selection.transition_started_at;
        let reduced = self.reduced_motion;
        match self.selection.phase {
            Phase::ChoosingCase => Opening::REST,
            Phase::Opening => Opening::frame(elapsed, reduced),
            Phase::Closing => Opening::frame(Opening::duration(reduced) - elapsed, reduced),
            _ => Opening::FINISHED,
        }
    }

    fn draw_cases(
        &mut self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        now: f64,
        k: f64,
    ) {
        let region = self.selection.region();
        let frame = self.frame(now);
        let motion = now - self.motion_start;
        let plate = |kind| self.pictures.get(&case::plate_path(kind, region));
        if frame.plate == Plate::Choose {
            draw_plate(
                canvas,
                plate(Plate::Choose),
                Plate::Choose,
                frame.choose_plate_rect(region),
                k,
            );
        } else {
            draw_plate(
                canvas,
                plate(frame.plate),
                frame.plate,
                (0.0, 0.0, 512.0, 384.0),
                k,
            );
        }
        let phase = self.selection.phase;
        if phase == Phase::ChoosingCase {
            // A full ring on the grass; the part behind the case is cut away so it passes behind it.
            let (l, t, w, h) = case::case_footprint(region);
            let cut = Some((l + 8.0, t, w - 16.0, h));
            case::ring(
                canvas,
                case::case_base(region),
                (232.0, 72.0),
                CASE_RING,
                cut,
                k,
            );
            // The HGSS PC box hand at 3×, its fingertip on the case's top edge, lifting off and back.
            if let Some(hand) = self.pictures.get(case::HAND_PATH) {
                let (tx, ty) = case::case_top(region);
                let bob = if !self.reduced_motion && (motion * std::f64::consts::TAU).sin() > 0.0 {
                    -2.0
                } else {
                    0.0
                };
                let (cx, cy) = (tx + 25.5, ty - 22.5 + bob);
                canvas.draw_picture(
                    hand,
                    ((cx - 48.0) * k, (cy - 48.0) * k),
                    (96.0 * k, 96.0 * k),
                    1.0,
                );
            }
        } else if frame.plate == Plate::Open {
            let selected = (phase == Phase::Choosing).then_some(self.selection.index);
            let ball = self.pictures.get(case::BALL_PATH);
            ball_row(
                canvas,
                ball,
                &OPEN_LOOPS,
                selected,
                frame.balls,
                motion,
                self.reduced_motion,
                k,
            );
        }
        case::bloom(canvas, frame.bloom, k);
        match phase {
            Phase::ChoosingCase => self.case_question(canvas, fonts, language, k),
            Phase::Choosing => {
                region_label(canvas, fonts, language, region, k);
                dex_card(canvas, fonts, language, self.selection.candidate(), k);
                self.back = prompt_bar(
                    canvas,
                    fonts,
                    &language.s("← → 고르기 · Enter 볼 열기"),
                    &language.s("돌아가기"),
                    self.back_focused,
                    k,
                );
            }
            _ => {}
        }
    }

    /// The bottom window of the case choice, edge to edge.
    fn case_question(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        hgss::fill_rect(canvas, Rect::new(0.0, 284.0, 512.0, 100.0), SLATE, 1.0, k);
        let panel = Rect::new(4.0, 288.0, 504.0, 92.0);
        hgss::fill_frame(canvas, panel, RADIUS_PANEL, 0.0, PANEL_FILL, 1.0, k);
        hgss::stroke_frame(
            canvas,
            panel.inset(1.0),
            RADIUS_PANEL,
            0.0,
            2.0,
            INK,
            1.0,
            k,
        );
        let line_height = fonts.line_height(Face::Regular, 20.0);
        let hint_height = fonts.line_height(Face::Secondary, 18.0).max(24.0);
        let y = panel.y + ((panel.h - (line_height + 8.0 + hint_height)) / 2.0).round();
        let message = language.s("어느 가방을 열까요?");
        text::draw(
            fonts,
            canvas,
            Style::medium(20.0, INK),
            &message,
            (24.0, y),
            k,
            1.0,
        );
        let hint = language.s("← → 가방 고르기 · Enter 열기");
        let style = Style::new(Face::Secondary, 18.0, INK);
        key_hint(
            canvas,
            fonts,
            style,
            &hint,
            (24.0, y + line_height + 8.0 + hint_height / 2.0),
            k,
        );
    }

    fn draw_preview(
        &mut self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        sprites: &[Option<&Image>; 3],
        language: Language,
        now: f64,
        k: f64,
    ) {
        let scene_height = 264.0;
        // The open plate in a 512×264 frame, bottom-aligned and clipped; a white circle and the front picture.
        let region = self.selection.region();
        let open = self.pictures.get(&case::plate_path(Plate::Open, region));
        draw_plate(
            canvas,
            open,
            Plate::Open,
            (0.0, scene_height - 384.0, 512.0, 384.0),
            k,
        );
        hgss::fill_rect(
            canvas,
            Rect::new(0.0, scene_height, 512.0, 384.0 - scene_height),
            PAPER,
            1.0,
            k,
        );
        canvas.fill_circle(256.0 * k, 146.0 * k, 108.0 * k, WHITE);
        let candidate = self.selection.candidate();
        if let Some(sprite) = sprites[self.selection.index.min(2)] {
            canvas.draw_picture(sprite, (168.0 * k, 58.0 * k), (176.0 * k, 176.0 * k), 1.0);
        } else {
            let style = Style::new(Face::Secondary, 18.0, INK);
            let name = species_name(language, candidate.species);
            let at = (256.0 - fonts.width(style, &name) / 2.0, 136.0);
            text::draw(fonts, canvas, style, &name, at, k, 1.0);
        }
        // The reveal uncovers the scene from the bottom in four steps of 71 points.
        let visible = 284.0 * reveal_fraction(now - self.scene_start, self.reduced_motion);
        let hidden = (scene_height - visible).max(0.0);
        if hidden > 0.0 {
            hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, hidden), PAPER, 1.0, k);
        }
        self.dialogue(canvas, fonts, language, scene_height, now, k);
    }

    fn dialogue(
        &mut self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        top: f64,
        now: f64,
        k: f64,
    ) {
        hgss::fill_rect(
            canvas,
            Rect::new(0.0, top, 512.0, 384.0 - top),
            SLATE,
            1.0,
            k,
        );
        let panel = Rect::new(4.0, top + 4.0, 504.0, 112.0);
        hgss::fill_frame(canvas, panel, RADIUS_PANEL, 0.0, PANEL_FILL, 1.0, k);
        hgss::stroke_frame(
            canvas,
            panel.inset(1.0),
            RADIUS_PANEL,
            0.0,
            2.0,
            INK,
            1.0,
            k,
        );

        let line = Style::medium(20.0, INK);
        let message = self
            .failure
            .clone()
            .unwrap_or_else(|| language.s("이 포켓몬으로 하겠습니까?"));
        let x = 24.0;
        let line_height = |face, size| fonts.line_height(face, size);
        let candidate = self.selection.candidate();
        let title = format!(
            "{}  {}",
            language.s(candidate.classification()),
            species_name(language, candidate.species)
        );
        let height =
            line_height(Face::Regular, 18.0) + 3.0 + line_height(Face::Regular, 20.0) + 3.0 + 44.0;
        let y = panel.y + ((panel.h - height) / 2.0).round();
        text::draw(
            fonts,
            canvas,
            Style::medium(18.0, NAME_RED),
            &title,
            (x, y),
            k,
            1.0,
        );
        let y2 = y + line_height(Face::Regular, 18.0) + 3.0;
        text::draw(fonts, canvas, line, &message, (x, y2), k, 1.0);
        let row = y2 + line_height(Face::Regular, 20.0) + 3.0;
        let ready = self.selection.can_confirm(now);
        let labels = [
            language.s(if ready {
                "함께하기"
            } else {
                "잠시만요"
            }),
            language.s("다시 고르기"),
        ];
        let mut bx = x;
        for (i, label) in labels.iter().enumerate() {
            let rect = Rect::new(bx, row, hgss::button_width(fonts, label), 44.0);
            let state = if i == 0 && !ready {
                ButtonState::Disabled
            } else if self.selection.confirmation == i {
                ButtonState::Selected
            } else {
                ButtonState::Normal
            };
            hgss::button(canvas, fonts, label, rect, state, false, k);
            self.buttons[i] = rect;
            bx += rect.w + 12.0;
        }
        let cancel = language.s("Esc/B 취소");
        let small = Style::new(Face::Regular, 12.0, INK);
        let cy = row + ((44.0 - line_height(Face::Regular, 12.0)) / 2.0).round();
        let cx = 488.0 - fonts.width(small, &cancel);
        text::draw(fonts, canvas, small, &cancel, (cx, cy), k, 1.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ui::reference;

    fn assets() -> Assets {
        // A folder of converted plates (PNG) for renders; the repo checkout holds WebP only, so the default
        // draws the fallback ground.
        std::env::var_os("POKEAILDAY_STARTER_ASSETS")
            .map_or_else(reference::assets, |root| Assets::new(root.into()))
    }

    /// `StarterCaseTests.eachOfTheSixStartersCanBeChosen` through the screen's keys: open a case, Enter skips
    /// the opening, Esc closes it again, reopen, the cursor stayed, then 함께하기 after the half-second gate.
    #[test]
    fn each_starter_by_keyboard_after_closing_once() {
        for (case_index, ball, species) in [
            (0, 0, "Bulbasaur"),
            (0, 2, "Squirtle"),
            (1, 1, "Cyndaquil"),
            (1, 2, "Totodile"),
        ] {
            let mut screen = StarterScreen::new(false, 0.0);
            for _ in 0..case_index {
                screen.key(Key::Right, 0.0);
            }
            screen.key(Key::Confirm, 0.0);
            assert_eq!(screen.selection.phase, Phase::Opening);
            assert!(screen.animating(0.1));
            screen.key(Key::Confirm, 0.1);
            assert_eq!(screen.selection.phase, Phase::Choosing);
            screen.key(Key::Right, 0.2);
            screen.key(Key::Right, 0.2);
            screen.key(
                if case_index == 0 {
                    Key::Cancel
                } else {
                    Key::Menu
                },
                0.3,
            );
            assert_eq!(screen.selection.phase, Phase::Closing);
            assert!(!screen.leaves_on(Key::Cancel));
            screen.key(Key::Confirm, 0.4);
            assert_eq!(screen.selection.phase, Phase::ChoosingCase);
            assert!(
                screen.leaves_on(Key::Cancel),
                "Esc on the case choice closes the panel"
            );
            screen.key(Key::Confirm, 1.0);
            screen.key(Key::Confirm, 1.0);
            screen.key(Key::Left, 1.0);
            screen.key(Key::Left, 1.0);
            for _ in 0..ball {
                screen.key(Key::Right, 1.0);
            }
            screen.key(Key::Confirm, 2.0);
            assert_eq!(screen.key(Key::Confirm, 2.1), None, "the input gate");
            assert_eq!(screen.key(Key::Confirm, 2.5), Some(species));
        }
    }

    /// The opening ends by itself after its duration (macOS's sleep task); ↓ Enter is 돌아가기; reopening keeps
    /// the cursor; reduced motion opens in 0.25 s and holds still.
    #[test]
    fn transitions_end_on_time_and_reopen_keeps_the_cursor() {
        let mut screen = StarterScreen::new(false, 0.0);
        screen.key(Key::Number(2), 0.0);
        screen.key(Key::Confirm, 0.0);
        screen.settle(1.5);
        assert_eq!(screen.selection.phase, Phase::Opening);
        screen.settle(1.6);
        assert_eq!(screen.selection.phase, Phase::Choosing);
        screen.key(Key::Number(3), 1.7);
        screen.key(Key::Down, 1.7);
        screen.key(Key::Confirm, 1.8);
        assert_eq!(screen.selection.phase, Phase::Closing);
        screen.settle(3.5);
        assert_eq!(screen.selection.phase, Phase::ChoosingCase);
        screen.key(Key::Confirm, 4.0);
        screen.reopen();
        assert_eq!(
            (
                screen.selection.phase,
                screen.selection.region(),
                screen.selection.index
            ),
            (Phase::ChoosingCase, Region::Johto, 2)
        );

        let mut still = StarterScreen::new(true, 0.0);
        assert!(
            !still.animating(0.0),
            "reduced motion: no frame timer on the case choice"
        );
        still.key(Key::Confirm, 0.0);
        assert!(still.animating(0.1));
        still.settle(0.25);
        assert_eq!(still.selection.phase, Phase::Choosing);
        assert!(!still.animating(0.3));
    }

    /// `theMousePathReachesEveryStep`: a case, 돌아가기, the other case, a ball, then 함께하기.
    #[test]
    fn the_mouse_path_reaches_every_step() {
        let fonts = reference::fonts();
        let mut screen = StarterScreen::new(true, 0.0);
        let mut canvas = Canvas::new(512, 384, 0);
        let centre = |r| {
            let (x, y, w, h) = case::case_footprint(r);
            (x + w / 2.0, y + h / 2.0)
        };
        screen.pointer(centre(Region::Johto), true, 0.0);
        screen.key(Key::Confirm, 0.0);
        screen.draw(&mut canvas, &fonts, &[None; 3], Language::Korean, 0.1, 1.0);
        screen.pointer((480.0, 362.0), true, 0.2); // 돌아가기
        assert_eq!(screen.selection.phase, Phase::Closing);
        screen.key(Key::Confirm, 0.2);
        screen.pointer(centre(Region::Kanto), true, 0.3);
        screen.key(Key::Confirm, 0.3);
        let (x, y) = OPEN_LOOPS[2];
        screen.pointer((x, y - BALL_SEAT), true, 0.4);
        assert_eq!(screen.selection.phase, Phase::Preview);
        screen.draw(&mut canvas, &fonts, &[None; 3], Language::Korean, 1.0, 1.0);
        let button = screen.buttons[0];
        let species = screen.pointer((button.x + 4.0, button.y + 4.0), true, 1.0);
        assert_eq!(species, Some("Squirtle"));
    }

    /// Every phase draws in both languages; without plates the scene is the flat ground (macOS
    /// `missingPlatesDrawTheFallback`). With POKEAILDAY_MACOS_REFERENCE set, the frames are saved there as PNG.
    #[test]
    fn every_phase_draws_and_falls_back_without_plates() {
        let fonts = reference::fonts();
        let assets = assets();
        for language in [Language::Korean, Language::English] {
            let suffix = if language == Language::Korean {
                "ko"
            } else {
                "en"
            };
            for region in 0..2 {
                let mut screen = StarterScreen::new(false, 0.0);
                screen.pictures = CasePictures::load(&assets);
                let plated = screen
                    .pictures
                    .get(&case::plate_path(Plate::Choose, Region::Kanto))
                    .is_some();
                screen.key(Key::Number(region + 1), 0.0);
                let mut shots = vec![(0.5, "choose".to_owned())];
                let open = 1.0;
                for t in [0.2f64, 0.6, 0.8, 0.85, 1.0, 1.15, 1.25, 1.4] {
                    shots.push((open + t, format!("opening-{}", (t * 100.0).round())));
                }
                shots.push((open + 2.0, "open".to_owned()));
                for (now, name) in shots {
                    if name.starts_with("opening") && screen.selection.phase == Phase::ChoosingCase
                    {
                        screen.key(Key::Confirm, open);
                    }
                    let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
                    screen.draw(&mut canvas, &fonts, &[None; 3], language, now, 1.0);
                    if !plated && name == "choose" {
                        assert_eq!(
                            canvas.pixels[512 * 20 + 200],
                            0xFF00_0000 | case::plate_fallback(Plate::Choose)
                        );
                    }
                    reference::save(&format!("starter-case-{name}-{region}-{suffix}"), &canvas);
                }
                screen.key(Key::Right, 4.0);
                screen.key(Key::Confirm, 4.0);
                let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
                screen.draw(&mut canvas, &fonts, &[None; 3], language, 5.0, 1.0);
                reference::save(&format!("starter-case-confirm-{region}-{suffix}"), &canvas);
            }
        }
    }

    /// The desktop invitation with the two cases (the briefcase when the picture is missing).
    #[test]
    fn invitation_shows_the_two_cases() {
        let fonts = reference::fonts();
        let assets = assets();
        let cases = assets.image(case::INVITATION_PATH);
        for k in [1.0, 2.0] {
            let canvas = crate::ui::invitation::draw_with(
                &fonts,
                Language::Korean,
                cases.as_deref(),
                1.0,
                false,
                k,
            );
            assert_eq!(canvas.width, (180.0 * k) as u32);
            let mut backed = Canvas::new(canvas.width, canvas.height, 0xFF1F1F1F);
            for (target, source) in backed.pixels.iter_mut().zip(&canvas.pixels) {
                *target = crate::canvas::over(*source, *target);
            }
            reference::save(&format!("starter-invitation-cases-{k}x"), &backed);
        }
    }
}
