//! macOS `HGSSItemBrowser` as the field bag (`bagContent`): the five pocket icons, six item slots, the page
//! arrows and 돌아가기, and the HGSS item menu screen (사용한다·버린다·건네준다·이동·그만둔다).

use super::Assets;
use super::hgss::{self, ButtonState, Rect, WHITE};
use super::keys::{self, Key};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image, Point};
use crate::items::{BAG_POCKETS, Inventory, ItemData};
use crate::l10n::Language;
use std::rc::Rc;

const INK: u32 = hgss::INK;
const SELECTION: u32 = 0xFF1010;
const SLOT_GREY: u32 = 0xBABABA;
/// `pocketColor`: medicine orange, ball gold, the green-grey of the other pockets.
const POCKET_COLORS: [u32; 5] = [0xFF8838, 0xE8B820, 0x99CFC2, 0x99CFC2, 0x99CFC2];
const POCKET_ART: [&str; 5] = ["medicine", "balls", "machines", "berries", "items"];
/// The message window's gold frame.
const GOLD: u32 = 0xE8A308;

/// `slotHeight` with the bag inspector, and the 248-point columns 8 apart inside the 4-point inset.
const SLOT_H: f64 = 76.0;
const GRID_TOP: f64 = 80.0;
const FOOTER_TOP: f64 = 332.0;
const RETURN: Rect = Rect::new(384.0, 334.0, 124.0, 44.0);
/// `HGSSBagItemMenu`: four 192×64 slots and the 128×64 cancel button on the bottom 128 points.
const MENU_TOP: f64 = 256.0;
const MENU_CANCEL: usize = 4;
const MENU_SLOTS: [Rect; 5] = [
    Rect::new(0.0, MENU_TOP, 192.0, 64.0),
    Rect::new(192.0, MENU_TOP, 192.0, 64.0),
    Rect::new(0.0, MENU_TOP + 64.0, 192.0, 64.0),
    Rect::new(192.0, MENU_TOP + 64.0, 192.0, 64.0),
    Rect::new(384.0, MENU_TOP + 64.0, 128.0, 64.0),
];
/// `sContextMenuDPadDestinations`: up, down, left, right from each slot.
const MENU_MOVES: [[usize; 4]; 5] = [
    [2, 2, 1, 1],
    [3, 3, 0, 0],
    [0, 0, 4, 3],
    [1, 1, 2, 4],
    [4, 4, 3, 2],
];

fn slot_rect(index: usize) -> Rect {
    Rect::new(
        4.0 + (index % 2) as f64 * 256.0,
        GRID_TOP + (index / 2) as f64 * (SLOT_H + 6.0),
        248.0,
        SLOT_H,
    )
}

/// One held item as the bag shows it.
#[derive(Clone, Debug)]
pub struct Entry {
    pub id: String,
    pub sprite: String,
    pub name: String,
    pub quantity: u8,
    pub description: String,
    pub category: String,
    pub tossable: bool,
    pub holdable: bool,
}

/// The five pockets' entries, read off the save and the item data on the panel's worker.
pub fn pockets(inventory: &Inventory, catalog: &[ItemData], language: Language) -> Vec<Vec<Entry>> {
    BAG_POCKETS
        .iter()
        .map(|pocket| {
            inventory
                .bag_items(catalog, pocket)
                .into_iter()
                .map(|item| Entry {
                    id: item.id.clone(),
                    sprite: item.sprite.clone(),
                    name: item.name(language).to_owned(),
                    quantity: inventory.quantity(&item.id),
                    description: item.description(language).to_owned(),
                    category: item.category.clone(),
                    tossable: item.tossable,
                    holdable: item.holdable,
                })
                .collect()
        })
        .collect()
}

/// The pictures the bag draws for these entries.
pub fn files(pockets: &[Vec<Entry>]) -> Vec<String> {
    let mut names: Vec<String> = POCKET_ART
        .iter()
        .flat_map(|p| {
            [
                art(&format!("bag-pocket-{p}")),
                art(&format!("bag-pocket-{p}-selected")),
            ]
        })
        .collect();
    names.extend(
        [
            "bag-menu-button",
            "bag-menu-cursor",
            "bag-cancel-button",
            "bag-cancel-cursor",
            "bag-trash-button",
            "bag-trash-cancel",
            "bag-quantity-up",
            "bag-quantity-down",
            "bag-move-cursor",
        ]
        .map(art),
    );
    names.push(FIELD_WINDOW.to_owned());
    names.extend(pockets.iter().flatten().map(icon));
    names
}

fn art(name: &str) -> String {
    format!("HGSSBagArtwork/{name}.png")
}

/// `TechnicalMachineIcon`'s disc art for machines, `hgssSpriteName` for the rest.
// ponytail: machines without disc art draw no icon; port `drawnDisc` when one of them can be obtained.
fn icon(entry: &Entry) -> String {
    if entry.category == "technicalMachines" {
        art(&format!("item-{}", entry.id))
    } else {
        format!("ItemSprites/item-{}.png", entry.sprite)
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Focus {
    Grid,
    Pockets,
    Pages,
}

/// What the item menu asks the panel to do with an item.
#[derive(Clone, PartialEq, Eq, Debug)]
pub enum Action {
    Close,
    Use,
    Give,
    /// The menu entries the bag handles itself: TRASH asks the count, MOVE enters move mode.
    Toss,
    Move,
    /// TRASH finished: drop this many of the selected item.
    Discard(u8),
    /// YES on the last page of `confirmation` (a TM's boot messages).
    Confirmed,
    /// MOVE finished: `item` goes to `index` in its pocket.
    Place {
        item: String,
        index: usize,
    },
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum TossStep {
    Quantity,
    Confirm { yes: bool },
    Done,
}

/// `HGSSItemBrowser.step`: ↑↓ by one and wrap, ←→ by ten and stop.
fn toss_step(count: u8, key: Key, maximum: u8) -> u8 {
    match key {
        Key::Up if count >= maximum => 1,
        Key::Up => count + 1,
        Key::Down if count <= 1 => maximum,
        Key::Down => count - 1,
        Key::Right => count.saturating_add(10).min(maximum),
        Key::Left => count.saturating_sub(10).max(1),
        _ => count,
    }
}

/// `HGSSItemBrowser.tap`: every touch arrow wraps at its end.
fn toss_tap(count: u8, delta: i32, maximum: u8) -> u8 {
    let (count, maximum) = (count as i32, maximum as i32);
    let next = if delta > 0 {
        if count >= maximum {
            1
        } else {
            (count + delta).min(maximum)
        }
    } else if count <= 1 {
        maximum
    } else {
        (count + delta).max(1)
    };
    next as u8
}

/// `BagApp_ShowQuantitySelectSpritesUI`: the arrow columns (step, DS x) the maximum needs.
fn toss_columns(maximum: u8) -> impl Iterator<Item = (i32, f64)> {
    [(100, 136.0), (10, 168.0), (1, 200.0)]
        .into_iter()
        .filter(move |(s, _)| maximum as i32 >= *s)
}
const TOSS_BUTTON: Rect = Rect::new(192.0, 320.0, 160.0, 64.0);
const TOSS_CANCEL: Rect = Rect::new(352.0, 320.0, 160.0, 64.0);

pub struct Bag {
    pub pocket: usize,
    page: usize,
    selected: usize,
    focus: Focus,
    return_selected: bool,
    /// The item menu's cursor while it is open.
    pub menu: Option<usize>,
    /// `givesDirectly`: opened from the party's 지니게 하다, Enter gives the item without its menu.
    pub gives_directly: bool,
    /// `battleInventory`: only the medicine and ball pockets, and Enter uses the item (`actionTitle: 사용한다`).
    pub in_battle: bool,
    /// `bagRecoveryOnly` (요약의 회복): the medicine pocket alone, and Enter uses the item.
    pub recovery_only: bool,
    /// The TRASH screen: its step and count.
    toss: Option<(TossStep, u8)>,
    /// Move mode: the item being moved.
    moving: Option<String>,
    /// `confirmationPage`: the pages of two lines, the page shown and the YES cursor on the last one.
    pub confirmation: Option<(Vec<String>, usize, bool)>,
    pictures: Vec<(String, Option<Rc<Image>>)>,
}

/// `itemMenu`: slot 0 USE, 1 TRASH, 2 GIVE, 3 MOVE; a slot the item cannot do stays empty, and the Exp. Share's
/// GIVE and MOVE take the first two.
fn menu_titles(entry: &Entry, pocket: usize, language: Language) -> [Option<(String, Action)>; 4] {
    let usable = matches!(
        entry.category.as_str(),
        "medicine" | "pp" | "technicalMachines"
    ) || (matches!(entry.category.as_str(), "items" | "vitamins")
        && entry.id != "expShare");
    let mut menu = [
        usable.then(|| (language.s("사용한다"), Action::Use)),
        entry.tossable.then(|| (language.s("버린다"), Action::Toss)),
        entry
            .holdable
            .then(|| (language.s("건네준다"), Action::Give)),
        (!matches!(BAG_POCKETS[pocket], "technicalMachines" | "berries"))
            .then(|| (language.c("이동", "bag"), Action::Move)),
    ];
    if entry.id == "expShare" {
        let actions: Vec<_> = menu.iter_mut().filter_map(Option::take).collect();
        for (slot, action) in menu.iter_mut().zip(actions) {
            *slot = Some(action);
        }
    }
    menu
}

impl Bag {
    pub fn load(assets: &Assets, pockets: &[Vec<Entry>]) -> Bag {
        Bag {
            pocket: 0,
            page: 0,
            selected: 0,
            focus: Focus::Grid,
            return_selected: false,
            menu: None,
            gives_directly: false,
            in_battle: false,
            recovery_only: false,
            toss: None,
            moving: None,
            confirmation: None,
            pictures: files(pockets)
                .into_iter()
                .map(|f| {
                    let image = assets.image(&f);
                    (f, image)
                })
                .collect(),
        }
    }

    /// A fresh look at the bag: the first pocket, the first item.
    pub fn reset(&mut self) {
        (self.pocket, self.page, self.selected) = (0, 0, 0);
        (self.focus, self.return_selected, self.menu) = (Focus::Grid, false, None);
        (self.toss, self.moving, self.confirmation) = (None, None, None);
    }

    /// `activate` with `entry.confirmation`: each message split into pages of at most two lines.
    pub fn confirm(&mut self, messages: &[String]) {
        let pages = messages
            .iter()
            .flat_map(|m| {
                let lines: Vec<&str> = m.split('\n').collect();
                lines.chunks(2).map(|c| c.join("\n")).collect::<Vec<_>>()
            })
            .collect();
        self.confirmation = Some((pages, 0, true));
    }

    fn confirmation_key(&mut self, key: Key) -> Option<Action> {
        let (pages, page, yes) = self.confirmation.as_mut()?;
        let asks = *page + 1 == pages.len();
        match key {
            Key::Confirm if !asks => *page += 1,
            Key::Confirm => {
                let yes = *yes;
                self.confirmation = None;
                if yes {
                    self.menu = None;
                    return Some(Action::Confirmed);
                }
            }
            // Esc closes the dialogue (and answers NO); the bag behind it stays.
            Key::Cancel | Key::Back => self.confirmation = None,
            Key::Up | Key::Down if asks => *yes = !*yes,
            _ => {}
        }
        None
    }

    /// The item menu's TRASH and MOVE start here; other actions go to the panel.
    fn menu_action(&mut self, action: Action, pockets: &[Vec<Entry>]) -> Option<Action> {
        let entry = self.selected(pockets)?;
        match action {
            Action::Toss => {
                let step = if entry.quantity > 1 {
                    TossStep::Quantity
                } else {
                    TossStep::Confirm { yes: true }
                };
                self.toss = Some((step, 1));
                None
            }
            Action::Move => {
                self.moving = Some(entry.id.clone());
                (self.menu, self.focus, self.return_selected) = (None, Focus::Grid, false);
                None
            }
            other => Some(other),
        }
    }

    /// `dismissAction`: back to the bag.
    fn dismiss(&mut self) {
        (self.toss, self.menu) = (None, None);
    }

    /// `handleTossKey`.
    fn toss_key(&mut self, key: Key, step: TossStep, count: u8, maximum: u8) -> Option<Action> {
        match (step, key) {
            (TossStep::Quantity, Key::Up | Key::Down | Key::Left | Key::Right) => {
                self.toss = Some((step, toss_step(count, key, maximum)))
            }
            (TossStep::Quantity, Key::Confirm) => {
                self.toss = Some((TossStep::Confirm { yes: true }, count))
            }
            (TossStep::Confirm { yes }, Key::Up | Key::Down) => {
                self.toss = Some((TossStep::Confirm { yes: !yes }, count))
            }
            (TossStep::Confirm { yes: true }, Key::Confirm) => {
                self.toss = Some((TossStep::Done, count))
            }
            (TossStep::Confirm { yes: false }, Key::Confirm) => self.dismiss(),
            (TossStep::Done, Key::Confirm | Key::Cancel | Key::Back) => {
                self.dismiss();
                return Some(Action::Discard(count));
            }
            (_, Key::Cancel | Key::Back) => self.dismiss(),
            _ => {}
        }
        None
    }

    /// `placeMovingItem`: the item takes the cursor's place; the cursor follows it.
    fn place(&mut self, entries: &[Entry]) -> Option<Action> {
        let item = self.moving.take()?;
        let index = self.page * 6
            + self
                .selected
                .min(self.visible(entries).len().saturating_sub(1));
        (self.page, self.selected) = (index / 6, index % 6);
        Some(Action::Place { item, index })
    }

    /// `handleMoveKey`; B returns to the page the item came from.
    fn move_key(&mut self, key: Key, entries: &[Entry]) -> Option<Action> {
        let count = self.visible(entries).len();
        match key {
            Key::Confirm => return self.place(entries),
            Key::Cancel | Key::Back => {
                let item = self.moving.take()?;
                if let Some(index) = entries.iter().position(|e| e.id == item) {
                    (self.page, self.selected) = (index / 6, index % 6);
                }
            }
            Key::PreviousPage => self.change_page(-1, entries),
            Key::NextPage => self.change_page(1, entries),
            Key::Up | Key::Down | Key::Left | Key::Right if count > 0 => {
                let index = self.selected.min(count - 1);
                match key {
                    Key::Left if index.is_multiple_of(2) => self.change_page(-1, entries),
                    Key::Right if !index.is_multiple_of(2) => self.change_page(1, entries),
                    _ => {
                        self.selected = keys::grid_move(key, index as i32, count as i32, 2) as usize
                    }
                }
            }
            _ => {}
        }
        None
    }

    fn picture(&self, file: &str) -> Option<&Image> {
        self.pictures
            .iter()
            .find(|(f, _)| f == file)
            .and_then(|(_, i)| i.as_deref())
    }

    fn page_count(entries: &[Entry]) -> usize {
        entries.len().div_ceil(6).max(1)
    }

    fn visible<'a>(&self, entries: &'a [Entry]) -> &'a [Entry] {
        let start = (self.page * 6).min(entries.len());
        &entries[start..(start + 6).min(entries.len())]
    }

    /// The opened item, if the cursor is on one.
    pub fn selected<'a>(&self, pockets: &'a [Vec<Entry>]) -> Option<&'a Entry> {
        let visible = self.visible(pockets.get(self.pocket)?);
        visible.get(self.selected.min(visible.len().saturating_sub(1)))
    }

    /// How many pockets show: one for 회복, two in battle, all five otherwise.
    fn shown_pockets(&self) -> usize {
        match (self.recovery_only, self.in_battle) {
            (true, _) => 1,
            (_, true) => 2,
            _ => BAG_POCKETS.len(),
        }
    }

    fn change_pocket(&mut self, backwards: bool) {
        let n = self.shown_pockets();
        self.pocket = (self.pocket + if backwards { n - 1 } else { 1 }) % n;
        (self.page, self.selected) = (0, 0);
    }

    fn change_page(&mut self, delta: i32, entries: &[Entry]) {
        let count = Self::page_count(entries) as i32;
        let next = (self.page as i32 + delta).clamp(0, count - 1) as usize;
        if next != self.page {
            self.page = next;
            self.selected = 0;
        }
    }

    pub fn key(&mut self, key: Key, pockets: &[Vec<Entry>], language: Language) -> Option<Action> {
        if self.confirmation.is_some() {
            return self.confirmation_key(key);
        }
        let entries = pockets.get(self.pocket).map_or(&[][..], Vec::as_slice);
        if let Some((step, count)) = self.toss {
            let maximum = self.selected(pockets).map_or(1, |e| e.quantity.max(1));
            return self.toss_key(key, step, count, maximum);
        }
        if self.moving.is_some() {
            return self.move_key(key, entries);
        }
        if let Some(cursor) = self.menu {
            let titles = self
                .selected(pockets)
                .map(|e| menu_titles(e, self.pocket, language));
            match key {
                Key::Up | Key::Down | Key::Left | Key::Right => {
                    let column = match key {
                        Key::Up => 0,
                        Key::Down => 1,
                        Key::Left => 2,
                        _ => 3,
                    };
                    self.menu = Some(MENU_MOVES[cursor][column]);
                }
                Key::Confirm if cursor == MENU_CANCEL => self.menu = None,
                Key::Confirm => {
                    let action = titles.and_then(|t| t[cursor].as_ref().map(|(_, a)| a.clone()))?;
                    return self.menu_action(action, pockets);
                }
                Key::Cancel | Key::Back => self.menu = None,
                _ => {}
            }
            return None;
        }
        match key {
            Key::Cancel | Key::Back => return Some(Action::Close),
            Key::Confirm if self.return_selected => return Some(Action::Close),
            Key::Confirm if self.focus == Focus::Grid && self.selected(pockets).is_some() => {
                if self.gives_directly {
                    return self
                        .selected(pockets)
                        .filter(|e| e.holdable)
                        .map(|_| Action::Give);
                }
                if self.in_battle || self.recovery_only {
                    return Some(Action::Use);
                }
                self.menu = Some(0);
            }
            Key::Up | Key::Down | Key::Left | Key::Right | Key::Number(_) => {
                self.arrow(key, entries)
            }
            Key::PreviousPage => self.change_page(-1, entries),
            Key::NextPage => self.change_page(1, entries),
            Key::Pocket { backwards } => self.change_pocket(backwards),
            _ => {}
        }
        None
    }

    /// `moveBagSelection`: ↑ from the top row reaches the pocket icons, ↓ from the bottom row the page arrows,
    /// then 돌아가기.
    fn arrow(&mut self, key: Key, entries: &[Entry]) {
        let count = self.visible(entries).len();
        if let Key::Number(n) = key {
            if (1..=count as i32).contains(&n) {
                (self.selected, self.focus, self.return_selected) =
                    ((n - 1) as usize, Focus::Grid, false);
            }
            return;
        }
        if self.return_selected {
            match key {
                Key::Left => (self.return_selected, self.focus) = (false, Focus::Pages),
                Key::Up => {
                    self.return_selected = false;
                    self.focus = if count == 0 {
                        Focus::Pockets
                    } else {
                        Focus::Grid
                    };
                }
                _ => {}
            }
            return;
        }
        match self.focus {
            Focus::Pockets => match key {
                Key::Left | Key::Right => self.change_pocket(key == Key::Left),
                Key::Down => {
                    self.focus = if count == 0 {
                        Focus::Pages
                    } else {
                        Focus::Grid
                    }
                }
                _ => {}
            },
            Focus::Pages => match key {
                Key::Left => self.change_page(-1, entries),
                Key::Right if self.page + 1 < Self::page_count(entries) => {
                    self.change_page(1, entries)
                }
                Key::Right | Key::Down => self.return_selected = true,
                Key::Up => {
                    self.focus = if count == 0 {
                        Focus::Pockets
                    } else {
                        Focus::Grid
                    }
                }
                _ => {}
            },
            Focus::Grid => {
                if count == 0 {
                    match key {
                        Key::Up => self.focus = Focus::Pockets,
                        Key::Down => self.focus = Focus::Pages,
                        _ => {}
                    }
                    return;
                }
                let index = self.selected.min(count - 1);
                match key {
                    Key::Up if index < 2 => self.focus = Focus::Pockets,
                    Key::Down if index + 2 >= count => self.focus = Focus::Pages,
                    Key::Left if index.is_multiple_of(2) => self.change_page(-1, entries),
                    Key::Right if !index.is_multiple_of(2) => self.change_page(1, entries),
                    _ => {
                        self.selected = keys::grid_move(key, index as i32, count as i32, 2) as usize
                    }
                }
            }
        }
    }

    /// Hover moves the cursor; a click picks (a pocket, a slot, a page arrow, 돌아가기 or a menu slot).
    pub fn pointer(
        &mut self,
        point: Point,
        click: bool,
        fonts: &Fonts,
        pockets: &[Vec<Entry>],
        language: Language,
    ) -> Option<Action> {
        let entries = pockets.get(self.pocket).map_or(&[][..], Vec::as_slice);
        if let Some((pages, page, _)) = &mut self.confirmation {
            if !click {
                return None;
            }
            if *page + 1 < pages.len() {
                *page += 1;
                return None;
            }
            // The last page: a click on 예 or 아니요.
            let titles = [language.s("예"), language.s("아니요")];
            let (w, h) = super::field::choices_size(fonts, &[&titles[0], &titles[1]]);
            let top = 384.0 - super::field::DIALOGUE_HEIGHT - 8.0 - h + 16.0;
            let row = (0..2).find(|&i| {
                Rect::new(
                    504.0 - w,
                    top + i as f64 * super::field::DIALOGUE_LINE,
                    w,
                    32.0,
                )
                .contains(point)
            })?;
            self.confirmation.as_mut()?.2 = row == 0;
            return self.confirmation_key(Key::Confirm);
        }
        if let Some((step, count)) = self.toss {
            return self.toss_pointer(point, click, fonts, step, count, pockets, language);
        }
        if self.moving.is_some() {
            let count = self.visible(entries).len();
            let i = (0..count).find(|&i| slot_rect(i).contains(point))?;
            self.selected = i;
            return if click { self.place(entries) } else { None };
        }
        if let Some(cursor) = self.menu {
            let titles = self
                .selected(pockets)
                .map(|e| menu_titles(e, self.pocket, language));
            let hit = MENU_SLOTS.iter().position(|r| r.contains(point))?;
            if hit != MENU_CANCEL && titles.as_ref().is_none_or(|t| t[hit].is_none()) {
                return None;
            }
            self.menu = Some(hit);
            if !click {
                return None;
            }
            if hit == MENU_CANCEL {
                self.menu = None;
                return None;
            }
            let _ = cursor;
            let action = titles.and_then(|t| t[hit].as_ref().map(|(_, a)| a.clone()))?;
            return self.menu_action(action, pockets);
        }
        if return_rect(fonts, &language.s("돌아가기")).contains(point) {
            self.return_selected = true;
            return click.then_some(Action::Close);
        }
        let count = self.visible(entries).len();
        if let Some(i) = (0..count).find(|&i| slot_rect(i).contains(point)) {
            (self.selected, self.focus, self.return_selected) = (i, Focus::Grid, false);
            if click && self.gives_directly {
                return self
                    .selected(pockets)
                    .filter(|e| e.holdable)
                    .map(|_| Action::Give);
            }
            if click && (self.in_battle || self.recovery_only) {
                return Some(Action::Use);
            }
            if click {
                self.menu = Some(0);
            }
            return None;
        }
        if click {
            let shown = self.shown_pockets();
            if let Some(p) = (0..shown)
                .find(|&p| Rect::new(8.0 + 64.0 * p as f64, 4.0, 64.0, 64.0).contains(point))
            {
                if p != self.pocket {
                    (self.pocket, self.page, self.selected) = (p, 0, 0);
                }
            } else if Rect::new(4.0, 334.0, 44.0, 44.0).contains(point) {
                self.change_page(-1, entries);
            } else if Rect::new(
                page_label(fonts, entries, self.page).1 + 16.0,
                334.0,
                44.0,
                44.0,
            )
            .contains(point)
            {
                self.change_page(1, entries);
            }
        }
        None
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        pockets: &[Vec<Entry>],
        k: f64,
    ) {
        self.draw_screen(canvas, fonts, language, pockets, k);
        // The bag's two-line dialogue box; the last page asks 예/아니요.
        if let Some((pages, page, yes)) = &self.confirmation
            && let Some(line) = pages.get(*page)
        {
            let asks = *page + 1 == pages.len();
            if asks {
                let titles = [language.s("예"), language.s("아니요")];
                let titles = [titles[0].as_str(), titles[1].as_str()];
                let (w, h) = super::field::choices_size(fonts, &titles);
                let frame = self.picture(FIELD_WINDOW);
                let at = (504.0 - w, 384.0 - super::field::DIALOGUE_HEIGHT - 8.0 - h);
                super::field::choices(canvas, fonts, frame, &titles, usize::from(!yes), at, k);
            }
            super::field::continue_window(canvas, fonts, line, !asks, k);
        }
    }

    fn draw_screen(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        pockets: &[Vec<Entry>],
        k: f64,
    ) {
        let entries = pockets.get(self.pocket).map_or(&[][..], Vec::as_slice);
        let color = POCKET_COLORS[self.pocket];
        hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), color, 1.0, k);
        if let (Some((step, count)), Some(entry)) = (self.toss, self.selected(pockets)) {
            self.toss_screen(canvas, fonts, language, entry, step, count, k);
            return;
        }
        if let (Some(cursor), Some(entry)) = (self.menu, self.selected(pockets)) {
            self.item_menu(canvas, fonts, language, entry, cursor, k);
            return;
        }
        for (p, name) in POCKET_ART.iter().enumerate().take(self.shown_pockets()) {
            let suffix = if p == self.pocket { "-selected" } else { "" };
            let tab = Rect::new(8.0 + 64.0 * p as f64, 4.0, 64.0, 64.0);
            if let Some(image) = self.picture(&art(&format!("bag-pocket-{name}{suffix}"))) {
                canvas.draw_picture(image, (tab.x * k, tab.y * k), (tab.w * k, tab.h * k), 1.0);
            }
            if p == self.pocket && self.focus == Focus::Pockets && !self.return_selected {
                focus_frame(canvas, tab, k);
            }
        }
        let visible = self.visible(entries);
        let selected = self.selected.min(visible.len().saturating_sub(1));
        for i in 0..6 {
            let rect = slot_rect(i);
            let on = self.focus == Focus::Grid && !self.return_selected && i == selected;
            match visible.get(i) {
                Some(entry) if self.moving.as_ref().is_some_and(|m| *m != entry.id) => {
                    self.move_target(canvas, fonts, entry, rect, on, k)
                }
                Some(entry) => self.slot_face(canvas, fonts, entry, rect, on, k),
                // `sMoveModeFillBgParam` clears the slots past the last item.
                None if self.moving.is_some() => {}
                None => dashed_frame(canvas, rect, k),
            }
        }
        // The footer: ◀ page / pages ▶, then 돌아가기.
        let pages = Self::page_count(entries);
        page_arrow(
            canvas,
            Rect::new(4.0, 334.0, 44.0, 44.0),
            false,
            self.page > 0,
            k,
        );
        let (label, right) = page_label(fonts, entries, self.page);
        let y = FOOTER_TOP + (48.0 - fonts.line_height(PAGE_STYLE.face, PAGE_STYLE.size)) / 2.0;
        text::draw(fonts, canvas, PAGE_STYLE, &label, (64.0, y), k, 1.0);
        page_arrow(
            canvas,
            Rect::new(right + 16.0, 334.0, 44.0, 44.0),
            true,
            self.page + 1 < pages,
            k,
        );
        if self.focus == Focus::Pages && !self.return_selected {
            focus_frame(canvas, Rect::new(0.0, 330.0, right + 64.0, 52.0), k);
        }
        let state = if self.return_selected {
            ButtonState::Selected
        } else {
            ButtonState::Normal
        };
        let title = language.s("돌아가기");
        hgss::button(
            canvas,
            fonts,
            &title,
            return_rect(fonts, &title),
            state,
            false,
            k,
        );
        // HGSS MOVE prints "Move the {item}." on the top screen; here it covers the pocket icons.
        if let Some(entry) = self
            .moving
            .as_ref()
            .and_then(|m| entries.iter().find(|e| e.id == *m))
        {
            hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 68.0), color, 1.0, k);
            let line = language.t("{item|을/를} 어디로 옮길까요?", &[("item", &entry.name)]);
            message_window(canvas, fonts, &line, Rect::new(0.0, 10.0, 512.0, 48.0), k);
        }
    }

    /// `moveTargetSlot`: another item's slot is only its name plate; the round pointer marks the cursor.
    fn move_target(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        entry: &Entry,
        slot: Rect,
        on: bool,
        k: f64,
    ) {
        let plate = Rect::new(
            slot.x + 32.0,
            slot.y + slot.h - 4.0 - 48.0,
            slot.w - 32.0,
            48.0,
        );
        hgss::fill_frame(canvas, plate, hgss::RADIUS_CONTROL, 1.0, SLOT_GREY, 1.0, k);
        let inner = plate.inset(1.0);
        for (from, step) in [(0.0, 4.0), (2.0, 2.0), (4.0, 0.0)] {
            let to = if from < 4.0 { from + 2.0 } else { 17.0 };
            canvas.tint_rect(
                (inner.x + step) * k,
                (inner.y + from) * k,
                (inner.x + inner.w - step) * k,
                (inner.y + to) * k,
                WHITE,
                1.0,
            );
        }
        hgss::stroke_frame(canvas, plate, hgss::RADIUS_CONTROL, 1.0, 2.0, INK, 1.0, k);
        let style = Style::medium(20.0, INK);
        let y = plate.y + (plate.h - fonts.line_height(style.face, style.size)) / 2.0;
        text::draw(
            fonts,
            canvas,
            style,
            &entry.name,
            (plate.x + 28.0, y),
            k,
            1.0,
        );
        if on && let Some(image) = self.picture(&art("bag-move-cursor")) {
            canvas.draw_picture(
                image,
                ((plate.x - 36.0) * k, (plate.y - 30.0) * k),
                (64.0 * k, 64.0 * k),
                1.0,
            );
        }
    }

    /// The TRASH screen (`BAG_BG_LAYOUT_TRASH`): the count box with its arrows and the two buttons, then the
    /// question with YES/NO and the result.
    #[allow(clippy::too_many_arguments)]
    fn toss_screen(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        entry: &Entry,
        step: TossStep,
        count: u8,
        k: f64,
    ) {
        self.backdrop(canvas, fonts, entry, 106.0, k);
        let name = entry.name.as_str();
        let number = count.to_string();
        let dialogue = Style::medium(20.0, INK);
        match step {
            TossStep::Quantity => {
                let maximum = entry.quantity.max(1);
                let boxed = Rect::new(192.0, 208.0, 336.0, 82.0);
                hgss::fill_frame(canvas, boxed, hgss::RADIUS_CONTROL, 1.0, SLOT_GREY, 1.0, k);
                hgss::stroke_frame(canvas, boxed, hgss::RADIUS_CONTROL, 1.0, 2.0, INK, 1.0, k);
                let centred = |canvas: &mut Canvas, s: &str, x: f64| {
                    let w = fonts.width(dialogue, s);
                    let y = 228.0 + (40.0 - fonts.line_height(dialogue.face, dialogue.size)) / 2.0;
                    text::draw(
                        fonts,
                        canvas,
                        dialogue,
                        s,
                        (x + (48.0 - w) / 2.0, y),
                        k,
                        1.0,
                    );
                };
                centred(canvas, "×", 204.0);
                hgss::fill_frame(
                    canvas,
                    Rect::new(246.0, 228.0, 178.0, 40.0),
                    6.0,
                    0.0,
                    WHITE,
                    1.0,
                    k,
                );
                for (i, digit) in format!("{count:03}").chars().enumerate() {
                    centred(canvas, &digit.to_string(), 248.0 + 64.0 * i as f64);
                }
                for (_, x) in toss_columns(maximum) {
                    for (file, y) in [("bag-quantity-up", 176.0), ("bag-quantity-down", 272.0)] {
                        if let Some(image) = self.picture(&art(file)) {
                            canvas.draw_picture(
                                image,
                                ((x - 16.0) * 2.0 * k, y * k),
                                (64.0 * k, 48.0 * k),
                                1.0,
                            );
                        }
                    }
                }
                for (rect, file, title) in [
                    (TOSS_BUTTON, "bag-trash-button", language.s("버린다")),
                    (
                        TOSS_CANCEL,
                        "bag-trash-cancel",
                        language.c("그만둔다", "bag"),
                    ),
                ] {
                    if let Some(image) = self.picture(&art(file)) {
                        canvas.draw_picture(
                            image,
                            (rect.x * k, rect.y * k),
                            (rect.w * k, rect.h * k),
                            1.0,
                        );
                    }
                    let label = Style::medium(20.0, WHITE);
                    let y =
                        rect.y + 16.0 + (32.0 - fonts.line_height(label.face, label.size)) / 2.0;
                    text::draw(fonts, canvas, label, &title, (rect.x + 42.0, y), k, 1.0);
                }
            }
            TossStep::Confirm { yes } => {
                let titles = [language.s("예"), language.s("아니요")];
                let titles = [titles[0].as_str(), titles[1].as_str()];
                let (w, h) = super::field::choices_size(fonts, &titles);
                let frame = self.picture(FIELD_WINDOW);
                let at = (504.0 - w, 384.0 - super::field::DIALOGUE_HEIGHT - 8.0 - h);
                super::field::choices(canvas, fonts, frame, &titles, usize::from(!yes), at, k);
                let line = language.t(
                    "{item|을/를} {count}개\n버려도 괜찮습니까?",
                    &[("item", name), ("count", &number)],
                );
                super::field::continue_window(canvas, fonts, &line, false, k);
            }
            TossStep::Done => {
                let line = language.t(
                    "{item|을/를} {count}개 버렸다.",
                    &[("item", name), ("count", &number)],
                );
                super::field::continue_window(canvas, fonts, &line, true, k);
            }
        }
    }

    /// The TRASH screen's touch targets.
    #[allow(clippy::too_many_arguments)]
    fn toss_pointer(
        &mut self,
        point: Point,
        click: bool,
        fonts: &Fonts,
        step: TossStep,
        count: u8,
        pockets: &[Vec<Entry>],
        language: Language,
    ) -> Option<Action> {
        let maximum = self.selected(pockets).map_or(1, |e| e.quantity.max(1));
        if !click {
            if let TossStep::Confirm { .. } = step {
                let titles = [language.s("예"), language.s("아니요")];
                let (w, h) = super::field::choices_size(fonts, &[&titles[0], &titles[1]]);
                let top = 384.0 - super::field::DIALOGUE_HEIGHT - 8.0 - h + 16.0;
                let row = (0..2).find(|&i| {
                    Rect::new(
                        504.0 - w,
                        top + i as f64 * super::field::DIALOGUE_LINE,
                        w,
                        32.0,
                    )
                    .contains(point)
                })?;
                self.toss = Some((TossStep::Confirm { yes: row == 0 }, count));
            }
            return None;
        }
        match step {
            TossStep::Quantity => {
                if TOSS_BUTTON.contains(point) {
                    return self.toss_key(Key::Confirm, step, count, maximum);
                }
                if TOSS_CANCEL.contains(point) {
                    self.dismiss();
                    return None;
                }
                for (delta, x) in toss_columns(maximum) {
                    let left = (x - 16.0) * 2.0;
                    if Rect::new(left, 176.0, 64.0, 48.0).contains(point) {
                        self.toss = Some((step, toss_tap(count, delta, maximum)));
                    } else if Rect::new(left, 272.0, 64.0, 48.0).contains(point) {
                        self.toss = Some((step, toss_tap(count, -delta, maximum)));
                    }
                }
                None
            }
            TossStep::Confirm { .. } => {
                self.toss_pointer(point, false, fonts, step, count, pockets, language);
                let Some((TossStep::Confirm { yes }, _)) = self.toss else {
                    return None;
                };
                let titles = [language.s("예"), language.s("아니요")];
                let (w, h) = super::field::choices_size(fonts, &[&titles[0], &titles[1]]);
                let window = Rect::new(
                    504.0 - w,
                    384.0 - super::field::DIALOGUE_HEIGHT - 8.0 - h,
                    w,
                    h,
                );
                if window.contains(point) {
                    return self.toss_key(Key::Confirm, TossStep::Confirm { yes }, count, maximum);
                }
                None
            }
            TossStep::Done => self.toss_key(Key::Confirm, step, count, maximum),
        }
    }

    /// `itemMenuBackdrop`: the header rows and the item's plate at `plate_top`.
    fn backdrop(&self, canvas: &mut Canvas, fonts: &Fonts, entry: &Entry, plate_top: f64, k: f64) {
        let bands: [(f64, u32, f64); 7] = [
            (32.0, 0xFFFFFF, 1.0),
            (4.0, 0xDEDEDE, 1.0),
            (24.0, 0xBDBDBD, 1.0),
            (4.0, 0x8C8C8C, 1.0),
            (4.0, 0x4A4A4A, 1.0),
            (4.0, 0x000000, 0.14),
            (4.0, 0x000000, 0.07),
        ];
        let mut y = 0.0;
        for (h, color, opacity) in bands {
            hgss::fill_rect(canvas, Rect::new(0.0, y, 512.0, h), color, opacity, k);
            y += h;
        }
        self.slot_face(
            canvas,
            fonts,
            entry,
            Rect::new(134.0, plate_top, 244.0, SLOT_H),
            false,
            k,
        );
    }

    /// `slotFace`: the icon, the name on the white band and the count right-aligned on the grey band.
    fn slot_face(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        entry: &Entry,
        rect: Rect,
        on: bool,
        k: f64,
    ) {
        gradient_plate(canvas, rect, k);
        if let Some(icon) = self.picture(&icon(entry)) {
            canvas.draw_picture(
                icon,
                ((rect.x + 6.0) * k, (rect.y + 6.0) * k),
                (64.0 * k, 64.0 * k),
                1.0,
            );
        }
        let name = Style::medium(20.0, INK);
        let top = rect.y + 6.0;
        let line = |size| (32.0 - fonts.line_height(Face::Regular, size)) / 2.0;
        text::draw(
            fonts,
            canvas,
            name,
            &entry.name,
            (rect.x + 74.0, top + line(20.0)),
            k,
            1.0,
        );
        let count = Style::medium(18.0, INK);
        let label = format!("×{}", entry.quantity);
        let width = fonts.width(count, &label);
        let right = rect.x + rect.w - 6.0 - 8.0;
        text::draw(
            fonts,
            canvas,
            count,
            &label,
            (right - width, top + 32.0),
            k,
            1.0,
        );
        let (line_width, color) = if on { (4.0, SELECTION) } else { (2.0, INK) };
        hgss::stroke_frame(
            canvas,
            rect,
            hgss::RADIUS_CONTROL,
            1.0,
            line_width,
            color,
            1.0,
            k,
        );
        if on {
            hgss::stroke_frame(
                canvas,
                rect.inset(3.0),
                hgss::RADIUS_CONTROL,
                1.0,
                1.0,
                WHITE,
                1.0,
                k,
            );
        }
    }

    /// The item menu screen (`BAG_BG_LAYOUT_CONTEXT`): the "어떻게 할까요?" window, the item's plate, its
    /// description and the menu.
    fn item_menu(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        entry: &Entry,
        cursor: usize,
        k: f64,
    ) {
        // NSCR 45's header rows.
        self.backdrop(canvas, fonts, entry, 80.0, k);
        // The top screen's description in a framed window above the menu.
        let band = Rect::new(16.0, 162.0, 480.0, 90.0);
        hgss::fill_frame(canvas, band, hgss::RADIUS_CONTROL, 1.0, WHITE, 1.0, k);
        hgss::stroke_frame(canvas, band, hgss::RADIUS_CONTROL, 1.0, 2.0, INK, 1.0, k);
        let style = Style::medium(20.0, INK);
        let lines = text::wrap(fonts, style, &entry.description, band.w - 32.0);
        let line_h = fonts.line_height(style.face, style.size) + 4.0;
        let block = line_h * lines.len().min(3) as f64 - 4.0;
        for (i, line) in lines.iter().take(3).enumerate() {
            let y = band.y + (band.h - block) / 2.0 + i as f64 * line_h;
            text::draw(fonts, canvas, style, line, (band.x + 16.0, y), k, 1.0);
        }
        // "{item} is selected." over the header.
        let prompt = language.t("{item|을/를} 어떻게 할까요?", &[("item", &entry.name)]);
        message_window(canvas, fonts, &prompt, Rect::new(0.0, 0.0, 512.0, 64.0), k);
        // The menu.
        let titles = menu_titles(entry, self.pocket, language);
        for (i, rect) in MENU_SLOTS.iter().enumerate() {
            let cancel = i == MENU_CANCEL;
            let title = if cancel {
                Some(language.c("그만둔다", "bag"))
            } else {
                titles[i].as_ref().map(|(t, _)| t.clone())
            };
            match title {
                Some(title) => {
                    let base = if cancel {
                        "bag-cancel-button"
                    } else {
                        "bag-menu-button"
                    };
                    if let Some(image) = self.picture(&art(base)) {
                        canvas.draw_picture(
                            image,
                            (rect.x * k, rect.y * k),
                            (rect.w * k, rect.h * k),
                            1.0,
                        );
                    }
                    let label = Style::medium(20.0, WHITE);
                    let room = if cancel { 96.0 } else { 160.0 };
                    let width = fonts.width(label, &title);
                    let x = rect.x + (rect.w - room) / 2.0 + (room - width) / 2.0;
                    let y = rect.y + (rect.h - fonts.line_height(label.face, label.size)) / 2.0;
                    text::draw(fonts, canvas, label, &title, (x, y), k, 1.0);
                }
                None => dashed_frame(
                    canvas,
                    Rect::new(rect.x + 4.0, rect.y + 8.0, rect.w - 8.0, rect.h - 16.0),
                    k,
                ),
            }
            if i == cursor {
                let base = if cancel {
                    "bag-cancel-cursor"
                } else {
                    "bag-menu-cursor"
                };
                if let Some(image) = self.picture(&art(base)) {
                    canvas.draw_picture(
                        image,
                        (rect.x * k, rect.y * k),
                        (rect.w * k, rect.h * k),
                        1.0,
                    );
                }
            }
        }
    }
}

const PAGE_STYLE: Style = Style::medium(18.0, WHITE);
const FIELD_WINDOW: &str = "HGSSFieldWindowArtwork/field-window.png";

/// `messageWindow`: one line in a white window with the gold frame.
fn message_window(canvas: &mut Canvas, fonts: &Fonts, line: &str, window: Rect, k: f64) {
    let style = Style::medium(20.0, INK);
    hgss::fill_frame(canvas, window, hgss::RADIUS_CONTROL, 1.0, WHITE, 1.0, k);
    hgss::stroke_frame(canvas, window, hgss::RADIUS_CONTROL, 1.0, 4.0, GOLD, 1.0, k);
    let y = window.y + (window.h - fonts.line_height(style.face, style.size)) / 2.0;
    text::draw(fonts, canvas, style, line, (window.x + 12.0, y), k, 1.0);
}

/// "page / pages" and where it ends: the right arrow sits 16 points after it.
fn page_label(fonts: &Fonts, entries: &[Entry], page: usize) -> (String, f64) {
    let label = format!("{} / {}", page + 1, Bag::page_count(entries));
    let right = 64.0 + fonts.width(PAGE_STYLE, &label);
    (label, right)
}

/// `HGSSButtonStyle` hugs its label inside the 124-point `.frame(width:)`, centred in it.
fn return_rect(fonts: &Fonts, title: &str) -> Rect {
    let w = hgss::button_width(fonts, title);
    Rect {
        x: RETURN.x + (RETURN.w - w) / 2.0,
        w,
        ..RETURN
    }
}

/// The slot plate: grey, with a white name band fading out between 42% and 60% of its height.
fn gradient_plate(canvas: &mut Canvas, rect: Rect, k: f64) {
    hgss::fill_frame(canvas, rect, hgss::RADIUS_CONTROL, 1.0, SLOT_GREY, 1.0, k);
    let inner = rect.inset(1.0);
    let (top, bottom) = (inner.y * k, (inner.y + inner.h) * k);
    let mut y = top.floor();
    while y < bottom {
        let t = ((y + 0.5) / k - inner.y) / inner.h;
        let alpha = if t <= 0.42 {
            1.0
        } else {
            ((0.6 - t) / 0.18).clamp(0.0, 1.0)
        };
        if alpha <= 0.0 {
            break;
        }
        // The frame's 2-point steps at the top corners.
        let from_top = (y + 0.5) / k - inner.y;
        let step = if from_top < 2.0 {
            4.0
        } else if from_top < 4.0 {
            2.0
        } else {
            0.0
        };
        canvas.tint_rect(
            (inner.x + step) * k,
            y,
            (inner.x + inner.w - step) * k,
            y + 1.0,
            WHITE,
            alpha,
        );
        y += 1.0;
    }
}

/// `focusFrame`: a 4-point red frame with a white line inside.
fn focus_frame(canvas: &mut Canvas, rect: Rect, k: f64) {
    hgss::stroke_frame(
        canvas,
        rect,
        hgss::RADIUS_CONTROL,
        1.0,
        4.0,
        SELECTION,
        1.0,
        k,
    );
    hgss::stroke_frame(
        canvas,
        rect.inset(3.0),
        hgss::RADIUS_CONTROL,
        1.0,
        1.0,
        WHITE,
        1.0,
        k,
    );
}

/// `HGSSPageArrow`: a half-blue triangle with a white edge, dimmed to 30% when it cannot turn.
pub(crate) fn page_arrow(canvas: &mut Canvas, rect: Rect, right: bool, enabled: bool, k: f64) {
    let x = |dx: f64| {
        if right {
            rect.x + dx
        } else {
            rect.x + rect.w - dx
        }
    };
    let path = vec![
        (x(2.0), rect.y + 2.0),
        (x(rect.w - 2.0), rect.y + rect.h / 2.0),
        (x(2.0), rect.y + rect.h - 2.0),
    ];
    let opacity = if enabled { 1.0 } else { 0.3 };
    let mut layer = Canvas::new(canvas.width, canvas.height, 0);
    hgss::fill_path(&mut layer, path.clone(), 0x0000FF, 0.5, k);
    hgss::stroke_path(&mut layer, &path, 2.0, WHITE, 1.0, k);
    let (w, h) = (layer.width, layer.height);
    canvas.draw_scaled(
        &layer.pixels,
        w,
        h,
        (0.0, 0.0),
        (f64::from(w), f64::from(h)),
        opacity,
    );
}

/// The empty slot's outline: `HGSSFrame().stroke(.white.opacity(0.65), lineWidth: 2, dash: [3, 3])`.
fn dashed_frame(canvas: &mut Canvas, rect: Rect, k: f64) {
    let mut path = hgss::frame_path(rect, hgss::RADIUS_CONTROL, 1.0);
    if let Some(&first) = path.first() {
        path.push(first);
    }
    let mut quads = Vec::new();
    let mut walked = 0.0_f64;
    for pair in path.windows(2) {
        let ((ax, ay), (bx, by)) = (pair[0], pair[1]);
        let length = (bx - ax).hypot(by - ay);
        if length == 0.0 {
            continue;
        }
        let (ux, uy) = ((bx - ax) / length, (by - ay) / length);
        let mut s = 0.0;
        while s < length {
            let phase = walked % 6.0;
            let run = if phase < 3.0 {
                3.0 - phase
            } else {
                6.0 - phase
            };
            let end = (s + run).min(length);
            if phase < 3.0 {
                let (x0, y0, x1, y1) = (ax + ux * s, ay + uy * s, ax + ux * end, ay + uy * end);
                let (nx, ny) = (-uy, ux);
                quads.push(
                    [
                        (x0 + nx, y0 + ny),
                        (x1 + nx, y1 + ny),
                        (x1 - nx, y1 - ny),
                        (x0 - nx, y0 - ny),
                    ]
                    .map(|(x, y)| (x * k, y * k))
                    .to_vec(),
                );
            }
            walked += end - s;
            s = end;
        }
    }
    for quad in quads {
        canvas.fill_rings(&[quad], WHITE, 0.65);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(id: &str, category: &str) -> Entry {
        Entry {
            id: id.into(),
            sprite: id.into(),
            name: id.into(),
            quantity: 1,
            description: String::new(),
            category: category.into(),
            tossable: true,
            holdable: true,
        }
    }

    #[test]
    fn the_toss_count_wraps_by_one_and_stops_by_ten() {
        assert_eq!(toss_step(12, Key::Up, 12), 1);
        assert_eq!(toss_step(1, Key::Down, 12), 12);
        assert_eq!(toss_step(5, Key::Right, 12), 12);
        assert_eq!(toss_step(5, Key::Left, 12), 1);
        assert_eq!(toss_tap(12, 10, 12), 1);
        assert_eq!(toss_tap(1, -10, 12), 12);
        assert_eq!(toss_tap(2, -10, 12), 1);
    }

    #[test]
    fn the_item_menu_has_the_hgss_slots() {
        let language = Language::Korean;
        let titles =
            |e: &Entry, pocket| menu_titles(e, pocket, language).map(|t| t.map(|(_, a)| a));
        assert_eq!(
            titles(&entry("potion", "medicine"), 0),
            [
                Some(Action::Use),
                Some(Action::Toss),
                Some(Action::Give),
                Some(Action::Move)
            ]
        );
        assert_eq!(
            titles(&entry("pokeBall", "balls"), 1)[0],
            None,
            "balls are for battle"
        );
        let share = Entry {
            tossable: false,
            ..entry("expShare", "items")
        };
        assert_eq!(
            titles(&share, 4),
            [Some(Action::Give), Some(Action::Move), None, None]
        );
    }

    #[test]
    fn arrows_reach_the_pockets_pages_and_return() {
        let pockets = vec![
            vec![entry("potion", "medicine"), entry("ether", "pp")],
            vec![],
            vec![],
            vec![],
            vec![],
        ];
        let mut bag = Bag {
            pocket: 0,
            page: 0,
            selected: 0,
            focus: Focus::Grid,
            return_selected: false,
            menu: None,
            gives_directly: false,
            in_battle: false,
            recovery_only: false,
            toss: None,
            moving: None,
            confirmation: None,
            pictures: Vec::new(),
        };
        let language = Language::Korean;
        bag.key(Key::Up, &pockets, language);
        assert_eq!(bag.focus, Focus::Pockets);
        bag.key(Key::Right, &pockets, language);
        assert_eq!(bag.pocket, 1);
        bag.key(Key::Down, &pockets, language);
        assert_eq!(
            bag.focus,
            Focus::Pages,
            "an empty pocket goes straight to the page arrows"
        );
        bag.key(Key::Right, &pockets, language);
        assert!(bag.return_selected);
        assert_eq!(
            bag.key(Key::Confirm, &pockets, language),
            Some(Action::Close)
        );
    }
}
