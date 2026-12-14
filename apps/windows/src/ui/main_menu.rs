//! macOS `PetView.statusContent` with `showsMainMenu`: the heading, the two-column `HGSSMenuButtonLabel` grid and
//! the prompt bar, inside the 512×384 panel content.

use super::Assets;
use super::hgss::{self, INK, Rect, WHITE};
use super::keys::{self, Key};
use super::text::{self, Fonts, Style};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use std::rc::Rc;

pub(crate) const MENU_GREEN: u32 = 0x0F824F;
const PROMPT_GOLD: u32 = 0xE8A308;

/// `PopoverDestination`'s menu entries.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Destination {
    Party,
    Battle,
    Bag,
    Lounge,
    Badges,
    TrainerCard,
    Account,
    Store,
    Storage,
    Trade,
}

/// `PopoverDestination.menuOrder` with the Lounge.
pub const ORDER: [Destination; 7] = [
    Destination::Party,
    Destination::Battle,
    Destination::Bag,
    Destination::Lounge,
    Destination::Badges,
    Destination::TrainerCard,
    Destination::Account,
];

/// `menuOrder` with the Lounge turned off: the shop, PC and communication have their own entries.
pub const ORDER_WITHOUT_LOUNGE: [Destination; 9] = [
    Destination::Party,
    Destination::Battle,
    Destination::Bag,
    Destination::Store,
    Destination::Badges,
    Destination::Storage,
    Destination::TrainerCard,
    Destination::Trade,
    Destination::Account,
];

/// Every entry, in the order `icon_files` reads their sprites.
const ALL: [Destination; 10] = [
    Destination::Party,
    Destination::Battle,
    Destination::Bag,
    Destination::Lounge,
    Destination::Badges,
    Destination::TrainerCard,
    Destination::Account,
    Destination::Store,
    Destination::Storage,
    Destination::Trade,
];

pub fn order(lounge: bool) -> &'static [Destination] {
    if lounge {
        &ORDER
    } else {
        &ORDER_WITHOUT_LOUNGE
    }
}

impl Destination {
    /// `menuTitle(_:)` offline: the card is listed under the trainer's name, the account as 설정.
    pub fn title(self, language: Language, trainer: Option<&str>) -> String {
        match self {
            Destination::Party => language.s("포켓몬"),
            Destination::Battle => language.s("배틀"),
            Destination::Bag => language.s("가방"),
            Destination::Lounge => language.s("라운지"),
            Destination::Badges => language.s("배지"),
            Destination::TrainerCard => {
                trainer.map_or_else(|| language.s("트레이너 카드"), str::to_owned)
            }
            Destination::Account => language.s("설정"),
            Destination::Store => language.s("프렌들리숍"),
            Destination::Storage => language.s("PC"),
            Destination::Trade => language.s("통신"),
        }
    }

    /// `menuIcon(_:)`; no badges yet shows Boulder.
    pub fn icon(self) -> &'static str {
        match self {
            Destination::Party => "hgss-menu-pokemon",
            Destination::Battle => "hgss-menu-battle",
            Destination::Bag => "hgss-menu-bag",
            Destination::Lounge => "hgss-menu-lounge",
            Destination::Badges => "hgss-menu-badge-boulder",
            Destination::TrainerCard => "hgss-menu-account",
            Destination::Account => "hgss-menu-options",
            Destination::Store => "hgss-menu-store",
            Destination::Storage => "hgss-menu-storage",
            Destination::Trade => "hgss-menu-trade",
        }
    }
}

/// `Color(red: 1, green: 0.88, blue: 0.42)`.
const NOTICE_GOLD: u32 = 0xFFE06B;

pub struct MainMenu {
    pub cursor: usize,
    icons: Vec<Option<Rc<Image>>>,
    /// `LoungeSetting`: the menu has the Lounge, or the shop, PC and communication.
    pub lounge: bool,
    /// A line in place of "무엇을 할까요?" until the next key (통신 before its screens exist).
    pub notice: Option<String>,
    /// `MainMenuAttention`: the badges on 배틀 and 포켓몬 and the prompt line.
    pub attention: Attention,
}

/// macOS `MainMenuAttention` for what Windows has: a waiting encounter (named by its trainer class), a battle in
/// progress and moves waiting to be learned. (Windows learns a battle's moves inside the battle, so the
/// "기술 습득" and "배틀 후" cases do not arise.)
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Attention {
    pub battle: Option<String>,
    pub pokemon: Option<String>,
    pub prompt: Option<String>,
}

pub fn attention(
    pending: bool,
    fighting: bool,
    trainer: Option<&str>,
    learning: usize,
    l: Language,
) -> Attention {
    let battle = if fighting {
        Some(l.s("진행 중"))
    } else if pending {
        Some(l.s("새 출현"))
    } else {
        None
    };
    let mut items = Vec::new();
    if battle.is_some() {
        items.push(if fighting {
            l.s("배틀 진행 중")
        } else {
            // msg_0197_00970 breaks the line for the battle box; the menu line is one row.
            trainer.map_or_else(
                || l.s("야생 포켓몬이 출현했다!"),
                |name| {
                    l.t("{name|이/가} 승부를 걸어왔다!", &[("name", name)])
                        .replace('\n', " ")
                },
            )
        });
    }
    if learning > 0 {
        items.push(l.t(
            "배울 기술 {learningCount}개",
            &[("learningCount", &learning.to_string())],
        ));
    }
    Attention {
        battle,
        pokemon: (learning > 0).then(|| {
            l.t(
                "기술 {learningCount}",
                &[("learningCount", &learning.to_string())],
            )
        }),
        prompt: (!items.is_empty()).then(|| items.join(" · ")),
    }
}

/// Every entry's menu sprite under the resource folder.
pub fn icon_files() -> [String; 10] {
    ALL.map(|d| format!("MenuUIIcons/{}.png", d.icon()))
}

/// The grid button for `index`, in content points.
pub fn button_rect(index: usize) -> Rect {
    Rect::new(
        16.0 + (index % 2) as f64 * 244.0,
        38.0 + (index / 2) as f64 * 54.0,
        236.0,
        50.0,
    )
}

impl MainMenu {
    /// `icons` as `icon_files()` lists them.
    pub fn new(icons: Vec<Option<Rc<Image>>>) -> MainMenu {
        MainMenu {
            cursor: 0,
            icons,
            lounge: true,
            notice: None,
            attention: Attention::default(),
        }
    }

    fn order(&self) -> &'static [Destination] {
        order(self.lounge)
    }

    /// Turns the Lounge entry on or off, keeping the cursor on the same destination when it stays
    /// (`selectLounge` resets an index past the end).
    pub fn set_lounge(&mut self, on: bool) {
        let current = self.selected();
        self.lounge = on;
        self.cursor = self.order().iter().position(|&d| d == current).unwrap_or(0);
    }

    /// The cursor onto `destination`, if the menu lists it.
    pub fn point_at(&mut self, destination: Destination) {
        if let Some(i) = self.order().iter().position(|&d| d == destination) {
            self.cursor = i;
        }
    }

    /// The menu icon of `destination`, for screens that head with it (통신).
    pub fn icon_of(&self, destination: Destination) -> Option<Rc<Image>> {
        let slot = ALL.iter().position(|&d| d == destination)?;
        self.icons.get(slot).cloned().flatten()
    }

    pub fn load(assets: &Assets) -> MainMenu {
        MainMenu::new(icon_files().map(|file| assets.image(&file)).to_vec())
    }

    pub fn selected(&self) -> Destination {
        self.order()[self.cursor.min(self.order().len() - 1)]
    }

    /// Moves the cursor; Some on Enter.
    pub fn key(&mut self, key: Key) -> Option<Destination> {
        self.notice = None;
        match key {
            Key::Confirm => return Some(self.selected()),
            Key::Up | Key::Down | Key::Left | Key::Right | Key::Number(_) => {
                self.cursor =
                    keys::grid_move(key, self.cursor as i32, self.order().len() as i32, 2) as usize;
            }
            _ => {}
        }
        None
    }

    /// The button under a content point.
    pub fn hit(&self, (x, y): (f64, f64)) -> Option<usize> {
        (0..self.order().len()).find(|&i| {
            let r = button_rect(i);
            x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h
        })
    }

    fn icon(&self, canvas: &mut Canvas, index: usize, (x, y): (f64, f64), k: f64) {
        // The 40×32 sprites draw only rows 0–25, so the whole sprite can go at the clipped frame's top.
        let Some(slot) = self
            .order()
            .get(index)
            .and_then(|d| ALL.iter().position(|a| a == d))
        else {
            return;
        };
        if let Some(Some(icon)) = self.icons.get(slot) {
            canvas.draw_picture(icon, (x * k, y * k), (40.0 * k, 32.0 * k), 1.0);
        }
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        fonts: &Fonts,
        language: Language,
        trainer: Option<&str>,
        k: f64,
    ) {
        let panel = Rect::new(0.0, 0.0, 512.0, 384.0);
        hgss::fill_frame(canvas, panel, hgss::RADIUS_PANEL, 1.0, hgss::AQUA, 1.0, k);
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

        // HGSSMenuHeading: a 28-point row 4 points down, 10 in; the title sits 1 point low.
        let heading = Style::medium(20.0, INK);
        let row = fonts.line_height(heading.face, heading.size).max(26.0);
        self.icon(canvas, self.cursor, (10.0, 4.0 + (row - 26.0) / 2.0), k);
        let title_y = 4.0 + (row - fonts.line_height(heading.face, heading.size)) / 2.0 + 1.0;
        let title = self.selected().title(language, trainer);
        text::draw(fonts, canvas, heading, &title, (62.0, title_y), k, 1.0);

        let label = Style::medium(18.0, WHITE);
        let label_height = fonts.line_height(label.face, label.size);
        for (index, destination) in self.order().iter().enumerate() {
            let rect = button_rect(index);
            let fill = if index == self.cursor {
                hgss::DARK_GREEN
            } else {
                MENU_GREEN
            };
            // `pixelPanel(fill:lineWidth: 1)`; the live panel cuts these corners at 45° (see `chamfer_path`).
            let path = |r: Rect| hgss::chamfer_path(r, hgss::RADIUS_CONTROL, 1.0);
            hgss::fill_path(canvas, path(rect), fill, 1.0, k);
            hgss::stroke_path(canvas, &path(rect), 1.0, INK, 1.0, k);
            hgss::stroke_path(canvas, &path(rect.inset(3.0)), 1.0, WHITE, 0.7, k);
            self.icon(canvas, index, (rect.x + 12.0, rect.y + 12.0), k);
            // The label centres in the 26-point icon row; SwiftUI drops the half point.
            let y = rect.y + 12.0 + ((26.0 - label_height) / 2.0).floor();
            let title = destination.title(language, trainer);
            text::draw(fonts, canvas, label, &title, (rect.x + 64.0, y), k, 1.0);
            let notice = match destination {
                Destination::Battle => self.attention.battle.as_deref(),
                Destination::Party => self.attention.pokemon.as_deref(),
                _ => None,
            };
            if let Some(notice) = notice {
                // `HGSSMenuButtonLabel`'s notice: 14-point medium ink on a gold frame, 5 × 3 padding, 12 in.
                let style = Style::medium(14.0, INK);
                let (w, h) = (
                    fonts.width(style, notice) + 10.0,
                    fonts.line_height(style.face, style.size) + 6.0,
                );
                let badge = Rect::new(
                    rect.x + rect.w - 12.0 - w,
                    rect.y + (rect.h - h) / 2.0,
                    w,
                    h,
                );
                hgss::fill_frame(
                    canvas,
                    badge,
                    hgss::RADIUS_CONTROL,
                    1.0,
                    NOTICE_GOLD,
                    1.0,
                    k,
                );
                hgss::stroke_frame(canvas, badge, hgss::RADIUS_CONTROL, 1.0, 1.0, INK, 1.0, k);
                text::draw(
                    fonts,
                    canvas,
                    style,
                    notice,
                    (badge.x + 5.0, badge.y + 3.0),
                    k,
                    1.0,
                );
            }
        }

        // HGSSPromptBar without 돌아가기: a white box with a 4-point gold edge, 48 points tall, text 8 in.
        let bar = Rect::new(8.0, 328.0, 496.0, 48.0);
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
            &self
                .notice
                .clone()
                .or_else(|| self.attention.prompt.clone())
                .unwrap_or_else(|| language.s("무엇을 할까요?")),
            (bar.x + 8.0, y),
            k,
            1.0,
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `MainMenuAttention`: the encounter names its trainer on one line, a battle in progress wins over it, and
    /// moves to learn add to the line and badge 포켓몬.
    #[test]
    fn the_menu_line_says_what_is_waiting() {
        let l = Language::Korean;
        assert_eq!(attention(false, false, None, 0, l), Attention::default());
        let wild = attention(true, false, None, 2, l);
        assert_eq!(wild.battle.as_deref(), Some("새 출현"));
        assert_eq!(wild.pokemon.as_deref(), Some("기술 2"));
        assert_eq!(
            wild.prompt.as_deref(),
            Some("야생 포켓몬이 출현했다! · 배울 기술 2개")
        );
        let trainer = attention(true, false, Some("반바지 꼬마"), 0, l);
        assert!(!trainer.prompt.unwrap_or_default().contains('\n'));
        let fighting = attention(true, true, None, 0, l);
        assert_eq!(fighting.battle.as_deref(), Some("진행 중"));
        assert_eq!(fighting.prompt.as_deref(), Some("배틀 진행 중"));
    }

    /// `LoungeSetting` off: nine entries in `menuOrder`, the cursor staying on the same destination.
    #[test]
    fn turning_the_lounge_off_lists_the_shop_pc_and_communication() {
        let mut menu = MainMenu::new(Vec::new());
        menu.point_at(Destination::Account);
        assert_eq!(menu.cursor, 6);
        menu.set_lounge(false);
        assert_eq!(menu.cursor, 8);
        assert_eq!(menu.selected(), Destination::Account);
        menu.point_at(Destination::Storage);
        assert_eq!(menu.key(Key::Confirm), Some(Destination::Storage));
        menu.set_lounge(true);
        assert_eq!(menu.selected(), Destination::Party);
        assert!(
            order(false).contains(&Destination::Trade)
                && !order(false).contains(&Destination::Lounge)
        );
    }

    /// With `MENU_PNG` set to a folder, writes the Lounge-off menu there to look at.
    #[test]
    fn renders_the_lounge_off_menu_for_review() {
        let Some(folder) = std::env::var_os("MENU_PNG") else {
            return;
        };
        let (fonts, assets) = (
            crate::ui::reference::fonts(),
            crate::ui::reference::assets(),
        );
        let mut menu = MainMenu::load(&assets);
        menu.set_lounge(false);
        menu.point_at(Destination::Trade);
        let mut canvas = Canvas::new(512, 384, 0xFF00_0000);
        menu.draw(
            &mut canvas,
            &fonts,
            crate::l10n::Language::Korean,
            Some("골드"),
            1.0,
        );
        let file = std::fs::File::create(std::path::Path::new(&folder).join("menu-lounge-off.png"))
            .unwrap();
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
    }
}
