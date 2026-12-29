//! Sends analytics (docs/specs/2026-12-14-windows-analytics.md) on its own thread, like the Mixpanel SDK's queue:
//! the UI thread only hands events over a channel. The thread keeps the queue in a file, sends batches of 50 over
//! WinHTTP and backs off 60…600 s while offline; with nothing queued it waits on the channel without a timer.

use pokeailday::analytics::{
    self, Context, Device, Endpoint, Event, PetSettings, Profile, Queue, Queued, checks_clock,
    clock_anomaly,
};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::time::{Duration, Instant};

/// The project token is built in (`POKEAILDAY_MIXPANEL_TOKEN_DEBUG` / `_RELEASE`); without one nothing is sent.
#[cfg(debug_assertions)]
const TOKEN: Option<&str> = option_env!("POKEAILDAY_MIXPANEL_TOKEN_DEBUG");
#[cfg(not(debug_assertions))]
const TOKEN: Option<&str> = option_env!("POKEAILDAY_MIXPANEL_TOKEN_RELEASE");
#[cfg(debug_assertions)]
const ENVIRONMENT: &str = "development";
#[cfg(not(debug_assertions))]
const ENVIRONMENT: &str = "production";

/// A burst of events goes out together this long after the first.
const GATHER: Duration = Duration::from_secs(10);
const FIRST_RETRY: Duration = Duration::from_secs(60);
const LAST_RETRY: Duration = Duration::from_secs(600);

enum Message {
    Identify(Profile),
    Event(Event),
    /// The pet settings now: every later event carries them (spec 2026-12-17-pet-settings-analytics).
    PetSettings(PetSettings),
    /// `githubPetStatus` from now on.
    GitHubStatus(&'static str),
    /// Answered once everything before it is in the queue file.
    Flush(Sender<()>),
}

/// The UI's handle; cheap to clone for other workers (the saver's `save_result`).
#[derive(Clone, Default)]
pub struct Analytics {
    sender: Option<Sender<Message>>,
}

impl Analytics {
    /// Starts the thread, or a handle that drops everything when the build has no token.
    pub fn start(local_app_data: Option<PathBuf>) -> Analytics {
        let token = TOKEN.map(str::trim).filter(|t| !t.is_empty());
        let (Some(token), Some(base)) = (token, local_app_data) else {
            return Analytics::default();
        };
        let qa = std::env::var("POKEAILDAY_ANALYTICS_QA").as_deref() == Ok("1");
        // A QA run keeps its own queue and clock, as the macOS QA instance does.
        let folder = base
            .join("PokeAIlday")
            .join(if qa { "analytics-qa" } else { "analytics" });
        let context = Context {
            token: token.to_owned(),
            device_id: String::new(),
            distinct_id: qa.then(analytics::new_uuid),
            environment: ENVIRONMENT,
            qa,
            os_version: String::new(),
            app_version: env!("CARGO_PKG_VERSION").to_owned(),
            profile_origin: None,
            pet: None,
            github: "none",
        };
        let (sender, receiver) = mpsc::channel();
        let started = std::thread::Builder::new()
            .name("analytics".into())
            .stack_size(256 * 1024)
            .spawn(move || run(&folder, context, &receiver));
        Analytics {
            sender: started.ok().map(|_| sender),
        }
    }

    pub fn identify(&self, profile: &Profile) {
        self.send(Message::Identify(profile.clone()));
    }

    pub fn record(&self, event: Event) {
        self.send(Message::Event(event));
    }

    /// Registers the pet settings for the events after this one; the channel keeps the order, so a
    /// `pet_menu_used` sent next carries the result of its change.
    pub fn pet_settings(&self, settings: PetSettings) {
        self.send(Message::PetSettings(settings));
    }

    /// Registers where the GitHub profile pet stands for the events after this one.
    pub fn github_status(&self, status: &'static str) {
        self.send(Message::GitHubStatus(status));
    }

    /// Waits, at most `timeout`, until what was recorded is in the queue file, so a quit keeps `app_quit`; the next
    /// launch sends it.
    pub fn flush(&self, timeout: Duration) {
        let (done, stored) = mpsc::channel();
        self.send(Message::Flush(done));
        let _ = stored.recv_timeout(timeout);
    }

    fn send(&self, message: Message) {
        if let Some(sender) = &self.sender {
            let _ = sender.send(message);
        }
    }
}

/// Where requests go: Mixpanel, or in debug builds `POKEAILDAY_MIXPANEL_SERVER_URL` (the local capture server).
struct Server {
    host: String,
    port: u16,
    secure: bool,
}

fn server() -> Server {
    let mixpanel = Server {
        host: "api.mixpanel.com".into(),
        port: 443,
        secure: true,
    };
    if !cfg!(debug_assertions) {
        return mixpanel;
    }
    let Ok(url) = std::env::var("POKEAILDAY_MIXPANEL_SERVER_URL") else {
        return mixpanel;
    };
    let (secure, rest) = match url.split_once("://") {
        Some(("https", rest)) => (true, rest),
        Some(("http", rest)) => (false, rest),
        _ => return mixpanel,
    };
    let authority = rest.split('/').next().unwrap_or_default();
    let (host, port) = match authority.rsplit_once(':') {
        Some((host, port)) => (host, port.parse().ok()),
        None => (authority, None),
    };
    Server {
        host: host.to_owned(),
        port: port.unwrap_or(if secure { 443 } else { 80 }),
        secure,
    }
}

fn read<T: serde::de::DeserializeOwned + Default>(path: &Path) -> T {
    std::fs::read(path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

/// Replaces the file whole, so an exit mid-write leaves the previous one.
fn write<T: serde::Serialize>(path: &Path, value: &T) -> bool {
    let Ok(bytes) = serde_json::to_vec(value) else {
        return false;
    };
    let temp = path.with_extension("tmp");
    std::fs::write(&temp, bytes)
        .and_then(|_| std::fs::rename(&temp, path))
        .is_ok()
}

fn run(folder: &Path, mut context: Context, receiver: &Receiver<Message>) {
    super::watch::lower_priority();
    let _ = std::fs::create_dir_all(folder);
    let (queue_path, device_path) = (folder.join("queue.json"), folder.join("device.json"));
    let mut queue: Queue = read(&queue_path);
    let mut device: Device = read(&device_path);
    if device.id.is_empty() {
        device.id = analytics::new_uuid();
    }
    context.device_id = device.id.clone();
    context.os_version = os_version();
    let server = server();
    let previous = std::mem::replace(&mut device.process, super::crash::current());
    let crash_pending = previous
        .as_ref()
        .zip(device.last_version.as_deref())
        .and_then(|(stamp, version)| super::crash::previous(stamp, version))
        .is_some_and(|event| queue.push_crash(&event, &context));
    let mut pending = analytics::launch_events(&mut device, &context.app_version);
    let mut due = (!pending.is_empty() || !queue.items.is_empty()).then(Instant::now);
    let mut dirty = crash_pending;
    if !dirty && pending.is_empty() {
        write(&device_path, &device);
    }
    let mut retry = FIRST_RETRY;
    // The pet settings last put on the profile, so `$set` goes only when they change.
    let mut profile_pet: Option<(PetSettings, &'static str)> = None;
    loop {
        let mut messages: Vec<Message> = pending.drain(..).map(Message::Event).collect();
        let wait = due.map(|d| d.saturating_duration_since(Instant::now()));
        let first = match wait {
            // The launch's own events are handled at once.
            _ if !messages.is_empty() => Err(RecvTimeoutError::Timeout),
            None => receiver.recv().map_err(|_| RecvTimeoutError::Disconnected),
            Some(wait) => receiver.recv_timeout(wait),
        };
        let closing = match first {
            Ok(message) => {
                messages.push(message);
                false
            }
            Err(RecvTimeoutError::Timeout) => false,
            Err(RecvTimeoutError::Disconnected) => true,
        };
        messages.extend(receiver.try_iter());
        let changed = !messages.is_empty();
        let mut flushed = Vec::new();
        for message in messages {
            match message {
                Message::Identify(profile) => {
                    context.profile_origin = Some(profile.origin.clone());
                    if !context.qa {
                        context.distinct_id = Some(profile.id.clone());
                        queue.push(Queued {
                            endpoint: Endpoint::Engage,
                            time_ms: analytics::now_ms(),
                            body: context.set_once(&profile.origin),
                        });
                    }
                    set_profile_pet(&context, &mut queue, &mut profile_pet);
                }
                Message::Flush(done) => flushed.push(done),
                Message::PetSettings(settings) => {
                    context.pet = Some(settings);
                    set_profile_pet(&context, &mut queue, &mut profile_pet);
                }
                Message::GitHubStatus(status) => {
                    context.github = status;
                    set_profile_pet(&context, &mut queue, &mut profile_pet);
                }
                Message::Event(event) => {
                    let anomaly = checks_clock(event.name)
                        && clock_anomaly(&mut device.last_event_ms, event.time_ms);
                    queue.push(Queued {
                        endpoint: Endpoint::Track,
                        time_ms: event.time_ms,
                        body: context.track(&event, anomaly),
                    });
                }
            }
        }
        let pruned = queue.prune(analytics::now_ms());
        // Commit the diagnostic and its deduplication marker before advancing the process
        // stamp or sending. A failed replace keeps the old stamp available on restart.
        if changed || pruned || dirty {
            dirty = !write(&queue_path, &queue);
            if !dirty {
                write(&device_path, &device);
            }
        }
        for done in flushed {
            let _ = done.send(());
        }
        if closing {
            return;
        }
        let now = Instant::now();
        if dirty {
            if due.is_none_or(|d| d <= now) {
                due = Some(now + retry);
                retry = (retry * 2).min(LAST_RETRY);
            }
            continue;
        }
        if due.is_some_and(|d| d <= now) {
            due = None;
            while let Some((endpoint, body, count)) = queue.batch() {
                let Ok(bytes) = serde_json::to_vec(&body) else {
                    queue.delivered(count);
                    continue;
                };
                let path = endpoint.path();
                if super::net::post_json(&server.host, server.port, server.secure, path, &bytes)
                    .is_none()
                {
                    due = Some(Instant::now() + retry);
                    retry = (retry * 2).min(LAST_RETRY);
                    break;
                }
                retry = FIRST_RETRY;
                queue.delivered(count);
            }
            write(&queue_path, &queue);
        }
        if due.is_none() && !queue.items.is_empty() {
            due = Some(now + GATHER);
        }
    }
}

/// `people.set` of the pet settings once the profile is known (not in a QA run), and again only when they change.
fn set_profile_pet(
    context: &Context,
    queue: &mut Queue,
    last: &mut Option<(PetSettings, &'static str)>,
) {
    let identified = !context.qa && context.distinct_id.is_some();
    let now = |p: &PetSettings| Some((*p, context.github));
    let Some(pet) = context.pet.filter(|p| identified && *last != now(p)) else {
        return;
    };
    queue.push(Queued {
        endpoint: Endpoint::Engage,
        time_ms: analytics::now_ms(),
        body: context.set_pet(&pet),
    });
    *last = now(&pet);
}

/// `$os_version`: the real build (`GetVersionEx` reports 6.2 to unmanifested callers), e.g. `10.0.22631`.
fn os_version() -> String {
    use windows_sys::Win32::System::Registry::{
        HKEY_LOCAL_MACHINE, RRF_RT_REG_DWORD, RRF_RT_REG_SZ, RegGetValueW,
    };
    let key = super::wide(r"SOFTWARE\Microsoft\Windows NT\CurrentVersion");
    let dword = |name: &str| {
        let (mut value, mut size) = (0u32, 4u32);
        // SAFETY: reads one DWORD into our own buffer.
        let ok = unsafe {
            RegGetValueW(
                HKEY_LOCAL_MACHINE,
                key.as_ptr(),
                super::wide(name).as_ptr(),
                RRF_RT_REG_DWORD,
                std::ptr::null_mut(),
                (&raw mut value).cast(),
                &mut size,
            )
        } == 0;
        ok.then_some(value)
    };
    let mut build = [0u16; 32];
    let mut size = (build.len() * 2) as u32;
    // SAFETY: reads a short string into our own buffer of `size` bytes.
    let ok = unsafe {
        RegGetValueW(
            HKEY_LOCAL_MACHINE,
            key.as_ptr(),
            super::wide("CurrentBuildNumber").as_ptr(),
            RRF_RT_REG_SZ,
            std::ptr::null_mut(),
            build.as_mut_ptr().cast(),
            &mut size,
        )
    } == 0;
    let build = if ok {
        String::from_utf16_lossy(&build[..(size as usize / 2).saturating_sub(1)])
    } else {
        String::new()
    };
    match (
        dword("CurrentMajorVersionNumber"),
        dword("CurrentMinorVersionNumber"),
    ) {
        (Some(major), Some(minor)) => format!("{major}.{minor}.{build}"),
        _ => build,
    }
}
