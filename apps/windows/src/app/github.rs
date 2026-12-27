//! The GitHub profile pet's worker (docs/specs/2026-12-23-windows-github-profile-pet.md): it owns the coordinator, so
//! GitHub, drawing the GIF, the quiet minute and the save dialog never hold the UI thread. The panel reads `view`.

use super::{analytics::Analytics, net, panel, wide};
use pokeailday::canvas::Image;
use pokeailday::github::api::{Client, Request, Response, TokenStore, Tokens, Transport};
use pokeailday::github::coordinator::{Action, Coordinator, Event, Host, Settings, Shown, View};
use pokeailday::github::{gif, readme};
use pokeailday::nameplate;
use pokeailday::pokemon::Catalog;
use std::path::PathBuf;
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::Duration;
use windows_sys::Win32::Foundation::{HWND, SYSTEMTIME};

/// Built in like the Mixpanel tokens; without it only 「GIF로 저장」 works.
const CLIENT_ID: Option<&str> = option_env!("POKEAILDAY_GITHUB_APP_CLIENT_ID");
/// A 3 MB GIF's answer never carries its content (GitHub leaves it out over 1 MB); a README's may, as base64.
const MAX_ANSWER: usize = 4 * 1024 * 1024;
const TIMEOUT_MS: i32 = 30_000;
const CF_UNICODETEXT: u32 = 13;

static SENDER: Mutex<Option<Sender<Event>>> = Mutex::new(None);
static VIEW: Mutex<Option<View>> = Mutex::new(None);
/// Held while a file is written; true once the data was reset, after which nothing is written again.
static CLOSED: Mutex<bool> = Mutex::new(false);

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn folder() -> Option<PathBuf> {
    let local = std::env::var_os("LOCALAPPDATA").map(PathBuf::from)?;
    Some(local.join("PokeAIlday").join("github-pet"))
}

/// Starts the worker; `window` is the app's, which owns what the worker copies.
pub(super) fn start(window: HWND, analytics: Analytics) {
    let (sender, receiver) = channel();
    *lock(&SENDER) = Some(sender.clone());
    let window = window as usize;
    let _ = std::thread::Builder::new()
        .name("github".into())
        .spawn(move || run(window as HWND, analytics, sender, &receiver));
}

pub(super) fn send(event: Event) {
    if let Some(sender) = &*lock(&SENDER) {
        let _ = sender.send(event);
    }
}

pub(super) fn view() -> View {
    lock(&VIEW).clone().unwrap_or_default()
}

/// A press in the GitHub window. A switch shows its new value at once, even while the worker is busy.
pub(super) fn press(action: Action) {
    if let Some(view) = &mut *lock(&VIEW) {
        match action {
            Action::Auto(on) => view.auto = on,
            Action::Mini(on) => view.mini = on,
            Action::Scale(scale) => view.scale = scale,
            _ => {}
        }
    }
    send(Event::Pressed(action));
}

/// 데이터 초기화: the login and settings go; the picture on GitHub stays.
pub(super) fn forget() {
    let mut closed = lock(&CLOSED);
    *closed = true;
    if let Some(folder) = folder() {
        let _ = std::fs::remove_dir_all(folder);
    }
}

fn stored() -> Option<Settings> {
    let bytes = std::fs::read(folder()?.join("state.json")).ok()?;
    serde_json::from_slice(&bytes).ok()
}

/// `githubPetStatus` for the events recorded before the worker runs.
pub(super) fn analytics_status() -> &'static str {
    stored().map_or("none", |s| s.analytics_status())
}

fn run(window: HWND, analytics: Analytics, sender: Sender<Event>, receiver: &Receiver<Event>) {
    let client = CLIENT_ID.filter(|id| !id.is_empty()).map(|id| Client {
        client_id: id.to_owned(),
        transport: Https,
        readme_shows_pet: Default::default(),
    });
    if client.is_some() {
        watch_network(sender);
    }
    let host = Shell { window, analytics };
    let version = env!("CARGO_PKG_VERSION");
    let mut coordinator = Coordinator::new(client, Sealed, host, stored(), version);
    loop {
        let next = match coordinator.deadline() {
            Some(at) => {
                let wait = (at - super::unix_now()).max(0) as u64;
                receiver.recv_timeout(Duration::from_secs(wait))
            }
            None => receiver.recv().map_err(|_| RecvTimeoutError::Disconnected),
        };
        match next {
            Ok(event) => coordinator.handle(event),
            Err(RecvTimeoutError::Timeout) => coordinator.tick(),
            Err(RecvTimeoutError::Disconnected) => return,
        }
    }
}

/// Tells the worker when an address or interface changes, for as long as the app runs. It sends nothing itself.
fn watch_network(sender: Sender<Event>) {
    use windows_sys::Win32::NetworkManagement::IpHelper::{
        MIB_IPINTERFACE_ROW, MIB_NOTIFICATION_TYPE, NotifyIpInterfaceChange,
    };
    use windows_sys::Win32::Networking::WinSock::AF_UNSPEC;

    unsafe extern "system" fn changed(
        context: *const core::ffi::c_void,
        _: *const MIB_IPINTERFACE_ROW,
        _: MIB_NOTIFICATION_TYPE,
    ) {
        // SAFETY: the leaked `Sender` below; `Sender` is `Sync`.
        let sender = unsafe { &*context.cast::<Sender<Event>>() };
        let _ = sender.send(Event::NetworkChanged);
    }
    // Leaked once: the callback may run until the process ends.
    let context: *const Sender<Event> = Box::leak(Box::new(sender));
    let mut handle = std::ptr::null_mut();
    // SAFETY: the callback and its context live as long as the process.
    unsafe { NotifyIpInterfaceChange(AF_UNSPEC, Some(changed), context.cast(), 0, &mut handle) };
}

struct Https;

impl Transport for Https {
    fn send(&self, request: &Request) -> Option<Response> {
        let headers: String = request.headers.iter().map(|h| format!("{h}\r\n")).collect();
        let (status, body) = net::send(&net::Call {
            verb: request.method,
            host: request.host,
            path: &request.path,
            headers: &headers,
            body: &request.body,
            timeout_ms: TIMEOUT_MS,
            max_bytes: MAX_ANSWER,
            ..net::Call::default()
        })?;
        Some(Response {
            status: status as u16,
            body,
        })
    }
}

/// Replaces `name` in the folder whole, or leaves the old one.
fn write(name: &str, bytes: &[u8]) -> bool {
    let closed = lock(&CLOSED);
    let Some(folder) = folder().filter(|_| !*closed) else {
        return false;
    };
    let temp = folder.join(format!("{name}.tmp"));
    std::fs::create_dir_all(&folder).is_ok()
        && std::fs::write(&temp, bytes).is_ok()
        && std::fs::rename(&temp, folder.join(name)).is_ok()
}

/// The tokens, sealed with DPAPI for this Windows user.
struct Sealed;

impl TokenStore for Sealed {
    fn load(&self) -> Option<Tokens> {
        let sealed = std::fs::read(folder()?.join("tokens.dat")).ok()?;
        serde_json::from_slice(&pokeailday::save::unseal(&sealed)?).ok()
    }

    fn save(&mut self, tokens: &Tokens) -> bool {
        serde_json::to_vec(tokens)
            .ok()
            .and_then(|plain| pokeailday::save::seal(&plain).ok())
            .is_some_and(|sealed| write("tokens.dat", &sealed))
    }

    fn delete(&mut self) {
        if let Some(folder) = folder() {
            let _ = std::fs::remove_file(folder.join("tokens.dat"));
        }
    }
}

struct Shell {
    window: HWND,
    analytics: Analytics,
}

impl Host for Shell {
    fn now(&self) -> i64 {
        super::unix_now()
    }

    fn local_time(&self, at: i64, korean: bool) -> String {
        local_time(at, korean).unwrap_or_default()
    }

    fn render(&mut self, shown: &Shown) -> Option<Vec<u8>> {
        let (pet, look) = (&shown.pet, shown.look);
        // Without the nickname the label is the species' name.
        let art = super::pet_art(&pet.species, None, pet.korean, pet.shiny, pet.form.clone());
        let dex = Catalog::load().species(&pet.species)?.dex;
        let (picture, faces_right) = if look.mini {
            let icon = art.mini_icon.map(Image::from_bitmap);
            (icon, super::faces_right(&pet.species, true))
        } else {
            let sprites = super::sprite_folder()?;
            let form = pet.form.as_deref();
            let front = gif::front(sprites.parent()?, dex, form, pet.female, pet.shiny);
            (front, gif::front_faces_right(dex))
        };
        let lines: Vec<String> = [
            look.shows_name.then_some(art.label),
            look.shows_level.then(|| format!("Lv.{}", pet.level)),
        ]
        .into_iter()
        .flatten()
        .collect();
        let lines = if look.mini {
            lines
        } else {
            vec![lines.join(" ")]
        };
        let font =
            pokeailday::assets::read(super::starter::font_folder()?.join("Galmuri9.ttf")).ok()?;
        let plates: Vec<Image> = lines
            .iter()
            .filter_map(|line| nameplate::name_image(&font, line).map(Image::from_bitmap))
            .collect();
        gif::render(&picture?, &plates, look, faces_right)
    }

    fn copy(&mut self, text: &str) {
        copy(self.window, text);
    }

    fn open(&mut self, link: &str) {
        super::open_link(link);
    }

    fn save_gif(&mut self, gif: &[u8]) -> Option<bool> {
        let path = ask_where()?;
        Some(std::fs::write(path, gif).is_ok())
    }

    fn store(&mut self, settings: &Settings) {
        if let Ok(bytes) = serde_json::to_vec(settings) {
            write("state.json", &bytes);
        }
    }

    fn show(&mut self, view: View) {
        let mut shown = lock(&VIEW);
        if shown.as_ref() != Some(&view) {
            *shown = Some(view);
            drop(shown);
            panel::pet_display_changed();
        }
    }

    fn record(&mut self, status: &'static str, event: pokeailday::analytics::Event) {
        self.analytics.github_status(status);
        self.analytics.record(event);
    }
}

/// The short date and time in the app's language.
fn local_time(at: i64, korean: bool) -> Option<String> {
    use windows_sys::Win32::Foundation::FILETIME;
    use windows_sys::Win32::Globalization::{
        DATE_SHORTDATE, GetDateFormatEx, GetTimeFormatEx, TIME_NOSECONDS,
    };
    use windows_sys::Win32::System::Time::{FileTimeToSystemTime, SystemTimeToTzSpecificLocalTime};
    let ticks = u64::try_from(at + 11_644_473_600).ok()? * 10_000_000;
    let file = FILETIME {
        dwLowDateTime: ticks as u32,
        dwHighDateTime: (ticks >> 32) as u32,
    };
    let (mut utc, mut local) = (SYSTEMTIME::default(), SYSTEMTIME::default());
    let (mut date, mut time) = ([0u16; 80], [0u16; 80]);
    let name = wide(if korean { "ko-KR" } else { "en-US" });
    let locale = name.as_ptr();
    // SAFETY: each call fills a buffer of ours of the given length; the locale name outlives them.
    let (dates, times) = unsafe {
        if FileTimeToSystemTime(&file, &mut utc) == 0
            || SystemTimeToTzSpecificLocalTime(std::ptr::null(), &utc, &mut local) == 0
        {
            return None;
        }
        (
            GetDateFormatEx(
                locale,
                DATE_SHORTDATE,
                &local,
                std::ptr::null(),
                date.as_mut_ptr(),
                date.len() as i32,
                std::ptr::null(),
            ),
            GetTimeFormatEx(
                locale,
                TIME_NOSECONDS,
                &local,
                std::ptr::null(),
                time.as_mut_ptr(),
                time.len() as i32,
            ),
        )
    };
    // Both lengths count the closing null.
    let text = |buffer: &[u16], n: i32| {
        let n = usize::try_from(n).ok()?.checked_sub(1)?;
        Some(String::from_utf16_lossy(&buffer[..n]))
    };
    Some(format!("{} {}", text(&date, dates)?, text(&time, times)?))
}

/// Puts `text` on the clipboard; another app may hold it for a moment.
fn copy(window: HWND, text: &str) {
    use windows_sys::Win32::Foundation::GlobalFree;
    use windows_sys::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, OpenClipboard, SetClipboardData,
    };
    use windows_sys::Win32::System::Memory::{
        GMEM_MOVEABLE, GlobalAlloc, GlobalLock, GlobalUnlock,
    };
    let text = wide(text);
    // SAFETY: the clipboard is closed on every path after it opened, and the memory is freed unless it took it.
    unsafe {
        let mut open = false;
        for _ in 0..10 {
            open = OpenClipboard(window) != 0;
            if open {
                break;
            }
            std::thread::sleep(Duration::from_millis(30));
        }
        if !open {
            return;
        }
        let memory = GlobalAlloc(GMEM_MOVEABLE, text.len() * 2);
        if !memory.is_null() {
            let place = GlobalLock(memory).cast::<u16>();
            if !place.is_null() {
                std::ptr::copy_nonoverlapping(text.as_ptr(), place, text.len());
                GlobalUnlock(memory);
            }
            EmptyClipboard();
            if place.is_null() || SetClipboardData(CF_UNICODETEXT, memory).is_null() {
                GlobalFree(memory);
            }
        }
        CloseClipboard();
    }
}

/// The save dialog, over the panel (which stays on top) and on this thread, so the pet keeps moving.
fn ask_where() -> Option<PathBuf> {
    use std::os::windows::ffi::OsStringExt;
    use windows_sys::Win32::System::Com::{
        COINIT_APARTMENTTHREADED, CoInitializeEx, CoUninitialize,
    };
    use windows_sys::Win32::UI::Controls::Dialogs::{
        GetSaveFileNameW, OFN_HIDEREADONLY, OFN_NOCHANGEDIR, OFN_OVERWRITEPROMPT,
        OFN_PATHMUSTEXIST, OPENFILENAMEW,
    };
    let mut file = wide(readme::GIF_PATH);
    file.resize(4096, 0);
    // `wide` ends each part with a null; a second one ends the list.
    let filter = wide("GIF\0*.gif\0");
    let extension = wide("gif");
    let mut dialog = OPENFILENAMEW {
        lStructSize: size_of::<OPENFILENAMEW>() as u32,
        hwndOwner: panel::window(),
        lpstrFilter: filter.as_ptr(),
        lpstrFile: file.as_mut_ptr(),
        nMaxFile: file.len() as u32,
        lpstrDefExt: extension.as_ptr(),
        Flags: OFN_HIDEREADONLY | OFN_NOCHANGEDIR | OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST,
        ..Default::default()
    };
    // SAFETY: the buffers outlive the call; COM is left again only when this call entered it.
    let chosen = unsafe {
        let com = CoInitializeEx(std::ptr::null(), COINIT_APARTMENTTHREADED as u32) >= 0;
        let chosen = GetSaveFileNameW(&mut dialog) != 0;
        if com {
            CoUninitialize();
        }
        chosen
    };
    let end = file.iter().position(|c| *c == 0)?;
    chosen.then(|| std::ffi::OsString::from_wide(&file[..end]).into())
}
