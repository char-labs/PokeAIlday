//! `HGSSLoungeView`: the field frame, the conversation over it and the keys and clicks, without the platform.
//! The panel ticks it 60 times a second only while `needs_frames` holds, and draws only when `look` changes.

use std::path::Path;

use super::field::{Event, Facing, Layout, SPOTS, Service, Spot, Tile, Walker};
use super::healing::HealEvent;
use super::render::{Camera, Card, SPRITE_SOUTH, Scene, Screens, Shot, feet, shadow_spot};
use crate::adventure::{CenterHeal, DRINKS, Vending};
use crate::canvas::{Canvas, Image};
use crate::l10n::Language;
use crate::ui::field;
use crate::ui::hgss::{self, Rect};
use crate::ui::keys::Key;
use crate::ui::text::{self, Face, Fonts, Style};

/// `HGSS.Metrics.loungeMenuWidth`.
const MENU_WIDTH: f64 = 240.0;

/// What the Lounge reads on the loading worker.
pub struct Assets {
    pub layout: Layout,
    pub scene: Scene,
}

impl Assets {
    pub fn load(folder: &Path) -> Option<Assets> {
        let layout = Layout::load(folder)?;
        let scene = Scene::load(folder, &layout.door_origins())?;
        Some(Assets { layout, scene })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Then {
    Close,
    Open(Service),
    /// YES starts the heal.
    Heal,
    /// The heal's result line: reading it hands the balls back.
    HandBack,
    /// Opens the vending machine's menu again.
    Vending,
    /// YES takes the egg keeper's egg.
    Egg,
}

/// Pages of one conversation; the last may ask YES/NO (`LoungeDialogue`).
#[derive(Clone, Debug, PartialEq)]
struct Dialogue {
    pages: Vec<String>,
    page: usize,
    asks: bool,
    yes: bool,
    then: Then,
    /// A menu on the last page (name, price), and the money window while the conversation lasts.
    menu: Vec<(String, String)>,
    cursor: usize,
    money: Option<u32>,
}

impl Dialogue {
    fn new(pages: Vec<String>, asks: bool, then: Then) -> Dialogue {
        Dialogue {
            pages,
            page: 0,
            asks,
            yes: true,
            then,
            menu: Vec::new(),
            cursor: 0,
            money: None,
        }
    }
    fn asking(&self) -> bool {
        self.asks && self.page + 1 == self.pages.len()
    }
    fn choosing(&self) -> bool {
        !self.menu.is_empty() && self.page + 1 == self.pages.len()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    /// Esc in the field: back to the main menu.
    Back,
    /// Left through the doormat; the field is black by now.
    Leave,
    /// A service's screen.
    Open(Service),
    /// The machine stopped: heal the party and answer with `healed`.
    Heal,
    /// A drink was chosen: buy it and answer with `vended`.
    Vend(&'static str),
    /// The egg keeper was talked to: answer with `egg_dialogue` and what he offers now.
    EggKeeper,
    /// YES to the egg: take it and answer with `egg_received`.
    ReceiveEgg,
}

pub struct View {
    assets: Assets,
    pub walker: Walker,
    dialogue: Option<Dialogue>,
    sheet: &'static str,
    /// `healProgress()` when the Lounge opened, and the party's size for the tray.
    charge: f64,
    party: usize,
    /// The money the vending machine's window shows; the panel keeps it current.
    pub money: u32,
    /// The first-visit note is still owed (`introPending`).
    pub intro_pending: bool,
    /// The facility just talked to (`onFacility`), until the panel records `lounge_facility_used`.
    pub used: Option<Service>,
    trainer: String,
    language: Language,
    frame: Image,
    look: Vec<f32>,
}

impl View {
    pub fn new(
        assets: Assets,
        walker: Walker,
        female: bool,
        trainer: String,
        language: Language,
        charge: f64,
        party: usize,
    ) -> View {
        let mut view = View {
            assets,
            walker,
            dialogue: None,
            sheet: if female {
                "lounge-actor-heroine"
            } else {
                "lounge-actor-hero"
            },
            charge,
            party,
            money: 0,
            intro_pending: false,
            used: None,
            trainer,
            language,
            frame: Image {
                width: 0,
                height: 0,
                pixels: Vec::new(),
            },
            look: Vec::new(),
        };
        view.redraw();
        view
    }

    fn layout(&self) -> &Layout {
        &self.assets.layout
    }

    /// What a frame draws, so frames that only count a wait down are not drawn again.
    fn look(&self) -> Vec<f32> {
        let w = &self.walker;
        let (x, z) = w.position();
        let mut look = vec![
            x,
            z,
            w.frame_row() as f32,
            w.frame_column() as f32,
            w.darkness() as f32,
            w.exit_arrow(self.layout())
                .map_or(-1.0, |a| f32::from(u8::from(a.1))),
            f32::from(u8::from(self.pc_on())),
            w.gate_angle() as f32,
            w.door_frame() as f32,
            f32::from(u8::from(w.is_player_visible())),
        ];
        if let Some(h) = &w.healing {
            look.extend([
                h.player_picture().map_or(-1.0, |p| p as f32),
                h.nurse_picture() as f32,
                h.balls_shown() as f32,
                h.machine_frame().map_or(-1.0, |f| f as f32),
            ]);
        }
        for g in &w.guides {
            let (gx, gz) = g.position();
            look.extend([gx, gz, g.facing() as i32 as f32, g.frame_column() as f32]);
        }
        look
    }

    fn pc_on(&self) -> bool {
        self.dialogue
            .as_ref()
            .is_some_and(|d| d.then == Then::Open(Service::Pc))
    }

    fn shot(&self) -> Shot<'static> {
        let layout = self.layout();
        let w = &self.walker;
        let mut cards = Vec::new();
        let mut shadows = Vec::new();
        for spot in SPOTS.iter().filter(|s| s.sheet.is_some()) {
            let (x, z) = (spot.target.x as f32, spot.target.z as f32);
            let y = layout.height(spot.target);
            // The nurse turns to the machine and bows while she heals.
            let picture = match (&w.healing, spot.service) {
                (Some(h), Service::Heal) => h.nurse_picture(),
                _ => spot.staff_facing as usize * 4,
            };
            cards.push(Card {
                sheet: spot.sheet.unwrap_or_default(),
                row: picture / 4,
                column: picture % 4,
                feet: feet(x, z + SPRITE_SOUTH, y),
            });
            shadows.push(shadow_spot(x, z, y));
        }
        for g in &w.guides {
            let (x, z) = g.position();
            let y = layout.height(g.tile);
            cards.push(Card {
                sheet: g.guide.sheet(),
                row: g.facing() as usize,
                column: g.frame_column() as usize,
                feet: feet(x, z + SPRITE_SOUTH, y),
            });
            shadows.push(shadow_spot(x, z, y));
        }
        let (x, z) = w.position();
        let y = w.height(layout);
        let pose = w.healing.as_ref().and_then(|h| h.player_picture());
        let visible = w.is_player_visible();
        cards.extend(visible.then_some(Card {
            sheet: match pose {
                Some(_) if self.sheet == "lounge-actor-heroine" => "lounge-actor-heroine-heal",
                Some(_) => "lounge-actor-hero-heal",
                None => self.sheet,
            },
            row: pose.map_or(w.frame_row() as usize, |p| p / 4),
            column: pose.map_or(w.frame_column() as usize, |p| p % 4),
            feet: feet(x, z + SPRITE_SOUTH, y),
        }));
        if visible {
            shadows.push(shadow_spot(x, z, y));
        }
        // h_exit lies 2 above the ground; the nudge phase moves it 2 further south.
        let arrow = w.exit_arrow(layout).map(|(tile, nudged)| {
            feet(
                tile.x as f32,
                tile.z as f32 + if nudged { 2.0 / 16.0 } else { 0.0 },
                layout.height(w.place().tile) + 2.0,
            )
        });
        Shot {
            target: feet(x, z, y),
            cards,
            shadows,
            screens: {
                let running = w.healing.as_ref().and_then(|h| h.machine_frame());
                let (monitor, ball) =
                    running.map_or((0, 0), |f| self.assets.scene.heal_pictures(f));
                Screens {
                    heal: match (&w.healing, running) {
                        (Some(_), _) => monitor,
                        (None, _) => super::healing::Healing::idle_monitor_picture(self.charge),
                    },
                    pc_on: self.pc_on(),
                    balls: w.healing.as_ref().map_or(0, |h| h.balls_shown()),
                    ball,
                }
            },
            arrow,
            doors: {
                let pose = (w.gate_angle() as f32, w.door_frame() as f32);
                match w.escort.as_ref().map(|e| e.service) {
                    Some(Service::Trade) => [pose, (0.0, 0.0)],
                    Some(Service::Battle) => [(0.0, 0.0), pose],
                    _ => [(0.0, 0.0); 2],
                }
            },
        }
    }

    /// The link screen closed (or never opened): the player walks back out of the counter.
    pub fn come_out(&mut self) {
        self.walker.come_out();
        self.redraw();
    }

    fn redraw(&mut self) {
        self.frame = self.assets.scene.render(&self.shot());
        self.look = self.look();
    }

    /// The view keeps ticking only while something moves and no conversation holds the field.
    pub fn needs_frames(&self) -> bool {
        (self.dialogue.is_none() || self.walker.healing.is_some())
            && self.walker.needs_frames(self.layout())
    }

    fn heal_running(&self) -> bool {
        self.walker.healing.is_some_and(|h| h.is_running())
    }

    /// Advances `count` 60 Hz frames; returns whether the frame changed and what to do next.
    /// `LoungeIntro.pages`: the first visit's note.
    const INTRO: [&'static str; 5] = [
        "라운지에서 회복·PC·상점·BP 교환·통신을\n한 곳에서 이용해요.",
        "오른쪽은 상점, 왼쪽은 BP 교환소예요.\nPC는 회복 카운터 옆에 있어요.",
        "라운지 사람들에게 말을 걸면\n꿀팁이나 조언을 들을 수 있어요.",
        "통신은 안쪽 카운터에서\n접수하면 문 안으로 들어가요.",
        "라운지를 사용하고 싶지 않다면\n설정에서 끌 수 있어요.",
    ];

    /// `showIntroIfDue`: once the entry fade is over, the note shows in the message box; true when it just did
    /// (`onIntroShown`).
    pub fn show_intro_if_due(&mut self) -> bool {
        if !self.intro_pending || self.dialogue.is_some() || self.walker.is_warping() {
            return false;
        }
        self.intro_pending = false;
        let pages = Self::INTRO.iter().map(|p| self.language.s(p)).collect();
        self.dialogue = Some(Dialogue::new(pages, false, Then::Close));
        self.redraw();
        true
    }

    pub fn advance(
        &mut self,
        count: u32,
        held: &dyn Fn(Facing) -> bool,
        running: bool,
    ) -> (bool, Option<Action>) {
        let mut action = None;
        for _ in 0..count {
            if !self.needs_frames() {
                break;
            }
            if let Some(event) = self.walker.advance(&self.assets.layout, held, running) {
                action = self.event(event);
                if action.is_some() {
                    break;
                }
            }
        }
        let changed = self.look() != self.look;
        if changed {
            self.redraw();
        }
        (changed, action)
    }

    fn event(&mut self, event: Event) -> Option<Action> {
        match event {
            Event::Use(spot) => self.use_spot(spot),
            Event::Left => Some(Action::Leave),
            Event::EnteredLink(service) => Some(Action::Open(service)),
            Event::Heal(HealEvent::Taken) => {
                self.say("그럼 포켓몬을 잠시 맡겠습니다.", Then::Close);
                None
            }
            Event::Heal(HealEvent::Done) => Some(Action::Heal),
            Event::Heal(HealEvent::Bowed) => {
                self.say("또 오십시오!", Then::Close);
                None
            }
        }
    }

    fn say(&mut self, line: &str, then: Then) {
        self.dialogue = Some(Dialogue::new(vec![self.t(line)], false, then));
    }

    /// The machine's result (`onHeal`): the line the player reads before taking the balls back.
    pub fn healed(&mut self, outcome: CenterHeal) {
        let line = match outcome {
            CenterHeal::Healed => {
                self.charge = 0.0;
                "오래 기다리셨습니다!\n맡기신 포켓몬은 모두 건강해졌습니다."
            }
            CenterHeal::AlreadyHealthy => "맡기신 포켓몬은 모두 건강합니다.",
            CenterHeal::NotReady => "지금은 회복을 준비하고 있습니다.\n다음에 다시 와 주십시오.",
        };
        self.say(line, Then::HandBack);
    }

    pub fn key(&mut self, key: Key, running: bool) -> Option<Action> {
        // The heal and the escort take no input, Esc included.
        if self.heal_running() || self.walker.escort.is_some() {
            return None;
        }
        if self.dialogue.is_some() {
            return self.dialogue_key(key);
        }
        let facing = match key {
            Key::Up => Some(Facing::Up),
            Key::Down => Some(Facing::Down),
            Key::Left => Some(Facing::Left),
            Key::Right => Some(Facing::Right),
            _ => None,
        };
        if let Some(facing) = facing {
            self.walker.press(facing, &self.assets.layout, running);
            self.redraw();
            return None;
        }
        match key {
            Key::Confirm => {
                if !self.walker.is_walking()
                    && let Some(spot) = self.walker.facing_spot()
                {
                    return self.use_spot(spot);
                }
                None
            }
            Key::Cancel | Key::Back if !self.walker.is_warping() => Some(Action::Back),
            _ => None,
        }
    }

    /// A click at a point of the 256 × 192 DS screen.
    pub fn click(&mut self, point: (f64, f64)) -> Option<Action> {
        if self.heal_running() {
            return None;
        }
        if let Some(current) = self.dialogue.clone() {
            // A menu row picks its drink; anywhere else picks the one under the cursor.
            let (x, y) = (point.0 * 2.0, point.1 * 2.0);
            if current.choosing()
                && let Some(i) =
                    (0..current.menu.len()).find(|&i| Self::menu_row(i).contains((x, y)))
            {
                return self.choose(i);
            }
            return self.advance_dialogue(&current);
        }
        let tile = self.tile_at(point)?;
        let event = self.walker.walk(tile, &self.assets.layout);
        self.redraw();
        event.and_then(|e| self.event(e))
    }

    /// The tile under a screen point: a card first, then the topmost floor tile, then a PC's or TV's body.
    pub fn tile_at(&self, point: (f64, f64)) -> Option<Tile> {
        let (px, py) = (point.0 as f32, point.1 as f32);
        let layout = self.layout();
        let w = &self.walker;
        let (wx, wz) = w.position();
        let target = feet(wx, wz, w.height(layout));
        let camera = Camera::CENTER;
        let screen = |x: f32, z: f32, y: f32| camera.project([x * 16.0, y, z * 16.0], target);
        // A card stands its 32 × 32 sprite above the feet and takes the clicks on the pixels it draws: the empty rest
        // of the cell would cover what stands behind it (the TV behind its watcher).
        let cards = SPOTS
            .iter()
            .filter_map(|s| {
                let sheet = s.sheet?;
                Some((
                    s.target,
                    s.target.x as f32,
                    s.target.z as f32,
                    sheet,
                    s.staff_facing as usize,
                    0,
                ))
            })
            .chain(w.guides.iter().map(|g| {
                let (x, z) = g.position();
                (
                    g.tile,
                    x,
                    z,
                    g.guide.sheet(),
                    g.facing() as usize,
                    g.frame_column() as usize,
                )
            }));
        for (tile, x, z, sheet, row, column) in cards {
            let f = screen(x + 0.5, z + 0.5 + SPRITE_SOUTH, layout.height(tile));
            let (cx, cy) = (
                (px - (f[0] - 16.0)).floor() as i64,
                (py - (f[1] - 32.0)).floor() as i64,
            );
            if self.assets.scene.draws(sheet, row, column, cx, cy) {
                return Some(tile);
            }
        }
        let inside = |quad: [[f32; 3]; 4]| {
            let side = |a: [f32; 3], b: [f32; 3]| {
                (b[0] - a[0]) * (py - a[1]) - (b[1] - a[1]) * (px - a[0])
            };
            let s = [
                side(quad[0], quad[1]),
                side(quad[1], quad[2]),
                side(quad[2], quad[3]),
                side(quad[3], quad[0]),
            ];
            s.iter().all(|&v| v >= 0.0) || s.iter().all(|&v| v <= 0.0)
        };
        let mut best = None;
        'rows: for (z, row) in layout.rows().iter().enumerate().rev() {
            for x in 0..row.len() {
                let tile = Tile::new(x as i32, z as i32);
                let target = SPOTS.iter().any(|s| s.target == tile)
                    || w.guides.iter().any(|g| g.tile == tile);
                if !target && !layout.is_floor(tile) {
                    continue;
                }
                let y = layout.height(tile);
                let (fx, fz) = (x as f32, z as f32);
                if inside([
                    screen(fx, fz, y),
                    screen(fx + 1.0, fz, y),
                    screen(fx + 1.0, fz + 1.0, y),
                    screen(fx, fz + 1.0, y),
                ]) {
                    best = Some(tile);
                    break 'rows;
                }
            }
        }
        // A PC, the TV or the vending machine also takes a click on its body, three tiles tall.
        for spot in SPOTS.iter().filter(|s| s.sheet.is_none()) {
            if best.is_some_and(|b: Tile| b.z >= spot.target.z) {
                continue;
            }
            let (x, z, y) = (
                spot.target.x as f32,
                (spot.target.z + 1) as f32,
                layout.height(spot.target),
            );
            if inside([
                screen(x, z, y),
                screen(x + 1.0, z, y),
                screen(x + 1.0, z, y + 48.0),
                screen(x, z, y + 48.0),
            ]) {
                return Some(spot.target);
            }
        }
        best
    }

    fn t(&self, source: &str) -> String {
        self.language.s(source)
    }

    fn use_spot(&mut self, spot: Spot) -> Option<Action> {
        self.used = Some(spot.service);
        let language = self.language;
        let pages = |v: &[&str]| v.iter().map(|p| language.s(p)).collect::<Vec<_>>();
        let dialogue = match spot.service {
            Service::Guide(super::field::Guide::EggKeeper) => {
                self.walker.turn_guide(spot);
                self.redraw();
                return Some(Action::EggKeeper);
            }
            Service::Guide(guide) => {
                self.walker.turn_guide(spot);
                Dialogue::new(pages(guide.pages()), false, Then::Close)
            }
            Service::Heal => {
                let ready = self.charge >= 1.0;
                let mut lines = vec![
                    "안녕하세요! 포켓몬센터입니다.\n지친 포켓몬의 체력을 회복시켜 드립니다.",
                    if ready {
                        "포켓몬을 쉬게 하겠습니까?"
                    } else {
                        super::healing::charge_line(self.charge)
                    },
                ];
                if !ready {
                    lines.extend([
                        "회복 기계는 시간이 지나거나\n트레이너님이 AI 작업을 하시면 충전됩니다.",
                        "회복 기계 화면이 환하게 켜지면\n다시 와 주십시오.",
                    ]);
                }
                Dialogue::new(
                    pages(&lines),
                    ready,
                    if ready { Then::Heal } else { Then::Close },
                )
            }
            Service::Shop => Dialogue::new(
                pages(&["어서 오세요!\n무엇을 도와드릴까요?"]),
                false,
                Then::Open(Service::Shop),
            ),
            Service::Drinks => self.vending_menu(),
            Service::Pc => Dialogue::new(
                vec![
                    self.language
                        .t("{name|은/는} PC의 전원을 켰다!", &[("name", &self.trainer)]),
                ],
                false,
                Then::Open(Service::Pc),
            ),
            // This version's news, or the original's line (std_tv, msg_0733_00033) before the first.
            Service::Tv => Dialogue::new(
                pages(crate::update::news(env!("CARGO_PKG_VERSION")).unwrap_or(&["TV가 있다…"])),
                false,
                Then::Close,
            ),
            Service::Trade | Service::Battle => {
                let greeting = if spot.service == Service::Trade {
                    "교환 코너입니다.\n근처 트레이너와 교환할 수 있습니다."
                } else {
                    "대전 코너입니다.\n근처 트레이너와 대전할 수 있습니다."
                };
                Dialogue::new(
                    pages(&[greeting, "방에 들어가시겠습니까?"]),
                    true,
                    Then::Open(spot.service),
                )
            }
            Service::Exchange(_) => Dialogue::new(
                pages(&["교환 서비스 코너입니다.\n모으신 BP를 상품과 교환해 드립니다."]),
                false,
                Then::Open(spot.service),
            ),
        };
        self.dialogue = Some(dialogue);
        self.redraw();
        None
    }

    /// `eggDialogue`: the egg keeper's own lines for what he offers (the original Day-Care Man asks YES/NO).
    pub fn egg_dialogue(&mut self, offer: crate::battle::egg::Offer) {
        use crate::battle::egg::Offer;
        let greeting = "나는 포켓몬 알을 맡아 두고 있단다.";
        let (lines, asks): (Vec<&str>, bool) = match offer {
            Offer::Ready => (
                vec![
                    greeting,
                    "일하는 동안 품어 주면 태어나는 알이야.\n하나 데려가 주겠니?",
                ],
                true,
            ),
            Offer::Holding => (
                vec![
                    "알은 잘 품고 있니?",
                    "AI 작업을 하는 동안\n알도 조금씩 자란단다.",
                ],
                false,
            ),
            Offer::PartyFull => (
                vec![
                    greeting,
                    "데리고 다니는 포켓몬이 가득하구나.\nPC에 한 마리를 맡기고 다시 오렴.",
                ],
                false,
            ),
            Offer::NeedsBadges => (super::field::Guide::EggKeeper.pages().to_vec(), false),
        };
        let pages = lines.iter().map(|l| self.t(l)).collect();
        let then = if asks { Then::Egg } else { Then::Close };
        self.dialogue = Some(Dialogue::new(pages, asks, then));
        self.redraw();
    }

    /// The save's answer to `ReceiveEgg`.
    pub fn egg_received(&mut self, received: bool) {
        let pages = if received {
            vec![
                self.language
                    .t("{name|은/는} 알을 받았다!", &[("name", &self.trainer)]),
                self.t("소중히 품어 주렴."),
            ]
        } else {
            vec![self.t("알을 받지 못했다.\n파티와 가방은 그대로다.")]
        };
        self.dialogue = Some(Dialogue::new(pages, false, Then::Close));
        self.redraw();
    }

    /// HGSS scr_seq_0794_T07R0106 script 3: the line, the drinks with their prices and the money box.
    fn vending_menu(&self) -> Dialogue {
        let catalog = crate::items::catalog();
        let mut menu: Vec<(String, String)> = DRINKS
            .iter()
            .map(|&(id, price)| {
                let name = catalog
                    .iter()
                    .find(|i| i.id == id)
                    .map_or(id.to_owned(), |i| i.name(self.language).to_owned());
                let price = self
                    .language
                    .t("{money}원", &[("money", &price.to_string())]);
                (name, price)
            })
            .collect();
        menu.push((self.t("그만둔다"), String::new()));
        let mut d = Dialogue::new(
            vec![self.t("자판기다.\n어떤 음료를 살까?")],
            false,
            Then::Close,
        );
        d.menu = menu;
        d.money = Some(self.money);
        d
    }

    fn choose(&mut self, index: usize) -> Option<Action> {
        match DRINKS.get(index) {
            Some(&(item, _)) => Some(Action::Vend(item)),
            None => {
                self.say("음료를 사지 않기로 했다.", Then::Close);
                None
            }
        }
    }

    /// The machine's answer to `Vend(item)`, with the money afterwards.
    pub fn vended(&mut self, item: &str, outcome: Vending, money: u32) {
        self.money = money;
        let language = self.language;
        let name = crate::items::catalog()
            .into_iter()
            .find(|i| i.id == item)
            .map_or(item.to_owned(), |i| i.name(language).to_owned());
        let with_item = |source: &str| language.t(source, &[("item", &name)]);
        let full = language.s("안타깝게도\n가방이 가득 찼다...");
        let dropped = || vec![language.s("덜컹!"), with_item("{item|이/가} 나왔다!")];
        let bonus = || {
            vec![
                language.s("덜컹!"),
                with_item("덤으로 {item|이/가}\n하나 더 나왔다!"),
            ]
        };
        let (pages, then) = match outcome {
            Vending::NotEnoughMoney => (vec![language.s("돈이 모자란다...")], Then::Close),
            Vending::BagFull => (vec![full], Then::Close),
            Vending::Dropped(None) => (dropped(), Then::Vending),
            Vending::Dropped(Some(false)) => {
                ([dropped(), bonus(), vec![full]].concat(), Then::Close)
            }
            Vending::Dropped(Some(true)) => {
                // std_give_item_verbose: msg_0040_00025, then 00089 with the pocket's name.
                let put = language.t(
                    "{name|은/는} {item|을/를}\n{pocket} 포켓에 넣었다.",
                    &[
                        ("name", &self.trainer),
                        ("item", &name),
                        ("pocket", &language.s("회복")),
                    ],
                );
                (
                    [
                        dropped(),
                        bonus(),
                        vec![with_item("{item|을/를} 얻었다!"), put],
                    ]
                    .concat(),
                    Then::Vending,
                )
            }
        };
        let mut d = Dialogue::new(pages, false, then);
        d.money = Some(money);
        self.dialogue = Some(d);
    }

    fn dialogue_key(&mut self, key: Key) -> Option<Action> {
        let current = self.dialogue.clone()?;
        if current.choosing() {
            let count = current.menu.len();
            return match key {
                Key::Confirm => self.choose(current.cursor),
                Key::Cancel | Key::Back => self.choose(count - 1),
                Key::Up | Key::Down => {
                    if let Some(d) = &mut self.dialogue {
                        d.cursor = if key == Key::Up {
                            (d.cursor + count - 1) % count
                        } else {
                            (d.cursor + 1) % count
                        };
                    }
                    None
                }
                _ => None,
            };
        }
        match key {
            Key::Confirm => self.advance_dialogue(&current),
            Key::Cancel | Key::Back if current.then == Then::HandBack => {
                self.advance_dialogue(&current)
            }
            Key::Cancel | Key::Back => self.answer(false, &current),
            Key::Up | Key::Down if current.asking() => {
                if let Some(d) = &mut self.dialogue {
                    d.yes = !d.yes;
                }
                None
            }
            _ => None,
        }
    }

    fn advance_dialogue(&mut self, current: &Dialogue) -> Option<Action> {
        if current.choosing() {
            return self.choose(current.cursor);
        }
        if current.asking() {
            return self.answer(current.yes, current);
        }
        if self.heal_running() {
            return None;
        }
        if current.page + 1 < current.pages.len() {
            if let Some(d) = &mut self.dialogue {
                d.page += 1;
            }
            return None;
        }
        if current.then == Then::HandBack {
            // The result line stays while the player takes the balls back and the nurse bows.
            if let Some(d) = &mut self.dialogue {
                d.then = Then::Close;
            }
            self.walker.hand_back();
            self.redraw();
            return None;
        }
        self.dialogue = (current.then == Then::Vending).then(|| self.vending_menu());
        self.redraw();
        match current.then {
            // "이쪽으로 들어오세요.": the receptionist walks the player in; the screen opens behind the door.
            Then::Open(service @ (Service::Trade | Service::Battle)) => {
                if let Some(spot) = SPOTS.iter().find(|s| s.service == service) {
                    self.walker.start_escort(*spot);
                    self.redraw();
                }
                None
            }
            Then::Open(service) => Some(Action::Open(service)),
            _ => None,
        }
    }

    fn answer(&mut self, yes: bool, current: &Dialogue) -> Option<Action> {
        if current.then == Then::Egg && current.asking() {
            if yes {
                return Some(Action::ReceiveEgg);
            }
            self.say("그래, 마음이 바뀌면 다시 오렴.", Then::Close);
            return None;
        }
        if current.asking() && matches!(current.then, Then::Open(Service::Trade | Service::Battle))
        {
            self.dialogue = Some(if yes {
                Dialogue::new(vec![self.t("이쪽으로 들어오세요.")], false, current.then)
            } else {
                Dialogue::new(vec![self.t("또 이용해 주십시오.")], false, Then::Close)
            });
            return None;
        }
        if current.then == Then::Heal && current.asking() {
            if !yes {
                self.say("또 오십시오!", Then::Close);
                return None;
            }
            // The question stays up while the heal pose hands the balls over.
            let line = current.pages.get(current.page).cloned().unwrap_or_default();
            self.dialogue = Some(Dialogue::new(vec![line], false, Then::Close));
            self.walker.start_healing(self.party);
            self.redraw();
            return None;
        }
        self.dialogue = None;
        self.redraw();
        None
    }

    /// The field at 2× over the 512 × 384 content, the fade, and the conversation.
    pub fn draw(&self, canvas: &mut Canvas, fonts: &Fonts, window: Option<&Image>, k: f64) {
        canvas.draw_picture(&self.frame, (0.0, 0.0), (512.0 * k, 384.0 * k), 1.0);
        let darkness = self.walker.darkness();
        if darkness > 0.0 {
            hgss::fill_rect(canvas, Rect::new(0.0, 0.0, 512.0, 384.0), 0, darkness, k);
        }
        let Some(d) = &self.dialogue else { return };
        let Some(line) = d.pages.get(d.page) else {
            return;
        };
        if d.asking() {
            let titles = [self.t("예"), self.t("아니요")];
            let titles = [titles[0].as_str(), titles[1].as_str()];
            let (w, h) = field::choices_size(fonts, &titles);
            let at = (504.0 - w, 384.0 - field::DIALOGUE_HEIGHT - 8.0 - h);
            field::choices(canvas, fonts, window, &titles, usize::from(!d.yes), at, k);
        }
        if d.choosing() {
            let rows = d.menu.len() as f64;
            let frame = Rect::new(
                0.0,
                0.0,
                MENU_WIDTH + 32.0,
                rows * field::DIALOGUE_LINE + 32.0,
            );
            field::field_window(canvas, window, frame, k);
            let style = field::dialogue_style(hgss::INK);
            let arrow = Style::new(Face::Secondary, 18.0, hgss::INK);
            for (i, (title, detail)) in d.menu.iter().enumerate() {
                let row = Self::menu_row(i);
                let ty =
                    row.y + (field::DIALOGUE_LINE - fonts.line_height(Face::Regular, 20.0)) / 2.0;
                if i == d.cursor {
                    let ay = row.y
                        + (field::DIALOGUE_LINE - fonts.line_height(Face::Secondary, 18.0)) / 2.0;
                    let ax = row.x + (18.0 - fonts.width(arrow, "▶")) / 2.0;
                    text::draw(fonts, canvas, arrow, "▶", (ax, ay), k, 1.0);
                }
                text::draw(fonts, canvas, style, title, (row.x + 22.0, ty), k, 1.0);
                let dx = row.x + row.w - fonts.width(style, detail);
                text::draw(fonts, canvas, style, detail, (dx, ty), k, 1.0);
            }
        }
        if let Some(money) = d.money {
            // FieldSystem_ShowMoneyBox: a 10 × 4-tile window, "Money" on line 1, the amount right-aligned on line 2.
            field::field_window(canvas, window, Rect::new(288.0, 0.0, 192.0, 96.0), k);
            let style = field::dialogue_style(hgss::INK);
            let ty = (field::DIALOGUE_LINE - fonts.line_height(Face::Regular, 20.0)) / 2.0;
            text::draw(
                fonts,
                canvas,
                style,
                &self.t("소지금"),
                (304.0, 16.0 + ty),
                k,
                1.0,
            );
            let amount = self
                .language
                .t("{money}원", &[("money", &money.to_string())]);
            let ax = 304.0 + 160.0 - fonts.width(style, &amount);
            text::draw(fonts, canvas, style, &amount, (ax, 48.0 + ty), k, 1.0);
        }
        let waits = !d.asking() && !d.choosing() && !self.heal_running();
        field::continue_window(canvas, fonts, line, waits, k);
    }

    /// The field as last drawn, 256 × 192.
    pub fn frame(&self) -> &Image {
        &self.frame
    }

    /// A menu row in the 512 × 384 content: the window at tile (1, 1) one tile in from its frame.
    fn menu_row(i: usize) -> Rect {
        Rect::new(
            16.0,
            16.0 + i as f64 * field::DIALOGUE_LINE,
            MENU_WIDTH,
            field::DIALOGUE_LINE,
        )
    }

    pub fn talking(&self) -> bool {
        self.dialogue.is_some()
    }

    /// The conversation's page on screen.
    pub fn line(&self) -> Option<&str> {
        let d = self.dialogue.as_ref()?;
        d.pages.get(d.page).map(String::as_str)
    }
}
