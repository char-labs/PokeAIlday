//! Gym rematch notices as toasts Windows keeps on its own schedule, so they come while the app is closed, as macOS
//! schedules weekly notifications (`GameNotificationCoordinator.scheduleRematches`). WinRT through raw COM: combase
//! is looked up with `GetProcAddress` and the interfaces are called by vtable slot (Wine's
//! windows.ui.notifications.idl and windows.data.xml.dom.idl give the IIDs and the order). Runs on a worker.

use std::ffi::c_void;
use std::ptr::null_mut;

use pokeailday::notices::{Click, Rematch, SCHEME};
use windows_sys::Win32::Foundation::{FILETIME, SYSTEMTIME};
use windows_sys::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
use windows_sys::Win32::System::Registry::{HKEY_CURRENT_USER, REG_SZ, RegSetKeyValueW};
use windows_sys::Win32::System::SystemInformation::{GetLocalTime, GetSystemTimeAsFileTime};
use windows_sys::Win32::System::Time::{
    FileTimeToSystemTime, SystemTimeToFileTime, TzSpecificLocalTimeToSystemTime,
};
use windows_sys::core::GUID;

/// The app's notification identity, registered under HKCU for unpackaged apps.
const APP_ID: &str = "PokeAIlday.Pet";
/// Ids of this app's scheduled rematch toasts; ids are short (`rm-<badge>-<week>`).
const PREFIX: &str = "rm-";
/// Ids of the first-activity guide's toasts.
const GUIDE_PREFIX: &str = "fa-";
/// Scheduled toasts do not repeat: four weeks ahead, filled again on every start.
/// ponytail: a PC left without the app for four weeks stops getting rematch notices until the app runs again.
const WEEKS: u32 = 4;

const IID_MANAGER_STATICS: GUID = GUID::from_u128(0x50ac103f_d235_4598_bbef_98fe4d1a3ad4);
const IID_SCHEDULED_FACTORY: GUID = GUID::from_u128(0xe7bed191_0bb9_4189_8394_31761b476fd7);
const IID_SCHEDULED: GUID = GUID::from_u128(0x79f577f8_0de7_48cd_9740_9b370490c838);
const IID_XML_DOCUMENT: GUID = GUID::from_u128(0xf7f3a506_1e87_42d6_bcfb_b8c809fa5494);
const IID_XML_DOCUMENT_IO: GUID = GUID::from_u128(0x6cd0e74e_ee65_4489_9ebf_ca43e87ba637);

/// Replaces this app's scheduled rematch toasts with the next four weeks of `rematches` (none removes them all).
/// `icon` is the app icon file the notification header shows. Failures leave the schedule as it was.
pub fn schedule(rematches: Vec<Rematch>, icon: Option<std::path::PathBuf>) {
    worker(icon, move |rt| sync(rt, &rematches));
}

/// Replaces the first-activity guide's toasts, `notice` (title, body) after each of `FIRST_ACTIVITY`; None removes
/// those not shown yet.
pub fn guide(notice: Option<(String, String)>, icon: Option<std::path::PathBuf>) {
    worker(icon, move |rt| {
        let notifier = notifier(rt)?;
        clear(rt, &notifier, GUIDE_PREFIX)?;
        let (title, body) = notice?;
        let factory = factory(rt)?;
        let mut now = FILETIME::default();
        // SAFETY: fills the struct.
        unsafe { GetSystemTimeAsFileTime(&mut now) };
        let now = (u64::from(now.dwHighDateTime) << 32 | u64::from(now.dwLowDateTime)) as i64;
        for (code, seconds) in pokeailday::notices::FIRST_ACTIVITY {
            let id = format!("{GUIDE_PREFIX}{code}");
            let _ = add(
                rt,
                &notifier,
                &factory,
                &id,
                &content(&title, &body, Click::Guide(code)),
                now + seconds * 10_000_000,
            );
        }
        Some(())
    });
}

/// Runs `job` with WinRT on its own thread, the app's identity registered first.
fn worker(
    icon: Option<std::path::PathBuf>,
    job: impl FnOnce(&Runtime) -> Option<()> + Send + 'static,
) {
    let _ = std::thread::Builder::new()
        .name("toasts".into())
        .spawn(move || {
            if cfg!(feature = "bundled")
                && let (Some(path), Ok(bytes)) = (
                    &icon,
                    pokeailday::assets::read(std::path::Path::new("app.ico")),
                )
                && std::fs::read(path).ok().as_deref() != Some(&bytes[..])
            {
                let _ = path.parent().map(std::fs::create_dir_all);
                let _ = std::fs::write(path, bytes);
            }
            let icon = icon
                .filter(|i| i.is_file())
                .map(|i| i.to_string_lossy().into_owned());
            register(icon.as_deref());
            if let Some(rt) = Runtime::load() {
                // SAFETY: the functions came from combase with these signatures; MTA on this thread only.
                if unsafe { (rt.initialize)(1) } >= 0 {
                    let _ = job(&rt);
                    // SAFETY: pairs the RoInitialize above; every COM pointer is released by now.
                    unsafe { (rt.uninitialize)() };
                }
            }
        });
}

/// The display name and icon of `APP_ID` (HKCU\Software\Classes\AppUserModelId), which unpackaged apps need for
/// their toasts to show.
fn register(icon: Option<&str>) {
    let app = format!("AppUserModelId\\{APP_ID}");
    set_value(&app, "DisplayName", "PokeAIlday");
    if let Some(icon) = icon {
        set_value(&app, "IconUri", icon);
    }
    // What a clicked toast starts. The copy that ran last answers.
    if let Ok(exe) = std::env::current_exe() {
        set_value(SCHEME, "", "URL:PokeAIlday");
        set_value(SCHEME, "URL Protocol", "");
        set_value(
            &format!("{SCHEME}\\shell\\open\\command"),
            "",
            &format!("\"{}\" \"%1\"", exe.display()),
        );
    }
}

/// Text value `name` of `key` under this user's `Software\Classes`.
fn set_value(key: &str, name: &str, value: &str) {
    let key = wide(&format!("Software\\Classes\\{key}"));
    let (name, value) = (wide(name), wide(value));
    // SAFETY: NUL-terminated strings; the byte count includes the terminator.
    unsafe {
        RegSetKeyValueW(
            HKEY_CURRENT_USER,
            key.as_ptr(),
            name.as_ptr(),
            REG_SZ,
            value.as_ptr().cast(),
            (value.len() * 2) as u32,
        );
    }
}

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain([0]).collect()
}

type Hstring = *mut c_void;

struct Runtime {
    initialize: unsafe extern "system" fn(i32) -> i32,
    uninitialize: unsafe extern "system" fn(),
    activate: unsafe extern "system" fn(Hstring, *mut *mut c_void) -> i32,
    factory: unsafe extern "system" fn(Hstring, *const GUID, *mut *mut c_void) -> i32,
    create: unsafe extern "system" fn(*const u16, u32, *mut Hstring) -> i32,
    delete: unsafe extern "system" fn(Hstring) -> i32,
    buffer: unsafe extern "system" fn(Hstring, *mut u32) -> *const u16,
}

impl Runtime {
    fn load() -> Option<Self> {
        let name = wide("combase.dll");
        // SAFETY: a system DLL by name; it stays loaded for the process.
        let module = unsafe { LoadLibraryW(name.as_ptr()) };
        if module.is_null() {
            return None;
        }
        macro_rules! get {
            ($name:literal, $ty:ty) => {
                // SAFETY: combase exports these since Windows 8 with the signatures in `Runtime`.
                unsafe {
                    std::mem::transmute::<unsafe extern "system" fn() -> isize, $ty>(
                        GetProcAddress(module, $name.as_ptr().cast())?,
                    )
                }
            };
        }
        Some(Self {
            initialize: get!(c"RoInitialize", unsafe extern "system" fn(i32) -> i32),
            uninitialize: get!(c"RoUninitialize", unsafe extern "system" fn()),
            activate: get!(
                c"RoActivateInstance",
                unsafe extern "system" fn(Hstring, *mut *mut c_void) -> i32
            ),
            factory: get!(
                c"RoGetActivationFactory",
                unsafe extern "system" fn(Hstring, *const GUID, *mut *mut c_void) -> i32
            ),
            create: get!(
                c"WindowsCreateString",
                unsafe extern "system" fn(*const u16, u32, *mut Hstring) -> i32
            ),
            delete: get!(
                c"WindowsDeleteString",
                unsafe extern "system" fn(Hstring) -> i32
            ),
            buffer: get!(
                c"WindowsGetStringRawBuffer",
                unsafe extern "system" fn(Hstring, *mut u32) -> *const u16
            ),
        })
    }

    fn string(&self, text: &str) -> Option<Str<'_>> {
        let units: Vec<u16> = text.encode_utf16().collect();
        let mut out = null_mut();
        // SAFETY: the units outlive the call; the string copies them.
        (unsafe { (self.create)(units.as_ptr(), units.len() as u32, &mut out) } >= 0)
            .then_some(Str(self, out))
    }

    fn factory(&self, class: &str, iid: &GUID) -> Option<Com> {
        let class = self.string(class)?;
        let mut out = null_mut();
        // SAFETY: a class name and IID; `out` receives an owned reference.
        check(unsafe { (self.factory)(class.1, iid, &mut out) })?;
        Com::new(out)
    }

    fn activate(&self, class: &str) -> Option<Com> {
        let class = self.string(class)?;
        let mut out = null_mut();
        // SAFETY: as above.
        check(unsafe { (self.activate)(class.1, &mut out) })?;
        Com::new(out)
    }
}

/// An owned HSTRING.
struct Str<'a>(&'a Runtime, Hstring);

impl Drop for Str<'_> {
    fn drop(&mut self) {
        // SAFETY: created by WindowsCreateString or handed over by a getter; deleted once.
        unsafe { (self.0.delete)(self.1) };
    }
}

impl Str<'_> {
    fn text(&self) -> String {
        let mut len = 0;
        // SAFETY: the buffer lives as long as the string; `len` units are readable.
        let data = unsafe { (self.0.buffer)(self.1, &mut len) };
        if data.is_null() {
            return String::new();
        }
        // SAFETY: as above.
        String::from_utf16_lossy(unsafe { std::slice::from_raw_parts(data, len as usize) })
    }
}

/// An owned COM interface pointer.
struct Com(*mut c_void);

impl Drop for Com {
    fn drop(&mut self) {
        // SAFETY: IUnknown::Release, slot 2, on a reference this owns.
        unsafe { self.call::<unsafe extern "system" fn(*mut c_void) -> u32>(2)(self.0) };
    }
}

impl Com {
    fn new(raw: *mut c_void) -> Option<Self> {
        (!raw.is_null()).then_some(Self(raw))
    }

    /// The function in vtable slot `slot` (IInspectable's own end at 5).
    ///
    /// # Safety
    /// `F` must be the slot's signature.
    unsafe fn call<F: Copy>(&self, slot: usize) -> F {
        // SAFETY: a COM object starts with its vtable pointer; the caller names a slot it has.
        unsafe {
            let table = *(self.0 as *const *const usize);
            std::mem::transmute_copy(&*table.add(slot))
        }
    }

    fn query(&self, iid: &GUID) -> Option<Com> {
        let mut out = null_mut();
        // SAFETY: IUnknown::QueryInterface, slot 0.
        check(unsafe {
            self.call::<unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> i32>(
                0,
            )(self.0, iid, &mut out)
        })?;
        Com::new(out)
    }
}

fn check(result: i32) -> Option<()> {
    (result >= 0).then_some(())
}

type Out = unsafe extern "system" fn(*mut c_void, *mut *mut c_void) -> i32;
type In = unsafe extern "system" fn(*mut c_void, *mut c_void) -> i32;

fn notifier(rt: &Runtime) -> Option<Com> {
    let statics = rt.factory(
        "Windows.UI.Notifications.ToastNotificationManager",
        &IID_MANAGER_STATICS,
    )?;
    let id = rt.string(APP_ID)?;
    let mut raw = null_mut();
    // SAFETY: IToastNotificationManagerStatics::CreateToastNotifierWithId, slot 7.
    check(unsafe {
        statics.call::<unsafe extern "system" fn(*mut c_void, Hstring, *mut *mut c_void) -> i32>(7)(
            statics.0, id.1, &mut raw,
        )
    })?;
    Com::new(raw)
}

fn factory(rt: &Runtime) -> Option<Com> {
    rt.factory(
        "Windows.UI.Notifications.ScheduledToastNotification",
        &IID_SCHEDULED_FACTORY,
    )
}

/// Takes this app's toasts whose id starts with `prefix` off the schedule.
fn clear(rt: &Runtime, notifier: &Com, prefix: &str) -> Option<()> {
    // (IToastNotifier::GetScheduledToastNotifications 11, RemoveFromSchedule 10).
    let mut raw = null_mut();
    // SAFETY: as above.
    check(unsafe { notifier.call::<Out>(11)(notifier.0, &mut raw) })?;
    let list = Com::new(raw)?;
    let mut size = 0u32;
    // SAFETY: IVectorView::get_Size, slot 7.
    check(unsafe {
        list.call::<unsafe extern "system" fn(*mut c_void, *mut u32) -> i32>(7)(list.0, &mut size)
    })?;
    for index in 0..size {
        let mut raw = null_mut();
        // SAFETY: IVectorView::GetAt, slot 6.
        let got = unsafe {
            list.call::<unsafe extern "system" fn(*mut c_void, u32, *mut *mut c_void) -> i32>(6)(
                list.0, index, &mut raw,
            )
        };
        let Some(item) = check(got).and_then(|_| Com::new(raw)) else {
            continue;
        };
        let mut name = null_mut();
        // SAFETY: IScheduledToastNotification::get_Id, slot 11; the string is ours to delete.
        if check(unsafe { item.call::<Out>(11)(item.0, &mut name) }).is_some()
            && Str(rt, name).text().starts_with(prefix)
        {
            // SAFETY: as above; a list's item is a valid argument.
            unsafe { notifier.call::<In>(10)(notifier.0, item.0) };
        }
    }

    Some(())
}

fn sync(rt: &Runtime, rematches: &[Rematch]) -> Option<()> {
    let notifier = notifier(rt)?;
    clear(rt, &notifier, PREFIX)?;
    let factory = factory(rt)?;
    let mut now = SYSTEMTIME::default();
    // SAFETY: fills the struct.
    unsafe { GetLocalTime(&mut now) };
    let second =
        u32::from(now.wHour) * 3_600 + u32::from(now.wMinute) * 60 + u32::from(now.wSecond);
    let today = u32::from(now.wDayOfWeek) + 1;
    for rematch in rematches {
        for days in pokeailday::notices::starts(rematch.weekday, rematch.hour, today, second, WEEKS)
        {
            let Some(when) = delivery(&now, days, rematch.hour) else {
                continue;
            };
            let id = format!("{PREFIX}{}-{}", rematch.id, days / 7);
            let xml = content(
                &rematch.notice.title,
                &rematch.notice.body,
                Click::Rematch(rematch.id),
            );
            let _ = add(rt, &notifier, &factory, &id, &xml, when);
        }
    }
    Some(())
}

fn add(rt: &Runtime, notifier: &Com, factory: &Com, id: &str, xml: &str, when: i64) -> Option<()> {
    let document = rt.activate("Windows.Data.Xml.Dom.XmlDocument")?;
    let io = document.query(&IID_XML_DOCUMENT_IO)?;
    let xml = rt.string(xml)?;
    // SAFETY: IXmlDocumentIO::LoadXml, slot 6.
    check(unsafe {
        io.call::<unsafe extern "system" fn(*mut c_void, Hstring) -> i32>(6)(io.0, xml.1)
    })?;
    let document = document.query(&IID_XML_DOCUMENT)?;
    let mut raw = null_mut();
    // SAFETY: IScheduledToastNotificationFactory::CreateScheduledToastNotification, slot 6; DateTime is one i64.
    check(unsafe {
        factory.call::<unsafe extern "system" fn(*mut c_void, *mut c_void, i64, *mut *mut c_void) -> i32>(6)(
            factory.0,
            document.0,
            when,
            &mut raw,
        )
    })?;
    let toast = Com::new(raw)?.query(&IID_SCHEDULED)?;
    let id = rt.string(id)?;
    // SAFETY: IScheduledToastNotification::put_Id, slot 10.
    check(unsafe {
        toast.call::<unsafe extern "system" fn(*mut c_void, Hstring) -> i32>(10)(toast.0, id.1)
    })?;
    // SAFETY: IToastNotifier::AddToSchedule, slot 9.
    check(unsafe { notifier.call::<In>(9)(notifier.0, toast.0) })
}

/// The toast: the title and up to two lines of body (a rematch's slot and invitation), as macOS shows them.
/// A click starts the app with the notice's URL.
fn content(title: &str, body: &str, click: Click) -> String {
    let escape = |t: &str| {
        t.replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
            .replace('"', "&quot;")
    };
    let lines: String = std::iter::once(title)
        .chain(body.lines())
        .take(3)
        .map(|l| format!("<text>{}</text>", escape(l)))
        .collect();
    format!(
        "<toast activationType=\"protocol\" launch=\"{}\"><visual><binding template=\"ToastGeneric\">{lines}</binding></visual></toast>",
        click.url()
    )
}

/// `days` after today's date at `hour`:00 local time, as UTC 100 ns ticks since 1601 (WinRT `DateTime`), so a
/// daylight-saving change in between still lands on the local hour.
fn delivery(now: &SYSTEMTIME, days: u32, hour: u32) -> Option<i64> {
    let midnight = SYSTEMTIME {
        wHour: 0,
        wMinute: 0,
        wSecond: 0,
        wMilliseconds: 0,
        ..*now
    };
    let mut ticks = FILETIME::default();
    // SAFETY: plain conversions between the structs.
    unsafe {
        check(SystemTimeToFileTime(&midnight, &mut ticks) as i32 - 1)?;
        let naive = (u64::from(ticks.dwHighDateTime) << 32 | u64::from(ticks.dwLowDateTime))
            + (u64::from(days) * 86_400 + u64::from(hour) * 3_600) * 10_000_000;
        let target = FILETIME {
            dwLowDateTime: naive as u32,
            dwHighDateTime: (naive >> 32) as u32,
        };
        let (mut local, mut utc) = (SYSTEMTIME::default(), SYSTEMTIME::default());
        check(FileTimeToSystemTime(&target, &mut local) as i32 - 1)?;
        check(TzSpecificLocalTimeToSystemTime(std::ptr::null(), &local, &mut utc) as i32 - 1)?;
        check(SystemTimeToFileTime(&utc, &mut ticks) as i32 - 1)?;
    }
    Some((u64::from(ticks.dwHighDateTime) << 32 | u64::from(ticks.dwLowDateTime)) as i64)
}
