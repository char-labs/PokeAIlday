//! `HGSSShopScreen` with the shop half of `HGSSItemBrowser`: the HGSS mart touch screen drawn from the original
//! artwork, six products a page, the quantity box and the YES/NO buttons. Every coordinate is a DS pixel (×2 here).

use std::rc::Rc;

use super::field::{self, DIALOGUE_LINE};
use super::hgss::{self, Rect};
use super::keys::{self, Key};
use super::text::{self, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;

/// `HGSSShopScreen.ink`.
const INK: u32 = 0x5A5A6B;
const WHITE: u32 = 0xFFFFFF;
/// `HGSS.Fit.tight`.
const TIGHT: f64 = 0.6;

/// What a shop is paid in: yen at the Friendly Shop, Battle Points at the exchange counters.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Currency {
    Yen,
    BattlePoints,
}

impl Currency {
    pub fn amount(self, value: u32, language: Language) -> String {
        match self {
            Currency::Yen => language.t("{money}원", &[("money", &value.to_string())]),
            Currency::BattlePoints => format!("{value} BP"),
        }
    }
    fn balance_title(self, language: Language) -> String {
        match self {
            Currency::Yen => language.s("소지금"),
            Currency::BattlePoints => "BP".into(),
        }
    }
    fn buy_title(self, language: Language) -> String {
        language.s(match self {
            Currency::Yen => "산다",
            Currency::BattlePoints => "교환",
        })
    }
    fn quantity_question(self, item: &str, language: Language) -> String {
        let source = match self {
            Currency::Yen => "{item|을/를} 몇 개 살까요?",
            Currency::BattlePoints => "{item|을/를} 몇 개 교환할까요?",
        };
        language.t(source, &[("item", item)])
    }
    fn confirmation(self, item: &str, quantity: u32, total: u32, language: Language) -> String {
        let source = match self {
            Currency::Yen => "{item} {quantity}개, {total}원이에요. 괜찮을까요?",
            Currency::BattlePoints => "{item} {quantity}개,\n{total} BP예요. 괜찮을까요?",
        };
        let (quantity, total) = (quantity.to_string(), total.to_string());
        language.t(
            source,
            &[("item", item), ("quantity", &quantity), ("total", &total)],
        )
    }
}

/// One product: `HGSSItemBrowser.Entry` as the shop fills it.
#[derive(Clone, Debug, PartialEq)]
pub struct Entry {
    pub item: String,
    /// The icon's resource path (`icon_path`).
    pub sprite: String,
    /// `itemName`: the slot's name.
    pub name: String,
    /// The price as the slot shows it.
    pub detail: String,
    /// `shopUsageDescription`, under the question.
    pub description: String,
    /// What the message shows when the product cannot be bought and has no refusal.
    pub explanation: String,
    pub can_act: bool,
    /// The quantity box's ceiling (`purchasableQuantity`).
    pub maximum: u32,
    pub unit_price: u32,
    pub held: u8,
    pub refusal: Option<String>,
    /// The unlock condition shown under the held count.
    pub requirement: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Buy { item: String, quantity: u32 },
    Close,
}

#[derive(Clone, Debug, PartialEq)]
enum Mode {
    List,
    Quantity(u32),
    Confirm,
    Message(String),
}

pub struct Shop {
    pub entries: Vec<Entry>,
    pub money: u32,
    pub currency: Currency,
    page: usize,
    /// The selected slot on the page.
    selected: usize,
    return_selected: bool,
    /// A product is open: its quantity box, its question or its message.
    open: bool,
    quantity: u32,
    confirming: bool,
    yes: bool,
    /// A result or notice the player dismisses with any button.
    message: Option<String>,
    pictures: Vec<(String, Option<Rc<Image>>)>,
}

/// `TechnicalMachineIcon`'s disc art for a machine, `ItemSprites` for the rest (as the bag draws them).
pub fn icon_path(item: &crate::items::ItemData) -> String {
    if item.category == "technicalMachines" {
        format!("HGSSBagArtwork/item-{}.png", item.id)
    } else {
        format!("ItemSprites/item-{}.png", item.sprite)
    }
}

/// The pictures the shop reads, for the loading worker; `sprites` are icon paths.
pub fn picture_names(sprites: &[String]) -> Vec<String> {
    let mut names: Vec<String> = [
        "shop-list",
        "shop-slot",
        "shop-quantity",
        "shop-confirm",
        "shop-cursor-slot",
        "shop-cursor-back",
        "shop-page-left",
        "shop-page-right",
        "shop-back",
        "shop-back-b",
        "shop-up",
        "shop-down",
        "shop-buy",
        "shop-yes",
        "shop-yes-selected",
        "shop-no",
        "shop-no-selected",
    ]
    .iter()
    .map(|n| format!("HGSSShopArtwork/{n}.png"))
    .collect();
    names.extend(sprites.iter().cloned());
    names
}

/// OBJ cell origins relative to the sprite position (`shop-artwork-manifest.json`).
fn anchor(name: &str) -> (f64, f64) {
    match name {
        "shop-cursor-slot" => (-48.0, -24.0),
        "shop-cursor-page" | "shop-page-left" | "shop-page-right" => (-24.0, -16.0),
        "shop-cursor-back" | "shop-back" => (-32.0, -16.0),
        "shop-back-b" => (-48.0, -16.0),
        "shop-up" => (-16.0, -16.0),
        "shop-down" => (-16.0, -24.0),
        "shop-buy" => (-40.0, -16.0),
        _ => (0.0, 0.0),
    }
}

const ICON_CENTERS: [(f64, f64); 6] = [
    (22.0, 59.0),
    (150.0, 59.0),
    (22.0, 100.0),
    (150.0, 100.0),
    (22.0, 139.0),
    (150.0, 139.0),
];

#[derive(Clone, Copy, PartialEq)]
enum Align {
    Leading,
    Centre,
    Trailing,
}

impl Shop {
    pub fn new(
        entries: Vec<Entry>,
        money: u32,
        currency: Currency,
        notice: Option<String>,
        pictures: Vec<(String, Option<Rc<Image>>)>,
    ) -> Shop {
        Shop {
            entries,
            money,
            currency,
            page: 0,
            selected: 0,
            return_selected: false,
            open: false,
            quantity: 1,
            confirming: false,
            yes: true,
            message: notice,
            pictures,
        }
    }

    fn page_count(&self) -> usize {
        self.entries.len().div_ceil(6).max(1)
    }

    fn visible(&self) -> &[Entry] {
        let start = (self.page * 6).min(self.entries.len());
        &self.entries[start..(start + 6).min(self.entries.len())]
    }

    fn entry(&self) -> Option<&Entry> {
        self.visible()
            .get(self.selected)
            .or_else(|| self.visible().first())
    }

    /// `quantityMaximum`: the quantity box shows while a purchasable product is open and nothing is pending.
    fn maximum(&self) -> Option<u32> {
        let e = self.entry()?;
        (self.open && self.message.is_none() && e.can_act && e.maximum > 0).then_some(e.maximum)
    }

    fn mode(&self) -> Mode {
        if !self.open {
            return match &self.message {
                Some(m) => Mode::Message(m.clone()),
                None => Mode::List,
            };
        }
        let Some(e) = self.entry() else {
            return Mode::List;
        };
        if let Some(maximum) = self.maximum() {
            return if self.confirming {
                Mode::Confirm
            } else {
                Mode::Quantity(maximum)
            };
        }
        Mode::Message(
            self.message
                .clone()
                .or_else(|| e.refusal.clone())
                .unwrap_or_else(|| e.explanation.clone()),
        )
    }

    /// The purchase went through or was refused: the result line, the products and the money afterwards.
    pub fn bought(&mut self, line: String, entries: Vec<Entry>, money: u32) {
        self.entries = entries;
        self.money = money;
        self.message = Some(line);
        self.confirming = false;
        self.page = self.page.min(self.page_count() - 1);
    }

    fn dismiss(&mut self) {
        self.open = false;
        self.message = None;
        self.confirming = false;
    }

    fn open_slot(&mut self, index: usize) {
        self.selected = index;
        self.return_selected = false;
        self.open = true;
        self.quantity = 1;
        self.confirming = false;
        self.yes = true;
    }

    fn buy(&mut self) -> Option<Action> {
        let item = self.entry()?.item.clone();
        self.confirming = false;
        Some(Action::Buy {
            item,
            quantity: self.quantity,
        })
    }

    fn change_page(&mut self, delta: i32) {
        let next = (self.page as i32 + delta).clamp(0, self.page_count() as i32 - 1) as usize;
        if next != self.page {
            self.page = next;
            self.selected = 0;
            self.return_selected = false;
        }
    }

    /// `HGSSItemBrowser.step`: ↑/↓ ±1 wrapping between 1 and the maximum, ←/→ ±10 stopping at the ends.
    pub fn step(quantity: u32, key: Key, maximum: u32) -> u32 {
        match key {
            Key::Up if quantity >= maximum => 1,
            Key::Up => quantity + 1,
            Key::Down if quantity <= 1 => maximum,
            Key::Down => quantity - 1,
            Key::Right => (quantity + 10).min(maximum),
            Key::Left => quantity.saturating_sub(10).max(1),
            _ => quantity,
        }
    }

    /// `HGSSItemBrowser.tap`: every touch arrow wraps at its end.
    pub fn tap(quantity: u32, delta: i32, maximum: u32) -> u32 {
        if delta > 0 {
            if quantity >= maximum {
                1
            } else {
                (quantity + delta as u32).min(maximum)
            }
        } else if quantity <= 1 {
            maximum
        } else {
            (quantity as i32 + delta).max(1) as u32
        }
    }

    pub fn key(&mut self, key: Key) -> Option<Action> {
        if matches!(self.mode(), Mode::Message(_)) {
            if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                self.dismiss();
            }
            return None;
        }
        if let Some(maximum) = self.maximum() {
            if self.confirming {
                match key {
                    Key::Up | Key::Down | Key::Left | Key::Right => self.yes = !self.yes,
                    Key::Confirm if self.yes => return self.buy(),
                    Key::Confirm | Key::Cancel | Key::Back => self.confirming = false,
                    _ => {}
                }
            } else {
                match key {
                    Key::Up | Key::Down | Key::Left | Key::Right => {
                        self.quantity = Self::step(self.quantity, key, maximum)
                    }
                    Key::Confirm => (self.yes, self.confirming) = (true, true),
                    Key::Cancel | Key::Back => self.dismiss(),
                    _ => {}
                }
            }
            return None;
        }
        match key {
            Key::Cancel | Key::Back => return Some(Action::Close),
            Key::Confirm if self.return_selected => return Some(Action::Close),
            Key::Confirm if !self.visible().is_empty() => self.open_slot(self.selected),
            Key::PreviousPage => self.change_page(-1),
            Key::NextPage => self.change_page(1),
            Key::Up | Key::Down | Key::Left | Key::Right | Key::Number(_) => {
                self.move_selection(key)
            }
            _ => {}
        }
        None
    }

    /// `moveShopSelection`: ← → turn the page at the edges, ↓ past the last row reaches RETURN.
    fn move_selection(&mut self, key: Key) {
        let count = self.visible().len();
        if count == 0 {
            return;
        }
        let index = self.selected.min(count - 1);
        if let Key::Number(n) = key {
            if (1..=count as i32).contains(&n) {
                (self.selected, self.return_selected) = (n as usize - 1, false);
            }
            return;
        }
        if self.return_selected {
            if key == Key::Up {
                self.return_selected = false;
            }
            return;
        }
        match key {
            Key::Left if index.is_multiple_of(2) => self.change_page(-1),
            Key::Right if !index.is_multiple_of(2) => self.change_page(1),
            Key::Down if index + 2 >= count => self.return_selected = true,
            _ => self.selected = keys::grid_move(key, index as i32, count as i32, 2) as usize,
        }
    }

    fn picture(&self, name: &str) -> Option<&Image> {
        self.pictures
            .iter()
            .find(|(n, _)| n == name)
            .and_then(|(_, i)| i.as_deref())
    }

    fn art(&self, name: &str) -> Option<&Image> {
        self.picture(&format!("HGSSShopArtwork/{name}.png"))
    }

    /// A control's hit area in content points.
    fn control_rect(&self, name: &str, x: f64, y: f64) -> Rect {
        let (ax, ay) = anchor(name);
        let (w, h) = self
            .art(name)
            .map_or((32.0, 32.0), |i| (f64::from(i.width), f64::from(i.height)));
        Rect::new((x + ax) * 2.0, (y + ay) * 2.0, w * 2.0, h * 2.0)
    }

    /// A click at a point of the 512 × 384 content.
    pub fn click(&mut self, point: (f64, f64)) -> Option<Action> {
        match self.mode() {
            Mode::Message(_) => {
                self.dismiss();
                None
            }
            Mode::List => {
                for i in 0..self.visible().len() {
                    let (c, r) = ((i % 2) as f64, (i / 2) as f64);
                    let slot = Rect::new(
                        (2.0 + 128.0 * c) * 2.0,
                        (37.0 + 40.0 * r) * 2.0,
                        248.0,
                        76.0,
                    );
                    if slot.contains(point) {
                        self.open_slot(i);
                        return None;
                    }
                }
                if self.page > 0
                    && self
                        .control_rect("shop-page-left", 24.0, 176.0)
                        .contains(point)
                {
                    self.change_page(-1);
                } else if self.page + 1 < self.page_count()
                    && self
                        .control_rect("shop-page-right", 64.0, 176.0)
                        .contains(point)
                {
                    self.change_page(1);
                } else if self.control_rect("shop-back", 224.0, 176.0).contains(point) {
                    return Some(Action::Close);
                }
                None
            }
            Mode::Quantity(maximum) => {
                let mut steps = Vec::new();
                if maximum >= 10 {
                    steps.extend([
                        ("shop-up", 136.0, 104.0, 10),
                        ("shop-down", 136.0, 152.0, -10),
                    ]);
                }
                if maximum > 1 {
                    steps.extend([
                        ("shop-up", 168.0, 104.0, 1),
                        ("shop-down", 168.0, 152.0, -1),
                    ]);
                }
                for (name, x, y, delta) in steps {
                    if self.control_rect(name, x, y).contains(point) {
                        self.quantity = Self::tap(self.quantity, delta, maximum);
                        return None;
                    }
                }
                if self.control_rect("shop-buy", 136.0, 176.0).contains(point) {
                    (self.yes, self.confirming) = (true, true);
                } else if self
                    .control_rect("shop-back-b", 224.0, 176.0)
                    .contains(point)
                {
                    self.dismiss();
                }
                None
            }
            Mode::Confirm => {
                if Rect::new(416.0, 96.0, 96.0, 64.0).contains(point) {
                    return self.buy();
                }
                if Rect::new(416.0, 160.0, 96.0, 64.0).contains(point) {
                    self.confirming = false;
                }
                None
            }
        }
    }

    // MARK: Drawing

    fn image(&self, canvas: &mut Canvas, picture: Option<&Image>, x: f64, y: f64, k: f64) {
        if let Some(i) = picture {
            let (w, h) = (f64::from(i.width) * 2.0, f64::from(i.height) * 2.0);
            canvas.draw_picture(i, (x * 2.0 * k, y * 2.0 * k), (w * k, h * k), 1.0);
        }
    }

    fn sprite(&self, canvas: &mut Canvas, name: &str, x: f64, y: f64, k: f64) {
        let (ax, ay) = anchor(name);
        self.image(canvas, self.art(name), x + ax, y + ay, k);
    }

    fn icon(&self, canvas: &mut Canvas, entry: &Entry, (cx, cy): (f64, f64), k: f64) {
        if let Some(i) = self.picture(&entry.sprite) {
            canvas.draw_picture(
                i,
                ((cx * 2.0 - 32.0) * k, (cy * 2.0 - 32.0) * k),
                (64.0 * k, 64.0 * k),
                1.0,
            );
        }
    }

    /// One 16 px text line at a window position, shrunk down to `TIGHT` to fit (`text(_:x:y:width:)`).
    #[allow(clippy::too_many_arguments)]
    fn text(
        canvas: &mut Canvas,
        fonts: &Fonts,
        line: &str,
        x: f64,
        y: f64,
        width: f64,
        align: Align,
        color: u32,
        k: f64,
    ) {
        let style = field::dialogue_style(color);
        let natural = fonts.width(style, line);
        let room = width * 2.0;
        let scale = if natural > room {
            (room / natural).max(TIGHT)
        } else {
            1.0
        };
        let style = Style {
            size: style.size * scale,
            ..style
        };
        let w = fonts.width(style, line);
        let left = match align {
            Align::Leading => x * 2.0,
            Align::Centre => x * 2.0 + (room - w) / 2.0,
            Align::Trailing => x * 2.0 + room - w,
        };
        let top = y * 2.0 + 2.0 + (32.0 - fonts.line_height(style.face, style.size)) / 2.0;
        text::draw(fonts, canvas, style, line, (left, top), k, 1.0);
    }

    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        match self.mode() {
            Mode::List => self.draw_list(canvas, fonts, language, k),
            Mode::Quantity(maximum) => {
                self.draw_chosen(canvas, fonts, language, "shop-quantity", k);
                self.draw_quantity(canvas, fonts, language, maximum, k);
                self.draw_dialogue(canvas, fonts, &self.prompt(language), true, k);
            }
            Mode::Confirm => {
                self.draw_chosen(canvas, fonts, language, "shop-confirm", k);
                self.draw_choices(canvas, fonts, language, k);
                self.draw_dialogue(canvas, fonts, &self.prompt(language), false, k);
                self.draw_confirm_description(canvas, fonts, k);
            }
            Mode::Message(line) => {
                if self.open {
                    self.draw_chosen(canvas, fonts, language, "shop-confirm", k);
                } else {
                    self.draw_list(canvas, fonts, language, k);
                }
                self.draw_dialogue(canvas, fonts, &line, false, k);
            }
        }
    }

    fn prompt(&self, language: Language) -> String {
        let Some(e) = self.entry() else {
            return String::new();
        };
        if self.confirming {
            self.currency.confirmation(
                &e.name,
                self.quantity,
                e.unit_price * self.quantity,
                language,
            )
        } else {
            self.currency.quantity_question(&e.name, language)
        }
    }

    fn draw_list(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        self.image(canvas, self.art("shop-list"), 0.0, 0.0, k);
        let title = self.currency.balance_title(language);
        Self::text(
            canvas,
            fonts,
            &title,
            8.0,
            0.0,
            72.0,
            Align::Leading,
            WHITE,
            k,
        );
        let money = self.currency.amount(self.money, language);
        Self::text(
            canvas,
            fonts,
            &money,
            8.0,
            16.0,
            72.0,
            Align::Trailing,
            WHITE,
            k,
        );
        let showing_notice = !self.open && self.message.is_some();
        for (i, entry) in self.visible().iter().enumerate() {
            let (c, r) = ((i % 2) as f64, (i / 2) as f64);
            let (x, y) = (2.0 + 128.0 * c, 37.0 + 40.0 * r);
            self.image(canvas, self.art("shop-slot"), x, y, k);
            Self::text(
                canvas,
                fonts,
                &entry.name,
                x + 40.0,
                y + 3.0,
                80.0,
                Align::Leading,
                INK,
                k,
            );
            Self::text(
                canvas,
                fonts,
                &entry.detail,
                x + 66.0,
                y + 19.0,
                54.0,
                Align::Leading,
                INK,
                k,
            );
            self.icon(canvas, entry, ICON_CENTERS[i], k);
            if !self.return_selected && !showing_notice && i == self.selected {
                self.sprite(
                    canvas,
                    "shop-cursor-slot",
                    48.0 + 128.0 * c,
                    56.0 + 40.0 * r,
                    k,
                );
            }
        }
        if self.page > 0 {
            self.sprite(canvas, "shop-page-left", 24.0, 176.0, k);
        }
        if self.page + 1 < self.page_count() {
            self.sprite(canvas, "shop-page-right", 64.0, 176.0, k);
        }
        let pages = format!("{}/{}", self.page + 1, self.page_count());
        Self::text(
            canvas,
            fonts,
            &pages,
            80.0,
            168.0,
            56.0,
            Align::Leading,
            WHITE,
            k,
        );
        self.sprite(canvas, "shop-back", 224.0, 176.0, k);
        Self::text(
            canvas,
            fonts,
            &language.s("돌아가기"),
            196.0,
            168.0,
            56.0,
            Align::Centre,
            WHITE,
            k,
        );
        if self.return_selected {
            self.sprite(canvas, "shop-cursor-back", 224.0, 176.0, k);
        }
    }

    /// The chosen product's plate at the top and the "In Bag" window on the left plate.
    fn draw_chosen(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        background: &str,
        k: f64,
    ) {
        self.image(canvas, self.art(background), 0.0, 0.0, k);
        let Some(e) = self.entry() else { return };
        Self::text(
            canvas,
            fonts,
            &e.name,
            96.0,
            56.0,
            90.0,
            Align::Leading,
            INK,
            k,
        );
        Self::text(
            canvas,
            fonts,
            &e.detail,
            132.0,
            72.0,
            54.0,
            Align::Leading,
            INK,
            k,
        );
        self.icon(canvas, e, (86.0, 76.0), k);
        Self::text(
            canvas,
            fonts,
            &language.s("가진 수"),
            8.0,
            108.0,
            64.0,
            Align::Leading,
            INK,
            k,
        );
        Self::text(
            canvas,
            fonts,
            &e.held.to_string(),
            8.0,
            124.0,
            64.0,
            Align::Trailing,
            INK,
            k,
        );
        if let Some(requirement) = &e.requirement {
            Self::text(
                canvas,
                fonts,
                &language.s("구입 조건"),
                8.0,
                150.0,
                240.0,
                Align::Leading,
                WHITE,
                k,
            );
            Self::text(
                canvas,
                fonts,
                requirement,
                8.0,
                166.0,
                240.0,
                Align::Leading,
                WHITE,
                k,
            );
        }
    }

    fn draw_quantity(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        maximum: u32,
        k: f64,
    ) {
        let q = self.quantity;
        Self::text(
            canvas,
            fonts,
            &(q / 10).to_string(),
            128.0,
            116.0,
            16.0,
            Align::Centre,
            INK,
            k,
        );
        Self::text(
            canvas,
            fonts,
            &(q % 10).to_string(),
            160.0,
            116.0,
            16.0,
            Align::Centre,
            INK,
            k,
        );
        let total = self
            .currency
            .amount(self.entry().map_or(0, |e| e.unit_price) * q, language);
        Self::text(
            canvas,
            fonts,
            &total,
            184.0,
            116.0,
            64.0,
            Align::Trailing,
            INK,
            k,
        );
        // The original hides the tens arrows below ten purchasable items and every arrow at one.
        if maximum >= 10 {
            self.sprite(canvas, "shop-up", 136.0, 104.0, k);
            self.sprite(canvas, "shop-down", 136.0, 152.0, k);
        }
        if maximum > 1 {
            self.sprite(canvas, "shop-up", 168.0, 104.0, k);
            self.sprite(canvas, "shop-down", 168.0, 152.0, k);
        }
        // The original marks these with the DS A and B buttons; Enter buys and Esc goes back.
        self.sprite(canvas, "shop-buy", 136.0, 176.0, k);
        key_cap(canvas, 105.0, 15.0, k);
        enter_glyph(canvas, 105.0 * 2.0 + 15.0, 339.0 + 13.0, k);
        let buy = self.currency.buy_title(language);
        Self::text(
            canvas,
            fonts,
            &buy,
            123.0,
            168.0,
            50.0,
            Align::Leading,
            WHITE,
            k,
        );
        self.sprite(canvas, "shop-back-b", 224.0, 176.0, k);
        key_cap(canvas, 185.0, 17.0, k);
        let esc = Style::medium(12.0, WHITE);
        let ex = 185.0 * 2.0 + (34.0 - fonts.width(esc, "Esc")) / 2.0;
        let ey = 339.0 + (26.0 - fonts.line_height(esc.face, esc.size)) / 2.0;
        text::draw(fonts, canvas, esc, "Esc", (ex, ey), k, 1.0);
        Self::text(
            canvas,
            fonts,
            &language.s("돌아가기"),
            204.0,
            168.0,
            48.0,
            Align::Leading,
            WHITE,
            k,
        );
    }

    /// YesNoPrompt at tile (26, 6): two 48 × 32 buttons stacked on the right edge.
    fn draw_choices(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let rows = [
            (
                "예",
                if self.yes {
                    "shop-yes-selected"
                } else {
                    "shop-yes"
                },
                48.0,
            ),
            (
                "아니요",
                if self.yes {
                    "shop-no"
                } else {
                    "shop-no-selected"
                },
                80.0,
            ),
        ];
        for (title, art, y) in rows {
            self.image(canvas, self.art(art), 208.0, y, k);
            Self::text(
                canvas,
                fonts,
                &language.s(title),
                212.0,
                y + 7.0,
                40.0,
                Align::Centre,
                INK,
                k,
            );
        }
    }

    /// The dialogue window along the top, covering the money header; the quantity box's also names the product.
    fn draw_dialogue(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        line: &str,
        describes: bool,
        k: f64,
    ) {
        let description = describes
            .then(|| self.entry().map(|e| e.description.clone()))
            .flatten();
        let height = if description.is_some() {
            72.0
        } else {
            DIALOGUE_LINE * 2.0
        } + 32.0;
        field::dialogue_frame(canvas, Rect::new(0.0, 0.0, 512.0, height), k);
        let lines = if description.is_some() { 1 } else { 2 };
        let first: Vec<&str> = line.split('\n').take(lines).collect();
        field::dialogue_text(canvas, fonts, &first.join("\n"), (24.0, 16.0), INK, k);
        if let Some(d) = description {
            let top = 16.0 + DIALOGUE_LINE + 6.0;
            compact(
                canvas,
                fonts,
                &d,
                (24.0, top),
                72.0 - DIALOGUE_LINE - 6.0,
                k,
            );
        }
    }

    /// While asking, the product's description keeps its own window along the bottom.
    fn draw_confirm_description(&self, canvas: &mut Canvas, fonts: &Fonts, k: f64) {
        let Some(e) = self.entry() else { return };
        let height = DIALOGUE_LINE * 2.0 + 32.0;
        field::dialogue_frame(canvas, Rect::new(0.0, 384.0 - height, 512.0, height), k);
        let top = 384.0 - height + 16.0;
        compact(
            canvas,
            fonts,
            &e.description,
            (24.0, top),
            DIALOGUE_LINE * 2.0,
            k,
        );
    }
}

/// `hgssDialogue(compact: true).hgssFit(lines: 2, minimumScale: tight)`: shrinks until two lines fit `room`.
fn compact(canvas: &mut Canvas, fonts: &Fonts, line: &str, (x, y): (f64, f64), room: f64, k: f64) {
    let base = Style::medium(18.0, hgss::INK);
    let mut scale = 1.0;
    let (style, rows) = loop {
        let style = Style {
            size: base.size * scale,
            ..base
        };
        let rows = text::wrap(fonts, style, line, 464.0);
        let height = rows.len().min(2) as f64 * fonts.line_height(style.face, style.size);
        if (rows.len() <= 2 && height <= room) || scale <= TIGHT {
            break (style, rows);
        }
        scale = (scale - 0.02_f64).max(TIGHT);
    };
    let step = fonts.line_height(style.face, style.size);
    for (i, row) in rows.iter().take(2).enumerate() {
        text::draw(fonts, canvas, style, row, (x, y + i as f64 * step), k, 1.0);
    }
}

/// A small dark key cap in place of the original round A/B glyph, 13 DS px tall and centred on y 176.
fn key_cap(canvas: &mut Canvas, x: f64, width: f64, k: f64) {
    let rect = Rect::new(x * 2.0, 339.0, width * 2.0, 26.0);
    hgss::fill_frame(canvas, rect, 6.0, 1.0, INK, 1.0, k);
    hgss::stroke_frame(canvas, rect, 6.0, 1.0, 2.0, WHITE, 1.0, k);
}

/// The Return-key arrow centred at (cx, cy): down the right side, then left to an arrowhead.
fn enter_glyph(canvas: &mut Canvas, cx: f64, cy: f64, k: f64) {
    let bar = |canvas: &mut Canvas, l: f64, t: f64, r: f64, b: f64| {
        canvas.fill_rect(l * k, t * k, r * k, b * k, WHITE);
    };
    bar(canvas, cx + 6.0, cy - 7.0, cx + 8.0, cy + 4.0);
    bar(canvas, cx - 7.0, cy + 2.0, cx + 8.0, cy + 4.0);
    canvas.fill_polygon(
        &[
            ((cx - 8.0) * k, (cy + 3.0) * k),
            ((cx - 3.0) * k, (cy - 2.0) * k),
            ((cx - 3.0) * k, (cy + 8.0) * k),
        ],
        WHITE,
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(item: &str, maximum: u32) -> Entry {
        Entry {
            item: item.into(),
            sprite: item.into(),
            name: item.into(),
            detail: "¥100".into(),
            description: String::new(),
            explanation: "설명".into(),
            can_act: maximum > 0,
            maximum,
            unit_price: 100,
            held: 0,
            refusal: None,
            requirement: None,
        }
    }

    /// `quantityStepsLikeTheHGSSShop` and `quantityArrowsWrapAtBothEndsLikeTheHGSSTouchScreen`.
    #[test]
    fn quantity_steps_and_taps_like_the_hgss_shop() {
        let step = |q, k| Shop::step(q, k, 15);
        assert_eq!(
            [
                step(1, Key::Up),
                step(15, Key::Up),
                step(1, Key::Down),
                step(3, Key::Right)
            ],
            [2, 1, 15, 13]
        );
        assert_eq!(
            [
                step(13, Key::Right),
                step(13, Key::Left),
                step(3, Key::Left)
            ],
            [15, 3, 1]
        );
        let tap = |q, d| Shop::tap(q, d, 15);
        assert_eq!(
            [tap(3, 10), tap(13, 10), tap(15, 10), tap(13, -10)],
            [13, 15, 1, 3]
        );
        assert_eq!(
            [tap(3, -10), tap(1, -10), tap(15, 1), tap(1, -1)],
            [1, 15, 1, 15]
        );
    }

    /// `shopMovesBySlotPagesAtEdgesAndSelectsReturn`.
    #[test]
    fn the_cursor_moves_by_slot_turns_pages_at_the_edges_and_reaches_return() {
        let entries: Vec<Entry> = (0..7).map(|i| entry(&format!("item{i}"), 0)).collect();
        let mut shop = Shop::new(entries, 10_000, Currency::Yen, None, Vec::new());
        for key in [Key::Right, Key::Down, Key::Left, Key::Up, Key::Down] {
            shop.key(key);
        }
        assert_eq!(shop.entry().map(|e| e.item.as_str()), Some("item2"));
        shop.key(Key::Right);
        shop.key(Key::Right); // Next page.
        assert_eq!((shop.page, shop.selected), (1, 0));
        shop.key(Key::Left); // Previous page.
        assert_eq!(shop.page, 0);
        for _ in 0..3 {
            shop.key(Key::Down);
        }
        assert!(shop.return_selected);
        shop.key(Key::Up);
        assert!(!shop.return_selected);
        shop.key(Key::Down);
        assert_eq!(shop.key(Key::Confirm), Some(Action::Close));
    }

    /// `shopEntryWithACeilingAsksQuantityThenConfirms`: the opening notice, ×11, back from the question, ×11 bought.
    #[test]
    fn a_product_asks_its_quantity_then_confirms() {
        let mut shop = Shop::new(
            vec![entry("pokeBall", 15)],
            3_000,
            Currency::Yen,
            Some("이제 프렌들리숍에서 진화의 돌을 살 수 있어요.".into()),
            Vec::new(),
        );
        assert_eq!(shop.key(Key::Confirm), None); // Dismiss the notice.
        shop.key(Key::Confirm);
        shop.key(Key::Right); // ×11
        shop.key(Key::Up); // ×12
        shop.key(Key::Confirm);
        assert_eq!(shop.mode(), Mode::Confirm);
        shop.key(Key::Cancel);
        shop.key(Key::Down); // ×11
        shop.key(Key::Confirm);
        assert_eq!(
            shop.key(Key::Confirm),
            Some(Action::Buy {
                item: "pokeBall".into(),
                quantity: 11
            })
        );
        shop.bought(
            "몬스터볼을 11개 구입했습니다.".into(),
            vec![entry("pokeBall", 4)],
            800,
        );
        assert!(matches!(shop.mode(), Mode::Message(_)));
        shop.key(Key::Confirm);
        assert_eq!((shop.mode(), shop.money), (Mode::List, 800));
    }

    /// With `SHOP_PNG` set to a folder, writes the list, quantity, confirmation and refusal screens there to look at.
    #[test]
    fn renders_the_shop_screens_for_review() {
        let Some(folder) = std::env::var_os("SHOP_PNG") else {
            return;
        };
        let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../private-assets/apps/macos/Projects/App/Resources");
        let ko = Language::Korean;
        let save = crate::save::GameSave {
            pet: Some(crate::growth::Pet::starter("Charmander")),
            party: vec![crate::pokemon::PartyPokemon::default()],
            ..crate::save::GameSave::default()
        };
        let entries = crate::shop::entries(&save, ko);
        let sprites: Vec<String> = entries.iter().map(|e| e.sprite.clone()).collect();
        let pictures = picture_names(&sprites)
            .into_iter()
            .map(|n| {
                let image = Image::load(&root.join(&n)).map(Rc::new);
                (n, image)
            })
            .collect();
        let fonts = crate::ui::reference::fonts();
        let mut shop = Shop::new(entries, 5_000, Currency::Yen, None, pictures);
        let write = |shop: &Shop, name: &str| {
            let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
            shop.draw(&mut canvas, &fonts, ko, 1.0);
            let file = std::fs::File::create(std::path::Path::new(&folder).join(name)).unwrap();
            let mut encoder = png::Encoder::new(file, 512, 384);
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
        };
        write(&shop, "shop-list.png");
        shop.key(Key::Confirm);
        shop.key(Key::Right);
        write(&shop, "shop-quantity.png");
        shop.key(Key::Confirm);
        write(&shop, "shop-confirm.png");
        shop.key(Key::Cancel);
        shop.key(Key::Cancel);
        shop.key(Key::Right);
        shop.key(Key::Confirm);
        write(&shop, "shop-refusal.png");
        let mut rich = save.clone();
        rich.battle_points = 120;
        let tms = crate::shop::exchange_entries(
            &rich,
            crate::lounge::field::Counter::TechnicalMachines,
            ko,
        );
        let icons: Vec<String> = tms.iter().map(|e| e.sprite.clone()).collect();
        let pictures = picture_names(&icons)
            .into_iter()
            .map(|n| {
                let image = Image::load(&root.join(&n)).map(Rc::new);
                (n, image)
            })
            .collect();
        let mut counter = Shop::new(tms, 120, Currency::BattlePoints, None, pictures);
        write(&counter, "exchange-list.png");
        counter.key(Key::Confirm);
        write(&counter, "exchange-quantity.png");
    }

    /// A locked product answers with its refusal; any button closes it.
    #[test]
    fn a_locked_product_shows_its_refusal() {
        let mut locked = entry("greatBall", 0);
        locked.refusal = Some("아직 살 수 없는 상품이에요.".into());
        let mut shop = Shop::new(vec![locked], 0, Currency::Yen, None, Vec::new());
        shop.key(Key::Confirm);
        assert_eq!(
            shop.mode(),
            Mode::Message("아직 살 수 없는 상품이에요.".into())
        );
        shop.key(Key::Back);
        assert_eq!(shop.mode(), Mode::List);
    }
}
