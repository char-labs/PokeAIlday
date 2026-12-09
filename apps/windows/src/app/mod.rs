//! The Win32 shell: one layered pet window, a tray icon and the transcript thread.
//! The UI thread sleeps in `GetMessageW`; at rest it has no timer at all. See the efficiency rules in
//! docs/specs/2026-12-06-windows-app.md.

mod saver;
mod watch;

use pokeailday::growth::Pet;
use pokeailday::save::{GameSave, SaveStore};
use pokeailday::sprite::{self, Bitmap};
use pokeailday::usage::Provider;
use std::cell::RefCell;
use std::ffi::OsStr;
use std::os::windows::ffi::OsStrExt;
use std::path::PathBuf;
use windows_sys::Win32::Foundation::{
    ERROR_ALREADY_EXISTS, GetLastError, HANDLE, HWND, LPARAM, LRESULT, POINT, RECT, SIZE, WPARAM,
};
use windows_sys::Win32::Globalization::GetUserDefaultUILanguage;
use windows_sys::Win32::Graphics::Gdi::{
    AC_SRC_ALPHA, AC_SRC_OVER, BI_RGB, BITMAPINFO, BITMAPINFOHEADER, BLENDFUNCTION,
    CreateCompatibleDC, CreateDIBSection, DIB_RGB_COLORS, DeleteDC, DeleteObject, GetDC,
    GetDeviceCaps, LOGPIXELSX, MONITOR_DEFAULTTONULL, MonitorFromPoint, ReleaseDC, SelectObject,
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
use windows_sys::Win32::System::Threading::CreateMutexW;
use windows_sys::Win32::UI::Controls::{
    TASKDIALOG_BUTTON, TASKDIALOGCONFIG, TDF_USE_COMMAND_LINKS, TaskDialogIndirect,
};
use windows_sys::Win32::UI::Shell::{
    NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NIM_MODIFY, NOTIFYICONDATAW,
    Shell_NotifyIconW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;
use windows_sys::core::GUID;

pub(crate) const WM_APP_USAGE: u32 = WM_APP + 1;
const WM_APP_TRAY: u32 = WM_APP + 2;
const WM_APP_SHOW: u32 = WM_APP + 3;

const TIMER_DANCE: usize = 1;
const TIMER_IDLE: usize = 2;
const TIMER_SAVE: usize = 3;

/// The pet stops dancing this long after the last new transcript row (as on macOS).
const IDLE_AFTER_MS: u32 = 60_000;
/// Progress is written at most this often, and on exit, so streaming replies do not keep the disk busy.
const SAVE_AFTER_MS: u32 = 30_000;
// The dance is a two-step pixel hop on macOS's 0.36 s beat: up for half the beat, down for the other half.
// Each step moves the window once, and a move costs kernel and compositor time (VM measurement 2026-12-08:
// a smooth 15-moves-a-second bob took 2.6% of a core, mostly kernel), so only the two positions are used.
const DANCE_FRAME_MS: u32 = 180; // 5.5 moves a second
const DANCE_FRAME_SAVER_MS: u32 = 360; // 2.8 a second on battery or energy saver
/// Art pixels the pet rises at the top of its dance (macOS rises 6 points at 2×).
const DANCE_HEIGHT: u32 = 3;

const MENU_TOGGLE: usize = 1;
const MENU_QUIT: usize = 2;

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

struct Text {
    korean: bool,
}

impl Text {
    fn pick(&self, ko: &'static str, en: &'static str) -> &'static str {
        if self.korean { ko } else { en }
    }
    fn species(&self, english: &str) -> String {
        STARTERS
            .iter()
            .find(|s| s.0 == english)
            .map_or(english, |s| if self.korean { s.1 } else { s.0 })
            .to_owned()
    }
}

struct App {
    window: HWND,
    text: Text,
    saver: saver::Saver,
    game: GameSave,
    dirty: bool,
    picture: Option<Bitmap>,
    /// The window's top-left corner when the pet is standing on the ground.
    rest: POINT,
    lift: i32,
    dancing: bool,
    dance_frame_ms: u32,
    working: bool,
    shown: bool,
    display_on: bool,
    locked: bool,
    dragging: bool,
    energy_saver: bool,
    battery_saver: bool,
    on_battery: bool,
    taskbar_created: u32,
    power: Vec<HPOWERNOTIFY>,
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
            let running = FindWindowW(class.as_ptr(), std::ptr::null());
            if !running.is_null() {
                PostMessageW(running, if quit { WM_CLOSE } else { WM_APP_SHOW }, 0, 0);
            }
            return;
        }
    }

    let text = Text {
        korean: unsafe { GetUserDefaultUILanguage() } & 0x3ff == 0x12,
    };
    let Some(app_data) = std::env::var_os("APPDATA").map(PathBuf::from) else {
        return;
    };
    let store = SaveStore::new(&app_data.join("PokeAIlday").join("local-v1"));
    let mut game = store.load().unwrap_or_default();
    let mut dirty = false;
    if game.pet.is_none() {
        let Some(species) = choose_starter(&text) else {
            return;
        };
        game.pet = Some(Pet::starter(&species));
        dirty = true;
    }
    let species = game
        .pet
        .as_ref()
        .map(|p| p.species.clone())
        .unwrap_or_default();
    let picture = load_picture(&species);

    // SAFETY: standard window creation; the window procedure only touches APP through try_borrow_mut.
    unsafe {
        let instance = GetModuleHandleW(std::ptr::null());
        let class_info = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: instance,
            lpszClassName: class.as_ptr(),
            hCursor: LoadCursorW(std::ptr::null_mut(), IDC_HAND),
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
            saver: saver::Saver::start(store),
            game,
            dirty,
            picture,
            rest: POINT { x: 0, y: 0 },
            lift: 0,
            dancing: false,
            dance_frame_ms: DANCE_FRAME_MS,
            working: false,
            shown: true,
            display_on: true,
            locked: false,
            dragging: false,
            energy_saver: false,
            battery_saver: false,
            on_battery: false,
            taskbar_created: RegisterWindowMessageW(wide("TaskbarCreated").as_ptr()),
            power: Vec::new(),
        };
        app.draw();
        app.place_at_saved_position();
        ShowWindow(window, SW_SHOWNOACTIVATE);
        app.tray(NIM_ADD);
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
        if app.dirty {
            app.flush();
        }
        APP.with(|slot| *slot.borrow_mut() = Some(app));

        watch::spawn(window, transcript_roots());

        let mut message = MSG::default();
        while GetMessageW(&mut message, std::ptr::null_mut(), 0, 0) > 0 {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    APP.with(|slot| slot.borrow_mut().take());
}

/// `%USERPROFILE%\.claude\projects`, `%USERPROFILE%\.codex\sessions`, and the folders this app's own
/// `CLAUDE_CONFIG_DIR` / `CODEX_HOME` point at.
fn transcript_roots() -> Vec<watch::Root> {
    let mut roots: Vec<watch::Root> = Vec::new();
    let mut add = |path: PathBuf, provider| {
        if !roots.iter().any(|r| r.path == path) {
            roots.push(watch::Root { path, provider });
        }
    };
    if let Some(home) = std::env::var_os("USERPROFILE").map(PathBuf::from) {
        add(home.join(".claude").join("projects"), Provider::Claude);
        add(home.join(".codex").join("sessions"), Provider::Codex);
    }
    if let Some(dir) = std::env::var_os("CLAUDE_CONFIG_DIR") {
        add(PathBuf::from(dir).join("projects"), Provider::Claude);
    }
    if let Some(dir) = std::env::var_os("CODEX_HOME") {
        add(PathBuf::from(dir).join("sessions"), Provider::Codex);
    }
    roots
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

fn load_picture(species: &str) -> Option<Bitmap> {
    let dex = STARTERS.iter().find(|s| s.0 == species)?.2;
    sprite::load(&sprite_folder()?, dex)
}

fn choose_starter(text: &Text) -> Option<String> {
    if let Ok(species) = std::env::var("POKEAILDAY_STARTER") {
        return STARTERS.iter().any(|s| s.0 == species).then_some(species);
    }
    let labels: Vec<Vec<u16>> = STARTERS.iter().map(|s| wide(text.species(s.0))).collect();
    let buttons: Vec<TASKDIALOG_BUTTON> = labels
        .iter()
        .enumerate()
        .map(|(i, label)| TASKDIALOG_BUTTON {
            nButtonID: 100 + i as i32,
            pszButtonText: label.as_ptr(),
        })
        .collect();
    let title = wide("PokeAIlday");
    let instruction = wide(text.pick("함께할 포켓몬을 골라 주세요", "Choose your partner Pokémon"));
    let content = wide(text.pick(
        "Claude Code·Codex로 작업하면 춤추고, 쓴 토큰만큼 자라요.",
        "It dances while Claude Code or Codex works and grows with the tokens they use.",
    ));
    let config = TASKDIALOGCONFIG {
        cbSize: size_of::<TASKDIALOGCONFIG>() as u32,
        dwFlags: TDF_USE_COMMAND_LINKS,
        pszWindowTitle: title.as_ptr(),
        pszMainInstruction: instruction.as_ptr(),
        pszContent: content.as_ptr(),
        cButtons: buttons.len() as u32,
        pButtons: buttons.as_ptr(),
        ..Default::default()
    };
    let mut chosen = 0;
    // SAFETY: every pointer in `config` outlives the modal call.
    let result = unsafe {
        TaskDialogIndirect(
            &config,
            &mut chosen,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
        )
    };
    if result < 0 {
        return None;
    }
    STARTERS
        .get(chosen.checked_sub(100)? as usize)
        .map(|s| s.0.to_owned())
}

impl App {
    fn scale(&self) -> u32 {
        let dpi = window_dpi(self.window).max(96);
        ((2 * dpi + 48) / 96).max(1)
    }

    /// Hands the picture to the compositor once. The window keeps its own copy, so every GDI object
    /// made here is released before returning; dancing only moves the window afterwards.
    fn draw(&mut self) {
        let Some(picture) = &self.picture else { return };
        let scaled = picture.scaled(self.scale());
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
        self.lift = 0;
        self.place();
    }

    fn place(&self) {
        let to = POINT {
            x: self.rest.x,
            y: self.rest.y - self.lift,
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
        let wanted =
            self.working && self.shown && self.display_on && !self.locked && !self.dragging;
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
                if self.lift != 0 {
                    self.lift = 0;
                    self.place();
                }
            }
        }
    }

    fn dance_step(&mut self) {
        if !self.dancing {
            return;
        }
        self.lift = if self.lift == 0 {
            (DANCE_HEIGHT * self.scale()) as i32
        } else {
            0
        };
        self.place();
    }

    fn mark_dirty(&mut self) {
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

    fn on_usage(&mut self, tokens: u64) {
        if let Some(pet) = &mut self.game.pet {
            let before = (pet.level, pet.experience, pet.remaining_tokens);
            let levels = pet.apply_tokens(tokens);
            if before != (pet.level, pet.experience, pet.remaining_tokens) {
                self.mark_dirty();
            }
            if levels > 0 {
                self.tray(NIM_MODIFY);
            }
        }
        self.working = true;
        // SAFETY: re-arming the same timer id restarts the 60-second countdown.
        unsafe { SetCoalescableTimer(self.window, TIMER_IDLE, IDLE_AFTER_MS, None, 1_000) };
        self.update_dance();
    }

    fn tray(&self, action: u32) {
        let mut data = NOTIFYICONDATAW {
            cbSize: size_of::<NOTIFYICONDATAW>() as u32,
            hWnd: self.window,
            uID: 1,
            uFlags: NIF_MESSAGE | NIF_ICON | NIF_TIP,
            uCallbackMessage: WM_APP_TRAY,
            // SAFETY: a shared system icon; it is never destroyed.
            hIcon: unsafe { LoadIconW(std::ptr::null_mut(), IDI_APPLICATION) },
            ..Default::default()
        };
        let tip = match &self.game.pet {
            Some(pet) => format!(
                "PokeAIlday · {} Lv.{}",
                self.text.species(&pet.species),
                pet.level
            ),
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

    fn menu_labels(&self) -> [&'static str; 2] {
        let toggle = if self.shown {
            self.text.pick("펫 숨기기", "Hide pet")
        } else {
            self.text.pick("펫 보이기", "Show pet")
        };
        [toggle, self.text.pick("종료", "Quit")]
    }

    fn menu_command(&mut self, command: usize) {
        match command {
            MENU_TOGGLE => self.set_shown(!self.shown),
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
        self.flush();
        self.saver.finish();
        // SAFETY: undoes what `run` registered on this window.
        unsafe {
            for timer in [TIMER_DANCE, TIMER_IDLE, TIMER_SAVE] {
                KillTimer(self.window, timer);
            }
            self.tray(NIM_DELETE);
            for handle in self.power.drain(..) {
                UnregisterPowerSettingNotification(handle);
            }
            WTSUnRegisterSessionNotification(self.window);
        }
    }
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
    let is_menu = message == WM_NCRBUTTONUP
        || (message == WM_APP_TRAY && matches!(lparam as u32, WM_RBUTTONUP | WM_CONTEXTMENU));
    if is_menu {
        if let Some(labels) = with_app(|app| Some(app.menu_labels())) {
            let command = show_menu(window, labels);
            with_app(|app| {
                app.menu_command(command);
                Some(())
            });
        }
        return 0;
    }
    if message == WM_DESTROY {
        // SAFETY: ends the message loop in `run`.
        unsafe { PostQuitMessage(0) };
        return 0;
    }
    // Re-entrant calls (SetWindowPos sends messages while a handler runs) fall through to the default.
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

fn show_menu(window: HWND, [toggle, quit]: [&str; 2]) -> usize {
    let (toggle, quit) = (wide(toggle), wide(quit));
    // SAFETY: the menu is created and destroyed within this call.
    unsafe {
        let menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, MENU_TOGGLE, toggle.as_ptr());
        AppendMenuW(menu, MF_STRING, MENU_QUIT, quit.as_ptr());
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
            app.update_dance();
            Some(0)
        }
        WM_TIMER => {
            match wparam {
                TIMER_DANCE => app.dance_step(),
                TIMER_IDLE => {
                    unsafe { KillTimer(app.window, TIMER_IDLE) };
                    app.working = false;
                    app.update_dance();
                }
                TIMER_SAVE => app.flush(),
                _ => {}
            }
            Some(0)
        }
        WM_APP_USAGE => {
            app.on_usage(wparam as u64);
            Some(0)
        }
        WM_APP_TRAY => {
            if lparam as u32 == WM_LBUTTONUP {
                app.set_shown(!app.shown);
            }
            Some(0)
        }
        WM_APP_SHOW => {
            app.set_shown(true);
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
