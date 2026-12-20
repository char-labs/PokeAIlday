//! macOS `PetView.partyContent`: `HGSSPartyGrid` of `HGSSPartyCard`s, the `HGSSPartyContextMenu` and the
//! prompt bar with 돌아가기, inside the 512×384 panel content.

use super::Assets;
use super::hgss::{self, ButtonState, INK, Rect, WHITE};
use super::keys::{self, Key};
use super::text::{self, Face, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use std::rc::Rc;

const SLOTS: usize = 6;
/// The party screen's grid with its padding, and `HGSSPartyGrid` alone (three 96-point rows, the right column 16 lower).
const GRID_BOTTOM: f64 = 328.0;
pub const RECOVERY_GRID_BOTTOM: f64 = 304.0;
/// SwiftUI's disabled-button opacity.
const DISABLED: f64 = 0.5;
/// `HGSS.medicineOrange`.
const MEDICINE_ORANGE: u32 = 0xFF8838;
const PROMPT_GOLD: u32 = 0xE8A308;
const BAR_DARK: u32 = 0x1F3326;
const HP_GREEN: u32 = 0x00F21F;
const HP_YELLOW: u32 = 0xFFCC00;
const HP_RED: u32 = 0xFF3B30;
const MALE_BLUE: u32 = 0x007AFF;
const FEMALE_RED: u32 = 0xFF3B30;

/// What a card shows of one party member.
#[derive(Clone)]
pub struct Member {
    pub name: String,
    pub dex: u32,
    /// Unown's form (`unown::file_key`).
    pub form: Option<String>,
    pub level: u32,
    pub hp: u32,
    pub max_hp: u32,
    pub gender: crate::pokemon::Gender,
    pub holds_item: bool,
    pub has_pending_moves: bool,
    /// `HGSSStatusBadge` in place of the level: its label and status, `None` status when fainted.
    pub badge: Option<(String, Option<String>)>,
}

impl Member {
    /// What `HGSSPartyCard` reads off a `GamePokemon`.
    pub fn new(
        catalog: &crate::pokemon::Catalog,
        species: &str,
        level: u32,
        pokemon: &crate::pokemon::PartyPokemon,
        language: Language,
    ) -> Member {
        Member {
            name: pokemon
                .nickname
                .clone()
                .unwrap_or_else(|| super::starter::species_name(language, species)),
            dex: catalog.species(species).map_or(0, |s| s.dex),
            form: pokemon.unown_form.clone(),
            level,
            hp: pokemon.hp,
            max_hp: pokemon.stats(catalog, species, level).map_or(1, |s| s[0]),
            gender: pokemon.gender(catalog, species),
            holds_item: pokemon.held_item.is_some(),
            has_pending_moves: !pokemon.pending_moves.is_empty(),
            badge: if pokemon.hp == 0 {
                Some((language.c("기절", "status-badge"), None))
            } else {
                pokemon.status.as_ref().map(|s| {
                    (
                        super::field_wait::status_label(s, language),
                        Some(s.clone()),
                    )
                })
            },
        }
    }
}

/// The pictures the party screen reads for `members`, for a worker to read ahead.
pub fn files(members: &[Member]) -> Vec<String> {
    let mut names: Vec<String> = [
        "party-background",
        "party-lead",
        "party-lead-selected",
        "party-member",
        "party-member-selected",
        "party-lead-compat",
        "party-lead-compat-selected",
        "party-member-compat",
        "party-member-compat-selected",
        "party-empty",
        "party-ball",
        "party-held-item",
        "party-number-level",
        "party-number-slash",
    ]
    .map(art_file)
    .to_vec();
    names.extend((0..10).map(|d| art_file(&format!("party-number-{d}"))));
    names.extend(members.iter().map(Member::icon_file));
    names.push(EGG_ICON.into());
    names
}

impl Member {
    pub fn icon_file(&self) -> String {
        crate::battle::unown::icon_file(self.dex, self.form.as_deref())
    }
}

/// `HGSSPartyContextMenu.options(inBattle: false, isLocalOnly: true, canLead:)`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum MenuOption {
    Summary,
    Lead,
    Item,
    Swap,
    Nickname,
    Quit,
    /// The entries behind `Item`.
    Give,
    Take,
}

impl MenuOption {
    fn title(self, language: Language) -> String {
        language.s(match self {
            MenuOption::Summary => "능력 보기",
            MenuOption::Lead => "대표 펫으로",
            MenuOption::Item => "도구",
            MenuOption::Swap => "순서 바꾸기",
            MenuOption::Nickname => "이름 바꾸기",
            MenuOption::Quit => "그만두기",
            MenuOption::Give => "지니게 하다",
            MenuOption::Take => "맡다",
        })
    }
}

fn options(can_lead: bool) -> Vec<MenuOption> {
    let mut list = vec![MenuOption::Summary];
    if can_lead {
        list.push(MenuOption::Lead);
    }
    list.extend([
        MenuOption::Item,
        MenuOption::Swap,
        MenuOption::Nickname,
        MenuOption::Quit,
    ]);
    list
}

/// What a key or click asks the panel to do.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Back,
    Choose(usize, MenuOption),
    /// `selectPartySlot` with a swap source: the two slots to swap.
    Swap(usize, usize),
    /// The egg's slot (Johto stage 6): its memo opens; it cannot be switched.
    Egg,
}

/// `HGSSEggArtwork/egg-icon.png`: two 32 × 32 frames stacked; the slot shows the first.
pub const EGG_ICON: &str = "HGSSEggArtwork/egg-icon.png";

pub struct Party {
    pub members: Vec<Member>,
    pub selected: usize,
    /// `partyBackSelected`: the cursor is on 돌아가기.
    pub back_selected: bool,
    /// The slot whose context menu is open, and the menu cursor.
    pub menu: Option<(usize, usize)>,
    /// `HGSSPartyBounce`: the selected icon sits 3 DS pixels up on even half-cycles.
    pub bounce_up: bool,
    /// `partyMenuShowsItems`: the menu lists 지니게 하다, 맡다, 그만두기.
    pub item_menu: bool,
    /// `partyNotice`: a line in place of the prompt until the next key.
    pub notice: Option<String>,
    /// The recovery item screen (`RecoveryItemPanel`) reuses the grid with its own prompt, list and result.
    pub recovery: Option<Overlay>,
    /// `partySwapSourceID`: 순서 바꾸기 waits for the slot to swap with.
    pub swap_source: Option<usize>,
    /// The Lounge egg's slot after the Pokémon (`HGSSPartyEggCard`), on the plain party screen only.
    pub egg: bool,
    art: Art,
}

/// What `RecoveryItemPanel` and `HeldItemPanel` lay over the party grid.
#[derive(Default)]
pub struct Overlay {
    pub prompt: String,
    /// The prompt bar's top: 12 points under the 304-point grid (recovery) or 6 under the 328-point one (held).
    pub bar_y: f64,
    /// Where the list window's bottom sits: 8 points above it.
    pub list_bottom: f64,
    /// The list sits at the right edge (`HeldItemPanel`) rather than over the other column.
    pub trailing: bool,
    /// `HGSSContextMenuWindow` titles, cursor and button width (176 points; 224 for the move list).
    pub list: Option<(Vec<String>, usize, f64)>,
    /// Cards that cannot take the item are disabled.
    pub disabled: Vec<bool>,
    /// Their opacity, when not the usual half (`MoveRelearnerPanel` dims to 0.55).
    pub dim: Option<f64>,
    /// The background runs on under the prompt bar (`MoveRelearnerPanel`'s party page).
    pub full_background: bool,
    /// The dialogue line, and whether it waits for input (`HGSSDialogueWindow(showsContinue:)`).
    pub result: Option<(String, bool)>,
    /// `HGSSPartyCard(compatibility:)`: per slot, a line in place of the HP bar and numbers (`MachineTeachingPanel`).
    pub compatibility: Vec<String>,
    /// A second button left of 돌아가기: its title, whether the cursor is on it and whether it is dimmed
    /// (`HGSSLinkBattleEntryScreen`'s 결정).
    pub extra: Option<(String, bool, bool)>,
}

struct Art {
    background: Option<Rc<Image>>,
    cards: [Option<Rc<Image>>; 4],
    /// `party-…-compat`: the cards that show a TM's ABLE!/UNABLE! in place of HP.
    compat_cards: [Option<Rc<Image>>; 4],
    empty: Option<Rc<Image>>,
    ball: Option<Rc<Image>>,
    held_item: Option<Rc<Image>>,
    digits: Vec<Option<Rc<Image>>>,
    level: Option<Rc<Image>>,
    slash: Option<Rc<Image>>,
    icons: Vec<Option<Rc<Image>>>,
    egg_icon: Option<Rc<Image>>,
}

/// The art files under the resource folder that the party screen reads.
fn art_file(name: &str) -> String {
    format!("PartyUI/{name}.png")
}

impl Party {
    pub fn load(assets: &Assets, members: Vec<Member>) -> Party {
        let art = |name: &str| assets.image(&art_file(name));
        let icons = members
            .iter()
            .map(|m| assets.image(&m.icon_file()))
            .collect();
        Party {
            members,
            selected: 0,
            back_selected: false,
            menu: None,
            item_menu: false,
            notice: None,
            bounce_up: true,
            recovery: None,
            swap_source: None,
            egg: false,
            art: Art {
                background: art("party-background"),
                cards: [
                    art("party-lead"),
                    art("party-lead-selected"),
                    art("party-member"),
                    art("party-member-selected"),
                ],
                compat_cards: [
                    art("party-lead-compat"),
                    art("party-lead-compat-selected"),
                    art("party-member-compat"),
                    art("party-member-compat-selected"),
                ],
                empty: art("party-empty"),
                ball: art("party-ball"),
                held_item: art("party-held-item"),
                digits: (0..10).map(|d| art(&format!("party-number-{d}"))).collect(),
                level: art("party-number-level"),
                slash: art("party-number-slash"),
                icons,
                egg_icon: assets
                    .image(EGG_ICON)
                    .map(|i| Rc::new(i.crop(0, 0, i.width, i.width))),
            },
        }
    }

    /// The egg's slot index, when it shows.
    fn egg_slot(&self) -> Option<usize> {
        (self.egg && self.recovery.is_none() && self.members.len() < SLOTS)
            .then_some(self.members.len())
    }

    /// Cards the cursor walks: the Pokémon, then the egg.
    fn slots(&self) -> usize {
        self.members.len() + usize::from(self.egg_slot().is_some())
    }

    /// `swapPokemon` on the screen: the cards and their icons.
    pub fn swap(&mut self, a: usize, b: usize) {
        if a.max(b) < self.members.len() {
            self.members.swap(a, b);
        }
        if a.max(b) < self.art.icons.len() {
            self.art.icons.swap(a, b);
        }
    }

    /// The members' menu icons, for the summary's party slots.
    pub fn icons(&self) -> &[Option<Rc<Image>>] {
        &self.art.icons
    }

    fn menu_options(&self) -> Vec<MenuOption> {
        if self.item_menu {
            return vec![MenuOption::Give, MenuOption::Take, MenuOption::Quit];
        }
        // `canLead`: a healthy Pokémon that is not the lead.
        let can_lead = self
            .menu
            .and_then(|(slot, _)| self.members.get(slot).map(|m| (slot, m)))
            .is_some_and(|(slot, m)| slot != 0 && m.hp > 0);
        options(can_lead)
    }

    /// `popoverPrompt` for the party.
    pub fn prompt(&self, language: Language) -> String {
        if let Some(overlay) = &self.recovery {
            return overlay.prompt.clone();
        }
        if let Some(notice) = &self.notice {
            return notice.clone();
        }
        if self.swap_source.is_some() {
            return language.s("어디로 이동할까요?");
        }
        match self.menu.and_then(|(slot, _)| self.members.get(slot)) {
            Some(member) => language.t(
                "{pokemon|을/를} 어떻게 할까요?",
                &[("pokemon", &member.name)],
            ),
            None => language.s("포켓몬을 선택해 주세요."),
        }
    }

    /// `handlePartyFlowKey`: menu keys while it is open, else slot moves; Enter opens the slot's menu.
    pub fn key(&mut self, key: Key) -> Option<Action> {
        // `handlePartyFlowKey`: any key only clears the notice.
        if self.notice.take().is_some() {
            return None;
        }
        if let Some((slot, cursor)) = self.menu {
            let count = self.menu_options().len();
            match key {
                Key::Up => self.menu = Some((slot, (cursor + count - 1) % count)),
                Key::Down => self.menu = Some((slot, (cursor + 1) % count)),
                Key::Confirm => {
                    let option = self.menu_options()[cursor.min(count - 1)];
                    if option == MenuOption::Item {
                        self.item_menu = true;
                        self.menu = Some((slot, 0));
                        return None;
                    }
                    self.menu = None;
                    self.item_menu = false;
                    return Some(Action::Choose(slot, option));
                }
                Key::Cancel | Key::Back => {
                    self.menu = None;
                    self.item_menu = false;
                }
                _ => {}
            }
            return None;
        }
        match key {
            Key::Confirm if self.back_selected => return Some(Action::Back),
            Key::Confirm if Some(self.selected) == self.egg_slot() => {
                self.swap_source = None;
                return Some(Action::Egg);
            }
            Key::Confirm if self.selected < self.members.len() => {
                return self.select(self.selected);
            }
            Key::Cancel | Key::Back if self.swap_source.take().is_some() => {}
            Key::Cancel | Key::Back => return Some(Action::Back),
            Key::Up | Key::Down | Key::Left | Key::Right | Key::Number(_) => {
                let count = self.slots();
                let index = if self.back_selected {
                    count
                } else {
                    self.selected
                };
                let next = keys::party_move(key, index as i32, count as i32) as usize;
                self.back_selected = next == count;
                if !self.back_selected {
                    self.selected = next;
                }
            }
            _ => {}
        }
        None
    }

    /// A click at a content point.
    pub fn click(
        &mut self,
        point: (f64, f64),
        fonts: &Fonts,
        language: Language,
    ) -> Option<Action> {
        if let Some((slot, _)) = self.menu {
            let count = self.menu_options().len();
            let hit =
                (0..count).find(|&i| menu_row(slot, i, count, 176.0, GRID_BOTTOM).contains(point));
            return match hit {
                Some(i) => {
                    self.menu = Some((slot, i));
                    self.key(Key::Confirm)
                }
                None => {
                    self.menu = None;
                    None
                }
            };
        }
        if back_rect(fonts, language, None).contains(point) {
            return Some(Action::Back);
        }
        let slot = (0..self.slots()).find(|&i| card_rect(i).contains(point))?;
        self.selected = slot;
        self.back_selected = false;
        if Some(slot) == self.egg_slot() {
            self.swap_source = None;
            return Some(Action::Egg);
        }
        self.select(slot)
    }

    /// `selectPartySlot`: the context menu, or the end of 순서 바꾸기 (the source again cancels it).
    fn select(&mut self, slot: usize) -> Option<Action> {
        match self.swap_source.take() {
            Some(source) if source != slot => Some(Action::Swap(source, slot)),
            Some(_) => None,
            None => {
                self.menu = Some((slot, 0));
                None
            }
        }
    }

    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, language: Language, k: f64) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);

        // The 256×192 background, top-aligned and clipped to the grid's 328 points.
        if let Some(background) = &self.art.background {
            let rows = if self.recovery.as_ref().is_some_and(|o| o.full_background) {
                background.height
            } else {
                164
            };
            let top = background.crop(0, 0, background.width, rows);
            canvas.draw_picture(
                &top,
                (0.0, 0.0),
                (512.0 * k, f64::from(top.height) * 2.0 * k),
                1.0,
            );
        }
        for slot in 0..SLOTS {
            let rect = card_rect(slot);
            let disabled = self
                .recovery
                .as_ref()
                .is_some_and(|o| o.disabled.get(slot).copied().unwrap_or(false));
            match self.members.get(slot) {
                Some(member) if disabled => {
                    let mut layer = Canvas::new(canvas.width, canvas.height, 0);
                    let selected = !self.back_selected && self.selected == slot;
                    self.card(&mut layer, fonts, slot, member, rect, selected, k);
                    let (w, h) = (layer.width, layer.height);
                    canvas.draw_scaled(
                        &layer.pixels,
                        w,
                        h,
                        (0.0, 0.0),
                        (f64::from(w), f64::from(h)),
                        self.recovery
                            .as_ref()
                            .and_then(|o| o.dim)
                            .unwrap_or(DISABLED),
                    );
                }
                Some(member) => {
                    let selected = !self.back_selected && self.selected == slot;
                    self.card(canvas, fonts, slot, member, rect, selected, k);
                    if self.swap_source == Some(slot) {
                        // `isSwapSource`: medicine orange at 0.3 under a 4-point stroke, 6 points in.
                        let inner =
                            Rect::new(rect.x + 6.0, rect.y + 6.0, rect.w - 12.0, rect.h - 12.0);
                        hgss::fill_frame(
                            canvas,
                            inner,
                            hgss::RADIUS_PANEL,
                            0.0,
                            MEDICINE_ORANGE,
                            0.3,
                            k,
                        );
                        hgss::stroke_frame(
                            canvas,
                            inner,
                            hgss::RADIUS_PANEL,
                            0.0,
                            4.0,
                            MEDICINE_ORANGE,
                            1.0,
                            k,
                        );
                    }
                }
                None if Some(slot) == self.egg_slot() => {
                    let selected = !self.back_selected && self.selected == slot;
                    self.egg_card(canvas, fonts, language, rect, selected, k);
                }
                // `RecoveryItemPanel` leaves empty slots clear.
                None if self.recovery.is_some() => {}
                None => picture(canvas, &self.art.empty, (rect.x, rect.y), (256.0, 96.0), k),
            }
        }
        if let Some((slot, cursor)) = self.menu {
            let titles: Vec<String> = self
                .menu_options()
                .iter()
                .map(|o| o.title(language))
                .collect();
            context_menu(canvas, fonts, &titles, slot, cursor, 176.0, GRID_BOTTOM, k);
        }
        if let Some(o) = &self.recovery
            && let Some((titles, cursor, width)) = &o.list
        {
            context_menu(
                canvas,
                fonts,
                titles,
                if o.trailing { 0 } else { self.selected },
                *cursor,
                *width,
                o.list_bottom,
                k,
            );
        }

        // HGSSPromptBar(buttonHeight: 44) under 4 points of padding.
        let back = back_rect(fonts, language, self.recovery.as_ref().map(|o| o.bar_y));
        let extra = self.recovery.as_ref().and_then(|o| {
            let (title, selected, dimmed) = o.extra.as_ref()?;
            Some((title, *selected, *dimmed, extra_rect(fonts, title, back)))
        });
        let bar_end = extra.as_ref().map_or(back.x, |e| e.3.x);
        let bar = if self.recovery.is_some() {
            Rect::new(0.0, back.y, bar_end - 8.0, 44.0)
        } else {
            Rect::new(4.0, 336.0, back.x - 8.0 - 4.0, 44.0)
        };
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
        let prompt = Style::medium(18.0, INK);
        let y = bar.y + (bar.h - fonts.line_height(prompt.face, prompt.size)) / 2.0;
        text::draw(
            fonts,
            canvas,
            prompt,
            &self.prompt(language),
            (bar.x + 8.0, y),
            k,
            1.0,
        );
        let title = language.s("돌아가기");
        let state = if self.back_selected {
            ButtonState::Selected
        } else {
            ButtonState::Normal
        };
        hgss::button(canvas, fonts, &title, back, state, false, k);
        if let Some((title, selected, dimmed, rect)) = extra {
            let state = match (selected, dimmed) {
                (true, _) => ButtonState::Selected,
                (false, true) => ButtonState::Disabled,
                _ => ButtonState::Normal,
            };
            hgss::button(canvas, fonts, title, rect, state, false, k);
        }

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
        if let Some((line, waits)) = self.recovery.as_ref().and_then(|o| o.result.as_ref()) {
            super::field::continue_window(canvas, fonts, line, *waits, k);
        }
    }

    /// `HGSSPartyEggCard`: only the egg icon and "알" (`PartyMenu_DrawMonsList`, no level, HP or gender).
    fn egg_card(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        rect: Rect,
        selected: bool,
        k: f64,
    ) {
        let at = |x: f64, y: f64| (rect.x + x, rect.y + y);
        let card = &self.art.compat_cards[2 + usize::from(selected)];
        picture(canvas, card, at(0.0, 0.0), (256.0, 96.0), k);
        picture(canvas, &self.art.ball, at(0.0, -4.0), (64.0, 64.0), k);
        picture(canvas, &self.art.egg_icon, at(32.0, 0.0), (64.0, 64.0), k);
        let name = Style::new(Face::Regular, 22.0, WHITE);
        let label = language.s("알");
        text::draw(
            fonts,
            canvas,
            Style { color: 0, ..name },
            &label,
            at(94.0, 22.0),
            k,
            0.65,
        );
        text::draw(fonts, canvas, name, &label, at(92.0, 20.0), k, 1.0);
    }

    #[allow(clippy::too_many_arguments)]
    fn card(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        slot: usize,
        member: &Member,
        rect: Rect,
        selected: bool,
        k: f64,
    ) {
        let card = usize::from(slot != 0) * 2 + usize::from(selected);
        let at = |x: f64, y: f64| (rect.x + x, rect.y + y);
        let compatibility = self
            .recovery
            .as_ref()
            .and_then(|o| o.compatibility.get(slot));
        let cards = if compatibility.is_some() {
            &self.art.compat_cards
        } else {
            &self.art.cards
        };
        picture(canvas, &cards[card], at(0.0, 0.0), (256.0, 96.0), k);
        picture(canvas, &self.art.ball, at(0.0, -4.0), (64.0, 64.0), k);
        let bounce = if selected && member.hp > 0 {
            if self.bounce_up { -6.0 } else { 2.0 }
        } else {
            0.0
        };
        if let Some(icon) = self.art.icons.get(slot) {
            picture(canvas, icon, at(32.0, bounce), (64.0, 64.0), k);
        }
        if member.holds_item {
            picture(canvas, &self.art.held_item, at(60.0, 48.0), (16.0, 16.0), k);
        }
        let name = Style::new(Face::Regular, 22.0, WHITE);
        let shadow = Style { color: 0, ..name };
        text::draw(fonts, canvas, shadow, &member.name, at(94.0, 22.0), k, 0.65);
        text::draw(fonts, canvas, name, &member.name, at(92.0, 20.0), k, 1.0);
        let (mark, color) = match member.gender {
            crate::pokemon::Gender::Male => ("♂", MALE_BLUE),
            crate::pokemon::Gender::Female => ("♀", FEMALE_RED),
            crate::pokemon::Gender::Genderless => ("", 0),
        };
        let gender = Style::new(Face::Regular, 18.0, color);
        text::draw(fonts, canvas, gender, mark, at(234.0, 16.0), k, 1.0);

        if let Some(line) = compatibility {
            // `hgssFit()` into 160 points at (92, 64), with the name's shadow.
            let mut style = Style::new(Face::Regular, 22.0, WHITE);
            let width = fonts.width(style, line);
            if width > 160.0 {
                style.size *= 160.0 / width;
            }
            text::draw(
                fonts,
                canvas,
                Style { color: 0, ..style },
                line,
                at(94.0, 66.0),
                k,
                0.65,
            );
            text::draw(fonts, canvas, style, line, at(92.0, 64.0), k, 1.0);
            picture(canvas, &self.art.level, at(10.0, 68.0), (32.0, 16.0), k);
            self.number(canvas, member.level, at(42.0, 68.0), k);
            if member.has_pending_moves {
                let mark = Style::new(Face::Regular, 16.0, HP_YELLOW);
                text::draw(fonts, canvas, mark, "!", at(70.0, 4.0), k, 1.0);
            }
            return;
        }
        // The HP bar: a dark 100×8 groove, the fill in 2-point steps with a light top and a dark bottom row.
        let groove = Rect::new(rect.x + 126.0, rect.y + 52.0, 100.0, 8.0);
        let bar_path = |r: Rect| hgss::frame_path(r, 2.0, 0.0);
        hgss::fill_path(canvas, bar_path(groove), BAR_DARK, 1.0, k);
        let ratio = (f64::from(member.hp) / f64::from(member.max_hp.max(1))).clamp(0.0, 1.0);
        let width = (50.0 * ratio).floor() * 2.0;
        if width > 0.0 {
            let color = if ratio <= 0.2 {
                HP_RED
            } else if ratio <= 0.5 {
                HP_YELLOW
            } else {
                HP_GREEN
            };
            let mut layer = Canvas::new(canvas.width, canvas.height, 0);
            let fill = Rect { w: width, ..groove };
            hgss::fill_rect(&mut layer, fill, color, 1.0, k);
            hgss::fill_rect(&mut layer, Rect { h: 2.0, ..fill }, WHITE, 0.35, k);
            hgss::fill_rect(
                &mut layer,
                Rect {
                    y: fill.y + 6.0,
                    h: 2.0,
                    ..fill
                },
                0,
                0.25,
                k,
            );
            let mut clip = Canvas::new(canvas.width, canvas.height, 0);
            hgss::fill_path(&mut clip, bar_path(fill), 0, 1.0, k);
            clip_over(canvas, &layer, &clip);
        }

        if let Some((label, status)) = &member.badge {
            let (fainted, status) = (status.is_none(), status.as_deref());
            super::field_wait::status_badge(
                canvas,
                fonts,
                label,
                status,
                fainted,
                at(10.0, 66.0),
                k,
            );
        } else {
            picture(canvas, &self.art.level, at(10.0, 68.0), (32.0, 16.0), k);
            self.number(canvas, member.level, at(42.0, 68.0), k);
        }
        let digits = member.hp.to_string().len() as f64;
        self.number(canvas, member.hp, at(160.0 - 16.0 * digits, 68.0), k);
        picture(canvas, &self.art.slash, at(168.0, 68.0), (16.0, 16.0), k);
        self.number(canvas, member.max_hp, at(184.0, 68.0), k);
        if member.has_pending_moves {
            let mark = Style::new(Face::Regular, 16.0, HP_YELLOW);
            text::draw(fonts, canvas, mark, "!", at(70.0, 4.0), k, 1.0);
        }
    }

    /// `HGSSPartyGrid(maximum: 6)` alone, `height` points tall from the canvas top: the background, the cards with
    /// `selected` highlighted, fainted members at half opacity and `party-empty` slots (`HGSSGymPartyPicker`).
    pub fn draw_grid(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        selected: Option<usize>,
        height: f64,
        k: f64,
    ) {
        if let Some(background) = &self.art.background {
            let rows = ((height / 2.0) as u32).min(background.height);
            let top = background.crop(0, 0, background.width, rows);
            canvas.draw_picture(
                &top,
                (0.0, 0.0),
                (512.0 * k, f64::from(rows) * 2.0 * k),
                1.0,
            );
        }
        for slot in 0..SLOTS {
            let rect = card_rect(slot);
            match self.members.get(slot) {
                Some(member) if member.hp == 0 => {
                    let mut layer = Canvas::new(canvas.width, canvas.height, 0);
                    self.card(
                        &mut layer,
                        fonts,
                        slot,
                        member,
                        rect,
                        selected == Some(slot),
                        k,
                    );
                    let (w, h) = (layer.width, layer.height);
                    canvas.draw_scaled(
                        &layer.pixels,
                        w,
                        h,
                        (0.0, 0.0),
                        (f64::from(w), f64::from(h)),
                        DISABLED,
                    );
                }
                Some(member) => {
                    self.card(canvas, fonts, slot, member, rect, selected == Some(slot), k)
                }
                None => picture(canvas, &self.art.empty, (rect.x, rect.y), (256.0, 96.0), k),
            }
        }
    }

    /// `HGSSPartyNumber`: 16-point digit sprites.
    fn number(&self, canvas: &mut Canvas, value: u32, (x, y): (f64, f64), k: f64) {
        for (i, digit) in value.to_string().bytes().enumerate() {
            let art = self
                .art
                .digits
                .get(usize::from(digit - b'0'))
                .cloned()
                .flatten();
            picture(canvas, &art, (x + 16.0 * i as f64, y), (16.0, 16.0), k);
        }
    }
}

/// `HGSSContextMenuWindow`: over the other column, 8 points in from the grid's bottom corner.
#[allow(clippy::too_many_arguments)]
fn context_menu(
    canvas: &mut Canvas,
    fonts: &Fonts,
    titles: &[String],
    slot: usize,
    cursor: usize,
    width: f64,
    bottom: f64,
    k: f64,
) {
    let window = menu_window(slot, titles.len(), width, bottom);
    hgss::fill_frame(canvas, window, hgss::RADIUS_PANEL, 1.0, WHITE, 1.0, k);
    hgss::stroke_frame(
        canvas,
        window,
        hgss::RADIUS_CONTROL,
        1.0,
        4.0,
        PROMPT_GOLD,
        1.0,
        k,
    );
    for (i, title) in titles.iter().enumerate() {
        let state = if i == cursor {
            ButtonState::Selected
        } else {
            ButtonState::Normal
        };
        let row = menu_row(slot, i, titles.len(), width, bottom);
        hgss::button(canvas, fonts, title, row, state, false, k);
    }
}

fn picture(
    canvas: &mut Canvas,
    image: &Option<Rc<Image>>,
    (x, y): (f64, f64),
    (w, h): (f64, f64),
    k: f64,
) {
    if let Some(image) = image {
        canvas.draw_picture(image, (x * k, y * k), (w * k, h * k), 1.0);
    }
}

/// Composites `layer` onto `canvas` through `clip`'s coverage.
fn clip_over(canvas: &mut Canvas, layer: &Canvas, clip: &Canvas) {
    for ((target, &source), &shape) in canvas
        .pixels
        .iter_mut()
        .zip(&layer.pixels)
        .zip(&clip.pixels)
    {
        let cover = shape >> 24;
        if cover == 0 || source == 0 {
            continue;
        }
        let scale = |shift: u32| ((((source >> shift) & 255) * cover + 127) / 255) << shift;
        *target = crate::canvas::over(scale(24) | scale(16) | scale(8) | scale(0), *target);
    }
}

/// Column 0 holds slots 0, 2, 4; column 1 slots 1, 3, 5, 16 points lower.
pub fn card_rect(slot: usize) -> Rect {
    let column = (slot % 2) as f64;
    Rect::new(
        column * 256.0,
        column * 16.0 + (slot / 2) as f64 * 96.0,
        256.0,
        96.0,
    )
}

/// `width` points of buttons with 8 around, five 48-point rows (six would be 44) 4 apart.
fn menu_window(slot: usize, count: usize, width: f64, bottom: f64) -> Rect {
    let row = if count > 5 { 44.0 } else { 48.0 };
    let height = 16.0 + count as f64 * row + (count.saturating_sub(1)) as f64 * 4.0;
    let x = if slot % 2 == 1 {
        8.0
    } else {
        512.0 - 8.0 - width - 16.0
    };
    Rect::new(x, bottom - 8.0 - height, width + 16.0, height)
}

/// Row `index` of a `count`-row menu window over the column away from `slot`.
pub fn menu_row(slot: usize, index: usize, count: usize, width: f64, bottom: f64) -> Rect {
    let row = if count > 5 { 44.0 } else { 48.0 };
    let window = menu_window(slot, count, width, bottom);
    Rect::new(
        window.x + 8.0,
        window.y + 8.0 + index as f64 * (row + 4.0),
        width,
        row,
    )
}

fn back_width(fonts: &Fonts, language: Language) -> f64 {
    hgss::button_width(fonts, &language.s("돌아가기"))
}

/// An overlay's second button, 8 points left of 돌아가기 (`back`).
pub fn extra_rect(fonts: &Fonts, title: &str, back: Rect) -> Rect {
    let width = hgss::button_width(fonts, title);
    Rect::new(back.x - 8.0 - width, back.y, width, 44.0)
}

/// 돌아가기: inside 4 points under the party grid, or flush right at an overlay's bar.
pub fn back_rect(fonts: &Fonts, language: Language, bar_y: Option<f64>) -> Rect {
    let width = back_width(fonts, language);
    if let Some(y) = bar_y {
        Rect::new(512.0 - width, y, width, 44.0)
    } else {
        Rect::new(512.0 - 4.0 - width, 336.0, width, 44.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::l10n::Language;

    fn member(name: &str, hp: u32) -> Member {
        Member {
            name: name.into(),
            dex: 4,
            form: None,
            level: 5,
            hp,
            max_hp: 20,
            gender: crate::pokemon::Gender::Male,
            holds_item: false,
            has_pending_moves: false,
            badge: None,
        }
    }

    #[test]
    fn switch_picks_a_source_then_a_target_and_lead_needs_a_healthy_member() {
        let assets = super::super::Assets::preloaded(Vec::new());
        let mut party = Party::load(
            &assets,
            vec![member("가", 20), member("나", 20), member("다", 0)],
        );
        // The lead's menu has no 대표 펫으로; the second member's does.
        party.key(Key::Confirm);
        assert!(!party.menu_options().contains(&MenuOption::Lead));
        party.key(Key::Cancel);
        party.selected = 1;
        party.key(Key::Confirm);
        assert_eq!(party.menu_options()[1], MenuOption::Lead);
        party.key(Key::Cancel);
        party.selected = 2;
        party.key(Key::Confirm);
        assert!(!party.menu_options().contains(&MenuOption::Lead), "fainted");
        party.key(Key::Cancel);
        // 순서 바꾸기 on slot 2, then slot 0.
        party.swap_source = Some(2);
        assert_eq!(party.prompt(Language::Korean), "어디로 이동할까요?");
        party.selected = 0;
        assert_eq!(party.key(Key::Confirm), Some(Action::Swap(2, 0)));
        assert_eq!(party.swap_source, None);
        // The source again cancels; Esc cancels without leaving the party.
        party.swap_source = Some(1);
        party.selected = 1;
        assert_eq!(party.key(Key::Confirm), None);
        assert!(party.menu.is_none());
        party.swap_source = Some(1);
        assert_eq!(party.key(Key::Cancel), None);
        assert_eq!(party.swap_source, None);
    }
}
