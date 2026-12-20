//! macOS `PartyPokemonSummaryView`: the HGSS summary on one DS screen per page (포켓몬 정보, 능력, 싸울 기술, and
//! Unown's 모은 모습) with the touch-screen tabs, party slots, 회복·대표 buttons and 취소. Coordinates are the macOS points.

use super::Assets;
use super::hgss::{self, Rect, WHITE};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use crate::pokemon::{Catalog, Gender, PartyPokemon};
use std::rc::Rc;

const INK: u32 = 0x5A5A6B;
const INK_SHADOW: u32 = 0xA5A5AD;
const LABEL_SHADOW: u32 = 0x4A5263;
const RAISED: u32 = 0xFF8C84;
const LOWERED: u32 = 0x7BB5FF;
const CURSOR: u32 = 0xEF2121;
const MALE: u32 = 0x317BD6;
const FEMALE: u32 = 0xEF524A;
const MARKS: u32 = 0xADB5BD;
const TAB_COVER: u32 = 0xE6EFEF;
const CANCEL_SHADOW: u32 = 0x295AA5;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Page {
    Condition,
    Stats,
    Moves,
    /// Unown only (Johto stage 6): the forms caught, after the original three pages.
    Forms,
}

const PAGES: [Page; 4] = [Page::Condition, Page::Stats, Page::Moves, Page::Forms];

/// `formPanel`: covers the stat rows and the ability box; the 7×4 grid is centred under the title.
const FORM_PANEL: Rect = Rect::new(8.0, 40.0, 284.0, 332.0);
const FORM_CELL: (f64, f64) = (38.0, 64.0);
const FORM_GRID: (f64, f64) = (8.0 + 142.0 - 3.5 * 38.0, 92.0);

/// The forms page's cell for `index` of `unown::FORMS`.
fn form_cell(index: usize) -> Rect {
    Rect::new(
        FORM_GRID.0 + (index % 7) as f64 * FORM_CELL.0,
        FORM_GRID.1 + (index / 7) as f64 * FORM_CELL.1,
        FORM_CELL.0,
        FORM_CELL.1,
    )
}

/// What a missing form's cell shows: its letter, and `!`/`?` only once A–Z are caught (dotted before).
pub fn form_mark(form: &str, letters_done: bool) -> String {
    match form {
        "question" if letters_done => "?".into(),
        "exclamation" if letters_done => "!".into(),
        f if f.len() == 1 => f.to_uppercase(),
        _ => "·".into(),
    }
}

impl Page {
    fn heading(self, language: Language) -> String {
        language.s(match self {
            Page::Condition => "포켓몬 정보",
            Page::Stats => "능력",
            Page::Moves => "싸울 기술",
            Page::Forms => "모은 모습",
        })
    }
    fn artwork(self) -> &'static str {
        match self {
            Page::Condition => "summary-info-tabs",
            Page::Stats | Page::Forms => "summary-learn-info",
            Page::Moves => "summary-moves-tabs",
        }
    }
}

pub struct MoveRow {
    pub id: u16,
    pub kind: String,
    pub name: String,
    pub pp: u8,
    pub max_pp: u8,
}

/// What the summary shows of one Pokémon, worked out on the panel's worker.
pub struct Data {
    pub dex: u32,
    /// Unown's form (`unown::file_key`).
    pub form: Option<String>,
    pub name: String,
    pub species_name: String,
    pub types: Vec<String>,
    pub nature: String,
    /// The stats the nature raises and lowers (1–5), if any.
    pub nature_effect: Option<(usize, usize)>,
    pub status: String,
    pub experience: Option<(u32, u32, f64)>,
    pub level: u32,
    pub hp: u32,
    pub stats: [u32; 6],
    pub ability: String,
    pub ability_text: String,
    pub gender: Gender,
    pub held_item: Option<String>,
    pub moves: Vec<MoveRow>,
}

impl Data {
    /// The `HGSSPokemonEntry` front sheet (Unown by its form).
    pub fn front_file(&self) -> String {
        let key = crate::battle::unown::entry_key(self.dex, self.form.as_deref());
        format!("HGSSPokemonEntry/{key}-front-male.png")
    }

    pub fn new(
        catalog: &Catalog,
        species: &str,
        level: u32,
        experience: u32,
        pokemon: &PartyPokemon,
        language: Language,
    ) -> Data {
        let english = language == Language::English;
        let entry = catalog.species(species);
        let species_name = entry.map_or_else(
            || species.to_owned(),
            |s| {
                if english {
                    s.name.clone()
                } else {
                    s.korean.clone()
                }
            },
        );
        let nature = catalog.natures.iter().find(|n| n.0 == pokemon.nature);
        let ability = entry
            .and_then(|s| s.abilities.iter().find(|a| a.0 == pokemon.ability_slot))
            .and_then(|a| catalog.abilities.iter().find(|x| x.id == a.1));
        Data {
            dex: entry.map_or(0, |s| s.dex),
            form: pokemon.unown_form.clone(),
            name: pokemon
                .nickname
                .clone()
                .unwrap_or_else(|| species_name.clone()),
            species_name,
            types: entry.map(|s| s.types.clone()).unwrap_or_default(),
            nature: nature.map_or_else(
                || language.s("기록 없음"),
                |n| if english { n.4.clone() } else { n.3.clone() },
            ),
            nature_effect: nature.filter(|n| n.1 != n.2).map(|n| (n.1, n.2)),
            status: if pokemon.hp == 0 {
                language.s("기절")
            } else {
                language.s("정상")
            },
            experience: catalog.experience(species, level, experience),
            level,
            hp: pokemon.hp,
            stats: pokemon
                .stats(catalog, species, level)
                .unwrap_or([1, 0, 0, 0, 0, 0]),
            ability: ability.map_or_else(
                || language.s("기록 없음"),
                |a| {
                    if english {
                        a.english.clone()
                    } else {
                        a.name.clone()
                    }
                },
            ),
            ability_text: ability.map_or_else(String::new, |a| {
                if english {
                    a.english_description.clone()
                } else {
                    a.description.clone()
                }
            }),
            gender: pokemon.gender(catalog, species),
            held_item: pokemon.held_item.clone(),
            moves: pokemon
                .moves
                .iter()
                .filter_map(|m| {
                    let info = catalog.move_by_id(m.id)?;
                    Some(MoveRow {
                        id: m.id,
                        kind: info.kind.clone(),
                        name: if english {
                            info.english.clone()
                        } else {
                            info.display_name.clone()
                        },
                        pp: m.pp,
                        max_pp: m.max_pp,
                    })
                })
                .collect(),
        }
    }
}

/// What a key or click asks the panel to do.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Back,
    Heal,
    ChooseActive,
    /// Show the party member at this index.
    Select(usize),
    /// Enter or a click on a move: `MoveInformationPanel` for that slot.
    Inspect(usize),
}

/// `MoveInformationPanel`'s lines, filled by the panel from the move catalog.
pub struct Inspected {
    pub name: String,
    /// None: `설명 없음`.
    pub info: Option<(String, String, String)>,
}

impl Inspected {
    /// The panel's lines for `row` (`MoveInformation.find`), worked out from the catalogs.
    pub fn new(row: &MoveRow, language: Language) -> Inspected {
        let catalog = Catalog::load();
        let infos = crate::pokemon::move_infos();
        let Some(info) =
            super::learn::Row::new(&catalog, &infos, row.id, row.pp, row.max_pp, language)
        else {
            return Inspected {
                name: row.name.clone(),
                info: None,
            };
        };
        let class = match info.damage_class.as_str() {
            "physical" => language.s("물리"),
            "special" => language.s("특수"),
            _ => language.s("변화"),
        };
        let kind = format!(
            "{} · {class}",
            crate::adventure::type_name(&info.kind, language)
        );
        let power = if info.power == 0 {
            "—".to_owned()
        } else {
            info.power.to_string()
        };
        let accuracy = info.accuracy.map_or("—".to_owned(), |a| a.to_string());
        let numbers = language.t(
            "위력 {power}   명중 {accuracy}   PP {pp}/{maxPP}",
            &[
                ("power", &power),
                ("accuracy", &accuracy),
                ("pp", &row.pp.to_string()),
                ("maxPP", &row.max_pp.to_string()),
            ],
        );
        Inspected {
            name: row.name.clone(),
            info: Some((kind, numbers, info.description)),
        }
    }
}

pub struct Summary {
    pub page: Page,
    pub move_cursor: usize,
    /// Arrow-key focus on the touch-screen buttons: 0 취소, 1 회복, 2 대표.
    pub footer: Option<usize>,
    pub is_active: bool,
    pub can_choose_active: bool,
    pub inspected: Option<Inspected>,
    /// `TrainerGame.collectedUnownForms`, for an Unown's forms page.
    pub unown_forms: Vec<String>,
    art: Vec<(String, Option<Rc<Image>>)>,
}

const ART: [&str; 3] = [
    "summary-info-tabs",
    "summary-learn-info",
    "summary-moves-tabs",
];

fn art_file(name: &str) -> String {
    match name {
        n if n.starts_with("summary-") => format!("HGSSSummaryArtwork/{n}.png"),
        n => format!("HGSSBoxArtwork/{n}.png"),
    }
}

fn type_art(kind: &str, language: Language) -> String {
    match language {
        Language::English => format!("pc-type-{kind}"),
        Language::Korean => format!("pc-type-{kind}-ko"),
    }
}

/// The pictures the summary reads for `data`, for a worker to read ahead.
pub fn files(data: &[Data], language: Language) -> Vec<String> {
    let mut names: Vec<String> = ART.iter().map(|n| art_file(n)).collect();
    names.push(art_file("pc-button"));
    names.extend([EGG_BASE.to_owned(), EGG_FRONT.to_owned()]);
    for d in data {
        names.push(d.front_file());
        let kinds = d.types.iter().chain(d.moves.iter().map(|m| &m.kind));
        names.extend(kinds.map(|k| art_file(&type_art(k, language))));
        if d.dex == crate::battle::unown::DEX {
            names.extend(
                crate::battle::unown::FORMS
                    .iter()
                    .map(|f| crate::battle::unown::icon_file(d.dex, Some(f))),
            );
        }
    }
    names.sort();
    names.dedup();
    names
}

const TABS: [Rect; 2] = [
    Rect::new(8.0, 334.0, 80.0, 46.0),
    Rect::new(102.0, 334.0, 84.0, 46.0),
];
const CANCEL: Rect = Rect::new(380.0, 330.0, 120.0, 48.0);
const HEAL: Rect = Rect::new(320.0, 288.0, 80.0, 36.0);
const REPRESENTATIVE: Rect = Rect::new(408.0, 288.0, 80.0, 36.0);
/// The stats page's ◀ and ▶ in the heading.
const ARROWS: [Rect; 2] = [
    Rect::new(440.0, 16.0, 28.0, 32.0),
    Rect::new(468.0, 16.0, 28.0, 32.0),
];

fn party_slot(index: usize) -> Rect {
    let even = index.is_multiple_of(2);
    Rect::new(
        if even { 328.0 } else { 408.0 },
        if even { 80.0 } else { 96.0 } + (index / 2) as f64 * 64.0,
        76.0,
        58.0,
    )
}

fn move_row(index: usize) -> Rect {
    Rect::new(14.0, 14.0 + index as f64 * 64.0, 248.0, 64.0)
}

#[derive(Clone, Copy, PartialEq)]
enum Align {
    Leading,
    Center,
    Trailing,
}

impl Summary {
    pub fn load(assets: &Assets, data: &[Data], language: Language, is_active: bool) -> Summary {
        let art = files(data, language)
            .into_iter()
            .map(|f| {
                let image = assets.image(&f);
                (f, image)
            })
            .collect();
        Summary {
            page: Page::Condition,
            move_cursor: 0,
            inspected: None,
            footer: None,
            is_active,
            can_choose_active: !is_active,
            unown_forms: Vec::new(),
            art,
        }
    }

    pub fn image(&self, file: &str) -> Option<&Rc<Image>> {
        self.art
            .iter()
            .find(|(f, _)| f == file)
            .and_then(|(_, i)| i.as_ref())
    }

    /// Back always works; 회복 is shown; 대표 follows its own state.
    fn footer_enabled(&self) -> [bool; 3] {
        [true, true, !self.is_active && self.can_choose_active]
    }

    /// `turnPage`: the forms page only for Unown.
    fn turn(&mut self, step: i32, data: &Data) {
        let pages: Vec<Page> = PAGES
            .into_iter()
            .filter(|&p| p != Page::Forms || data.dex == crate::battle::unown::DEX)
            .collect();
        let index = pages.iter().position(|&p| p == self.page).unwrap_or(0) as i32;
        self.page = pages[(index + step).clamp(0, pages.len() as i32 - 1) as usize];
        self.footer = None;
    }

    /// `gameKeyboard` of the summary; `party` is the party size, `current` the shown member.
    pub fn key(&mut self, key: Key, data: &Data, party: usize, current: usize) -> Option<Action> {
        if self.inspected.is_some() {
            // The panel takes every key; Enter, Esc and Back close it.
            if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                self.inspected = None;
            }
            return None;
        }
        if key == Key::Confirm
            && self.footer.is_none()
            && self.page == Page::Moves
            && self.move_cursor < data.moves.len()
        {
            return Some(Action::Inspect(self.move_cursor));
        }
        if let Some(cursor) = self.footer {
            match key {
                Key::Up => self.footer = None,
                Key::Left | Key::Right => {
                    let enabled = self.footer_enabled();
                    let order: Vec<usize> = [1, 2, 0].into_iter().filter(|&i| enabled[i]).collect();
                    let at = order.iter().position(|&i| i == cursor).unwrap_or(0) as i32;
                    let step = if key == Key::Left { -1 } else { 1 };
                    self.footer =
                        Some(order[(at + step).clamp(0, order.len() as i32 - 1) as usize]);
                }
                Key::Confirm => return self.activate(cursor),
                Key::Cancel | Key::Back => return Some(Action::Back),
                Key::Active if self.footer_enabled()[2] => return Some(Action::ChooseActive),
                Key::Heal => return Some(Action::Heal),
                _ => {}
            }
            return None;
        }
        match key {
            Key::Up | Key::Down => {
                let down = key == Key::Down;
                if self.page == Page::Moves {
                    let count = data.moves.len();
                    if down && (count == 0 || self.move_cursor + 1 == count) {
                        self.footer = Some(0);
                    } else if count > 0 {
                        self.move_cursor = if down {
                            (self.move_cursor + 1).min(count - 1)
                        } else {
                            self.move_cursor.saturating_sub(1)
                        };
                    }
                } else {
                    let next = current as i32 + if down { 1 } else { -1 };
                    if (0..party.min(6) as i32).contains(&next) {
                        return Some(Action::Select(next as usize));
                    }
                    if down && self.page == Page::Condition {
                        self.footer = Some(0);
                    }
                }
            }
            Key::Cancel | Key::Back => return Some(Action::Back),
            Key::Left => self.turn(-1, data),
            Key::Right => self.turn(1, data),
            Key::Active if self.footer_enabled()[2] => return Some(Action::ChooseActive),
            Key::Heal => return Some(Action::Heal),
            _ => {}
        }
        None
    }

    fn activate(&mut self, index: usize) -> Option<Action> {
        if !self.footer_enabled()[index] {
            return None;
        }
        Some(match index {
            0 => Action::Back,
            1 => Action::Heal,
            _ => Action::ChooseActive,
        })
    }

    /// A click at a content point.
    pub fn click(
        &mut self,
        point: (f64, f64),
        data: &Data,
        party: usize,
        current: usize,
    ) -> Option<Action> {
        if self.inspected.is_some() {
            // ponytail: any click closes the panel; macOS closes only on its 돌아가기 button.
            self.inspected = None;
            return None;
        }
        if matches!(self.page, Page::Stats | Page::Forms) {
            if ARROWS[0].contains(point) {
                self.turn(-1, data);
            } else if ARROWS[1].contains(point) {
                self.turn(1, data);
            }
            return None;
        }
        if TABS[0].contains(point) {
            self.page = Page::Condition;
            self.footer = None;
        } else if TABS[1].contains(point) {
            self.page = Page::Moves;
            self.footer = None;
        } else if let Some(i) = (0..party.min(6)).find(|&i| party_slot(i).contains(point)) {
            if i != current {
                return Some(Action::Select(i));
            }
            self.page = Page::Stats;
            self.footer = None;
        } else if HEAL.contains(point) {
            return self.activate(1);
        } else if REPRESENTATIVE.contains(point) {
            return self.activate(2);
        } else if CANCEL.contains(point) {
            return Some(Action::Back);
        } else if self.page == Page::Moves
            && let Some(i) = (0..data.moves.len()).find(|&i| move_row(i).contains(point))
        {
            self.move_cursor = i;
            self.footer = None;
            return Some(Action::Inspect(i));
        }
        None
    }

    /// `MoveInformationPanel`: 456 wide, centred, paper with a 2 pt ink frame.
    fn inspector(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let Some(inspected) = &self.inspected else {
            return;
        };
        let title = Style::new(Face::Regular, 22.0, hgss::INK);
        let small = Style::new(Face::Secondary, 18.0, hgss::INK);
        let (th, sh) = (
            fonts.line_height(title.face, title.size),
            fonts.line_height(small.face, small.size),
        );
        let mut lines: Vec<String> = Vec::new();
        match &inspected.info {
            Some((kind, numbers, description)) => {
                lines.push(kind.clone());
                lines.push(numbers.clone());
                lines.extend(text::wrap(fonts, small, description, 424.0));
            }
            None => lines.push(language.s("설명 없음")),
        }
        let back = language.s("돌아가기");
        let button_h = sh + 12.0;
        let height = 16.0 + th + 12.0 + lines.len() as f64 * (sh + 12.0) + button_h + 16.0;
        let panel = Rect::new(28.0, ((384.0 - height) / 2.0).max(0.0), 456.0, height);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 0.0, hgss::PAPER, 1.0, k);
        hgss::stroke_frame(
            canvas,
            panel,
            hgss::RADIUS_PANEL,
            0.0,
            2.0,
            hgss::INK,
            1.0,
            k,
        );
        let mut y = panel.y + 16.0;
        text::draw(
            fonts,
            canvas,
            title,
            &inspected.name,
            (panel.x + 16.0, y),
            k,
            1.0,
        );
        y += th + 12.0;
        for line in &lines {
            text::draw(fonts, canvas, small, line, (panel.x + 16.0, y), k, 1.0);
            y += sh + 12.0;
        }
        let button = Rect::new(
            panel.x + 16.0,
            y,
            fonts.width(small, &back) + 24.0,
            button_h,
        );
        hgss::stroke_frame(
            canvas,
            button,
            hgss::RADIUS_CONTROL,
            0.0,
            2.0,
            hgss::INK,
            1.0,
            k,
        );
        text::draw(
            fonts,
            canvas,
            small,
            &back,
            (button.x + 12.0, y + 6.0),
            k,
            1.0,
        );
    }

    /// `party` holds each member's (dex, hp) for the touch-screen slots; `icons` their menu icons.
    #[allow(clippy::too_many_arguments)]
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        data: &Data,
        icons: &[Option<Rc<Image>>],
        current: usize,
        k: f64,
    ) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);
        hgss::fill_rect(canvas, panel, hgss::PAPER, 1.0, k);
        self.picture(
            canvas,
            &art_file(self.page.artwork()),
            (0.0, 0.0),
            (512.0, 384.0),
            k,
        );

        let body = Style::new(Face::Regular, 22.0, WHITE);
        let heading = self.page.heading(language);
        let y = 16.0 + (32.0 - fonts.line_height(Face::Regular, 22.0)) / 2.0;
        shadowed(
            canvas,
            fonts,
            Style {
                color: WHITE,
                ..body
            },
            LABEL_SHADOW,
            &heading,
            (316.0, y),
            k,
        );
        // ponytail: the forms page keeps the ◀ ▶ too (macOS has only the keys there), so a mouse can leave it.
        if matches!(self.page, Page::Stats | Page::Forms) {
            let arrow = Style::new(Face::Secondary, 18.0, WHITE);
            for (rect, mark) in ARROWS.iter().zip(["◀", "▶"]) {
                let x = rect.x + (rect.w - fonts.width(arrow, mark)) / 2.0;
                let y = rect.y + (rect.h - fonts.line_height(arrow.face, arrow.size)) / 2.0;
                text::draw(fonts, canvas, arrow, mark, (x, y), k, 1.0);
            }
        }
        match self.page {
            Page::Condition => self.condition(canvas, fonts, language, data, k),
            Page::Stats => self.stats(canvas, fonts, language, data, k),
            Page::Moves => self.moves(canvas, fonts, language, data, k),
            Page::Forms => self.forms(canvas, fonts, language, data, k),
        }
        if !matches!(self.page, Page::Stats | Page::Forms) {
            self.touch_screen(canvas, fonts, language, icons, current, k);
        }
        self.inspector(canvas, fonts, language, k);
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

    fn picture(
        &self,
        canvas: &mut Canvas,
        file: &str,
        (x, y): (f64, f64),
        (w, h): (f64, f64),
        k: f64,
    ) {
        if let Some(image) = self.image(file) {
            canvas.draw_picture(image, (x * k, y * k), (w * k, h * k), 1.0);
        }
    }

    fn type_icon(
        &self,
        canvas: &mut Canvas,
        kind: &str,
        language: Language,
        at: (f64, f64),
        k: f64,
    ) {
        self.picture(
            canvas,
            &art_file(&type_art(kind, language)),
            at,
            (64.0, 32.0),
            k,
        );
    }

    fn condition(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        data: &Data,
        k: f64,
    ) {
        let rows: [(&str, Option<String>); 5] = [
            ("도감 No.", Some(format!("{:03}", data.dex))),
            ("이름", Some(data.species_name.clone())),
            ("타입", None),
            ("성격", Some(data.nature.clone())),
            ("상태", Some(data.status.clone())),
        ];
        for (i, (title, value)) in rows.iter().enumerate() {
            let y = 16.0 + i as f64 * 32.0;
            cell(
                canvas,
                fonts,
                &language.s(title),
                (8.0, y, 136.0, 30.0),
                Align::Leading,
                true,
                k,
            );
            match value {
                Some(value) => cell(
                    canvas,
                    fonts,
                    value,
                    (148.0, y, 136.0, 30.0),
                    Align::Leading,
                    false,
                    k,
                ),
                None => {
                    for (j, kind) in data.types.iter().enumerate() {
                        self.type_icon(
                            canvas,
                            kind,
                            language,
                            (154.0 + j as f64 * 68.0, y - 1.0),
                            k,
                        );
                    }
                }
            }
        }
        let (total, next, fraction) = data.experience.map_or_else(
            || ("—".to_owned(), "—".to_owned(), 0.0),
            |(t, n, f)| (t.to_string(), n.to_string(), f),
        );
        cell(
            canvas,
            fonts,
            &language.s("경험치"),
            (8.0, 176.0, 276.0, 30.0),
            Align::Leading,
            true,
            k,
        );
        cell(
            canvas,
            fonts,
            &total,
            (138.0, 208.0, 146.0, 30.0),
            Align::Trailing,
            false,
            k,
        );
        cell(
            canvas,
            fonts,
            &language.s("다음 레벨까지"),
            (8.0, 240.0, 276.0, 30.0),
            Align::Leading,
            true,
            k,
        );
        cell(
            canvas,
            fonts,
            &next,
            (138.0, 272.0, 146.0, 30.0),
            Align::Trailing,
            false,
            k,
        );
        bar_fill(
            canvas,
            fraction,
            (144.0, 310.0, 128.0, 4.0),
            (0x73DEFF, 0x31A5E7),
            k,
        );
    }

    fn stats(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, data: &Data, k: f64) {
        let max_hp = data.stats[0].max(1);
        cell(
            canvas,
            fonts,
            "HP",
            (40.0, 48.0, 112.0, 30.0),
            Align::Center,
            true,
            k,
        );
        let hp = format!("{}/{}", data.hp, data.stats[0]);
        cell(
            canvas,
            fonts,
            &hp,
            (156.0, 48.0, 130.0, 30.0),
            Align::Trailing,
            false,
            k,
        );
        let colors = if data.hp * 5 <= max_hp {
            (0xFF735A, 0xDE3929)
        } else if data.hp * 2 <= max_hp {
            (0xFFE742, 0xDEAD08)
        } else {
            (0x73FFAD, 0x18C652)
        };
        bar_fill(
            canvas,
            f64::from(data.hp) / f64::from(max_hp),
            (160.0, 84.0, 96.0, 6.0),
            colors,
            k,
        );
        for (i, title) in ["공격", "방어", "특수공격", "특수방어", "스피드"]
            .iter()
            .enumerate()
        {
            let stat = i + 1;
            let y = 96.0 + i as f64 * 32.0;
            let tint = match data.nature_effect {
                Some((up, _)) if up == stat => RAISED,
                Some((_, down)) if down == stat => LOWERED,
                _ => WHITE,
            };
            let style = Style::new(Face::Regular, 22.0, tint);
            let ty = y + (30.0 - fonts.line_height(style.face, style.size)) / 2.0;
            shadowed(
                canvas,
                fonts,
                style,
                LABEL_SHADOW,
                &language.s(title),
                (48.0, ty),
                k,
            );
            let value = data.stats[stat].to_string();
            cell(
                canvas,
                fonts,
                &value,
                (156.0, y, 130.0, 30.0),
                Align::Trailing,
                false,
                k,
            );
        }
        cell(
            canvas,
            fonts,
            &language.s("특성"),
            (0.0, 272.0, 132.0, 30.0),
            Align::Leading,
            true,
            k,
        );
        cell(
            canvas,
            fonts,
            &data.ability,
            (138.0, 272.0, 156.0, 30.0),
            Align::Leading,
            false,
            k,
        );
        let body = Style::new(Face::Regular, 22.0, INK);
        let line = fonts.line_height(body.face, body.size) + 6.0;
        for (i, text_line) in data.ability_text.lines().take(2).enumerate() {
            shadowed(
                canvas,
                fonts,
                body,
                INK_SHADOW,
                text_line,
                (12.0, 306.0 + i as f64 * line),
                k,
            );
        }
        self.profile_column(canvas, fonts, language, data, k);
    }

    /// 모은 모습: 7×4 cells over the stat rows; a caught form shows its icon, a missing one its letter.
    fn forms(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, data: &Data, k: f64) {
        use crate::battle::unown::{FORMS, LETTERS, icon_file};
        hgss::fill_frame(
            canvas,
            FORM_PANEL,
            hgss::RADIUS_PANEL,
            1.0,
            hgss::PAPER,
            1.0,
            k,
        );
        hgss::stroke_frame(
            canvas,
            FORM_PANEL,
            hgss::RADIUS_PANEL,
            1.0,
            4.0,
            hgss::SLATE,
            1.0,
            k,
        );
        let body = Style::new(Face::Regular, 22.0, INK);
        let count = self.unown_forms.len().to_string();
        let title = language.t(
            "{name} {count}/28",
            &[("name", &data.species_name), ("count", &count)],
        );
        let lh = fonts.line_height(body.face, body.size);
        shadowed(
            canvas,
            fonts,
            body,
            INK_SHADOW,
            &title,
            (22.0, 48.0 + (32.0 - lh) / 2.0),
            k,
        );
        let letters_done = LETTERS
            .iter()
            .all(|l| self.unown_forms.iter().any(|f| f == l));
        for (i, form) in FORMS.iter().enumerate() {
            let cell = form_cell(i);
            let inner = Rect::new(cell.x + 1.0, cell.y + 1.0, cell.w - 2.0, cell.h - 2.0);
            hgss::fill_rect(canvas, inner, INK_SHADOW, 0.12, k);
            let caught = self.unown_forms.iter().any(|f| f == form);
            if let Some(icon) = caught
                .then(|| self.image(&icon_file(data.dex, Some(form))))
                .flatten()
            {
                // 32×32 icons at ×2, centred on their drawn pixels; the transparent margin overlaps.
                let (mx, my) = drawn_centre(icon);
                let x = cell.x + cell.w / 2.0 - mx * 2.0;
                let y = cell.y + cell.h / 2.0 - my * 2.0;
                canvas.draw_picture(
                    icon,
                    (x * k, y * k),
                    (
                        f64::from(icon.width) * 2.0 * k,
                        f64::from(icon.height) * 2.0 * k,
                    ),
                    1.0,
                );
            } else {
                let mark = form_mark(form, letters_done);
                let x = cell.x + (cell.w - fonts.width(body, &mark)) / 2.0;
                let y = cell.y + (cell.h - lh) / 2.0;
                text::draw(fonts, canvas, body, &mark, (x, y), k, 0.5);
            }
        }
        self.profile_column(canvas, fonts, language, data, k);
    }

    /// The top screen's right half: name plate, level, picture, markings and held item.
    fn profile_column(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        data: &Data,
        k: f64,
    ) {
        let body = Style::new(Face::Regular, 22.0, INK);
        // Name plate: ball, name and gender over the Lv. line.
        // `HGSSBallMark(pixelScale: 2)` is 20 points, centred in its 24-point frame.
        hgss::ball_mark(canvas, (326.0, 68.0), 2.0, k);
        let lh = fonts.line_height(Face::Regular, 22.0);
        let name = Style::new(Face::Regular, 22.0, WHITE);
        shadowed(
            canvas,
            fonts,
            name,
            LABEL_SHADOW,
            &data.name,
            (354.0, 62.0 + (32.0 - lh) / 2.0),
            k,
        );
        let mark = match data.gender {
            Gender::Male => Some(("♂", MALE)),
            Gender::Female => Some(("♀", FEMALE)),
            Gender::Genderless => None,
        };
        if let Some((mark, color)) = mark {
            let style = Style::new(Face::Regular, 22.0, color);
            let x = 316.0 + 196.0 - 8.0 - fonts.width(style, mark);
            text::draw(
                fonts,
                canvas,
                style,
                mark,
                (x, 62.0 + (32.0 - lh) / 2.0),
                k,
                1.0,
            );
        }
        // `Lv.` (Galmuri9) and the level (Galmuri11) on one baseline, centred in 26 points.
        let small = Style::new(Face::Secondary, 18.0, INK);
        let level = data.level.to_string();
        let (a_small, a_body) = (
            fonts.ascent(Face::Secondary, 18.0),
            fonts.ascent(Face::Regular, 22.0),
        );
        let baseline = a_small.max(a_body);
        let height = (baseline - a_small + fonts.line_height(Face::Secondary, 18.0))
            .max(baseline - a_body + lh);
        let top = 96.0 + (26.0 - height) / 2.0;
        shadowed(
            canvas,
            fonts,
            small,
            INK_SHADOW,
            "Lv.",
            (328.0, top + baseline - a_small),
            k,
        );
        let x = 328.0 + fonts.width(small, "Lv.");
        shadowed(
            canvas,
            fonts,
            body,
            INK_SHADOW,
            &level,
            (x, top + baseline - a_body),
            k,
        );

        if let Some(sheet) = self.image(&data.front_file()) {
            let pose = sheet.crop(0, 0, 80, 80);
            canvas.draw_picture(&pose, (318.0 * k, 132.0 * k), (160.0 * k, 160.0 * k), 1.0);
        }
        let marks = Style::new(Face::Secondary, 18.0, MARKS);
        let x = 366.0 + 124.0 - fonts.width(marks, "●▲■♥★◆");
        let y = 290.0 + (20.0 - fonts.line_height(marks.face, marks.size)) / 2.0;
        text::draw(fonts, canvas, marks, "●▲■♥★◆", (x, y), k, 1.0);
        let held = Style::new(Face::Regular, 22.0, WHITE);
        shadowed(
            canvas,
            fonts,
            held,
            LABEL_SHADOW,
            &language.s("지닌 물건"),
            (328.0, 316.0 + (32.0 - lh) / 2.0),
            k,
        );
        let item = data.held_item.clone().unwrap_or_else(|| language.s("없음"));
        shadowed(
            canvas,
            fonts,
            body,
            INK_SHADOW,
            &item,
            (328.0, 352.0 + (30.0 - lh) / 2.0),
            k,
        );
    }

    fn moves(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, data: &Data, k: f64) {
        let body = Style::new(Face::Regular, 22.0, INK);
        let lh = fonts.line_height(body.face, body.size);
        for slot in 0..4 {
            let row = move_row(slot);
            let at = |x: f64, y: f64| (row.x + x, row.y + y);
            let (name, pp) = match data.moves.get(slot) {
                Some(m) => {
                    self.type_icon(canvas, &m.kind, language, at(4.0, 0.0), k);
                    (m.name.clone(), format!("{}/{}", m.pp, m.max_pp))
                }
                None => ("—".to_owned(), "--".to_owned()),
            };
            let name_y = if data.moves.get(slot).is_some() {
                2.0 + (30.0 - lh) / 2.0
            } else {
                2.0
            };
            shadowed(canvas, fonts, body, INK_SHADOW, &name, at(72.0, name_y), k);
            shadowed(canvas, fonts, body, INK_SHADOW, "PP", at(98.0, 36.0), k);
            let x = row.x + 146.0 + 92.0 - fonts.width(body, &pp);
            shadowed(
                canvas,
                fonts,
                body,
                INK_SHADOW,
                &pp,
                (x, row.y + 34.0 + (30.0 - lh) / 2.0),
                k,
            );
        }
        if self.footer.is_none() && !data.moves.is_empty() {
            hgss::stroke_rounded(canvas, move_row(self.move_cursor), 4.0, 4.0, CURSOR, k);
        }
    }

    fn touch_screen(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        icons: &[Option<Rc<Image>>],
        current: usize,
        k: f64,
    ) {
        // The app has no ribbons, so the artwork's ribbon tab is painted over.
        hgss::fill_rect(
            canvas,
            Rect::new(196.0, 332.0, 88.0, 50.0),
            TAB_COVER,
            1.0,
            k,
        );
        for (i, icon) in icons.iter().take(6).enumerate() {
            let slot = party_slot(i);
            if let Some(icon) = icon {
                let at = ((slot.x + 6.0) * k, (slot.y - 3.0) * k);
                canvas.draw_picture(icon, at, (64.0 * k, 64.0 * k), 1.0);
            }
            if i == current {
                let ring = slot.inset(-2.0);
                hgss::stroke_path(canvas, &rect_path(ring), 4.0, CURSOR, 1.0, k);
            }
        }
        let representative = if self.is_active {
            language.s("대표 중")
        } else {
            language.s("대표로")
        };
        let enabled = self.footer_enabled();
        for (index, rect, title) in [
            (1, HEAL, language.s("회복")),
            (2, REPRESENTATIVE, representative),
        ] {
            let mut layer = Canvas::new(canvas.width, canvas.height, 0);
            if let Some(button) = self.image(&art_file("pc-button")) {
                layer.draw_nine_slice(
                    button,
                    8,
                    2.0 * k,
                    (rect.x * k, rect.y * k),
                    (rect.w * k, rect.h * k),
                );
            }
            let small = Style::new(Face::Secondary, 18.0, INK);
            let x = rect.x + (rect.w - fonts.width(small, &title)) / 2.0;
            let y = rect.y + (rect.h - fonts.line_height(small.face, small.size)) / 2.0;
            shadowed(&mut layer, fonts, small, INK_SHADOW, &title, (x, y), k);
            let opacity = if enabled[index] { 1.0 } else { 0.5 };
            canvas.draw_scaled(
                &layer.pixels,
                layer.width,
                layer.height,
                (0.0, 0.0),
                (f64::from(layer.width), f64::from(layer.height)),
                opacity,
            );
            if self.footer == Some(index) {
                hgss::stroke_rounded(canvas, rect.inset(-2.0), 4.0, 4.0, CURSOR, k);
            }
        }
        let cancel = language.s("취소");
        let style = Style::new(Face::Regular, 22.0, WHITE);
        let x = CANCEL.x + (CANCEL.w - fonts.width(style, &cancel)) / 2.0;
        let y = CANCEL.y + (42.0 - fonts.line_height(style.face, style.size)) / 2.0;
        shadowed(canvas, fonts, style, CANCEL_SHADOW, &cancel, (x, y), k);
        if self.footer == Some(0) {
            hgss::stroke_rounded(
                canvas,
                Rect { h: 42.0, ..CANCEL }.inset(-2.0),
                4.0,
                4.0,
                CURSOR,
                k,
            );
        }
    }
}

fn rect_path(r: Rect) -> Vec<(f64, f64)> {
    vec![
        (r.x, r.y),
        (r.x + r.w, r.y),
        (r.x + r.w, r.y + r.h),
        (r.x, r.y + r.h),
    ]
}

/// The centre of an icon's drawn (non-transparent) pixels, in its own pixels (`drawnBounds.mid`).
fn drawn_centre(image: &Image) -> (f64, f64) {
    let (w, h) = (image.width as usize, image.height as usize);
    let (mut x0, mut y0, mut x1, mut y1) = (w, h, 0, 0);
    for (i, p) in image.pixels.iter().enumerate() {
        if p >> 24 != 0 {
            let (x, y) = (i % w.max(1), i / w.max(1));
            (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x + 1), y1.max(y + 1));
        }
    }
    if x1 <= x0 {
        return (w as f64 / 2.0, h as f64 / 2.0);
    }
    ((x0 + x1) as f64 / 2.0, (y0 + y1) as f64 / 2.0)
}

pub const EGG_BASE: &str = "HGSSSummaryArtwork/summary-base.png";
pub const EGG_FRONT: &str = "HGSSEggArtwork/egg-front.png";
/// The egg memo's 돌아가기.
pub const EGG_BACK: Rect = Rect {
    x: 336.0,
    y: 324.0,
    w: 160.0,
    h: 44.0,
};

/// `HGSSEggSummaryView`: an egg shows only the trainer memo, with the Egg Watch line (`watch`) on the paper's
/// rows, its name plate and picture on the right, and 돌아가기 selected. Any key or a click on 돌아가기 closes it.
pub fn draw_egg(
    canvas: &mut Canvas,
    fonts: &Fonts,
    assets: &Assets,
    language: Language,
    watch: &str,
    k: f64,
) {
    let full = Rect::new(0.0, 0.0, 512.0, 384.0);
    hgss::fill_rect(canvas, full, hgss::PAPER, 1.0, k);
    if let Some(base) = assets.image(EGG_BASE) {
        canvas.draw_picture(&base, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
    }
    let light = Style::new(Face::Regular, 22.0, WHITE);
    let ink = Style::new(Face::Regular, 22.0, INK);
    let line_h = fonts.line_height(Face::Regular, 22.0);
    let centred = |top: f64| top + (32.0 - line_h) / 2.0;
    let heading = language.s("트레이너 메모");
    shadowed(
        canvas,
        fonts,
        light,
        LABEL_SHADOW,
        &heading,
        (316.0, centred(16.0)),
        k,
    );
    let mut memo = vec![
        language.s("라운지에서 받은 알."),
        String::new(),
        language.s("“알 상태 관찰”"),
    ];
    memo.extend(watch.split('\n').map(str::to_owned));
    // Each row's text sits on one of the paper's dotted lines (DS y 39, 55, 71…).
    for (i, line) in memo.iter().enumerate() {
        let bottom = 48.0 + 32.0 * (i as f64 + 1.0);
        shadowed(
            canvas,
            fonts,
            ink,
            INK_SHADOW,
            line,
            (18.0, bottom - line_h),
            k,
        );
    }
    shadowed(
        canvas,
        fonts,
        light,
        LABEL_SHADOW,
        &language.s("알"),
        (324.0, centred(62.0)),
        k,
    );
    if let Some(sheet) = assets.image(EGG_FRONT) {
        // Two 80 × 80 frames side by side; the memo shows the first.
        let frame = sheet.crop(0, 0, sheet.height, sheet.height);
        canvas.draw_picture(&frame, (318.0 * k, 132.0 * k), (160.0 * k, 160.0 * k), 1.0);
    }
    hgss::button(
        canvas,
        fonts,
        &language.s("돌아가기"),
        EGG_BACK,
        hgss::ButtonState::Selected,
        false,
        k,
    );
}

/// Text with the HGSS 2-point drop shadow.
fn shadowed(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    shadow: u32,
    text: &str,
    (x, y): (f64, f64),
    k: f64,
) {
    text::draw(
        fonts,
        canvas,
        Style {
            color: shadow,
            ..style
        },
        text,
        (x + 2.0, y + 2.0),
        k,
        1.0,
    );
    text::draw(fonts, canvas, style, text, (x, y), k, 1.0);
}

/// `cell`: a label 8 points in from its frame's side, centred vertically; light cells are white on the dark bands.
#[allow(clippy::too_many_arguments)]
fn cell(
    canvas: &mut Canvas,
    fonts: &Fonts,
    text: &str,
    (x, y, w, h): (f64, f64, f64, f64),
    align: Align,
    light: bool,
    k: f64,
) {
    let (color, shadow) = if light {
        (WHITE, LABEL_SHADOW)
    } else {
        (INK, INK_SHADOW)
    };
    let style = Style::new(Face::Regular, 22.0, color);
    let width = fonts.width(style, text);
    let tx = match align {
        Align::Leading => x + 8.0,
        Align::Center => x + (w - width) / 2.0,
        Align::Trailing => x + w - 8.0 - width,
    };
    let ty = y + (h - fonts.line_height(style.face, style.size)) / 2.0;
    shadowed(canvas, fonts, style, shadow, text, (tx, ty), k);
}

/// `barFill`: rounded up to 2-point steps, a 2-point lighter top row over the main colour.
fn bar_fill(
    canvas: &mut Canvas,
    ratio: f64,
    (x, y, w, h): (f64, f64, f64, f64),
    (top, main): (u32, u32),
    k: f64,
) {
    let ratio = ratio.clamp(0.0, 1.0);
    if ratio <= 0.0 {
        return;
    }
    let width = ((w / 2.0 * ratio).ceil() * 2.0).max(2.0);
    hgss::fill_rect(canvas, Rect::new(x, y, width, 2.0), top, 1.0, k);
    hgss::fill_rect(canvas, Rect::new(x, y + 2.0, width, h - 2.0), main, 1.0, k);
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `MoveInformationPanel` for Scratch: the type and class, then the numbers.
    #[test]
    fn a_move_opens_its_information() {
        let row = MoveRow {
            id: 10,
            kind: "normal".into(),
            name: "할퀴기".into(),
            pp: 30,
            max_pp: 35,
        };
        let inspected = Inspected::new(&row, Language::Korean);
        let (kind, numbers, description) = inspected.info.expect("Scratch is in the catalog");
        assert_eq!(kind, "노말 · 물리");
        assert_eq!(numbers, "위력 40   명중 100   PP 30/35");
        assert!(!description.is_empty());
    }

    /// Unown's summary adds 모은 모습 after 싸울 기술; a caught form draws its own icon, a missing one its letter.
    #[test]
    fn the_egg_memo_draws_the_watch_line() {
        let (fonts, assets) = (
            crate::ui::reference::fonts(),
            crate::ui::reference::assets(),
        );
        let mut blank = Canvas::new(512, 384, 0);
        draw_egg(
            &mut blank,
            &fonts,
            &Assets::preloaded(Vec::new()),
            Language::Korean,
            "",
            1.0,
        );
        let mut canvas = Canvas::new(512, 384, 0);
        let line = "무엇이 태어날까?\n아직 태어나려면\n멀었다.";
        draw_egg(&mut canvas, &fonts, &assets, Language::Korean, line, 1.0);
        assert!(canvas.pixels != blank.pixels);
        crate::ui::reference::save("summary-egg", &canvas);
    }

    #[test]
    fn unown_turns_to_the_forms_page_and_draws_the_caught_forms() {
        let (fonts, assets) = (
            crate::ui::reference::fonts(),
            crate::ui::reference::assets(),
        );
        let ko = Language::Korean;
        let catalog = Catalog::load();
        let id = "00000000-0000-0000-0000-0000000000FF".to_owned();
        let Some(mut unown) = PartyPokemon::new(&catalog, "Unown", 5, id.clone(), 8) else {
            panic!("Unown is in the catalog")
        };
        unown.unown_form = Some("k".into());
        let data = Data::new(&catalog, "Unown", 5, 500, &unown, ko);
        assert_eq!(data.front_file(), "HGSSPokemonEntry/201-k-front-male.png");
        let Some(pidgey) = PartyPokemon::new(&catalog, "Pidgey", 5, id, 8) else {
            panic!()
        };
        let other = Data::new(&catalog, "Pidgey", 5, 500, &pidgey, ko);
        let mut screen = Summary::load(&assets, std::slice::from_ref(&data), ko, true);
        screen.page = Page::Moves;
        screen.key(Key::Right, &other, 1, 0);
        assert_eq!(screen.page, Page::Moves);
        screen.key(Key::Right, &data, 1, 0);
        assert_eq!(screen.page, Page::Forms);
        screen.key(Key::Right, &data, 1, 0);
        assert_eq!(screen.page, Page::Forms);
        screen.key(Key::Left, &data, 1, 0);
        assert_eq!(screen.page, Page::Moves);

        assert_eq!(form_mark("k", false), "K");
        assert_eq!(form_mark("question", false), "·");
        assert_eq!(form_mark("question", true), "?");
        assert_eq!(form_mark("exclamation", true), "!");

        screen.page = Page::Forms;
        screen.unown_forms = vec!["k".into()];
        let mut canvas = Canvas::new(512, 384, 0);
        screen.draw(&mut canvas, &fonts, ko, &data, &[], 0, 1.0);
        crate::ui::reference::save("summary-forms", &canvas);
        let cell = |i: usize| {
            let r = form_cell(i);
            (r.y as usize + 2..(r.y + r.h) as usize - 2)
                .flat_map(|y| (r.x as usize + 2..(r.x + r.w) as usize - 2).map(move |x| (x, y)))
                .map(|(x, y)| canvas.pixels[y * 512 + x])
                .collect::<Vec<u32>>()
        };
        // K (index 10) is the caught icon, J and L its neighbours' letters.
        assert_ne!(cell(10), cell(9));
        assert_ne!(cell(10), cell(11));
        assert!(form_cell(27).y + form_cell(27).h <= FORM_PANEL.y + FORM_PANEL.h);
    }
}
