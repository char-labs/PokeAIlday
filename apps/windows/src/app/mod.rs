//! The Win32 shell: one layered pet window, a tray icon and the transcript thread.
//! The UI thread sleeps in `GetMessageW`; at rest it has no timer at all. See the efficiency rules in
//! docs/specs/2026-12-06-windows-app.md.

mod analytics;
mod crash;
mod evolve;
mod export;
mod fight;
mod github;
mod link_battle;
mod net;
mod nickname;
mod panel;
mod procs;
mod saver;
mod starter;
mod toast;
mod trade;
mod watch;

use pokeailday::growth::Pet;
use pokeailday::l10n::Language;
use pokeailday::lounge::field::Counter;
use pokeailday::nameplate;
use pokeailday::pokemon::{Catalog, PartyPokemon};
use pokeailday::save::{GameSave, SaveStore};
use pokeailday::sprite::{self, Bitmap};
use pokeailday::ui::trainer_card;
use pokeailday::usage::Provider;
use pokeailday::walk::{self, MINIMUM_FOOTHOLD_HEIGHT, Walker};
use pokeailday::{pet_layout, pet_surface};
use std::cell::RefCell;
use std::ffi::OsStr;
use std::os::windows::ffi::OsStrExt;
use std::path::PathBuf;
use windows_sys::Win32::Foundation::{
    ERROR_ALREADY_EXISTS, FILETIME, GetLastError, HANDLE, HWND, LPARAM, LRESULT, POINT, RECT, SIZE,
    WAIT_OBJECT_0, WPARAM,
};
use windows_sys::Win32::Globalization::GetUserDefaultUILanguage;
use windows_sys::Win32::Graphics::Dwm::{
    DWMWA_CLOAKED, DWMWA_EXTENDED_FRAME_BOUNDS, DwmGetWindowAttribute,
};
use windows_sys::Win32::Graphics::Gdi::{
    AC_SRC_ALPHA, AC_SRC_OVER, BI_RGB, BITMAPINFO, BITMAPINFOHEADER, BLENDFUNCTION, CreateBitmap,
    CreateCompatibleDC, CreateDIBSection, DIB_RGB_COLORS, DeleteDC, DeleteObject, GetDC,
    GetDeviceCaps, GetMonitorInfoW, LOGPIXELSX, MONITOR_DEFAULTTONEAREST, MONITOR_DEFAULTTONULL,
    MONITORINFO, MonitorFromPoint, MonitorFromWindow, ReleaseDC, SelectObject,
};
use windows_sys::Win32::Storage::FileSystem::{
    FileTimeToLocalFileTime, GetFileVersionInfoSizeW, GetFileVersionInfoW, VS_FIXEDFILEINFO,
    VerQueryValueW,
};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::System::LibraryLoader::GetProcAddress;
use windows_sys::Win32::System::Power::{
    HPOWERNOTIFY, POWERBROADCAST_SETTING, RegisterPowerSettingNotification,
    UnregisterPowerSettingNotification,
};
use windows_sys::Win32::System::RemoteDesktop::{
    NOTIFY_FOR_THIS_SESSION, WTSRegisterSessionNotification, WTSUnRegisterSessionNotification,
};
use windows_sys::Win32::System::SystemServices::{
    GUID_ACDC_POWER_SOURCE, GUID_CONSOLE_DISPLAY_STATE, GUID_POWER_SAVING_STATUS,
};
use windows_sys::Win32::System::Threading::{
    CreateMutexW, GetCurrentProcessId, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION,
    PROCESS_SYNCHRONIZE, QueryFullProcessImageNameW, WaitForSingleObject,
};
use windows_sys::Win32::UI::Accessibility::{HWINEVENTHOOK, SetWinEventHook, UnhookWinEvent};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::DragDetect;
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{GetLastInputInfo, LASTINPUTINFO};
use windows_sys::Win32::UI::Shell::{
    NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NIM_MODIFY, NOTIFYICONDATAW,
    Shell_NotifyIconW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;
use windows_sys::core::GUID;

pub(crate) const WM_APP_USAGE: u32 = WM_APP + 1;
const WM_APP_TRAY: u32 = WM_APP + 2;
/// `NIN_BALLOONUSERCLICK` (WM_USER + 5): the tray's notice was clicked.
const NIN_BALLOONUSERCLICK: u32 = 0x0405;
const WM_APP_SHOW: u32 = WM_APP + 3;
/// Ctrl+Q from the game panel.
pub(crate) const WM_APP_SHORTCUT: u32 = WM_APP + 4;
/// A worker read the lead's new pictures (`Box<PetArt>`).
const WM_APP_PET_ART: u32 = WM_APP + 5;
/// Another window came to the front (`EVENT_SYSTEM_FOREGROUND`).
const WM_APP_FOREGROUND: u32 = WM_APP + 6;
/// A trade notice was clicked: open the panel (outside the `APP` borrow), which comes back to the trade.
const WM_APP_OPEN_PANEL: u32 = WM_APP + 18;
/// A scheduled toast was clicked: wparam is its `notices::Click` number.
const WM_APP_TOAST: u32 = WM_APP + 20;

const TIMER_DANCE: usize = 1;
const TIMER_SAVE: usize = 3;
const TIMER_WALK: usize = 4;
/// Samples the front desktop app's use every 2 s, only while a supported one is in front (macOS polls always).
const TIMER_DESKTOP: usize = 5;
const DESKTOP_SAMPLE_MS: u32 = 2_000;
/// One shot at the end of the encounter cooldown, only while a full gauge waits for it.
const TIMER_ENCOUNTER: usize = 9;
/// macOS steps walking 30 times a second; on battery or energy saver only a fall finishes, at half that.
const WALK_FRAME_MS: u32 = 33;
const WALK_FRAME_SAVER_MS: u32 = 66;
/// Other windows are listed again this often while the pet walks (`refreshVisibleWindows`).
const WINDOW_LOOKUP_S: f64 = 0.25;

/// Progress is written at most this often, and on exit, so streaming replies do not keep the disk busy.
const SAVE_AFTER_MS: u32 = 30_000;
// The dance is a two-step pixel hop on macOS's 0.36 s beat: up for half the beat, down for the other half.
// Each step moves the window once, and a move costs kernel and compositor time (VM measurement 2026-12-08:
// a smooth 15-moves-a-second bob took 2.6% of a core, mostly kernel), so only the two positions are used.
/// `desktopPetSprite` redraws at 30 Hz while dancing; half that on battery or energy saver.
const DANCE_FRAME_MS: u32 = 33;
const DANCE_FRAME_SAVER_MS: u32 = 66;
const MENU_TOGGLE: usize = 1;
const MENU_QUIT: usize = 2;
const MENU_PIN: usize = 3;
const MENU_MINI: usize = 4;
const MENU_NAME: usize = 5;
const MENU_EXPERIENCE: usize = 6;
const MENU_LARGER: usize = 7;
const MENU_SMALLER: usize = 8;
/// "게임 열기" in the tray menu.
const MENU_OPEN: usize = 9;
const MENU_GITHUB: usize = 10;
const MENU_AWARD: usize = 11;
/// A separator line in `show_menu`.
const MENU_SEPARATOR: usize = 0;

const CLASS_NAME: &str = "PokeAIldayPet";
/// Energy saver on Windows 11 24H2 and later, which replaces `GUID_POWER_SAVING_STATUS` (not in windows-sys yet).
const GUID_ENERGY_SAVER_STATUS: GUID = GUID::from_u128(0x550e8400_e29b_41d4_a716_446655440000);
const STARTERS: [(&str, &str, u32); 6] = [
    ("Bulbasaur", "이상해씨", 1),
    ("Charmander", "파이리", 4),
    ("Squirtle", "꼬부기", 7),
    ("Chikorita", "치코리타", 152),
    ("Cyndaquil", "브케인", 155),
    ("Totodile", "리아코", 158),
];

pub(crate) fn wide(text: impl AsRef<OsStr>) -> Vec<u16> {
    text.as_ref().encode_wide().chain(Some(0)).collect()
}

#[derive(Clone, Copy)]
struct Text {
    korean: bool,
    /// Windows' UI language is Korean: what 시스템 언어 resolves to.
    system_korean: bool,
}

impl Text {
    fn pick(&self, ko: &'static str, en: &'static str) -> &'static str {
        if self.korean { ko } else { en }
    }
}

struct App {
    window: HWND,
    text: Text,
    /// What the tray already announced this run (`GameNotificationCoordinator`'s ledger).
    notices: pokeailday::notices::Ledger,
    /// The rematch toasts last handed to Windows: whether any, and in which language (None until the first).
    rematch_toasts: Option<(bool, bool, pokeailday::l10n::Language)>,
    /// Nearby trade: kept while the panel is hidden, ended when its screen closes.
    trade: trade::Runtime,
    /// Nearby battle: kept while the panel is hidden, ended when its screens close.
    link_battle: link_battle::Runtime,
    saver: saver::Saver,
    /// What the GitHub profile pet's worker was last told, so only a change is sent.
    github: Option<GitHubPet>,
    award: Option<export::Job>,
    /// The Pokémon the desktop picture shows: when the first one faints or is healed, another picture is read.
    lead: Option<String>,
    /// `app_quit`'s reason, set by the way out taken.
    quit_reason: Option<&'static str>,
    game: GameSave,
    dirty: bool,
    analytics: analytics::Analytics,
    /// The save as the last change left it, for the next change's events (`AnalyticsTransition`).
    seen: pokeailday::analytics::transition::Snapshot,
    /// `AnalyticsDisplayTracker`.
    display: pokeailday::analytics::display::Tracker,
    /// The lead's species and Dex number, so token growth does not load the catalog for every credit.
    lead_dex: Option<(String, u32)>,
    /// The lead's species and ability slot with its `encounter_lure`, cached for the same reason.
    lead_lure: Option<(String, u8, (i64, i64))>,
    lead_facts: Option<LeadFacts>,
    picture: Option<Bitmap>,
    /// Points per art pixel of `picture` before the pet's scale (`pet_layout::design`).
    design: f64,
    /// Reuse one icon for the lead. Explorer reads it after Shell_NotifyIconW returns, so even
    /// when the picture changes we keep the previous icon until the next notification or exit.
    balloon_icon: HICON,
    balloon_icon_side: u32,
    /// "미니 펫": the species' menu icon (`PokemonMenuIcons/menu-<dex>.png`).
    mini_icon: Option<Bitmap>,
    /// The name as Galmuri9 pixel art, made at launch and when the lead changes; the font is not kept.
    name: Option<Bitmap>,
    /// `PokemonDisplayName.name(of:)` of the lead, for the tray tip.
    label: String,
    /// `HGSSFieldExclamation`, the 기절 plate's label and "오잉..?" (font pixels), read with the pictures.
    alerts: Alerts,
    /// The EXP bar's fill in bar pixels as last drawn, so new tokens redraw only when it moves.
    drawn_fill: Option<u32>,
    /// The alert last drawn, so new tokens redraw only when it changes.
    drawn_alert: AlertKind,
    /// The window's top-left corner when the pet is standing on the ground.
    rest: POINT,
    dancing: bool,
    dance_frame_ms: u32,
    /// Any agent session works (the transcript thread's report).
    working: bool,
    /// Claude Desktop is in front and in use: the pet dances as for confirmed work (macOS `desktopAppActive`).
    desktop_working: bool,
    desktop: pokeailday::activity::DesktopActivity,
    /// The supported app in front, sampled by `TIMER_DESKTOP`.
    front_app: Option<String>,
    /// Desktop seconds waiting for the next save batch (`desktopEncounterSeconds`).
    desktop_seconds: u32,
    foreground_hook: HWINEVENTHOOK,
    shown: bool,
    display_on: bool,
    locked: bool,
    dragging: bool,
    energy_saver: bool,
    battery_saver: bool,
    on_battery: bool,
    taskbar_created: u32,
    power: Vec<HPOWERNOTIFY>,
    /// Walking ("펫 고정" off); `None` while pinned.
    walker: Option<Walker>,
    /// The visible picture inside the window, with the 2 px of air under the feet.
    body: Option<walk::Rect>,
    /// The walking timer's interval, 0 when it is off.
    walk_frame_ms: u32,
    clock: std::time::Instant,
    last_step: f64,
    last_lookup: f64,
    windows: Vec<walk::Target>,
    /// The walking direction the picture was drawn for.
    facing: Option<bool>,
    /// The last walking frame drew a jump's squash.
    squashed: bool,
}

thread_local! {
    static APP: RefCell<Option<App>> = const { RefCell::new(None) };
}

/// `--after <pid>`: a reset's new process starts once the old one has ended.
const AFTER_ARGUMENT: &str = "--after";

/// Waits, at most 30 s, for the process named after `AFTER_ARGUMENT`.
fn wait_for_previous() {
    let mut args = std::env::args().skip_while(|a| a != AFTER_ARGUMENT).skip(1);
    let Some(pid) = args.next().and_then(|p| p.parse().ok()) else {
        return;
    };
    // SAFETY: a handle only to wait on; closed here. A process already gone opens as null.
    unsafe {
        let process = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
        if !process.is_null() {
            WaitForSingleObject(process, 30_000);
            windows_sys::Win32::Foundation::CloseHandle(process);
        }
    }
}

/// Whether the pet behind `running` is an older version than this exe and has now quit, so this one can start: a
/// downloaded update is opened while the old pet is still on the desktop. The old one closes the normal way and saves.
fn replaced_older(running: HWND) -> bool {
    let mut pid = 0;
    // SAFETY: plain queries on a window that may be gone; the process handle is closed here.
    unsafe {
        GetWindowThreadProcessId(running, &mut pid);
        let process = OpenProcess(
            PROCESS_SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION,
            0,
            pid,
        );
        if process.is_null() {
            return false;
        }
        let mut path = [0u16; 1024];
        let mut length = path.len() as u32 - 1;
        let older = QueryFullProcessImageNameW(process, 0, path.as_mut_ptr(), &mut length) != 0
            && file_version(&path).is_some_and(|theirs| {
                pokeailday::update::newer(env!("CARGO_PKG_VERSION"), &theirs) == Some(true)
            });
        let ended = older
            && PostMessageW(running, WM_CLOSE, 0, 0) != 0
            && WaitForSingleObject(process, 30_000) == WAIT_OBJECT_0;
        windows_sys::Win32::Foundation::CloseHandle(process);
        ended
    }
}

/// The version resource (`build.rs`) of the exe at `path`, a NUL-terminated string, as `1.0.0`.
fn file_version(path: &[u16]) -> Option<String> {
    // SAFETY: the buffer has the size Windows asked for; the queried block lies inside it and is copied out.
    unsafe {
        let size = GetFileVersionInfoSizeW(path.as_ptr(), std::ptr::null_mut());
        let mut data = vec![0u8; size as usize];
        if size == 0 || GetFileVersionInfoW(path.as_ptr(), 0, size, data.as_mut_ptr().cast()) == 0 {
            return None;
        }
        let (mut info, mut length) = (std::ptr::null_mut(), 0);
        let root = wide("\\");
        if VerQueryValueW(data.as_ptr().cast(), root.as_ptr(), &mut info, &mut length) == 0
            || (length as usize) < size_of::<VS_FIXEDFILEINFO>()
        {
            return None;
        }
        let info = info.cast::<VS_FIXEDFILEINFO>().read_unaligned();
        let (ms, ls) = (info.dwFileVersionMS, info.dwFileVersionLS);
        Some(format!("{}.{}.{}", ms >> 16, ms & 0xffff, ls >> 16))
    }
}

fn save_folder() -> Option<PathBuf> {
    let app_data = std::env::var_os("APPDATA").map(PathBuf::from)?;
    Some(app_data.join("PokeAIlday").join("local-v1"))
}

/// The icon file the toasts' header shows.
fn toast_icon() -> Option<PathBuf> {
    if cfg!(feature = "bundled") {
        // Nothing lies beside the single-file download; `toast::worker` writes the icon here.
        return Some(save_folder()?.parent()?.join("app.ico"));
    }
    Some(std::env::current_exe().ok()?.parent()?.join("app.ico"))
}

/// `agentFolderProperties`: whether this PC has records of `provider`. Yes or no only; no path leaves the app.
fn agent_found(provider: Provider) -> bool {
    watch::known_homes().contains(&provider)
        || watched_folders().iter().any(|f| {
            matches!(f.kind, watch::Kind::Transcripts(p) if p == provider)
                && (f.path.ends_with("projects") || f.path.ends_with("sessions"))
                && f.path.is_dir()
        })
}

pub fn run() {
    wait_for_previous();
    let quit = std::env::args().any(|a| a == "--quit");
    let clicked = std::env::args().find_map(|a| pokeailday::notices::Click::from_url(&a));
    let class = wide(CLASS_NAME);
    // SAFETY: the mutex lives for the process; the OS closes it on exit.
    unsafe {
        CreateMutexW(
            std::ptr::null(),
            0,
            wide("Local\\PokeAIlday.Windows").as_ptr(),
        );
        if GetLastError() == ERROR_ALREADY_EXISTS || quit {
            let mut running = FindWindowW(class.as_ptr(), std::ptr::null());
            if let Some(click) = clicked.filter(|_| !running.is_null() && !quit) {
                // The click made this process the foreground one; the running app opens its panel instead.
                AllowSetForegroundWindow(ASFW_ANY);
                PostMessageW(running, WM_APP_TOAST, click.number(), 0);
                return;
            }
            if running.is_null() {
                // Still choosing a starter: the desktop briefcase answers instead.
                running = FindWindowW(wide(starter::INVITE_CLASS).as_ptr(), std::ptr::null());
            }
            if quit || running.is_null() || !replaced_older(running) {
                if !running.is_null() {
                    PostMessageW(running, if quit { WM_CLOSE } else { WM_APP_SHOW }, 0, 0);
                }
                return;
            }
        }
    }

    let system_korean = unsafe { GetUserDefaultUILanguage() } & 0x3ff == 0x12;
    let mut text = Text {
        korean: system_korean,
        system_korean,
    };
    let Some(folder) = save_folder() else {
        return;
    };
    let store = SaveStore::new(&folder);
    let loaded = store.load_reporting();
    let from_backup = loaded.as_ref().is_some_and(|(_, backup)| *backup);
    let mut game = loaded.map(|(game, _)| game).unwrap_or_default();
    text.korean = game.display.language.korean(system_korean);
    let analytics =
        analytics::Analytics::start(std::env::var_os("LOCALAPPDATA").map(PathBuf::from));
    // `assignAnalyticsProfileIfNeeded`: before the starter, so a first launch is a new adventure.
    let mut dirty = game.analytics.assign_profile(
        game.pet.is_some(),
        game.party.first().map(|m| m.id.as_str()),
    );
    let fresh = game.pet.is_none();
    let before_starter = pokeailday::analytics::transition::Snapshot::of(&game);
    if game.pet.is_none() {
        let Some((species, trainer)) = choose_starter(&text) else {
            return;
        };
        game.pet = Some(Pet::starter(&species));
        game.encounter.starter_region =
            pokeailday::adventure::starter_region(&species).map(str::to_owned);
        game.trainer = trainer;
        game.adventure_started_at = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .ok()
            .and_then(|d| i64::try_from(d.as_secs()).ok());
        dirty = true;
    }
    let species = game
        .pet
        .as_ref()
        .map(|p| p.species.clone())
        .unwrap_or_default();
    if let Some(pet) = &mut game.pet {
        dirty |= pet.normalize();
        if game.party.is_empty() {
            let catalog = Catalog::load();
            let seed = random_seed();
            game.party.extend(PartyPokemon::new(
                &catalog,
                &species,
                pet.level,
                pokeailday::analytics::new_uuid(),
                seed,
            ));
            dirty = true;
        }
    }
    analytics.pet_settings(pokeailday::analytics::PetSettings::of(&game.display));
    analytics.github_status(github::analytics_status());
    if let Some(profile) = &game.analytics.profile {
        analytics.identify(profile);
    }
    let result = if from_backup {
        "recoveredFromBackup"
    } else {
        "ok"
    };
    let mut launch = vec![pokeailday::analytics::Event::new(
        "startup_result",
        vec![
            ("claudeCodeFound", agent_found(Provider::Claude).into()),
            ("codexFound", agent_found(Provider::Codex).into()),
            ("result", result.into()),
            ("firstUIPending", game.analytics.first_ui_pending().into()),
            ("kantoBadgeCount", game.encounter.badges.clamp(0, 8).into()),
        ],
    )];
    let now = unix_now();
    if fresh {
        launch.extend(pokeailday::analytics::transition::events(
            &before_starter,
            &mut game,
            Default::default(),
            now,
        ));
    }
    let guides = launch.iter().any(|e| e.name == "starter_selected");
    game.display.first_activity_pending |= guides;
    let badges = game.encounter.badges.clamp(0, 8) as u32;
    launch.extend(pokeailday::analytics::transition::badge_events(
        &mut game.analytics,
        badges,
        None,
    ));
    let bosses = pokeailday::analytics::transition::cleared_bosses(&game);
    launch.extend(pokeailday::analytics::transition::boss_events(
        &mut game.analytics,
        &bosses,
        None,
    ));
    launch.extend(game.analytics.take_completed_growth(now));
    dirty |= launch.len() > 1;
    for event in launch {
        analytics.record(event);
    }
    let species = game.lead_growth().map_or(species, |g| g.species.clone());
    let lead = game.lead();
    let nickname = lead.and_then(|p| p.nickname.clone());
    let shiny = lead.is_some_and(|p| p.shiny);
    let form = lead.and_then(|p| p.unown_form.clone());
    let lead = lead.map(|p| p.id.clone());
    let PetArt {
        picture,
        design,
        mini_icon,
        name,
        label,
        alerts,
    } = pet_art(&species, nickname, text.korean, shiny, form);

    // SAFETY: standard window creation; the window procedure only touches APP through try_borrow_mut.
    unsafe {
        let instance = GetModuleHandleW(std::ptr::null());
        let class_info = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: instance,
            lpszClassName: class.as_ptr(),
            hCursor: LoadCursorW(std::ptr::null_mut(), IDC_HAND),
            hIcon: app_icon(false),
            ..Default::default()
        };
        RegisterClassW(&class_info);
        let window = CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE,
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
        );
        if window.is_null() {
            return;
        }
        let mut app = App {
            window,
            text,
            notices: pokeailday::notices::Ledger::default(),
            rematch_toasts: None,
            trade: trade::Runtime::default(),
            link_battle: link_battle::Runtime::default(),
            saver: saver::Saver::start(store, analytics.clone()),
            quit_reason: None,
            github: None,
            award: None,
            lead,
            seen: pokeailday::analytics::transition::Snapshot::of(&game),
            display: pokeailday::analytics::display::Tracker::new(&game),
            game,
            dirty,
            analytics,
            lead_dex: None,
            lead_lure: None,
            lead_facts: None,
            picture,
            design,
            balloon_icon: std::ptr::null_mut(),
            balloon_icon_side: 0,
            mini_icon,
            name,
            label,
            alerts,
            drawn_fill: None,
            drawn_alert: AlertKind::None,
            rest: POINT { x: 0, y: 0 },
            dancing: false,
            dance_frame_ms: DANCE_FRAME_MS,
            working: false,
            desktop_working: false,
            desktop: Default::default(),
            front_app: None,
            desktop_seconds: 0,
            foreground_hook: std::ptr::null_mut(),
            shown: true,
            display_on: true,
            locked: false,
            dragging: false,
            energy_saver: false,
            battery_saver: false,
            on_battery: false,
            taskbar_created: RegisterWindowMessageW(wide("TaskbarCreated").as_ptr()),
            power: Vec::new(),
            walker: None,
            body: None,
            walk_frame_ms: 0,
            clock: std::time::Instant::now(),
            last_step: 0.0,
            last_lookup: f64::NEG_INFINITY,
            windows: Vec::new(),
            facing: None,
            squashed: false,
        };
        app.walker = (!app.game.display.pinned).then(|| Walker::new(random_seed()));
        app.draw();
        app.place_at_saved_position();
        ShowWindow(window, SW_SHOWNOACTIVATE);
        app.tray(NIM_ADD);
        if !app.game.display.notifications_off {
            app.prepare_balloon_icon();
        }
        if guides {
            // Spec 2026-12-21-first-activity-guide-and-quit-analytics: Windows shows them even with the app closed.
            let name = app.label.clone();
            let notice = pokeailday::notices::first_activity(&name, app.language());
            toast::guide(Some(notice), toast_icon());
        }
        // What is pending at launch was there before: the first look only learns it.
        app.notify();
        if let Some(click) = clicked {
            PostMessageW(window, WM_APP_TOAST, click.number(), 0);
        }
        for guid in [
            &GUID_CONSOLE_DISPLAY_STATE,
            &GUID_POWER_SAVING_STATUS,
            &GUID_ENERGY_SAVER_STATUS,
            &GUID_ACDC_POWER_SOURCE,
        ] {
            app.power.push(RegisterPowerSettingNotification(
                window as HANDLE,
                guid,
                DEVICE_NOTIFY_WINDOW_HANDLE,
            ));
        }
        WTSRegisterSessionNotification(window, NOTIFY_FOR_THIS_SESSION);
        PET_WINDOW.store(window as isize, std::sync::atomic::Ordering::Relaxed);
        app.foreground_hook = SetWinEventHook(
            EVENT_SYSTEM_FOREGROUND,
            EVENT_SYSTEM_FOREGROUND,
            std::ptr::null_mut(),
            Some(foreground_changed),
            0,
            0,
            WINEVENT_OUTOFCONTEXT,
        );
        app.on_foreground();
        app.update_walk();
        if app.dirty {
            app.flush();
        }
        let language = if text.korean {
            Language::Korean
        } else {
            Language::English
        };
        let display = &app.game.display;
        panel::create(
            language,
            f64::from(display.panel_zoom) / 1000.0,
            display.panel_dragged,
        );
        github::start(window, app.analytics.clone());
        app.tell_github();
        // macOS 0.4.2: the card is advertised while the app runs, so requests arrive outside the lobby.
        app.nearby_presence(true);
        APP.with(|slot| *slot.borrow_mut() = Some(app));

        watch::spawn(window, watched_folders(), work_roots());

        let mut message = MSG::default();
        while GetMessageW(&mut message, std::ptr::null_mut(), 0, 0) > 0 {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    finish_award();
    APP.with(|slot| slot.borrow_mut().take());
    panel::destroy();
}

/// Join an accepted export only after releasing the thread-local App borrow.
fn finish_award() {
    if let Some(job) = with_app(|app| app.award.take()) {
        job.finish();
    }
}

/// Claude Desktop's local Work sessions, with the default homes. The Store (MSIX) app keeps its data in
/// `%LOCALAPPDATA%\Claude-Data\<package family>` (its README there); older versions used `%APPDATA%\Claude`.
fn work_roots() -> Vec<PathBuf> {
    if std::env::var_os("CLAUDE_CONFIG_DIR").is_some() {
        return Vec::new();
    }
    let local = std::env::var_os("LOCALAPPDATA").map(|d| {
        PathBuf::from(d)
            .join("Claude-Data")
            .join("anthropicpbc.claude_fnn82j28hfe8t")
    });
    let roaming = std::env::var_os("APPDATA").map(|d| PathBuf::from(d).join("Claude"));
    [local, roaming]
        .into_iter()
        .flatten()
        .map(|d| d.join("local-agent-mode-sessions"))
        .collect()
}

/// Every watched folder (macOS `LocalTokenUsageReader`): transcripts in `%USERPROFILE%\.claude\projects` and
/// `%USERPROFILE%\.codex\sessions` or this app's own `CLAUDE_CONFIG_DIR` / `CODEX_HOME`; with the default homes,
/// Orca's Codex runtime home and Claude Work too. Claude Code's per-session status files (`<pid>.json`, which say
/// a session waits for a permission prompt) are in the Claude home's `sessions` and, for Orca, in each profile.
fn watched_folders() -> Vec<watch::Folder> {
    use pokeailday::others::Store;
    use watch::{Folder, Kind};
    let mut folders: Vec<Folder> = Vec::new();
    let mut add = |path: PathBuf, kind: Kind| {
        if !folders.iter().any(|f| f.path == path) {
            folders.push(Folder { path, kind });
        }
    };
    let home = std::env::var_os("USERPROFILE").map(PathBuf::from);
    let appdata = std::env::var_os("APPDATA").map(PathBuf::from);
    let claude = std::env::var_os("CLAUDE_CONFIG_DIR")
        .map(PathBuf::from)
        .or_else(|| home.as_ref().map(|h| h.join(".claude")));
    let codex_home = std::env::var_os("CODEX_HOME").map(PathBuf::from);
    if let Some(claude) = &claude {
        add(claude.join("projects"), Kind::Transcripts(Provider::Claude));
        add(claude.join("sessions"), Kind::Statuses);
    }
    if let Some(codex) = codex_home
        .clone()
        .or_else(|| home.as_ref().map(|h| h.join(".codex")))
    {
        add(codex.join("sessions"), Kind::Transcripts(Provider::Codex));
        add(codex, Kind::Prompts);
    }
    if let (None, Some(appdata)) = (&codex_home, &appdata) {
        let orca = appdata.join("orca").join("codex-runtime-home").join("home");
        add(orca.join("sessions"), Kind::Transcripts(Provider::Codex));
        add(orca, Kind::Prompts);
    }
    if std::env::var_os("CLAUDE_CONFIG_DIR").is_none() {
        if let Some(appdata) = &appdata {
            add(appdata.join("orca").join("claude-profiles"), Kind::Profiles);
        }
        for work in work_roots() {
            add(work, Kind::Transcripts(Provider::Claude));
        }
    }
    // The other agents, in their default folders (spec 2026-12-28-more-agent-usage-sources).
    if let Some(home) = &home {
        let gemini = home.join(".gemini");
        add(gemini.join("tmp"), Kind::Transcripts(Provider::Gemini));
        for name in ["", "-cli", "-ide", "-insiders", "-acp"] {
            let brain = gemini.join(format!("antigravity{name}")).join("brain");
            add(brain, Kind::Transcripts(Provider::Antigravity));
        }
        // Orca keeps its Antigravity slots here when its own data is on another drive.
        add(
            gemini.join("sessions"),
            Kind::Transcripts(Provider::Antigravity),
        );
        let copilot = std::env::var_os("COPILOT_HOME")
            .map_or_else(|| home.join(".copilot"), PathBuf::from)
            .join("session-state");
        add(copilot, Kind::Transcripts(Provider::Copilot));
        add(
            home.join(".local").join("share").join("opencode"),
            Kind::Databases(Store::OpenCode),
        );
        add(
            home.join(".local").join("state").join("opencode"),
            Kind::Prompts,
        );
    }
    if let Some(appdata) = &appdata {
        add(
            appdata.join("orca").join("agy-sessions"),
            Kind::Transcripts(Provider::Antigravity),
        );
        add(
            appdata.join("Cursor").join("User").join("globalStorage"),
            Kind::Databases(Store::Cursor),
        );
    }
    folders
}

/// `POKEAILDAY_ASSETS`, then `PokemonSprites` beside the exe, then the private-assets checkout above it.
fn sprite_folder() -> Option<PathBuf> {
    if cfg!(feature = "bundled") {
        return Some(PathBuf::from("PokemonSprites"));
    }
    if let Some(folder) = std::env::var_os("POKEAILDAY_ASSETS") {
        return Some(PathBuf::from(folder));
    }
    let exe = std::env::current_exe().ok()?;
    let beside = exe.parent()?.join("PokemonSprites");
    if beside.is_dir() {
        return Some(beside);
    }
    exe.ancestors()
        .map(|a| a.join("private-assets/apps/macos/Projects/App/Resources/PokemonSprites"))
        .find(|p| p.is_dir())
}

/// `GetDpiForWindow` exists from Windows 10 1607. A static import would stop the exe from loading on older
/// builds, so it is looked up once; before 1607 the screen DPI is used.
fn window_dpi(window: HWND) -> u32 {
    static GET_DPI: std::sync::OnceLock<Option<unsafe extern "system" fn(HWND) -> u32>> =
        std::sync::OnceLock::new();
    let get = GET_DPI.get_or_init(|| {
        // SAFETY: user32 is loaded in every GUI process; the symbol, if present, has this signature.
        unsafe {
            let user32 = GetModuleHandleW(wide("user32.dll").as_ptr());
            GetProcAddress(user32, c"GetDpiForWindow".as_ptr().cast())
                .map(|f| std::mem::transmute::<_, unsafe extern "system" fn(HWND) -> u32>(f))
        }
    });
    if let Some(get) = get {
        // SAFETY: plain query on our window.
        return unsafe { get(window) };
    }
    // SAFETY: the screen DC is released right after the query.
    unsafe {
        let screen = GetDC(std::ptr::null_mut());
        let dpi = GetDeviceCaps(screen, LOGPIXELSX as i32);
        ReleaseDC(std::ptr::null_mut(), screen);
        dpi.max(0) as u32
    }
}

/// The lead's pictures and name: read at launch and, after an evolution or a new name, on a worker.
struct PetArt {
    picture: Option<Bitmap>,
    /// `pet_layout::design` for `picture`: points per art pixel before the pet's scale.
    design: f64,
    mini_icon: Option<Bitmap>,
    name: Option<Bitmap>,
    label: String,
    alerts: Alerts,
}

/// What `App::lead_facts` keeps of the last lead.
struct LeadFacts {
    id: String,
    species: String,
    female: bool,
    /// Its Korean name.
    name: String,
}

/// What the GitHub profile pet follows.
#[derive(PartialEq)]
struct GitHubPet {
    pet: Option<pokeailday::github::coordinator::Pet>,
    stand_in: Option<String>,
    shows_name: bool,
    shows_level: bool,
}

/// The desktop pet's alert pictures (`desktopPet`).
#[derive(Default)]
struct Alerts {
    exclamation: Option<pokeailday::canvas::Image>,
    faint: Option<pokeailday::canvas::Image>,
    evolution: Option<pokeailday::canvas::Image>,
}

/// Which of `desktopPet`'s states shows: the faint wins, then a pending evolution, then a waiting encounter.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum AlertKind {
    None,
    Fainted,
    Evolution,
    Encounter,
}

/// `DesktopPetLayout.mirrorsSprite`: Metapod's and Hitmonlee's sprites (and only Metapod's menu icon) already face
/// right; the others look left.
fn faces_right(species: &str, mini: bool) -> bool {
    species == "Metapod" || (species == "Hitmonlee" && !mini)
}

fn pet_art(
    species: &str,
    nickname: Option<String>,
    korean: bool,
    shiny: bool,
    form: Option<String>,
) -> PetArt {
    let catalog = Catalog::load();
    let entry = catalog.species(species);
    let label = nickname.unwrap_or_else(|| match (korean, entry) {
        (true, Some(entry)) => entry.korean.clone(),
        _ => species.to_owned(),
    });
    let dex = entry.map(|e| e.dex);
    // `appearanceName`: Unown's form picks its own files (`201-k`).
    let key = dex.map(|d| pokeailday::battle::unown::file_key(d, form.as_deref()));
    let folder = sprite_folder();
    // `ShinyPetSprite`: `PokemonSprites/<dex>-shiny.png` on the plain sheet's frames, and the recoloured menu icon.
    let shiny_picture = |key: &str, f: &std::path::Path| {
        let png = pokeailday::assets::read(f.join(format!("{key}-shiny.png"))).ok()?;
        sprite::first_frame(
            &png,
            &pokeailday::assets::read(f.join(format!("{key}.json"))).ok()?,
        )
    };
    let icon = |key: &str, f: &std::path::Path, suffix: &str| {
        sprite::load_png(
            &f.parent()?
                .join(format!("PokemonMenuIcons/menu-{key}{suffix}.png")),
        )
    };
    let font =
        starter::font_folder().and_then(|f| pokeailday::assets::read(f.join("Galmuri9.ttf")).ok());
    let image = |b: Option<Bitmap>| b.map(pokeailday::canvas::Image::from_bitmap);
    let language = if korean {
        pokeailday::l10n::Language::Korean
    } else {
        pokeailday::l10n::Language::English
    };
    const BLACK: [u8; 4] = [0, 0, 0, 255];
    const WHITE: [u8; 4] = [255; 4];
    let picture = key.as_deref().zip(folder.as_ref()).and_then(|(key, f)| {
        shiny
            .then(|| shiny_picture(key, f))
            .flatten()
            .or_else(|| sprite::load(f, key))
    });
    // `EvolutionSpriteSizing` reads the plain pictures of the species and its level evolutions.
    let chain: Vec<(f64, f64, f64)> = dex
        .zip(folder.as_ref())
        .map(|(dex, f)| {
            pokeailday::adventure::evolution_chain(&pokeailday::battle::data::Data::load(), dex)
                .into_iter()
                .map_while(|d| {
                    let image = pokeailday::canvas::Image::first_frame(f, d)?;
                    Some((
                        f64::from(image.width),
                        f64::from(image.height),
                        image.opaque_pixels() as f64,
                    ))
                })
                .collect()
        })
        .unwrap_or_default();
    let design = picture.as_ref().map_or(1.0, |p| {
        pokeailday::pet_layout::design((f64::from(p.width), f64::from(p.height)), &chain)
    });
    PetArt {
        picture,
        design,
        // `PokemonMenuIcons` sits beside `PokemonSprites`, in the dist folder and in private-assets alike.
        mini_icon: key.as_deref().zip(folder.as_ref()).and_then(|(key, f)| {
            shiny
                .then(|| icon(key, f, "-shiny"))
                .flatten()
                .or_else(|| icon(key, f, ""))
        }),
        name: font
            .as_ref()
            .and_then(|font| nameplate::name_image(font, &label)),
        alerts: Alerts {
            exclamation: image(folder.as_ref().and_then(|f| {
                sprite::load_png(&f.parent()?.join("MenuUIIcons/hgss-field-exclamation.png"))
            })),
            faint: image(font.as_ref().and_then(|font| {
                let label = language.c("기절", "status-badge");
                nameplate::glyphs(font, &label, WHITE, None)
            })),
            evolution: image(
                font.as_ref()
                    .and_then(|font| nameplate::glyphs(font, &language.s("오잉..?"), BLACK, None)),
            ),
        },
        label,
    }
}

/// `POKEAILDAY_STARTER` skips the first-launch screens (the VM checks use it); no Trainer Card is made then.
fn choose_starter(text: &Text) -> Option<(String, Option<pokeailday::save::Trainer>)> {
    if let Ok(species) = std::env::var("POKEAILDAY_STARTER") {
        return STARTERS
            .iter()
            .any(|s| s.0 == species)
            .then_some((species, None));
    }
    let language = if text.korean {
        pokeailday::l10n::Language::Korean
    } else {
        pokeailday::l10n::Language::English
    };
    starter::choose(language).map(|chosen| (chosen.species, Some(chosen.trainer)))
}

impl App {
    /// Screen pixels per art pixel with `screen` pixels per desktop point: two at 96 DPI and pet scale 1, as
    /// macOS draws two points per art pixel, and every 25% step its own size.
    fn scale_on(&self, screen: f64) -> f64 {
        pet_layout::sprite_pixels(self.design, self.game.display.scale(), screen)
    }

    /// Hands the picture to the compositor once. The window keeps its own copy, so every GDI object
    /// made here is released before returning; dancing only moves the window afterwards.
    /// EXP progress inside the level as the bar shows it, or `None` when "경험치 표시" is off.
    fn experience_fraction(&self) -> Option<f64> {
        let pet = self.game.lead_growth()?;
        self.game.display.shows_experience.then(|| {
            if pet.level >= 100 {
                0.0
            } else {
                f64::from(pet.experience % 100) / 100.0
            }
        })
    }

    /// `desktopPet`'s state: the faint wins, then a pending evolution, then a waiting wild Pokémon.
    fn alert_kind(&self) -> AlertKind {
        let lead = self.game.lead();
        if lead.is_some_and(|p| p.hp == 0) {
            AlertKind::Fainted
        } else if lead.is_some_and(|p| p.pending_evolution.is_some()) {
            AlertKind::Evolution
        } else if self.game.encounter.pending.is_some() {
            AlertKind::Encounter
        } else {
            AlertKind::None
        }
    }

    /// `desktopPetSprite`'s motion now: the dance while an agent works, the jump's squash while it hops.
    fn pose(&self) -> pet_surface::Pose {
        if self.alert_kind() == AlertKind::Fainted || !panel::animations_on() {
            return pet_surface::Pose::STILL;
        }
        let now = self.clock.elapsed().as_secs_f64();
        let squash = self.walker.as_ref().and_then(|w| w.squash(now));
        pet_surface::Pose {
            // The dance pauses in the air so the jump's own squash reads clearly.
            bounce: if self.dancing && squash.is_none() {
                pet_layout::dance_bounce(now)
            } else {
                0.0
            },
            squash: squash.unwrap_or((1.0, 1.0)),
        }
    }

    /// `PetView.desktopPet`: the surface with the sprite (or the mini icon), the nameplate and the alert.
    fn picture(&self) -> Option<pet_surface::Surface> {
        let screen = f64::from(window_dpi(self.window).max(96)) / 96.0;
        self.figure(screen, self.facing, self.pose())
    }

    /// The desktop picture drawn at `screen` pixels per desktop point, facing `facing` (the Pet page's stage
    /// draws the same figure at its own size).
    fn figure(
        &self,
        screen: f64,
        facing: Option<bool>,
        pose: pet_surface::Pose,
    ) -> Option<pet_surface::Surface> {
        let regular = self.picture.as_ref()?;
        let display = self.game.display;
        let pixels_per_point = screen * display.scale();
        let scale = self.scale_on(screen);
        let (art, pixels) = match (&self.mini_icon, display.mini) {
            (Some(icon), true) => (icon, nameplate::mini_pixels(regular, scale, icon)),
            _ => (regular, scale),
        };
        // `DesktopPetLayout.mirrorsSprite`: face the walking direction.
        let species = self.game.lead_growth().map_or("", |p| p.species.as_str());
        let faces_right = faces_right(species, display.mini);
        let art = pokeailday::canvas::Image::from_bitmap(Bitmap {
            width: art.width,
            height: art.height,
            pixels: art.pixels.clone(),
        });
        let kind = self.alert_kind();
        let alert = match kind {
            AlertKind::Evolution => self
                .alerts
                .evolution
                .as_ref()
                .map(pet_surface::Alert::Evolution),
            AlertKind::Encounter => self
                .alerts
                .exclamation
                .as_ref()
                .map(pet_surface::Alert::Encounter),
            _ => None,
        };
        let pet = pet_surface::Pet {
            art: &art,
            pixels,
            ppp: pixels_per_point,
            mini: display.mini && self.mini_icon.is_some(),
            mirrored: facing.is_some_and(|right| right != faces_right),
            name: self.name.as_ref().filter(|_| display.shows_name),
            experience: self.experience_fraction(),
            fainted: (kind == AlertKind::Fainted)
                .then_some(self.alerts.faint.as_ref())
                .flatten(),
            alert: alert.unwrap_or(pet_surface::Alert::None),
            pose,
        };
        Some(pet.draw())
    }

    fn draw(&mut self) {
        self.drawn_fill = self
            .experience_fraction()
            .map(|f| (f * 50.0).floor() as u32);
        self.drawn_alert = self.alert_kind();
        let Some(surface) = self.picture() else {
            return;
        };
        // The standing sprite and plate, with 2 px of air under the feet (`surfaceGap`).
        self.body = surface.body.map(|(left, top, right, bottom)| walk::Rect {
            left,
            top,
            right,
            bottom: bottom + 2.0,
        });
        let scaled = surface.bitmap;
        let size = SIZE {
            cx: scaled.width as i32,
            cy: scaled.height as i32,
        };
        // SAFETY: each GDI object is created, selected, used once and released in reverse order.
        unsafe {
            let screen = GetDC(std::ptr::null_mut());
            let memory = CreateCompatibleDC(screen);
            let info = BITMAPINFO {
                bmiHeader: BITMAPINFOHEADER {
                    biSize: size_of::<BITMAPINFOHEADER>() as u32,
                    biWidth: size.cx,
                    biHeight: -size.cy,
                    biPlanes: 1,
                    biBitCount: 32,
                    biCompression: BI_RGB,
                    ..Default::default()
                },
                ..Default::default()
            };
            let mut bits = std::ptr::null_mut();
            let bitmap = CreateDIBSection(
                memory,
                &info,
                DIB_RGB_COLORS,
                &mut bits,
                std::ptr::null_mut(),
                0,
            );
            if !bitmap.is_null() {
                std::ptr::copy_nonoverlapping(
                    scaled.pixels.as_ptr(),
                    bits.cast::<u8>(),
                    scaled.pixels.len(),
                );
                let previous = SelectObject(memory, bitmap);
                let blend = BLENDFUNCTION {
                    BlendOp: AC_SRC_OVER as u8,
                    BlendFlags: 0,
                    SourceConstantAlpha: 255,
                    AlphaFormat: AC_SRC_ALPHA as u8,
                };
                let origin = POINT { x: 0, y: 0 };
                UpdateLayeredWindow(
                    self.window,
                    screen,
                    std::ptr::null(),
                    &size,
                    memory,
                    &origin,
                    0,
                    &blend,
                    ULW_ALPHA,
                );
                SelectObject(memory, previous);
                DeleteObject(bitmap);
            }
            DeleteDC(memory);
            ReleaseDC(std::ptr::null_mut(), screen);
        }
    }

    fn window_size(&self) -> (i32, i32) {
        let mut rect = RECT::default();
        // SAFETY: plain query on our window.
        unsafe { GetWindowRect(self.window, &mut rect) };
        (rect.right - rect.left, rect.bottom - rect.top)
    }

    /// The saved place if it is still on a monitor, otherwise the lower right of the main work area.
    fn place_at_saved_position(&mut self) {
        let saved = POINT {
            x: self.game.window_x,
            y: self.game.window_y,
        };
        // SAFETY: plain queries.
        let on_screen = saved.x != i32::MIN
            && !unsafe { MonitorFromPoint(saved, MONITOR_DEFAULTTONULL) }.is_null();
        self.rest = if on_screen {
            saved
        } else {
            let mut area = RECT::default();
            unsafe { SystemParametersInfoW(SPI_GETWORKAREA, 0, (&raw mut area).cast(), 0) };
            let (width, height) = self.window_size();
            POINT {
                x: area.right - width - 24,
                y: area.bottom - height,
            }
        };
        self.place();
    }

    fn place(&self) {
        let to = POINT {
            x: self.rest.x,
            y: self.rest.y,
        };
        // SAFETY: moves our own layered window. With no source DC the picture it already holds is kept, so
        // this is a move without the WM_WINDOWPOS* round trips of SetWindowPos; that is the fallback.
        unsafe {
            if UpdateLayeredWindow(
                self.window,
                std::ptr::null_mut(),
                &to,
                std::ptr::null(),
                std::ptr::null_mut(),
                std::ptr::null(),
                0,
                std::ptr::null(),
                0,
            ) == 0
            {
                SetWindowPos(
                    self.window,
                    std::ptr::null_mut(),
                    to.x,
                    to.y,
                    0,
                    0,
                    SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE,
                );
            }
        }
    }

    /// Dances only while an agent works and someone can see it; otherwise no timer runs.
    fn update_dance(&mut self) {
        let wanted = self.busy() && self.shown && self.display_on && !self.locked && !self.dragging;
        let frame = if self.energy_saver || self.battery_saver || self.on_battery {
            DANCE_FRAME_SAVER_MS
        } else {
            DANCE_FRAME_MS
        };
        // SAFETY: timers on our own window.
        unsafe {
            if wanted && (!self.dancing || frame != self.dance_frame_ms) {
                self.dance_frame_ms = frame;
                self.dancing = true;
                SetCoalescableTimer(self.window, TIMER_DANCE, frame, None, frame / 4);
            } else if !wanted && self.dancing {
                KillTimer(self.window, TIMER_DANCE);
                self.dancing = false;
                // Back to the standing pose.
                self.draw();
            }
        }
        self.update_walk();
    }

    /// Steps walking only while it moves (a fall, or roaming while an agent works) and someone can see it.
    fn update_walk(&mut self) {
        let saver = self.energy_saver || self.battery_saver || self.on_battery;
        let moving = self
            .walker
            .as_ref()
            .is_some_and(|w| w.moving(self.busy() && !saver));
        let wanted = moving
            && self.body.is_some()
            && self.shown
            && self.display_on
            && !self.locked
            && !self.dragging;
        let frame = if saver {
            WALK_FRAME_SAVER_MS
        } else {
            WALK_FRAME_MS
        };
        // SAFETY: a timer on our own window, killed here, on close, or when nothing moves.
        unsafe {
            if wanted && self.walk_frame_ms != frame {
                if self.walk_frame_ms == 0 {
                    self.last_step = self.clock.elapsed().as_secs_f64();
                    self.last_lookup = f64::NEG_INFINITY;
                }
                self.walk_frame_ms = frame;
                SetCoalescableTimer(self.window, TIMER_WALK, frame, None, frame / 4);
            } else if !wanted && self.walk_frame_ms != 0 {
                KillTimer(self.window, TIMER_WALK);
                self.walk_frame_ms = 0;
                self.windows = Vec::new();
                if (self.game.window_x, self.game.window_y) != (self.rest.x, self.rest.y) {
                    self.game.window_x = self.rest.x;
                    self.game.window_y = self.rest.y;
                    self.mark_dirty();
                }
            }
        }
    }

    fn walk_step(&mut self) {
        let (Some(body), Some(_)) = (self.body, &self.walker) else {
            return;
        };
        let now = self.clock.elapsed().as_secs_f64();
        let elapsed = now - self.last_step;
        self.last_step = now;
        let k = f64::from(window_dpi(self.window).max(96)) / 96.0;
        let centre = POINT {
            x: self.rest.x + body.left as i32 + body.width() as i32 / 2,
            y: self.rest.y + body.top as i32 + body.height() as i32 / 2,
        };
        let mut info = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        // SAFETY: plain queries on the monitor under the pet.
        unsafe {
            GetMonitorInfoW(
                MonitorFromPoint(centre, MONITOR_DEFAULTTONEAREST),
                &mut info,
            )
        };
        let work = info.rcWork;
        let standing = self.walker.as_ref().and_then(Walker::standing_on);
        if now - self.last_lookup >= WINDOW_LOOKUP_S {
            self.last_lookup = now;
            self.windows = foothold_windows(MINIMUM_FOOTHOLD_HEIGHT * k);
        } else if let Some(id) = standing {
            // Follow the supporting window every frame; the others only need the occasional scan.
            match (
                self.windows.iter_mut().find(|t| t.id == id),
                window_bounds(id as HWND),
            ) {
                (Some(target), Some(bounds)) => target.bounds = bounds,
                _ => self.windows = foothold_windows(MINIMUM_FOOTHOLD_HEIGHT * k),
            }
        }
        let saver = self.energy_saver || self.battery_saver || self.on_battery;
        let scene = walk::Scene {
            area: walk::Rect {
                left: f64::from(work.left),
                top: f64::from(work.top),
                right: f64::from(work.right),
                bottom: f64::from(work.bottom),
            },
            body,
            origin: (f64::from(self.rest.x), f64::from(self.rest.y)),
            windows: &self.windows,
            k,
            roaming: self.busy() && !saver,
        };
        let Some(walker) = &mut self.walker else {
            return;
        };
        let (x, y) = walker.step(now, elapsed, &scene);
        let facing = walker.facing_right();
        let squashing = walker.squash(now).is_some();
        self.rest = POINT {
            x: x.round() as i32,
            y: y.round() as i32,
        };
        self.place();
        if facing.is_some() && facing != self.facing {
            self.facing = facing;
            self.draw();
        } else if squashing || self.squashed {
            // `PetJump`: the squash and stretch play while the hop does, then the standing pose comes back.
            self.draw();
        }
        self.squashed = squashing;
        self.update_walk();
    }

    /// The pet was let go of, resized or unpinned: it drops from where it is.
    fn drop_pet(&mut self) {
        let edge = self
            .walker
            .as_ref()
            .and_then(Walker::standing_on)
            .and_then(|id| {
                self.windows
                    .iter()
                    .find(|t| t.id == id)
                    .map(|t| t.bounds.top)
            });
        if let Some(walker) = &mut self.walker {
            walker.fall(edge);
        }
        self.update_walk();
    }

    /// `desktopPetSprite`'s `TimelineView`: one dance frame.
    fn dance_step(&mut self) {
        if self.dancing {
            self.draw();
        }
    }

    /// `encounter_lure` of the lead.
    fn lure(&mut self) -> (i64, i64) {
        let (Some(pet), Some(member)) = (self.game.lead_growth(), self.game.lead()) else {
            return (1, 1);
        };
        let slot = member.ability_slot;
        if let Some((species, s, lure)) = &self.lead_lure
            && *species == pet.species
            && *s == slot
        {
            return *lure;
        }
        let lure = pokeailday::adventure::encounter_lure(&Catalog::load(), &pet.species, slot);
        self.lead_lure = Some((pet.species.clone(), slot, lure));
        lure
    }

    /// `recordTokenGrowth` for the lead: the tokens and the XP they actually gave, and an evolution they unlocked.
    fn record_token_growth(
        &mut self,
        tokens: u64,
        species: &str,
        level: u32,
        experience: u32,
        pending: Option<String>,
    ) {
        if self.lead_dex.as_ref().is_none_or(|(s, _)| s != species) {
            let catalog = Catalog::load();
            self.lead_dex = catalog
                .species(species)
                .map(|s| (species.to_owned(), s.dex));
        }
        let (Some((_, dex)), Some(member), Some(pet)) =
            (&self.lead_dex, self.game.lead(), self.game.lead_growth())
        else {
            return;
        };
        let xp = pet.experience.saturating_sub(experience);
        let unlocked = match &member.pending_evolution {
            Some(target) if xp > 0 && pending.as_ref() != Some(target) => {
                Catalog::load().species(target).map(|s| s.dex)
            }
            _ => None,
        };
        let credit = pokeailday::analytics::token_growth::Credit {
            pokemon: &member.id.clone(),
            species: *dex,
            level,
            tokens,
            xp,
            unlocked,
        };
        self.game.analytics.record_token_growth(&credit, unix_now());
        self.mark_dirty();
    }

    /// A change of the save by tokens, desktop activity or a screen that is not a macOS game command.
    fn mark_dirty(&mut self) {
        self.mark_changed(Default::default());
    }

    /// Records the change's analytics events (`AnalyticsTransition`, closed token growth summaries), then saves.
    fn mark_changed(&mut self, cause: pokeailday::analytics::transition::Cause) {
        let now = unix_now();
        let mut events =
            pokeailday::analytics::transition::events(&self.seen, &mut self.game, cause, now);
        events.extend(self.game.analytics.take_completed_growth(now));
        self.seen = pokeailday::analytics::transition::Snapshot::of(&self.game);
        if let Some(resolved) = events.iter().find(|e| e.name == "battle_resolved") {
            self.display
                .expect_battle_result(resolved.properties.clone());
        }
        if self.game.display.first_activity_pending
            && events.iter().any(|e| {
                e.name == "growth_applied"
                    && e.property("source") == Some(&pokeailday::analytics::Value::from("activity"))
            })
        {
            self.end_first_activity();
        }
        for event in events {
            self.analytics.record(event);
        }
        if !self.dirty {
            self.dirty = true;
            // SAFETY: one-shot timer on our own window.
            unsafe { SetCoalescableTimer(self.window, TIMER_SAVE, SAVE_AFTER_MS, None, 5_000) };
        }
        self.tell_github();
        // The first Pokémon fainted or stands again: the desktop shows the new lead.
        let lead = self.game.lead().map(|p| p.id.clone());
        if lead != self.lead {
            self.lead = lead;
            self.reload_pet();
        }
    }

    /// Whether the lead is female and its species' name in the app's language; the catalog is read only for another
    /// Pokémon, since this runs with every change of the save.
    fn lead_facts(&mut self) -> (bool, String) {
        let (Some(member), Some(growth)) = (self.game.lead(), self.game.lead_growth()) else {
            return (false, String::new());
        };
        let known = |f: &LeadFacts| f.id == member.id && f.species == growth.species;
        if !self.lead_facts.as_ref().is_some_and(known) {
            let catalog = Catalog::load();
            self.lead_facts = Some(LeadFacts {
                id: member.id.clone(),
                species: growth.species.clone(),
                female: member.gender(&catalog, &growth.species)
                    == pokeailday::pokemon::Gender::Female,
                name: catalog
                    .species(&growth.species)
                    .map_or_else(|| growth.species.clone(), |s| s.korean.clone()),
            });
        }
        self.lead_facts.as_ref().map_or_else(Default::default, |f| {
            let name = if self.text.korean {
                &f.name
            } else {
                &f.species
            };
            (f.female, name.clone())
        })
    }

    /// Hands the profile pet's worker what its GIF shows, when that changed.
    fn tell_github(&mut self) {
        use pokeailday::github::coordinator::{Event, Pet};
        let korean = self.text.korean;
        let (female, name) = self.lead_facts();
        let lead = self.game.lead();
        let stand_in = (self.game.lead_index() > 0)
            .then(|| lead.and_then(|l| l.nickname.clone()).unwrap_or(name));
        let shown = GitHubPet {
            stand_in,
            pet: self.game.lead_growth().map(|p| Pet {
                species: p.species.clone(),
                form: lead.and_then(|l| l.unown_form.clone()),
                shiny: lead.is_some_and(|l| l.shiny),
                female,
                level: p.level,
                korean,
            }),
            shows_name: self.game.display.shows_name,
            shows_level: self.game.display.shows_experience,
        };
        if self.github.as_ref() == Some(&shown) {
            return;
        }
        github::send(Event::Pet {
            pet: shown.pet.clone(),
            stand_in: shown.stand_in.clone(),
            shows_name: shown.shows_name,
            shows_level: shown.shows_level,
        });
        self.github = Some(shown);
    }

    /// The guide is over: its toasts that have not shown yet go.
    fn end_first_activity(&mut self) {
        self.game.display.first_activity_pending = false;
        toast::guide(None, toast_icon());
    }

    fn flush(&mut self) {
        unsafe { KillTimer(self.window, TIMER_SAVE) };
        if !self.dirty {
            return;
        }
        self.saver.save(self.game.clone());
        self.dirty = false;
    }

    /// The encounter gauge as the waiting meadow shows it.
    fn gauge(&self) -> panel::Gauge {
        let e = &self.game.encounter;
        panel::Gauge {
            progress: e.progress(unix_now()),
            pending: e.pending.is_some(),
            working: self.busy(),
            fighting: e.battle.is_some(),
            trainer: e.pending_trainer.as_ref().and_then(|t| t.class()),
            trainer_next: e.wild_since_trainer
                >= pokeailday::battle::trainers::WILD_ENCOUNTERS_BEFORE_TRAINER,
        }
    }

    fn language(&self) -> pokeailday::l10n::Language {
        if self.text.korean {
            pokeailday::l10n::Language::Korean
        } else {
            pokeailday::l10n::Language::English
        }
    }

    /// The pet reacts: an agent works or Claude Desktop is in use (macOS `publishPetActivity`).
    fn busy(&self) -> bool {
        self.working || self.desktop_working
    }

    /// The transcript thread's report: tokens the confirmed work earned, and whether any session works now
    /// (macOS `AgentActivityReader`: it decides when the dance stops, so no idle timer runs here).
    fn on_usage(&mut self, tokens: u64, working: bool) {
        if tokens > 0 {
            self.earn(tokens);
            // Confirmed agent work earns through tokens; desktop seconds pause meanwhile (`pauseAccrualForCLI`).
            self.desktop
                .pause_for_cli(self.clock.elapsed().as_secs_f64());
            self.desktop_seconds = 0;
        }
        if self.working != working {
            self.working = working;
            panel::encounter(self.gauge());
            self.update_dance();
        }
    }

    fn earn(&mut self, tokens: u64) {
        let credited = self
            .game
            .lead_growth()
            .map(|p| (p.species.clone(), p.level, p.experience));
        let pending = self.game.lead().and_then(|m| m.pending_evolution.clone());
        let mut grew_to = None;
        let mut changed = false;
        // `applyTokens`: the lead grows, so not a fainted first Pokémon while another one stands.
        let index = self.game.lead_index();
        let mut growth = match index {
            0 => self.game.pet.take(),
            i => self.game.party[i].growth.take(),
        };
        if let Some(pet) = &mut growth {
            let before = (pet.level, pet.experience, pet.remaining_tokens);
            let levels = pet.apply_tokens(pokeailday::battle::game::growth_tokens(tokens));
            if levels > 0
                && let Some(member) = self.game.party.get_mut(index)
            {
                let catalog = Catalog::load();
                member.level_changed(&catalog, &pet.species, before.0, pet.level);
                member.check_evolution(
                    &catalog,
                    &pet.species,
                    pet.level,
                    pokeailday::ui::transition::is_night(pokeailday::pokemon::local_hour()),
                );
            }
            if levels > 0 {
                grew_to = Some(pet.level);
            }
            changed = before != (pet.level, pet.experience, pet.remaining_tokens);
        }
        match index {
            0 => self.game.pet = growth,
            i => self.game.party[i].growth = growth,
        }
        if changed {
            self.mark_dirty();
        }
        if let Some((species, level, experience)) = credited {
            self.record_token_growth(tokens, &species, level, experience, pending);
        }
        if let Some(level) = grew_to {
            self.tray(NIM_MODIFY);
            if let Some(id) = self.game.lead().map(|m| m.id.clone()) {
                let notice =
                    pokeailday::notices::level_up(&id, &self.label, level, self.language());
                if self.notices.once(&notice.key) {
                    self.balloon(&notice);
                }
            }
        }
        if self
            .experience_fraction()
            .map(|f| (f * 50.0).floor() as u32)
            != self.drawn_fill
        {
            self.draw();
        }
        let now = unix_now();
        let was_full = self.game.encounter.is_full();
        let lure = self.lure();
        if self.game.encounter.credit_tokens(tokens, lure)
            | self.game.encounter.credit_heal(tokens)
            | self.game.encounter.credit_egg(tokens)
        {
            pokeailday::adventure::raise_friendship_if_filled(&mut self.game, was_full);
            self.mark_dirty();
        }
        let language = self.language();
        if pokeailday::adventure::create_encounter(
            &mut self.game,
            language,
            now,
            now as u64 ^ tokens,
        ) {
            self.mark_dirty();
        }
        if self.alert_kind() != self.drawn_alert {
            self.draw();
        }
        panel::encounter(self.gauge());
        self.notify();
        self.arm_encounter();
    }

    /// A full gauge waiting out the cooldown gets a one-shot timer for its end, so the wild Pokémon comes when the
    /// shown progress reaches 100% rather than with the next token (macOS 9182a56d). No timer otherwise.
    fn arm_encounter(&mut self) {
        let left = self.game.encounter.cooldown_left(unix_now());
        // SAFETY: a timer on our own window, killed here, when it fires and in `close`.
        unsafe {
            match left {
                Some(seconds) => {
                    // At most the 180-second cooldown; half a second late so the whole second has passed.
                    let ms = seconds.clamp(0, 180) as u32 * 1_000 + 500;
                    SetCoalescableTimer(self.window, TIMER_ENCOUNTER, ms, None, 1_000);
                }
                None => {
                    KillTimer(self.window, TIMER_ENCOUNTER);
                }
            }
        }
    }

    /// `TIMER_ENCOUNTER`: the cooldown is over.
    fn encounter_due(&mut self) {
        // SAFETY: a timer on our own window.
        unsafe { KillTimer(self.window, TIMER_ENCOUNTER) };
        let now = unix_now();
        let language = self.language();
        if pokeailday::adventure::create_encounter(&mut self.game, language, now, now as u64) {
            self.mark_dirty();
        }
        if self.alert_kind() != self.drawn_alert {
            self.draw();
        }
        panel::encounter(self.gauge());
        self.notify();
        self.arm_encounter();
    }

    /// Announces what became pending since the last look: an encounter, an evolution, a move to learn. During a
    /// battle the dialogue shows growth itself (`holdsGrowth`), so nothing is looked at until it ends.
    fn notify(&mut self) {
        self.schedule_rematches();
        if self.game.encounter.battle.is_some() {
            return;
        }
        let fresh = self.notices.observe(pokeailday::notices::keys(&self.game));
        if fresh.is_empty() || self.game.display.notifications_off {
            return;
        }
        let data = pokeailday::battle::data::Data::load();
        for key in fresh {
            if let Some(notice) =
                pokeailday::notices::notice(&self.game, &data, &key, self.language())
            {
                self.balloon(&notice);
            }
        }
    }

    /// Kanto rematch notices after the eighth Kanto badge, Johto ones after the eighth Johto badge; none when
    /// notices are off.
    fn wants_rematch_notices(&self) -> (bool, bool) {
        let e = &self.game.encounter;
        let on = !self.game.display.notifications_off;
        let kanto = on && e.badges >= 8;
        (kanto, kanto && e.earned_johto_badges.len() >= 8)
    }

    /// Hands Windows the rematch toasts for the next weeks when what they say changed, and on each start
    /// (`scheduleRematches`).
    fn schedule_rematches(&mut self) {
        let (kanto, johto) = self.wants_rematch_notices();
        let state = (kanto, johto, self.language());
        if self.rematch_toasts == Some(state) {
            return;
        }
        self.rematch_toasts = Some(state);
        let rematches = pokeailday::notices::rematches(kanto, johto, state.2);
        toast::schedule(rematches, toast_icon());
    }

    fn prepare_balloon_icon(&mut self) {
        // SAFETY: a system metric query.
        let side = unsafe { GetSystemMetrics(SM_CXICON) }.max(16) as u32;
        if self.balloon_icon_side == side && !self.balloon_icon.is_null() {
            return;
        }
        let icon = self
            .picture
            .as_ref()
            .map_or(std::ptr::null_mut(), |p| picture_icon(&p.icon(side), side));
        self.release_balloon_icon();
        self.balloon_icon = icon;
        self.balloon_icon_side = side;
    }

    fn release_balloon_icon(&mut self) {
        if !self.balloon_icon.is_null() {
            // SAFETY: only picture_icon's owned icon is stored here, never the shared fallback.
            unsafe { DestroyIcon(self.balloon_icon) };
            self.balloon_icon = std::ptr::null_mut();
        }
    }

    /// A tray balloon (a toast in the notification centre from Windows 10), unless notifications are off. Quiet
    /// hours and full-screen apps hold it back (`NIIF_RESPECT_QUIET_TIME`).
    fn balloon(&mut self, notice: &pokeailday::notices::Notice) {
        // The tray has one balloon: a click now refers to this one, not to an earlier nearby notice.
        self.trade.route = None;
        if self.game.display.notifications_off {
            return;
        }
        let mut data = NOTIFYICONDATAW {
            cbSize: size_of::<NOTIFYICONDATAW>() as u32,
            hWnd: self.window,
            uID: 1,
            uFlags: windows_sys::Win32::UI::Shell::NIF_INFO,
            // The lead's picture as the toast's logo (the app's ball when it did not load); the header shows
            // the app's own name and icon from the exe's version and icon resources.
            dwInfoFlags: windows_sys::Win32::UI::Shell::NIIF_USER
                | windows_sys::Win32::UI::Shell::NIIF_LARGE_ICON
                | windows_sys::Win32::UI::Shell::NIIF_RESPECT_QUIET_TIME,
            ..Default::default()
        };
        self.prepare_balloon_icon();
        data.hBalloonIcon = if self.balloon_icon.is_null() {
            app_icon(false)
        } else {
            self.balloon_icon
        };
        for (slot, unit) in data
            .szInfoTitle
            .iter_mut()
            .zip(notice.title.encode_utf16().take(63))
        {
            *slot = unit;
        }
        for (slot, unit) in data
            .szInfo
            .iter_mut()
            .zip(notice.body.encode_utf16().take(255))
        {
            *slot = unit;
        }
        // SAFETY: `data` is fully initialised for this call; it changes only the balloon of our own icon.
        unsafe {
            Shell_NotifyIconW(NIM_MODIFY, &data);
        }
    }

    fn tray(&self, action: u32) {
        let mut data = NOTIFYICONDATAW {
            cbSize: size_of::<NOTIFYICONDATAW>() as u32,
            hWnd: self.window,
            uID: 1,
            uFlags: NIF_MESSAGE | NIF_ICON | NIF_TIP,
            uCallbackMessage: WM_APP_TRAY,
            hIcon: app_icon(true),
            ..Default::default()
        };
        let tip = match self.game.lead_growth() {
            Some(pet) => format!("PokeAIlday · {} Lv.{}", self.label, pet.level),
            None => "PokeAIlday".to_owned(),
        };
        let tip = if self.picture.is_none() {
            format!(
                "{tip}\n{}",
                self.text
                    .pick("펫 그림을 찾지 못했어요", "The pet picture is missing")
            )
        } else {
            tip
        };
        for (slot, unit) in data.szTip.iter_mut().zip(tip.encode_utf16().take(127)) {
            *slot = unit;
        }
        // SAFETY: `data` is fully initialised for this call.
        unsafe { Shell_NotifyIconW(action, &data) };
    }

    fn set_shown(&mut self, shown: bool) {
        self.shown = shown;
        // SAFETY: shows or hides our own window without taking focus.
        unsafe { ShowWindow(self.window, if shown { SW_SHOWNOACTIVATE } else { SW_HIDE }) };
        self.update_dance();
    }

    /// The tray menu, macOS's menu bar menu (3b8fd5e8): 게임 열기, the pet's switches and size, 종료, with
    /// Windows' own hide/show after 게임 열기. Without a Pokémon the pet items are greyed.
    fn tray_menu(&self) -> Vec<MenuItem> {
        let language = self.language();
        let toggle = if self.shown {
            self.text.pick("펫 숨기기", "Hide pet")
        } else {
            self.text.pick("펫 보이기", "Show pet")
        };
        let display = self.game.display;
        let has_pet = self.game.pet.is_some();
        let check = |on: bool| if on { MF_CHECKED } else { MF_UNCHECKED };
        let grey = |enabled: bool| if enabled { MF_ENABLED } else { MF_GRAYED };
        let switch = |id: usize, title: &str, on: bool| {
            MenuItem::new(id, language.s(title), check(on) | grey(has_pet))
        };
        let mut items = vec![
            MenuItem::new(MENU_OPEN, language.s("게임 열기"), 0),
            MenuItem::new(MENU_TOGGLE, toggle.to_owned(), 0),
            MenuItem::separator(),
            switch(MENU_PIN, "펫 고정", display.pinned),
            switch(MENU_MINI, "미니 펫", display.mini),
            switch(MENU_NAME, "이름 표시", display.shows_name),
            switch(MENU_EXPERIENCE, "경험치 표시", display.shows_experience),
            MenuItem::separator(),
            MenuItem::new(
                MENU_LARGER,
                language.s("크게"),
                grey(has_pet && display.can_step(1)),
            ),
            MenuItem::new(
                MENU_SMALLER,
                language.s("작게"),
                grey(has_pet && display.can_step(-1)),
            ),
            MenuItem::separator(),
        ];
        // The GitHub page shows the party's first Pokémon, so the item is left out without one.
        if has_pet {
            items.push(MenuItem::new(MENU_AWARD, language.s("모험 카드 저장…"), 0));
            items.push(MenuItem::new(
                MENU_GITHUB,
                language.s("GitHub 프로필에 펫 올리기"),
                0,
            ));
        }
        items.push(MenuItem::new(MENU_QUIT, language.s("종료"), 0));
        items
    }

    /// macOS `PetView.petSurface` context menu, in its order; the shortcut moves to the right column as Windows
    /// menus show it, and ⌘ becomes Ctrl.
    fn pet_menu(&self) -> Vec<MenuItem> {
        let language = if self.text.korean {
            Language::Korean
        } else {
            Language::English
        };
        let display = self.game.display;
        let check = |on: bool| if on { MF_CHECKED } else { MF_UNCHECKED };
        let grey = |enabled: bool| if enabled { MF_ENABLED } else { MF_GRAYED };
        vec![
            MenuItem::new(MENU_PIN, language.s("펫 고정"), check(display.pinned)),
            MenuItem::new(MENU_MINI, language.s("미니 펫"), check(display.mini)),
            MenuItem::new(
                MENU_NAME,
                language.s("이름 표시"),
                check(display.shows_name),
            ),
            MenuItem::new(
                MENU_EXPERIENCE,
                language.s("경험치 표시"),
                check(display.shows_experience),
            ),
            MenuItem::separator(),
            MenuItem::new(
                MENU_LARGER,
                // 6c8b2e63: Ctrl+/Ctrl− zoom the game panel now, so the items name no shortcut.
                language.s("크게"),
                grey(display.can_step(1)),
            ),
            MenuItem::new(MENU_SMALLER, language.s("작게"), grey(display.can_step(-1))),
            MenuItem::separator(),
            MenuItem::new(MENU_AWARD, language.s("모험 카드 저장…"), 0),
            MenuItem::new(MENU_GITHUB, language.s("GitHub 프로필에 펫 올리기"), 0),
            MenuItem::new(MENU_QUIT, language.s("종료"), 0),
        ]
    }

    /// "크게"/"작게": redraws at the next scale that looks different, around the pet's centre and inside the
    /// work area (macOS `PetDisplayPreferences.petFrame`).
    fn step_scale(&mut self, steps: i8) {
        let quarters = i16::from(self.game.display.scale_quarters) + i16::from(steps);
        self.set_scale(quarters.clamp(0, 255) as u8);
    }

    /// Redraws at `quarters` (within the range) around the pet's centre; the Pet page's slider lands here.
    fn set_scale(&mut self, quarters: u8) {
        let before = self.game.display;
        let range = pokeailday::save::Display::SCALE_QUARTERS;
        self.game.display.scale_quarters = quarters.clamp(*range.start(), *range.end());
        if self.game.display == before {
            return;
        }
        self.redraw(true);
        self.display_changed();
    }

    /// The pet settings changed: later events carry them, the profile gets them and the Pet page redraws.
    fn display_changed(&mut self) {
        self.analytics
            .pet_settings(pokeailday::analytics::PetSettings::of(&self.game.display));
        panel::pet_display_changed();
    }

    /// `PetMenuActions.perform`: runs a menu item and records `pet_menu_used` with its place (macOS records only
    /// clicks, not the ⌘ shortcuts, so `from` is None for those).
    fn menu_command_from(&mut self, command: usize, from: Option<&'static str>) {
        use pokeailday::ui::pet_page::Item;
        let item = match command {
            MENU_OPEN => Some(Item::Open),
            MENU_PIN => Some(Item::Pin),
            MENU_MINI => Some(Item::Mini),
            MENU_NAME => Some(Item::Name),
            MENU_EXPERIENCE => Some(Item::Experience),
            MENU_LARGER => Some(Item::Larger),
            MENU_SMALLER => Some(Item::Smaller),
            MENU_GITHUB => Some(Item::GitHub),
            MENU_QUIT => Some(Item::Quit),
            _ => None,
        };
        let needs_pet = !matches!(item, None | Some(Item::Open | Item::Quit));
        if needs_pet && self.game.pet.is_none() {
            return;
        }
        // The Pet page opens its own GitHub window; the panel is busy with that press now.
        if command != MENU_GITHUB || from != Some(pokeailday::ui::pet_page::from::PAGE) {
            self.menu_command(command);
        }
        if let (Some(item), Some(from)) = (item, from) {
            self.analytics.record(pokeailday::analytics::Event::new(
                "pet_menu_used",
                vec![("item", item.raw().into()), ("from", from.into())],
            ));
        }
    }

    /// The lead evolved or was renamed: its pictures and name are read on a worker (`WM_APP_PET_ART`).
    fn reload_pet(&self) {
        let Some(species) = self.game.lead_growth().map(|p| p.species.clone()) else {
            return;
        };
        let lead = self.game.lead();
        let nickname = lead.and_then(|p| p.nickname.clone());
        let shiny = lead.is_some_and(|p| p.shiny);
        let form = lead.and_then(|p| p.unown_form.clone());
        let (window, korean) = (self.window as usize, self.text.korean);
        std::thread::spawn(move || {
            let art = Box::into_raw(Box::new(pet_art(&species, nickname, korean, shiny, form)));
            // SAFETY: the box goes to the UI thread; if the post fails it is reclaimed here.
            unsafe {
                if PostMessageW(window as HWND, WM_APP_PET_ART, 0, art as LPARAM) == 0 {
                    drop(Box::from_raw(art));
                }
            }
        });
    }

    fn pet_art_ready(&mut self, art: PetArt) {
        self.picture = art.picture;
        self.balloon_icon_side = 0; // Rebuild on the next toast, after Explorer has read the old one.
        self.design = art.design;
        self.mini_icon = art.mini_icon;
        self.name = art.name;
        self.label = art.label;
        self.alerts = art.alerts;
        self.tray(NIM_MODIFY);
        self.redraw(false);
    }

    /// Draws again after the picture's size changed, keeping its horizontal centre, and its vertical centre too
    /// when `centre` (a size step) or its top otherwise (a nameplate toggle), inside the work area.
    fn redraw(&mut self, centre: bool) {
        let (old_w, old_h) = self.window_size();
        self.draw();
        let (w, h) = self.window_size();
        let mut info = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        // SAFETY: plain queries on our window's monitor.
        unsafe {
            GetMonitorInfoW(
                MonitorFromWindow(self.window, MONITOR_DEFAULTTONEAREST),
                &mut info,
            )
        };
        let area = info.rcWork;
        let x = self.rest.x + (old_w - w) / 2;
        let y = if centre {
            self.rest.y + (old_h - h) / 2
        } else {
            self.rest.y
        };
        self.rest = POINT {
            x: x.min(area.right - w).max(area.left),
            y: y.min(area.bottom - h).max(area.top),
        };
        self.game.window_x = self.rest.x;
        self.game.window_y = self.rest.y;
        self.place();
        self.mark_dirty();
        // `setFrame`: a new size moves the feet, so a walking pet drops from there.
        self.drop_pet();
    }

    fn menu_command(&mut self, command: usize) {
        match command {
            MENU_TOGGLE => self.set_shown(!self.shown),
            // "펫 고정" starts or stops walking; the others redraw the picture.
            MENU_PIN | MENU_MINI | MENU_NAME | MENU_EXPERIENCE => {
                let display = &mut self.game.display;
                let flag = match command {
                    MENU_PIN => &mut display.pinned,
                    MENU_MINI => &mut display.mini,
                    MENU_NAME => &mut display.shows_name,
                    _ => &mut display.shows_experience,
                };
                *flag = !*flag;
                if command == MENU_PIN {
                    let pinned = self.game.display.pinned;
                    self.walker = (!pinned).then(|| Walker::new(random_seed()));
                    if pinned && self.facing.take().is_some() {
                        self.draw();
                    }
                    self.update_walk();
                } else {
                    self.redraw(false);
                }
                self.mark_dirty();
                self.display_changed();
            }
            MENU_OPEN => {
                self.set_shown(true);
                // SAFETY: a post to our own window; the panel opens once this handler returns.
                unsafe { PostMessageW(self.window, WM_APP_OPEN_PANEL, 0, 0) };
            }
            MENU_AWARD
                if self.game.lead().is_some()
                    && self.award.as_ref().is_none_or(|t| t.is_finished()) =>
            {
                self.award = export::Job::start(self.game.clone(), self.language());
            }
            MENU_GITHUB => {
                self.set_shown(true);
                panel::request_github();
                // SAFETY: as above.
                unsafe { PostMessageW(self.window, WM_APP_OPEN_PANEL, 0, 0) };
            }
            MENU_LARGER => self.step_scale(1),
            MENU_SMALLER => self.step_scale(-1),
            // SAFETY: asks our own window to close through the normal path.
            MENU_QUIT => unsafe {
                self.quit_reason.get_or_insert("menu");
                PostMessageW(self.window, WM_CLOSE, 0, 0);
            },
            _ => {}
        }
    }

    fn on_power(&mut self, setting: &POWERBROADCAST_SETTING) {
        let value = setting.Data[0];
        let is = |other: &GUID| {
            let guid = &setting.PowerSetting;
            (guid.data1, guid.data2, guid.data3, guid.data4)
                == (other.data1, other.data2, other.data3, other.data4)
        };
        if is(&GUID_CONSOLE_DISPLAY_STATE) {
            self.display_on = value != 0;
        } else if is(&GUID_POWER_SAVING_STATUS) {
            self.battery_saver = value != 0;
        } else if is(&GUID_ENERGY_SAVER_STATUS) {
            self.energy_saver = value != 0; // standard or high savings
        } else if is(&GUID_ACDC_POWER_SOURCE) {
            self.on_battery = value != 0;
        }
        self.update_dance();
    }

    fn close(&mut self) {
        self.trade_exit();
        self.battle_exit();
        self.flush();
        self.saver.finish();
        self.record_quit();
        // SAFETY: undoes what `run` registered on this window.
        unsafe {
            for timer in [TIMER_DANCE, TIMER_SAVE, TIMER_WALK, TIMER_ENCOUNTER] {
                KillTimer(self.window, timer);
            }
            self.tray(NIM_DELETE);
            self.release_balloon_icon();
            for handle in self.power.drain(..) {
                UnregisterPowerSettingNotification(handle);
            }
            WTSUnRegisterSessionNotification(self.window);
            KillTimer(self.window, TIMER_DESKTOP);
            if !self.foreground_hook.is_null() {
                UnhookWinEvent(self.foreground_hook);
            }
        }
    }

    /// `app_quit` with what ended the run, kept in the queue file before the process ends (at most 1 s).
    fn record_quit(&mut self) {
        let reason = self.quit_reason.take().unwrap_or("other");
        self.analytics.record(pokeailday::analytics::Event::new(
            "app_quit",
            vec![("quitReason", reason.into())],
        ));
        self.analytics.flush(std::time::Duration::from_secs(1));
    }

    /// `resetLocalAdventure` (spec 2026-12-21-local-data-reset): copies the save beside it, removes it, then quits
    /// while a new process waits to start on a new adventure. False when the save folder could not be changed.
    fn reset_adventure(&mut self) -> bool {
        // The worker writes what is pending and ends: nothing may write a save again before the relaunch.
        self.flush();
        self.saver.finish();
        let Some(folder) = save_folder() else {
            return false;
        };
        if SaveStore::new(&folder).reset(unix_now()).is_err() {
            self.saver = saver::Saver::start(SaveStore::new(&folder), self.analytics.clone());
            // Whatever was removed is written again.
            self.mark_dirty();
            return false;
        }
        github::forget();
        // If the new process cannot start the save is already gone, so the app opens fresh by hand.
        if let Ok(exe) = std::env::current_exe() {
            let _ = std::process::Command::new(exe)
                .args([AFTER_ARGUMENT, &std::process::id().to_string()])
                .spawn();
        }
        self.quit_reason = Some("dataReset");
        // SAFETY: asks our own window to close through the normal path.
        unsafe { PostMessageW(self.window, WM_CLOSE, 0, 0) };
        true
    }

    /// A window came to the front: sample a supported desktop app every 2 s while it stays there.
    fn on_foreground(&mut self) {
        // SAFETY: plain queries on the foreground window, which may be gone already.
        let app = unsafe {
            let front = GetForegroundWindow();
            let mut pid = 0;
            GetWindowThreadProcessId(front, &mut pid);
            (pid != 0).then(|| procs::image_name(pid)).flatten()
        };
        watch::nudge();
        let supported =
            app.filter(|a| pokeailday::activity::DesktopActivity::provider(a).is_some());
        let sampling = self.front_app.is_some();
        self.front_app = supported;
        self.sample_desktop();
        // SAFETY: the timer belongs to this window and is killed when no supported app is in front.
        unsafe {
            match (sampling, self.front_app.is_some()) {
                (false, true) => {
                    SetCoalescableTimer(self.window, TIMER_DESKTOP, DESKTOP_SAMPLE_MS, None, 500);
                }
                (true, false) => {
                    KillTimer(self.window, TIMER_DESKTOP);
                }
                _ => {}
            }
        }
    }

    /// `observeDesktopEncounterActivity`: seconds of a supported app in use advance the encounter gauge, and
    /// Claude Desktop in use dances the pet.
    fn sample_desktop(&mut self) {
        let now = self.clock.elapsed().as_secs_f64();
        let session = self.display_on && !self.locked;
        let mut input = LASTINPUTINFO {
            cbSize: size_of::<LASTINPUTINFO>() as u32,
            dwTime: 0,
        };
        // SAFETY: a struct owned by this frame; tick counts wrap, so the difference is taken unsigned.
        let idle = unsafe {
            if GetLastInputInfo(&mut input) != 0 {
                f64::from(
                    windows_sys::Win32::System::SystemInformation::GetTickCount()
                        .wrapping_sub(input.dwTime),
                ) / 1000.0
            } else {
                f64::INFINITY
            }
        };
        let app = self.front_app.as_deref();
        let can_observe = self.game.pet.is_some();
        let desktop_working = can_observe
            && app == Some("claude")
            && pokeailday::activity::DesktopActivity::is_active(app, idle, session);
        let eligible = can_observe
            && self.game.encounter.pending.is_none()
            && self.game.encounter.battle.is_none();
        self.desktop.observe(app, idle, session && eligible, now);
        if eligible {
            self.desktop_seconds = (self.desktop_seconds + self.desktop.consume_seconds()).min(30);
            if self.desktop_seconds > 0 && (self.desktop_seconds >= 10 || !self.desktop.active) {
                let seconds = std::mem::take(&mut self.desktop_seconds);
                let was_full = self.game.encounter.is_full();
                let lure = self.lure();
                if self.game.encounter.credit_desktop(seconds, lure) {
                    pokeailday::adventure::raise_friendship_if_filled(&mut self.game, was_full);
                    self.mark_dirty();
                }
                let now = unix_now();
                let language = self.language();
                if pokeailday::adventure::create_encounter(
                    &mut self.game,
                    language,
                    now,
                    now as u64 ^ u64::from(seconds),
                ) {
                    self.mark_dirty();
                }
                if self.alert_kind() != self.drawn_alert {
                    self.draw();
                }
                panel::encounter(self.gauge());
                self.arm_encounter();
            }
        } else {
            self.desktop_seconds = 0;
        }
        if self.desktop_working != desktop_working {
            self.desktop_working = desktop_working;
            panel::encounter(self.gauge());
            self.update_dance();
        }
    }
}

/// The window that `foreground_changed` tells, set once the pet window exists.
static PET_WINDOW: std::sync::atomic::AtomicIsize = std::sync::atomic::AtomicIsize::new(0);

/// `EVENT_SYSTEM_FOREGROUND`: delivered through this thread's message loop; handled as a posted message so it
/// never meets a held `APP` borrow.
unsafe extern "system" fn foreground_changed(
    _hook: HWINEVENTHOOK,
    _event: u32,
    _window: HWND,
    _object: i32,
    _child: i32,
    _thread: u32,
    _time: u32,
) {
    let window = PET_WINDOW.load(std::sync::atomic::Ordering::Relaxed) as HWND;
    if !window.is_null() {
        // SAFETY: posting to this thread's own window.
        unsafe { PostMessageW(window, WM_APP_FOREGROUND, 0, 0) };
    }
}

fn random_seed() -> u64 {
    use std::hash::{BuildHasher, Hasher};
    std::collections::hash_map::RandomState::new()
        .build_hasher()
        .finish()
}

/// A window's frame as drawn (`DWMWA_EXTENDED_FRAME_BOUNDS` leaves out the invisible resize border), while it is
/// shown, not minimised and not cloaked on another virtual desktop.
fn window_bounds(window: HWND) -> Option<walk::Rect> {
    // SAFETY: plain queries on a window handle, which may already be gone; failures return None.
    unsafe {
        if IsWindowVisible(window) == 0 || IsIconic(window) != 0 {
            return None;
        }
        let mut cloaked: u32 = 0;
        let size = size_of::<u32>() as u32;
        if DwmGetWindowAttribute(
            window,
            DWMWA_CLOAKED as u32,
            (&raw mut cloaked).cast(),
            size,
        ) == 0
            && cloaked != 0
        {
            return None;
        }
        let mut rect = RECT::default();
        let size = size_of::<RECT>() as u32;
        let attribute = DWMWA_EXTENDED_FRAME_BOUNDS as u32;
        if DwmGetWindowAttribute(window, attribute, (&raw mut rect).cast(), size) != 0
            && GetWindowRect(window, &mut rect) == 0
        {
            return None;
        }
        (rect.right > rect.left && rect.bottom > rect.top).then(|| walk::Rect {
            left: f64::from(rect.left),
            top: f64::from(rect.top),
            right: f64::from(rect.right),
            bottom: f64::from(rect.bottom),
        })
    }
}

/// Other apps' ordinary windows taller than `minimum` pixels, front to back (`WindowEdgeWalk.visibleWindows`).
/// Only rectangles are read: no titles, no pixels.
fn foothold_windows(minimum: f64) -> Vec<walk::Target> {
    struct Found {
        own: u32,
        minimum: f64,
        list: Vec<walk::Target>,
    }
    unsafe extern "system" fn each(window: HWND, lparam: LPARAM) -> i32 {
        // SAFETY: lparam is the `Found` below, alive for the whole EnumWindows call.
        let found = unsafe { &mut *(lparam as *mut Found) };
        let mut pid = 0;
        // SAFETY: plain queries on a listed window.
        let (pid, tool) = unsafe {
            GetWindowThreadProcessId(window, &mut pid);
            (
                pid,
                GetWindowLongW(window, GWL_EXSTYLE) as u32 & WS_EX_TOOLWINDOW != 0,
            )
        };
        if pid != found.own
            && !tool
            && let Some(bounds) = window_bounds(window)
            && bounds.height() > found.minimum
        {
            found.list.push(walk::Target {
                id: window as isize,
                bounds,
            });
        }
        1
    }
    let mut found = Found {
        // SAFETY: no arguments.
        own: unsafe { GetCurrentProcessId() },
        minimum,
        list: Vec::new(),
    };
    // SAFETY: the callback only touches `found`, which outlives the call.
    unsafe { EnumWindows(Some(each), (&raw mut found) as LPARAM) };
    found.list
}

/// The bag's 사용한다 on a party member: the result line, the member afterwards and the bag, or None when the
/// item has no effect (nothing changes). The save follows on the coalesced timer.
fn use_item(
    item: &str,
    index: usize,
    slot: Option<usize>,
    name: &str,
    max_hp: u32,
    language: Language,
) -> Option<(String, PartyPokemon, pokeailday::items::Inventory)> {
    let data = pokeailday::items::catalog()
        .into_iter()
        .find(|i| i.id == item)?;
    with_app(|app| {
        let game = &mut app.game;
        let growth = if index == 0 { game.pet.clone() } else { None };
        let pokemon = game.party.get_mut(index)?;
        let line = pokeailday::recovery::apply(
            &data,
            pokemon,
            name,
            max_hp,
            slot,
            &mut game.inventory,
            language,
        )?;
        // A vitamin moves the maximum: HP follows it (`refreshLocalStats`), and raises friendship (VITAMIN).
        if pokeailday::recovery::effort_stat(item).is_some()
            && let Some(g) = growth.or_else(|| pokemon.growth.clone())
        {
            let catalog = Catalog::load();
            if let Some(dex) = catalog.species(&g.species).map(|s| s.dex) {
                pokemon.change_friendship(dex, g.level, pokeailday::pokemon::FRIENDSHIP_LEVEL_UP);
            }
            if let Some(stats) = pokemon.stats(&catalog, &g.species, g.level)
                && pokemon.hp > 0
            {
                pokemon.hp = (pokemon.hp + stats[0])
                    .saturating_sub(max_hp)
                    .clamp(1, stats[0]);
            }
        }
        let result = (line, pokemon.clone(), game.inventory.clone());
        app.mark_changed(by("useItem"));
        Some(result)
    })
}

/// `battlePartyItemEffect`: the result line and the Pokémon after `item`, with nothing used or saved.
fn preview_item(
    item: &pokeailday::items::ItemData,
    pokemon: &PartyPokemon,
    slot: Option<usize>,
    name: &str,
    max_hp: u32,
    language: Language,
) -> Option<(String, PartyPokemon)> {
    let mut inventory = with_app(|app| Some(app.game.inventory.clone()))?;
    let mut after = pokemon.clone();
    let line = pokeailday::recovery::apply(
        item,
        &mut after,
        name,
        max_hp,
        slot,
        &mut inventory,
        language,
    )?;
    let line = if pokemon.hp == 0 {
        language.t("{pokemon|은/는} 기절에서 회복했다!", &[("pokemon", name)])
    } else {
        line
    };
    Some((line, after))
}

/// What the Lounge reads from the save when it opens: `healProgress()` (0…1), the money and whether the
/// first-visit note is still owed.
fn lounge_state() -> (f64, u32, bool) {
    with_app(|app| {
        let charge = app.game.encounter.center_heal_progress(unix_now());
        Some((charge, app.game.money, !app.game.display.lounge_intro_seen))
    })
    .unwrap_or((0.0, 0, false))
}

/// The party as the panel shows it. The lead's growth is `save.pet`; the others carry their own
/// (`PartyPokemon.growth`).
fn leads(app: &App) -> Vec<panel::Lead> {
    app.game
        .party
        .iter()
        .enumerate()
        .filter_map(|(i, p)| {
            let g = if i == 0 {
                app.game.pet.as_ref()
            } else {
                p.growth.as_ref()
            }?;
            Some((g.species.clone(), g.level, g.experience, p.clone()))
        })
        .collect()
}

fn party_leads() -> Vec<panel::Lead> {
    with_app(|app| Some(leads(app))).unwrap_or_default()
}

/// `HGSSPCStorageView`'s storage and party, read from the save.
fn pc_state(language: Language) -> Option<pokeailday::ui::pc::Snapshot> {
    with_app(|app| {
        app.game
            .encounter
            .battle
            .is_none()
            .then(|| pokeailday::adventure::pc_snapshot(&app.game, unix_now(), language))
    })
}

/// One PC change on the save: the PC afterwards, or the refusal line. The pet follows a new lead.
fn pc_apply(
    op: &pokeailday::ui::pc::Op,
    language: Language,
) -> Option<Result<pokeailday::ui::pc::Snapshot, String>> {
    with_app(|app| {
        let now = unix_now();
        Some(
            match pokeailday::adventure::pc_apply(&mut app.game, op, now, language) {
                Err(line) => Err(line),
                Ok(lead_changed) => {
                    let release = matches!(op, pokeailday::ui::pc::Op::Release(_));
                    app.mark_changed(if release {
                        by("release")
                    } else {
                        Default::default()
                    });
                    if lead_changed {
                        app.reload_pet();
                        app.draw();
                    }
                    Ok(pokeailday::adventure::pc_snapshot(&app.game, now, language))
                }
            },
        )
    })
}

/// 이름 바꾸기 from the PC, for a party or boxed Pokémon.
fn rename_offer_by_id(
    id: &str,
    language: Language,
) -> Option<(pokeailday::adventure::NicknameOffer, String)> {
    with_app(|app| pokeailday::adventure::rename_offer_by_id(&app.game, id, language))
}

/// The settings screen's values (docs/specs/2026-12-13-windows-settings.md).
fn settings_state() -> Option<pokeailday::ui::settings::State> {
    with_app(|app| {
        let d = app.game.display;
        Some(pokeailday::ui::settings::State {
            notifications: !d.notifications_off,
            windows_accepts: windows_accepts_notifications(),
            language: d.language,
            system_korean: app.text.system_korean,
            lounge: !d.lounge_off,
            nearby: [
                !d.nearby_hidden,
                !d.trade_requests_off,
                !d.battle_requests_off,
            ],
            version: env!("CARGO_PKG_VERSION").to_owned(),
            update: pokeailday::ui::settings::Update::Idle,
            reset_failed: false,
        })
    })
}

/// `QUNS_ACCEPTS_NOTIFICATIONS`: no presentation, full-screen app or quiet hours is holding notifications back.
fn windows_accepts_notifications() -> bool {
    let mut state = 0;
    // SAFETY: writes one enum value.
    let ok =
        unsafe { windows_sys::Win32::UI::Shell::SHQueryUserNotificationState(&mut state) } >= 0;
    !ok || state == windows_sys::Win32::UI::Shell::QUNS_ACCEPTS_NOTIFICATIONS
}

/// `collectedUnownForms`, for the summary's 모은 모습.
fn unown_forms() -> Vec<String> {
    with_app(|app| Some(app.game.encounter.unown_forms.clone())).unwrap_or_default()
}

/// The party carries the keeper's egg, and whether it is ready to hatch.
fn egg_state() -> (bool, bool) {
    with_app(|app| {
        let egg = app.game.encounter.egg.as_ref();
        Some((egg.is_some(), egg.is_some_and(|e| e.is_ready_to_hatch())))
    })
    .unwrap_or_default()
}

/// The egg memo's Egg Watch line.
fn egg_watch() -> Option<String> {
    with_app(|app| pokeailday::adventure::egg_watch(&app.game, app.language()))
}

/// `eggOffer`.
fn egg_offer() -> Option<pokeailday::battle::egg::Offer> {
    with_app(|app| Some(pokeailday::adventure::egg_offer(&app.game)))
}

/// `receiveEgg`.
fn receive_egg() -> bool {
    with_app(|app| {
        let now = unix_now();
        if !pokeailday::adventure::receive_egg(&mut app.game, now as u64 ^ 0x9e37_79b9, now) {
            return Some(false);
        }
        app.mark_changed(by("receiveEgg"));
        app.draw();
        Some(true)
    })
    .unwrap_or(false)
}

/// `hatchEgg`: the baby's id, name, dex and shininess.
fn hatch_egg() -> Option<(String, String, u32, bool)> {
    with_app(|app| {
        let language = app.language();
        let seed = unix_now() as u64 ^ 0x5851_f42d;
        let baby = pokeailday::adventure::hatch_egg(&mut app.game, seed, language)?;
        app.mark_changed(by("hatchEgg"));
        app.draw();
        Some(baby)
    })
}

/// The Pet page: the display settings now, and whether there is a Pokémon to show.
fn pet_page_state() -> Option<(pokeailday::save::Display, bool)> {
    with_app(|app| Some((app.game.display, app.game.pet.is_some())))
}

/// Whether the main menu names the badge case 체육관·보스, and its icon.
fn badge_entry() -> Option<(bool, String)> {
    use pokeailday::ui::badges::{bosses_revealed, menu_icon};
    with_app(|app| Some((bosses_revealed(&app.game), menu_icon(&app.game))))
}

/// Settings' confirmed 데이터 초기화; false when it failed.
fn reset_adventure() -> bool {
    with_app(|app| Some(app.reset_adventure())).unwrap_or(false)
}

/// The battle in progress is an Elite Four run's, which a loss restarts.
fn league_battle() -> bool {
    use pokeailday::battle::johto::JohtoBoss;
    with_app(|app| JohtoBoss::from_raw(&app.game.encounter.battle.as_ref()?.gym.as_ref()?.id()))
        .is_some_and(|b| b != JohtoBoss::Silver)
}

/// A Pet page item, recorded from the page.
fn pet_page_perform(item: pokeailday::ui::pet_page::Item) {
    use pokeailday::ui::pet_page::{Item, from};
    let command = match item {
        Item::Open => MENU_OPEN,
        Item::Pin => MENU_PIN,
        Item::Mini => MENU_MINI,
        Item::Name => MENU_NAME,
        Item::Experience => MENU_EXPERIENCE,
        Item::Larger => MENU_LARGER,
        Item::Smaller => MENU_SMALLER,
        Item::GitHub => MENU_GITHUB,
        Item::Quit => MENU_QUIT,
    };
    with_app(|app| {
        app.menu_command_from(command, Some(from::PAGE));
        Some(())
    });
}

/// The slider moved: the desktop pet takes the size now; `record` (the drag ended) saves and records it once,
/// as 크게 or 작게 from where the drag began.
fn pet_page_scale(quarters: u8, record: Option<u8>) {
    use pokeailday::ui::pet_page::{Item, from};
    with_app(|app| {
        app.game.pet.as_ref()?;
        app.set_scale(quarters);
        let Some(start) = record else {
            return Some(());
        };
        app.mark_dirty();
        let now = app.game.display.scale_quarters;
        if now != start {
            let item = if now > start {
                Item::Larger
            } else {
                Item::Smaller
            };
            app.analytics.record(pokeailday::analytics::Event::new(
                "pet_menu_used",
                vec![("item", item.raw().into()), ("from", from::PAGE.into())],
            ));
        }
        Some(())
    });
}

/// The user gave the game panel this size (`savePanel`).
fn save_panel_size(zoom: f64, dragged: bool) {
    let zoom = (zoom * 1000.0).round() as u16;
    with_app(|app| {
        let display = &mut app.game.display;
        if (display.panel_zoom, display.panel_dragged) != (zoom, dragged) {
            (display.panel_zoom, display.panel_dragged) = (zoom, dragged);
            app.mark_dirty();
        }
        Some(())
    });
}

/// The 펫 page was opened: its 새로 goes away for good.
fn pet_page_seen() {
    with_app(|app| {
        if !app.game.display.pet_page_seen {
            app.game.display.pet_page_seen = true;
            app.mark_dirty();
        }
        Some(())
    });
}

/// The desktop figure for the Pet page's stage at `screen` pixels per desktop point.
fn pet_page_figure(screen: f64, facing: Option<bool>) -> Option<pokeailday::canvas::Image> {
    with_app(|app| {
        let surface = app.figure(screen, facing, pet_surface::Pose::STILL)?;
        Some(pokeailday::canvas::Image::from_bitmap(surface.bitmap))
    })
}

/// The Lounge's menu entry is on (`LoungeSetting.isOn`).
fn lounge_on() -> bool {
    with_app(|app| Some(!app.game.display.lounge_off)).unwrap_or(true)
}

/// A settings choice saved with the display settings. A new language also redraws the pet's name; it returns
/// the language now in use.
fn change_setting(action: &pokeailday::ui::settings::Action) -> Option<Language> {
    use pokeailday::ui::settings::Action;
    with_app(|app| {
        let d = &mut app.game.display;
        match *action {
            Action::Notifications(on) => {
                d.notifications_off = !on;
                if !on && d.first_activity_pending {
                    app.end_first_activity();
                }
                app.schedule_rematches();
            }
            Action::Lounge(on) => {
                if d.lounge_off == on {
                    app.analytics.record(pokeailday::analytics::Event::new(
                        "lounge_setting_changed",
                        vec![("enabled", on.into())],
                    ));
                }
                d.lounge_off = !on;
            }
            Action::Nearby(option, on) => {
                use pokeailday::ui::settings::Nearby;
                *match option {
                    Nearby::Visible => &mut d.nearby_hidden,
                    Nearby::Trades => &mut d.trade_requests_off,
                    Nearby::Battles => &mut d.battle_requests_off,
                } = !on;
                app.nearby_preferences_changed();
            }
            Action::Language(choice) => {
                d.language = choice;
                let korean = choice.korean(app.text.system_korean);
                if korean != app.text.korean {
                    app.text.korean = korean;
                    app.reload_pet();
                }
                app.schedule_rematches();
            }
            _ => return Some(app.language()),
        }
        app.mark_dirty();
        Some(app.language())
    })
}

/// `recordDisplay`: what a screen showed, as events; a consumed first-display marker is saved with the game.
fn record_display(display: pokeailday::analytics::display::Display) {
    with_app(|app| {
        let events = app.display.resolve(display, &mut app.game);
        if events.is_empty() {
            return Some(());
        }
        app.mark_dirty();
        for event in events {
            app.analytics.record(event);
        }
        Some(())
    });
}

/// Hands one analytics event from a screen to the sending thread.
fn record(event: pokeailday::analytics::Event) {
    with_app(|app| {
        app.analytics.record(event);
        Some(())
    });
}

fn inventory() -> pokeailday::items::Inventory {
    with_app(|app| Some(app.game.inventory.clone())).unwrap_or_default()
}

/// Opens a page or a Windows settings link in its default handler. Only `https:` and `ms-settings:`.
fn open_link(link: &str) {
    if !(link.starts_with("https://") || link.starts_with("ms-settings:")) {
        return;
    }
    let (verb, target) = (wide("open"), wide(link));
    // The shell can take a while to start the browser: a worker waits for it, not the UI thread.
    std::thread::spawn(move || {
        // SAFETY: plain shell call with our own strings.
        unsafe {
            windows_sys::Win32::UI::Shell::ShellExecuteW(
                std::ptr::null_mut(),
                verb.as_ptr(),
                target.as_ptr(),
                std::ptr::null(),
                std::ptr::null(),
                windows_sys::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL,
            )
        };
    });
}

/// `onIntroShown`.
fn lounge_intro_shown() {
    with_app(|app| {
        app.game.display.lounge_intro_seen = true;
        app.mark_dirty();
        Some(())
    });
}

/// `onHeal`: heals the party on the save; the outcome and the party afterwards. The save follows on the coalesced
/// timer.
fn center_heal() -> Option<(pokeailday::adventure::CenterHeal, Vec<PartyPokemon>)> {
    with_app(|app| {
        let outcome = pokeailday::adventure::heal_at_center(&mut app.game, unix_now());
        if outcome == pokeailday::adventure::CenterHeal::Healed {
            app.mark_changed(by("rest"));
        }
        Some((outcome, app.game.party.clone()))
    })
}

/// `onVend`: one can from the Lounge's machine, with HGSS's 1-in-64 bonus; the outcome, the money and the bag.
fn vend(
    item: &str,
) -> Option<(
    pokeailday::adventure::Vending,
    u32,
    pokeailday::items::Inventory,
)> {
    with_app(|app| {
        let bonus = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .is_ok_and(|d| d.subsec_nanos() % 64 == 0);
        let money = app.game.money;
        let outcome = pokeailday::adventure::vend(&mut app.game, item, bonus)?;
        if app.game.money != money {
            app.mark_dirty();
        }
        Some((outcome, app.game.money, app.game.inventory.clone()))
    })
}

/// The shop's products, the money and the stones' one-time notice (`storeContent` and its `onAppear`).
/// With a BP counter, its prizes and the BP balance instead (`exchangeContent`).
fn shop_state(
    counter: Option<Counter>,
    language: Language,
) -> Option<(Vec<pokeailday::ui::shop::Entry>, u32, Option<String>)> {
    with_app(|app| {
        if let Some(counter) = counter {
            let entries = pokeailday::shop::exchange_entries(&app.game, counter, language);
            return Some((entries, app.game.battle_points, None));
        }
        let notice = pokeailday::shop::take_stone_notice(&mut app.game, language);
        if notice.is_some() {
            app.mark_dirty();
        }
        let entries = pokeailday::shop::entries(&app.game, language);
        Some((entries, app.game.money, notice))
    })
}

/// `onPurchase`: the result line, the products, the balance (yen, or BP at a counter) and the bag afterwards.
fn buy(
    counter: Option<Counter>,
    item: &str,
    quantity: u32,
    language: Language,
) -> Option<(
    String,
    Vec<pokeailday::ui::shop::Entry>,
    u32,
    pokeailday::items::Inventory,
)> {
    with_app(|app| {
        let (bought, entries, balance) = match counter {
            Some(c) => {
                let done = pokeailday::shop::exchange(&mut app.game, item, quantity);
                let entries = pokeailday::shop::exchange_entries(&app.game, c, language);
                (done, entries, app.game.battle_points)
            }
            None => {
                let done = pokeailday::shop::purchase(&mut app.game, item, quantity);
                (
                    done,
                    pokeailday::shop::entries(&app.game, language),
                    app.game.money,
                )
            }
        };
        let line = if bought {
            // BP prizes are no game command on macOS; the shop is `purchase`.
            app.mark_changed(if counter.is_none() {
                by("purchase")
            } else {
                Default::default()
            });
            if counter.is_some() {
                pokeailday::shop::exchanged_line(item, quantity, language)
            } else {
                pokeailday::shop::bought_line(item, quantity, language)
            }
        } else {
            // The screen offers no more than `purchasable`; a refusal can only come from a change meanwhile.
            entries
                .iter()
                .find(|e| e.item == item)
                .and_then(|e| e.refusal.clone())
                .unwrap_or_default()
        };
        Some((line, entries, balance, app.game.inventory.clone()))
    })
}

/// TRASH and MOVE in the bag: `change` edits the inventory; the bag afterwards when it changed.
fn change_bag(
    change: impl FnOnce(&mut pokeailday::items::Inventory, &[pokeailday::items::ItemData]) -> bool,
) -> Option<pokeailday::items::Inventory> {
    let catalog = pokeailday::items::catalog();
    with_app(|app| {
        if !change(&mut app.game.inventory, &catalog) {
            return None;
        }
        app.mark_dirty();
        Some(app.game.inventory.clone())
    })
}

/// Runs a battle command on the save (`performLocalCommand`).
fn battle_command(
    command: &pokeailday::adventure::Command,
) -> Option<pokeailday::adventure::Outcome> {
    with_app(|app| {
        let language = app.language();
        let now = unix_now();
        let seed = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(1, |d| d.as_nanos() as u64);
        use pokeailday::adventure::Command;
        let name = match command {
            Command::Start => "startBattle",
            Command::Fight(_) => "strike",
            Command::Run => "runAway",
            Command::Capture(_) => "capture",
            Command::Switch(_) => "switchGym",
            Command::StartGym(_) => "startGym",
            Command::RematchGym(..) => "rematchGym",
            Command::StartSpecialTrainer(..) => "startTrainerBattle",
            Command::StartJohtoGym(_) => "startJohtoGym",
            Command::RematchJohtoGym(..) => "rematchJohtoGym",
            Command::StartJohtoBoss(..) => "startJohtoBoss",
            Command::Forfeit => "forfeitGym",
            Command::UseItem { .. } => "useItem",
        };
        // A Run during battle either exits it or explains a normal restriction.
        let before =
            pokeailday::adventure::check_rejection(&app.game, command).then(|| app.game.clone());
        let outcome = pokeailday::adventure::command(&mut app.game, language, now, seed, command);
        if before.as_ref() == Some(&app.game) {
            app.analytics.record(pokeailday::analytics::Event::new(
                "battle_blocked",
                vec![("reason", "rejected".into()), ("command", name.into())],
            ));
        }
        let lost = outcome.pages.iter().any(|p| p.stage.is_some());
        app.mark_changed(pokeailday::analytics::transition::Cause {
            command: Some(name),
            lost,
        });
        app.draw();
        Some(outcome)
    })
}

/// A gym battle is in progress: a Gym Leader, Green, Red or a Johto boss, not a gauge trainer (Run asks to
/// forfeit).
fn gym_battle() -> bool {
    with_app(|app| {
        Some(
            app.game
                .encounter
                .battle
                .as_ref()?
                .gym
                .as_ref()?
                .trainer
                .is_none(),
        )
    })
    .unwrap_or(false)
}

/// `gymId` of the battle in progress.
fn gym_id() -> Option<String> {
    with_app(|app| Some(app.game.encounter.battle.as_ref()?.gym.as_ref()?.id()))
}

/// `GymChallenge.opponentCount` for the gym battle in progress.
fn gym_opponents() -> usize {
    with_app(|app| Some(app.game.encounter.battle.as_ref()?.gym.as_ref()?.count)).unwrap_or(0)
}

/// The Trainer Card picture is Lyra's.
fn trainer_female() -> bool {
    with_app(|app| Some(app.game.trainer.as_ref()?.appearance == "female")).unwrap_or(false)
}

/// Badges won so far (Kanto, Johto).
fn badge_count() -> (usize, usize) {
    with_app(|app| {
        let johto = app.game.encounter.earned_johto_badges.len();
        Some((pokeailday::adventure::gym_tier(&app.game) as usize, johto))
    })
    .unwrap_or_default()
}

/// The gauge trainer the battle in progress is against.
fn gauge_trainer() -> Option<&'static pokeailday::battle::trainers::TrainerClass> {
    with_app(|app| {
        app.game
            .encounter
            .battle
            .as_ref()?
            .gym
            .as_ref()?
            .trainer_class()
    })
}

/// `localForfeitMoneyLoss` for the gym battle in progress.
fn forfeit_loss() -> Option<i64> {
    with_app(|app| pokeailday::adventure::forfeit_loss(&app.game))
}

/// `pendingRedReward`: the region whose case the Red reward offers.
fn red_reward_pending() -> Option<&'static str> {
    with_app(|app| pokeailday::adventure::pending_red_reward(&app.game))
}

/// `claimRedReward`: the species to the party or the first free box, saved (a failed write keeps it in memory and
/// retries, so the result is always what the save now holds).
fn claim_red_reward(
    species: &str,
    language: Language,
) -> Option<pokeailday::ui::red_reward::RewardResult> {
    use pokeailday::adventure::RedRewardClaim;
    use pokeailday::ui::red_reward::{Claim, RewardResult};
    let seed = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(1, |d| d.as_nanos() as u64);
    with_app(|app| {
        let claim =
            pokeailday::adventure::claim_red_reward(&mut app.game, species, seed, unix_now());
        let claim = match claim {
            RedRewardClaim::Party(_) => Claim::Party,
            RedRewardClaim::Box(i) => Claim::Box(app.game.encounter.storage.name(i, language)),
            RedRewardClaim::NoRoom => Claim::NoRoom,
            RedRewardClaim::Refused => Claim::Refused,
        };
        if matches!(claim, Claim::Party | Claim::Box(_)) {
            app.mark_dirty();
        }
        Some(RewardResult::Received {
            species: species.to_owned(),
            claim,
        })
    })
}

/// `HGSSGymChallengeView`'s case, read from the save at the local time now.
fn badge_case(language: Language) -> Option<pokeailday::ui::badges::Model> {
    let clock = local_clock();
    with_app(|app| {
        Some(pokeailday::ui::badges::Model::new(
            &app.game, language, clock,
        ))
    })
}

/// The local clock the badge case checks schedules against.
pub(super) fn local_clock() -> pokeailday::ui::badges::Clock {
    let now = local_time();
    pokeailday::ui::badges::Clock {
        now: unix_now(),
        weekday: u32::from(now.wDayOfWeek) + 1,
        hour: u32::from(now.wHour),
        second_of_day: u32::from(now.wHour) * 3_600
            + u32::from(now.wMinute) * 60
            + u32::from(now.wSecond),
        date: (
            i32::from(now.wYear),
            u32::from(now.wMonth),
            u32::from(now.wDay),
        ),
    }
}

fn local_time() -> windows_sys::Win32::Foundation::SYSTEMTIME {
    let mut now = windows_sys::Win32::Foundation::SYSTEMTIME::default();
    // SAFETY: fills a struct we own.
    unsafe { windows_sys::Win32::System::SystemInformation::GetLocalTime(&mut now) };
    now
}

/// GIVE: hands bag `item` to party member `index`; the outcome and the bag afterwards.
fn give_item(
    item: &str,
    index: usize,
) -> Option<(
    Result<(), pokeailday::items::HeldRejection>,
    pokeailday::items::Inventory,
)> {
    let catalog = pokeailday::items::catalog();
    let data = catalog.iter().find(|i| i.id == item)?;
    with_app(|app| {
        let game = &mut app.game;
        let pokemon = game.party.get_mut(index)?;
        let result =
            pokeailday::items::give(&catalog, data, &mut pokemon.held_item, &mut game.inventory);
        let bag = game.inventory.clone();
        if result.is_ok() {
            app.mark_dirty();
        }
        Some((result, bag))
    })
}

/// `chooseLocalMove`: party member `index` takes its first waiting move into `slot` (-1 gives it up).
fn choose_move(index: usize, learned: pokeailday::pokemon::MoveSlot, slot: i32) -> bool {
    with_app(|app| {
        let changed = app.game.party.get_mut(index)?.choose_move(learned, slot);
        if changed {
            app.mark_changed(by("learnMove"));
        }
        Some(changed)
    })
    .unwrap_or(false)
}

/// `nicknameOfferPokemon` from the save, for a panel opened after the battle.
fn nickname_offer() -> Option<pokeailday::adventure::NicknameOffer> {
    with_app(|app| {
        let language = app.language();
        pokeailday::adventure::pending_nickname_offer(&app.game, language)
    })
}

/// `renamePokemon` (true) or `dismissNicknameOffer` (`text` None). False when the name could not be stored.
/// `setTrainer(name:appearance:)` from the Trainer Card: the card keeps its ID.
fn set_trainer(name: &str, male: bool) -> bool {
    with_app(|app| {
        let trainer = app.game.trainer.as_mut()?;
        trainer.name = name.to_owned();
        trainer.appearance = if male { "male" } else { "female" }.to_owned();
        app.mark_dirty();
        app.draw();
        // Nearby trainers see the new card (`refreshNearbyPresence`).
        app.nearby_presence(true);
        Some(true)
    })
    .unwrap_or(false)
}

fn settle_nickname(id: &str, text: Option<&str>) -> bool {
    with_app(|app| {
        let done = match text {
            Some(text) => {
                let renamed = pokeailday::adventure::rename(&mut app.game, id, text);
                if renamed && app.game.lead().is_some_and(|p| p.id == id) {
                    app.reload_pet();
                }
                renamed
            }
            None => {
                // `dismissNicknameOffer` only for the Pokémon asked about; a cancelled 이름 바꾸기 keeps the offer.
                if app.game.encounter.nickname_offer.as_deref() == Some(id) {
                    app.game.encounter.nickname_offer = None;
                }
                true
            }
        };
        app.mark_dirty();
        app.draw();
        Some(done)
    })
    .unwrap_or(false)
}

/// `swapPokemon` / `chooseActive`; the pet changes with a new lead.
fn swap_party(a: usize, b: usize) -> bool {
    with_app(|app| {
        if !pokeailday::adventure::swap_party(&mut app.game, a, b) {
            return Some(false);
        }
        // A new lead is `chooseActive`; other moves in the party are no game command on macOS.
        app.mark_changed(if a == 0 || b == 0 {
            by("chooseActive")
        } else {
            Default::default()
        });
        if a == 0 || b == 0 {
            app.reload_pet();
        }
        app.draw();
        Some(true)
    })
    .unwrap_or(false)
}

/// 이름 바꾸기 for party member `index`, and the member's nickname read back.
fn rename_offer(
    index: usize,
    language: Language,
) -> Option<(pokeailday::adventure::NicknameOffer, String)> {
    with_app(|app| pokeailday::adventure::rename_offer(&app.game, index, language))
}

fn party_nickname(index: usize) -> Option<Option<String>> {
    with_app(|app| Some(app.game.party.get(index)?.nickname.clone()))
}

/// `acceptEvolution` / `cancelEvolution` for party member `index`; the member afterwards.
fn settle_evolution(index: usize, accept: bool) -> Option<pokeailday::pokemon::PartyPokemon> {
    with_app(|app| {
        let changed = pokeailday::adventure::settle_evolution(&mut app.game, index, accept)?;
        app.mark_changed(by(if accept {
            "acceptEvolution"
        } else {
            "cancelEvolution"
        }));
        if index == app.game.lead_index() && changed.0 != changed.1 {
            app.reload_pet();
        }
        app.draw();
        app.game.party.get(index).cloned()
    })
}

/// `relearnableMoves` for party member `index`.
fn relearnable(index: usize) -> Vec<u16> {
    with_app(|app| {
        Some(pokeailday::adventure::relearnable(
            &app.game,
            &Catalog::load(),
            index,
        ))
    })
    .unwrap_or_default()
}

/// `relearnMove`: the member and the bag afterwards, or None when the save refused.
fn relearn(
    index: usize,
    move_id: u16,
    slot: usize,
) -> Option<(
    pokeailday::pokemon::PartyPokemon,
    pokeailday::items::Inventory,
)> {
    with_app(|app| {
        if !pokeailday::adventure::relearn(&mut app.game, index, move_id, slot) {
            return None;
        }
        app.mark_dirty();
        Some((
            app.game.party.get(index)?.clone(),
            app.game.inventory.clone(),
        ))
    })
}

/// `evolutionStoneTarget` for each party member: whether `item` fits it.
fn stone_targets(item: &str) -> Vec<bool> {
    with_app(|app| {
        Some(
            (0..app.game.party.len())
                .map(|i| pokeailday::adventure::stone_target(&app.game, i, item).is_some())
                .collect(),
        )
    })
    .unwrap_or_default()
}

fn stone_target(index: usize, item: &str) -> Option<String> {
    with_app(|app| pokeailday::adventure::stone_target(&app.game, index, item))
}

/// `useEvolutionStone`: the member afterwards; the pet changes when it is the lead.
fn use_stone(
    index: usize,
    item: &str,
) -> Option<(
    pokeailday::pokemon::PartyPokemon,
    pokeailday::items::Inventory,
)> {
    with_app(|app| {
        if !pokeailday::adventure::use_stone(&mut app.game, index, item) {
            return None;
        }
        app.mark_dirty();
        if index == app.game.lead_index() {
            app.reload_pet();
        }
        app.draw();
        Some((
            app.game.party.get(index)?.clone(),
            app.game.inventory.clone(),
        ))
    })
}

/// `MachineLearning.status` of each party member for the TM/HM move `move_id`.
fn machine_statuses(move_id: u16) -> Vec<pokeailday::adventure::MachineStatus> {
    with_app(|app| {
        let data = pokeailday::battle::data::Data::load();
        Some(
            (0..app.game.party.len())
                .map(|i| pokeailday::adventure::machine_status(&app.game, &data, i, move_id))
                .collect(),
        )
    })
    .unwrap_or_default()
}

/// `teachMachine`: the member and the bag afterwards, or None when the save refused.
fn teach_machine(
    index: usize,
    item: &str,
    slot: usize,
) -> Option<(
    pokeailday::pokemon::PartyPokemon,
    pokeailday::items::Inventory,
)> {
    with_app(|app| {
        if !pokeailday::adventure::teach_machine(&mut app.game, index, item, slot) {
            return None;
        }
        app.mark_dirty();
        Some((
            app.game.party.get(index)?.clone(),
            app.game.inventory.clone(),
        ))
    })
}

/// TAKE: party member `index`'s held item back into the bag.
fn take_item(
    index: usize,
) -> Option<(
    Result<(), pokeailday::items::HeldRejection>,
    pokeailday::items::Inventory,
)> {
    let catalog = pokeailday::items::catalog();
    with_app(|app| {
        let game = &mut app.game;
        let pokemon = game.party.get_mut(index)?;
        let result = pokeailday::items::take(&catalog, &mut pokemon.held_item, &mut game.inventory);
        let bag = game.inventory.clone();
        if result.is_ok() {
            app.mark_dirty();
        }
        Some((result, bag))
    })
}

fn with_app<T>(f: impl FnOnce(&mut App) -> Option<T>) -> Option<T> {
    APP.with(|slot| slot.try_borrow_mut().ok()?.as_mut().and_then(f))
}

/// Modal loops (the menu, window destruction) run with the state released, so messages that arrive
/// meanwhile, such as new tokens, are still handled.
unsafe extern "system" fn window_proc(
    window: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    let is_tray_menu =
        message == WM_APP_TRAY && matches!(lparam as u32, WM_RBUTTONUP | WM_CONTEXTMENU);
    if message == WM_NCRBUTTONUP || is_tray_menu {
        let items = with_app(|app| {
            Some(if is_tray_menu {
                app.tray_menu()
            } else {
                app.pet_menu()
            })
        });
        if let Some(items) = items {
            let command = show_menu(window, &items);
            let from = if is_tray_menu {
                pokeailday::ui::pet_page::from::MENU_BAR
            } else {
                pokeailday::ui::pet_page::from::PET
            };
            with_app(|app| {
                app.menu_command_from(command, Some(from));
                Some(())
            });
        }
        return 0;
    }
    // macOS taps the pet after `DragGesture(minimumDistance: 5)` fails: a press that is released before the
    // drag distance opens the panel; one that moves goes on to the system move loop below.
    if message == WM_NCLBUTTONDOWN && wparam == HTCAPTION as usize {
        let at = POINT {
            x: i32::from(lparam as i16),
            y: i32::from((lparam >> 16) as i16),
        };
        // SAFETY: DragDetect runs its own short mouse loop; no borrow is held.
        if unsafe { DragDetect(window, at) } == 0 {
            open_panel(window);
            return 0;
        }
    }
    if message == WM_APP_OPEN_PANEL {
        if !panel::is_open() {
            open_panel(window);
        } else {
            panel::go_to_request();
        }
        return 0;
    }
    if message == WM_DESTROY {
        // SAFETY: ends the message loop in `run`.
        unsafe { PostQuitMessage(0) };
        return 0;
    }
    // Re-entrant calls (SetWindowPos sends messages while a handler runs) fall through to the default.
    if message == WM_APP_PET_ART {
        // SAFETY: the worker sent a `Box<PetArt>` and gave up ownership; it is taken only once borrowed.
        let taken = with_app(|app| {
            app.pet_art_ready(*unsafe { Box::from_raw(lparam as *mut PetArt) });
            Some(())
        });
        if taken.is_none() {
            // SAFETY: busy (a nested message): handle it once the current handler returns.
            unsafe { PostMessageW(window, message, wparam, lparam) };
        }
        return 0;
    }
    let handled = with_app(|app| handle(app, message, wparam, lparam));
    if message == WM_ENDSESSION && wparam != 0 && handled.is_some() {
        finish_award();
    }
    if message == WM_APP_USAGE && handled.is_none() {
        // SAFETY: never drop earned tokens; handle them once the current handler returns.
        unsafe { PostMessageW(window, message, wparam, lparam) };
        return 0;
    }
    if message == WM_CLOSE && handled.is_some() {
        // SAFETY: the state was saved in `close`; destroying sends WM_DESTROY, handled above.
        unsafe { DestroyWindow(window) };
    }
    // SAFETY: default processing for everything we did not consume.
    handled.unwrap_or_else(|| unsafe { DefWindowProcW(window, message, wparam, lparam) })
}

/// The local calendar day of a Unix time (`FileTimeToLocalFileTime` applies the zone and daylight saving).
fn local_date(unix: i64) -> Option<(i32, u32, u32)> {
    let ticks = u64::try_from(unix).ok()?.checked_mul(10_000_000)? + 116_444_736_000_000_000;
    let utc = FILETIME {
        dwLowDateTime: ticks as u32,
        dwHighDateTime: (ticks >> 32) as u32,
    };
    let mut local = FILETIME {
        dwLowDateTime: 0,
        dwHighDateTime: 0,
    };
    // SAFETY: plain conversion between two FILETIMEs we own.
    if unsafe { FileTimeToLocalFileTime(&utc, &mut local) } == 0 {
        return None;
    }
    let local = (u64::from(local.dwHighDateTime) << 32) | u64::from(local.dwLowDateTime);
    let days = (local / 10_000_000).checked_sub(11_644_473_600)? / 86_400;
    Some(trainer_card::civil(days as i64))
}

struct MenuItem {
    id: usize,
    label: Vec<u16>,
    /// `MF_CHECKED`, `MF_GRAYED` and the like.
    flags: u32,
}

impl MenuItem {
    fn new(id: usize, label: String, flags: u32) -> Self {
        MenuItem {
            id,
            label: wide(label),
            flags,
        }
    }
    fn separator() -> Self {
        MenuItem {
            id: MENU_SEPARATOR,
            label: wide(""),
            flags: MF_SEPARATOR,
        }
    }
}

fn show_menu(window: HWND, items: &[MenuItem]) -> usize {
    // SAFETY: the menu is created and destroyed within this call; labels outlive it.
    unsafe {
        let menu = CreatePopupMenu();
        for item in items {
            AppendMenuW(menu, MF_STRING | item.flags, item.id, item.label.as_ptr());
        }
        let mut cursor = POINT::default();
        GetCursorPos(&mut cursor);
        SetForegroundWindow(window);
        let command = TrackPopupMenu(
            menu,
            TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY,
            cursor.x,
            cursor.y,
            0,
            window,
            std::ptr::null(),
        );
        PostMessageW(window, WM_NULL, 0, 0);
        DestroyMenu(menu);
        command as usize
    }
}

fn handle(app: &mut App, message: u32, wparam: WPARAM, lparam: LPARAM) -> Option<LRESULT> {
    match message {
        WM_NCHITTEST => Some(HTCAPTION as LRESULT),
        WM_ENTERSIZEMOVE => {
            app.dragging = true;
            app.update_dance();
            Some(0)
        }
        WM_EXITSIZEMOVE => {
            let mut rect = RECT::default();
            unsafe { GetWindowRect(app.window, &mut rect) };
            app.rest = POINT {
                x: rect.left,
                y: rect.top,
            };
            app.game.window_x = rect.left;
            app.game.window_y = rect.top;
            app.dragging = false;
            app.mark_dirty();
            app.drop_pet();
            app.update_dance();
            Some(0)
        }
        WM_TIMER => {
            match wparam {
                TIMER_DANCE => app.dance_step(),
                TIMER_WALK => app.walk_step(),
                TIMER_SAVE => app.flush(),
                TIMER_DESKTOP => app.sample_desktop(),
                TIMER_ENCOUNTER => app.encounter_due(),
                trade::TIMER_TRADE => app.on_trade_timer(),
                id @ (link_battle::TIMER_BATTLE_MAIN | link_battle::TIMER_BATTLE_QUESTION) => {
                    app.on_battle_timer(id)
                }
                _ => {}
            }
            Some(0)
        }
        WM_APP_USAGE => {
            app.on_usage(wparam as u64, lparam != 0);
            Some(0)
        }
        WM_APP_FOREGROUND => {
            app.on_foreground();
            Some(0)
        }
        trade::WM_APP_LINK => {
            app.on_link();
            Some(0)
        }
        link_battle::WM_APP_BATTLE_LINK => {
            app.on_battle_link();
            Some(0)
        }
        WM_APP_TRAY => {
            if lparam as u32 == WM_LBUTTONUP {
                app.set_shown(!app.shown);
            } else if lparam as u32 == NIN_BALLOONUSERCLICK {
                // A notice was clicked: the pet comes back to answer it, and a nearby session still there opens
                // its screen (macOS `openGameNotification`); a request already answered says so.
                app.set_shown(true);
                if let Some(battle) = app.open_nearby_notice() {
                    panel::open_request(battle);
                    // SAFETY: a post to our own window.
                    unsafe { PostMessageW(app.window, WM_APP_OPEN_PANEL, 0, 0) };
                } else if (app.trade.center.is_open || app.link_battle.center.is_open)
                    && !panel::is_open()
                {
                    // SAFETY: a post to our own window.
                    unsafe { PostMessageW(app.window, WM_APP_OPEN_PANEL, 0, 0) };
                }
            }
            Some(0)
        }
        WM_APP_SHOW => {
            app.set_shown(true);
            Some(0)
        }
        WM_APP_TOAST => {
            use pokeailday::notices::Click;
            if let Some(click) = Click::from_number(wparam) {
                app.set_shown(true);
                match click {
                    Click::Guide(code) => {
                        app.analytics.record(pokeailday::analytics::Event::new(
                            "activity_guide_opened",
                            vec![("notice", code.into())],
                        ));
                    }
                    Click::Rematch(badge) => panel::request_badge(badge),
                }
                // SAFETY: a post to our own window.
                unsafe { PostMessageW(app.window, WM_APP_OPEN_PANEL, 0, 0) };
            }
            Some(0)
        }
        // Ctrl+Q from the panel; Ctrl+/Ctrl− zoom the panel itself.
        WM_APP_SHORTCUT => {
            app.quit_reason = Some("shortcut");
            app.menu_command(MENU_QUIT);
            Some(0)
        }
        // The rematch toasts are scheduled again on the new clock or time zone.
        WM_TIMECHANGE => {
            app.rematch_toasts = None;
            app.schedule_rematches();
            Some(0)
        }
        // The taskbar moved, resized or hid, or a display changed: an unpinned pet that is not walking would float
        // at the old floor, so it stands again (macOS d03a9474, the Dock changing size).
        WM_SETTINGCHANGE if wparam == SPI_SETWORKAREA as usize => {
            app.drop_pet();
            Some(0)
        }
        WM_DISPLAYCHANGE => {
            app.drop_pet();
            Some(0)
        }
        WM_POWERBROADCAST if wparam == PBT_POWERSETTINGCHANGE as usize => {
            // SAFETY: for PBT_POWERSETTINGCHANGE, lparam points at a POWERBROADCAST_SETTING.
            app.on_power(unsafe { &*(lparam as *const POWERBROADCAST_SETTING) });
            Some(1)
        }
        WM_WTSSESSION_CHANGE => {
            match wparam as u32 {
                WTS_SESSION_LOCK => app.locked = true,
                WTS_SESSION_UNLOCK => app.locked = false,
                _ => return Some(0),
            }
            // A locked PC is not listed nearby and takes no request (macOS `setNearbyVisible`).
            app.nearby_presence(false);
            app.update_dance();
            Some(0)
        }
        WM_DPICHANGED => {
            app.draw();
            app.place();
            Some(0)
        }
        WM_ENDSESSION if wparam != 0 => {
            app.flush();
            app.saver.finish();
            app.quit_reason = Some("systemShutdown");
            app.record_quit();
            Some(0)
        }
        WM_CLOSE => {
            app.close();
            Some(0)
        }
        _ if message == app.taskbar_created && message != 0 => {
            app.tray(NIM_ADD);
            if !app.game.display.notifications_off {
                app.prepare_balloon_icon();
            }
            Some(0)
        }
        _ => None,
    }
}

/// The analytics cause of a macOS game command (`GameCommand.name`).
fn by(command: &'static str) -> pokeailday::analytics::transition::Cause<'static> {
    pokeailday::analytics::transition::Cause {
        command: Some(command),
        lost: false,
    }
}

/// Unix seconds now.
fn unix_now() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_secs() as i64)
}

/// The exe's icon resource #1 (scripts/make-icon.py) at the small or large system size; the generic app icon when
/// the build has none. Shared icons (`LR_SHARED`) are never destroyed.
pub(crate) fn app_icon(small: bool) -> HICON {
    // SAFETY: plain resource and metric queries; MAKEINTRESOURCE(1) is an id, not a pointer.
    unsafe {
        let (w, h) = if small {
            (GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON))
        } else {
            (GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON))
        };
        let icon = LoadImageW(
            GetModuleHandleW(std::ptr::null()),
            std::ptr::without_provenance(1),
            IMAGE_ICON,
            w,
            h,
            LR_SHARED,
        );
        if icon.is_null() {
            LoadIconW(std::ptr::null_mut(), IDI_APPLICATION)
        } else {
            icon
        }
    }
}

/// An icon from `side`×`side` straight BGRA pixels (`Bitmap::icon`); null when GDI fails. The caller destroys it.
fn picture_icon(pixels: &[u8], side: u32) -> HICON {
    // SAFETY: the DIB is sized for `pixels`; both bitmaps are deleted here, the icon keeps its own copies.
    unsafe {
        let info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: side as i32,
                biHeight: -(side as i32),
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut bits = std::ptr::null_mut();
        let color = CreateDIBSection(
            std::ptr::null_mut(),
            &info,
            DIB_RGB_COLORS,
            &mut bits,
            std::ptr::null_mut(),
            0,
        );
        if color.is_null() || pixels.len() != (side * side * 4) as usize {
            if !color.is_null() {
                DeleteObject(color);
            }
            return std::ptr::null_mut();
        }
        std::ptr::copy_nonoverlapping(pixels.as_ptr(), bits.cast::<u8>(), pixels.len());
        // With 32-bit colour the alpha channel decides; the mask only has to exist.
        let mask = CreateBitmap(side as i32, side as i32, 1, 1, std::ptr::null());
        let icon = CreateIconIndirect(&ICONINFO {
            fIcon: 1,
            xHotspot: 0,
            yHotspot: 0,
            hbmMask: mask,
            hbmColor: color,
        });
        DeleteObject(color);
        if !mask.is_null() {
            DeleteObject(mask);
        }
        icon
    }
}

/// Opens or closes the panel next to the pet (a click on the pet, or a clicked trade notice).
fn open_panel(window: HWND) {
    let pet = with_app(|app| {
        let mut rect = RECT::default();
        // SAFETY: plain query on our own window.
        unsafe { GetWindowRect(app.window, &mut rect) };
        let lead = leads(app);
        let game = &app.game;
        let card = game.trainer.as_ref().map(|t| trainer_card::CardData {
            id_text: trainer_card::id_text(&t.id),
            name: t.name.clone(),
            male: t.appearance != "female",
            money: game.money,
            dex_count: game.party.len().min(1),
            badges: pokeailday::adventure::gym_tier(game) as usize,
            johto: (game.encounter.badges >= 8).then_some(game.encounter.earned_johto_badges.len()),
            started: game.adventure_started_at.and_then(local_date),
            link: {
                let (wins, losses, _) = pokeailday::link::battle::totals(game);
                (wins, losses)
            },
        });
        Some((
            rect,
            game.trainer.as_ref().map(|t| t.name.clone()),
            lead,
            card,
            game.inventory.clone(),
            app.gauge(),
        ))
    });
    if let Some((rect, trainer, lead, card, inventory, gauge)) = pet {
        panel::toggle(window, rect, trainer, lead, card, inventory, gauge);
    }
}
