//! The Win32 shell: one layered pet window, a tray icon and the transcript thread.
//! The UI thread sleeps in `GetMessageW`; at rest it has no timer at all. See the efficiency rules in
//! docs/specs/2026-12-06-windows-app.md.

mod analytics;
mod evolve;
mod fight;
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
    WPARAM,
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
use windows_sys::Win32::Storage::FileSystem::FileTimeToLocalFileTime;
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
use windows_sys::Win32::System::Threading::{CreateMutexW, GetCurrentProcessId};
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
/// A Ctrl shortcut from the game panel: wparam is the scale step, 0 quits.
pub(crate) const WM_APP_SHORTCUT: u32 = WM_APP + 4;
/// A worker read the lead's new pictures (`Box<PetArt>`).
const WM_APP_PET_ART: u32 = WM_APP + 5;
/// Another window came to the front (`EVENT_SYSTEM_FOREGROUND`).
const WM_APP_FOREGROUND: u32 = WM_APP + 6;
/// A trade notice was clicked: open the panel (outside the `APP` borrow), which comes back to the trade.
const WM_APP_OPEN_PANEL: u32 = WM_APP + 18;

const TIMER_DANCE: usize = 1;
const TIMER_SAVE: usize = 3;
const TIMER_WALK: usize = 4;
/// Samples the front desktop app's use every 2 s, only while a supported one is in front (macOS polls always).
const TIMER_DESKTOP: usize = 5;
const DESKTOP_SAMPLE_MS: u32 = 2_000;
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
/// A separator line in `show_menu`.
const MENU_SEPARATOR: usize = 0;

const CLASS_NAME: &str = "PokeAIldayPet";
/// Energy saver on Windows 11 24H2 and later, which replaces `GUID_POWER_SAVING_STATUS` (not in windows-sys yet).
const GUID_ENERGY_SAVER_STATUS: GUID = GUID::from_u128(0x550e8400_e29b_41d4_a716_446655440000);
const STARTERS: [(&str, &str, u32); 3] = [
    ("Bulbasaur", "이상해씨", 1),
    ("Charmander", "파이리", 4),
    ("Squirtle", "꼬부기", 7),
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
    rematch_toasts: Option<(bool, pokeailday::l10n::Language)>,
    /// Nearby trade: kept while the panel is hidden, ended when its screen closes.
    trade: trade::Runtime,
    /// Nearby battle: kept while the panel is hidden, ended when its screens close.
    link_battle: link_battle::Runtime,
    saver: saver::Saver,
    game: GameSave,
    dirty: bool,
    analytics: analytics::Analytics,
    /// The save as the last change left it, for the next change's events (`AnalyticsTransition`).
    seen: pokeailday::analytics::transition::Snapshot,
    /// `AnalyticsDisplayTracker`.
    display: pokeailday::analytics::display::Tracker,
    /// The lead's species and Dex number, so token growth does not load the catalog for every credit.
    lead_dex: Option<(String, u32)>,
    picture: Option<Bitmap>,
    /// Points per art pixel of `picture` before the pet's scale (`pet_layout::design`).
    design: f64,
    /// The last notification's picture. Explorer reads it after `Shell_NotifyIconW` returns and drops the
    /// toast when it is already gone, so it lives until the next notification or the exit.
    balloon_icon: HICON,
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

pub fn run() {
    let quit = std::env::args().any(|a| a == "--quit");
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
            if running.is_null() {
                // Still choosing a starter: the desktop briefcase answers instead.
                running = FindWindowW(wide(starter::INVITE_CLASS).as_ptr(), std::ptr::null());
            }
            if !running.is_null() {
                PostMessageW(running, if quit { WM_CLOSE } else { WM_APP_SHOW }, 0, 0);
            }
            return;
        }
    }

    let system_korean = unsafe { GetUserDefaultUILanguage() } & 0x3ff == 0x12;
    let mut text = Text {
        korean: system_korean,
        system_korean,
    };
    let Some(app_data) = std::env::var_os("APPDATA").map(PathBuf::from) else {
        return;
    };
    let store = SaveStore::new(&app_data.join("PokeAIlday").join("local-v1"));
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
        vec![("result", result.into())],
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
    let badges = game.encounter.badges.clamp(0, 8) as u32;
    launch.extend(pokeailday::analytics::transition::badge_events(
        &mut game.analytics,
        badges,
        None,
    ));
    launch.extend(game.analytics.take_completed_growth(now));
    dirty |= launch.len() > 1;
    for event in launch {
        analytics.record(event);
    }
    let nickname = game.party.first().and_then(|p| p.nickname.clone());
    let shiny = game.party.first().is_some_and(|p| p.shiny);
    let PetArt {
        picture,
        design,
        mini_icon,
        name,
        label,
        alerts,
    } = pet_art(&species, nickname, text.korean, shiny);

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
            seen: pokeailday::analytics::transition::Snapshot::of(&game),
            display: pokeailday::analytics::display::Tracker::new(&game),
            game,
            dirty,
            analytics,
            lead_dex: None,
            picture,
            design,
            balloon_icon: std::ptr::null_mut(),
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
        // What is pending at launch was there before: the first look only learns it.
        app.notify();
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
        panel::create(if text.korean {
            Language::Korean
        } else {
            Language::English
        });
        APP.with(|slot| *slot.borrow_mut() = Some(app));

        watch::spawn(window, watched_folders(), work_roots());

        let mut message = MSG::default();
        while GetMessageW(&mut message, std::ptr::null_mut(), 0, 0) > 0 {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    APP.with(|slot| slot.borrow_mut().take());
    panel::destroy();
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
    }
    if let (None, Some(appdata)) = (&codex_home, &appdata) {
        let orca = appdata
            .join("orca")
            .join("codex-runtime-home")
            .join("home")
            .join("sessions");
        add(orca, Kind::Transcripts(Provider::Codex));
    }
    if std::env::var_os("CLAUDE_CONFIG_DIR").is_none() {
        if let Some(appdata) = &appdata {
            add(appdata.join("orca").join("claude-profiles"), Kind::Profiles);
        }
        for work in work_roots() {
            add(work, Kind::Transcripts(Provider::Claude));
        }
    }
    folders
}

/// `POKEAILDAY_ASSETS`, then `PokemonSprites` beside the exe, then the private-assets checkout above it.
fn sprite_folder() -> Option<PathBuf> {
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

fn pet_art(species: &str, nickname: Option<String>, korean: bool, shiny: bool) -> PetArt {
    let catalog = Catalog::load();
    let entry = catalog.species(species);
    let label = nickname.unwrap_or_else(|| match (korean, entry) {
        (true, Some(entry)) => entry.korean.clone(),
        _ => species.to_owned(),
    });
    let dex = entry.map(|e| e.dex);
    let folder = sprite_folder();
    // `ShinyPetSprite`: `PokemonSprites/<dex>-shiny.png` on the plain sheet's frames, and the recoloured menu icon.
    let shiny_picture = |dex: u32, f: &std::path::Path| {
        let png = std::fs::read(f.join(format!("{dex}-shiny.png"))).ok()?;
        sprite::first_frame(&png, &std::fs::read(f.join(format!("{dex}.json"))).ok()?)
    };
    let icon = |dex: u32, f: &std::path::Path, suffix: &str| {
        sprite::load_png(
            &f.parent()?
                .join(format!("PokemonMenuIcons/menu-{dex}{suffix}.png")),
        )
    };
    let font = starter::font_folder().and_then(|f| std::fs::read(f.join("Galmuri9.ttf")).ok());
    let image = |b: Option<Bitmap>| b.map(pokeailday::canvas::Image::from_bitmap);
    let language = if korean {
        pokeailday::l10n::Language::Korean
    } else {
        pokeailday::l10n::Language::English
    };
    const BLACK: [u8; 4] = [0, 0, 0, 255];
    const WHITE: [u8; 4] = [255; 4];
    let picture = dex.zip(folder.as_ref()).and_then(|(dex, f)| {
        shiny
            .then(|| shiny_picture(dex, f))
            .flatten()
            .or_else(|| sprite::load(f, dex))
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
        mini_icon: dex.zip(folder.as_ref()).and_then(|(dex, f)| {
            shiny
                .then(|| icon(dex, f, "-shiny"))
                .flatten()
                .or_else(|| icon(dex, f, ""))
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
    /// Screen pixels per art pixel: two at 96 DPI and pet scale 1, as macOS draws two points per art pixel.
    fn scale(&self) -> f64 {
        pixels_per_art_pixel(
            window_dpi(self.window),
            self.game.display.scale(),
            self.design,
        )
    }

    /// Hands the picture to the compositor once. The window keeps its own copy, so every GDI object
    /// made here is released before returning; dancing only moves the window afterwards.
    /// EXP progress inside the level as the bar shows it, or `None` when "경험치 표시" is off.
    fn experience_fraction(&self) -> Option<f64> {
        let pet = self.game.pet.as_ref()?;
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
        let lead = self.game.party.first();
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
        let regular = self.picture.as_ref()?;
        let display = self.game.display;
        let pixels_per_point = f64::from(window_dpi(self.window).max(96)) / 96.0 * display.scale();
        let (art, pixels) = match (&self.mini_icon, display.mini) {
            (Some(icon), true) => (icon, nameplate::mini_pixels(regular, self.scale(), icon)),
            _ => (regular, self.scale()),
        };
        // `DesktopPetLayout.mirrorsSprite`: face the walking direction. Metapod's and Hitmonlee's sprites (and only
        // Metapod's menu icon) already face right.
        let species = self.game.pet.as_ref().map_or("", |p| p.species.as_str());
        let faces_right = species == "Metapod" || (species == "Hitmonlee" && !display.mini);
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
            mirrored: self.facing.is_some_and(|right| right != faces_right),
            name: self.name.as_ref().filter(|_| display.shows_name),
            experience: self.experience_fraction(),
            fainted: (kind == AlertKind::Fainted)
                .then_some(self.alerts.faint.as_ref())
                .flatten(),
            alert: alert.unwrap_or(pet_surface::Alert::None),
            pose: self.pose(),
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
            (&self.lead_dex, self.game.party.first(), &self.game.pet)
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
        for event in events {
            self.analytics.record(event);
        }
        if !self.dirty {
            self.dirty = true;
            // SAFETY: one-shot timer on our own window.
            unsafe { SetCoalescableTimer(self.window, TIMER_SAVE, SAVE_AFTER_MS, None, 5_000) };
        }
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
            .pet
            .as_ref()
            .map(|p| (p.species.clone(), p.level, p.experience));
        let pending = self
            .game
            .party
            .first()
            .and_then(|m| m.pending_evolution.clone());
        let mut grew_to = None;
        if let Some(pet) = &mut self.game.pet {
            let before = (pet.level, pet.experience, pet.remaining_tokens);
            let levels = pet.apply_tokens(tokens);
            if levels > 0
                && let Some(member) = self.game.party.first_mut()
            {
                let catalog = Catalog::load();
                member.level_changed(&catalog, &pet.species, before.0, pet.level);
                member.check_evolution(&catalog, &pet.species, pet.level);
            }
            if levels > 0 {
                grew_to = Some(pet.level);
            }
            if before != (pet.level, pet.experience, pet.remaining_tokens) {
                self.mark_dirty();
            }
        }
        if let Some((species, level, experience)) = credited {
            self.record_token_growth(tokens, &species, level, experience, pending);
        }
        if let Some(level) = grew_to {
            self.tray(NIM_MODIFY);
            if let Some(id) = self.game.party.first().map(|m| m.id.clone()) {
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
        if self.game.encounter.credit_tokens(tokens) | self.game.encounter.credit_heal(tokens) {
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

    fn wants_rematch_notices(&self) -> bool {
        self.game.encounter.badges >= 8 && !self.game.display.notifications_off
    }

    /// Hands Windows the rematch toasts for the next weeks when what they say changed, and on each start
    /// (`scheduleRematches`); none when there are fewer than eight badges or notices are off.
    fn schedule_rematches(&mut self) {
        let state = (self.wants_rematch_notices(), self.language());
        if self.rematch_toasts == Some(state) {
            return;
        }
        self.rematch_toasts = Some(state);
        let rematches = if state.0 {
            pokeailday::battle::gym::GymBadge::ALL
                .into_iter()
                .map(|badge| {
                    let notice = pokeailday::notices::rematch(badge, state.1);
                    toast::Rematch {
                        badge,
                        title: notice.title,
                        body: notice.body,
                    }
                })
                .collect()
        } else {
            Vec::new()
        };
        let icon = std::env::current_exe()
            .ok()
            .and_then(|exe| Some(exe.parent()?.join("app.ico")));
        toast::schedule(rematches, icon);
    }

    /// A tray balloon (a toast in the notification centre from Windows 10), unless notifications are off. Quiet
    /// hours and full-screen apps hold it back (`NIIF_RESPECT_QUIET_TIME`).
    fn balloon(&mut self, notice: &pokeailday::notices::Notice) {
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
        // SAFETY: a system metric query.
        let side = unsafe { GetSystemMetrics(SM_CXICON) }.max(16) as u32;
        let owned = self
            .picture
            .as_ref()
            .map(|p| picture_icon(&p.icon(side), side));
        data.hBalloonIcon = match owned {
            Some(icon) if !icon.is_null() => icon,
            _ => app_icon(false),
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
            if !self.balloon_icon.is_null() {
                DestroyIcon(self.balloon_icon);
            }
        }
        self.balloon_icon = owned.unwrap_or(std::ptr::null_mut());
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
        let tip = match &self.game.pet {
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

    /// The tray menu (Windows only).
    fn tray_menu(&self) -> Vec<MenuItem> {
        let toggle = if self.shown {
            self.text.pick("펫 숨기기", "Hide pet")
        } else {
            self.text.pick("펫 보이기", "Show pet")
        };
        vec![
            MenuItem::new(MENU_TOGGLE, toggle.to_owned(), 0),
            MenuItem::new(MENU_QUIT, self.text.pick("종료", "Quit").to_owned(), 0),
        ]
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
        let dpi = window_dpi(self.window);
        let design = self.design;
        let picture = |scale: f64| pixels_per_art_pixel(dpi, scale, design);
        // "크게 (⌘+)" -> "크게\tCtrl++".
        let shortcut = |source: &str, keys: &str| {
            let label = language.s(source);
            let title = label
                .rsplit_once(" (")
                .map_or(label.as_str(), |(title, _)| title);
            format!("{title}\t{keys}")
        };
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
                shortcut("크게 (⌘+)", "Ctrl++"),
                grey(display.can_step(1, picture)),
            ),
            MenuItem::new(
                MENU_SMALLER,
                shortcut("작게 (⌘−)", "Ctrl+−"),
                grey(display.can_step(-1, picture)),
            ),
            MenuItem::separator(),
            MenuItem::new(MENU_QUIT, language.s("종료"), 0),
        ]
    }

    /// "크게"/"작게": redraws at the next scale that looks different, around the pet's centre and inside the
    /// work area (macOS `PetDisplayPreferences.petFrame`).
    fn step_scale(&mut self, steps: i8) {
        let (dpi, design) = (window_dpi(self.window), self.design);
        let before = self.game.display;
        self.game
            .display
            .step_scale(steps, |scale| pixels_per_art_pixel(dpi, scale, design));
        if self.game.display == before {
            return;
        }
        self.redraw(true);
    }

    /// The lead evolved or was renamed: its pictures and name are read on a worker (`WM_APP_PET_ART`).
    fn reload_pet(&self) {
        let Some(species) = self.game.pet.as_ref().map(|p| p.species.clone()) else {
            return;
        };
        let nickname = self.game.party.first().and_then(|p| p.nickname.clone());
        let shiny = self.game.party.first().is_some_and(|p| p.shiny);
        let (window, korean) = (self.window as usize, self.text.korean);
        std::thread::spawn(move || {
            let art = Box::into_raw(Box::new(pet_art(&species, nickname, korean, shiny)));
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
            }
            MENU_LARGER => self.step_scale(1),
            MENU_SMALLER => self.step_scale(-1),
            // SAFETY: asks our own window to close through the normal path.
            MENU_QUIT => unsafe {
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
        // SAFETY: undoes what `run` registered on this window.
        unsafe {
            for timer in [TIMER_DANCE, TIMER_SAVE, TIMER_WALK] {
                KillTimer(self.window, timer);
            }
            self.tray(NIM_DELETE);
            if !self.balloon_icon.is_null() {
                DestroyIcon(self.balloon_icon);
                self.balloon_icon = std::ptr::null_mut();
            }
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
                if self.game.encounter.credit_desktop(seconds) {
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
        // A vitamin moves the maximum: HP follows it (`refreshLocalStats`).
        if pokeailday::recovery::effort_stat(item).is_some()
            && let Some(g) = growth.as_ref().or(pokemon.growth.as_ref())
            && let Some(stats) = pokemon.stats(&Catalog::load(), &g.species, g.level)
            && pokemon.hp > 0
        {
            pokemon.hp = (pokemon.hp + stats[0])
                .saturating_sub(max_hp)
                .clamp(1, stats[0]);
        }
        let result = (line, pokemon.clone(), game.inventory.clone());
        app.mark_changed(by("useItem"));
        Some(result)
    })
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
            classic: d.classic_waiting,
            lounge: !d.lounge_off,
            version: env!("CARGO_PKG_VERSION").to_owned(),
            update: pokeailday::ui::settings::Update::Idle,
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

/// `EncounterWaitingTheme.classic`: 배틀 waits on the 0.3.2 screens instead of the meadow.
fn classic_waiting() -> bool {
    with_app(|app| Some(app.game.display.classic_waiting)).unwrap_or(false)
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
                app.schedule_rematches();
            }
            Action::Theme(classic) => {
                if d.classic_waiting != classic {
                    let name = |classic| if classic { "classic" } else { "field" };
                    app.analytics.record(pokeailday::analytics::Event::new(
                        "encounter_theme_selected",
                        vec![
                            ("theme", name(classic).into()),
                            ("previousTheme", name(d.classic_waiting).into()),
                        ],
                    ));
                }
                d.classic_waiting = classic;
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
            Command::Forfeit => "forfeitGym",
            Command::UseItem { .. } => "useItem",
        };
        // The domain refuses a battle command by leaving the game as it was (`battle_blocked: rejected`).
        let before = app
            .game
            .encounter
            .battle
            .is_some()
            .then(|| app.game.clone());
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

/// A gym battle is in progress.
fn gym_battle() -> bool {
    gym_badge().is_some()
}

/// `GymChallenge.opponentCount` for the gym battle in progress.
fn gym_opponents() -> usize {
    with_app(|app| Some(app.game.encounter.battle.as_ref()?.gym.as_ref()?.count)).unwrap_or(0)
}

/// The Trainer Card picture is Lyra's.
fn trainer_female() -> bool {
    with_app(|app| Some(app.game.trainer.as_ref()?.appearance == "female")).unwrap_or(false)
}

/// Badges won so far.
fn badge_count() -> usize {
    with_app(|app| Some(pokeailday::adventure::gym_tier(&app.game) as usize)).unwrap_or(0)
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

/// The badge the gym battle in progress is for.
fn gym_badge() -> Option<pokeailday::battle::gym::GymBadge> {
    with_app(|app| app.game.encounter.battle.as_ref()?.gym.as_ref()?.badge)
}

/// `localForfeitMoneyLoss` for the gym battle in progress.
fn forfeit_loss() -> Option<i64> {
    with_app(|app| pokeailday::adventure::forfeit_loss(&app.game))
}

/// `badgeCaseContent`'s inputs: the tier, short names, every leader's card, the lead's level and
/// `challengeHint` (None when 도전 can start).
#[allow(clippy::type_complexity)]
fn badge_case(
    language: Language,
) -> Option<(
    usize,
    Vec<String>,
    Vec<pokeailday::ui::badges::Leader>,
    u32,
    Option<String>,
    Option<usize>,
)> {
    use pokeailday::battle::gym::{GymBadge, rematch};
    let catalog = pokeailday::pokemon::Catalog::load();
    with_app(|app| {
        let game = &app.game;
        let tier = pokeailday::adventure::gym_tier(game) as usize;
        // After the eighth badge a beaten leader shows the rematch party and its schedule.
        let rematches = tier == GymBadge::ALL.len();
        let leaders = GymBadge::ALL
            .iter()
            .map(|&badge| {
                let party: Vec<(&str, i64)> = if rematches {
                    rematch::entries(badge).iter().map(|m| (m.0, m.1)).collect()
                } else {
                    badge.party().iter().map(|m| (m.0, m.1)).collect()
                };
                let top = party.iter().map(|m| m.1).max().unwrap_or(0);
                let ace = party.iter().rev().find(|m| m.1 == top);
                let species = ace.map_or("", |m| m.0);
                let name = match (language, catalog.species(species)) {
                    (Language::Korean, Some(s)) => s.korean.clone(),
                    _ => species.to_string(),
                };
                pokeailday::ui::badges::Leader {
                    name: badge.leader_name(language),
                    city: badge.city(language),
                    count: party.len(),
                    ace: name,
                    ace_level: top as u32,
                    prize: if rematches {
                        rematch::prize(badge)
                    } else {
                        badge.prize()
                    } as u32,
                    schedule: rematches.then(|| rematch_schedule(badge, language)),
                }
            })
            .collect();
        let names = GymBadge::ALL
            .iter()
            .map(|b| b.short_name(language))
            .collect();
        let lead_level = game.pet.as_ref().map_or(0, |p| p.level);
        let busy = game.encounter.battle.is_some() || game.encounter.pending.is_some();
        let hint = if busy {
            Some(language.s("진행 중인 조우를 먼저 마쳐 주세요."))
        } else if game.party.is_empty() {
            Some(language.s("대표 포켓몬을 선택해 주세요."))
        } else if game.party.first().is_some_and(|p| p.hp == 0) {
            Some(language.s("포켓몬을 먼저 회복해 주세요."))
        } else {
            None
        };
        let now = local_weekday_hour();
        let open = rematches
            .then(|| {
                GymBadge::ALL
                    .iter()
                    .position(|&b| rematch::is_open(b, now.0, now.1))
            })
            .flatten();
        Some((tier, names, leaders, lead_level, hint, open))
    })
}

/// `scheduleArguments`: "재대결 토요일 18~24시".
fn rematch_schedule(badge: pokeailday::battle::gym::GymBadge, language: Language) -> String {
    let (weekday, evening) = pokeailday::battle::gym::rematch::schedule(badge);
    let day = [
        "일요일",
        "월요일",
        "화요일",
        "수요일",
        "목요일",
        "금요일",
        "토요일",
    ][(weekday as usize - 1) % 7];
    let hours = if evening { "18~24시" } else { "12~18시" };
    language.t(
        "재대결 {weekday} {hours}",
        &[("weekday", &language.s(day)), ("hours", &language.s(hours))],
    )
}

/// The PC clock's weekday (1 = Sunday, as Calendar counts) and hour.
pub(super) fn local_weekday_hour() -> (u32, u32) {
    let now = local_time();
    (u32::from(now.wDayOfWeek) + 1, u32::from(now.wHour))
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
        Some(true)
    })
    .unwrap_or(false)
}

fn settle_nickname(id: &str, text: Option<&str>) -> bool {
    with_app(|app| {
        let done = match text {
            Some(text) => {
                let renamed = pokeailday::adventure::rename(&mut app.game, id, text);
                if renamed && app.game.party.first().is_some_and(|p| p.id == id) {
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
        if index == 0 && changed.0 != changed.1 {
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
        if index == 0 {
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
            with_app(|app| {
                app.menu_command(command);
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

fn pixels_per_art_pixel(dpi: u32, pet_scale: f64, design: f64) -> f64 {
    pokeailday::pet_layout::art_pixels(design, f64::from(dpi.max(96)) / 96.0 * pet_scale)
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
                // A notice was clicked: the pet comes back to answer it, and a nearby trade going on opens its
                // screen (macOS `gameNotifications.trade` routes to the trade screen).
                app.set_shown(true);
                if (app.trade.center.is_open || app.link_battle.center.is_open) && !panel::is_open()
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
        WM_APP_SHORTCUT => {
            match wparam as isize {
                0 => app.menu_command(MENU_QUIT),
                steps => app.step_scale(steps.signum() as i8),
            }
            Some(0)
        }
        // The rematch toasts are scheduled again on the new clock or time zone.
        WM_TIMECHANGE => {
            app.rematch_toasts = None;
            app.schedule_rematches();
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
            Some(0)
        }
        WM_CLOSE => {
            app.close();
            Some(0)
        }
        _ if message == app.taskbar_created && message != 0 => {
            app.tray(NIM_ADD);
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
