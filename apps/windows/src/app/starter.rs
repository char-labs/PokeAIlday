//! First launch, as on macOS: the small briefcase on the desktop (`StarterInvitationView`) and, when it is
//! clicked, the game panel (`HGSSGameShell`) with the Trainer Card setup (`HGSSTrainerSetupFlow`, the name
//! entry `HGSSNamingScreen`) and then the Kanto and Johto cases (`StarterBriefcaseView`). Every picture is drawn by
//! `pokeailday::ui` on a software canvas and shown through `UpdateLayeredWindow`.
//!
//! Efficiency: the desktop briefcase floats on a 30 fps coalescable timer only while it is visible, the
//! display is on, the session is unlocked and reduced motion is off. The panel runs a 60 fps timer only
//! while its screen moves (the name entry's cursor glow, the briefcase's ball and reveal). Both windows are
//! destroyed as soon as a starter is chosen.

use super::{WM_APP_SHOW, wide, window_dpi};
use pokeailday::canvas::{Canvas, Image};
use pokeailday::l10n::Language;
use pokeailday::link::message::normalized_name;
use pokeailday::save::Trainer;
use pokeailday::ui::keys::{Key, Modifiers};
use pokeailday::ui::naming::{self, Naming};
use pokeailday::ui::starter::{CasePictures, StarterScreen};
use pokeailday::ui::text::Fonts;
use pokeailday::ui::trainer_setup::{self, Appearance, Step, TrainerSetup};
use pokeailday::ui::{Assets, invitation, keyboard_help, shell};
use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;
use std::time::Instant;
use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, RECT, SIZE, WPARAM};
use windows_sys::Win32::Graphics::Gdi::{
    AC_SRC_ALPHA, AC_SRC_OVER, BI_RGB, BITMAPINFO, BITMAPINFOHEADER, BLENDFUNCTION,
    CreateCompatibleDC, CreateDIBSection, DIB_RGB_COLORS, DeleteDC, DeleteObject, GetDC, ReleaseDC,
    ScreenToClient, SelectObject,
};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::System::Power::{
    HPOWERNOTIFY, POWERBROADCAST_SETTING, RegisterPowerSettingNotification,
    UnregisterPowerSettingNotification,
};
use windows_sys::Win32::System::RemoteDesktop::{
    NOTIFY_FOR_THIS_SESSION, WTSRegisterSessionNotification, WTSUnRegisterSessionNotification,
};
use windows_sys::Win32::System::SystemServices::GUID_CONSOLE_DISPLAY_STATE;
use windows_sys::Win32::UI::Input::Ime::ImmAssociateContext;
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    GetKeyState, GetKeyboardLayout, ReleaseCapture, SetCapture, TME_LEAVE, TRACKMOUSEEVENT,
    TrackMouseEvent, VK_CONTROL, VK_MENU, VK_SHIFT,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

pub(super) const INVITE_CLASS: &str = "PokeAIldayStarterInvite";
const PANEL_CLASS: &str = "PokeAIldayStarter";
const TIMER_FLOAT: usize = 1;
const TIMER_FRAME: usize = 2;
const FLOAT_MS: u32 = 33;
const FRAME_MS: u32 = 16;
/// `HGSSGameShellMetrics`: the menu and battle panels' display scales at zoom 1.
const PANEL_SCALE: f64 = 0.625;
const BATTLE_PANEL_SCALE: f64 = 0.5;
const VK_HANGUL: u32 = 0x15;
const VK_F1: u32 = 0x70;
/// `WM_MOUSELEAVE` (in windows-sys's Controls module, which the app does not otherwise need).
const WM_MOUSELEAVE: u32 = 0x02A3;

pub(super) struct Chosen {
    pub species: String,
    pub trainer: Trainer,
}

enum Screen {
    Setup,
    Naming(Box<Naming>),
    Starter,
}

struct Flow {
    language: Language,
    invite: HWND,
    panel: HWND,
    clock: Instant,
    reduced_motion: bool,
    display_on: bool,
    locked: bool,
    fonts: Fonts,
    assets: Assets,
    artwork: naming::Artwork,
    /// The six starters' front pictures, Kanto then Johto.
    sprites: [Option<Image>; 6],
    /// The two cases on the desktop (`starter-case-invitation`); None draws the briefcase.
    invitation: Option<Rc<Image>>,
    setup: TrainerSetup,
    screen: Screen,
    starter: StarterScreen,
    trainer: Option<(String, Appearance)>,
    help: Option<shell_help::Help>,
    hovered: shell::Button,
    pressed: shell::Button,
    tracking: bool,
    /// The 한/영 key's state: letters type 두벌식 jamo while on.
    korean: bool,
    /// The key that `WM_KEYDOWN` already used; its `WM_CHAR` is dropped.
    skip_char: bool,
    zoom: f64,
    panel_shown: bool,
    power: Option<HPOWERNOTIFY>,
    result: Option<Option<Chosen>>,
}

/// The keyboard help overlay and where its back button was drawn.
mod shell_help {
    pub struct Help {
        pub back: pokeailday::ui::hgss::Rect,
    }
}

thread_local! {
    static FLOW: RefCell<Option<Flow>> = const { RefCell::new(None) };
}

pub(super) fn resource_root() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let beside = exe.parent()?.to_path_buf();
    if beside.join("HGSSNamingArtwork").is_dir() {
        return Some(beside);
    }
    exe.ancestors()
        .map(|a| a.join("private-assets/apps/macos/Projects/App/Resources"))
        .find(|p| p.is_dir())
}

pub(super) fn font_folder() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let beside = exe.parent()?.join("Fonts");
    if beside.is_dir() {
        return Some(beside);
    }
    exe.ancestors()
        .map(|a| a.join("apps/macos/Projects/App/Resources/Fonts"))
        .find(|p| p.is_dir())
}

fn crop(image: &Image, size: u32) -> Image {
    let pixels = (0..size)
        .flat_map(|y| (0..size).map(move |x| (x, y)))
        .map(|(x, y)| {
            if x < image.width && y < image.height {
                image.pixels[(y * image.width + x) as usize]
            } else {
                0
            }
        })
        .collect();
    Image {
        width: size,
        height: size,
        pixels,
    }
}

/// Shows the desktop briefcase and waits for a Trainer Card and a starter. `None` when the app is quit first.
pub(super) fn choose(language: Language) -> Option<Chosen> {
    let fonts = Fonts::load(&font_folder()?)?;
    let assets = Assets::new(resource_root()?);
    let artwork = naming::Artwork::load(&assets);
    let sprites = [1u32, 4, 7, 152, 155, 158].map(|dex| {
        assets
            .image(&format!("HGSSPokemonEntry/{dex:03}-front-male.png"))
            .map(|i| crop(&i, 80))
    });
    let mut animation = 1i32;
    // SAFETY: reads one BOOL.
    unsafe {
        SystemParametersInfoW(
            SPI_GETCLIENTAREAANIMATION,
            0,
            (&raw mut animation).cast(),
            0,
        )
    };
    let reduced_motion = animation == 0;

    // SAFETY: standard class and window creation; the procedures only touch FLOW through try_borrow_mut.
    let (invite, panel) = unsafe {
        let instance = GetModuleHandleW(std::ptr::null());
        for (name, procedure, cursor) in [
            (INVITE_CLASS, invite_proc as WindowProc, IDC_HAND),
            (PANEL_CLASS, panel_proc as WindowProc, IDC_ARROW),
        ] {
            let class = wide(name);
            RegisterClassW(&WNDCLASSW {
                lpfnWndProc: Some(procedure),
                hInstance: instance,
                lpszClassName: class.as_ptr(),
                hCursor: LoadCursorW(std::ptr::null_mut(), cursor),
                hIcon: super::app_icon(false),
                ..Default::default()
            });
        }
        let create = |class: &str, extended: u32| {
            CreateWindowExW(
                extended,
                wide(class).as_ptr(),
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
        let invite = create(
            INVITE_CLASS,
            WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE,
        );
        let panel = create(
            PANEL_CLASS,
            WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
        );
        (invite, panel)
    };
    if invite.is_null() || panel.is_null() {
        // SAFETY: destroys whichever window was made.
        unsafe {
            for window in [invite, panel] {
                if !window.is_null() {
                    DestroyWindow(window);
                }
            }
        }
        return None;
    }
    // SAFETY: registrations on our own window, undone below; the IME is detached so keys arrive raw and the
    // name entry composes Hangul itself, as on macOS.
    let power = unsafe {
        WTSRegisterSessionNotification(invite, NOTIFY_FOR_THIS_SESSION);
        ImmAssociateContext(panel, std::ptr::null_mut());
        RegisterPowerSettingNotification(
            invite,
            &GUID_CONSOLE_DISPLAY_STATE,
            DEVICE_NOTIFY_WINDOW_HANDLE,
        )
    };
    // SAFETY: plain query.
    let korean = unsafe { GetKeyboardLayout(0) } as usize & 0xFFFF == 0x0412;
    let invitation = assets.image(pokeailday::briefcase::INVITATION_PATH);
    let mut flow = Flow {
        language,
        invite,
        panel,
        clock: Instant::now(),
        reduced_motion,
        display_on: true,
        locked: false,
        fonts,
        assets,
        artwork,
        sprites,
        invitation,
        setup: TrainerSetup::new(None),
        screen: Screen::Setup,
        starter: StarterScreen::new(reduced_motion, 0.0),
        trainer: None,
        help: None,
        hovered: shell::Button::None,
        pressed: shell::Button::None,
        tracking: false,
        korean,
        skip_char: false,
        zoom: 1.0,
        panel_shown: false,
        power: (power != 0).then_some(power),
        result: None,
    };
    flow.starter.pictures = CasePictures::load(&flow.assets);
    FLOW.with(|slot| *slot.borrow_mut() = Some(flow));
    with_flow(|f| {
        f.draw_invitation();
        // SAFETY: shows our own window without taking focus.
        unsafe { ShowWindow(f.invite, SW_SHOWNOACTIVATE) };
        f.schedule();
    });

    let mut message = MSG::default();
    loop {
        if FLOW.with(|slot| slot.borrow().as_ref().is_some_and(|f| f.result.is_some())) {
            break;
        }
        // SAFETY: the standard message loop.
        if unsafe { GetMessageW(&mut message, std::ptr::null_mut(), 0, 0) } <= 0 {
            break;
        }
        unsafe {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    let mut flow = FLOW.with(|slot| slot.borrow_mut().take())?;
    // SAFETY: our own windows and registrations, released with no borrow held.
    unsafe {
        if let Some(power) = flow.power.take() {
            UnregisterPowerSettingNotification(power);
        }
        WTSUnRegisterSessionNotification(flow.invite);
        DestroyWindow(flow.panel);
        DestroyWindow(flow.invite);
    }
    flow.result.take().flatten()
}

type WindowProc = unsafe extern "system" fn(HWND, u32, WPARAM, LPARAM) -> LRESULT;

/// Shows `canvas` as the window's picture; `at` moves the window, `None` keeps its place.
pub(super) fn present_layered(window: HWND, canvas: &Canvas, at: Option<POINT>) {
    // SAFETY: every GDI object made here is released before returning.
    unsafe {
        let screen = GetDC(std::ptr::null_mut());
        let memory = CreateCompatibleDC(screen);
        let info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: canvas.width as i32,
                biHeight: -(canvas.height as i32),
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
        if !bitmap.is_null() && !bits.is_null() {
            std::ptr::copy_nonoverlapping(canvas.pixels.as_ptr(), bits.cast(), canvas.pixels.len());
            let previous = SelectObject(memory, bitmap);
            let size = SIZE {
                cx: canvas.width as i32,
                cy: canvas.height as i32,
            };
            let origin = POINT { x: 0, y: 0 };
            let blend = BLENDFUNCTION {
                BlendOp: AC_SRC_OVER as u8,
                BlendFlags: 0,
                SourceConstantAlpha: 255,
                AlphaFormat: AC_SRC_ALPHA as u8,
            };
            let destination = at.as_ref().map_or(std::ptr::null(), |p| p as *const POINT);
            UpdateLayeredWindow(
                window,
                screen,
                destination,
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

pub(super) fn work_area() -> RECT {
    let mut area = RECT::default();
    // SAFETY: plain query.
    unsafe { SystemParametersInfoW(SPI_GETWORKAREA, 0, (&raw mut area).cast(), 0) };
    area
}

pub(super) fn modifiers() -> Modifiers {
    // SAFETY: plain key-state queries.
    let down = |vk: u16| unsafe { GetKeyState(i32::from(vk)) } < 0;
    Modifiers {
        ctrl: down(VK_CONTROL),
        shift: down(VK_SHIFT),
        alt: down(VK_MENU),
    }
}

/// Device pixels per panel point: the menu display scale, the user's zoom and the monitor DPI, rounded up
/// so each DS pixel (two panel points) is a whole number of screen pixels; 0.625 at 96 DPI would draw it
/// 1.25 pixels wide, alternating one- and two-pixel rows. A size the user `dragged` to is kept as dragged, like a
/// browser window (macOS 82efa13f).
pub(super) fn panel_k(panel: HWND, zoom: f64, dual: bool, dragged: bool) -> f64 {
    let (base, lower, upper) = zoom_limits(panel, dual);
    if dragged {
        return (base * zoom).clamp(base * lower, base * upper);
    }
    shell::whole_pixels(base * zoom, base * lower, base * upper, false)
}

/// The unzoomed scale and the zoom range on this screen (`shell::zoom_range`). Both battle screens start at 0.5
/// (`HGSSBattlePanelMetrics.scale`).
fn zoom_limits(panel: HWND, dual: bool) -> (f64, f64, f64) {
    let scale = if dual {
        BATTLE_PANEL_SCALE
    } else {
        PANEL_SCALE
    };
    let base = scale * f64::from(window_dpi(panel).max(96)) / 96.0;
    let (w, h) = shell::size(dual);
    let area = work_area();
    let (lower, upper) = shell::zoom_range(
        (w * base, h * base),
        (
            f64::from(area.right - area.left),
            f64::from(area.bottom - area.top),
        ),
    );
    (base, lower, upper)
}

/// Ctrl+/Ctrl− (`Some(steps)`) or Ctrl+0 (None) from the zoom shown now: the zoom to show next, a whole-pixel
/// step inside this screen's limits, as `PixelGamePanelPresenter.applyZoom` does.
pub(super) fn stepped_zoom(
    panel: HWND,
    (zoom, dragged): (f64, bool),
    dual: bool,
    steps: Option<i8>,
) -> f64 {
    let Some(steps) = steps else {
        return 1.0;
    };
    let (base, lower, upper) = zoom_limits(panel, dual);
    let k = panel_k(panel, zoom, dual, dragged);
    shell::stepped(k, steps, base * lower, base * upper) / base
}

/// The zoom a panel `width` device pixels wide shows.
pub(super) fn zoom_for_width(panel: HWND, width: i32, dual: bool) -> f64 {
    let (base, _, _) = zoom_limits(panel, dual);
    f64::from(width) / (shell::size(dual).0 * base)
}

/// Where a panel point is: the title bar drags, the edges resize, the rest is ours.
pub(super) fn hit_test(
    panel: HWND,
    (zoom, dragged): (f64, bool),
    dual: bool,
    screen_x: i32,
    screen_y: i32,
) -> u32 {
    let mut point = POINT {
        x: screen_x,
        y: screen_y,
    };
    let mut frame = RECT::default();
    // SAFETY: plain queries on our own window.
    unsafe {
        ScreenToClient(panel, &mut point);
        GetClientRect(panel, &mut frame);
    }
    let edge = (6.0 * f64::from(window_dpi(panel).max(96)) / 96.0) as i32;
    let (left, top) = (point.x < edge, point.y < edge);
    let (right, bottom) = (
        point.x >= frame.right - edge,
        point.y >= frame.bottom - edge,
    );
    match (left, right, top, bottom) {
        (true, _, true, _) => return HTTOPLEFT,
        (_, true, true, _) => return HTTOPRIGHT,
        (true, _, _, true) => return HTBOTTOMLEFT,
        (_, true, _, true) => return HTBOTTOMRIGHT,
        (true, ..) => return HTLEFT,
        (_, true, ..) => return HTRIGHT,
        (_, _, true, _) => return HTTOP,
        (_, _, _, true) => return HTBOTTOM,
        _ => {}
    }
    let k = panel_k(panel, zoom, dual, dragged);
    let at = (f64::from(point.x) / k, f64::from(point.y) / k);
    if shell::drag_region().contains(at) {
        HTCAPTION
    } else {
        HTCLIENT
    }
}

/// Edge resizing keeps the shell's aspect ratio inside the zoom range and 20–90% of the work area, in
/// whole-pixel steps (see `panel_k`) when `snap`, or smoothly as dragged (the game panel). The axis a side, top or
/// bottom edge does not move slides back inside the work area (`shell::slide_inside`).
pub(super) fn sizing(panel: HWND, dual: bool, edge: u32, rect: &mut RECT, snap: bool) {
    let (base, lower, upper) = zoom_limits(panel, dual);
    let (w, h) = shell::size(dual);
    let wanted = match edge {
        WMSZ_TOP | WMSZ_BOTTOM => f64::from(rect.bottom - rect.top) / h,
        _ => f64::from(rect.right - rect.left) / w,
    };
    let k = if snap {
        shell::whole_pixels(wanted, base * lower, base * upper, true)
    } else {
        wanted.clamp(base * lower, base * upper)
    };
    let (nw, nh) = ((w * k).round() as i32, (h * k).round() as i32);
    if matches!(edge, WMSZ_LEFT | WMSZ_TOPLEFT | WMSZ_BOTTOMLEFT) {
        rect.left = rect.right - nw;
    } else {
        rect.right = rect.left + nw;
    }
    if matches!(edge, WMSZ_TOP | WMSZ_TOPLEFT | WMSZ_TOPRIGHT) {
        rect.top = rect.bottom - nh;
    } else {
        rect.bottom = rect.top + nh;
    }
    let area = work_area();
    let mut frame = [rect.left, rect.top, rect.right, rect.bottom];
    shell::slide_inside(
        edge,
        &mut frame,
        [area.left, area.top, area.right, area.bottom],
    );
    [rect.left, rect.top, rect.right, rect.bottom] = frame;
}

impl Flow {
    fn now(&self) -> f64 {
        self.clock.elapsed().as_secs_f64()
    }

    /// macOS draws the 256-pixel briefcase at 0.625 points per art pixel; on a Windows screen that resamples
    /// it into uneven rows, so the layout grows until each art pixel is a whole number of screen pixels.
    fn invite_k(&self) -> f64 {
        let dpi_k = f64::from(window_dpi(self.invite).max(96)) / 96.0;
        (0.625 * dpi_k - 1e-6).ceil().max(1.0) / 0.625
    }

    fn panel_k(&self) -> f64 {
        panel_k(self.panel, self.zoom, false, false)
    }

    /// The floating briefcase at the bottom right of the work area, where the pet will stand.
    fn draw_invitation(&self) {
        let k = self.invite_k();
        let canvas = invitation::draw_with(
            &self.fonts,
            self.language,
            self.invitation.as_deref(),
            self.now(),
            self.reduced_motion,
            k,
        );
        let area = work_area();
        let at = POINT {
            x: area.right - canvas.width as i32 - 24,
            y: area.bottom - canvas.height as i32,
        };
        present_layered(self.invite, &canvas, Some(at));
    }

    fn visible(&self) -> bool {
        self.display_on && !self.locked
    }

    /// Keeps each frame timer only while its window shows something that moves.
    fn schedule(&self) {
        let now = self.now();
        let floating = self.visible() && !self.reduced_motion && !self.panel_shown;
        let moving = match &self.screen {
            Screen::Setup => false,
            Screen::Naming(naming) => naming.animating(),
            Screen::Starter => self.starter.animating(now),
        };
        // SAFETY: our own windows' timers.
        unsafe {
            if floating {
                SetCoalescableTimer(self.invite, TIMER_FLOAT, FLOAT_MS, None, 0);
            } else {
                KillTimer(self.invite, TIMER_FLOAT);
            }
            if self.panel_shown && moving && self.visible() && IsIconic(self.panel) == 0 {
                SetCoalescableTimer(self.panel, TIMER_FRAME, FRAME_MS, None, 0);
            } else {
                KillTimer(self.panel, TIMER_FRAME);
            }
        }
    }

    fn open_panel(&mut self) {
        if !self.panel_shown {
            self.panel_shown = true;
            let k = self.panel_k();
            let (w, h) = shell::size(false);
            let (w, h) = ((w * k).round() as i32, (h * k).round() as i32);
            let area = work_area();
            let at = POINT {
                x: area.left + (area.right - area.left - w) / 2,
                y: area.top + (area.bottom - area.top - h) / 2,
            };
            self.draw_panel(Some(at));
            // SAFETY: our own windows.
            unsafe {
                ShowWindow(self.invite, SW_HIDE);
                ShowWindow(self.panel, SW_SHOW);
            }
        }
        // SAFETY: brings our own window forward for the keyboard.
        unsafe { SetForegroundWindow(self.panel) };
        self.schedule();
    }

    /// The close button, Esc on the first screen: the panel goes, the desktop briefcase comes back.
    fn close_panel(&mut self) {
        self.panel_shown = false;
        self.help = None;
        if matches!(self.screen, Screen::Starter) {
            self.starter.reopen();
        }
        // SAFETY: our own windows.
        unsafe {
            ShowWindow(self.panel, SW_HIDE);
            ShowWindow(self.invite, SW_SHOWNOACTIVATE);
        }
        self.draw_invitation();
        self.schedule();
    }

    fn draw_panel(&mut self, at: Option<POINT>) {
        let k = self.panel_k();
        let now = self.now();
        let (w, h) = shell::size(false);
        let mut canvas = Canvas::new((w * k).round() as u32, (h * k).round() as u32, 0);
        shell::draw(
            &mut canvas,
            &self.fonts,
            &self.language.s("방향키 이동 · Enter 선택"),
            false,
            self.hovered,
            self.pressed,
            k,
        );
        let mut content = Canvas::new(
            (512.0 * k).round() as u32,
            (384.0 * k).round() as u32,
            0xFF00_0000,
        );
        match &self.screen {
            Screen::Setup => {
                self.setup
                    .draw(&mut content, &self.fonts, &self.assets, self.language, k)
            }
            Screen::Naming(naming) => {
                let picture = if self.setup_appearance() == Appearance::Male {
                    "intro-male"
                } else {
                    "intro-female"
                };
                let icon = self
                    .assets
                    .image(&format!("HGSSTrainerCardArtwork/{picture}.png"));
                naming.draw(
                    &mut content,
                    &self.fonts,
                    &self.assets,
                    &self.artwork,
                    icon.as_deref(),
                    now,
                    k,
                );
            }
            Screen::Starter => {
                let first =
                    if self.starter.selection.region() == pokeailday::briefcase::Region::Kanto {
                        0
                    } else {
                        3
                    };
                let sprites = [0, 1, 2].map(|i| self.sprites[first + i].as_ref());
                self.starter
                    .draw(&mut content, &self.fonts, &sprites, self.language, now, k);
            }
        }
        if self.help.is_some() {
            let back =
                keyboard_help::draw(&mut content, &self.fonts, self.language, false, true, k);
            self.help = Some(shell_help::Help { back });
        }
        shell::place_content(&mut canvas, &content, &shell::content_mask(false, k), k);
        present_layered(self.panel, &canvas, at);
    }

    fn setup_appearance(&self) -> Appearance {
        self.setup.appearance
    }

    fn refresh(&mut self) {
        if self.panel_shown {
            self.draw_panel(None);
        }
        self.schedule();
    }

    fn setup_outcome(&mut self, outcome: trainer_setup::Outcome) {
        let now = self.now();
        match outcome {
            trainer_setup::Outcome::Commit(name, appearance) => {
                self.trainer = Some((name, appearance));
                let pictures = std::mem::take(&mut self.starter.pictures);
                self.starter = StarterScreen::new(self.reduced_motion, now);
                self.starter.pictures = pictures;
                self.screen = Screen::Starter;
            }
            trainer_setup::Outcome::Cancel => self.close_panel(),
            trainer_setup::Outcome::None => {}
        }
        if self.setup.step == Step::Name && matches!(self.screen, Screen::Setup) {
            let gender = if self.setup.appearance == Appearance::Male {
                naming::Gender::Male
            } else {
                naming::Gender::Female
            };
            let naming = Naming::new(
                self.setup.line(self.language),
                &self.setup.name,
                gender,
                7,
                Some(150),
                self.korean,
                self.reduced_motion,
                now,
            );
            self.screen = Screen::Naming(Box::new(naming));
        }
    }

    fn naming_outcome(&mut self, outcome: Option<naming::Outcome>) {
        match outcome {
            Some(naming::Outcome::Commit(text)) => {
                // An empty name stays on the name entry, as on macOS.
                if let Some(name) = normalized_name(&text) {
                    self.setup.named(name);
                    self.screen = Screen::Setup;
                }
            }
            Some(naming::Outcome::Cancel) => {
                self.screen = Screen::Setup;
                let outcome = self.setup.naming_cancelled();
                self.setup_outcome(outcome);
            }
            None => {}
        }
    }

    fn starter_chosen(&mut self, species: Option<&'static str>) {
        let (Some(species), Some((name, appearance))) = (species, self.trainer.clone()) else {
            return;
        };
        let appearance = if appearance == Appearance::Male {
            "male"
        } else {
            "female"
        };
        self.result = Some(Some(Chosen {
            species: species.to_owned(),
            trainer: Trainer {
                name,
                appearance: appearance.to_owned(),
                id: pokeailday::analytics::new_uuid(),
            },
        }));
        // SAFETY: wakes the loop in `choose`, which is waiting in `GetMessageW`.
        unsafe { PostMessageW(self.invite, WM_NULL, 0, 0) };
    }

    fn key_down(&mut self, vk: u32) {
        self.skip_char = false;
        let now = self.now();
        let mods = modifiers();
        if vk == VK_HANGUL {
            self.korean = !self.korean;
            if let Screen::Naming(naming) = &mut self.screen {
                naming.input_source_changed(self.korean, now);
            }
            self.refresh();
            return;
        }
        if self.help.is_some() {
            if matches!(
                Key::decode(vk, mods),
                Some(Key::Confirm | Key::Cancel | Key::Back | Key::Help)
            ) {
                self.help = None;
                self.refresh();
            }
            return;
        }
        if let Screen::Naming(naming) = &mut self.screen {
            if vk == VK_F1 {
                self.help = Some(shell_help::Help {
                    back: pokeailday::ui::hgss::Rect::new(0.0, 0.0, 0.0, 0.0),
                });
            } else if let Some(input) =
                naming::Input::decode(vk, mods.shift, mods.ctrl || mods.alt, self.korean)
            {
                self.skip_char = true;
                let outcome = naming.input(input, now);
                self.naming_outcome(outcome);
            }
            self.refresh();
            return;
        }
        let Some(key) = Key::decode(vk, mods) else {
            return;
        };
        if key == Key::Help {
            self.help = Some(shell_help::Help {
                back: pokeailday::ui::hgss::Rect::new(0.0, 0.0, 0.0, 0.0),
            });
        } else {
            match self.screen {
                Screen::Setup => {
                    if let Some(outcome) = self.setup.key(key) {
                        self.setup_outcome(outcome);
                    }
                }
                Screen::Starter => {
                    if self.starter.leaves_on(key) {
                        self.close_panel();
                        return;
                    }
                    let species = self.starter.key(key, now);
                    self.starter_chosen(species);
                }
                Screen::Naming(_) => {}
            }
        }
        self.refresh();
    }

    fn char_typed(&mut self, unit: u32) {
        if std::mem::take(&mut self.skip_char) || self.help.is_some() {
            return;
        }
        let Some(c) = char::from_u32(unit).filter(|c| !c.is_control()) else {
            return;
        };
        let now = self.now();
        if let Screen::Naming(naming) = &mut self.screen {
            let outcome = naming.input(naming::Input::Character(c), now);
            self.naming_outcome(outcome);
            self.refresh();
        }
    }

    /// `x`, `y` in device pixels of the panel.
    fn pointer(&mut self, x: f64, y: f64, click: bool) {
        let k = self.panel_k();
        let (px, py) = (x / k, y / k);
        let button = if shell::close_button().contains((px, py)) {
            shell::Button::Close
        } else if shell::help_button().contains((px, py)) {
            shell::Button::Help
        } else {
            shell::Button::None
        };
        if !click {
            self.hovered = button;
        }
        let point = (px - shell::CONTENT.0, py - shell::CONTENT.1);
        let now = self.now();
        if let Some(help) = &self.help {
            if click && help.back.contains(point) {
                self.help = None;
            }
        } else if (0.0..512.0).contains(&point.0) && (0.0..384.0).contains(&point.1) {
            match &mut self.screen {
                Screen::Setup => {
                    let outcome = self.setup.pointer(&self.fonts, self.language, point, click);
                    if let Some(outcome) = outcome {
                        self.setup_outcome(outcome);
                    }
                }
                Screen::Naming(naming) => {
                    let outcome = naming.pointer(point, click, now);
                    self.naming_outcome(outcome);
                }
                Screen::Starter => {
                    let species = self.starter.pointer(point, click, now);
                    self.starter_chosen(species);
                }
            }
        }
        self.refresh();
    }

    fn button_up(&mut self, x: f64, y: f64) {
        let pressed = std::mem::take(&mut self.pressed);
        let k = self.panel_k();
        let point = (x / k, y / k);
        match pressed {
            shell::Button::Close if shell::close_button().contains(point) => {
                self.close_panel();
                return;
            }
            shell::Button::Help if shell::help_button().contains(point) => {
                self.help = if self.help.is_some() {
                    None
                } else {
                    Some(shell_help::Help {
                        back: pokeailday::ui::hgss::Rect::new(0.0, 0.0, 0.0, 0.0),
                    })
                };
            }
            shell::Button::None => self.pointer(x, y, true),
            _ => {}
        }
        self.refresh();
    }

    fn hit_test(&self, screen_x: i32, screen_y: i32) -> u32 {
        hit_test(self.panel, (self.zoom, false), false, screen_x, screen_y)
    }

    fn resized(&mut self, width: i32) {
        let zoom = zoom_for_width(self.panel, width, false);
        if (zoom - self.zoom).abs() > 1e-3 {
            self.zoom = zoom;
            self.refresh();
        }
    }

    fn on_power(&mut self, setting: &POWERBROADCAST_SETTING) {
        self.display_on = setting.Data[0] != 0;
        self.schedule();
    }
}

fn with_flow(f: impl FnOnce(&mut Flow)) -> bool {
    FLOW.with(|slot| match slot.try_borrow_mut() {
        Ok(mut guard) => guard.as_mut().map(f).is_some(),
        Err(_) => false,
    })
}

fn read_flow<T>(f: impl FnOnce(&Flow) -> T) -> Option<T> {
    FLOW.with(|slot| {
        slot.try_borrow()
            .ok()
            .and_then(|guard| guard.as_ref().map(f))
    })
}

fn point(lparam: LPARAM) -> (f64, f64) {
    (f64::from(lparam as i16), f64::from((lparam >> 16) as i16))
}

unsafe extern "system" fn invite_proc(
    window: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    let handled = match message {
        WM_LBUTTONUP | WM_APP_SHOW => with_flow(Flow::open_panel),
        WM_TIMER if wparam == TIMER_FLOAT => with_flow(|f| {
            if !f.panel_shown {
                f.draw_invitation();
            }
        }),
        WM_POWERBROADCAST if wparam == PBT_POWERSETTINGCHANGE as usize => {
            // SAFETY: for PBT_POWERSETTINGCHANGE, lparam points at a POWERBROADCAST_SETTING.
            let setting = unsafe { &*(lparam as *const POWERBROADCAST_SETTING) };
            with_flow(|f| f.on_power(setting))
        }
        WM_WTSSESSION_CHANGE => with_flow(|f| {
            match wparam as u32 {
                WTS_SESSION_LOCK => f.locked = true,
                WTS_SESSION_UNLOCK => f.locked = false,
                _ => {}
            }
            f.schedule();
        }),
        WM_DPICHANGED => with_flow(|f| f.draw_invitation()),
        WM_CLOSE => with_flow(|f| f.result = Some(None)),
        _ => false,
    };
    if handled {
        return if message == WM_POWERBROADCAST { 1 } else { 0 };
    }
    // SAFETY: default handling for everything else.
    unsafe { DefWindowProcW(window, message, wparam, lparam) }
}

unsafe extern "system" fn panel_proc(
    window: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    match message {
        WM_NCHITTEST => {
            let (x, y) = point(lparam);
            if let Some(hit) = read_flow(|f| f.hit_test(x as i32, y as i32)) {
                return hit as LRESULT;
            }
        }
        WM_SIZING => {
            // SAFETY: for WM_SIZING, lparam points at the window rectangle being dragged.
            let rect = unsafe { &mut *(lparam as *mut RECT) };
            if read_flow(|f| sizing(f.panel, false, wparam as u32, rect, true)).is_some() {
                return 1;
            }
        }
        WM_SIZE => {
            let width = (lparam & 0xFFFF) as i32;
            with_flow(|f| f.resized(width));
        }
        WM_TIMER if wparam == TIMER_FRAME => {
            with_flow(|f| {
                let now = f.now();
                if let Screen::Naming(naming) = &mut f.screen {
                    let outcome = naming.tick(now);
                    f.naming_outcome(outcome);
                }
                f.refresh();
            });
            return 0;
        }
        WM_KEYDOWN | WM_SYSKEYDOWN => {
            if with_flow(|f| f.key_down(wparam as u32)) && message == WM_KEYDOWN {
                return 0;
            }
        }
        WM_CHAR => {
            if with_flow(|f| f.char_typed(wparam as u32)) {
                return 0;
            }
        }
        WM_MOUSEMOVE => {
            let (x, y) = point(lparam);
            with_flow(|f| {
                if !f.tracking {
                    let mut track = TRACKMOUSEEVENT {
                        cbSize: size_of::<TRACKMOUSEEVENT>() as u32,
                        dwFlags: TME_LEAVE,
                        hwndTrack: f.panel,
                        dwHoverTime: 0,
                    };
                    // SAFETY: asks for one WM_MOUSELEAVE on our own window.
                    f.tracking = unsafe { TrackMouseEvent(&mut track) } != 0;
                }
                f.pointer(x, y, false);
            });
            return 0;
        }
        WM_MOUSELEAVE => {
            with_flow(|f| {
                f.tracking = false;
                f.hovered = shell::Button::None;
                f.refresh();
            });
            return 0;
        }
        WM_LBUTTONDOWN => {
            with_flow(|f| {
                f.pressed = f.hovered;
                f.refresh();
            });
            // SAFETY: captures the mouse for our own window until the button is released.
            unsafe { SetCapture(window) };
            return 0;
        }
        WM_LBUTTONUP => {
            // SAFETY: releases the capture taken on button down.
            unsafe { ReleaseCapture() };
            let (x, y) = point(lparam);
            with_flow(|f| f.button_up(x, y));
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
            with_flow(Flow::refresh);
            return 0;
        }
        WM_ACTIVATE | WM_SHOWWINDOW => {
            with_flow(|f| f.schedule());
        }
        WM_CLOSE => {
            with_flow(Flow::close_panel);
            return 0;
        }
        _ => {}
    }
    // SAFETY: default handling for everything else.
    unsafe { DefWindowProcW(window, message, wparam, lparam) }
}
