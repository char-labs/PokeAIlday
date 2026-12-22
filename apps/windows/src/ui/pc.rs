//! `HGSSPCStorageView`: the HGSS Pokémon Storage System on both screens, drawn from overlay 14's artwork
//! (`HGSSBoxArtwork`) at 2× DS pixels. Top: the info panel; bottom: the wallpapered box, the party tray and the hand.

use super::hangul::HangulComposer;
use super::hgss::{self, Rect};
use super::keys::Key;
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use crate::pokemon::Gender;
use crate::storage::{BOX_COUNT, COLUMNS, Location, NAME_LIMIT, SLOTS_PER_BOX};

/// HGSS window text (palette dark gray), its shadow and the box cream.
const TEXT: u32 = 0x5A5A6B;
const SHADOW: u32 = 0xA5A5AD;
const CREAM: u32 = 0xFFF7DE;
const MALE: u32 = 0x317BD6;
const FEMALE: u32 = 0xEF524A;
const SELECTED_SHADOW: u32 = 0xBD525A;
const WHITE: u32 = 0xFFFFFF;
const SELECTION: u32 = 0xFF1010;
const FRAME_GREY: u32 = 0xA5A59C;
const PARTY: usize = 6;
const ROWS: usize = SLOTS_PER_BOX / COLUMNS;
/// `HGSS.Fit.tight`.
const TIGHT: f64 = 0.6;

/// One Pokémon as the PC shows it.
#[derive(Clone, Debug, PartialEq)]
pub struct Mon {
    pub id: String,
    pub dex: u32,
    /// Unown's form (`unown::file_key`).
    pub form: Option<String>,
    /// Nickname or species name.
    pub name: String,
    pub species_name: String,
    pub gender: Gender,
    pub types: Vec<String>,
    pub level: u32,
    pub nature: String,
    pub ability: String,
    pub item: Option<String>,
    pub moves: Vec<String>,
    pub fainted: bool,
    pub shiny: bool,
    pub holds_exp_share: bool,
}

impl Mon {
    /// `markedName`: a shiny one carries a star.
    fn marked_name(&self) -> String {
        if self.shiny {
            format!("★ {}", self.name)
        } else {
            self.name.clone()
        }
    }
}

/// The save's party and boxes, rebuilt after every change.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Snapshot {
    pub party: Vec<Mon>,
    /// `BOX_COUNT` boxes of `SLOTS_PER_BOX` places, as each would come out (rested).
    pub boxes: Vec<Vec<Option<Mon>>>,
    pub names: Vec<String>,
    pub wallpapers: Vec<u8>,
    pub current: usize,
    /// Each box's own name, empty for the default (the rename field starts with it).
    pub custom_names: Vec<String>,
    /// The Lounge egg takes the tray place after the last Pokémon.
    pub egg: bool,
}

impl Snapshot {
    pub fn at(&self, location: Location) -> Option<&Mon> {
        match location {
            Location::Party(i) => self.party.get(i),
            Location::Box(b, s) => self.boxes.get(b)?.get(s)?.as_ref(),
        }
    }
}

/// A storage change for the save (`apply`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Op {
    Move(Location, Location),
    Withdraw(usize, usize),
    Deposit(usize, usize),
    Release(Location),
    SelectBox(usize),
    RenameBox(usize, String),
    Wallpaper(usize, u8),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Apply(Op),
    /// `onNickname`: the naming screen for this Pokémon.
    Nickname(String),
    Close,
}

/// `bar` is the bottom button row (0 party, 1 exit); `Close` is the open tray's button.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Focus {
    Slot(usize),
    Party(usize),
    Header,
    Bar(usize),
    Close,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Overlay {
    Menu(usize),
    Release(usize),
    BoxList(usize),
    BoxMenu(usize),
    Wallpaper(usize),
    Rename,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MenuItem {
    Move,
    Withdraw,
    Deposit,
    Nickname,
    Release,
    Cancel,
}

const BOX_ACTIONS: [&str; 4] = ["점프", "벽지", "이름", "그만두기"];

pub struct Pc {
    pub snapshot: Snapshot,
    pub focus: Focus,
    held: Option<Location>,
    overlay: Option<Overlay>,
    notice: Option<String>,
    /// HGSS shows "{X} was released." and, after a press, "Bye-bye, {X}!".
    next_notice: Option<String>,
    /// The place whose icon is shrinking away and when it started (seconds on the panel clock).
    releasing: Option<(Location, f64)>,
    /// HGSS keeps the party tray hidden until "지닌 포켓몬".
    party_open: bool,
    rename: HangulComposer,
    /// What a pending change does once the save took it.
    pending: Option<Op>,
    pictures: super::Assets,
}

// MARK: Layout (2× DS pixels)

/// Box slot centres = ov14_021F864C hitbox centres (DS x 24+24c, y 52+24r).
pub fn slot_center(slot: usize) -> (f64, f64) {
    (
        48.0 + 48.0 * (slot % COLUMNS) as f64,
        104.0 + 48.0 * (slot / COLUMNS) as f64,
    )
}

const TRAY: (f64, f64) = (336.0, 96.0);
pub fn party_center(index: usize) -> (f64, f64) {
    let (left, row) = (index.is_multiple_of(2), (index / 2) as f64);
    (
        if left { 385.0 } else { 464.0 },
        if left { 137.0 } else { 153.0 } + 64.0 * row,
    )
}
const CLOSE_CENTER: (f64, f64) = (424.0, 353.0);
/// The cream middle grows by 12 DS rows with the bottom edge anchored.
const MESSAGE_Y: f64 = 298.0 - 24.0;
const MESSAGE_FRAME_TOP: f64 = MESSAGE_Y + 20.0;
const BAR: [Rect; 2] = [
    Rect::new(4.0, 336.0, 176.0, 48.0),
    Rect::new(380.0, 336.0, 128.0, 48.0),
];
const TAB_CENTER: (f64, f64) = (168.0, 56.0);
const MENU_X: f64 = 336.0;
const MENU_WIDTH: f64 = 176.0;

/// The box or party place under a point (24 pt = half a 48 pt cell), party only while the tray is open.
pub fn place_at((x, y): (f64, f64), party_open: bool) -> Option<Focus> {
    let near = |(cx, cy): (f64, f64)| (cx - x).abs() <= 24.0 && (cy - y).abs() <= 24.0;
    if party_open {
        if let Some(i) = (0..PARTY).find(|&i| near(party_center(i))) {
            return Some(Focus::Party(i));
        }
        if x >= TRAY.0 {
            return None;
        }
    }
    (0..SLOTS_PER_BOX)
        .find(|&s| near(slot_center(s)))
        .map(Focus::Slot)
}

/// 4×4 wallpaper picker: rows are Scenery 1–3 and Etc.; arrows wrap inside the row or column.
pub fn move_wallpaper(index: usize, key: Key) -> usize {
    let (row, column) = (index / 4, index % 4);
    match key {
        Key::Left => row * 4 + (column + 3) % 4,
        Key::Right => row * 4 + (column + 1) % 4,
        Key::Up => (row + 3) % 4 * 4 + column,
        Key::Down => (row + 1) % 4 * 4 + column,
        _ => index,
    }
}

/// Grid ↔ name tab above and the bottom button row below; with the tray open the grid's right edge leads into the
/// two staggered party columns and their "돌아간다" button. `Some(step)` turns the box from the tab.
pub fn move_focus(focus: Focus, key: Key, party_open: bool) -> (Focus, Option<i32>) {
    let last = (ROWS - 1) * COLUMNS;
    let next = match (focus, key) {
        (Focus::Slot(s), Key::Up) => {
            if s < COLUMNS {
                Focus::Header
            } else {
                Focus::Slot(s - COLUMNS)
            }
        }
        (Focus::Slot(s), Key::Down) if s < last => Focus::Slot(s + COLUMNS),
        (Focus::Slot(_), Key::Down) if party_open => focus,
        (Focus::Slot(s), Key::Down) => Focus::Bar((s % COLUMNS) * 2 / COLUMNS),
        (Focus::Slot(s), Key::Left) if s.is_multiple_of(COLUMNS) => focus,
        (Focus::Slot(s), Key::Left) => Focus::Slot(s - 1),
        (Focus::Slot(s), Key::Right) if s % COLUMNS != COLUMNS - 1 => Focus::Slot(s + 1),
        (Focus::Slot(s), Key::Right) if party_open => Focus::Party((s / COLUMNS).min(2) * 2),
        (Focus::Party(i), Key::Up) if i < 2 => Focus::Header,
        (Focus::Party(i), Key::Up) => Focus::Party(i - 2),
        (Focus::Party(i), Key::Down) if i >= PARTY - 2 => Focus::Close,
        (Focus::Party(i), Key::Down) => Focus::Party(i + 2),
        (Focus::Party(i), Key::Left) if i % 2 == 1 => Focus::Party(i - 1),
        (Focus::Party(i), Key::Left) => Focus::Slot((i / 2).min(ROWS - 1) * COLUMNS + COLUMNS - 1),
        (Focus::Party(i), Key::Right) if i.is_multiple_of(2) => Focus::Party(i + 1),
        (Focus::Header, Key::Down) => Focus::Slot(0),
        (Focus::Header, Key::Left) => return (focus, Some(-1)),
        (Focus::Header, Key::Right) => return (focus, Some(1)),
        (Focus::Bar(i), Key::Up) => Focus::Slot(last + i * (COLUMNS - 1)),
        (Focus::Bar(_), Key::Left) => Focus::Bar(0),
        (Focus::Bar(_), Key::Right) => Focus::Bar(1),
        (Focus::Close, Key::Up) => Focus::Party(PARTY - 2),
        (Focus::Close, Key::Left) => Focus::Slot(last + COLUMNS - 1),
        _ => focus,
    };
    (next, None)
}

/// Box release animation (PL box.narc NANR 22, seq 1): 2 frames at full size, then 1/16 smaller every 6 frames;
/// None once it is over.
pub fn release_sixteenths(seconds: f64) -> Option<u32> {
    let frame = (seconds * 60.0).floor() as i64;
    if frame < 2 {
        return Some(16);
    }
    let steps = (frame - 2) / 6 + 1;
    (steps <= 16).then(|| 16 - steps as u32)
}

pub fn wallpaper_art(index: usize) -> String {
    format!("pc-wallpaper-{index:02}")
}

fn wallpaper_name(index: usize) -> &'static str {
    match index {
        0 => "숲",
        1 => "시티",
        2 => "사막",
        3 => "사바나",
        4 => "바위산",
        5 => "화산",
        6 => "눈",
        7 => "동굴",
        8 => "해변",
        9 => "해저",
        10 => "강",
        11 => "하늘",
        12 => "포켓몬센터",
        13 => "머신",
        14 => "체크",
        _ => "심플",
    }
}

fn art(name: &str) -> String {
    format!("HGSSBoxArtwork/{name}.png")
}

fn icon_file(m: &Mon) -> String {
    crate::battle::unown::icon_file(m.dex, m.form.as_deref())
}

fn front_file(m: &Mon) -> String {
    let shiny = if m.shiny { "-shiny" } else { "" };
    let key = crate::battle::unown::entry_key(m.dex, m.form.as_deref());
    format!("HGSSPokemonEntry/{key}-front-male{shiny}.png")
}

/// The pictures the PC reads on its worker: the box art and every shown Pokémon's icon and front sprite.
pub fn files(snapshot: &Snapshot) -> Vec<String> {
    let mut names: Vec<String> = [
        "pc-info-panel",
        "pc-moves-paper",
        "pc-box-frame",
        "pc-arrow-left",
        "pc-arrow-right",
        "pc-party-tray",
        "pc-button",
        "pc-button-selected",
        "pc-hand-open",
        "pc-hand-grab",
        "pc-hand-shadow",
        "pc-message",
    ]
    .iter()
    .map(|n| art(n))
    .collect();
    names.extend((0..16).map(|i| art(&wallpaper_art(i))));
    if snapshot.egg {
        names.push(super::party::EGG_ICON.into());
    }
    let mons = snapshot
        .party
        .iter()
        .chain(snapshot.boxes.iter().flatten().flatten());
    for m in mons {
        names.push(icon_file(m));
        names.push(front_file(m));
        for t in &m.types {
            names.push(art(&format!("pc-type-{t}")));
            names.push(art(&format!("pc-type-{t}-ko")));
        }
    }
    names.sort();
    names.dedup();
    names
}

impl Pc {
    pub fn new(snapshot: Snapshot, pictures: super::Assets) -> Pc {
        Pc {
            snapshot,
            focus: Focus::Slot(0),
            held: None,
            overlay: None,
            notice: None,
            next_notice: None,
            releasing: None,
            party_open: false,
            rename: HangulComposer::new("", NAME_LIMIT),
            pending: None,
            pictures,
        }
    }

    fn current(&self) -> usize {
        self.snapshot.current
    }

    pub fn focused_location(&self) -> Option<Location> {
        match self.focus {
            Focus::Slot(s) => Some(Location::Box(self.current(), s)),
            Focus::Party(i) => Some(Location::Party(i)),
            _ => None,
        }
    }

    fn focused_pokemon(&self) -> Option<&Mon> {
        if let Some(m) = self.held.and_then(|h| self.snapshot.at(h)) {
            return Some(m);
        }
        self.focused_location().and_then(|l| self.snapshot.at(l))
    }

    pub fn menu_items(&self) -> [MenuItem; 5] {
        let second = if matches!(self.focus, Focus::Party(_)) {
            MenuItem::Deposit
        } else {
            MenuItem::Withdraw
        };
        [
            MenuItem::Move,
            second,
            MenuItem::Nickname,
            MenuItem::Release,
            MenuItem::Cancel,
        ]
    }

    fn title(item: MenuItem) -> &'static str {
        match item {
            MenuItem::Move => "이동",
            MenuItem::Withdraw => "데려가기",
            MenuItem::Deposit => "맡기기",
            MenuItem::Nickname => "이름 바꾸기",
            MenuItem::Release => "놓아주기",
            MenuItem::Cancel => "그만두기",
        }
    }

    pub fn is_renaming(&self) -> bool {
        self.overlay == Some(Overlay::Rename)
    }

    pub fn is_releasing(&self) -> bool {
        self.releasing.is_some()
    }

    /// Message window text; HGSS shows no window while browsing or holding.
    pub fn prompt(&self, language: Language) -> String {
        if let Some(n) = &self.notice {
            return n.clone();
        }
        let name = |m: &Mon| m.name.clone();
        match self.overlay {
            Some(Overlay::Release(_)) => {
                if let Some(m) = self.focused_pokemon() {
                    return language
                        .t("정말 {pokemon|을/를} 놓아줄까요?", &[("pokemon", &name(m))]);
                }
            }
            Some(Overlay::BoxList(_)) => return language.s("어느 박스로 갈까요?"),
            Some(Overlay::BoxMenu(_)) => {
                let b = &self.snapshot.names[self.current()];
                return language.t("{box}에서 무엇을 할까요?", &[("box", b)]);
            }
            Some(Overlay::Wallpaper(i)) => {
                let w = language.s(wallpaper_name(i));
                return language.t("어느 벽지로 할까요? {wallpaper}", &[("wallpaper", &w)]);
            }
            Some(Overlay::Rename) => {
                return language.s("박스 이름을 입력해 주세요. 비우면 기본 이름으로 돌아가요.");
            }
            Some(Overlay::Menu(_)) => {
                if let Some(m) = self.focused_pokemon() {
                    return language.t("{pokemon|을/를} 어떻게 할까요?", &[("pokemon", &name(m))]);
                }
            }
            None => {}
        }
        language.s("포켓몬을 선택해 주세요.")
    }

    fn clear_notice(&mut self) {
        self.notice = None;
        self.next_notice = None;
    }

    fn apply(&mut self, op: Op) -> Option<Action> {
        self.pending = Some(op.clone());
        Some(Action::Apply(op))
    }

    /// The save took (Ok) or refused (Err, the refusal line) the pending change.
    pub fn applied(&mut self, result: Result<Snapshot, String>, language: Language) {
        let pending = self.pending.take();
        let snapshot = match result {
            Ok(s) => s,
            Err(line) => {
                self.notice = Some(line);
                return;
            }
        };
        let released = match &pending {
            Some(Op::Release(location)) => self.snapshot.at(*location).map(|m| m.name.clone()),
            _ => None,
        };
        self.snapshot = snapshot;
        match pending {
            Some(Op::Move(..)) => self.held = None,
            Some(Op::SelectBox(_)) if matches!(self.focus, Focus::Header) => {}
            Some(Op::Release(_)) => {
                if let Some(name) = released {
                    self.notice =
                        Some(language.t("{pokemon|을/를} 놓아주었다.", &[("pokemon", &name)]));
                    self.next_notice = Some(language.t("잘 가, {name}!", &[("name", &name)]));
                }
            }
            _ => {}
        }
    }

    /// Enter or a click on the focused place.
    fn activate(&mut self) -> Option<Action> {
        self.clear_notice();
        self.overlay = None;
        let location = self.focused_location()?;
        if let Some(source) = self.held {
            let target = match location {
                Location::Party(i) if i >= self.snapshot.party.len() => {
                    Location::Party(self.snapshot.party.len())
                }
                other => other,
            };
            return self.apply(Op::Move(source, target));
        }
        if self.snapshot.at(location).is_some() {
            self.overlay = Some(Overlay::Menu(0));
        }
        None
    }

    /// HGSS refuses (last Pokémon, a held Exp. Share) before asking.
    fn release_refusal(&self, location: Location) -> Option<crate::storage::Rejection> {
        use crate::storage::Rejection;
        let m = self.snapshot.at(location)?;
        if m.holds_exp_share {
            return Some(Rejection::HoldsExpShare);
        }
        if let Location::Party(i) = location {
            let party = &self.snapshot.party;
            let others_fight = party.iter().enumerate().any(|(j, p)| j != i && !p.fainted);
            if party.len() <= 1 || !(m.fainted || others_fight) {
                return Some(Rejection::LastHealthy);
            }
        }
        None
    }

    fn perform(&mut self, item: MenuItem, language: Language) -> Option<Action> {
        self.overlay = None;
        let location = self.focused_location()?;
        let id = self.snapshot.at(location)?.id.clone();
        match item {
            MenuItem::Move => {
                self.held = Some(location);
                // Unlike HGSS, moving a boxed Pokémon opens the party tray with the hand on the first free place
                // (the last one when full), so it can go straight into the party (2026-11-25 user request).
                if matches!(location, Location::Box(..)) && !self.party_open {
                    self.party_open = true;
                    self.focus = Focus::Party(self.snapshot.party.len().min(PARTY - 1));
                }
                None
            }
            MenuItem::Withdraw => match location {
                Location::Box(b, s) => self.apply(Op::Withdraw(b, s)),
                Location::Party(_) => None,
            },
            MenuItem::Deposit => match location {
                Location::Party(i) => self.apply(Op::Deposit(i, self.current())),
                Location::Box(..) => None,
            },
            MenuItem::Nickname => Some(Action::Nickname(id)),
            MenuItem::Release => {
                if let Some(refusal) = self.release_refusal(location) {
                    self.notice = Some(refusal.message(language));
                } else {
                    self.overlay = Some(Overlay::Release(1));
                }
                None
            }
            MenuItem::Cancel => None,
        }
    }

    fn box_action(&mut self, index: usize) {
        self.overlay = match index {
            0 => Some(Overlay::BoxList(self.current())),
            1 => Some(Overlay::Wallpaper(usize::from(
                self.snapshot.wallpapers[self.current()],
            ))),
            2 => {
                self.rename =
                    HangulComposer::new(&self.snapshot.custom_names[self.current()], NAME_LIMIT);
                Some(Overlay::Rename)
            }
            _ => None,
        };
    }

    /// YES to the release: the icon shrinks away first, unless motion is reduced.
    fn confirm_release(&mut self, now: f64, animate: bool) -> Option<Action> {
        self.overlay = None;
        let location = self.focused_location()?;
        self.snapshot.at(location)?;
        if animate {
            self.releasing = Some((location, now));
            return None;
        }
        self.apply(Op::Release(location))
    }

    /// The release animation's frame; the release itself once it is over.
    pub fn tick(&mut self, now: f64) -> Option<Action> {
        let (location, start) = self.releasing?;
        if release_sixteenths(now - start).is_some() {
            return None;
        }
        self.releasing = None;
        self.apply(Op::Release(location))
    }

    /// A press closes the message, or moves on to its second line.
    fn dismiss_notice(&mut self) {
        self.notice = self.next_notice.take();
    }

    fn turn_box(&mut self, step: i32) -> Option<Action> {
        self.clear_notice();
        self.overlay = None;
        let next = (self.current() as i32 + step).rem_euclid(BOX_COUNT as i32) as usize;
        self.apply(Op::SelectBox(next))
    }

    fn select_box(&mut self, index: usize) -> Option<Action> {
        self.overlay = None;
        self.focus = Focus::Slot(0);
        self.apply(Op::SelectBox(index))
    }

    fn set_wallpaper(&mut self, index: usize) -> Option<Action> {
        self.overlay = None;
        self.apply(Op::Wallpaper(self.current(), index as u8))
    }

    fn apply_rename(&mut self) -> Option<Action> {
        self.overlay = None;
        self.rename.commit();
        let name = self.rename.text();
        self.apply(Op::RenameBox(self.current(), name))
    }

    fn close(&mut self) -> Option<Action> {
        if self.held.is_some() {
            self.held = None;
            return None;
        }
        if self.party_open {
            self.close_party();
            return None;
        }
        Some(Action::Close)
    }

    fn press_bar(&mut self, index: usize) -> Option<Action> {
        self.clear_notice();
        self.overlay = None;
        if index == 0 {
            self.party_open = true;
            self.focus = Focus::Party(0);
            None
        } else {
            self.close()
        }
    }

    fn close_party(&mut self) {
        self.party_open = false;
        self.focus = Focus::Bar(0);
    }

    /// Typed text for the box name (`Character`), Backspace (`None`).
    pub fn type_text(&mut self, c: Option<char>) {
        if !self.is_renaming() {
            return;
        }
        match c {
            Some(c) => {
                self.rename.input(c);
            }
            None => self.rename.delete_backward(),
        }
    }

    pub fn key(&mut self, key: Key, now: f64, animate: bool, language: Language) -> Option<Action> {
        if self.releasing.is_some() {
            return None;
        }
        match self.overlay {
            Some(Overlay::Menu(selected)) => {
                let count = 5;
                match key {
                    Key::Up => self.overlay = Some(Overlay::Menu((selected + count - 1) % count)),
                    Key::Down => self.overlay = Some(Overlay::Menu((selected + 1) % count)),
                    Key::Confirm => return self.perform(self.menu_items()[selected], language),
                    Key::Cancel | Key::Back => self.overlay = None,
                    _ => {}
                }
                return None;
            }
            Some(Overlay::Release(selected)) => {
                match key {
                    Key::Up | Key::Down => self.overlay = Some(Overlay::Release(1 - selected)),
                    Key::Confirm if selected == 0 => return self.confirm_release(now, animate),
                    Key::Confirm | Key::Cancel | Key::Back => self.overlay = None,
                    _ => {}
                }
                return None;
            }
            Some(Overlay::BoxList(selected)) => {
                let n = BOX_COUNT;
                let next = match key {
                    Key::Left => (selected + n - 1) % n,
                    Key::Right => (selected + 1) % n,
                    Key::Up => (selected + n - 3) % n,
                    Key::Down => (selected + 3) % n,
                    Key::Confirm => return self.select_box(selected),
                    Key::Cancel | Key::Back => {
                        self.overlay = None;
                        return None;
                    }
                    _ => selected,
                };
                self.overlay = Some(Overlay::BoxList(next));
                return None;
            }
            Some(Overlay::BoxMenu(selected)) => {
                let n = BOX_ACTIONS.len();
                match key {
                    Key::Up => self.overlay = Some(Overlay::BoxMenu((selected + n - 1) % n)),
                    Key::Down => self.overlay = Some(Overlay::BoxMenu((selected + 1) % n)),
                    Key::Confirm => self.box_action(selected),
                    Key::Cancel | Key::Back => self.overlay = None,
                    _ => {}
                }
                return None;
            }
            Some(Overlay::Wallpaper(selected)) => {
                match key {
                    Key::Left | Key::Right | Key::Up | Key::Down => {
                        self.overlay = Some(Overlay::Wallpaper(move_wallpaper(selected, key)))
                    }
                    Key::Confirm => return self.set_wallpaper(selected),
                    Key::Cancel | Key::Back => self.overlay = Some(Overlay::BoxMenu(1)),
                    _ => {}
                }
                return None;
            }
            Some(Overlay::Rename) => {
                match key {
                    Key::Confirm => return self.apply_rename(),
                    Key::Cancel => self.overlay = None,
                    // Backspace edits the name here.
                    Key::Back => self.rename.delete_backward(),
                    _ => {}
                }
                return None;
            }
            None => {}
        }
        if self.notice.is_some() && matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
            self.dismiss_notice();
            return None;
        }
        match key {
            Key::PreviousPage => return self.turn_box(-1),
            Key::NextPage => return self.turn_box(1),
            Key::Confirm => match self.focus {
                Focus::Header => self.overlay = Some(Overlay::BoxMenu(0)),
                Focus::Bar(i) => return self.press_bar(i),
                Focus::Close => self.close_party(),
                _ => return self.activate(),
            },
            Key::Cancel | Key::Back => return self.close(),
            Key::Up | Key::Down | Key::Left | Key::Right => {
                self.clear_notice();
                let (focus, turn) = move_focus(self.focus, key, self.party_open);
                self.focus = focus;
                if let Some(step) = turn {
                    return self.turn_box(step);
                }
            }
            _ => {}
        }
        None
    }

    /// A click at a point of the lower screen (512 × 384).
    pub fn click(
        &mut self,
        point: (f64, f64),
        now: f64,
        animate: bool,
        language: Language,
    ) -> Option<Action> {
        if self.releasing.is_some() {
            return None;
        }
        if let Some(overlay) = self.overlay {
            if let Some(action) = self.click_overlay(overlay, point, now, animate, language) {
                return action;
            }
        } else if self.notice.is_some() && self.message_rect().contains(point) {
            self.dismiss_notice();
            return None;
        }
        if self.party_open
            && Rect::new(CLOSE_CENTER.0 - 68.0, CLOSE_CENTER.1 - 26.0, 136.0, 52.0).contains(point)
        {
            self.close_party();
            return None;
        }
        if let Some(place) = place_at(point, self.party_open) {
            self.focus = place;
            return self.activate();
        }
        let centred =
            |(cx, cy): (f64, f64), w: f64, h: f64| Rect::new(cx - w / 2.0, cy - h / 2.0, w, h);
        if centred(TAB_CENTER, 228.0, 40.0).contains(point) {
            self.focus = Focus::Header;
            self.overlay = Some(Overlay::BoxMenu(0));
            return None;
        }
        if centred((28.0, 56.0), 48.0, 48.0).contains(point) {
            return self.turn_box(-1);
        }
        if centred((308.0, 56.0), 48.0, 48.0).contains(point) {
            return self.turn_box(1);
        }
        for (i, rect) in BAR.iter().enumerate() {
            if rect.contains(point) {
                self.focus = Focus::Bar(i);
                return self.press_bar(i);
            }
        }
        None
    }

    /// A click on an open overlay: Some when it handled it.
    fn click_overlay(
        &mut self,
        overlay: Overlay,
        point: (f64, f64),
        now: f64,
        animate: bool,
        language: Language,
    ) -> Option<Option<Action>> {
        match overlay {
            Overlay::Menu(_) | Overlay::Release(_) | Overlay::BoxMenu(_) => {
                let count = match overlay {
                    Overlay::Menu(_) => 5,
                    Overlay::Release(_) => 2,
                    _ => BOX_ACTIONS.len(),
                };
                let i = (0..count).find(|&i| side_button(count, i).contains(point))?;
                Some(match overlay {
                    Overlay::Menu(_) => self.perform(self.menu_items()[i], language),
                    Overlay::Release(_) if i == 0 => self.confirm_release(now, animate),
                    Overlay::Release(_) => {
                        self.overlay = None;
                        None
                    }
                    _ => {
                        self.box_action(i);
                        None
                    }
                })
            }
            Overlay::BoxList(_) => {
                let i = (0..BOX_COUNT).find(|&i| box_list_cell(i).contains(point))?;
                Some(self.select_box(i))
            }
            Overlay::Wallpaper(_) => {
                let i = (0..16).find(|&i| wallpaper_cell(i).contains(point))?;
                Some(self.set_wallpaper(i))
            }
            Overlay::Rename => {
                if RENAME_BUTTONS[0].contains(point) {
                    self.overlay = None;
                    return Some(None);
                }
                if RENAME_BUTTONS[1].contains(point) {
                    return Some(self.apply_rename());
                }
                Some(None)
            }
        }
    }

    fn message_rect(&self) -> Rect {
        Rect::new(0.0, MESSAGE_Y, 512.0, 120.0)
    }

    // MARK: Drawing

    fn picture(&self, name: &str) -> Option<std::rc::Rc<Image>> {
        self.pictures.image(name)
    }

    fn draw_art(&self, canvas: &mut Canvas, name: &str, rect: Rect, k: f64) {
        if let Some(i) = self.picture(&art(name)) {
            canvas.draw_picture(&i, (rect.x * k, rect.y * k), (rect.w * k, rect.h * k), 1.0);
        }
    }

    /// One HGSS text window: dark ink with the one-pixel lower-right shadow, left aligned, centred vertically
    /// (`line(_:x:y:width:height:)`, tile units of 16 pt).
    fn line(
        canvas: &mut Canvas,
        fonts: &Fonts,
        text: &str,
        (x, y): (f64, f64),
        width: f64,
        height: f64,
        k: f64,
    ) {
        let rect = Rect::new(x * 16.0 + 4.0, y * 16.0, width * 16.0 - 8.0, height * 16.0);
        shadowed_fit(
            canvas,
            fonts,
            Style::new(Face::Regular, 22.0, TEXT),
            text,
            rect,
            false,
            k,
        );
    }

    pub fn draw_top(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        canvas.fill_rect(0.0, 0.0, 512.0 * k, 384.0 * k, 0xFF00_0000 | 0x3098FF);
        self.draw_art(
            canvas,
            "pc-info-panel",
            Rect::new(0.0, 0.0, 512.0, 384.0),
            k,
        );
        Self::line(
            canvas,
            fonts,
            &language.s("박스를 정리한다"),
            (1.0, 0.375),
            30.0,
            3.0,
            k,
        );
        let Some(m) = self.focused_pokemon() else {
            return;
        };
        Self::line(
            canvas,
            fonts,
            &format!("No.{:03}", m.dex),
            (1.0, 5.0),
            6.0,
            2.0,
            k,
        );
        Self::line(canvas, fonts, &m.species_name, (8.0, 5.0), 8.0, 2.0, k);
        // Gender then the 32×16 type icons, right-aligned inside x 248…414.
        let mut right = 414.0;
        let korean = language == Language::Korean;
        for t in m.types.iter().rev() {
            right -= 64.0;
            let name = if korean {
                format!("pc-type-{t}-ko")
            } else {
                format!("pc-type-{t}")
            };
            self.draw_art(canvas, &name, Rect::new(right, 80.0, 64.0, 32.0), k);
            right -= 4.0;
        }
        if m.gender != Gender::Genderless {
            let (mark, color) = if m.gender == Gender::Female {
                ("♀", FEMALE)
            } else {
                ("♂", MALE)
            };
            let style = Style::new(Face::Regular, 22.0, color);
            let w = fonts.width(style, mark);
            let y = 80.0 + (32.0 - fonts.line_height(style.face, style.size)) / 2.0;
            text::draw(fonts, canvas, style, mark, (right - w, y), k, 1.0);
        }
        Self::line(canvas, fonts, &m.marked_name(), (1.0, 7.0), 8.0, 2.0, k);
        // "Lv." in Galmuri9 then the level, sharing a baseline.
        let small = Style::new(Face::Secondary, 18.0, TEXT);
        let big = Style::new(Face::Regular, 22.0, TEXT);
        let baseline = 144.0
            + (32.0 - fonts.line_height(big.face, big.size)) / 2.0
            + fonts.ascent(big.face, big.size);
        let lv_top = baseline - fonts.ascent(small.face, small.size);
        let big_top = baseline - fonts.ascent(big.face, big.size);
        shadow_text(canvas, fonts, small, "Lv.", (24.0, lv_top), k);
        let lv = fonts.width(small, "Lv.");
        shadow_text(
            canvas,
            fonts,
            big,
            &m.level.to_string(),
            (24.0 + lv, big_top),
            k,
        );
        if let Some(sheet) = self.picture(&front_file(m)) {
            let pose = sheet.crop(0, 0, 80, 80);
            let pose = if m.fainted { desaturated(&pose) } else { pose };
            canvas.draw_picture(&pose, (184.0 * k, 112.0 * k), (160.0 * k, 160.0 * k), 1.0);
        }
        // The ability window's art stays in front of the sprite.
        if let Some(panel) = self.picture(&art("pc-info-panel")) {
            let strip = panel.crop(0, 120, 96, 32);
            canvas.draw_picture(&strip, (0.0, 240.0 * k), (192.0 * k, 64.0 * k), 1.0);
        }
        let none = language.s("없음");
        let rows: [(&str, String, f64, f64); 3] = [
            ("성격", m.nature.clone(), 11.0, 8.0),
            ("특성", m.ability.clone(), 15.0, 11.0),
            ("지닌 물건", m.item.clone().unwrap_or(none), 19.0, 12.0),
        ];
        for (label, value, y, w) in rows {
            Self::line(canvas, fonts, &language.s(label), (1.0, y), w, 2.0, k);
            Self::line(canvas, fonts, &value, (1.0, y + 2.0), w, 2.0, k);
        }
        // The move paper: four ruled lines inside a 4 pt outline, right of the sprite.
        canvas.fill_rect(
            344.0 * k,
            144.0 * k,
            504.0 * k,
            280.0 * k,
            0xFF00_0000 | TEXT,
        );
        canvas.fill_rect(
            348.0 * k,
            148.0 * k,
            500.0 * k,
            276.0 * k,
            0xFF00_0000 | CREAM,
        );
        if let Some(paper) = self.picture(&art("pc-moves-paper")) {
            let clipped = paper.crop(0, 0, 76, 64);
            canvas.draw_picture(
                &clipped,
                (348.0 * k, 148.0 * k),
                (152.0 * k, 128.0 * k),
                1.0,
            );
        }
        for i in 0..4 {
            let name = m.moves.get(i).cloned().unwrap_or_else(|| "—".into());
            let rect = Rect::new(358.0, 148.0 + 32.0 * i as f64, 136.0, 28.0);
            shadowed_fit(
                canvas,
                fonts,
                Style::new(Face::Regular, 22.0, TEXT),
                &name,
                rect,
                false,
                k,
            );
        }
    }

    pub fn draw_bottom(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        now: f64,
        k: f64,
    ) {
        canvas.fill_rect(0.0, 0.0, 512.0 * k, 384.0 * k, 0xFF00_0000 | CREAM);
        let b = self.current();
        let wallpaper = wallpaper_art(usize::from(self.snapshot.wallpapers[b]));
        self.draw_art(canvas, &wallpaper, Rect::new(0.0, 16.0, 336.0, 320.0), k);
        self.draw_art(canvas, "pc-box-frame", Rect::new(0.0, 0.0, 512.0, 384.0), k);
        let tab = Style::new(Face::Bold, 18.0, TEXT);
        let name = &self.snapshot.names[b];
        let w = fonts.width(tab, name).min(200.0);
        let top = TAB_CENTER.1 - fonts.line_height(tab.face, tab.size) / 2.0;
        let white = Style {
            color: WHITE,
            ..tab
        };
        text::draw(
            fonts,
            canvas,
            white,
            name,
            (TAB_CENTER.0 - w / 2.0 + 1.0, top + 1.0),
            k,
            1.0,
        );
        text::draw(
            fonts,
            canvas,
            tab,
            name,
            (TAB_CENTER.0 - w / 2.0, top),
            k,
            1.0,
        );
        self.draw_art(canvas, "pc-arrow-left", Rect::new(4.0, 32.0, 48.0, 48.0), k);
        self.draw_art(
            canvas,
            "pc-arrow-right",
            Rect::new(284.0, 32.0, 48.0, 48.0),
            k,
        );
        for s in 0..SLOTS_PER_BOX {
            self.draw_place(canvas, Location::Box(b, s), slot_center(s), now, k);
        }
        for (i, rect) in BAR.iter().enumerate() {
            self.nine_slice(canvas, "pc-button", *rect, k);
            let title = language.s(["지닌 포켓몬", "돌아간다"][i]);
            let inner = Rect::new(rect.x + 12.0, rect.y, rect.w - 24.0, rect.h - 6.0);
            shadowed_fit(
                canvas,
                fonts,
                Style::new(Face::Regular, 22.0, TEXT),
                &title,
                inner,
                true,
                k,
            );
        }
        if self.party_open {
            self.draw_art(
                canvas,
                "pc-party-tray",
                Rect::new(TRAY.0, TRAY.1, 176.0, 288.0),
                k,
            );
            for i in 0..PARTY {
                self.draw_place(canvas, Location::Party(i), party_center(i), now, k);
            }
            let after = self.snapshot.party.len();
            if self.snapshot.egg
                && after < PARTY
                && let Some(egg) = self.picture(super::party::EGG_ICON)
            {
                let (cx, cy) = party_center(after);
                canvas.draw_picture(
                    &egg.crop(0, 0, egg.width, egg.width),
                    ((cx - 32.0) * k, (cy - 32.0) * k),
                    (64.0 * k, 64.0 * k),
                    1.0,
                );
            }
            let close = Rect::new(CLOSE_CENTER.0 - 68.0, CLOSE_CENTER.1 - 26.0, 136.0, 52.0);
            shadowed_fit(
                canvas,
                fonts,
                Style::new(Face::Regular, 22.0, TEXT),
                &language.s("돌아간다"),
                close,
                true,
                k,
            );
        }
        self.draw_hand(canvas, k);
        self.draw_overlay(canvas, fonts, language, k);
    }

    fn draw_place(
        &self,
        canvas: &mut Canvas,
        location: Location,
        (cx, cy): (f64, f64),
        now: f64,
        k: f64,
    ) {
        if self.held == Some(location) {
            return;
        }
        let Some(m) = self.snapshot.at(location) else {
            return;
        };
        let scale = match self.releasing {
            Some((l, start)) if l == location => {
                f64::from(release_sixteenths(now - start).unwrap_or(0)) / 16.0
            }
            _ => 1.0,
        };
        let (dx, dy) = if matches!(location, Location::Party(_)) {
            self.picture(&icon_file(m))
                .map_or((0.0, 0.0), |i| centring(&i, 64.0))
        } else {
            (0.0, 0.0)
        };
        self.draw_icon(canvas, m, (cx + dx, cy + dy), scale, k);
    }

    fn draw_icon(&self, canvas: &mut Canvas, m: &Mon, (cx, cy): (f64, f64), scale: f64, k: f64) {
        let Some(icon) = self.picture(&icon_file(m)) else {
            return;
        };
        let size = 64.0 * scale;
        let opacity = if m.fainted { 0.55 } else { 1.0 };
        canvas.draw_picture(
            &icon,
            ((cx - size / 2.0) * k, (cy - size / 2.0) * k),
            (size * k, size * k),
            opacity,
        );
    }

    /// HGSS hand: open above the focus, closed with the held Pokémon hanging under it.
    fn draw_hand(&self, canvas: &mut Canvas, k: f64) {
        let holding = self.held.is_some();
        let (x, y) = match self.focus {
            Focus::Slot(s) => slot_center(s),
            Focus::Party(i) => party_center(i),
            Focus::Header => (TAB_CENTER.0, TAB_CENTER.1 + 8.0),
            Focus::Bar(i) => (
                BAR[i].x + BAR[i].w / 2.0,
                BAR[i].y - if holding { 12.0 } else { -18.0 },
            ),
            Focus::Close => (
                CLOSE_CENTER.0,
                CLOSE_CENTER.1 - 26.0 - if holding { 12.0 } else { -34.0 },
            ),
        };
        let at = |cx: f64, cy: f64| Rect::new(cx - 32.0, cy - 32.0, 64.0, 64.0);
        if let Some(m) = self.held.and_then(|h| self.snapshot.at(h)) {
            if self.focused_location().is_some() {
                self.draw_art(canvas, "pc-hand-shadow", at(x, y + 8.0), k);
            }
            self.draw_icon(canvas, m, (x, y - 20.0), 1.0, k);
            self.draw_art(canvas, "pc-hand-grab", at(x + 4.0, y - 48.0), k);
        } else {
            let drop = if matches!(self.focus, Focus::Slot(_) | Focus::Party(_)) {
                14.0
            } else {
                0.0
            };
            self.draw_art(canvas, "pc-hand-open", at(x + 4.0, y - 36.0 + drop), k);
        }
    }

    /// Stretches a DS-pixel artwork at 2× keeping 8 DS pixels of each edge crisp.
    fn nine_slice(&self, canvas: &mut Canvas, name: &str, rect: Rect, k: f64) {
        if let Some(i) = self.picture(&art(name)) {
            canvas.draw_nine_slice(
                &i,
                8,
                2.0 * k,
                (rect.x * k, rect.y * k),
                (rect.w * k, rect.h * k),
            );
        } else {
            hgss::fill_rect(canvas, rect, CREAM, 1.0, k);
        }
    }

    fn draw_overlay(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        if self.notice.is_some() || self.overlay.is_some() {
            self.draw_message(canvas, k);
            // `HGSSDialogueText` wraps inside its 464 pt width.
            let style = super::field::dialogue_style(TEXT);
            let line = text::wrap(fonts, style, &self.prompt(language), 464.0).join("\n");
            super::field::dialogue_text(canvas, fonts, &line, (24.0, MESSAGE_Y + 32.0), TEXT, k);
        }
        match self.overlay {
            Some(Overlay::Menu(selected)) => {
                let titles: Vec<String> = self
                    .menu_items()
                    .iter()
                    .map(|&i| language.s(Self::title(i)))
                    .collect();
                self.side_menu(canvas, fonts, &titles, selected, false, k);
            }
            Some(Overlay::Release(selected)) => {
                let titles = [language.s("예"), language.s("아니요")];
                self.side_menu(canvas, fonts, &titles, selected, true, k);
            }
            Some(Overlay::BoxMenu(selected)) => {
                let titles: Vec<String> = BOX_ACTIONS.iter().map(|t| language.s(t)).collect();
                self.side_menu(canvas, fonts, &titles, selected, false, k);
            }
            Some(Overlay::BoxList(selected)) => self.draw_box_list(canvas, fonts, selected, k),
            Some(Overlay::Wallpaper(selected)) => {
                self.draw_wallpapers(canvas, fonts, language, selected, k)
            }
            Some(Overlay::Rename) => self.draw_rename(canvas, fonts, language, k),
            None => {}
        }
    }

    /// The cream message window: the art's top 24 and bottom 23 rows kept, its middle row stretched to 60 DS rows.
    fn draw_message(&self, canvas: &mut Canvas, k: f64) {
        let Some(i) = self.picture(&art("pc-message")) else {
            hgss::fill_rect(
                canvas,
                Rect::new(0.0, MESSAGE_Y + 20.0, 512.0, 88.0),
                CREAM,
                1.0,
                k,
            );
            return;
        };
        let top = i.crop(0, 0, 256, 24);
        let middle = i.crop(0, 24, 256, 1);
        let bottom = i.crop(0, 25, 256, 23);
        let y = MESSAGE_Y;
        canvas.draw_picture(&top, (0.0, y * k), (512.0 * k, 48.0 * k), 1.0);
        canvas.draw_picture(&middle, (0.0, (y + 48.0) * k), (512.0 * k, 26.0 * k), 1.0);
        canvas.draw_picture(&bottom, (0.0, (y + 74.0) * k), (512.0 * k, 46.0 * k), 1.0);
    }

    /// HGSS right-hand command column: nine-slice buttons (pressed palette when selected) stacked up from the
    /// message window, in one cream panel outlined like the tray.
    fn side_menu(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        titles: &[String],
        selected: usize,
        confirm: bool,
        k: f64,
    ) {
        let n = titles.len();
        let panel = side_panel(n);
        hgss::fill_rect(canvas, panel, CREAM, 1.0, k);
        stroke_rect(canvas, panel, 4.0, TEXT, k);
        for (i, title) in titles.iter().enumerate() {
            let rect = side_button(n, i);
            let chosen = i == selected;
            self.nine_slice(
                canvas,
                if chosen {
                    "pc-button-selected"
                } else {
                    "pc-button"
                },
                rect,
                k,
            );
            let inner = Rect::new(rect.x, rect.y, rect.w, rect.h - 8.0);
            let color = if chosen { WHITE } else { TEXT };
            if confirm {
                let style = Style::medium(20.0, color);
                fit_text(canvas, fonts, style, title, inner, true, k);
            } else {
                let style = Style::new(Face::Regular, 22.0, color);
                let shadow = if chosen { SELECTED_SHADOW } else { SHADOW };
                fit_text(
                    canvas,
                    fonts,
                    Style {
                        color: shadow,
                        ..style
                    },
                    title,
                    inner.offset(2.0, 2.0),
                    true,
                    k,
                );
                fit_text(canvas, fonts, style, title, inner, true, k);
            }
        }
    }

    fn draw_box_list(&self, canvas: &mut Canvas, fonts: &Fonts, selected: usize, k: f64) {
        window(canvas, box_list_window(), k);
        let style = Style::new(Face::Regular, 16.0, TEXT);
        let small = Style::new(Face::Regular, 12.0, TEXT);
        for i in 0..BOX_COUNT {
            let cell = box_list_cell(i);
            let lh = fonts.line_height(style.face, style.size);
            let y = cell.y + (cell.h - lh) / 2.0;
            if i == selected {
                text::draw(fonts, canvas, style, "▶", (cell.x, y), k, 1.0);
            }
            let arrow = fonts.width(style, "▶") + 4.0;
            let count = self.snapshot.boxes[i].iter().flatten().count().to_string();
            let cw = fonts.width(small, &count);
            let name_rect = Rect::new(cell.x + arrow, cell.y, cell.w - arrow - cw - 6.0, cell.h);
            fit_text(
                canvas,
                fonts,
                style,
                &self.snapshot.names[i],
                name_rect,
                false,
                k,
            );
            let sy = cell.y + (cell.h - fonts.line_height(small.face, small.size)) / 2.0;
            text::draw(
                fonts,
                canvas,
                small,
                &count,
                (cell.x + cell.w - cw, sy),
                k,
                1.0,
            );
        }
    }

    fn draw_wallpapers(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        selected: usize,
        k: f64,
    ) {
        window(canvas, wallpaper_window(), k);
        let style = Style::new(Face::Regular, 14.0, TEXT);
        for row in 0..4 {
            let label = if row == 3 {
                language.s("기타")
            } else {
                language.t("풍경 {number}", &[("number", &(row + 1).to_string())])
            };
            let cell = wallpaper_cell(row * 4);
            let rect = Rect::new(cell.x - 70.0, cell.y, 64.0, cell.h);
            fit_text(canvas, fonts, style, &label, rect, false, k);
            for column in 0..4 {
                let index = row * 4 + column;
                let cell = wallpaper_cell(index);
                self.draw_art(canvas, &wallpaper_art(index), cell, k);
                if index == selected {
                    stroke_rect(canvas, cell, 3.0, SELECTION, k);
                } else {
                    stroke_rect_alpha(canvas, cell, 1.0, TEXT, 0.4, k);
                }
            }
        }
    }

    fn draw_rename(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        window(canvas, RENAME_WINDOW, k);
        let inner = Rect::new(RENAME_WINDOW.x + 12.0, RENAME_WINDOW.y + 12.0, 280.0, 0.0);
        let bold = Style::new(Face::Bold, 16.0, TEXT);
        text::draw(
            fonts,
            canvas,
            bold,
            &language.s("박스 이름"),
            (inner.x, inner.y),
            k,
            1.0,
        );
        let small = Style::new(Face::Regular, 14.0, TEXT);
        let count = format!("{}/{}", self.rename.count(), NAME_LIMIT);
        let cw = fonts.width(small, &count);
        text::draw(
            fonts,
            canvas,
            small,
            &count,
            (inner.x + inner.w - cw, inner.y + 2.0),
            k,
            1.0,
        );
        let field = RENAME_FIELD;
        hgss::fill_frame(canvas, field, 4.0, 1.0, WHITE, 1.0, k);
        hgss::stroke_frame(canvas, field, 4.0, 1.0, 2.0, TEXT, 1.0, k);
        let typed = self.rename.text();
        let big = Style::new(Face::Regular, 20.0, TEXT);
        let ty = field.y + (field.h - fonts.line_height(big.face, big.size)) / 2.0;
        if typed.is_empty() {
            let placeholder = Style {
                color: SHADOW,
                ..big
            };
            let name = crate::storage::PokemonStorage::default_name(self.current(), language);
            text::draw(
                fonts,
                canvas,
                placeholder,
                &name,
                (field.x + 8.0, ty),
                k,
                1.0,
            );
        } else {
            text::draw(fonts, canvas, big, &typed, (field.x + 8.0, ty), k, 1.0);
        }
        let caret = field.x + 8.0 + fonts.width(big, &typed) + 1.0;
        hgss::fill_rect(canvas, Rect::new(caret, ty + 2.0, 2.0, 22.0), TEXT, 1.0, k);
        for (i, title) in ["취소", "결정"].iter().enumerate() {
            let rect = RENAME_BUTTONS[i];
            self.nine_slice(canvas, "pc-button", rect, k);
            fit_text(
                canvas,
                fonts,
                Style::new(Face::Regular, 22.0, TEXT),
                &language.s(title),
                rect,
                true,
                k,
            );
        }
    }
}

/// The command column for `n` buttons: 8 pt padding, 48 pt buttons 4 pt apart, its bottom on the message frame.
fn side_panel(n: usize) -> Rect {
    let h = 52.0 * n as f64 + 12.0;
    Rect::new(MENU_X, MESSAGE_FRAME_TOP - h, MENU_WIDTH, h)
}

fn side_button(n: usize, i: usize) -> Rect {
    let panel = side_panel(n);
    Rect::new(
        panel.x + 8.0,
        panel.y + 8.0 + 52.0 * i as f64,
        MENU_WIDTH - 16.0,
        48.0,
    )
}

/// The jump list: three columns of 150 pt, 6 pt apart, rows 4 pt apart, inside a window at (8, 8).
fn box_list_cell(i: usize) -> Rect {
    let (row, column) = ((i / 3) as f64, (i % 3) as f64);
    Rect::new(20.0 + 156.0 * column, 20.0 + 34.0 * row, 150.0, 30.0)
}

fn box_list_window() -> Rect {
    Rect::new(
        8.0,
        8.0,
        3.0 * 150.0 + 2.0 * 6.0 + 24.0,
        6.0 * 30.0 + 5.0 * 4.0 + 24.0,
    )
}

/// The wallpaper grid: a 64 pt category label, then four 64 × 61 thumbnails 6 pt apart; rows 6 pt apart.
fn wallpaper_cell(index: usize) -> Rect {
    let (row, column) = ((index / 4) as f64, (index % 4) as f64);
    Rect::new(
        56.0 + 12.0 + 70.0 + 70.0 * column,
        6.0 + 12.0 + 67.0 * row,
        64.0,
        61.0,
    )
}

fn wallpaper_window() -> Rect {
    Rect::new(
        56.0,
        6.0,
        64.0 + 6.0 + 4.0 * 64.0 + 3.0 * 6.0 + 24.0,
        4.0 * 61.0 + 3.0 * 6.0 + 24.0,
    )
}

const RENAME_WINDOW: Rect = Rect::new(100.0, 60.0, 304.0, 164.0);
const RENAME_FIELD: Rect = Rect::new(112.0, 98.0, 280.0, 44.0);
const RENAME_BUTTONS: [Rect; 2] = [
    Rect::new(112.0, 168.0, 112.0, 44.0),
    Rect::new(280.0, 168.0, 112.0, 44.0),
];

/// `window`: cream in the HGSS frame, a 4 pt ink outline and a 2 pt grey one 4 pt inside.
fn window(canvas: &mut Canvas, rect: Rect, k: f64) {
    hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, CREAM, 1.0, k);
    hgss::stroke_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, 4.0, TEXT, 1.0, k);
    let inner = Rect::new(rect.x + 4.0, rect.y + 4.0, rect.w - 8.0, rect.h - 8.0);
    hgss::stroke_frame(
        canvas,
        inner,
        hgss::RADIUS_CONTROL,
        1.0,
        2.0,
        FRAME_GREY,
        1.0,
        k,
    );
}

fn stroke_rect(canvas: &mut Canvas, r: Rect, width: f64, color: u32, k: f64) {
    stroke_rect_alpha(canvas, r, width, color, 1.0, k);
}

fn stroke_rect_alpha(canvas: &mut Canvas, r: Rect, width: f64, color: u32, opacity: f64, k: f64) {
    for edge in [
        Rect::new(r.x, r.y, r.w, width),
        Rect::new(r.x, r.y + r.h - width, r.w, width),
        Rect::new(r.x, r.y + width, width, r.h - 2.0 * width),
        Rect::new(r.x + r.w - width, r.y + width, width, r.h - 2.0 * width),
    ] {
        hgss::fill_rect(canvas, edge, color, opacity, k);
    }
}

/// One line in `rect`, shrunk down to `TIGHT` to fit its width, centred vertically (and horizontally when `centre`).
fn fit_text(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    line: &str,
    rect: Rect,
    centre: bool,
    k: f64,
) {
    let natural = fonts.width(style, line);
    let scale = if natural > rect.w {
        (rect.w / natural).max(TIGHT)
    } else {
        1.0
    };
    let style = Style {
        size: style.size * scale,
        ..style
    };
    let w = fonts.width(style, line);
    let x = if centre {
        rect.x + (rect.w - w) / 2.0
    } else {
        rect.x
    };
    let y = rect.y + (rect.h - fonts.line_height(style.face, style.size)) / 2.0;
    text::draw(fonts, canvas, style, line, (x, y), k, 1.0);
}

/// `fit_text` with the HGSS window shadow 2 pt to the lower right.
fn shadowed_fit(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    line: &str,
    rect: Rect,
    centre: bool,
    k: f64,
) {
    fit_text(
        canvas,
        fonts,
        Style {
            color: SHADOW,
            ..style
        },
        line,
        rect.offset(2.0, 2.0),
        centre,
        k,
    );
    fit_text(canvas, fonts, style, line, rect, centre, k);
}

fn shadow_text(
    canvas: &mut Canvas,
    fonts: &Fonts,
    style: Style,
    line: &str,
    (x, y): (f64, f64),
    k: f64,
) {
    text::draw(
        fonts,
        canvas,
        Style {
            color: SHADOW,
            ..style
        },
        line,
        (x + 2.0, y + 2.0),
        k,
        1.0,
    );
    text::draw(fonts, canvas, style, line, (x, y), k, 1.0);
}

/// `centring`: the offset (pt) that moves an icon's opaque bounds onto the frame centre.
pub fn centring(image: &Image, size: f64) -> (f64, f64) {
    let (w, h) = (image.width as usize, image.height as usize);
    let (mut min_x, mut max_x, mut min_y, mut max_y) = (w, 0usize, h, 0usize);
    let mut any = false;
    for y in 0..h {
        for x in 0..w {
            if image.pixels[y * w + x] >> 24 > 0 {
                any = true;
                (min_x, max_x, min_y, max_y) =
                    (min_x.min(x), max_x.max(x), min_y.min(y), max_y.max(y));
            }
        }
    }
    if !any {
        return (0.0, 0.0);
    }
    let scale = size / w.max(h) as f64;
    (
        (w as f64 - (min_x + max_x + 1) as f64) / 2.0 * scale,
        (h as f64 - (min_y + max_y + 1) as f64) / 2.0 * scale,
    )
}

/// `.saturation(0)`: Rec. 709 luminance, alpha kept (premultiplied stays premultiplied).
fn desaturated(image: &Image) -> Image {
    let pixels = image
        .pixels
        .iter()
        .map(|&p| {
            let c = |shift: u32| f64::from((p >> shift) & 255);
            let l = (0.2126 * c(16) + 0.7152 * c(8) + 0.0722 * c(0)).round() as u32;
            (p & 0xFF00_0000) | l << 16 | l << 8 | l
        })
        .collect();
    Image {
        width: image.width,
        height: image.height,
        pixels,
    }
}

#[cfg(test)]
mod tests;
