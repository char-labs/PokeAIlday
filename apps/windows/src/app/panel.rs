//! The game panel a click on the pet opens: macOS `PixelGamePanelPresenter` showing `PetView.statusContent`,
//! starting on the main menu. The fonts (about 12 MB) and menu sprites are read on a worker when it opens and
//! dropped when it closes, so the pet holds none of it at rest and the UI thread reads no files.

use super::evolve::{self, Evolution};
use super::fight;
use super::nickname::{self, Nickname};
use super::starter::{
    font_folder, hit_test, modifiers, panel_k, present_layered, resource_root, sizing,
    stepped_zoom, zoom_for_width,
};
use super::{wide, window_dpi};
use pokeailday::canvas::{Canvas, Image};
use pokeailday::github::coordinator::{Action as GitHubAction, Event as GitHubEvent};
use pokeailday::l10n::Language;
use pokeailday::lounge::field::{Facing, Walker};
use pokeailday::lounge::view::{self as lounge, View as Lounge};
use pokeailday::pokemon::{Catalog, PartyPokemon};
use pokeailday::ui::badges::{self, Badges};
use pokeailday::ui::bag::{self, Bag};
use pokeailday::ui::confirm::{self, Answer, Confirmation};
use pokeailday::ui::egg_hatch::{self, Hatch};
use pokeailday::ui::gym_cut_in;
use pokeailday::ui::held::{self, Held};
use pokeailday::ui::hgss::Rect;
use pokeailday::ui::keys::{AppShortcut, Key};
use pokeailday::ui::learn::{self, Learn};
use pokeailday::ui::machine::{self, Machine, Stone};
use pokeailday::ui::main_menu::{self, Destination, MainMenu};
use pokeailday::ui::naming;
use pokeailday::ui::party::{self, Party};
use pokeailday::ui::pc::{self, Pc};
use pokeailday::ui::pet_page::{self, PetPage, StagePose};
use pokeailday::ui::recovery::{self, Recovery};
use pokeailday::ui::red_reward::{self, RedRewardScreen, RedRewardSession};
use pokeailday::ui::relearner::{self, Relearner};
use pokeailday::ui::settings::{self, Settings};
use pokeailday::ui::shop::{self, Currency, Shop};
use pokeailday::ui::summary::{self, Summary};
use pokeailday::ui::text::Fonts;
use pokeailday::ui::trainer_card::{self, CardData, TrainerCard};
use pokeailday::ui::transition;
use pokeailday::ui::{Assets, keyboard_help, shell};
use pokeailday::ui::{field, field_wait};
use std::cell::RefCell;
use std::rc::Rc;
use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows_sys::Win32::Graphics::Gdi::{
    GetMonitorInfoW, MONITOR_DEFAULTTONEAREST, MONITORINFO, MonitorFromRect,
};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    GetKeyState, ReleaseCapture, SetCapture, TME_LEAVE, TRACKMOUSEEVENT, TrackMouseEvent, VK_DOWN,
    VK_LBUTTON, VK_LEFT, VK_RIGHT, VK_SHIFT, VK_SPACE, VK_UP,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

const CLASS: &str = "PokeAIldayPanel";
/// The worker's fonts and sprites; lparam is a `Box<Loaded>`.
const WM_APP_PANEL_READY: u32 = WM_APP + 4;
/// A worker read the battle's pictures (`Box<fight::Fetched>`).
const WM_APP_PANEL_ART: u32 = WM_APP + 5;
/// Turns battle pages while text plays, only then.
const TIMER_BATTLE: usize = 5;
/// A worker read the nickname screens' pictures (`Box<nickname::Files>`).
const WM_APP_PANEL_NICKNAME: u32 = WM_APP + 6;
/// The nickname question's fades and the naming screen's motion, about 60 frames a second, only then.
const TIMER_NICKNAME: usize = 6;
const NICKNAME_MS: u32 = 16;
/// A worker read the evolution scene's pictures (`Box<evolve::Files>`).
const WM_APP_PANEL_EVOLUTION: u32 = WM_APP + 7;
/// The evolution scene's 30 Hz frames, only while it moves.
const TIMER_EVOLUTION: usize = 7;
/// A battle page's `Motion` (HP scroll, lunge, generic effect) at 30 Hz, only while it plays.
const TIMER_MOTION: usize = 8;
/// `HGSSWildEncounterTransition` at 30 Hz, only while it covers the meadow.
const TIMER_TRANSITION: usize = 9;
/// `VK_HANGUL`: the naming screen's 한/영 toggle.
const VK_HANGUL: u32 = 0x15;
const WM_MOUSELEAVE: u32 = 0x02A3;
/// `HGSSPartyBounce`: flips the selected party icon every half cycle while the party shows.
const TIMER_BOUNCE: usize = 1;
/// The Trainer Card's flip, about 60 frames a second for its 0.28 s.
const TIMER_FLIP: usize = 2;
/// HP or PP rising after an item use (`RecoveryItemPanel.updateDisplay`).
const TIMER_RISE: usize = 3;
/// The waiting meadow's 15 frames a second (`TimelineView(.animation(minimumInterval: 1 / 15))`), only while shown.
const TIMER_FIELD: usize = 4;
const FIELD_MS: u32 = 66;
/// A worker read the Lounge's room and pictures (`Box<Option<lounge::Assets>>`).
const WM_APP_PANEL_LOUNGE: u32 = WM_APP + 8;
/// The Lounge's 60 Hz field frames, only while something moves (`LoungeWalker.needsFrames`).
const TIMER_LOUNGE: usize = 10;
const LOUNGE_MS: u32 = 16;
/// A worker read the PC's pictures (`Box<PcFiles>`).
const WM_APP_PANEL_PC: u32 = WM_APP + 9;
/// A worker rebuilt the party after the PC changed it (`Box<PartyFiles>`).
const WM_APP_PANEL_PARTY: u32 = WM_APP + 10;
/// The PC's release animation at 60 Hz, only while an icon shrinks.
const TIMER_PC: usize = 11;
/// The battle party's motion while it is open: the picker's icon bounce (`HGSSPartyBounce`) or the select
/// screen's cursor pulse every 0.1 s (`HGSSBattleSubMenuCursor`).
const TIMER_PULSE: usize = 12;
/// `HGSSBadgeAwardScreen`'s frames: 16 ms while the badge drops or a glint blinks, asleep in between.
const TIMER_AWARD: usize = 14;
/// 60 Hz while the trade sequence plays (`HGSSTradeSequenceView`'s timeline).
const TIMER_TRADE_SEQUENCE: usize = 13;
/// A worker read the trade sequence's model and the two Pokémon (`Box<SequenceFiles>`).
const WM_APP_PANEL_TRADE_SEQUENCE: u32 = WM_APP + 17;

/// What the trade sequence reads once a trade completes: the two pet sprites' first frames and the ball model.
struct SequenceFiles {
    sending: Option<Image>,
    receiving: Option<Image>,
    model: Option<pokeailday::ui::trade_sequence::BallModel>,
    hour: u32,
}
/// A worker read the shop's pictures for the menu's 프렌들리숍 (`Box<Vec<(String, Option<Image>)>>`).
const WM_APP_PANEL_SHOP: u32 = WM_APP + 11;
/// The update check's answer (`Box<settings::Update>`).
const WM_APP_PANEL_UPDATE: u32 = WM_APP + 12;
/// The trade changed (`trade::Runtime`); the screen draws it again.
const WM_APP_PANEL_TRADE: u32 = WM_APP + 15;
/// A worker read the trade screen's pictures (`Box<Vec<(String, Option<Image>)>>`).
const WM_APP_PANEL_TRADE_FILES: u32 = WM_APP + 16;
/// The nearby battle changed (`link_battle_changed`).
const WM_APP_PANEL_LINK_BATTLE: u32 = WM_APP + 19;
/// The battle list's pictures, read on a worker: `Box<Vec<(String, Option<Image>)>>`.
const WM_APP_PANEL_LINK_BATTLE_FILES: u32 = WM_APP + 20;
/// A worker read the Red reward screen's pictures (`Box<RedRewardFiles>`).
const WM_APP_PANEL_RED_REWARD: u32 = WM_APP + 21;
/// The Red reward screen's turning rays at 30 Hz, only while it shows (none with reduced motion).
const TIMER_RED_REWARD: usize = 15;
const RED_REWARD_MS: u32 = 33;
/// The egg hatch scene's pictures from a worker, and its 30 Hz timer while it plays (`HGSSEggHatchScreen`).
const WM_APP_PANEL_HATCH: u32 = WM_APP + 22;
const TIMER_HATCH: usize = 16;
/// The Pet page's stage walk, only while it shows an unpinned pet with animations on.
const TIMER_PET_PAGE: usize = 17;
const PET_PAGE_MS: u32 = 33;
/// The app changed the pet's settings: the Pet page reads them again once the panel is free.
const WM_APP_PANEL_PET: u32 = WM_APP + 23;

/// What the hatch scene's worker read: its pictures and timeline.
type HatchFiles = (Vec<(String, Option<Image>)>, Option<egg_hatch::Timeline>);

/// The Red reward screen's region and the pictures a worker read for it.
struct RedRewardFiles {
    region: &'static str,
    images: Vec<(String, Option<Image>)>,
}

/// The panel window, for posts from the app while the panel may be borrowed.
static PANEL_WINDOW: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// A party member as the save has it: species, level, experience points and the rest.
pub(super) type Lead = (String, u32, u32, PartyPokemon);

/// What the worker reads; `Send`, unlike the `Rc` pictures the screens keep.
struct Files {
    fonts: Option<Fonts>,
    icons: Vec<Option<Image>>,
    members: Vec<party::Member>,
    details: Vec<summary::Data>,
    images: Vec<(String, Option<Image>)>,
    learning: Vec<Learning>,
}

/// One member's known moves and the level-up moves waiting for it, as `MoveLearningPanel` shows them.
#[derive(Clone, Default)]
struct Learning {
    known: Vec<learn::Row>,
    pending: Vec<learn::Row>,
}

struct Loaded {
    fonts: Fonts,
    menu: MainMenu,
    party: Party,
    /// The party shows instead of the main menu.
    in_party: bool,
    summary: Summary,
    details: Vec<summary::Data>,
    /// The party member whose summary shows over the party.
    shown: Option<usize>,
    card: TrainerCard,
    in_card: bool,
    badges: Badges,
    in_badges: bool,
    /// `gameConfirmation`: the question over the screen and what it asks.
    confirm: Option<(Confirmation, Ask)>,
    /// 배틀하기's transition over the meadow: when it started and whether it is night.
    /// When, at night, and for a gauge trainer (`HGSSTrainerEncounterTransition`).
    transition: Option<(std::time::Instant, bool, bool)>,
    field_frame: Option<Rc<Image>>,
    bag: Bag,
    in_bag: bool,
    /// `RecoveryItemPanel` over the bag: the flow, the party as shown, and the target after the use.
    recovery: Option<(Recovery, Vec<recovery::Target>, Option<PartyPokemon>)>,
    /// `HeldItemPanel` over the bag.
    held: Option<Held>,
    /// When the card flip began, and the side it began on.
    flip: Option<(std::time::Instant, bool)>,
    /// The waiting meadow (`HGSSEncounterField`) in place of the main menu.
    field: Option<FieldView>,
    /// The wild battle on both screens.
    battle: Option<fight::View>,
    learning: Vec<Learning>,
    learn_art: learn::Pictures,
    /// `MoveLearningPanel` over the party for member `.0`.
    learn: Option<(usize, Learn)>,
    /// `learnedMoveNotice`: the pages after a move change, read with ▼.
    notice: std::collections::VecDeque<String>,
    /// `deferredLearningID`: put off with Esc until the panel opens again.
    deferred: Option<u16>,
    /// After a capture: the nickname question, then the naming, on both screens.
    nickname: Option<Nickname>,
    /// `HGSSEvolutionScreen` over the main menu or the meadow.
    evolution: Option<Evolution>,
    /// `MoveRelearnerPanel` from the bag's Heart Scale, on both screens.
    relearner: Option<Relearner>,
    /// `MachineTeachingPanel` over the party, one screen.
    machine: Option<Machine>,
    /// `EvolutionStonePanel` over the party, one screen.
    stone: Option<Stone>,
    /// The pictures read when the panel opened, for screens drawn from them later (the relearner).
    assets: Assets,
    /// `HGSSLoungeView` in place of the main menu, and whether its files are on their way.
    lounge: Option<Lounge>,
    lounge_pending: bool,
    /// `HGSSShopScreen` over the Lounge, and the pictures read with the Lounge for it.
    shop: Option<Shop>,
    /// The BP counter the shop screen serves, or none for the Friendly Shop.
    shop_counter: Option<pokeailday::lounge::field::Counter>,
    shop_pictures: Vec<(String, Option<Rc<Image>>)>,
    /// `HGSSTradeScreen` over the Lounge, the party member it last showed the other side, and whether its
    /// pictures are on their way.
    trade: Option<(pokeailday::ui::trade::TradeScreen, Option<String>)>,
    trade_pending: bool,
    /// The badge just won and when its screen opened (`awardedBadge`).
    award: Option<(pokeailday::ui::badge_award::BadgeAward, f64)>,
    /// 대전 (`HGSSLinkBattleScreen`), kept under the battle screens while a nearby battle plays.
    link_battle: Option<pokeailday::ui::link_battle::LinkBattleScreen>,
    link_battle_pending: bool,
    /// The nearby battle the battle screens opened for, so a finished one does not open again.
    link_battle_shown: Option<String>,
    /// The two-screen trade sequence and the clock time it started, while a finished trade plays.
    trade_sequence: Option<(pokeailday::ui::trade_sequence::Sequence, f64)>,
    trade_sequence_pending: bool,
    /// 통신 (`HGSSCommunicationMenu`) from the main menu while the Lounge is off.
    communication: Option<pokeailday::ui::communication::Communication>,
    /// `HGSSPCStorageView` over the Lounge on both screens, whether its pictures are on their way, and whether it
    /// changed the party (the party screens are rebuilt when it closes).
    pc: Option<Pc>,
    pc_pending: bool,
    /// The settings screen (`accountContent`) in place of the main menu.
    settings: Option<Settings>,
    /// The 펫 page in place of the main menu.
    pet_page: Option<PetStage>,
    pc_party_changed: bool,
    /// `RedRewardView` in place of the main menu, and whether its pictures are on their way.
    red_reward: Option<RefCell<RedRewardScreen>>,
    red_reward_pending: bool,
    /// `HGSSEggSummaryView` over the party, with its Egg Watch line.
    egg_memo: Option<String>,
    /// `HGSSEggHatchScreen` over the menu or the Lounge.
    hatch: Option<Hatch>,
}

/// The meadow's cursors: the party tray (`members.len()` is 돌아가기) and the question's answer.
#[derive(Default)]
struct FieldView {
    cursor: usize,
    answer: usize,
}

struct Chrome {
    key: (f64, bool, shell::Button, shell::Button),
    canvas: Canvas,
    mask: pokeailday::canvas::Mask,
}

/// What the pet window last told the panel about the encounter gauge.
#[derive(Default)]
pub(super) struct Gauge {
    pub progress: f64,
    pub pending: bool,
    pub working: bool,
    /// A battle is in progress in the save: 배틀 resumes it.
    pub fighting: bool,
    /// The gauge trainer behind `pending` (`pendingEncounter.trainer`).
    pub trainer: Option<&'static pokeailday::battle::trainers::TrainerClass>,
    /// `isLocalTrainerNext`.
    pub trainer_next: bool,
}

struct Panel {
    window: HWND,
    language: Language,
    trainer: Option<String>,
    /// What the Trainer Card prints, taken from the save when the panel opens.
    card_data: Option<CardData>,
    /// The bag's pockets, rebuilt from the save each time the panel opens.
    pockets: Vec<Vec<bag::Entry>>,
    /// The party as the save has it when the panel opens; item use keeps it current.
    pokemon: Vec<PartyPokemon>,
    /// `heldItemRecipientID`: the party's 지니게 하다 opened the bag for this member.
    give_to: Option<usize>,
    gauge: Gauge,
    /// When each gauge gain arrived on `clock`, for the leaves it sends flying.
    gains: Vec<f64>,
    /// `TIMER_PULSE`'s interval while it runs, and its beats so far.
    pulse: (Option<u32>, usize),
    /// Badges held when the battle started: one more after it is a first gym win (`HGSSBadgeAwardScreen`).
    badges_at_start: (usize, usize),
    /// The battle's pictures, read on a worker; dropped with the files.
    art: fight::Art,
    /// The shell and the content mask as last drawn: they change only with the scale, the screens and the
    /// title-bar buttons, so animated screens (the meadow) redraw just their content.
    chrome: Option<Chrome>,
    clock: std::time::Instant,
    zoom: f64,
    /// The user sized the panel by an edge: the size stays as dragged instead of a whole-pixel step.
    dragged: bool,
    /// `game-panel-top-left`: where the user left the panel, until the app quits.
    top_left: Option<POINT>,
    /// The window's rectangle when a move or resize by the user began.
    grabbed: RECT,
    hovered: shell::Button,
    pressed: shell::Button,
    tracking: bool,
    /// The keyboard help's 돌아가기 button while the help is open.
    help: Option<Rect>,
    /// The pet's rectangle when the panel was asked for; the panel opens beside it.
    anchor: RECT,
    /// The pet window, which owns the scale and quit commands.
    owner: HWND,
    /// Asked to show; the files may still be on their way.
    open: bool,
    loaded: Option<Loaded>,
    /// The naming screen's input source (한/영), and the key whose `WM_CHAR` the naming already took.
    korean: bool,
    skip_char: bool,
    /// Lounge visits this run: each brings the next five guests (`LoungeWalker.entry(round:)`).
    lounge_round: i64,
    /// The files are being read again in a new language: the settings screen opens once they arrive.
    reopen_settings: bool,
    /// A nearby request's notice was clicked: its screen opens once the panel shows (`Some(battle)`).
    request: Option<bool>,
    /// A menu's GitHub 프로필에 펫 올리기: its window opens once the panel shows.
    github_request: bool,
    /// A clicked rematch toast's leader, whose badge the panel shows.
    badge_request: Option<&'static str>,
    /// When the Lounge's frames started counting, and how many have run.
    lounge_clock: Option<(std::time::Instant, u64)>,
    /// `redRewardSession`: 나중에 받기 holds the reward until the panel opens again.
    red_session: RedRewardSession,
}

thread_local! {
    static PANEL: RefCell<Option<Panel>> = const { RefCell::new(None) };
}

fn with_panel(f: impl FnOnce(&mut Panel)) -> bool {
    PANEL.with(|slot| match slot.try_borrow_mut() {
        Ok(mut guard) => guard.as_mut().map(f).is_some(),
        Err(_) => false,
    })
}

/// Makes the hidden panel window; `destroy` releases it.
pub(super) fn create(language: Language, zoom: f64, dragged: bool) {
    // SAFETY: standard class and window creation; the procedure only touches PANEL through try_borrow_mut.
    let window = unsafe {
        let instance = GetModuleHandleW(std::ptr::null());
        let class = wide(CLASS);
        RegisterClassW(&WNDCLASSW {
            lpfnWndProc: Some(panel_proc),
            hInstance: instance,
            lpszClassName: class.as_ptr(),
            hCursor: LoadCursorW(std::ptr::null_mut(), IDC_ARROW),
            hIcon: super::app_icon(false),
            ..Default::default()
        });
        CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
            class.as_ptr(),
            wide("PokeAIlday").as_ptr(),
            WS_POPUP,
            0,
            0,
            1,
            1,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            instance,
            std::ptr::null(),
        )
    };
    if window.is_null() {
        return;
    }
    PANEL_WINDOW.store(window as usize, std::sync::atomic::Ordering::Relaxed);
    PANEL.with(|slot| {
        *slot.borrow_mut() = Some(Panel {
            window,
            language,
            trainer: None,
            card_data: None,
            pockets: Vec::new(),
            pokemon: Vec::new(),
            give_to: None,
            gauge: Gauge::default(),
            gains: Vec::new(),
            pulse: (None, 0),
            badges_at_start: (0, 0),
            art: fight::Art::default(),
            chrome: None,
            clock: std::time::Instant::now(),
            zoom: zoom.clamp(shell::ZOOM_RANGE.0, shell::ZOOM_RANGE.1),
            dragged,
            top_left: None,
            grabbed: RECT::default(),
            hovered: shell::Button::None,
            pressed: shell::Button::None,
            tracking: false,
            help: None,
            anchor: RECT::default(),
            owner: std::ptr::null_mut(),
            open: false,
            loaded: None,
            // SAFETY: plain query.
            korean: unsafe { windows_sys::Win32::UI::Input::KeyboardAndMouse::GetKeyboardLayout(0) }
                as usize
                & 0xFFFF
                == 0x0412,
            skip_char: false,
            lounge_round: 0,
            lounge_clock: None,
            reopen_settings: false,
            request: None,
            github_request: false,
            badge_request: None,
            red_session: RedRewardSession::default(),
        })
    });
    // SAFETY: our own window; the IME is detached so the naming screen composes Hangul itself, as on macOS.
    unsafe {
        windows_sys::Win32::UI::Input::Ime::ImmAssociateContext(window, std::ptr::null_mut())
    };
}

/// The app's trade changed: the panel draws it again once it is free.
pub(super) fn trade_changed() {
    let window = PANEL_WINDOW.load(std::sync::atomic::Ordering::Relaxed);
    if window != 0 {
        // SAFETY: a post to our own panel window.
        unsafe { PostMessageW(window as HWND, WM_APP_PANEL_TRADE, 0, 0) };
    }
}

pub(super) fn link_battle_changed() {
    let window = PANEL_WINDOW.load(std::sync::atomic::Ordering::Relaxed);
    if window != 0 {
        // SAFETY: a post to our own panel window.
        unsafe { PostMessageW(window as HWND, WM_APP_PANEL_LINK_BATTLE, 0, 0) };
    }
}

pub(super) fn destroy() {
    if let Some(panel) = PANEL.with(|slot| slot.borrow_mut().take()) {
        // SAFETY: our own window, destroyed with no borrow held.
        unsafe { DestroyWindow(panel.window) };
    }
}

/// A nearby request's notice was clicked: the panel opens on its screen (macOS `pendingCommunication`).
pub(super) fn open_request(battle: bool) {
    with_panel(|p| p.request = Some(battle));
}

/// A menu's GitHub 프로필에 펫 올리기: the panel opens on the Pet page's GitHub window.
pub(super) fn request_github() {
    with_panel(|p| p.github_request = true);
}

/// A rematch toast was clicked: the panel opens on the badge case with this leader (`.gymRematch`).
pub(super) fn request_badge(badge: &'static str) {
    with_panel(|p| p.badge_request = Some(badge));
}

/// Our window, or null before it exists.
pub(super) fn window() -> HWND {
    PANEL_WINDOW.load(std::sync::atomic::Ordering::Relaxed) as HWND
}

/// The panel is already open when the notice is clicked.
pub(super) fn go_to_request() {
    with_panel(Panel::go_to_request);
}

/// A click on the pet: opens the panel beside it, or closes it when it is open (`toggleStatusByUser`).
/// Whether the panel is showing (false while it is borrowed: the caller then does nothing).
pub(super) fn is_open() -> bool {
    PANEL.with(|slot| {
        slot.try_borrow()
            .is_ok_and(|p| p.as_ref().is_some_and(|p| p.open))
    })
}

pub(super) fn toggle(
    owner: HWND,
    pet: RECT,
    trainer: Option<String>,
    lead: Vec<Lead>,
    card: Option<CardData>,
    inventory: pokeailday::items::Inventory,
    gauge: Gauge,
) {
    with_panel(|p| {
        if p.open {
            p.close();
            return;
        }
        p.open = true;
        p.red_session.panel_opened();
        super::record_display(pokeailday::analytics::display::Display::Panel(
            pokeailday::analytics::display::Surface::Status,
            true,
        ));
        p.gauge = gauge;
        p.anchor = pet;
        p.owner = owner;
        p.trainer = trainer;
        p.card_data = card;
        p.pockets = bag::pockets(&inventory, &pokeailday::items::catalog(), p.language);
        p.pokemon = lead.iter().map(|l| l.3.clone()).collect();
        if p.loaded.is_some() {
            p.show();
            if p.loaded.as_ref().is_some_and(|l| l.trade.is_some()) {
                super::trade::set_hidden(false);
                p.trade_after();
            }
            if p.loaded.as_ref().is_some_and(|l| l.link_battle.is_some()) {
                super::link_battle::set_hidden(false);
                p.link_battle_after();
            }
            p.award_timer();
            p.offer_red_reward();
            p.go_to_request();
        } else {
            load(p.window, p.language, lead, p.pockets.clone());
        }
    });
}

/// Reads the fonts and sprites on a worker and posts them to `window`.
fn load(window: HWND, language: Language, lead: Vec<Lead>, pockets: Vec<Vec<bag::Entry>>) {
    let window = window as usize;
    std::thread::spawn(move || {
        let read = |file: &str| resource_root().and_then(|r| Image::load(&r.join(file)));
        let catalog = Catalog::load();
        let members: Vec<party::Member> = lead
            .iter()
            .map(|(species, level, _, pokemon)| {
                party::Member::new(&catalog, species, *level, pokemon, language)
            })
            .collect();
        let details: Vec<summary::Data> = lead
            .iter()
            .map(|(species, level, experience, pokemon)| {
                summary::Data::new(&catalog, species, *level, *experience, pokemon, language)
            })
            .collect();
        drop(catalog);
        let party: Vec<PartyPokemon> = lead.iter().map(|l| l.3.clone()).collect();
        let learning = learning_rows(&party, language);
        let mut names = party::files(&members);
        names.extend(learn::files());
        names.extend(relearner::files());
        names.extend(summary::files(&details, language));
        names.extend(trainer_card::files());
        names.extend(badges::files());
        names.push(confirm::FRAME.into());
        names.extend(transition::trainer::files().map(String::from));
        names.extend(bag::files(&pockets));
        let files = Files {
            fonts: font_folder().and_then(|f| Fonts::load(&f)),
            icons: main_menu::icon_files().iter().map(|f| read(f)).collect(),
            images: names
                .into_iter()
                .map(|f| {
                    let image = read(&f);
                    (f, image)
                })
                .collect(),
            members,
            details,
            learning,
        };
        let files = Box::into_raw(Box::new(files));
        // SAFETY: the box is handed to the UI thread; if the post fails it is reclaimed here.
        unsafe {
            if PostMessageW(window as HWND, WM_APP_PANEL_READY, 0, files as LPARAM) == 0 {
                drop(Box::from_raw(files));
            }
        }
    });
}

/// Every member's known and waiting moves as rows. Parses the catalogs: a worker's job, or once after a battle
/// command whose pages offer a move.
/// Member `i`'s relearnable moves as rows, at full PP.
fn relearnable_rows(
    catalog: &Catalog,
    infos: &[pokeailday::pokemon::MoveInfo],
    i: usize,
    language: Language,
) -> Vec<learn::Row> {
    super::relearnable(i)
        .into_iter()
        .filter_map(|id| {
            let pp = catalog.move_by_id(id)?.pp;
            learn::Row::new(catalog, infos, id, pp, pp, language)
        })
        .collect()
}

/// The TM/HM `item`'s move as the learn panel lists it.
fn machine_row(item: &str, language: Language) -> Option<learn::Row> {
    let id = pokeailday::items::catalog()
        .into_iter()
        .find(|i| i.id == item)?
        .machine_move?;
    let catalog = Catalog::load();
    let pp = catalog.move_by_id(id)?.pp;
    learn::Row::new(
        &catalog,
        &pokeailday::pokemon::move_infos(),
        id,
        pp,
        pp,
        language,
    )
}

/// The member's first waiting move that was not put off.
fn next_learning(loaded: &Loaded, i: usize) -> Option<learn::Row> {
    let first = loaded.learning.get(i)?.pending.first()?;
    (Some(first.id) != loaded.deferred).then(|| first.clone())
}

fn learning_rows(party: &[PartyPokemon], language: Language) -> Vec<Learning> {
    let catalog = Catalog::load();
    let infos = pokeailday::pokemon::move_infos();
    let row = |id: u16, pp: u8, max: u8| learn::Row::new(&catalog, &infos, id, pp, max, language);
    party
        .iter()
        .map(|p| Learning {
            known: p
                .moves
                .iter()
                .filter_map(|m| row(m.id, m.pp, m.max_pp))
                .collect(),
            pending: p
                .pending_moves
                .iter()
                .filter_map(|&id| {
                    let pp = catalog.move_by_id(id)?.pp;
                    row(id, pp, pp)
                })
                .collect(),
        })
        .collect()
}

impl Panel {
    /// Both battle screens are up.
    fn dual(&self) -> bool {
        self.loaded.as_ref().is_some_and(|l| {
            l.battle.is_some()
                || l.nickname.as_ref().is_some_and(|n| !n.single)
                || l.relearner.is_some()
                || l.pc.is_some()
                || l.trade_sequence.is_some()
                || l.award.is_some()
        })
    }

    fn k(&self) -> f64 {
        panel_k(self.window, self.zoom, self.dual(), self.dragged)
    }

    fn ready(&mut self, files: Files) {
        // Closed again while loading, or the fonts are missing: keep nothing.
        let Some(fonts) = files.fonts.filter(|_| self.open) else {
            self.open = false;
            return;
        };
        let icons = files.icons.into_iter().map(|i| i.map(Rc::new)).collect();
        let assets = Assets::preloaded(files.images);
        self.loaded = Some(Loaded {
            fonts,
            menu: MainMenu::new(icons),
            party: Party::load(&assets, files.members),
            in_party: false,
            summary: Summary::load(&assets, &files.details, self.language, true),
            details: files.details,
            shown: None,
            card: TrainerCard::load(&assets),
            in_card: false,
            badges: Badges::load(&assets),
            in_badges: false,
            confirm: None,
            transition: None,
            field_frame: assets.image(confirm::FRAME),
            bag: Bag::load(&assets, &self.pockets),
            in_bag: false,
            recovery: None,
            held: None,
            flip: None,
            field: None,
            battle: None,
            learning: files.learning,
            learn_art: Learn::pictures(&assets),
            learn: None,
            notice: std::collections::VecDeque::new(),
            deferred: None,
            nickname: None,
            evolution: None,
            lounge: None,
            lounge_pending: false,
            shop: None,
            shop_counter: None,
            shop_pictures: Vec::new(),
            trade: None,
            trade_pending: false,
            award: None,
            link_battle: None,
            link_battle_pending: false,
            link_battle_shown: None,
            trade_sequence: None,
            trade_sequence_pending: false,
            communication: None,
            pc: None,
            pc_pending: false,
            settings: None,
            pet_page: None,
            pc_party_changed: false,
            red_reward: None,
            red_reward_pending: false,
            relearner: None,
            machine: None,
            stone: None,
            assets,
            egg_memo: None,
            hatch: None,
        });
        if let Some(loaded) = &mut self.loaded {
            loaded.party.egg = super::egg_state().0;
            loaded.summary.unown_forms = super::unown_forms();
        }
        if let Some(loaded) = &mut self.loaded {
            loaded.menu.set_lounge(super::lounge_on());
        }
        if std::mem::take(&mut self.reopen_settings) {
            self.open_settings();
        }
        // `dueEvolutionID` plays over the menu as the panel opens, then `dueHatch`.
        self.offer_evolution();
        self.offer_hatch();
        self.offer_red_reward();
        self.show();
        self.go_to_request();
    }

    /// From the main menu, settings, the card, the badge case or the Pet page; a battle or another screen the player
    /// is in the middle of stays.
    fn go_to_github(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.pet_page.is_none() {
            loaded.settings = None;
            if loaded.confirm.is_none() && loaded.battle.is_none() {
                (loaded.in_card, loaded.in_badges) = (false, false);
            }
            if !at_home(loaded) {
                self.refresh();
                return;
            }
            self.open_pet_page();
        }
        self.open_github_window();
        self.refresh();
    }

    /// The Pet page's GitHub window; a pinned pet starts walking from the middle.
    fn open_github_window(&mut self) {
        let now = self.clock.elapsed().as_secs_f64();
        if let Some(stage) = self.loaded.as_mut().and_then(|l| l.pet_page.as_mut()) {
            stage.page.open_github(super::github::view());
            if stage.display.pinned {
                stage.page.restart_walk(now);
            }
        }
    }

    /// Opens the clicked request's screen unless a trade or battle screen is already up.
    fn go_to_request(&mut self) {
        if std::mem::take(&mut self.github_request) {
            self.go_to_github();
        }
        if let Some(badge) = self.badge_request.take()
            && let Some(loaded) = &mut self.loaded
        {
            // Settings and the card give way; a battle, a trade or a scene stays up.
            loaded.in_card = false;
            loaded.settings = None;
            if loaded.confirm.is_none() && at_home(loaded) {
                self.open_badges();
                if let Some(loaded) = &mut self.loaded {
                    loaded.badges.select(badge);
                }
            }
            self.refresh();
        }
        let Some(battle) = self.request.take() else {
            return;
        };
        if self
            .loaded
            .as_ref()
            .is_none_or(|l| l.trade.is_some() || l.link_battle.is_some())
        {
            return;
        }
        if battle {
            self.open_link_battle();
        } else {
            self.open_trade();
        }
        self.refresh();
    }

    /// `savePanel`: the user moved the panel or gave it a size, and it opens that way again.
    fn remember_frame(&mut self) {
        let mut frame = RECT::default();
        // SAFETY: plain query about our own window.
        if unsafe { GetWindowRect(self.window, &mut frame) } != 0 {
            self.top_left = Some(POINT {
                x: frame.left,
                y: frame.top,
            });
        }
        super::save_panel_size(self.zoom, self.dragged);
    }

    /// `PixelPanelPlacement.frame`, or where the user left the panel, pulled inside the screen: 12 points right of the pet (left when it does not fit), centred on it
    /// vertically, inside the pet's work area less 8 points.
    fn show(&mut self) {
        let k = self.k();
        let (w, h) = shell::size(self.dual());
        let (w, h) = ((w * k).round() as i32, (h * k).round() as i32);
        let scale = f64::from(window_dpi(self.window).max(96)) / 96.0;
        let (gap, inset) = ((12.0 * scale) as i32, (8.0 * scale) as i32);
        let near = self.top_left.map_or(self.anchor, |at| RECT {
            left: at.x,
            top: at.y,
            right: at.x + w,
            bottom: at.y + h,
        });
        let mut monitor = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        // SAFETY: plain queries.
        unsafe {
            GetMonitorInfoW(
                MonitorFromRect(&near, MONITOR_DEFAULTTONEAREST),
                &mut monitor,
            )
        };
        let area = monitor.rcWork;
        let (left, right) = (area.left + inset, area.right - inset);
        let (top, bottom) = (area.top + inset, area.bottom - inset);
        let beside = self.anchor.right + gap;
        let x = if beside + w <= right {
            beside
        } else {
            self.anchor.left - gap - w
        };
        let middle = (self.anchor.top + self.anchor.bottom) / 2;
        let at = match self.top_left {
            Some(at) => POINT {
                x: at.x.min(area.right - w).max(area.left),
                y: at.y.min(area.bottom - h).max(area.top),
            },
            None => POINT {
                x: x.min(right - w).max(left),
                y: (middle - h / 2).min(bottom - h).max(top),
            },
        };
        self.draw(Some(at));
        // SAFETY: shows our own window and brings it forward for the keyboard.
        unsafe {
            ShowWindow(self.window, SW_SHOW);
            SetForegroundWindow(self.window);
        }
    }

    /// The close button, Esc on the main menu or another click on the pet. The files go with it.
    fn close(&mut self) {
        // A hidden panel keeps the trade; only leaving its screen ends it.
        if self.loaded.as_ref().is_some_and(|l| l.trade.is_some()) {
            super::trade::set_hidden(true);
        }
        if self
            .loaded
            .as_ref()
            .is_some_and(|l| l.link_battle.is_some())
        {
            super::link_battle::set_hidden(true);
        }
        self.bounce(false);
        // SAFETY: killing a timer that is not set is harmless.
        unsafe { KillTimer(self.window, TIMER_FLIP) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_RISE) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_FIELD) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_BATTLE) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_MOTION) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_TRANSITION) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_NICKNAME) };
        // SAFETY: as above. An unfinished evolution decides nothing and plays again next time (`postponeEvolution`).
        unsafe { KillTimer(self.window, TIMER_EVOLUTION) };
        // SAFETY: as above. A closed hatch scene leaves the baby hatched with its name question waiting.
        unsafe { KillTimer(self.window, TIMER_HATCH) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_LOUNGE) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_PC) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_PULSE) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_AWARD) };
        // SAFETY: as above. The sequence carries on from where the clock is when the panel shows again.
        unsafe { KillTimer(self.window, TIMER_TRADE_SEQUENCE) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_RED_REWARD) };
        // SAFETY: as above.
        unsafe { KillTimer(self.window, TIMER_PET_PAGE) };
        self.red_session.panel_closed();
        self.pulse = (None, 0);
        self.lounge_clock = None;
        self.open = false;
        self.loaded = None;
        self.art = fight::Art::default();
        self.chrome = None;
        self.help = None;
        self.hovered = shell::Button::None;
        self.pressed = shell::Button::None;
        // SAFETY: hides our own window.
        unsafe { ShowWindow(self.window, SW_HIDE) };
    }

    fn draw(&mut self, at: Option<POINT>) {
        let k = self.k();
        self.prepare_pet_page(k);
        let dual = self.dual();
        let key = (k, dual, self.hovered, self.pressed);
        if self.chrome.as_ref().is_none_or(|c| c.key != key)
            && let Some(loaded) = &self.loaded
        {
            let (w, h) = shell::size(dual);
            let mut canvas = Canvas::new((w * k).round() as u32, (h * k).round() as u32, 0);
            shell::draw(
                &mut canvas,
                &loaded.fonts,
                &self.language.s("방향키 이동 · Enter 선택"),
                dual,
                self.hovered,
                self.pressed,
                k,
            );
            self.chrome = Some(Chrome {
                key,
                canvas,
                mask: shell::content_mask(dual, k),
            });
        }
        let (Some(loaded), Some(chrome)) = (&self.loaded, &self.chrome) else {
            return;
        };
        let mut canvas = Canvas {
            width: chrome.canvas.width,
            height: chrome.canvas.height,
            pixels: chrome.canvas.pixels.clone(),
        };
        let mut content = Canvas::new(
            (512.0 * k).round() as u32,
            (shell::canvas_height(dual) * k).round() as u32,
            0,
        );
        if let Some(scene) = &loaded.hatch {
            let frame = loaded.field_frame.as_deref();
            scene.draw(&mut content, &loaded.fonts, self.language, frame, k);
        } else if let Some(watch) = loaded.egg_memo.as_ref().filter(|_| loaded.in_party) {
            summary::draw_egg(
                &mut content,
                &loaded.fonts,
                &loaded.assets,
                self.language,
                watch,
                k,
            );
        } else if let Some(view) = &loaded.battle {
            let bag = |c: &mut Canvas| {
                loaded
                    .bag
                    .draw(c, &loaded.fonts, self.language, &self.pockets, k)
            };
            let party_screen = |c: &mut Canvas| {
                fight::draw_party(
                    view,
                    c,
                    &loaded.party,
                    &loaded.fonts,
                    self.language,
                    &self.art,
                    k,
                )
            };
            let recovery = |c: &mut Canvas| loaded.party.draw(c, &loaded.fonts, self.language, k);
            let shown = loaded.shown.and_then(|i| Some((i, loaded.details.get(i)?)));
            let summary = |c: &mut Canvas| {
                if let Some((i, data)) = shown {
                    let icons = loaded.party.icons();
                    loaded
                        .summary
                        .draw(c, &loaded.fonts, self.language, data, icons, i, k)
                }
            };
            let lower: Option<&dyn Fn(&mut Canvas)> = if shown.is_some() {
                Some(&summary)
            } else if loaded.recovery.is_some() {
                Some(&recovery)
            } else if view.party.is_some() && !view.playing() {
                Some(&party_screen)
            } else if loaded.in_bag {
                Some(&bag)
            } else {
                None
            };
            match &view.learn {
                Some((i, panel)) if panel.replacing() => {
                    let info = self.learn_info(loaded, *i);
                    let sprite = loaded
                        .details
                        .get(*i)
                        .and_then(|d| loaded.summary.image(&d.front_file()).cloned());
                    panel.draw_info(
                        &mut content,
                        &loaded.fonts,
                        self.language,
                        &info,
                        sprite.as_deref(),
                        k,
                    );
                    let mut screen = Canvas::new(content.width, (384.0 * k).round() as u32, 0);
                    panel.draw(&mut screen, &loaded.fonts, self.language, k);
                    let top = (384.0 * k).round() as usize * content.width as usize;
                    let end = (top + screen.pixels.len()).min(content.pixels.len());
                    content.pixels[top..end].copy_from_slice(&screen.pixels[..end - top]);
                }
                learn => {
                    view.draw(
                        &mut content,
                        &loaded.fonts,
                        self.language,
                        &self.art,
                        lower,
                        k,
                    );
                    if let Some((_, panel)) = learn {
                        panel.draw(&mut content, &loaded.fonts, self.language, k);
                    }
                }
            }
        } else if let Some(flow) = &loaded.nickname {
            let now = self.clock.elapsed().as_secs_f64();
            flow.draw(&mut content, &loaded.fonts, self.language, now, k);
        } else if loaded.stone.is_some() {
            loaded
                .party
                .draw(&mut content, &loaded.fonts, self.language, k);
        } else if let Some(screen) = &loaded.machine {
            match &loaded.learn {
                Some((_, panel)) if screen.phase == machine::Phase::Learning => {
                    panel.draw(&mut content, &loaded.fonts, self.language, k)
                }
                _ => loaded
                    .party
                    .draw(&mut content, &loaded.fonts, self.language, k),
            }
        } else if let Some(screen) = &loaded.relearner {
            screen.draw_top(
                &mut content,
                &loaded.fonts,
                &loaded.assets,
                self.language,
                k,
            );
            let mut lower = Canvas::new(content.width, (384.0 * k).round() as u32, 0xFF00_0000);
            match &loaded.learn {
                Some((_, panel)) if screen.phase == relearner::Phase::Learning => {
                    panel.draw(&mut lower, &loaded.fonts, self.language, k)
                }
                _ if screen.on_party() => {
                    loaded
                        .party
                        .draw(&mut lower, &loaded.fonts, self.language, k)
                }
                _ => screen.draw_moves(&mut lower, &loaded.fonts, &loaded.assets, self.language, k),
            }
            let top = (content.width * (384.0 * k).round() as u32) as usize;
            let end = (top + lower.pixels.len()).min(content.pixels.len());
            content.pixels[top..end].copy_from_slice(&lower.pixels[..end - top]);
        } else if let Some(scene) = &loaded.evolution {
            scene.draw(&mut content, &loaded.fonts, self.language, k);
            if let Some(line) = loaded.notice.front() {
                field::continue_window(&mut content, &loaded.fonts, line, true, k);
            } else if let Some((_, panel)) = loaded.learn.as_ref().filter(|_| scene.learning_opened)
            {
                panel.draw(&mut content, &loaded.fonts, self.language, k);
            }
        } else if let Some((award, start)) = &loaded.award {
            let tick = self.award_tick(*start);
            award.draw_upper(&mut content, &loaded.fonts, tick, k);
            let mut lower = Canvas::new(content.width, (384.0 * k).round() as u32, 0xFF00_0000);
            let backdrop = self
                .art
                .images
                .get("HGSSBattlePartyArtwork/command-backdrop.png")
                .cloned()
                .flatten();
            award.draw_lower(
                &mut lower,
                &loaded.fonts,
                backdrop.as_deref(),
                self.language,
                k,
            );
            let top = (content.width * (384.0 * k).round() as u32) as usize;
            let end = (top + lower.pixels.len()).min(content.pixels.len());
            content.pixels[top..end].copy_from_slice(&lower.pixels[..end - top]);
        } else if let Some(view) = &loaded.field {
            self.field(loaded, view)
                .draw(&mut content, &loaded.fonts, self.language, k);
            if let Some((start, night, trainer)) = loaded.transition {
                let tick = (start.elapsed().as_secs_f64() * fight::TICKS) as u32;
                if trainer {
                    let pictures = transition::trainer::files().map(|f| loaded.assets.image(f));
                    let pictures = [0, 1, 2, 3].map(|i| pictures[i].as_deref());
                    transition::trainer::draw(&mut content, pictures, night, tick, k);
                } else {
                    transition::draw(&mut content, night, tick, k);
                }
            }
        } else if loaded.recovery.is_some() || loaded.held.is_some() {
            loaded
                .party
                .draw(&mut content, &loaded.fonts, self.language, k);
        } else if loaded.in_bag {
            loaded
                .bag
                .draw(&mut content, &loaded.fonts, self.language, &self.pockets, k);
        } else if let Some(screen) = &loaded.settings {
            screen.draw(&mut content, &loaded.fonts, self.language, k);
        } else if let Some(stage) = &loaded.pet_page {
            stage.page.draw(
                &mut content,
                &loaded.fonts,
                self.language,
                &stage.display,
                loaded.menu.pet_icon.as_deref(),
                stage.figure.as_ref().map(|(_, image)| image),
                stage.pose,
                k,
            );
        } else if let Some(view) = &loaded.pc {
            view.draw_top(&mut content, &loaded.fonts, self.language, k);
            let mut lower = Canvas::new(content.width, (384.0 * k).round() as u32, 0xFF00_0000);
            let now = self.clock.elapsed().as_secs_f64();
            view.draw_bottom(&mut lower, &loaded.fonts, self.language, now, k);
            let top = (content.width * (384.0 * k).round() as u32) as usize;
            let end = (top + lower.pixels.len()).min(content.pixels.len());
            content.pixels[top..end].copy_from_slice(&lower.pixels[..end - top]);
        } else if let (Some((sequence, start)), Some((screen, _))) =
            (&loaded.trade_sequence, &loaded.trade)
        {
            let frame = ((self.clock.elapsed().as_secs_f64() - start) * 60.0) as i32;
            sequence.draw(
                &mut content,
                &loaded.fonts,
                screen.assets(),
                frame,
                self.language,
                k,
            );
        } else if let Some(screen) = &loaded.link_battle {
            if let Some(snap) = super::link_battle::snapshot() {
                if screen.choosing_entries(&snap) {
                    loaded
                        .party
                        .draw(&mut content, &loaded.fonts, self.language, k);
                } else {
                    screen.draw(&mut content, &loaded.fonts, &snap, self.language, k);
                }
            }
        } else if let Some((screen, _)) = &loaded.trade {
            if let Some(snap) = super::trade::snapshot() {
                screen.draw(&mut content, &loaded.fonts, &snap, self.language, k);
            }
        } else if let Some(menu) = &loaded.communication {
            menu.draw(&mut content, &loaded.fonts, self.language, k);
        } else if let Some(shop) = &loaded.shop {
            shop.draw(&mut content, &loaded.fonts, self.language, k);
        } else if let Some(view) = &loaded.lounge {
            view.draw(
                &mut content,
                &loaded.fonts,
                loaded.field_frame.as_deref(),
                k,
            );
        } else if let Some(screen) = loaded.red_reward.as_ref().filter(|_| at_home(loaded)) {
            let now = self.clock.elapsed().as_secs_f64();
            screen.borrow_mut().draw(
                &mut content,
                &loaded.fonts,
                &loaded.assets,
                self.language,
                now,
                k,
            );
        } else if loaded.in_badges {
            let prompt = self.language.s("배지를 모아 보세요.");
            loaded
                .badges
                .draw(&mut content, &loaded.fonts, self.language, &prompt, k);
        } else if loaded.in_card
            && let Some(data) = &self.card_data
        {
            let squeeze = loaded.flip.map_or(1.0, |(start, _)| {
                trainer_card::flip_at(start.elapsed().as_secs_f64()).0
            });
            loaded
                .card
                .draw(&mut content, &loaded.fonts, self.language, data, squeeze, k);
        } else if let Some(i) = loaded.shown.filter(|_| loaded.in_party)
            && let Some(data) = loaded.details.get(i)
        {
            let icons = loaded.party.icons();
            loaded.summary.draw(
                &mut content,
                &loaded.fonts,
                self.language,
                data,
                icons,
                i,
                k,
            );
        } else if loaded.in_party {
            let replacing = loaded.learn.as_ref().is_some_and(|(_, l)| l.replacing());
            if !replacing {
                loaded
                    .party
                    .draw(&mut content, &loaded.fonts, self.language, k);
            }
            if let Some(line) = loaded.notice.front() {
                field::continue_window(&mut content, &loaded.fonts, line, true, k);
            } else if let Some((_, panel)) = &loaded.learn {
                panel.draw(&mut content, &loaded.fonts, self.language, k);
            }
        } else {
            loaded.menu.draw(
                &mut content,
                &loaded.fonts,
                self.language,
                self.trainer.as_deref(),
                k,
            );
        }
        if let Some((question, _)) = &loaded.confirm {
            let frame = loaded.field_frame.as_deref();
            let lower = (384.0 * k).round() as usize;
            if content.height as usize > lower + 1 {
                // The lower screen of the battle.
                let mut screen = Canvas::new(content.width, lower as u32, 0);
                let top = lower * content.width as usize;
                let end = (top + screen.pixels.len()).min(content.pixels.len());
                screen.pixels[..end - top].copy_from_slice(&content.pixels[top..end]);
                question.draw(&mut screen, &loaded.fonts, frame, k);
                content.pixels[top..end].copy_from_slice(&screen.pixels[..end - top]);
            } else {
                question.draw(&mut content, &loaded.fonts, frame, k);
            }
        }
        if self.help.is_some() {
            let back =
                keyboard_help::draw(&mut content, &loaded.fonts, self.language, false, true, k);
            self.help = Some(back);
        }
        shell::place_content(&mut canvas, &content, &chrome.mask, k);
        present_layered(self.window, &canvas, at);
    }

    fn refresh(&mut self) {
        if let Some(loaded) = &mut self.loaded {
            if let Some(event) = loaded.battle.as_mut().and_then(|v| v.mismatch.take()) {
                super::record(event);
            }
            let learning = loaded.learning.iter().map(|l| l.pending.len()).sum();
            let trainer = self.gauge.trainer.map(|c| c.name(self.language));
            loaded.menu.attention = pokeailday::ui::main_menu::attention(
                self.gauge.pending,
                self.gauge.fighting,
                trainer.as_deref(),
                learning,
                self.language,
            );
            // The 펫 entry shows the lead's party icon and 새로 until its page first opens.
            let lead = loaded.party.members.first();
            loaded.menu.pet_icon = lead.and_then(|m| loaded.assets.image(&m.icon_file()));
            loaded.menu.pet_new = lead.is_some()
                && super::pet_page_state().is_some_and(|(display, _)| !display.pet_page_seen);
            if let Some((bosses, icon)) = super::badge_entry() {
                loaded.menu.bosses = bosses;
                loaded.menu.badge_icon = loaded.assets.image(&icon);
            }
        }
        self.offer_learning();
        self.evolution_learning();
        self.offer_evolution();
        self.offer_hatch();
        if let Some(loaded) = &mut self.loaded
            && let Some((flow, targets, _)) = &loaded.recovery
        {
            flow.overlay(&mut loaded.party, targets, self.language);
        }
        if let Some(loaded) = &mut self.loaded
            && let Some(screen) = &loaded.relearner
            && screen.on_party()
        {
            screen.overlay(&mut loaded.party, self.language);
        }
        if let Some(loaded) = &mut self.loaded
            && let Some(screen) = &loaded.machine
        {
            screen.overlay(&mut loaded.party, self.language);
        }
        if let Some(loaded) = &mut self.loaded
            && let Some(screen) = &loaded.stone
        {
            screen.overlay(&mut loaded.party, self.language);
        }
        if let Some(loaded) = &mut self.loaded
            && let Some(flow) = &loaded.held
        {
            flow.overlay(&mut loaded.party, self.language);
        }
        self.pulse();
        if self.loaded.is_some() {
            self.draw(None);
        }
    }

    /// Runs `TIMER_PULSE` only while the battle party shows something that moves.
    fn pulse(&mut self) {
        let want = self
            .loaded
            .as_ref()
            .filter(|_| animations_on())
            .and_then(|l| {
                let screen = l.battle.as_ref()?.party.as_ref()?;
                if screen.select.is_some() {
                    return Some(100);
                }
                let member = l
                    .party
                    .members
                    .get(screen.picker.selected)
                    .filter(|m| m.hp > 0)?;
                let ratio = f64::from(member.hp) / f64::from(member.max_hp.max(1));
                Some(if ratio <= 0.2 {
                    400
                } else if ratio <= 0.5 {
                    300
                } else {
                    200
                })
            });
        if want == self.pulse.0 {
            return;
        }
        match want {
            // SAFETY: (re)arms a timer on our own window; `close` and this function kill it.
            Some(ms) => unsafe {
                SetCoalescableTimer(self.window, TIMER_PULSE, ms, None, 0);
            },
            // SAFETY: killing a timer that is not set is harmless.
            None => unsafe {
                KillTimer(self.window, TIMER_PULSE);
            },
        }
        self.pulse = (want, 0);
        if let Some(loaded) = &mut self.loaded {
            loaded.party.bounce_up = true;
            if let Some((_, select)) = loaded
                .battle
                .as_mut()
                .and_then(|b| b.party.as_mut())
                .and_then(|s| s.select.as_mut())
            {
                select.step = 0.0;
            }
        }
    }

    fn key_down(&mut self, vk: u32) {
        self.skip_char = false;
        // Ctrl+C stops the evolution, as ⌘C does on macOS.
        if vk == 0x43
            && modifiers().ctrl
            && let Some(scene) = self.loaded.as_mut().and_then(|l| l.evolution.as_mut())
        {
            scene.cancel(self.clock.elapsed().as_secs_f64());
            self.evolution_timer();
            self.refresh();
            return;
        }
        if self.help.is_none()
            && self.loaded.as_ref().is_some_and(|l| l.nickname.is_none())
            && let Some(view) = self
                .loaded
                .as_mut()
                .and_then(|l| l.pc.as_mut())
                .filter(|v| v.is_renaming())
        {
            if vk == VK_HANGUL {
                self.korean = !self.korean;
                return;
            }
            let mods = modifiers();
            match naming::Input::decode(vk, mods.shift, mods.ctrl || mods.alt, self.korean) {
                Some(naming::Input::Character(c)) => {
                    self.skip_char = true;
                    view.type_text(Some(c));
                    self.refresh();
                    return;
                }
                Some(naming::Input::Delete) => {
                    self.skip_char = true;
                    view.type_text(None);
                    self.refresh();
                    return;
                }
                _ => {}
            }
        }
        if self.help.is_none()
            && let Some(flow) = self.loaded.as_mut().and_then(|l| l.nickname.as_mut())
        {
            let now = self.clock.elapsed().as_secs_f64();
            if vk == VK_HANGUL {
                self.korean = !self.korean;
                if let Some(naming) = flow.naming() {
                    naming.input_source_changed(self.korean, now);
                }
                self.refresh();
                return;
            }
            if let Some(naming) = flow.naming()
                && AppShortcut::decode(vk, modifiers()).is_none()
                && Key::decode(vk, modifiers()) != Some(Key::Help)
            {
                let mods = modifiers();
                if let Some(input) =
                    naming::Input::decode(vk, mods.shift, mods.ctrl || mods.alt, self.korean)
                {
                    self.skip_char = true;
                    let outcome = naming.input(input, now);
                    let outcome = flow.settle(outcome, self.korean, now);
                    self.nickname_outcome(outcome);
                }
                self.refresh();
                return;
            }
        }
        match AppShortcut::decode(vk, modifiers()) {
            Some(AppShortcut::Zoom(steps)) => return self.zoom_by(steps),
            Some(AppShortcut::Quit) => {
                // SAFETY: posts to the pet window, which runs the same path as its right-click menu.
                unsafe { PostMessageW(self.owner, super::WM_APP_SHORTCUT, 0, 0) };
                return;
            }
            None => {}
        }
        let Some(key) = Key::decode(vk, modifiers()) else {
            return;
        };
        if self.help.is_some() {
            if matches!(key, Key::Confirm | Key::Cancel | Key::Back | Key::Help) {
                self.help = None;
            }
        } else if key == Key::Help {
            self.help = Some(Rect::new(0.0, 0.0, 0.0, 0.0));
        } else if let Some(loaded) = &mut self.loaded {
            if let Some((question, ask)) = &mut loaded.confirm {
                let (answer, ask) = (question.key(key), ask.clone());
                self.confirm_answer(answer, ask);
            } else if loaded.hatch.is_some() {
                self.hatch_input(Some(key), None);
            } else if loaded.egg_memo.is_some() {
                if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                    loaded.egg_memo = None;
                }
            } else if let Some(screen) = loaded.red_reward.as_ref().filter(|_| at_home(loaded)) {
                let now = self.clock.elapsed().as_secs_f64();
                let outcome = screen.borrow_mut().key(key, now);
                self.red_reward_outcome(outcome);
            } else if let Some(flow) = &mut loaded.nickname {
                let now = self.clock.elapsed().as_secs_f64();
                let outcome = flow.key(key, self.korean, now);
                self.nickname_outcome(outcome);
            } else if loaded.stone.is_some() {
                self.stone_input(Some(key), None);
            } else if loaded.machine.is_some() {
                self.machine_input(Some(key), None);
            } else if loaded.relearner.is_some() {
                self.relearner_key(key);
            } else if let Some((index, opened)) = loaded
                .evolution
                .as_ref()
                .map(|s| (s.index, s.learning_opened))
            {
                if !opened {
                    if key == Key::Confirm {
                        let now = self.clock.elapsed().as_secs_f64();
                        let learning = next_learning(loaded, index).is_some();
                        let event = loaded
                            .evolution
                            .as_mut()
                            .and_then(|s| s.confirm(learning, now));
                        self.evolution_event(event);
                    }
                } else if !loaded.notice.is_empty() {
                    if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                        loaded.notice.pop_front();
                    }
                } else if let Some((_, panel)) = &mut loaded.learn {
                    let action = panel.key(key);
                    self.learn_action(action);
                }
            } else if loaded.recovery.is_none()
                && loaded.shown.is_none()
                && let Some(view) = &mut loaded.battle
            {
                if loaded.in_bag && !view.playing() {
                    let action = loaded.bag.key(key, &self.pockets, self.language);
                    self.battle_bag(action);
                } else {
                    let action = view.key(key);
                    self.battle_action(action);
                }
            } else if let Some((award, _)) = &mut loaded.award {
                let action = award.key(key);
                self.award_action(action);
            } else if loaded.field.is_some() && loaded.transition.is_some() {
                // Keys and clicks wait while the transition covers the meadow.
            } else if let Some(view) = &mut loaded.field {
                let count = loaded.party.members.len();
                let outcome = field_key(view, key, count, self.gauge.pending);
                self.field_outcome(outcome);
            } else if let Some(screen) = &mut loaded.settings {
                let action = screen.key(key, &loaded.fonts, self.language);
                self.settings_action(action);
            } else if let Some(stage) = &mut loaded.pet_page {
                let action = stage.page.key(key, &stage.display);
                self.pet_page_action(action);
            } else if let Some(view) = &mut loaded.pc {
                let now = self.clock.elapsed().as_secs_f64();
                let action = view.key(key, now, animations_on(), self.language);
                self.pc_action(action);
            } else if let Some(screen) = &mut loaded.link_battle {
                let action = super::link_battle::snapshot()
                    .and_then(|snap| screen.key(key, &snap, self.language));
                self.link_battle_action(action);
            } else if let Some((screen, _)) = &mut loaded.trade {
                let action = super::trade::snapshot().and_then(|snap| screen.key(key, &snap));
                self.trade_action(action);
            } else if let Some(menu) = &mut loaded.communication {
                let choice = menu.key(key);
                self.communication_choice(choice);
            } else if let Some(shop) = &mut loaded.shop {
                let action = shop.key(key);
                self.shop_action(action);
            } else if let Some(view) = &mut loaded.lounge {
                let action = view.key(key, running_held());
                self.lounge_action(action);
            } else if let Some(flow) = &mut loaded.held {
                let names = held_names(&self.pokemon, &loaded.party, self.language);
                let action = flow.key(key, &mut loaded.party, &names, self.language);
                self.held_action(action);
            } else if let Some((flow, targets, _)) = &mut loaded.recovery {
                let action = flow.key(key, &mut loaded.party, targets);
                self.recovery_action(action);
            } else if loaded.in_bag {
                let action = loaded.bag.key(key, &self.pockets, self.language);
                self.bag_action(action);
            } else if loaded.in_badges {
                let action = loaded.badges.key(key);
                self.badges_action(action);
            } else if loaded.in_card {
                let action = loaded.card.key(key);
                self.card_action(action);
            } else if !loaded.notice.is_empty() {
                if matches!(key, Key::Confirm | Key::Cancel | Key::Back) {
                    loaded.notice.pop_front();
                }
            } else if let Some((_, panel)) = &mut loaded.learn {
                let action = panel.key(key);
                self.learn_action(action);
            } else if let Some(i) = loaded.shown {
                let count = loaded.details.len();
                let action = loaded
                    .details
                    .get(i)
                    .and_then(|data| loaded.summary.key(key, data, count, i));
                self.summary_action(action);
            } else if loaded.in_party {
                let action = loaded.party.key(key);
                self.party_action(action);
            } else if matches!(key, Key::Cancel | Key::Back) {
                self.close();
                return;
            } else if let Some(destination) = loaded.menu.key(key) {
                self.open_destination(destination);
            }
        }
        self.refresh();
    }

    /// `startBattle`, or the battle the save already holds: both screens, the start pages, then the commands.
    fn start_battle(&mut self) {
        self.begin_battle(&pokeailday::adventure::Command::Start);
    }

    /// Opens the battle screens on what `command` started (the wild start or a gym challenge).
    fn begin_battle(&mut self, command: &pokeailday::adventure::Command) {
        self.badges_at_start = super::badge_count();
        let Some(outcome) = super::battle_command(command) else {
            return;
        };
        let Some((player, opponent)) = outcome.battle.clone() else {
            return;
        };
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        loaded.field = None;
        // SAFETY: our own timer.
        unsafe { KillTimer(self.window, TIMER_FIELD) };
        let mut view = fight::View::new(player, opponent, self.language);
        view.gym = super::gym_battle();
        let trainer = super::gauge_trainer();
        view.trainer = trainer.map(|c| c.name(self.language));
        // The named opponent; `HGSSGymCutInOverlay` plays over the first pages for those with a mugshot.
        view.named = super::gym_id().and_then(|id| gym_cut_in::named(&id, self.language));
        view.cut_in = view
            .named
            .as_ref()
            .and_then(|n| gym_cut_in::leader(n.0))
            .map(|leader| (leader, std::time::Instant::now(), !animations_on()));
        view.update(&outcome);
        let art = view
            .named
            .as_ref()
            .map(|n| n.0)
            .or_else(|| trainer.and_then(|c| c.art_id()));
        let gym = art.map(|id| {
            use pokeailday::ui::entrance::{Ball, balls};
            // `HGSSPartyGauge.balls`: theirs all healthy at the start, ours by HP and status.
            let theirs = balls(std::iter::repeat_n(Ball::Healthy, super::gym_opponents()));
            let ours = balls(view.roster.iter().map(|(_, side)| match side {
                s if s.hp == 0 => Ball::Fainted,
                s if s.status.is_some() => Ball::Statused,
                _ => Ball::Healthy,
            }));
            (id, theirs, ours)
        });
        view.begin_entrance(!animations_on(), super::trainer_female(), gym);
        view.play(outcome.pages, fight::After::Command);
        loaded.battle = Some(view);
        self.gauge.pending = false;
        self.gauge.fighting = true;
        self.after_battle_change();
        self.show();
    }

    /// A key, click or beat asked for something.
    fn battle_action(&mut self, action: Option<fight::Action>) {
        let grown = self
            .loaded
            .as_mut()
            .and_then(|l| l.battle.as_mut())
            .and_then(|v| v.grown.take());
        if let Some(id) = grown {
            use pokeailday::analytics::display::{Display, Surface};
            super::record_display(Display::Pokemon(vec![id], Surface::Battle));
        }
        let link = self
            .loaded
            .as_ref()
            .and_then(|l| l.battle.as_ref())
            .is_some_and(|v| v.link);
        if link && let Some(a @ (fight::Action::Command(_) | fight::Action::Bag)) = &action {
            return self.link_command(a.clone());
        }
        let gym = self
            .loaded
            .as_ref()
            .and_then(|l| l.battle.as_ref())
            .is_some_and(|v| v.gym);
        if gym && action == Some(fight::Action::Command(pokeailday::adventure::Command::Run)) {
            let language = self.language;
            let lines = [
                language.s("관장전을 포기하시겠습니까?"),
                language.s("배지는 지급되지 않습니다."),
            ];
            if let Some(loaded) = &mut self.loaded {
                let question =
                    Confirmation::new(&lines, language.s("포기한다"), language.s("계속 싸운다"));
                loaded.confirm = Some((question, Ask::Forfeit));
            }
            return;
        }
        match action {
            None => self.after_battle_change(),
            Some(fight::Action::Command(command)) => {
                let Some(outcome) = super::battle_command(&command) else {
                    return;
                };
                let Some(view) = self.loaded.as_mut().and_then(|l| l.battle.as_mut()) else {
                    return;
                };
                let after = match outcome.battle {
                    Some(_) => fight::After::Command,
                    None => {
                        // The ending line, unless the last page already said it.
                        let said = outcome
                            .pages
                            .last()
                            .is_some_and(|p| p.message == outcome.message);
                        let line = if said {
                            String::new()
                        } else {
                            outcome.message.clone()
                        };
                        // `HGSSGymLeaderOverlay`'s result over the ending line.
                        // Kanto leaders only, as macOS shows it after a gym battle.
                        if let Some(gym) = view.named.as_ref().and_then(|n| {
                            pokeailday::ui::badges::IDS.iter().position(|id| *id == n.0)
                        }) {
                            let won = super::badge_count().0 > gym;
                            let leader = view
                                .named
                                .as_ref()
                                .map_or_else(String::new, |n| n.1.clone());
                            view.result = Some((gym, leader, won));
                        }
                        fight::After::Leave(line, command == pokeailday::adventure::Command::Run)
                    }
                };
                view.update(&outcome);
                if let Some((player, opponent)) = outcome.battle.clone() {
                    (view.player, view.opponent) = (player, opponent);
                }
                let offers = outcome.pages.iter().any(|p| p.learning.is_some());
                let first = view.play(outcome.pages, after);
                if offers {
                    self.pokemon = outcome.members.clone();
                    if let Some(loaded) = &mut self.loaded {
                        loaded.learning = learning_rows(&self.pokemon, self.language);
                    }
                }
                if let Some(loaded) = &mut self.loaded
                    && let Some(view) = &loaded.battle
                {
                    for (member, (_, side)) in loaded.party.members.iter_mut().zip(&view.roster) {
                        (member.level, member.hp, member.max_hp) =
                            (side.level, side.hp, side.max_hp);
                    }
                    // The recovery screen reads these: current HP, status and PP.
                    for ((pokemon, data), (_, side)) in self
                        .pokemon
                        .iter_mut()
                        .zip(&mut loaded.details)
                        .zip(&view.roster)
                    {
                        (pokemon.hp, data.hp) = (side.hp, side.hp);
                        pokemon.status.clone_from(&side.status);
                        for ((m, row), slot) in pokemon
                            .moves
                            .iter_mut()
                            .zip(&mut data.moves)
                            .zip(&side.moves)
                        {
                            let pp = slot.pp.min(255) as u8;
                            (m.pp, row.pp) = (pp, pp);
                        }
                    }
                }
                self.pockets = bag::pockets(
                    &outcome.inventory,
                    &pokeailday::items::catalog(),
                    self.language,
                );
                self.after_battle_change();
                if first.is_some() {
                    self.battle_action(first);
                }
            }
            // A page offers a move: four known moves open `MoveLearningPanel`; fewer learn it at once
            // (`MoveLearningPanel.onAppear` in battle).
            Some(fight::Action::Offer(id, move_id)) => {
                super::record_display(pokeailday::analytics::display::Display::MoveLearning(
                    id.clone(),
                    move_id,
                    pokeailday::analytics::display::Surface::Battle,
                ));
                let Some(loaded) = &mut self.loaded else {
                    return;
                };
                let Some(view) = &mut loaded.battle else {
                    return;
                };
                let Some(i) = view.roster.iter().position(|(r, _)| *r == id) else {
                    return;
                };
                let Some(learning) = loaded.learning.get(i) else {
                    return;
                };
                let Some(first) = learning
                    .pending
                    .first()
                    .filter(|r| r.id == move_id)
                    .cloned()
                else {
                    return;
                };
                if learning.known.len() < 4 {
                    let slot = learning.known.len() as i32;
                    self.battle_learned(i, first, slot);
                } else {
                    let name = loaded
                        .details
                        .get(i)
                        .map(|d| d.name.clone())
                        .unwrap_or_default();
                    let known = learning.known.clone();
                    let art = loaded.learn_art.clone();
                    view.learn = Some((i, Learn::new(art, name, known, first, true)));
                }
                self.after_battle_change();
            }
            Some(fight::Action::Learned(learn::Action::Learn(slot))) => {
                let Some((i, panel)) = self
                    .loaded
                    .as_mut()
                    .and_then(|l| l.battle.as_mut())
                    .and_then(|v| v.learn.take())
                else {
                    return;
                };
                self.battle_learned(i, panel.learning, slot);
                self.after_battle_change();
            }
            Some(fight::Action::Learned(learn::Action::Later)) => {}
            // `HGSSBattleSelectPokemonPanel`: the summary on the lower screen; 돌아가기 returns to the select screen.
            Some(fight::Action::Summary(slot, moves)) => {
                if let Some(loaded) = &mut self.loaded {
                    let active = loaded
                        .battle
                        .as_ref()
                        .and_then(|v| v.roster.get(slot).map(|(id, _)| *id == v.active));
                    loaded.shown = Some(slot);
                    loaded.summary.page = if moves {
                        summary::Page::Moves
                    } else {
                        summary::Page::Stats
                    };
                    loaded.summary.move_cursor = 0;
                    loaded.summary.inspected = None;
                    loaded.summary.inspected = None;
                    loaded.summary.footer = None;
                    loaded.summary.is_active = active.unwrap_or(false);
                    loaded.summary.can_choose_active = false;
                }
            }
            Some(fight::Action::Bag) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.bag.reset();
                    loaded.bag.in_battle = true;
                    loaded.in_bag = true;
                }
            }
            Some(fight::Action::Leave(to_menu)) => {
                super::record_display(pokeailday::analytics::display::Display::BattleResult);
                // A first win over this leader: the badge screen comes before the field (`awardedBadge`).
                use pokeailday::ui::badge_award::{Badge, BadgeAward};
                let leader = self
                    .loaded
                    .as_ref()
                    .and_then(|l| l.battle.as_ref())
                    .and_then(|v| v.named.as_ref())
                    .and_then(|n| Badge::from_raw(n.0));
                let (now, before) = (super::badge_count(), self.badges_at_start);
                let awarded = leader.filter(|_| !link).and_then(|badge| {
                    let (earned, before) = match badge {
                        Badge::Kanto(_) => (now.0, before.0),
                        Badge::Johto(_) => (now.1, before.1),
                    };
                    (earned > before).then_some((badge, earned))
                });
                if link {
                    // The last ending line was read: back to the battle list.
                    super::link_battle::dismiss();
                }
                if let Some(loaded) = &mut self.loaded {
                    loaded.battle = None;
                    loaded.shown = None;
                    loaded.in_bag = false;
                    loaded.bag.in_battle = false;
                    loaded.recovery = None;
                    loaded.party.recovery = None;
                }
                // SAFETY: our own timers.
                unsafe {
                    KillTimer(self.window, TIMER_BATTLE);
                    KillTimer(self.window, TIMER_MOTION);
                }
                self.gauge.fighting = false;
                self.gauge.progress = 0.0;
                if let Some((badge, earned)) = awarded
                    && let Some(loaded) = &mut self.loaded
                {
                    let image = loaded.badges.badge_image(badge.raw());
                    let award = BadgeAward::new(
                        badge,
                        earned,
                        loaded.party.members.len(),
                        image,
                        self.language,
                    );
                    loaded.award = Some((award, self.clock.elapsed().as_secs_f64()));
                    self.award_timer();
                } else if !to_menu {
                    self.open_field();
                } else {
                    self.offer_red_reward();
                }
                self.show();
            }
        }
    }

    /// The award screen's frame: settled at once with animations off (reduce motion).
    fn award_tick(&self, start: f64) -> u32 {
        if !animations_on() {
            return pokeailday::ui::badge_award::SETTLED;
        }
        ((self.clock.elapsed().as_secs_f64() - start) * 60.0) as u32
    }

    /// Arms `TIMER_AWARD` for the next frame that changes, or kills it when the screen is gone.
    fn award_timer(&mut self) {
        use pokeailday::ui::badge_award::moving;
        let Some(start) = self
            .loaded
            .as_ref()
            .and_then(|l| l.award.as_ref())
            .map(|a| a.1)
        else {
            // SAFETY: killing a timer that is not set is harmless.
            unsafe { KillTimer(self.window, TIMER_AWARD) };
            return;
        };
        if !animations_on() {
            return;
        }
        let tick = self.award_tick(start);
        let next = (tick + 1..tick + 121)
            .find(|&t| moving(t) || t == tick + 120)
            .unwrap_or(tick + 1);
        let ms = if moving(tick) {
            16
        } else {
            (next - tick) * 1000 / 60
        };
        // SAFETY: our own window's timer, killed when the screen closes or the panel hides.
        unsafe { SetCoalescableTimer(self.window, TIMER_AWARD, ms.max(16), None, 0) };
    }

    fn award_action(&mut self, action: Option<pokeailday::ui::badge_award::Action>) {
        use pokeailday::ui::badge_award::Action;
        let Some(action) = action else {
            return self.refresh();
        };
        if let Some(loaded) = &mut self.loaded {
            loaded.award = None;
        }
        self.award_timer();
        if action == Action::Gyms {
            self.open_badges();
        }
        self.show();
    }

    /// The bag over the lower screen in battle: a ball is thrown at once (`throwBall`).
    fn battle_bag(&mut self, action: Option<bag::Action>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        match action {
            Some(bag::Action::Close) => {
                loaded.in_bag = false;
                loaded.bag.in_battle = false;
            }
            Some(bag::Action::Use) => {
                let Some(entry) = loaded.bag.selected(&self.pockets) else {
                    return;
                };
                let (id, ball) = (entry.id.clone(), entry.category == "balls");
                loaded.in_bag = false;
                loaded.bag.in_battle = false;
                if ball {
                    self.battle_action(Some(fight::Action::Command(
                        pokeailday::adventure::Command::Capture(id),
                    )));
                } else {
                    self.open_recovery(id);
                }
            }
            _ => {}
        }
    }

    /// After the view changed: read any missing pictures and keep the page timer only while text plays.
    fn after_battle_change(&mut self) {
        let shiny = self
            .loaded
            .as_mut()
            .and_then(|l| l.battle.as_mut())
            .and_then(|v| v.sparkle_request());
        let moves = self
            .loaded
            .as_mut()
            .and_then(|l| l.battle.as_mut())
            .and_then(|v| v.move_request());
        if let Some(keys) = moves {
            fight::fetch_moves(self.window as usize, WM_APP_PANEL_ART, keys);
        }
        let Some(view) = self.loaded.as_ref().and_then(|l| l.battle.as_ref()) else {
            return;
        };
        let missing = view.missing(&self.art);
        let playing = view.playing() && view.learn.is_none();
        let (page_ms, moving) = (view.page_ms(), view.motion_tick().is_some());
        if !missing.is_empty() || shiny.is_some() {
            for name in &missing {
                self.art.images.insert(name.clone(), None);
            }
            fight::fetch(
                self.window as usize,
                WM_APP_PANEL_ART,
                missing,
                self.art.pictures.is_empty(),
                shiny,
            );
        }
        if playing {
            // SAFETY: our own window; killed when the text stops or the panel closes.
            unsafe { SetCoalescableTimer(self.window, TIMER_BATTLE, page_ms, None, 100) };
        } else {
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_BATTLE) };
        }
        // SAFETY: our own window; killed when the motion ends (`motion_frame`), the battle ends or the panel closes.
        unsafe {
            if moving {
                SetCoalescableTimer(self.window, TIMER_MOTION, 33, None, 0);
            } else {
                KillTimer(self.window, TIMER_MOTION);
            }
        }
    }

    fn art_ready(&mut self, fetched: fight::Fetched) {
        if self.loaded.is_none() {
            return;
        }
        for (name, image) in fetched.images {
            self.art.images.insert(name, image.map(Rc::new));
        }
        if let Some(pictures) = fetched.pictures {
            self.art.pictures = pictures;
        }
        if fetched.manifest.is_some() {
            self.art.manifest = fetched.manifest;
        }
        if fetched.entry.is_some() {
            self.art.entry = fetched.entry.map(Rc::new);
        }
        if let Some(moves) = fetched.moves
            && let Some(view) = self.loaded.as_mut().and_then(|l| l.battle.as_mut())
        {
            view.moves_arrived(moves);
        }
        if let Some(view) = self.loaded.as_mut().and_then(|l| l.battle.as_mut()) {
            view.art_arrived(&self.art, fetched.sparkle);
        }
        // The manifest names the leader's cells: read them too, and run the start's animation timer.
        self.after_battle_change();
        self.refresh();
    }

    /// `destination = .battle` with the field theme: the waiting meadow, or the question when a wild Pokémon waits.
    fn open_field(&mut self) {
        if let Some(offer) = super::nickname_offer()
            && let Some(loaded) = &mut self.loaded
        {
            let now = self.clock.elapsed().as_secs_f64();
            let flow = Nickname::new(offer, self.language, !animations_on(), now);
            flow.fetch(self.window as usize, WM_APP_PANEL_NICKNAME);
            loaded.nickname = Some(flow);
            self.nickname_timer();
            return;
        }
        if self.gauge.fighting {
            self.start_battle();
            return;
        }
        if let Some(loaded) = &mut self.loaded {
            loaded.field = Some(FieldView::default());
            // SAFETY: our own window; the timer is killed when the meadow closes.
            unsafe { SetCoalescableTimer(self.window, TIMER_FIELD, FIELD_MS, None, FIELD_MS / 4) };
        }
    }

    /// `MoveRelearnerPanel` from the bag's Heart Scale (사용한다): every member with what it can remember.
    /// `MachineTeachingPanel(item:)`: the party with each member's compatibility.
    fn open_machine(&mut self, item: String) {
        let Some(row) = machine_row(&item, self.language) else {
            return;
        };
        let statuses = super::machine_statuses(row.id);
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let members = statuses
            .into_iter()
            .enumerate()
            .map(|(i, status)| machine::Member {
                name: loaded
                    .details
                    .get(i)
                    .map(|d| d.name.clone())
                    .unwrap_or_default(),
                moves: loaded.learning.get(i).map_or(0, |l| l.known.len()),
                status,
            })
            .collect();
        loaded.machine = Some(Machine::new(item, row.name, members));
        self.show();
    }

    fn machine_input(&mut self, key: Option<Key>, click: Option<(f64, f64)>) {
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(screen) = &mut loaded.machine else {
            return;
        };
        if screen.phase == machine::Phase::Learning {
            if let Some((_, panel)) = &mut loaded.learn {
                let action = match (key, click) {
                    (Some(key), _) => panel.key(key),
                    (_, Some(point)) => panel.click(&loaded.fonts, language, point),
                    _ => None,
                };
                self.machine_learned(action);
            }
            return;
        }
        let action = match (key, click) {
            (Some(key), _) => screen.key(key, language),
            (_, Some(point)) => {
                let slot =
                    (0..loaded.party.members.len()).find(|&s| party::card_rect(s).contains(point));
                let back = party::back_rect(&loaded.fonts, language, Some(334.0)).contains(point);
                screen.click(slot, back, language)
            }
            _ => None,
        };
        match action {
            None => {}
            Some(machine::Action::Close) => {
                loaded.machine = None;
                loaded.party.recovery = None;
                loaded.party.back_selected = false;
            }
            Some(machine::Action::Learn(i)) => {
                let Some(row) = machine_row(&screen.item, language) else {
                    return;
                };
                let name = loaded
                    .details
                    .get(i)
                    .map(|d| d.name.clone())
                    .unwrap_or_default();
                let known = loaded
                    .learning
                    .get(i)
                    .map(|l| l.known.clone())
                    .unwrap_or_default();
                loaded.learn = Some((
                    i,
                    Learn::new(loaded.learn_art.clone(), name, known, row, false),
                ));
            }
            Some(machine::Action::Teach(i, slot)) => self.machine_teach(i, slot),
        }
    }

    fn stone_input(&mut self, key: Option<Key>, click: Option<(f64, f64)>) {
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(screen) = &mut loaded.stone else {
            return;
        };
        let action = match (key, click) {
            (Some(key), _) => screen.key(key, language),
            (_, Some(point)) => {
                let slot =
                    (0..loaded.party.members.len()).find(|&s| party::card_rect(s).contains(point));
                let back = party::back_rect(&loaded.fonts, language, Some(334.0)).contains(point);
                screen.click(slot, back, language)
            }
            _ => None,
        };
        match action {
            None => {}
            Some(machine::StoneAction::Close) => {
                loaded.stone = None;
                loaded.party.recovery = None;
                loaded.party.back_selected = false;
            }
            Some(machine::StoneAction::Evolve(i)) => {
                let item = screen.item.clone();
                loaded.stone = None;
                loaded.party.recovery = None;
                if let Some(target) = super::stone_target(i, &item) {
                    self.start_evolution(i, &target, Some(item));
                    self.evolution_timer();
                }
            }
        }
    }

    fn machine_learned(&mut self, action: Option<learn::Action>) {
        let Some(action) = action else {
            return;
        };
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some((i, _)) = loaded.learn.take() else {
            return;
        };
        match action {
            learn::Action::Learn(slot) if slot >= 0 => self.machine_teach(i, slot as usize),
            _ => {
                if let Some(screen) = &mut loaded.machine {
                    screen.learning_closed();
                }
            }
        }
    }

    /// `learn(_:)`: the save teaches the move; the receipt pages follow, then the bag.
    fn machine_teach(&mut self, i: usize, slot: usize) {
        let language = self.language;
        let Some(item) = self
            .loaded
            .as_ref()
            .and_then(|l| l.machine.as_ref())
            .map(|m| m.item.clone())
        else {
            return;
        };
        let Some((member, inventory)) = super::teach_machine(i, &item, slot) else {
            if let Some(screen) = self.loaded.as_mut().and_then(|l| l.machine.as_mut()) {
                screen.failed(language);
            }
            return;
        };
        if let Some(p) = self.pokemon.get_mut(i) {
            *p = member;
        }
        self.pockets = bag::pockets(&inventory, &pokeailday::items::catalog(), language);
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let before = loaded
            .learning
            .get(i)
            .map(|l| l.known.clone())
            .unwrap_or_default();
        loaded.learning = learning_rows(&self.pokemon, language);
        let known = loaded
            .learning
            .get(i)
            .map(|l| l.known.clone())
            .unwrap_or_default();
        if let Some(data) = loaded.details.get_mut(i) {
            data.moves = known
                .iter()
                .map(|r| summary::MoveRow {
                    id: r.id,
                    kind: r.kind.clone(),
                    name: r.name.clone(),
                    pp: r.pp,
                    max_pp: r.max_pp,
                })
                .collect();
        }
        let names = |rows: &[learn::Row]| rows.iter().map(|r| r.name.clone()).collect::<Vec<_>>();
        let pokemon = loaded
            .details
            .get(i)
            .map(|d| d.name.clone())
            .unwrap_or_default();
        let pages = pokeailday::pokemon::learning_receipt(
            &pokemon,
            &names(&before),
            &names(&known),
            language,
        );
        if let Some(screen) = &mut loaded.machine {
            if let Some(m) = screen.members.get_mut(i) {
                m.moves = known.len();
                m.status = pokeailday::adventure::MachineStatus::AlreadyKnown;
            }
            screen.taught(pages);
        }
    }

    fn open_relearner(&mut self) {
        let catalog = Catalog::load();
        let infos = pokeailday::pokemon::move_infos();
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let members = (0..self.pokemon.len())
            .map(|i| relearner::Member {
                name: loaded
                    .details
                    .get(i)
                    .map(|d| d.name.clone())
                    .unwrap_or_default(),
                level: loaded.details.get(i).map_or(0, |d| d.level),
                known: loaded
                    .learning
                    .get(i)
                    .map(|l| l.known.clone())
                    .unwrap_or_default(),
                relearnable: relearnable_rows(&catalog, &infos, i, language),
            })
            .collect();
        loaded.relearner = Some(Relearner::new(members));
        self.show();
    }

    fn relearner_key(&mut self, key: Key) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(screen) = &mut loaded.relearner else {
            return;
        };
        if screen.phase == relearner::Phase::Learning {
            if let Some((_, panel)) = &mut loaded.learn {
                let action = panel.key(key);
                self.relearner_learned(action);
            }
            return;
        }
        let action = screen.key(key, self.language);
        self.relearner_action(action);
    }

    /// A click on either screen; the upper one only shows.
    fn relearner_click(&mut self, point: (f64, f64)) {
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(screen) = &mut loaded.relearner else {
            return;
        };
        if point.1 < 384.0 {
            return;
        }
        let lower = (point.0, point.1 - 384.0);
        if screen.phase == relearner::Phase::Learning {
            if let Some((_, panel)) = &mut loaded.learn {
                let action = panel.click(&loaded.fonts, language, lower);
                self.relearner_learned(action);
            }
            return;
        }
        let action = if screen.on_party() {
            let slot =
                (0..loaded.party.members.len()).find(|&s| party::card_rect(s).contains(lower));
            let back = party::back_rect(&loaded.fonts, language, Some(334.0)).contains(lower);
            screen.click_party(slot, back, language)
        } else {
            screen.click(lower, language)
        };
        self.relearner_action(action);
    }

    fn relearner_action(&mut self, action: Option<relearner::Action>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        match action {
            None => {}
            Some(relearner::Action::Close) => {
                loaded.relearner = None;
                loaded.party.recovery = None;
                loaded.party.back_selected = false;
                self.show();
            }
            Some(relearner::Action::Learn(i, row)) => {
                let name = loaded
                    .details
                    .get(i)
                    .map(|d| d.name.clone())
                    .unwrap_or_default();
                let known = loaded
                    .learning
                    .get(i)
                    .map(|l| l.known.clone())
                    .unwrap_or_default();
                let mut panel = Learn::new(loaded.learn_art.clone(), name, known, row, false);
                panel.remembering = true;
                loaded.learn = Some((i, panel));
            }
        }
    }

    /// `learn(_:_:)`: giving up or putting off returns to the list; a slot remembers the move for one Heart Scale.
    fn relearner_learned(&mut self, action: Option<learn::Action>) {
        let Some(action) = action else {
            return;
        };
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some((i, panel)) = loaded.learn.take() else {
            return;
        };
        let Some(screen) = &mut loaded.relearner else {
            return;
        };
        let slot = match action {
            learn::Action::Learn(slot) if slot >= 0 => slot as usize,
            _ => return screen.learning_closed(),
        };
        let Some((member, inventory)) = super::relearn(i, panel.learning.id, slot) else {
            return screen.failed(language);
        };
        if let Some(p) = self.pokemon.get_mut(i) {
            *p = member;
        }
        self.pockets = bag::pockets(&inventory, &pokeailday::items::catalog(), language);
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        loaded.learning = learning_rows(&self.pokemon, language);
        let known = loaded
            .learning
            .get(i)
            .map(|l| l.known.clone())
            .unwrap_or_default();
        if let Some(data) = loaded.details.get_mut(i) {
            data.moves = known
                .iter()
                .map(|r| summary::MoveRow {
                    id: r.id,
                    kind: r.kind.clone(),
                    name: r.name.clone(),
                    pp: r.pp,
                    max_pp: r.max_pp,
                })
                .collect();
        }
        let names = |rows: &[learn::Row]| rows.iter().map(|r| r.name.clone()).collect::<Vec<_>>();
        let pages = pokeailday::pokemon::learning_receipt(
            &panel.pokemon,
            &names(&panel.moves),
            &names(&known),
            language,
        );
        let catalog = Catalog::load();
        let infos = pokeailday::pokemon::move_infos();
        let member = relearner::Member {
            name: panel.pokemon.clone(),
            level: loaded.details.get(i).map_or(0, |d| d.level),
            known,
            relearnable: relearnable_rows(&catalog, &infos, i, language),
        };
        if let Some(screen) = &mut loaded.relearner {
            screen.remembered(pages, member, language);
        }
    }

    /// `dueEvolutionID`: over the main menu or the meadow with nothing in front, the first member waiting to
    /// evolve gets its scene.
    /// The Lounge egg keeper: his lines for what he offers now, or the answer to YES (`receiveEgg`).
    fn egg_keeper(&mut self, receive: bool) {
        let received = receive && super::receive_egg();
        let offer = (!receive).then(super::egg_offer).flatten();
        if let Some(view) = self.loaded.as_mut().and_then(|l| l.lounge.as_mut()) {
            match offer {
                Some(offer) => view.egg_dialogue(offer),
                None if receive => view.egg_received(received),
                None => {}
            }
        }
        if received {
            if let Some(loaded) = &mut self.loaded {
                loaded.party.egg = true;
            }
            self.rebuild_party();
        }
    }

    /// `dueHatch` / `startHatch`: a ready egg hatches in the save, then its scene plays over the menu or the
    /// Lounge's field once nothing else is up and no evolution waits.
    fn offer_hatch(&mut self) {
        let Some(loaded) = &self.loaded else {
            return;
        };
        let over_lounge = loaded.lounge.as_ref().is_some_and(|v| !v.talking());
        let free = self.help.is_none()
            && (at_home(loaded) || over_lounge && nothing_over(loaded))
            && !self.pokemon.iter().any(|p| p.pending_evolution.is_some());
        if !free || !super::egg_state().1 {
            return;
        }
        let Some((id, name, dex, shiny)) = super::hatch_egg() else {
            return;
        };
        let shiny = if shiny { "-shiny" } else { "" };
        let sprite = format!("HGSSPokemonEntry/{dex:03}-front-male{shiny}.png");
        fetch_hatch(self.window as usize, sprite.clone());
        if let Some(loaded) = &mut self.loaded {
            loaded.hatch = Some(Hatch::new(id, name, sprite));
            loaded.party.egg = false;
        }
        // The baby is in the party now; its card and summary are read while the scene plays.
        self.rebuild_party();
        // SAFETY: our own timer; the meadow is not up (`at_home`).
        unsafe { KillTimer(self.window, TIMER_FIELD) };
    }

    /// The 30 Hz timer while the hatch scene moves.
    fn hatch_timer(&mut self) {
        let playing = self
            .loaded
            .as_ref()
            .and_then(|l| l.hatch.as_ref())
            .is_some_and(Hatch::playing);
        if playing {
            // SAFETY: our own window; killed at the cry, when the scene closes and when the panel closes.
            unsafe { SetCoalescableTimer(self.window, TIMER_HATCH, evolve::FRAME_MS, None, 0) };
        } else {
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_HATCH) };
        }
    }

    /// Keys and clicks on the hatch scene; its answer names the baby (`namingPokemonID`) or dismisses the offer.
    fn hatch_input(&mut self, key: Option<Key>, point: Option<(f64, f64)>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(scene) = &mut loaded.hatch else {
            return;
        };
        let answer = match (key, point) {
            (Some(key), _) => scene.key(key),
            (None, Some(point)) => scene.click(point, &loaded.fonts, self.language),
            _ => None,
        };
        let Some(names) = answer else {
            return;
        };
        let id = scene.id.clone();
        loaded.hatch = None;
        // SAFETY: our own timer.
        unsafe { KillTimer(self.window, TIMER_HATCH) };
        match names
            .then(|| super::rename_offer_by_id(&id, self.language))
            .flatten()
        {
            Some((offer, nickname)) => {
                let now = self.clock.elapsed().as_secs_f64();
                let flow = Nickname::rename(
                    offer,
                    &nickname,
                    self.language,
                    self.korean,
                    !animations_on(),
                    now,
                );
                flow.fetch(self.window as usize, WM_APP_PANEL_NICKNAME);
                if let Some(loaded) = &mut self.loaded {
                    loaded.nickname = Some(flow);
                }
                self.nickname_timer();
            }
            None => {
                super::settle_nickname(&id, None);
            }
        }
        self.show();
    }

    fn offer_evolution(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let free = loaded.evolution.is_none()
            && loaded.hatch.is_none()
            && loaded.battle.is_none()
            && loaded.nickname.is_none()
            && !loaded.in_party
            && !loaded.in_bag
            && !loaded.in_card
            && !loaded.in_badges
            && loaded.shown.is_none()
            && loaded.recovery.is_none()
            && loaded.held.is_none()
            && loaded.learn.is_none()
            && loaded.notice.is_empty()
            && self.help.is_none();
        if !free {
            return;
        }
        let Some((i, target)) = self
            .pokemon
            .iter()
            .enumerate()
            .find_map(|(i, p)| Some((i, p.pending_evolution.clone()?)))
        else {
            return;
        };
        self.start_evolution(i, &target, None);
    }

    /// The HGSS evolution scene for member `i` into `target`: a waiting evolution, or `stone`'s.
    fn start_evolution(&mut self, i: usize, target: &str, stone: Option<String>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(data) = loaded.details.get(i) else {
            return;
        };
        let catalog = Catalog::load();
        let Some(entry) = catalog.species(target) else {
            return;
        };
        let target_name = match self.language {
            Language::Korean => entry.korean.clone(),
            Language::English => entry.name.clone(),
        };
        let now = self.clock.elapsed().as_secs_f64();
        if let Some(member) = self.pokemon.get(i) {
            super::record_display(pokeailday::analytics::display::Display::Evolution(
                member.id.clone(),
            ));
        }
        let mut scene = Evolution::new(
            i,
            &data.name,
            &target_name,
            (data.dex, entry.dex),
            self.pokemon[i].shiny,
            self.language,
            !animations_on(),
            now,
        );
        scene.stone = stone;
        scene.fetch(self.window as usize, WM_APP_PANEL_EVOLUTION);
        loaded.evolution = Some(scene);
        // The meadow stops while the scene covers it.
        // SAFETY: our own timer.
        unsafe { KillTimer(self.window, TIMER_FIELD) };
    }

    /// The 30 Hz timer while the scene moves.
    fn evolution_timer(&mut self) {
        let playing = self
            .loaded
            .as_ref()
            .and_then(|l| l.evolution.as_ref())
            .is_some_and(Evolution::playing);
        if playing {
            // SAFETY: our own window; killed when the scene waits, ends or the panel closes.
            unsafe { SetCoalescableTimer(self.window, TIMER_EVOLUTION, evolve::FRAME_MS, None, 0) };
        } else {
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_EVOLUTION) };
        }
    }

    /// The species changes at the congratulations frame; the scene's end settles a stop and frees the screen.
    fn evolution_event(&mut self, event: Option<evolve::Event>) {
        let Some(index) = self
            .loaded
            .as_ref()
            .and_then(|l| l.evolution.as_ref())
            .map(|s| s.index)
        else {
            return;
        };
        match event {
            None => {}
            Some(evolve::Event::Commit) => {
                let stone = self
                    .loaded
                    .as_ref()
                    .and_then(|l| l.evolution.as_ref())
                    .and_then(|s| s.stone.clone());
                let member = match &stone {
                    Some(item) => super::use_stone(index, item).map(|(member, inventory)| {
                        self.pockets =
                            bag::pockets(&inventory, &pokeailday::items::catalog(), self.language);
                        member
                    }),
                    None => super::settle_evolution(index, true),
                };
                if let Some(member) = member {
                    if let Some(p) = self.pokemon.get_mut(index) {
                        *p = member;
                    }
                    if let Some(loaded) = &mut self.loaded {
                        loaded.learning = learning_rows(&self.pokemon, self.language);
                        loaded.deferred = None;
                    }
                } else if let Some(item) = stone
                    && let Some(loaded) = &mut self.loaded
                {
                    // The refused stone stays in the bag: back to its party with the reason.
                    let able = super::stone_targets(&item);
                    let mut screen = Stone::new(item, able);
                    screen.failed(self.language);
                    loaded.stone = Some(screen);
                    loaded.evolution = None;
                }
            }
            Some(evolve::Event::OpenLearning) => self.evolution_learning(),
            Some(evolve::Event::Finish(evolved)) => {
                if !evolved
                    && let Some(member) = super::settle_evolution(index, false)
                    && let Some(p) = self.pokemon.get_mut(index)
                {
                    *p = member;
                }
                if let Some(loaded) = &mut self.loaded {
                    loaded.evolution = None;
                    if loaded.field.is_some() {
                        // SAFETY: our own window; the meadow's timer, as `open_field` sets it.
                        unsafe {
                            SetCoalescableTimer(
                                self.window,
                                TIMER_FIELD,
                                FIELD_MS,
                                None,
                                FIELD_MS / 4,
                            )
                        };
                    }
                }
            }
        }
        self.evolution_timer();
    }

    /// The move-learning panel inside the finished scene (`evolutionLearning`): the next waiting move, or the
    /// scene closes once none is left.
    fn evolution_learning(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(scene) = loaded.evolution.as_ref().filter(|s| s.learning_opened) else {
            return;
        };
        if loaded.learn.is_some() || !loaded.notice.is_empty() {
            return;
        }
        let i = scene.index;
        match next_learning(loaded, i) {
            Some(first) => {
                let name = loaded
                    .details
                    .get(i)
                    .map(|d| d.name.clone())
                    .unwrap_or_default();
                let known = loaded.learning[i].known.clone();
                loaded.learn = Some((
                    i,
                    Learn::new(loaded.learn_art.clone(), name, known, first, false),
                ));
            }
            None => {
                if let Some(scene) = &mut loaded.evolution {
                    scene.learning_done();
                }
                self.evolution_timer();
            }
        }
    }

    /// The frame timer while the nickname screens move; off otherwise.
    fn nickname_timer(&mut self) {
        let now = self.clock.elapsed().as_secs_f64();
        let moving = self
            .loaded
            .as_ref()
            .and_then(|l| l.nickname.as_ref())
            .is_some_and(|f| f.animating(now));
        if moving {
            // SAFETY: our own window; killed when the motion stops or the panel closes.
            unsafe { SetCoalescableTimer(self.window, TIMER_NICKNAME, NICKNAME_MS, None, 0) };
        } else {
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_NICKNAME) };
        }
    }

    /// 아니요 or a cancelled naming dismisses the offer; a name is stored. Then the
    /// meadow, as after any battle.
    fn nickname_outcome(&mut self, outcome: Option<nickname::Outcome>) {
        let Some(outcome) = outcome else {
            self.nickname_timer();
            return;
        };
        let Some(flow) = self.loaded.as_ref().and_then(|l| l.nickname.as_ref()) else {
            return;
        };
        if flow.is_trainer() {
            // The Trainer Card's 이름 바꾸기: saved (or cancelled), then back to the card.
            if let nickname::Outcome::Trainer(name, appearance) = &outcome {
                let male = *appearance == pokeailday::ui::trainer_setup::Appearance::Male;
                if !super::set_trainer(name, male) {
                    return;
                }
                self.trainer = Some(name.clone());
                if let Some(card) = &mut self.card_data {
                    card.name = name.clone();
                    card.male = male;
                }
            }
            if let Some(loaded) = &mut self.loaded {
                loaded.nickname = None;
            }
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_NICKNAME) };
            self.show();
            return;
        }
        let id = flow.offer.id.clone();
        let done = match &outcome {
            nickname::Outcome::Name(text) => super::settle_nickname(&id, Some(text)),
            nickname::Outcome::Dismiss => super::settle_nickname(&id, None),
            nickname::Outcome::Trainer(..) => false,
        };
        // ponytail: macOS beeps here; a missing Pokémon cannot be named, so the screen just stays.
        if !done {
            return;
        }
        let single = flow.single;
        if let Some(loaded) = &mut self.loaded {
            loaded.nickname = None;
        }
        // SAFETY: our own timer.
        unsafe { KillTimer(self.window, TIMER_NICKNAME) };
        let from_pc = self.loaded.as_ref().is_some_and(|l| l.pc.is_some());
        if from_pc {
            // Back to the PC, which reads the name again.
            if let Some(snapshot) = super::pc_state(self.language)
                && let Some(loaded) = &mut self.loaded
                && let Some(view) = &mut loaded.pc
            {
                view.snapshot = snapshot;
                loaded.pc_party_changed = true;
            }
            self.show();
            return;
        }
        if single {
            // Back to the party with the card, the summary and the stored member renamed.
            let slot = self.pokemon.iter().position(|p| p.id == id);
            if let Some((slot, nickname)) = slot.and_then(|i| Some((i, super::party_nickname(i)?)))
            {
                if let Some(p) = self.pokemon.get_mut(slot) {
                    p.nickname = nickname.clone();
                }
                if let Some(loaded) = &mut self.loaded
                    && let Some(d) = loaded.details.get_mut(slot)
                {
                    let name = nickname.unwrap_or_else(|| d.species_name.clone());
                    d.name = name.clone();
                    if let Some(m) = loaded.party.members.get_mut(slot) {
                        m.name = name;
                    }
                }
            }
            self.bounce(true);
            self.show();
            return;
        }
        self.open_field();
        self.show();
    }

    /// Typed text for the naming screen (keys it already took are skipped).
    fn char_typed(&mut self, unit: u32) {
        if std::mem::take(&mut self.skip_char) || self.help.is_some() {
            return;
        }
        let Some(c) = char::from_u32(unit).filter(|c| !c.is_control()) else {
            return;
        };
        if let Some(view) = self
            .loaded
            .as_mut()
            .filter(|l| l.nickname.is_none())
            .and_then(|l| l.pc.as_mut())
            .filter(|v| v.is_renaming())
        {
            view.type_text(Some(c));
            self.refresh();
            return;
        }
        let now = self.clock.elapsed().as_secs_f64();
        let korean = self.korean;
        let Some(flow) = self.loaded.as_mut().and_then(|l| l.nickname.as_mut()) else {
            return;
        };
        let Some(naming) = flow.naming() else {
            return;
        };
        let outcome = naming.input(naming::Input::Character(c), now);
        let outcome = flow.settle(outcome, korean, now);
        self.nickname_outcome(outcome);
        self.refresh();
    }

    fn field_outcome(&mut self, outcome: Option<FieldOutcome>) {
        let Some(outcome) = outcome else {
            return;
        };
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        match outcome {
            FieldOutcome::Menu => {
                loaded.field = None;
                // SAFETY: our own timer.
                unsafe { KillTimer(self.window, TIMER_FIELD) };
            }
            // `openWaitingPartyMenu`: the party screen with this member's menu open.
            FieldOutcome::Member(slot) => {
                loaded.field = None;
                // SAFETY: our own timer.
                unsafe { KillTimer(self.window, TIMER_FIELD) };
                loaded.party.selected = slot;
                loaded.party.back_selected = false;
                loaded.in_party = true;
                loaded.party.key(Key::Confirm);
                self.bounce(true);
            }
            // `acceptEncounter`: the transition covers the meadow, then the battle starts (none with reduced motion).
            FieldOutcome::Battle if animations_on() => {
                if loaded.transition.is_none() {
                    let night = transition::is_night(local_hour() as u32);
                    let trainer = self.gauge.trainer.is_some();
                    loaded.transition = Some((std::time::Instant::now(), night, trainer));
                    // SAFETY: our own window; killed when the transition ends or the panel closes.
                    unsafe { SetCoalescableTimer(self.window, TIMER_TRANSITION, 33, None, 0) };
                }
            }
            FieldOutcome::Battle => self.start_battle(),
        }
    }

    /// The meadow as the save and the panel see it now.
    fn field<'a>(&'a self, loaded: &'a Loaded, view: &FieldView) -> field_wait::Field<'a> {
        let catalog = pokeailday::items::catalog();
        let icons = loaded.party.icons();
        let members = loaded
            .party
            .members
            .iter()
            .enumerate()
            .map(|(i, m)| field_wait::Member {
                name: m.name.clone(),
                level: m.level,
                hp: m.hp,
                max_hp: m.max_hp,
                active: i == 0,
                icon: icons.get(i).and_then(|i| i.as_deref()),
            })
            .collect();
        let lead = loaded.party.members.first();
        let first = self.pokemon.first();
        let sprite = lead.and_then(|m| {
            loaded.summary.image(&format!(
                "HGSSPokemonEntry/{}-front-male.png",
                pokeailday::battle::unown::entry_key(m.dex, m.form.as_deref())
            ))
        });
        field_wait::Field {
            progress: self.gauge.progress,
            working: self.gauge.working,
            question: self.gauge.pending.then(|| field_wait::Question {
                cursor: view.answer,
                can_battle: lead.is_some_and(|m| m.hp > 0),
                trainer: self.gauge.trainer.map(|c| c.name(self.language)),
            }),
            members,
            lead: field_wait::Lead {
                sprite: sprite.map(|s| s.as_ref()),
                female: lead.and_then(|m| match m.gender {
                    pokeailday::pokemon::Gender::Male => Some(false),
                    pokeailday::pokemon::Gender::Female => Some(true),
                    pokeailday::pokemon::Gender::Genderless => None,
                }),
                status: first.and_then(|p| p.status.clone()),
                held: first
                    .and_then(|p| p.held_item.as_deref())
                    .and_then(|h| pokeailday::items::held(&catalog, h))
                    .map(|i| i.name(self.language).to_owned()),
            },
            cursor: view.cursor,
            trainer_next: self.gauge.trainer_next,
            t: self.clock.elapsed().as_secs_f64(),
            hour: local_hour(),
            gains: self.gains.clone(),
        }
    }

    /// `navigate(to: .bag)`: the medicine pocket, first item.
    fn open_bag(&mut self) {
        if let Some(loaded) = &mut self.loaded {
            loaded.bag.reset();
            loaded.in_bag = true;
        }
    }

    fn bag_action(&mut self, action: Option<bag::Action>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let entry = loaded.bag.selected(&self.pockets).cloned();
        match action {
            Some(bag::Action::Close) => {
                loaded.in_bag = false;
                loaded.bag.gives_directly = false;
                loaded.bag.recovery_only = false;
                // Back to the party GIVE came from.
                if self.give_to.take().is_some() {
                    loaded.in_party = true;
                    self.bounce(true);
                }
            }
            Some(bag::Action::Give) => {
                if let Some(entry) = entry {
                    self.open_held(entry.id, entry.name);
                }
            }
            Some(bag::Action::Use)
                if entry
                    .as_ref()
                    .is_some_and(|e| e.category == "technicalMachines") =>
            {
                // `bootMessages` first; 예 on the last page opens the party.
                if let Some(entry) = entry
                    && let Some(row) = machine_row(&entry.id, self.language)
                {
                    let pages = machine::boot_messages(
                        entry.id.starts_with("hm"),
                        &row.name,
                        self.language,
                    );
                    loaded.bag.confirm(&pages);
                }
            }
            Some(bag::Action::Use)
                if entry
                    .as_ref()
                    .is_some_and(|e| e.category == "items" && e.id.ends_with("Stone")) =>
            {
                if let Some(entry) = entry {
                    let able = super::stone_targets(&entry.id);
                    loaded.stone = Some(Stone::new(entry.id, able));
                    loaded.bag.menu = None;
                }
            }
            Some(bag::Action::Confirmed) => {
                if let Some(entry) = entry {
                    self.open_machine(entry.id);
                }
            }
            Some(bag::Action::Use) if entry.as_ref().is_some_and(|e| e.id == "heartScale") => {
                self.open_relearner();
            }
            Some(bag::Action::Use)
                if entry.as_ref().is_some_and(|e| {
                    matches!(e.category.as_str(), "medicine" | "pp" | "vitamins")
                }) =>
            {
                self.open_recovery(entry.map(|e| e.id).unwrap_or_default());
            }
            Some(bag::Action::Discard(count)) => {
                if let Some(entry) = entry
                    && let Some(inventory) =
                        super::change_bag(|bag, _| bag.consume(&entry.id, count))
                {
                    self.pockets =
                        bag::pockets(&inventory, &pokeailday::items::catalog(), self.language);
                }
            }
            Some(bag::Action::Place { item, index }) => {
                if let Some(inventory) =
                    super::change_bag(|bag, catalog| bag.move_item(catalog, &item, index))
                {
                    self.pockets =
                        bag::pockets(&inventory, &pokeailday::items::catalog(), self.language);
                }
            }
            // Held items, berries, balls and the Exp. Share have no field use (`canAct` false): the menu closes.
            Some(_) => loaded.bag.menu = None,
            None => {}
        }
    }

    /// `RecoveryItemPanel(item:)` from the bag's 사용한다: the party grid, the first Pokémon it can help selected.
    fn open_recovery(&mut self, id: String) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(item) = pokeailday::items::catalog()
            .into_iter()
            .find(|i| i.id == id)
        else {
            return;
        };
        let targets: Vec<recovery::Target> = self
            .pokemon
            .iter()
            .zip(&loaded.party.members)
            .zip(&loaded.details)
            .map(|((pokemon, member), data)| recovery::Target {
                pokemon: pokemon.clone(),
                name: member.name.clone(),
                max_hp: member.max_hp,
                move_names: data.moves.iter().map(|m| m.name.clone()).collect(),
            })
            .collect();
        loaded.bag.menu = None;
        let recovery = Recovery::new(item);
        loaded.party.selected = recovery.first_choice(&targets);
        loaded.party.back_selected = false;
        loaded.party.menu = None;
        loaded.recovery = Some((recovery, targets, None));
        self.bounce(true);
    }

    /// `HeldItemPanel(item:recipientID:)`: from the party's 지니게 하다 the member is chosen at once.
    fn open_held(&mut self, id: String, name: String) {
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        loaded.bag.menu = None;
        loaded.party.selected = self.give_to.unwrap_or(0);
        loaded.party.back_selected = false;
        loaded.party.menu = None;
        let mut flow = Held::new(id, name);
        let action = self.give_to.and_then(|slot| {
            let names = held_names(&self.pokemon, &loaded.party, language);
            let (member, held) = names.get(slot)?;
            flow.select(slot, member, held.as_deref(), language)
        });
        loaded.held = Some(flow);
        self.bounce(true);
        self.held_action(action);
    }

    fn held_action(&mut self, action: Option<held::Action>) {
        let language = self.language;
        match action {
            Some(held::Action::Back) => {
                let Some(loaded) = &mut self.loaded else {
                    return;
                };
                loaded.held = None;
                loaded.party.recovery = None;
                // GIVE from the party returns there.
                let to_party = self.give_to.take().is_some();
                if to_party {
                    loaded.in_bag = false;
                    loaded.bag.gives_directly = false;
                    loaded.in_party = true;
                }
                self.bounce(to_party);
            }
            Some(held::Action::Give(slot)) => {
                let Some(item) = self
                    .loaded
                    .as_ref()
                    .and_then(|l| l.held.as_ref())
                    .map(|h| h.item_id.clone())
                else {
                    return;
                };
                let name = self
                    .loaded
                    .as_ref()
                    .and_then(|l| l.party.members.get(slot))
                    .map(|m| m.name.clone());
                let old = self.pokemon.get(slot).and_then(|p| p.held_item.clone());
                let Some(name) = name else {
                    return;
                };
                let Some((result, inventory)) = super::give_item(&item, slot) else {
                    return;
                };
                let catalog = pokeailday::items::catalog();
                let outcome = result.map(|()| {
                    old.and_then(|h| {
                        pokeailday::items::held(&catalog, &h).map(|i| i.name(language).to_owned())
                    })
                });
                if outcome.is_ok() {
                    let new = catalog
                        .iter()
                        .find(|i| i.id == item)
                        .map(|i| i.sprite.clone());
                    self.set_held(slot, new, &inventory);
                }
                if let Some(flow) = self.loaded.as_mut().and_then(|l| l.held.as_mut()) {
                    flow.given(outcome, &name, language);
                }
            }
            None => {}
        }
    }

    /// After GIVE or TAKE: the member's held item, its card mark and the bag.
    fn set_held(
        &mut self,
        slot: usize,
        held: Option<String>,
        inventory: &pokeailday::items::Inventory,
    ) {
        if let Some(p) = self.pokemon.get_mut(slot) {
            p.held_item = held.clone();
        }
        if let Some(loaded) = &mut self.loaded {
            if let Some(m) = loaded.party.members.get_mut(slot) {
                m.holds_item = held.is_some();
            }
            if let Some(d) = loaded.details.get_mut(slot) {
                let catalog = pokeailday::items::catalog();
                d.held_item = held.and_then(|h| {
                    pokeailday::items::held(&catalog, &h).map(|i| i.name(self.language).to_owned())
                });
            }
        }
        self.pockets = bag::pockets(inventory, &pokeailday::items::catalog(), self.language);
    }

    fn recovery_action(&mut self, action: Option<recovery::Action>) {
        let now = self.clock.elapsed().as_secs_f64();
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        match action {
            Some(recovery::Action::Back) => {
                loaded.recovery = None;
                loaded.party.recovery = None;
                // SAFETY: killing a timer that is not set is harmless.
                unsafe { KillTimer(self.window, TIMER_RISE) };
                self.bounce(false);
            }
            Some(recovery::Action::Use { index, slot }) => {
                let Some((flow, targets, after)) = &mut loaded.recovery else {
                    return;
                };
                let Some(target) = targets.get(index) else {
                    return;
                };
                if loaded.battle.is_some() {
                    let Some((line, healed)) = super::preview_item(
                        &flow.item,
                        &target.pokemon,
                        slot,
                        &target.name,
                        target.max_hp,
                        language,
                    ) else {
                        return;
                    };
                    flow.previewed(&target.pokemon, (index, slot), line, now);
                    *after = Some(healed);
                    // SAFETY: as below.
                    unsafe { SetCoalescableTimer(self.window, TIMER_RISE, 16, None, 0) };
                    return;
                }
                let Some((line, used, inventory)) = super::use_item(
                    &flow.item.id,
                    index,
                    slot,
                    &target.name,
                    target.max_hp,
                    language,
                ) else {
                    return;
                };
                flow.used(&target.pokemon, slot, line, now);
                *after = Some(used.clone());
                if let Some(data) = loaded.details.get_mut(index) {
                    data.hp = used.hp;
                    for (row, m) in data.moves.iter_mut().zip(&used.moves) {
                        row.pp = m.pp;
                    }
                }
                if let Some(p) = self.pokemon.get_mut(index) {
                    *p = used;
                }
                self.pockets = bag::pockets(&inventory, &pokeailday::items::catalog(), language);
                // SAFETY: a timer on our own window, killed when the rise ends or the panel closes.
                unsafe { SetCoalescableTimer(self.window, TIMER_RISE, 16, None, 0) };
            }
            Some(recovery::Action::Spend { index, slot }) => {
                // `useRecovery` in battle: back to the battle, where the item takes the turn.
                let Some((flow, targets, _)) = loaded.recovery.take() else {
                    return;
                };
                loaded.party.recovery = None;
                self.bounce(false);
                if let Some(target) = targets.get(index) {
                    let command = pokeailday::adventure::Command::UseItem {
                        item: flow.item.id,
                        target: target.pokemon.id.clone(),
                        slot,
                    };
                    self.battle_action(Some(fight::Action::Command(command)));
                }
            }
            None => {}
        }
    }

    fn rise_frame(&mut self) {
        let now = self.clock.elapsed().as_secs_f64();
        let running = self.loaded.as_mut().is_some_and(|loaded| {
            let Some((flow, targets, Some(after))) = &mut loaded.recovery else {
                return false;
            };
            let index = targets
                .iter()
                .position(|t| t.pokemon.id == after.id)
                .unwrap_or(0);
            targets.get_mut(index).is_some_and(|t| {
                let running = flow.frame(t, after, now);
                // `withRisingHP`: the battle's own bar rises with the card.
                if let Some(view) = loaded.battle.as_mut().filter(|v| v.active == after.id) {
                    view.player.hp = t.pokemon.hp;
                }
                running
            })
        });
        if !running {
            // SAFETY: killing our own timer.
            unsafe { KillTimer(self.window, TIMER_RISE) };
        }
        self.refresh();
    }

    /// `navigate(to: .trainerCard)`: a fresh card, front up, cursor on it.
    /// The answer to `confirm`: start the gym, ask about the penalty, or forfeit (`gameConfirmationPanel`).
    fn confirm_answer(&mut self, answer: Option<Answer>, ask: Ask) {
        let Some(answer) = answer else {
            return;
        };
        if let Some(loaded) = &mut self.loaded {
            loaded.confirm = None;
        }
        if answer == Answer::Cancel {
            return;
        }
        let language = self.language;
        match ask {
            Ask::Challenge(command) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.in_badges = false;
                    loaded.badges.reset();
                }
                // The domain checks the slot again against the clock now (`canRematch(_:at:)`).
                self.begin_battle(&restamped(command));
            }
            Ask::Forfeit => {
                let Some(loss) = super::forfeit_loss() else {
                    return;
                };
                let mut lines = vec![
                    language.s("포기하면 패배로 처리돼요."),
                    if loss > 0 {
                        language.s("소지금 일부를 잃어요.")
                    } else {
                        language.s("잃는 소지금은 없어요.")
                    },
                    language.s("포켓몬은 회복되지 않아요."),
                ];
                if super::league_battle() {
                    lines.push(language.s("사천왕 도전은 처음부터 다시 시작해요."));
                }
                if let Some(loaded) = &mut self.loaded {
                    let question = Confirmation::new(
                        &lines,
                        language.s("패배를 받아들인다"),
                        language.s("계속 싸운다"),
                    );
                    loaded.confirm = Some((question, Ask::Penalty));
                }
            }
            Ask::LinkForfeit => super::link_battle::forfeit(),
            Ask::Reset => {
                if let Some(loaded) = &mut self.loaded {
                    let question = Confirmation::new(
                        &[
                            language.s("정말 처음부터 다시 시작할까요?"),
                            language.s("게임 안에서는 되돌릴 수 없어요."),
                        ],
                        language.s("초기화한다"),
                        language.s("그만둔다"),
                    );
                    loaded.confirm = Some((question, Ask::ResetFinal));
                }
            }
            Ask::ResetFinal => {
                let failed = !super::reset_adventure();
                if let Some(screen) = self.loaded.as_mut().and_then(|l| l.settings.as_mut()) {
                    screen.state.reset_failed = failed;
                }
            }
            Ask::Penalty => {
                // The defeat pages play on the battle screen, then the panel returns as after a blackout.
                self.battle_action(Some(fight::Action::Command(
                    pokeailday::adventure::Command::Forfeit,
                )));
            }
        }
    }

    /// The badge case with the save's progress (`badgeCaseContent`).
    /// 라운지: the room and its pictures are read on a worker; the menu stays until they arrive.
    fn open_lounge(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.lounge.is_some() || loaded.lounge_pending {
            return;
        }
        loaded.lounge_pending = true;
        super::record(pokeailday::analytics::Event::new("lounge_entered", vec![]));
        let window = self.window as usize;
        std::thread::spawn(move || {
            let root = super::starter::resource_root();
            let assets = root
                .as_ref()
                .and_then(|r| lounge::Assets::load(&r.join("HGSSLoungeArtwork/scenes")));
            let shop = shop_files(root.as_deref());
            let boxed = Box::into_raw(Box::new(LoungeFiles { assets, shop }));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PANEL_LOUNGE, 0, boxed as isize) == 0 {
                    drop(Box::from_raw(boxed));
                }
            }
        });
    }

    fn lounge_ready(&mut self, files: LoungeFiles) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if !std::mem::take(&mut loaded.lounge_pending) {
            return;
        }
        loaded.shop_pictures = files
            .shop
            .into_iter()
            .map(|(name, image)| (name, image.map(Rc::new)))
            .collect();
        let assets = files.assets;
        let Some(assets) = assets else {
            return;
        };
        let female = self.card_data.as_ref().is_some_and(|c| !c.male);
        let seed = self.clock.elapsed().as_nanos() as u32;
        let walker = Walker::entry(self.lounge_round, seed);
        self.lounge_round += 1;
        let trainer = self.trainer.clone().unwrap_or_default();
        let (charge, money, intro) = super::lounge_state();
        loaded.lounge = Some(Lounge::new(
            assets,
            walker,
            female,
            trainer,
            self.language,
            charge,
            self.pokemon.len(),
        ));
        if let Some(view) = &mut loaded.lounge {
            view.money = money;
            view.intro_pending = intro;
            if view.show_intro_if_due() {
                super::lounge_intro_shown();
            }
        }
        self.lounge_timer();
    }

    /// The machine stopped (`onHeal`): the save heals the party, and the screens read from it follow.
    fn center_heal(&mut self) {
        let Some((outcome, healed)) = super::center_heal() else {
            return;
        };
        if outcome == pokeailday::adventure::CenterHeal::Healed {
            self.pokemon = healed;
            let language = self.language;
            if let Some(loaded) = &mut self.loaded {
                for member in &mut loaded.party.members {
                    member.hp = member.max_hp;
                }
                for data in &mut loaded.details {
                    data.hp = data.stats[0];
                    data.status = language.s("정상");
                    for row in &mut data.moves {
                        row.pp = row.max_pp;
                    }
                }
            }
        }
        if let Some(view) = self.loaded.as_mut().and_then(|l| l.lounge.as_mut()) {
            view.healed(outcome);
        }
    }

    /// `onVend`: the save buys the can; the bag, the Trainer Card and the machine's money window follow.
    fn vend(&mut self, item: &'static str) {
        let Some((outcome, money, inventory)) = super::vend(item) else {
            return;
        };
        self.pockets = bag::pockets(&inventory, &pokeailday::items::catalog(), self.language);
        if let Some(card) = &mut self.card_data {
            card.money = money;
        }
        if let Some(view) = self.loaded.as_mut().and_then(|l| l.lounge.as_mut()) {
            view.vended(item, outcome, money);
        }
    }

    /// A main menu entry.
    fn open_destination(&mut self, destination: Destination) {
        use pokeailday::analytics::display::{Display, Surface};
        let surface = match destination {
            Destination::Party => Some(Surface::Party),
            Destination::Battle => Some(Surface::Battle),
            Destination::Bag => Some(Surface::Bag),
            Destination::Badges => Some(Surface::Badges),
            Destination::Account => Some(Surface::Account),
            Destination::Store => Some(Surface::Store),
            _ => None,
        };
        if let Some(surface) = surface {
            super::record_display(Display::Panel(surface, true));
        }
        match destination {
            Destination::Party => super::record_display(Display::Pokemon(
                self.pokemon.iter().map(|m| m.id.clone()).collect(),
                Surface::Party,
            )),
            Destination::Battle if self.gauge.pending => super::record_display(Display::Encounter),
            _ => {}
        }
        match destination {
            Destination::Battle => self.open_field(),
            Destination::Party => self.open_party(),
            Destination::TrainerCard => self.open_card(),
            Destination::Badges => self.open_badges(),
            Destination::Bag => self.open_bag(),
            Destination::Lounge => self.open_lounge(),
            Destination::Account => self.open_settings(),
            Destination::Pet => self.open_pet_page(),
            Destination::Storage => self.open_pc(),
            Destination::Store => self.open_menu_shop(),
            // `CommunicationMode.resolved`: a trade going on skips the chooser.
            Destination::Trade if super::trade::in_progress() => self.open_trade(),
            Destination::Trade if super::link_battle::in_progress() => self.open_link_battle(),
            Destination::Trade => {
                if let Some(loaded) = &mut self.loaded {
                    let menu = &loaded.menu;
                    loaded.communication = Some(pokeailday::ui::communication::Communication::new(
                        menu.icon_of(Destination::Trade),
                        menu.icon_of(Destination::Battle),
                    ));
                }
                self.refresh();
            }
        }
    }

    /// 펫 (spec 2026-12-17-pet-menu-discoverability): its 새로 goes once it opens.
    fn open_pet_page(&mut self) {
        super::pet_page_seen();
        let now = self.clock.elapsed().as_secs_f64();
        if let Some(loaded) = &mut self.loaded {
            loaded.menu.pet_new = false;
            loaded.pet_page = Some(PetStage {
                page: PetPage::new(now, super::random_seed() as u32),
                display: Default::default(),
                has_pet: false,
                pose: StagePose {
                    x: 0.0,
                    facing: None,
                    lift: 0.0,
                },
                figure: None,
                ticking: false,
            });
        }
        self.refresh();
    }

    fn pet_page_action(&mut self, action: Option<pet_page::Action>) {
        let Some(action) = action else {
            return;
        };
        match action {
            pet_page::Action::Back => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.pet_page = None;
                }
            }
            pet_page::Action::Perform(item) => {
                super::pet_page_perform(item);
                let page = self.loaded.as_ref().and_then(|l| l.pet_page.as_ref());
                if item == pet_page::Item::GitHub && page.is_some_and(|s| s.has_pet) {
                    self.open_github_window();
                }
            }
            pet_page::Action::GitHub(action) => super::github::press(action),
            pet_page::Action::CloseGitHub => super::github::press(GitHubAction::CancelDisconnect),
            pet_page::Action::SetScale(quarters) => super::pet_page_scale(quarters, None),
            pet_page::Action::Resized { from, to } => super::pet_page_scale(to, Some(from)),
        }
        self.pet_page_after();
    }

    /// Reads the settings again (pinning restarts the walk from the middle) and draws.
    fn pet_page_after(&mut self) {
        let now = self.clock.elapsed().as_secs_f64();
        if let Some(stage) = self.loaded.as_mut().and_then(|l| l.pet_page.as_mut())
            && let Some((display, _)) = super::pet_page_state()
            && display.pinned != stage.display.pinned
        {
            stage.page.restart_walk(now);
        }
        self.refresh();
    }

    /// Before drawing: the settings, the figure's place now and the figure for its facing and size (drawn again
    /// only when one of them changed).
    fn prepare_pet_page(&mut self, k: f64) {
        let now = self.clock.elapsed().as_secs_f64();
        let Some(stage) = self.loaded.as_mut().and_then(|l| l.pet_page.as_mut()) else {
            return;
        };
        if let Some((display, has_pet)) = super::pet_page_state() {
            (stage.display, stage.has_pet) = (display, has_pet);
        }
        let display = stage.display;
        stage.page.show_github(super::github::view());
        // The profile pet always walks, so it does while its window is open.
        let roams = !display.pinned || stage.page.github.is_some();
        let walks = stage.has_pet && roams && animations_on();
        stage.pose = stage.page.pose(&display, now, walks);
        let screen = k * PetPage::stage_fit(&display);
        let key = (stage.pose.facing, screen.to_bits(), display);
        if !stage.has_pet {
            stage.figure = None;
        } else if stage.figure.as_ref().is_none_or(|(old, _)| *old != key) {
            stage.figure = super::pet_page_figure(screen, stage.pose.facing).map(|i| (key, i));
        }
        let ticking = walks && self.open;
        if ticking != stage.ticking {
            stage.ticking = ticking;
            if ticking {
                // SAFETY: our own window's timer, killed when the pet stands or the page or panel closes.
                unsafe { SetCoalescableTimer(self.window, TIMER_PET_PAGE, PET_PAGE_MS, None, 0) };
            } else {
                // SAFETY: our own timer.
                unsafe { KillTimer(self.window, TIMER_PET_PAGE) };
            }
        }
    }

    /// 설정: the local settings (docs/specs/2026-12-13-windows-settings.md).
    fn open_settings(&mut self) {
        let Some(state) = super::settings_state() else {
            return;
        };
        if let Some(loaded) = &mut self.loaded {
            loaded.settings = Some(Settings::new(state));
        }
    }

    fn settings_action(&mut self, action: Option<settings::Action>) {
        let Some(action) = action else {
            return;
        };
        match &action {
            settings::Action::Back => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.settings = None;
                }
                return;
            }
            settings::Action::OpenNotificationSettings => {
                super::open_link("ms-settings:notifications");
                return;
            }
            settings::Action::Download(page) => {
                super::open_link(page);
                return;
            }
            settings::Action::CheckUpdate => {
                self.check_update();
                return;
            }
            settings::Action::Reset => {
                let language = self.language;
                if let Some(loaded) = &mut self.loaded {
                    let question = Confirmation::new(
                        &[
                            language.s("데이터를 초기화할까요?"),
                            language.s(
                                "포켓몬·아이템·배지와 앱 설정을 모두 지우고 앱을 다시 시작해요.",
                            ),
                        ],
                        language.s("초기화한다"),
                        language.s("그만둔다"),
                    );
                    loaded.confirm = Some((question, Ask::Reset));
                }
                return;
            }
            _ => {}
        }
        let Some(language) = super::change_setting(&action) else {
            return;
        };
        let Some(state) = super::settings_state() else {
            return;
        };
        if let Some(loaded) = &mut self.loaded {
            loaded.menu.set_lounge(state.lounge);
            if let Some(screen) = &mut loaded.settings {
                screen.state = settings::State {
                    update: screen.state.update.clone(),
                    ..state
                };
            }
        }
        if language != self.language {
            self.relocalize(language);
        }
    }

    /// `LanguageSettingRow.select`: every screen's text and the files named by language are read again; the
    /// settings come back once they arrive.
    fn relocalize(&mut self, language: Language) {
        self.language = language;
        self.reopen_settings = true;
        self.loaded = None;
        self.chrome = None;
        let lead = super::party_leads();
        self.pokemon = lead.iter().map(|l| l.3.clone()).collect();
        self.pockets = bag::pockets(&super::inventory(), &pokeailday::items::catalog(), language);
        load(self.window, language, lead, self.pockets.clone());
    }

    /// 업데이트 확인: the feed is read on a worker; the answer comes back as `WM_APP_PANEL_UPDATE`.
    fn check_update(&mut self) {
        let Some(screen) = self.loaded.as_mut().and_then(|l| l.settings.as_mut()) else {
            return;
        };
        if screen.state.update == settings::Update::Checking {
            return;
        }
        screen.state.update = settings::Update::Checking;
        let (window, korean) = (self.window as usize, self.language == Language::Korean);
        std::thread::spawn(move || {
            let feed = pokeailday::update::FEED;
            let (host, path) = feed
                .strip_prefix("https://")
                .and_then(|rest| rest.split_once('/'))
                .unwrap_or(("", ""));
            let found = super::net::get(host, &format!("/{path}")).and_then(|body| {
                pokeailday::update::read(&body, env!("CARGO_PKG_VERSION"), korean)
            });
            let update = match found {
                Some(pokeailday::update::Found::Latest) => settings::Update::Latest,
                Some(pokeailday::update::Found::NoWindows) => settings::Update::NoWindows,
                Some(pokeailday::update::Found::Available {
                    version,
                    notes,
                    page,
                }) => settings::Update::Available {
                    version,
                    notes,
                    page,
                },
                None => settings::Update::Failed,
            };
            let update = Box::into_raw(Box::new(update));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PANEL_UPDATE, 0, update as isize) == 0 {
                    drop(Box::from_raw(update));
                }
            }
        });
    }

    /// The menu's 프렌들리숍 with the Lounge off: its pictures are read on a worker, then the shop opens.
    fn open_menu_shop(&mut self) {
        let window = self.window as usize;
        std::thread::spawn(move || {
            let files = Box::into_raw(Box::new(shop_files(
                super::starter::resource_root().as_deref(),
            )));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PANEL_SHOP, 0, files as isize) == 0 {
                    drop(Box::from_raw(files));
                }
            }
        });
    }

    fn menu_shop_ready(&mut self, files: Vec<(String, Option<Image>)>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        loaded.shop_pictures = files
            .into_iter()
            .map(|(name, image)| (name, image.map(Rc::new)))
            .collect();
        self.open_shop(None);
    }

    /// The Lounge PC (`HGSSPCStorageView`): the save's boxes now, their pictures read on a worker.
    fn open_pc(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.pc.is_some() || loaded.pc_pending {
            return;
        }
        let Some(snapshot) = super::pc_state(self.language) else {
            return;
        };
        loaded.pc_pending = true;
        let window = self.window as usize;
        std::thread::spawn(move || {
            let root = super::starter::resource_root();
            let images = pc::files(&snapshot)
                .into_iter()
                .map(|name| {
                    let image = root.as_ref().and_then(|r| Image::load(&r.join(&name)));
                    (name, image)
                })
                .collect();
            let boxed = Box::into_raw(Box::new(PcFiles { snapshot, images }));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PANEL_PC, 0, boxed as isize) == 0 {
                    drop(Box::from_raw(boxed));
                }
            }
        });
    }

    /// 통신's chooser: 교환 opens the trade screen over it, 대전 the link battle, 돌아가기 the main menu.
    fn communication_choice(&mut self, choice: Option<pokeailday::ui::communication::Choice>) {
        use pokeailday::ui::communication::Choice;
        match choice {
            Some(Choice::Trade) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.communication = None;
                }
                self.open_trade();
            }
            Some(Choice::Battle) => self.open_link_battle(),
            Some(Choice::Back) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.communication = None;
                }
            }
            None => {}
        }
        self.refresh();
    }

    /// 대전 (`HGSSLinkBattleScreen`): the card pictures are read on a worker first, as for the trade counter.
    fn open_link_battle(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.link_battle.is_some() || loaded.link_battle_pending {
            return;
        }
        loaded.link_battle_pending = true;
        let window = self.window as usize;
        std::thread::spawn(move || {
            let root = super::starter::resource_root();
            let images: Vec<(String, Option<Image>)> = pokeailday::ui::trade::files()
                .into_iter()
                .map(|name| {
                    let image = root.as_ref().and_then(|r| Image::load(&r.join(&name)));
                    (name, image)
                })
                .collect();
            let boxed = Box::into_raw(Box::new(images));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(
                    window as HWND,
                    WM_APP_PANEL_LINK_BATTLE_FILES,
                    0,
                    boxed as isize,
                ) == 0
                {
                    drop(Box::from_raw(boxed));
                }
            }
        });
    }

    fn link_battle_ready(&mut self, images: Vec<(String, Option<Image>)>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if !std::mem::take(&mut loaded.link_battle_pending) {
            return;
        }
        loaded.communication = None;
        let assets = pokeailday::ui::Assets::preloaded(images);
        loaded.link_battle = Some(pokeailday::ui::link_battle::LinkBattleScreen::new(&assets));
        super::link_battle::open();
        self.link_battle_after();
    }

    fn link_battle_action(&mut self, action: Option<pokeailday::ui::link_battle::Action>) {
        use pokeailday::ui::link_battle::Action;
        let Some(action) = action else {
            // A cursor or an entry changed on this side only: the entry screen's cards follow.
            return self.link_battle_after();
        };
        super::link_battle::act(&action);
        if action == Action::Close
            && let Some(loaded) = &mut self.loaded
        {
            loaded.link_battle = None;
            loaded.link_battle_shown = None;
            loaded.party.recovery = None;
            loaded.party.back_selected = false;
            // Out of the Lounge's battle door, as the trade counter does.
            if let Some(view) = &mut loaded.lounge {
                view.come_out();
            }
            self.lounge_timer();
        }
        self.link_battle_after();
        self.refresh();
    }

    /// The nearby battle moved on: the list follows, the entry screen sits on the party grid, and a battle that
    /// started opens the battle screens and plays what each turn resolved (`LinkBattlePlayback`).
    fn link_battle_after(&mut self) {
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(screen) = &mut loaded.link_battle else {
            return;
        };
        let Some(snap) = super::link_battle::snapshot() else {
            return;
        };
        screen.sync(&snap);
        if screen.choosing_entries(&snap) {
            screen.entry_overlay(&mut loaded.party, &snap, language);
        } else if loaded.party.recovery.take().is_some() {
            loaded.party.back_selected = false;
        }
        self.link_battle_view();
        self.refresh();
    }

    fn link_battle_view(&mut self) {
        let Some(b) = super::link_battle::battle() else {
            return;
        };
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.battle.is_none() {
            if !b.running || loaded.link_battle_shown.as_deref() == Some(b.id.as_str()) {
                return;
            }
            let Some((player, opponent)) = b.outcome.battle.clone() else {
                return;
            };
            loaded.link_battle_shown = Some(b.id.clone());
            loaded.field = None;
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_FIELD) };
            let mut view = fight::View::new(player, opponent, language);
            view.link = true;
            view.trainer = Some(b.peer.name.clone());
            view.begin_entrance(!animations_on(), super::trainer_female(), None);
            loaded.battle = Some(view);
            self.gauge.fighting = true;
        }
        let Some(view) = loaded.battle.as_mut().filter(|v| v.link) else {
            return;
        };
        view.update(&b.outcome);
        view.forced = b.forced;
        let mut pages = b.outcome.pages;
        let after = if b.running || b.ending.is_empty() {
            // After the last turn, the result is compared before it ends (`.finished(nil)`): still waiting.
            if b.waiting || !b.running {
                fight::After::Wait(language.s("통신 중입니다.\n잠시 기다려 주십시오..."))
            } else {
                fight::After::Command
            }
        } else if view.leaves() {
            // The ending lines are queued once; later changes (the other side's receipt) add nothing.
            if pages.is_empty() {
                return;
            }
            view.after_now()
        } else {
            let mut lines = b.ending;
            let last = lines.pop().unwrap_or_default();
            for message in lines {
                pages.push(view.text_page(pages.last(), message));
            }
            fight::After::Leave(last, true)
        };
        let first = view.queue(pages, after);
        self.after_battle_change();
        if first.is_some() {
            self.battle_action(first);
        }
        self.show();
    }

    /// A command on the battle screens during a nearby battle goes to the other trainer
    /// (`LinkBattlePresentation`): Run asks to forfeit and the Bag is refused.
    fn link_command(&mut self, action: fight::Action) {
        use pokeailday::adventure::Command;
        use pokeailday::battle::link::Action as Choice;
        let language = self.language;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(view) = &mut loaded.battle else {
            return;
        };
        match action {
            fight::Action::Command(Command::Fight(slot)) => {
                super::link_battle::choose(Choice::Move { slot })
            }
            fight::Action::Command(Command::Switch(id)) => {
                super::link_battle::choose(if view.forced {
                    Choice::Replacement { _0: id }
                } else {
                    Choice::SwitchTo { _0: id }
                })
            }
            fight::Action::Command(Command::Run) => {
                let question = Confirmation::new(
                    &[language.s("기권하시겠습니까?")],
                    language.s("예"),
                    language.s("아니요"),
                );
                loaded.confirm = Some((question, Ask::LinkForfeit));
            }
            fight::Action::Bag => {
                let page = view.text_page(None, language.s("여기서는 도구를 사용할 수 없습니다."));
                view.queue(vec![page], fight::After::Command);
                self.after_battle_change();
            }
            _ => {}
        }
        self.refresh();
    }

    /// The trade counter: its pictures (the card art and every menu icon) are read on a worker first.
    fn open_trade(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.trade.is_some() || loaded.trade_pending {
            return;
        }
        loaded.trade_pending = true;
        let window = self.window as usize;
        std::thread::spawn(move || {
            let root = super::starter::resource_root();
            let catalog = Catalog::load();
            let names = pokeailday::ui::trade::files()
                .into_iter()
                .chain(pokeailday::ui::trade_sequence::files())
                .chain(
                    catalog
                        .species
                        .iter()
                        .map(|s| format!("PokemonMenuIcons/menu-{}.png", s.dex)),
                )
                .chain(
                    pokeailday::battle::unown::FORMS
                        .iter()
                        .map(|f| pokeailday::battle::unown::icon_file(201, Some(f))),
                );
            let images: Vec<(String, Option<Image>)> = names
                .map(|name| {
                    let image = root.as_ref().and_then(|r| Image::load(&r.join(&name)));
                    (name, image)
                })
                .collect();
            let boxed = Box::into_raw(Box::new(images));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PANEL_TRADE_FILES, 0, boxed as isize) == 0 {
                    drop(Box::from_raw(boxed));
                }
            }
        });
    }

    fn trade_ready(&mut self, images: Vec<(String, Option<Image>)>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if !std::mem::take(&mut loaded.trade_pending) {
            return;
        }
        let assets = Rc::new(pokeailday::ui::Assets::preloaded(images));
        loaded.trade = Some((pokeailday::ui::trade::TradeScreen::new(assets), None));
        super::trade::open();
        self.trade_after();
    }

    fn trade_action(&mut self, action: Option<pokeailday::ui::trade::Action>) {
        use pokeailday::ui::trade::Action;
        if let Some(action) = action {
            let refused = super::trade::act(&action);
            let Some(loaded) = &mut self.loaded else {
                return;
            };
            match action {
                Action::Close => {
                    loaded.trade = None;
                    if loaded.trade_sequence.take().is_some() {
                        // SAFETY: our own timer.
                        unsafe { KillTimer(self.window, TIMER_TRADE_SEQUENCE) };
                        self.show();
                    }
                    let Some(loaded) = &mut self.loaded else {
                        return;
                    };
                    if let Some(view) = &mut loaded.lounge {
                        view.come_out();
                    }
                    self.lounge_timer();
                    self.refresh();
                    return;
                }
                Action::Offer(_) => {
                    if let Some((screen, _)) = &mut loaded.trade {
                        screen.offer_refused(refused, self.language);
                    }
                }
                // HGSS evolves a traded Pokémon right after the trade: leaving the screen starts it.
                Action::Finish
                    if super::trade::snapshot().is_some_and(|s| {
                        s.block == Some(pokeailday::link::trade::Rejection::EvolutionPending)
                    }) =>
                {
                    return self.trade_action(Some(Action::Close));
                }
                _ => {}
            }
        }
        self.trade_after();
    }

    /// The trade or the cursor moved: the screen follows, and the other side sees what the cursor points at.
    fn trade_after(&mut self) {
        let Some(snap) = super::trade::snapshot() else {
            return;
        };
        let Some((screen, shown)) = self.loaded.as_mut().and_then(|l| l.trade.as_mut()) else {
            return;
        };
        screen.sync(&snap);
        let focused = screen.focused(&snap);
        if focused != *shown {
            shown.clone_from(&focused);
            super::trade::act(&pokeailday::ui::trade::Action::Preview(focused));
        }
        self.trade_sequence_follow(&snap);
        self.refresh();
    }

    /// `HGSSTradeScreen`: a completed trade plays the sequence until it ends or a key skips it; with animations
    /// off (macOS reduce motion) it is skipped at once.
    fn trade_sequence_follow(&mut self, snap: &pokeailday::ui::trade::Snapshot) {
        let window = self.window;
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some(done) = &snap.completed else {
            loaded.trade_sequence_pending = false;
            if loaded.trade_sequence.take().is_some() {
                // SAFETY: our own timer.
                unsafe { KillTimer(window, TIMER_TRADE_SEQUENCE) };
                self.show();
            }
            return;
        };
        if loaded.trade_sequence.is_some() {
            // SAFETY: our own window's timer, killed when the sequence ends or the panel closes.
            unsafe { SetCoalescableTimer(window, TIMER_TRADE_SEQUENCE, 16, None, 0) };
            return;
        }
        if loaded.trade_sequence_pending {
            return;
        }
        let animated = animations_on();
        loaded.trade_sequence_pending = animated;
        // Seen once per trade: the party screens still hold the Pokémon that left.
        self.rebuild_party();
        if !animated {
            super::trade::act(&pokeailday::ui::trade::Action::Finish);
            return;
        }
        // 219d5df6 and 79778d13: the battle's HGSS front sprite, in shiny colours for a shiny Pokémon.
        let sheets = |p: &pokeailday::link::pokemon::GamePokemon| {
            let dex = pokeailday::ui::trade::species(snap, p).0;
            pokeailday::entry::front_sheets(dex, p.unown_form.as_deref(), p.shiny == Some(true))
        };
        let (sending, receiving) = (sheets(&done.given), sheets(&done.received));
        let window = window as usize;
        std::thread::spawn(move || {
            let root = super::starter::resource_root();
            let sprite = |sheets: Vec<String>| {
                let root = root.as_ref()?;
                sheets
                    .iter()
                    .find_map(|name| Image::load(&root.join(name)))
                    .map(|sheet| pokeailday::entry::first_pose(&sheet))
            };
            let model = root.as_ref().and_then(|r| {
                let bytes =
                    pokeailday::assets::read(r.join(pokeailday::ui::trade_sequence::BALL_MODEL))
                        .ok()?;
                pokeailday::ui::trade_sequence::BallModel::parse(&bytes)
            });
            let files = SequenceFiles {
                sending: sprite(sending),
                receiving: sprite(receiving),
                model,
                hour: local_hour() as u32,
            };
            let boxed = Box::into_raw(Box::new(files));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(
                    window as HWND,
                    WM_APP_PANEL_TRADE_SEQUENCE,
                    0,
                    boxed as isize,
                ) == 0
                {
                    drop(Box::from_raw(boxed));
                }
            }
        });
    }

    fn trade_sequence_ready(&mut self, files: SequenceFiles) {
        let Some(snap) = super::trade::snapshot() else {
            return;
        };
        let now = self.clock.elapsed().as_secs_f64();
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let pending = std::mem::take(&mut loaded.trade_sequence_pending);
        let (Some(done), true) = (&snap.completed, pending) else {
            return;
        };
        let name = |p| pokeailday::ui::trade::species(&snap, p).1;
        let sequence = pokeailday::ui::trade_sequence::Sequence {
            sending: files.sending,
            receiving: files.receiving,
            sending_name: name(&done.given),
            receiving_name: name(&done.received),
            peer: done.peer.name.clone(),
            time_of_day: pokeailday::ui::trade_sequence::time_of_day(files.hour),
            model: files.model,
        };
        loaded.trade_sequence = Some((sequence, now));
        // SAFETY: our own window's timer, killed when the sequence ends or the panel closes.
        unsafe { SetCoalescableTimer(self.window, TIMER_TRADE_SEQUENCE, 16, None, 0) };
        self.show();
        self.refresh();
    }

    fn trade_sequence_frame(&mut self) {
        let now = self.clock.elapsed().as_secs_f64();
        let Some((_, start)) = self.loaded.as_ref().and_then(|l| l.trade_sequence.as_ref()) else {
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_TRADE_SEQUENCE) };
            return;
        };
        if ((now - start) * 60.0) as i32 >= pokeailday::ui::trade_sequence::total_frames() {
            self.trade_action(Some(pokeailday::ui::trade::Action::Finish));
        } else {
            self.refresh();
        }
    }

    fn pc_ready(&mut self, files: PcFiles) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if !std::mem::take(&mut loaded.pc_pending) {
            return;
        }
        let pictures = pokeailday::ui::Assets::preloaded(files.images);
        loaded.pc = Some(Pc::new(files.snapshot, pictures));
        self.show();
    }

    fn pc_action(&mut self, action: Option<pc::Action>) {
        match action {
            Some(pc::Action::Apply(op)) => {
                let party = matches!(
                    op,
                    pc::Op::Move(..)
                        | pc::Op::Withdraw(..)
                        | pc::Op::Deposit(..)
                        | pc::Op::Release(..)
                );
                let result =
                    super::pc_apply(&op, self.language).unwrap_or_else(|| Err(String::new()));
                let saved = result.is_ok();
                if let Some(loaded) = &mut self.loaded {
                    loaded.pc_party_changed |= party && saved;
                    if let Some(view) = &mut loaded.pc {
                        view.applied(result, self.language);
                    }
                }
            }
            Some(pc::Action::Nickname(id)) => {
                if let Some((offer, nickname)) = super::rename_offer_by_id(&id, self.language) {
                    let now = self.clock.elapsed().as_secs_f64();
                    let flow = Nickname::rename(
                        offer,
                        &nickname,
                        self.language,
                        self.korean,
                        !animations_on(),
                        now,
                    );
                    flow.fetch(self.window as usize, WM_APP_PANEL_NICKNAME);
                    if let Some(loaded) = &mut self.loaded {
                        loaded.nickname = Some(flow);
                    }
                    self.nickname_timer();
                    self.show();
                }
            }
            Some(pc::Action::Close) => {
                let changed = self.loaded.as_mut().is_some_and(|l| {
                    l.pc = None;
                    std::mem::take(&mut l.pc_party_changed)
                });
                if changed {
                    self.rebuild_party();
                }
                self.show();
            }
            None => {}
        }
        self.pc_timer();
    }

    /// Runs the release animation's frames only while an icon shrinks.
    fn pc_timer(&mut self) {
        let releasing = self
            .loaded
            .as_ref()
            .and_then(|l| l.pc.as_ref())
            .is_some_and(Pc::is_releasing);
        // SAFETY: our own window's timer; killed here once the icon is gone and when the panel closes.
        unsafe {
            if releasing {
                SetCoalescableTimer(self.window, TIMER_PC, LOUNGE_MS, None, 0);
            } else {
                KillTimer(self.window, TIMER_PC);
            }
        }
    }

    fn pc_frame(&mut self) {
        let now = self.clock.elapsed().as_secs_f64();
        let action = self
            .loaded
            .as_mut()
            .and_then(|l| l.pc.as_mut())
            .and_then(|v| v.tick(now));
        self.pc_action(action);
        self.refresh();
    }

    /// The party screens after the PC changed the party: read again on a worker, like the panel's first load.
    fn rebuild_party(&mut self) {
        let lead = super::party_leads();
        self.pokemon = lead.iter().map(|l| l.3.clone()).collect();
        let (window, language) = (self.window as usize, self.language);
        std::thread::spawn(move || {
            let catalog = Catalog::load();
            let members: Vec<party::Member> = lead
                .iter()
                .map(|(species, level, _, pokemon)| {
                    party::Member::new(&catalog, species, *level, pokemon, language)
                })
                .collect();
            let details: Vec<summary::Data> = lead
                .iter()
                .map(|(species, level, experience, pokemon)| {
                    summary::Data::new(&catalog, species, *level, *experience, pokemon, language)
                })
                .collect();
            drop(catalog);
            let party: Vec<PartyPokemon> = lead.iter().map(|l| l.3.clone()).collect();
            let learning = learning_rows(&party, language);
            let mut names = party::files(&members);
            names.extend(summary::files(&details, language));
            let root = resource_root();
            let images = names
                .into_iter()
                .map(|f| {
                    let image = root.as_ref().and_then(|r| Image::load(&r.join(&f)));
                    (f, image)
                })
                .collect();
            let boxed = Box::into_raw(Box::new(PartyFiles {
                members,
                details,
                learning,
                images,
            }));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PANEL_PARTY, 0, boxed as isize) == 0 {
                    drop(Box::from_raw(boxed));
                }
            }
        });
    }

    fn party_ready(&mut self, files: PartyFiles) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        loaded.assets.extend(files.images);
        loaded.party = Party::load(&loaded.assets, files.members);
        loaded.party.egg = super::egg_state().0;
        loaded.summary = Summary::load(&loaded.assets, &files.details, self.language, true);
        loaded.summary.unown_forms = super::unown_forms();
        loaded.details = files.details;
        loaded.learning = files.learning;
        loaded.shown = None;
    }

    /// The clerk's 프렌들리숍 over the Lounge (`storeContent`); RETURN goes back to the field.
    fn open_shop(&mut self, counter: Option<pokeailday::lounge::field::Counter>) {
        let Some((entries, balance, notice)) = super::shop_state(counter, self.language) else {
            return;
        };
        if let Some(loaded) = &mut self.loaded {
            let pictures = loaded.shop_pictures.clone();
            let currency = if counter.is_some() {
                Currency::BattlePoints
            } else {
                Currency::Yen
            };
            loaded.shop = Some(Shop::new(entries, balance, currency, notice, pictures));
            loaded.shop_counter = counter;
        }
    }

    fn shop_action(&mut self, action: Option<shop::Action>) {
        match action {
            Some(shop::Action::Buy { item, quantity }) => {
                let counter = self.loaded.as_ref().and_then(|l| l.shop_counter);
                let Some((line, entries, money, inventory)) =
                    super::buy(counter, &item, quantity, self.language)
                else {
                    return;
                };
                self.pockets =
                    bag::pockets(&inventory, &pokeailday::items::catalog(), self.language);
                if let (Some(card), None) = (&mut self.card_data, counter) {
                    card.money = money;
                }
                if let Some(loaded) = self.loaded.as_mut() {
                    if let (Some(view), None) = (&mut loaded.lounge, counter) {
                        view.money = money;
                    }
                    if let Some(shop) = &mut loaded.shop {
                        shop.bought(line, entries, money);
                    }
                }
            }
            Some(shop::Action::Close) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.shop = None;
                }
            }
            None => {}
        }
    }

    /// Starts or stops the field's frames as the walker needs them.
    fn lounge_timer(&mut self) {
        let ticking = self
            .loaded
            .as_ref()
            .and_then(|l| l.lounge.as_ref())
            .is_some_and(Lounge::needs_frames);
        if ticking {
            if self.lounge_clock.is_none() {
                self.lounge_clock = Some((std::time::Instant::now(), 0));
                // SAFETY: our own window's timer, killed when the field rests or the panel closes.
                unsafe { SetCoalescableTimer(self.window, TIMER_LOUNGE, LOUNGE_MS, None, 0) };
            }
        } else if self.lounge_clock.take().is_some() {
            // SAFETY: our own timer.
            unsafe { KillTimer(self.window, TIMER_LOUNGE) };
        }
    }

    /// Frames follow the clock, so a late wake-up catches up instead of slowing the walk.
    fn lounge_frame(&mut self) {
        let Some((start, done)) = self.lounge_clock else {
            // SAFETY: a stray tick after the field rested.
            unsafe { KillTimer(self.window, TIMER_LOUNGE) };
            return;
        };
        let due = (start.elapsed().as_secs_f64() * 60.0) as u64;
        // A long stall (sleep, a dragged window) skips ahead rather than replaying seconds of walking.
        let count = due.saturating_sub(done).min(30) as u32;
        self.lounge_clock = Some((start, due));
        // SAFETY: reads our own foreground state.
        let focused = unsafe { GetForegroundWindow() } == self.window;
        let held = |f: Facing| {
            let vk = match f {
                Facing::Up => VK_UP,
                Facing::Down => VK_DOWN,
                Facing::Left => VK_LEFT,
                Facing::Right => VK_RIGHT,
            };
            // SAFETY: reads the key state of this thread's input.
            focused && unsafe { GetKeyState(i32::from(vk)) } < 0
        };
        let running = focused && running_held();
        let Some(view) = self.loaded.as_mut().and_then(|l| l.lounge.as_mut()) else {
            self.lounge_timer();
            return;
        };
        let (mut changed, action) = view.advance(count, &held, running);
        if view.show_intro_if_due() {
            changed = true;
            super::lounge_intro_shown();
        }
        self.lounge_action(action);
        if changed {
            self.refresh();
        }
    }

    fn lounge_action(&mut self, action: Option<lounge::Action>) {
        let used = self
            .loaded
            .as_mut()
            .and_then(|l| l.lounge.as_mut())
            .and_then(|v| v.used.take());
        if let Some(service) = used {
            super::record(pokeailday::analytics::Event::new(
                "lounge_facility_used",
                vec![("facility", service.analytics_name().into())],
            ));
        }
        if action == Some(lounge::Action::Heal) {
            self.center_heal();
        }
        if let Some(lounge::Action::Vend(item)) = action {
            self.vend(item);
        }
        if let Some(lounge::Action::EggKeeper | lounge::Action::ReceiveEgg) = action {
            self.egg_keeper(action == Some(lounge::Action::ReceiveEgg));
        }
        match action {
            Some(lounge::Action::Open(pokeailday::lounge::field::Service::Shop)) => {
                self.open_shop(None)
            }
            Some(lounge::Action::Open(pokeailday::lounge::field::Service::Exchange(c))) => {
                self.open_shop(Some(c))
            }
            Some(lounge::Action::Open(pokeailday::lounge::field::Service::Pc)) => self.open_pc(),
            Some(lounge::Action::Open(pokeailday::lounge::field::Service::Trade)) => {
                self.open_trade()
            }
            Some(lounge::Action::Open(pokeailday::lounge::field::Service::Battle)) => {
                self.open_link_battle()
            }
            _ => {}
        }
        if let Some(loaded) = &mut self.loaded {
            match action {
                Some(lounge::Action::Back | lounge::Action::Leave) => loaded.lounge = None,
                Some(
                    lounge::Action::Open(_)
                    | lounge::Action::Heal
                    | lounge::Action::Vend(_)
                    | lounge::Action::EggKeeper
                    | lounge::Action::ReceiveEgg,
                )
                | None => {}
            }
        }
        self.lounge_timer();
    }

    /// `redRewardRegion`: after beating Red the other region's case takes the main menu, unless 나중에 받기 put it
    /// off since the panel opened. Its pictures are read on a worker first.
    fn offer_red_reward(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.red_reward.is_some() || loaded.red_reward_pending || !at_home(loaded) {
            return;
        }
        let pending =
            super::red_reward_pending().and_then(pokeailday::briefcase::Region::from_name);
        let Some(region) = self.red_session.region(pending, false) else {
            return;
        };
        loaded.red_reward_pending = true;
        let region = region.name();
        let paths = RedRewardScreen::new(region, true, 0.0).paths();
        let window = self.window as usize;
        std::thread::spawn(move || {
            let root = resource_root();
            let images = paths
                .into_iter()
                .map(|f| {
                    let image = root.as_ref().and_then(|r| Image::load(&r.join(&f)));
                    (f, image)
                })
                .collect();
            let files = Box::into_raw(Box::new(RedRewardFiles { region, images }));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PANEL_RED_REWARD, 0, files as isize) == 0 {
                    drop(Box::from_raw(files));
                }
            }
        });
    }

    /// The pictures arrived: the screen shows if the menu is still all there is.
    fn red_reward_ready(&mut self, files: RedRewardFiles) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        loaded.red_reward_pending = false;
        loaded.assets.extend(files.images);
        if !at_home(loaded) || super::red_reward_pending() != Some(files.region) {
            return;
        }
        let now = self.clock.elapsed().as_secs_f64();
        loaded.red_reward = Some(RefCell::new(RedRewardScreen::new(
            files.region,
            !animations_on(),
            now,
        )));
        self.red_reward_timer();
    }

    fn red_reward_timer(&mut self) {
        let animating = self
            .loaded
            .as_ref()
            .and_then(|l| l.red_reward.as_ref())
            .is_some_and(|s| s.borrow().animating());
        if animating {
            // SAFETY: our own window's timer, killed when the screen closes or the panel hides.
            unsafe { SetCoalescableTimer(self.window, TIMER_RED_REWARD, RED_REWARD_MS, None, 0) };
        } else {
            // SAFETY: killing a timer that is not set is harmless.
            unsafe { KillTimer(self.window, TIMER_RED_REWARD) };
        }
    }

    /// 예 claims and saves, then the result shows; 나중에 받기 or a read result puts the menu back.
    fn red_reward_outcome(&mut self, outcome: Option<red_reward::Outcome>) {
        let Some(outcome) = outcome else {
            return;
        };
        let region = self
            .loaded
            .as_ref()
            .and_then(|l| l.red_reward.as_ref())
            .map(|s| s.borrow().region);
        match outcome {
            red_reward::Outcome::Claim(species) => {
                if let Some(region) = region {
                    self.red_session.claiming(region);
                }
                let result = super::claim_red_reward(species, self.language)
                    .unwrap_or(red_reward::RewardResult::Failed);
                let joined = matches!(
                    result,
                    red_reward::RewardResult::Received {
                        claim: red_reward::Claim::Party,
                        ..
                    }
                );
                if let Some(screen) = self.loaded.as_ref().and_then(|l| l.red_reward.as_ref()) {
                    screen.borrow_mut().show(result);
                }
                if joined {
                    // The party screens list the new member.
                    self.rebuild_party();
                }
            }
            red_reward::Outcome::Later | red_reward::Outcome::Close(_) => {
                self.red_session.later();
                if let Some(loaded) = &mut self.loaded {
                    loaded.red_reward = None;
                }
                self.red_reward_timer();
            }
        }
    }

    fn open_badges(&mut self) {
        let Some(model) = super::badge_case(self.language) else {
            return;
        };
        if let Some(loaded) = &mut self.loaded {
            loaded.badges.model = model;
            loaded.badges.reset();
            loaded.in_badges = true;
        }
    }

    fn badges_action(&mut self, action: Option<badges::Action>) {
        match action {
            Some(badges::Action::Close) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.in_badges = false;
                    loaded.badges.reset();
                }
            }
            Some(badges::Action::Challenge(challenge)) => {
                let language = self.language;
                let title = language.t(
                    if challenge.rematch {
                        "{name}에게 재대결을 신청할까요?"
                    } else {
                        "{name}에게 도전할까요?"
                    },
                    &[("name", &challenge.name)],
                );
                if let Some(loaded) = &mut self.loaded {
                    let question =
                        Confirmation::new(&[title], language.s("도전한다"), language.s("그만둔다"));
                    loaded.confirm = Some((question, Ask::Challenge(challenge.command)));
                }
            }
            None => {}
        }
    }

    fn open_card(&mut self) {
        if self.card_data.is_none() {
            return;
        }
        if let Some(loaded) = &mut self.loaded {
            loaded.in_card = true;
            loaded.card.cursor = 0;
            loaded.card.shows_back = false;
            loaded.card.shows_badges = false;
            loaded.flip = None;
        }
    }

    fn card_action(&mut self, action: Option<trainer_card::Action>) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        match action {
            Some(trainer_card::Action::Close) => {
                loaded.in_card = false;
                loaded.flip = None;
                // SAFETY: killing a timer that is not set is harmless.
                unsafe { KillTimer(self.window, TIMER_FLIP) };
            }
            Some(trainer_card::Action::Flip) if loaded.flip.is_none() => {
                if animations_on() {
                    loaded.flip = Some((std::time::Instant::now(), loaded.card.shows_back));
                    // SAFETY: a timer on our own window, killed when the flip ends, the card closes or the panel does.
                    unsafe { SetCoalescableTimer(self.window, TIMER_FLIP, 16, None, 0) };
                } else {
                    loaded.card.shows_back = !loaded.card.shows_back;
                }
            }
            // `editsTrainer = true`: `HGSSTrainerSetupFlow(current:)` over the card.
            Some(trainer_card::Action::Edit) => {
                let Some(card) = &self.card_data else {
                    return;
                };
                let appearance = if card.male {
                    pokeailday::ui::trainer_setup::Appearance::Male
                } else {
                    pokeailday::ui::trainer_setup::Appearance::Female
                };
                let now = self.clock.elapsed().as_secs_f64();
                let flow = Nickname::trainer(
                    &card.name,
                    appearance,
                    self.language,
                    self.korean,
                    !animations_on(),
                    now,
                );
                flow.fetch(self.window as usize, WM_APP_PANEL_NICKNAME);
                if let Some(loaded) = &mut self.loaded {
                    loaded.nickname = Some(flow);
                }
                self.nickname_timer();
                self.show();
            }
            Some(_) | None => {}
        }
    }

    /// One flip frame: the side turns halfway, the timer stops at the end.
    fn flip_frame(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some((start, from_back)) = loaded.flip else {
            // SAFETY: a stray tick after the flip ended.
            unsafe { KillTimer(self.window, TIMER_FLIP) };
            return;
        };
        let (_, turned, done) = trainer_card::flip_at(start.elapsed().as_secs_f64());
        loaded.card.shows_back = from_back ^ turned;
        if done {
            loaded.flip = None;
            // SAFETY: the flip is over.
            unsafe { KillTimer(self.window, TIMER_FLIP) };
        }
        self.refresh();
    }

    /// `navigate(to: .party)`: the lead is selected (`selectedPartyID = activeID`).
    fn open_party(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        if loaded.party.members.is_empty() {
            return;
        }
        loaded.in_party = true;
        loaded.party.selected = 0;
        loaded.party.back_selected = false;
        loaded.party.menu = None;
        loaded.party.swap_source = None;
        self.bounce(true);
    }

    /// `learningPanelPokemon`: on the party screen with nothing over it, the first member with a move waiting
    /// (not the one put off) gets `MoveLearningPanel`.
    fn offer_learning(&mut self) {
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let free = loaded.in_party
            && loaded.shown.is_none()
            && loaded.party.menu.is_none()
            && loaded.recovery.is_none()
            && loaded.held.is_none()
            && !loaded.in_bag
            && loaded.battle.is_none()
            && loaded.field.is_none()
            && loaded.learn.is_none()
            && loaded.notice.is_empty();
        if !free {
            return;
        }
        let Some((i, first)) = loaded.learning.iter().enumerate().find_map(|(i, l)| {
            let first = l.pending.first()?;
            (Some(first.id) != loaded.deferred).then(|| (i, first.clone()))
        }) else {
            return;
        };
        let name = loaded
            .details
            .get(i)
            .map(|d| d.name.clone())
            .unwrap_or_default();
        let known = loaded.learning[i].known.clone();
        if let Some(member) = self.pokemon.get(i) {
            super::record_display(pokeailday::analytics::display::Display::MoveLearning(
                member.id.clone(),
                first.id,
                pokeailday::analytics::display::Surface::Party,
            ));
        }
        loaded.learn = Some((
            i,
            Learn::new(loaded.learn_art.clone(), name, known, first, false),
        ));
    }

    /// `chooseLearnedMove` / `onLater`: the save changes first; the receipt pages follow.
    fn learn_action(&mut self, action: Option<learn::Action>) {
        let Some(action) = action else {
            return;
        };
        let Some(loaded) = &mut self.loaded else {
            return;
        };
        let Some((i, panel)) = loaded.learn.take() else {
            return;
        };
        let slot = match action {
            learn::Action::Later => {
                loaded.deferred = Some(panel.learning.id);
                return;
            }
            learn::Action::Learn(slot) => slot,
        };
        match self.apply_learning(i, &panel.learning, slot) {
            Some(lines) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.notice.extend(lines);
                }
            }
            None => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.learn = Some((i, panel));
                }
            }
        }
    }

    /// In battle: the move is chosen and the offering page gives way to the receipt (`-1`: not learned).
    fn battle_learned(&mut self, i: usize, new: learn::Row, slot: i32) {
        let name = self
            .loaded
            .as_ref()
            .and_then(|l| l.details.get(i))
            .map(|d| d.name.clone())
            .unwrap_or_default();
        let lines = match self.apply_learning(i, &new, slot) {
            Some(_) if slot == -1 => vec![self.language.t(
                "{pokemon|은/는}\n{move|을/를} 배우지 않았다!",
                &[("pokemon", &name), ("move", &new.name)],
            )],
            Some(lines) => lines,
            None => return,
        };
        if let Some(view) = self.loaded.as_mut().and_then(|l| l.battle.as_mut()) {
            view.receipt(lines);
        }
    }

    /// `chooseLocalMove` on the save, then the panel's copies (rows, party, summary); the receipt pages, or
    /// None when the save refused.
    fn apply_learning(&mut self, i: usize, new: &learn::Row, slot: i32) -> Option<Vec<String>> {
        let full = pokeailday::pokemon::MoveSlot {
            id: new.id,
            pp: new.max_pp,
            max_pp: new.max_pp,
        };
        if !super::choose_move(i, full.clone(), slot) {
            return None;
        }
        if let Some(p) = self.pokemon.get_mut(i) {
            p.choose_move(full, slot);
        }
        let loaded = self.loaded.as_mut()?;
        let learning = loaded.learning.get_mut(i)?;
        let names = |rows: &[learn::Row]| rows.iter().map(|r| r.name.clone()).collect::<Vec<_>>();
        let previous = names(&learning.known);
        if slot >= 0 {
            let row = learn::Row {
                pp: new.max_pp,
                ..new.clone()
            };
            let slot = slot as usize;
            if learning.known.len() >= 4 && slot < learning.known.len() {
                learning.known[slot] = row;
            } else {
                learning.known.push(row);
            }
        }
        learning.pending.retain(|r| r.id != new.id);
        let current = names(&learning.known);
        let name = loaded
            .details
            .get(i)
            .map(|d| d.name.clone())
            .unwrap_or_default();
        if let Some(data) = loaded.details.get_mut(i) {
            data.moves = learning
                .known
                .iter()
                .map(|r| summary::MoveRow {
                    id: r.id,
                    kind: r.kind.clone(),
                    name: r.name.clone(),
                    pp: r.pp,
                    max_pp: r.max_pp,
                })
                .collect();
        }
        Some(pokeailday::pokemon::learning_receipt(
            &name,
            &previous,
            &current,
            self.language,
        ))
    }

    /// `replacementPokemonInfo` for party member `i` from its summary.
    fn learn_info(&self, loaded: &Loaded, i: usize) -> learn::Info {
        let Some(d) = loaded.details.get(i) else {
            return learn::Info::default();
        };
        let held = d.held_item.as_ref().map_or_else(
            || self.language.s("지닌 도구 없음"),
            |id| {
                pokeailday::items::held(&pokeailday::items::catalog(), id)
                    .map_or_else(|| id.clone(), |item| item.name(self.language).to_owned())
            },
        );
        learn::Info {
            name: d.name.clone(),
            level: d.level,
            hp: d.hp,
            max_hp: d.stats[0],
            stats: [d.stats[1], d.stats[2], d.stats[3], d.stats[4], d.stats[5]],
            ability: d.ability.clone(),
            held,
        }
    }

    fn party_action(&mut self, action: Option<party::Action>) {
        match action {
            // `HGSSEggSummaryView`: the egg's trainer memo.
            Some(party::Action::Egg) => {
                if let Some(watch) = super::egg_watch()
                    && let Some(loaded) = &mut self.loaded
                {
                    loaded.egg_memo = Some(watch);
                }
                self.bounce(false);
            }
            Some(party::Action::Back) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.in_party = false;
                }
                self.bounce(false);
            }
            Some(party::Action::Choose(slot, party::MenuOption::Summary)) => {
                self.show_summary(slot)
            }
            Some(party::Action::Choose(slot, party::MenuOption::Give)) => {
                self.give_to = Some(slot);
                if let Some(loaded) = &mut self.loaded {
                    loaded.bag.reset();
                    loaded.bag.gives_directly = true;
                    loaded.in_bag = true;
                }
                self.bounce(false);
            }
            Some(party::Action::Choose(slot, party::MenuOption::Take)) => {
                let name = self
                    .loaded
                    .as_ref()
                    .and_then(|l| l.party.members.get(slot))
                    .map(|m| m.name.clone());
                let held = self.pokemon.get(slot).and_then(|p| p.held_item.clone());
                let (Some(name), language) = (name, self.language) else {
                    return;
                };
                let notice = match super::take_item(slot) {
                    Some((Ok(()), inventory)) => {
                        let catalog = pokeailday::items::catalog();
                        let item = held
                            .and_then(|h| {
                                pokeailday::items::held(&catalog, &h)
                                    .map(|i| i.name(language).to_owned())
                            })
                            .unwrap_or_default();
                        self.set_held(slot, None, &inventory);
                        language.t(
                            "{pokemon}에게서 {item|을/를} 맡았다.",
                            &[("pokemon", &name), ("item", &item)],
                        )
                    }
                    Some((Err(rejection), _)) => rejection.message(&name, language),
                    None => return,
                };
                if let Some(loaded) = &mut self.loaded {
                    loaded.party.notice = Some(notice);
                }
                self.bounce(true);
            }
            Some(party::Action::Choose(slot, party::MenuOption::Lead)) => self.swap_party(0, slot),
            Some(party::Action::Swap(a, b)) => self.swap_party(a, b),
            Some(party::Action::Choose(slot, party::MenuOption::Swap)) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.party.swap_source = Some(slot);
                }
                self.bounce(true);
            }
            Some(party::Action::Choose(slot, party::MenuOption::Nickname)) => {
                self.open_rename(slot)
            }
            Some(party::Action::Choose(..)) | None => self.bounce(true),
        }
    }

    /// `swapPokemon`: the save first, then every per-slot list the panel holds.
    fn swap_party(&mut self, a: usize, b: usize) {
        if super::swap_party(a, b) {
            self.pokemon.swap(a, b);
            if let Some(loaded) = &mut self.loaded {
                loaded.party.swap(a, b);
                loaded.details.swap(a, b);
                if a.max(b) < loaded.learning.len() {
                    loaded.learning.swap(a, b);
                }
                // `selectedPartyID` stays on the Pokémon picked last, which now sits in slot `a`.
                loaded.party.selected = a;
            }
        }
        self.bounce(true);
    }

    /// `namingPokemonID = id`: the naming screen over the party, one screen tall.
    fn open_rename(&mut self, slot: usize) {
        let Some((offer, nickname)) = super::rename_offer(slot, self.language) else {
            return self.bounce(true);
        };
        let now = self.clock.elapsed().as_secs_f64();
        let flow = Nickname::rename(
            offer,
            &nickname,
            self.language,
            self.korean,
            !animations_on(),
            now,
        );
        flow.fetch(self.window as usize, WM_APP_PANEL_NICKNAME);
        if let Some(loaded) = &mut self.loaded {
            loaded.nickname = Some(flow);
        }
        self.bounce(false);
        self.nickname_timer();
    }

    /// `openPartySummary`: the condition page of `slot`, which is the lead when it is slot 0.
    fn show_summary(&mut self, slot: usize) {
        use pokeailday::analytics::display::{Display, Surface};
        super::record_display(Display::Panel(Surface::Summary, true));
        if let Some(member) = self.pokemon.get(slot) {
            super::record_display(Display::Pokemon(vec![member.id.clone()], Surface::Summary));
        }
        if let Some(loaded) = &mut self.loaded {
            loaded.shown = Some(slot);
            loaded.party.selected = slot;
            loaded.summary.page = summary::Page::Condition;
            loaded.summary.move_cursor = 0;
            loaded.summary.inspected = None;
            loaded.summary.footer = None;
            loaded.summary.is_active = slot == 0;
            loaded.summary.can_choose_active = slot != 0;
        }
        self.bounce(false);
    }

    fn summary_action(&mut self, action: Option<summary::Action>) {
        match action {
            Some(summary::Action::Back) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.shown = None;
                }
                self.bounce(true);
            }
            Some(summary::Action::Select(slot)) => {
                if let Some(loaded) = &mut self.loaded {
                    loaded.shown = Some(slot);
                    if let Some(battle) = &loaded.battle {
                        // In battle the summary only reads: the active one is who fights, and nobody moves.
                        loaded.summary.is_active = battle
                            .roster
                            .get(slot)
                            .is_some_and(|(id, _)| *id == battle.active);
                        loaded.summary.can_choose_active = false;
                        return;
                    }
                    loaded.party.selected = slot;
                    loaded.summary.is_active = slot == 0;
                    loaded.summary.can_choose_active = slot != 0;
                }
            }
            Some(summary::Action::ChooseActive) => {
                // `chooseActive`: a healthy member moves into the first slot; the summary follows it.
                let slot = self.loaded.as_ref().and_then(|l| l.shown).unwrap_or(0);
                if slot == 0 || self.pokemon.get(slot).is_none_or(|p| p.hp == 0) {
                    return;
                }
                self.swap_party(0, slot);
                if let Some(loaded) = &mut self.loaded {
                    loaded.shown = Some(0);
                    loaded.summary.is_active = true;
                    loaded.summary.can_choose_active = false;
                }
                self.bounce(false);
            }
            // `onHeal`: the bag with the medicine pocket alone (`bagRecoveryOnly`).
            Some(summary::Action::Inspect(slot)) => {
                if let Some(loaded) = &mut self.loaded {
                    let shown = loaded.shown.unwrap_or(0);
                    let row = loaded.details.get(shown).and_then(|d| d.moves.get(slot));
                    loaded.summary.inspected =
                        row.map(|r| summary::Inspected::new(r, self.language));
                }
            }
            Some(summary::Action::Heal) => {
                self.open_bag();
                if let Some(loaded) = &mut self.loaded {
                    (loaded.shown, loaded.in_party) = (None, false);
                    loaded.bag.recovery_only = true;
                }
                self.bounce(false);
            }
            None => {}
        }
    }

    /// Starts or stops the selected icon's bounce. The half cycle follows its HP (`HGSSPartyBounce.halfCycle`);
    /// with animations turned off in Windows (reduce motion) the icon stays still.
    fn bounce(&mut self, on: bool) {
        let member = self.loaded.as_mut().and_then(|l| {
            l.party.bounce_up = true;
            let p = &l.party;
            p.members.get(p.selected).filter(|_| {
                (l.in_party && l.shown.is_none() || l.recovery.is_some() || l.held.is_some())
                    && !p.back_selected
            })
        });
        match member.filter(|m| on && m.hp > 0 && animations_on()) {
            Some(m) => {
                let ratio = f64::from(m.hp) / f64::from(m.max_hp.max(1));
                let half = if ratio <= 0.2 {
                    400
                } else if ratio <= 0.5 {
                    300
                } else {
                    200
                };
                // SAFETY: (re)arms a timer on our own window; `close` and leaving the party kill it.
                unsafe { SetCoalescableTimer(self.window, TIMER_BOUNCE, half, None, 0) };
            }
            // SAFETY: killing a timer that is not set is harmless.
            None => unsafe {
                KillTimer(self.window, TIMER_BOUNCE);
            },
        }
    }

    /// `x`, `y` in device pixels of the panel.
    fn pointer(&mut self, x: f64, y: f64, click: bool) {
        let k = self.k();
        let (px, py) = (x / k, y / k);
        if !click {
            self.hovered = if shell::close_button().contains((px, py)) {
                shell::Button::Close
            } else if shell::help_button().contains((px, py)) {
                shell::Button::Help
            } else {
                shell::Button::None
            };
        }
        let point = (px - shell::CONTENT.0, py - shell::CONTENT.1);
        let dual = self.dual();
        if let Some(back) = self.help {
            if click && back.contains(point) {
                self.help = None;
            }
        } else if let Some(loaded) = &mut self.loaded {
            if let Some((question, ask)) = &mut loaded.confirm {
                if click {
                    // Over the battle it sits on the lower screen.
                    let point = if loaded.battle.is_some() && dual {
                        (point.0, point.1 - 384.0)
                    } else {
                        point
                    };
                    let (answer, ask) = (question.click(&loaded.fonts, point), ask.clone());
                    self.confirm_answer(answer, ask);
                }
            } else if loaded.hatch.is_some() {
                if click {
                    self.hatch_input(None, Some(point));
                }
            } else if loaded.egg_memo.is_some() {
                if click && summary::EGG_BACK.contains(point) {
                    loaded.egg_memo = None;
                }
            } else if let Some(screen) = loaded.red_reward.as_ref().filter(|_| at_home(loaded)) {
                let now = self.clock.elapsed().as_secs_f64();
                let outcome = screen.borrow_mut().pointer(point, click, now);
                self.red_reward_outcome(outcome);
            } else if let Some(flow) = &mut loaded.nickname {
                let now = self.clock.elapsed().as_secs_f64();
                let outcome = flow.pointer(point, click, &loaded.fonts, self.korean, now);
                self.nickname_outcome(outcome);
            } else if loaded.stone.is_some() {
                if click {
                    self.stone_input(None, Some(point));
                }
            } else if loaded.machine.is_some() {
                if click {
                    self.machine_input(None, Some(point));
                }
            } else if loaded.relearner.is_some() {
                if click {
                    self.relearner_click(point);
                }
            } else if let Some((index, opened)) = loaded
                .evolution
                .as_ref()
                .map(|s| (s.index, s.learning_opened))
            {
                let now = self.clock.elapsed().as_secs_f64();
                let cancels = loaded
                    .evolution
                    .as_ref()
                    .is_some_and(|s| s.hits_cancel(&loaded.fonts, self.language, point));
                if !click {
                } else if opened {
                    if !loaded.notice.is_empty() {
                        loaded.notice.pop_front();
                    } else if let Some((_, panel)) = &mut loaded.learn {
                        let action = panel.click(&loaded.fonts, self.language, point);
                        self.learn_action(action);
                    }
                } else if cancels {
                    if let Some(scene) = &mut loaded.evolution {
                        scene.cancel(now);
                    }
                    self.evolution_timer();
                } else {
                    let learning = next_learning(loaded, index).is_some();
                    let event = loaded
                        .evolution
                        .as_mut()
                        .and_then(|s| s.confirm(learning, now));
                    self.evolution_event(event);
                }
            } else if let Some(flow) = &mut loaded.held {
                if click {
                    let names = held_names(&self.pokemon, &loaded.party, self.language);
                    let action = flow.click(
                        point,
                        &mut loaded.party,
                        &names,
                        &loaded.fonts,
                        self.language,
                    );
                    self.held_action(action);
                }
            } else if let Some((flow, targets, _)) = &mut loaded.recovery {
                // Over a battle the recovery screen is the lower screen.
                let point = if loaded.battle.is_some() {
                    (point.0, point.1 - 384.0)
                } else {
                    point
                };
                if click {
                    let action = flow.click(
                        point,
                        &mut loaded.party,
                        targets,
                        &loaded.fonts,
                        self.language,
                    );
                    self.recovery_action(action);
                }
            } else if let Some(view) = &mut loaded.battle {
                if let Some((_, panel)) = &mut view.learn {
                    if click {
                        let point = if panel.replacing() {
                            (point.0, point.1 - 384.0)
                        } else {
                            point
                        };
                        let action = panel
                            .click(&loaded.fonts, self.language, point)
                            .map(fight::Action::Learned);
                        self.battle_action(action);
                    }
                } else if view.party.is_some() && !view.playing() {
                    let action = view.party_pointer(&loaded.fonts, point, click);
                    self.battle_action(action);
                } else if loaded.in_bag && !view.playing() {
                    let action = loaded.bag.pointer(
                        (point.0, point.1 - 384.0),
                        click,
                        &loaded.fonts,
                        &self.pockets,
                        self.language,
                    );
                    self.battle_bag(action);
                } else if let Some(index) = view.hit(point) {
                    view.selected = index;
                    if click {
                        let action = view.key(Key::Confirm);
                        self.battle_action(action);
                    }
                } else if click && view.playing() && point.1 >= 0.0 {
                    let action = view.key(Key::Confirm);
                    self.battle_action(action);
                }
            } else if let Some((award, _)) = &mut loaded.award {
                if click && point.1 >= 384.0 {
                    let action = award.click((point.0, point.1 - 384.0));
                    self.award_action(action);
                }
            } else if loaded.field.is_some() && loaded.transition.is_some() {
                // Keys and clicks wait while the transition covers the meadow.
            } else if let Some(view) = &mut loaded.field {
                let count = loaded.party.members.len();
                let outcome = field_pointer(
                    view,
                    point,
                    click,
                    count,
                    self.gauge.pending,
                    &loaded.fonts,
                    self.language,
                );
                self.field_outcome(outcome);
            } else if loaded.in_bag {
                let action =
                    loaded
                        .bag
                        .pointer(point, click, &loaded.fonts, &self.pockets, self.language);
                self.bag_action(action);
            } else if loaded.in_badges {
                if click {
                    let action = loaded.badges.click(&loaded.fonts, self.language, point);
                    self.badges_action(action);
                }
            } else if loaded.in_card {
                let action = loaded
                    .card
                    .pointer(point, click, &loaded.fonts, self.language);
                self.card_action(action);
            } else if !loaded.notice.is_empty() {
                if click {
                    loaded.notice.pop_front();
                }
            } else if let Some((_, panel)) = &mut loaded.learn {
                if click {
                    let action = panel.click(&loaded.fonts, self.language, point);
                    self.learn_action(action);
                }
            } else if let Some(i) = loaded.shown {
                let point = if loaded.battle.is_some() {
                    (point.0, point.1 - 384.0)
                } else {
                    point
                };
                if click {
                    let count = loaded.details.len();
                    let action = loaded
                        .details
                        .get(i)
                        .and_then(|data| loaded.summary.click(point, data, count, i));
                    self.summary_action(action);
                }
            } else if let Some(screen) = &mut loaded.settings {
                if click {
                    let action = screen.click(point, &loaded.fonts, self.language);
                    self.settings_action(action);
                }
            } else if let Some(stage) = &mut loaded.pet_page {
                // SAFETY: reads the left button's state for this thread's input.
                let held = unsafe { GetKeyState(i32::from(VK_LBUTTON)) } < 0;
                let action = stage
                    .page
                    .pointer(point, held && !click, click, &stage.display);
                self.pet_page_action(action);
            } else if let Some(view) = &mut loaded.pc {
                if click && point.1 >= 384.0 {
                    let now = self.clock.elapsed().as_secs_f64();
                    let lower = (point.0, point.1 - 384.0);
                    let action = view.click(lower, now, animations_on(), self.language);
                    self.pc_action(action);
                }
            } else if let Some(screen) = &mut loaded.link_battle {
                if let Some(snap) = super::link_battle::snapshot() {
                    let action = screen.pointer(point, click, &loaded.fonts, &snap, self.language);
                    self.link_battle_action(action);
                }
            } else if let Some((screen, _)) = &mut loaded.trade {
                // The sequence is skipped with a key only, as on macOS.
                if let Some(snap) =
                    super::trade::snapshot().filter(|_| loaded.trade_sequence.is_none())
                {
                    if click {
                        let action = screen.click(point, &loaded.fonts, &snap, self.language);
                        self.trade_action(action);
                    } else if screen.hover(point, &loaded.fonts, &snap, self.language) {
                        self.trade_after();
                    }
                }
            } else if let Some(menu) = &mut loaded.communication {
                let choice = menu.pointer(point, click);
                self.communication_choice(choice);
            } else if let Some(shop) = &mut loaded.shop {
                if click {
                    let action = shop.click(point);
                    self.shop_action(action);
                }
            } else if let Some(view) = &mut loaded.lounge {
                if click {
                    // The field is the DS screen at 2×.
                    let action = view.click((point.0 / 2.0, point.1 / 2.0));
                    self.lounge_action(action);
                }
            } else if loaded.in_party {
                if click {
                    let action = loaded.party.click(point, &loaded.fonts, self.language);
                    self.party_action(action);
                }
            } else if let Some(index) = loaded.menu.hit(point) {
                // `onHover` moves the cursor; a click picks the button.
                loaded.menu.cursor = index;
                if click {
                    loaded.menu.notice = None;
                    let destination = loaded.menu.selected();
                    self.open_destination(destination);
                }
            }
        }
        self.refresh();
    }

    fn button_up(&mut self, x: f64, y: f64) {
        let pressed = std::mem::take(&mut self.pressed);
        let k = self.k();
        let point = (x / k, y / k);
        match pressed {
            shell::Button::Close if shell::close_button().contains(point) => {
                self.close();
                return;
            }
            shell::Button::Help if shell::help_button().contains(point) => {
                self.help = match self.help {
                    Some(_) => None,
                    None => Some(Rect::new(0.0, 0.0, 0.0, 0.0)),
                };
            }
            shell::Button::None => self.pointer(x, y, true),
            _ => {}
        }
        self.refresh();
    }

    /// Ctrl+/Ctrl−/Ctrl+0 (macOS `applyZoom`, 6c8b2e63): one whole-pixel step or the default size from the
    /// top-left corner, as a browser zooms its page, pulled back inside the work area; nothing at a limit.
    fn zoom_by(&mut self, steps: Option<i8>) {
        let before = self.k();
        let zoom = stepped_zoom(self.window, (self.zoom, self.dragged), self.dual(), steps);
        let (old, dragged) = (self.zoom, self.dragged);
        (self.zoom, self.dragged) = (zoom, false);
        let k = self.k();
        if (k - before).abs() < 1e-9 {
            (self.zoom, self.dragged) = (old, dragged);
            return;
        }
        let (w, h) = shell::size(self.dual());
        let (w, h) = ((w * k).round() as i32, (h * k).round() as i32);
        let mut frame = RECT::default();
        let mut monitor = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        // SAFETY: plain queries about our own window.
        let known = unsafe {
            GetWindowRect(self.window, &mut frame) != 0
                && GetMonitorInfoW(
                    MonitorFromRect(&frame, MONITOR_DEFAULTTONEAREST),
                    &mut monitor,
                ) != 0
        };
        let area = monitor.rcWork;
        let at = known.then(|| POINT {
            x: frame.left.min(area.right - w).max(area.left),
            y: frame.top.min(area.bottom - h).max(area.top),
        });
        self.chrome = None;
        self.draw(at);
        self.remember_frame();
    }

    fn resized(&mut self, width: i32) {
        let zoom = zoom_for_width(self.window, width, self.dual());
        if (zoom - self.zoom).abs() > 1e-3 {
            self.zoom = zoom;
            self.refresh();
        }
    }
}

/// Windows' "Animation effects" setting; off is the reduce-motion choice.
pub(super) fn animations_on() -> bool {
    let mut animate = 1;
    // SAFETY: reads one BOOL setting.
    unsafe { SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, (&raw mut animate).cast(), 0) };
    animate != 0
}

/// The PC as it opened and the pictures it shows.
struct PcFiles {
    snapshot: pc::Snapshot,
    images: Vec<(String, Option<Image>)>,
}

/// The party screens' data and pictures, read again after the PC changed the party.
struct PartyFiles {
    members: Vec<party::Member>,
    details: Vec<summary::Data>,
    learning: Vec<Learning>,
    images: Vec<(String, Option<Image>)>,
}

/// The shop's and BP counters' item pictures, read on a worker.
fn shop_files(root: Option<&std::path::Path>) -> Vec<(String, Option<Image>)> {
    let Some(root) = root else {
        return Vec::new();
    };
    let catalog = pokeailday::items::catalog();
    let counters = [
        pokeailday::lounge::field::Counter::Items,
        pokeailday::lounge::field::Counter::TechnicalMachines,
    ];
    let mut wanted: Vec<&str> = pokeailday::shop::OFFERS.iter().map(|o| o.item).collect();
    wanted.extend(
        counters
            .iter()
            .flat_map(|&c| pokeailday::shop::bp_offers(c))
            .map(|o| o.0),
    );
    let mut sprites: Vec<String> = wanted
        .iter()
        .filter_map(|o| catalog.iter().find(|i| i.id == *o))
        .map(pokeailday::ui::shop::icon_path)
        .collect();
    sprites.sort();
    sprites.dedup();
    pokeailday::ui::shop::picture_names(&sprites)
        .into_iter()
        .map(|name| {
            let image = Image::load(&root.join(&name));
            (name, image)
        })
        .collect()
}

/// What the Lounge's loading worker read: the room, and the shop's pictures.
struct LoungeFiles {
    assets: Option<lounge::Assets>,
    shop: Vec<(String, Option<Image>)>,
}

/// Running shoes: Shift or Space held, in place of HGSS's B (`isRunHeld`).
fn running_held() -> bool {
    // SAFETY: reads the key state of this thread's input.
    unsafe { GetKeyState(i32::from(VK_SHIFT)) < 0 || GetKeyState(i32::from(VK_SPACE)) < 0 }
}

fn point(lparam: LPARAM) -> (f64, f64) {
    (f64::from(lparam as i16), f64::from((lparam >> 16) as i16))
}

unsafe extern "system" fn panel_proc(
    window: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    match message {
        WM_APP_PANEL_READY => {
            // SAFETY: the worker sent a `Box<Files>` and gave up ownership; it is taken only once borrowed.
            let taken = with_panel(|p| p.ready(*unsafe { Box::from_raw(lparam as *mut Files) }));
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_NCHITTEST => {
            let (x, y) = point(lparam);
            let hit = PANEL.with(|slot| {
                let guard = slot.try_borrow().ok()?;
                let p = guard.as_ref()?;
                Some(hit_test(
                    p.window,
                    (p.zoom, p.dragged),
                    p.dual(),
                    x as i32,
                    y as i32,
                ))
            });
            if let Some(hit) = hit {
                return hit as LRESULT;
            }
        }
        WM_SIZING => {
            // SAFETY: for WM_SIZING, lparam points at the window rectangle being dragged.
            let rect = unsafe { &mut *(lparam as *mut RECT) };
            let dual = PANEL.with(|slot| slot.try_borrow().ok()?.as_ref().map(Panel::dual));
            sizing(window, dual.unwrap_or(false), wparam as u32, rect, false);
            with_panel(|p| p.dragged = true);
            return 1;
        }
        WM_ENTERSIZEMOVE => {
            with_panel(|p| {
                // SAFETY: plain query about our own window.
                unsafe { GetWindowRect(p.window, &mut p.grabbed) };
            });
        }
        WM_EXITSIZEMOVE => {
            with_panel(|p| {
                let mut now = RECT::default();
                // SAFETY: plain query about our own window.
                unsafe { GetWindowRect(p.window, &mut now) };
                let edges = |r: &RECT| (r.left, r.top, r.right, r.bottom);
                // A click on the title bar moves nothing.
                if edges(&now) != edges(&p.grabbed) {
                    p.remember_frame();
                }
            });
        }
        WM_SIZE => {
            let width = (lparam & 0xFFFF) as i32;
            with_panel(|p| p.resized(width));
        }
        WM_KEYDOWN | WM_SYSKEYDOWN => {
            if with_panel(|p| p.key_down(wparam as u32)) && message == WM_KEYDOWN {
                return 0;
            }
        }
        WM_MOUSEMOVE => {
            let (x, y) = point(lparam);
            with_panel(|p| {
                if !p.tracking {
                    let mut track = TRACKMOUSEEVENT {
                        cbSize: size_of::<TRACKMOUSEEVENT>() as u32,
                        dwFlags: TME_LEAVE,
                        hwndTrack: p.window,
                        dwHoverTime: 0,
                    };
                    // SAFETY: asks for one WM_MOUSELEAVE on our own window.
                    p.tracking = unsafe { TrackMouseEvent(&mut track) } != 0;
                }
                p.pointer(x, y, false);
            });
            return 0;
        }
        WM_MOUSELEAVE => {
            with_panel(|p| {
                p.tracking = false;
                p.hovered = shell::Button::None;
                p.refresh();
            });
            return 0;
        }
        WM_LBUTTONDOWN => {
            with_panel(|p| {
                p.pressed = p.hovered;
                p.refresh();
            });
            // SAFETY: captures the mouse for our own window until the button is released.
            unsafe { SetCapture(window) };
            return 0;
        }
        WM_LBUTTONUP => {
            // SAFETY: releases the capture taken on button down.
            unsafe { ReleaseCapture() };
            let (x, y) = point(lparam);
            with_panel(|p| p.button_up(x, y));
            return 0;
        }
        WM_DPICHANGED => {
            // SAFETY: lparam points at the suggested rectangle for the new DPI.
            let rect = unsafe { &*(lparam as *const RECT) };
            // SAFETY: moves our own window; the borrow is not held across the call.
            unsafe {
                SetWindowPos(
                    window,
                    std::ptr::null_mut(),
                    rect.left,
                    rect.top,
                    rect.right - rect.left,
                    rect.bottom - rect.top,
                    SWP_NOZORDER | SWP_NOACTIVATE,
                )
            };
            with_panel(Panel::refresh);
            return 0;
        }
        // Perhaps back from the browser with the repository made or the app installed.
        WM_ACTIVATE if wparam & 0xFFFF != 0 => super::github::send(GitHubEvent::Returned),
        WM_TIMER if wparam == TIMER_RISE => {
            with_panel(Panel::rise_frame);
            return 0;
        }
        WM_TIMER if wparam == TIMER_LOUNGE => {
            with_panel(Panel::lounge_frame);
            return 0;
        }
        WM_TIMER if wparam == TIMER_PET_PAGE => {
            with_panel(|p| {
                if p.loaded.as_ref().is_some_and(|l| l.pet_page.is_some()) {
                    p.refresh();
                } else {
                    // SAFETY: a stray tick after the page closed.
                    unsafe { KillTimer(p.window, TIMER_PET_PAGE) };
                }
            });
            return 0;
        }
        WM_APP_PANEL_PET => {
            if !with_panel(|p| {
                if let Some(stage) = p.loaded.as_mut().and_then(|l| l.pet_page.as_mut()) {
                    stage.figure = None;
                    p.pet_page_after();
                }
            }) {
                // SAFETY: busy (a nested message): draw once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_LOUNGE => {
            // SAFETY: the worker sent a `Box<LoungeFiles>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let files = *unsafe { Box::from_raw(lparam as *mut LoungeFiles) };
                p.lounge_ready(files);
                p.refresh();
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_SHOP => {
            // SAFETY: the worker sent a `Box<Vec<(String, Option<Image>)>>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let files = *unsafe { Box::from_raw(lparam as *mut Vec<(String, Option<Image>)>) };
                p.menu_shop_ready(files);
                p.refresh();
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_UPDATE => {
            // SAFETY: the worker sent a `Box<settings::Update>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let update = *unsafe { Box::from_raw(lparam as *mut settings::Update) };
                // `app_update_shown`: Windows has no build number or in-app install, so the version and no flags.
                if let settings::Update::Available { version, .. } = &update {
                    super::record(pokeailday::analytics::Event::new(
                        "app_update_shown",
                        vec![
                            ("targetVersion", version.clone().into()),
                            ("required", false.into()),
                            ("canReplace", false.into()),
                        ],
                    ));
                }
                // The screen may have closed or the panel been rebuilt meanwhile: then the answer is dropped.
                let language = p.language;
                if let Some(loaded) = &mut p.loaded
                    && let Some(screen) = &mut loaded.settings
                {
                    screen.state.update = update;
                    screen.reveal(&loaded.fonts, language);
                    p.refresh();
                }
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_MOUSEWHEEL => {
            // One notch scrolls 40 points (`ScrollView`); only the settings scroll.
            let notches = f64::from((wparam >> 16) as u16 as i16) / 120.0;
            with_panel(|p| {
                let language = p.language;
                if let Some(loaded) = &mut p.loaded
                    && let Some(screen) = &mut loaded.settings
                {
                    screen.wheel(-notches * 40.0, &loaded.fonts, language);
                    p.refresh();
                }
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_PC => {
            with_panel(Panel::pc_frame);
            return 0;
        }
        WM_TIMER if wparam == TIMER_TRADE_SEQUENCE => {
            with_panel(Panel::trade_sequence_frame);
            return 0;
        }
        WM_APP_PANEL_TRADE_SEQUENCE => {
            // SAFETY: the worker sent a `Box<SequenceFiles>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let files = *unsafe { Box::from_raw(lparam as *mut SequenceFiles) };
                p.trade_sequence_ready(files);
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_TRADE => {
            if !with_panel(Panel::trade_after) {
                // SAFETY: busy (a nested message): draw once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_LINK_BATTLE => {
            if !with_panel(Panel::link_battle_after) {
                // SAFETY: busy (a nested message): draw once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_LINK_BATTLE_FILES => {
            // SAFETY: the worker sent a `Box<Vec<(String, Option<Image>)>>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let images = *unsafe { Box::from_raw(lparam as *mut Vec<(String, Option<Image>)>) };
                p.link_battle_ready(images);
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_TRADE_FILES => {
            // SAFETY: the worker sent a `Box<Vec<(String, Option<Image>)>>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let images = *unsafe { Box::from_raw(lparam as *mut Vec<(String, Option<Image>)>) };
                p.trade_ready(images);
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_PC | WM_APP_PANEL_PARTY => {
            // SAFETY: the worker sent a `Box<PcFiles>` or `Box<PartyFiles>` (by message) and gave up ownership;
            // taken once borrowed.
            let taken = with_panel(|p| {
                if message == WM_APP_PANEL_PC {
                    let files = *unsafe { Box::from_raw(lparam as *mut PcFiles) };
                    p.pc_ready(files);
                } else {
                    let files = *unsafe { Box::from_raw(lparam as *mut PartyFiles) };
                    p.party_ready(files);
                }
                p.refresh();
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_TIMER if wparam == TIMER_FLIP => {
            with_panel(Panel::flip_frame);
            return 0;
        }
        WM_TIMER if wparam == TIMER_TRANSITION => {
            with_panel(|p| {
                let done = p.loaded.as_ref().and_then(|l| l.transition).is_none_or(
                    |(start, _, trainer)| {
                        let total = if trainer {
                            transition::trainer::TOTAL
                        } else {
                            transition::TOTAL
                        };
                        start.elapsed().as_secs_f64() * fight::TICKS > f64::from(total)
                    },
                );
                if done {
                    // SAFETY: our own timer.
                    unsafe { KillTimer(p.window, TIMER_TRANSITION) };
                    let started = p.loaded.as_mut().and_then(|l| l.transition.take());
                    if started.is_some() {
                        p.start_battle();
                    }
                }
                p.refresh();
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_MOTION => {
            with_panel(|p| {
                // SAFETY: inspect only our own panel. Other windows may overlap it.
                let visible = unsafe { IsWindowVisible(p.window) != 0 && IsIconic(p.window) == 0 }
                    && super::with_app(|app| Some(app.display_on && !app.locked)).unwrap_or(false);
                let moving = p
                    .loaded
                    .as_mut()
                    .and_then(|l| l.battle.as_mut())
                    .is_some_and(|v| v.observe_motion(visible));
                if !moving {
                    // SAFETY: our own timer.
                    unsafe { KillTimer(p.window, TIMER_MOTION) };
                }
                p.refresh();
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_BATTLE => {
            with_panel(|p| {
                let action = p
                    .loaded
                    .as_mut()
                    .and_then(|l| l.battle.as_mut())
                    .and_then(fight::View::advance);
                p.battle_action(action);
                p.refresh();
            });
            return 0;
        }
        WM_APP_PANEL_NICKNAME => {
            // SAFETY: the worker sent a `Box<nickname::Files>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let files = *unsafe { Box::from_raw(lparam as *mut nickname::Files) };
                if let Some(flow) = p.loaded.as_mut().and_then(|l| l.nickname.as_mut()) {
                    flow.ready(files);
                }
                p.refresh();
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_EVOLUTION => {
            // SAFETY: the worker sent a `Box<evolve::Files>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let files = *unsafe { Box::from_raw(lparam as *mut evolve::Files) };
                let now = p.clock.elapsed().as_secs_f64();
                if let Some(scene) = p.loaded.as_mut().and_then(|l| l.evolution.as_mut()) {
                    scene.ready(files, now);
                }
                p.evolution_timer();
                p.refresh();
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_APP_PANEL_HATCH => {
            // SAFETY: the worker sent a `Box<HatchFiles>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let (images, timeline) = *unsafe { Box::from_raw(lparam as *mut HatchFiles) };
                let now = p.clock.elapsed().as_secs_f64();
                if let Some(scene) = p.loaded.as_mut().and_then(|l| l.hatch.as_mut()) {
                    scene.ready(Assets::preloaded(images), timeline, !animations_on(), now);
                }
                p.hatch_timer();
                p.refresh();
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_TIMER if wparam == TIMER_HATCH => {
            with_panel(|p| {
                let now = p.clock.elapsed().as_secs_f64();
                if let Some(scene) = p.loaded.as_mut().and_then(|l| l.hatch.as_mut()) {
                    scene.advance(now);
                }
                p.hatch_timer();
                p.refresh();
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_EVOLUTION => {
            with_panel(|p| {
                let now = p.clock.elapsed().as_secs_f64();
                let event = p
                    .loaded
                    .as_mut()
                    .and_then(|l| l.evolution.as_mut())
                    .and_then(|s| s.advance(now));
                p.evolution_event(event);
                p.refresh();
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_NICKNAME => {
            with_panel(|p| {
                let now = p.clock.elapsed().as_secs_f64();
                let korean = p.korean;
                let outcome = p
                    .loaded
                    .as_mut()
                    .and_then(|l| l.nickname.as_mut())
                    .and_then(|f| f.tick(now, korean));
                p.nickname_outcome(outcome);
                p.refresh();
            });
            return 0;
        }
        WM_CHAR => {
            if with_panel(|p| p.char_typed(wparam as u32)) {
                return 0;
            }
        }
        WM_APP_PANEL_ART => {
            // SAFETY: the worker sent a `Box<fight::Fetched>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                p.art_ready(*unsafe { Box::from_raw(lparam as *mut fight::Fetched) })
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_TIMER if wparam == TIMER_FIELD => {
            with_panel(|p| {
                let now = p.clock.elapsed().as_secs_f64();
                p.gains.retain(|g| now - g < 1.0);
                p.refresh();
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_RED_REWARD => {
            with_panel(|p| {
                p.red_reward_timer();
                p.draw(None);
            });
            return 0;
        }
        WM_APP_PANEL_RED_REWARD => {
            // SAFETY: the worker sent a `Box<RedRewardFiles>` and gave up ownership; taken once borrowed.
            let taken = with_panel(|p| {
                let files = *unsafe { Box::from_raw(lparam as *mut RedRewardFiles) };
                p.red_reward_ready(files);
                p.refresh();
            });
            if !taken {
                // SAFETY: busy (a nested message): handle it once the current handler returns.
                unsafe { PostMessageW(window, message, wparam, lparam) };
            }
            return 0;
        }
        WM_TIMER if wparam == TIMER_AWARD => {
            with_panel(|p| {
                p.award_timer();
                p.draw(None);
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_PULSE => {
            with_panel(|p| {
                p.pulse.1 += 1;
                let beat = p.pulse.1;
                if let Some(loaded) = &mut p.loaded {
                    match loaded
                        .battle
                        .as_mut()
                        .and_then(|b| b.party.as_mut())
                        .and_then(|s| s.select.as_mut())
                    {
                        Some((_, select)) => select.step = [0.0, 1.0, 2.0, 1.0][beat % 4],
                        None => loaded.party.bounce_up = !loaded.party.bounce_up,
                    }
                }
                p.refresh();
            });
            return 0;
        }
        WM_TIMER if wparam == TIMER_BOUNCE => {
            with_panel(|p| {
                if let Some(loaded) = &mut p.loaded {
                    loaded.party.bounce_up = !loaded.party.bounce_up;
                }
                p.refresh();
            });
            return 0;
        }
        WM_CLOSE => {
            with_panel(Panel::close);
            return 0;
        }
        _ => {}
    }
    // SAFETY: default handling for everything else.
    unsafe { DefWindowProcW(window, message, wparam, lparam) }
}

/// Each member's name and the name of what it holds, for `HeldItemPanel`.
fn held_names(
    pokemon: &[PartyPokemon],
    party: &party::Party,
    language: Language,
) -> Vec<(String, Option<String>)> {
    let catalog = pokeailday::items::catalog();
    party
        .members
        .iter()
        .zip(pokemon)
        .map(|(m, p)| {
            let held = p
                .held_item
                .as_deref()
                .and_then(|h| pokeailday::items::held(&catalog, h));
            (m.name.clone(), held.map(|i| i.name(language).to_owned()))
        })
        .collect()
}

/// What a key or click on the meadow asks for.
/// What `confirm` asks.
#[derive(Clone, PartialEq, Eq, Debug)]
enum Ask {
    /// The badge case's battle, asked before it starts.
    Challenge(pokeailday::adventure::Command),
    Forfeit,
    Penalty,
    /// 기권하시겠습니까? during a nearby battle.
    LinkForfeit,
    /// 데이터 초기화, asked twice (spec 2026-12-21-local-data-reset).
    Reset,
    ResetFinal,
}

/// `isRewardHome` with nothing else waiting on the player: the main menu is all the panel shows.
fn at_home(l: &Loaded) -> bool {
    l.lounge.is_none() && nothing_over(l)
}

/// No screen is up over the menu or the Lounge's field.
fn nothing_over(l: &Loaded) -> bool {
    !(l.hatch.is_some()
        || l.in_party
        || l.in_card
        || l.in_badges
        || l.in_bag
        || l.confirm.is_some()
        || l.transition.is_some()
        || l.recovery.is_some()
        || l.held.is_some()
        || l.field.is_some()
        || l.battle.is_some()
        || l.learn.is_some()
        || !l.notice.is_empty()
        || l.nickname.is_some()
        || l.evolution.is_some()
        || l.relearner.is_some()
        || l.machine.is_some()
        || l.stone.is_some()
        || l.shop.is_some()
        || l.trade.is_some()
        || l.award.is_some()
        || l.link_battle.is_some()
        || l.trade_sequence.is_some()
        || l.communication.is_some()
        || l.pc.is_some()
        || l.settings.is_some()
        || l.pet_page.is_some())
}

/// The Pet page with what it last read from the app: the settings, whether there is a Pokémon, where the figure
/// stands and the figure drawn for that facing and size.
struct PetStage {
    page: PetPage,
    display: pokeailday::save::Display,
    has_pet: bool,
    pose: StagePose,
    figure: Option<(FigureKey, Image)>,
    ticking: bool,
}

type FigureKey = (Option<bool>, u64, pokeailday::save::Display);

/// The app changed the pet's settings (a menu, a shortcut): the Pet page shows them once the panel is free.
pub(super) fn pet_display_changed() {
    let window = PANEL_WINDOW.load(std::sync::atomic::Ordering::Relaxed);
    if window != 0 {
        // SAFETY: a post to our own panel window.
        unsafe { PostMessageW(window as HWND, WM_APP_PANEL_PET, 0, 0) };
    }
}

/// The badge case's command with the clock read now: the question may have waited across a slot's end.
fn restamped(command: pokeailday::adventure::Command) -> pokeailday::adventure::Command {
    use pokeailday::adventure::Command;
    let clock = super::local_clock();
    let at = (clock.weekday, clock.hour);
    match command {
        Command::RematchGym(badge, _) => Command::RematchGym(badge, at),
        Command::RematchJohtoGym(badge, _) => Command::RematchJohtoGym(badge, at),
        Command::StartJohtoBoss(boss, _) => Command::StartJohtoBoss(boss, clock.week_start()),
        other => other,
    }
}

enum FieldOutcome {
    Menu,
    Member(usize),
    Battle,
}

/// The waiting party in three columns, ↓ from the last row to 돌아가기; the question's answers.
fn field_key(view: &mut FieldView, key: Key, count: usize, asking: bool) -> Option<FieldOutcome> {
    if matches!(key, Key::Cancel | Key::Back) {
        return Some(FieldOutcome::Menu);
    }
    if asking {
        match key {
            Key::Up | Key::Down => view.answer = 1 - view.answer.min(1),
            Key::Confirm if view.answer == 0 => return Some(FieldOutcome::Battle),
            Key::Confirm => return Some(FieldOutcome::Menu),
            _ => {}
        }
        return None;
    }
    let back = count;
    match key {
        Key::Confirm if view.cursor >= back => return Some(FieldOutcome::Menu),
        Key::Confirm => return Some(FieldOutcome::Member(view.cursor)),
        Key::Left if view.cursor < back && view.cursor > 0 => view.cursor -= 1,
        Key::Right if view.cursor + 1 < back => view.cursor += 1,
        Key::Up if view.cursor >= back => view.cursor = back.saturating_sub(1),
        Key::Up if view.cursor >= 3 => view.cursor -= 3,
        Key::Down if view.cursor < back && view.cursor + 3 < back => view.cursor += 3,
        Key::Down => view.cursor = back,
        _ => {}
    }
    None
}

fn field_pointer(
    view: &mut FieldView,
    point: (f64, f64),
    click: bool,
    count: usize,
    asking: bool,
    fonts: &pokeailday::ui::text::Fonts,
    language: Language,
) -> Option<FieldOutcome> {
    if asking {
        let answer = (0..2).find(|&i| field_wait::answer_rect(i).contains(point))?;
        view.answer = answer;
        return if click {
            field_key(view, Key::Confirm, count, true)
        } else {
            None
        };
    }
    let hit = (0..count)
        .find(|&i| field_wait::slot_rect(i).contains(point))
        .or_else(|| {
            field_wait::back_rect(fonts, language)
                .contains(point)
                .then_some(count)
        })?;
    view.cursor = hit;
    if click {
        field_key(view, Key::Confirm, count, false)
    } else {
        None
    }
}

/// The hour of day with minutes, on the PC's clock (`WildWaitSky.hour(of:)`).
fn local_hour() -> f64 {
    let mut now = windows_sys::Win32::Foundation::SYSTEMTIME::default();
    // SAFETY: fills a struct we own.
    unsafe { windows_sys::Win32::System::SystemInformation::GetLocalTime(&mut now) };
    f64::from(now.wHour) + f64::from(now.wMinute) / 60.0 + f64::from(now.wSecond) / 3_600.0
}

/// The pet window's word on the gauge: a gain while the meadow shows sends leaves into the bush.
pub(super) fn encounter(gauge: Gauge) {
    with_panel(|p| {
        let now = p.clock.elapsed().as_secs_f64();
        if gauge.progress > p.gauge.progress {
            p.gains.retain(|g| now - g < 1.0);
            p.gains.push(now);
        }
        p.gauge = gauge;
        if p.loaded.as_ref().is_some_and(|l| l.field.is_some()) {
            p.refresh();
        }
    });
}

/// Reads the hatch scene's pictures and timeline on a worker and posts them as a `Box<HatchFiles>`; `sprite` is the
/// baby's front sheet, cropped to its first 80 × 80 pose.
fn fetch_hatch(window: usize, sprite: String) {
    std::thread::spawn(move || {
        let Some(root) = resource_root() else {
            return;
        };
        let mut images: Vec<(String, Option<Image>)> = egg_hatch::files()
            .into_iter()
            .map(|n| {
                let image = fight::read(&root, &n);
                (n, image)
            })
            .collect();
        let front = fight::read(&root, &sprite).map(|i| i.crop(0, 0, 80, 80));
        images.push((sprite, front));
        let timeline = pokeailday::assets::read(root.join(egg_hatch::TIMELINE))
            .ok()
            .and_then(|b| egg_hatch::Timeline::parse(&b));
        let files: *mut HatchFiles = Box::into_raw(Box::new((images, timeline)));
        // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
        unsafe {
            if PostMessageW(window as HWND, WM_APP_PANEL_HATCH, 0, files as isize) == 0 {
                drop(Box::from_raw(files));
            }
        }
    });
}
