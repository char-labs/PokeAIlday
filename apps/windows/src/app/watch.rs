//! The one worker thread: waits on `ReadDirectoryChangesW` for the transcript folders, reads only the
//! files that changed, judges which agent sessions work (`pokeailday::activity`, the macOS rules) and posts
//! the earned tokens and that state to the pet window. It never polls a folder that exists; it wakes for a
//! change, a command process's exit, or the next moment a quiet turn rests.

use super::{WM_APP_USAGE, procs, wide};
use pokeailday::activity::{self, Activity, BackgroundCommand, ServiceProbe};
use pokeailday::others::{Databases, Store};
use pokeailday::usage::{Provider, Scan, UsageTracker};
use std::collections::{HashMap, HashSet};
use std::ffi::OsString;
use std::os::windows::ffi::OsStringExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use windows_sys::Win32::Foundation::{
    CloseHandle, HANDLE, HWND, INVALID_HANDLE_VALUE, WAIT_OBJECT_0, WAIT_TIMEOUT,
};
use windows_sys::Win32::Storage::FileSystem::{
    CreateFileW, FILE_FLAG_BACKUP_SEMANTICS, FILE_FLAG_OVERLAPPED, FILE_LIST_DIRECTORY,
    FILE_NOTIFY_CHANGE_FILE_NAME, FILE_NOTIFY_CHANGE_LAST_WRITE, FILE_NOTIFY_CHANGE_SIZE,
    FILE_NOTIFY_INFORMATION, FILE_SHARE_DELETE, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING,
    ReadDirectoryChangesW,
};
use windows_sys::Win32::System::IO::{CancelIo, GetOverlappedResult, OVERLAPPED};
use windows_sys::Win32::System::SystemServices::MAXIMUM_WAIT_OBJECTS;
use windows_sys::Win32::System::Threading::{
    CreateEventW, GetCurrentThread, INFINITE, SetEvent, SetThreadInformation, SetThreadPriority,
    THREAD_MODE_BACKGROUND_BEGIN, THREAD_POWER_THROTTLING_CURRENT_VERSION,
    THREAD_POWER_THROTTLING_EXECUTION_SPEED, THREAD_POWER_THROTTLING_STATE, ThreadPowerThrottling,
    WaitForMultipleObjects,
};
use windows_sys::Win32::UI::WindowsAndMessaging::PostMessageW;

/// Folders that do not exist yet, or that cannot be watched (some network or synced folders), are checked
/// this often; folders that can be watched are never polled.
const MISSING_FOLDER_RETRY_MS: u32 = 30_000;
/// Writes arriving this close together are read together.
const COALESCE: Duration = Duration::from_millis(250);
/// Files quiet this long give back their deduplication memory (as on macOS, 11 minutes).
const COMPACT_AFTER: Duration = Duration::from_secs(11 * 60);
/// A database is read at most this often, however often its agent writes.
const DATABASE_INTERVAL: Duration = Duration::from_secs(1);
/// While a turn works in a file its agent keeps open (a database, a Codex rollout), that file is asked this often:
/// Windows announces writes to an open file late or never. Nothing is asked on a beat at rest: a prompt, another
/// window coming to the front and the retry for missing folders ask once.
const OPEN_FILE_INTERVAL: Duration = Duration::from_secs(2);
/// After a prompt, how long to keep asking until its turn shows up.
const PROMPT_WINDOW: Duration = Duration::from_secs(10);
/// Codex rollouts that did not grow for this long are left to change notices.
const ROLLOUT_KEPT: Duration = Duration::from_secs(24 * 3600);
const BUFFER_WORDS: usize = 16 * 1024; // 64 KiB of change records, DWORD-aligned

/// A watched folder: transcripts of one agent, an agent's SQLite databases, Claude Code status files, or Orca's
/// Claude profiles (each profile keeps its status files in `<profile>\\home\\sessions`).
#[derive(Clone, Debug, PartialEq)]
pub enum Kind {
    Transcripts(Provider),
    Databases(Store),
    Statuses,
    Profiles,
    /// Holds a prompt history that is closed after every prompt (Codex `history.jsonl`, OpenCode
    /// `prompt-history.jsonl`), which tells of a turn whose own file stays open.
    Prompts,
}

#[derive(Clone, Debug)]
pub struct Folder {
    pub path: PathBuf,
    pub kind: Kind,
}

struct Watch {
    directory: HANDLE,
    event: HANDLE,
    overlapped: Box<OVERLAPPED>,
    buffer: Vec<u32>,
    /// Whether folders inside count too; a database's folder holds unrelated ones.
    subfolders: bool,
}

impl Watch {
    fn open(folder: &Folder) -> Option<Watch> {
        let name = wide(folder.path.as_os_str());
        // SAFETY: `name` is NUL-terminated; the handles are owned by the returned Watch and closed in Drop.
        unsafe {
            let directory = CreateFileW(
                name.as_ptr(),
                FILE_LIST_DIRECTORY,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                std::ptr::null(),
                OPEN_EXISTING,
                FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OVERLAPPED,
                std::ptr::null_mut(),
            );
            if directory == INVALID_HANDLE_VALUE {
                return None;
            }
            let event = CreateEventW(std::ptr::null(), 1, 0, std::ptr::null());
            if event.is_null() {
                CloseHandle(directory);
                return None;
            }
            let mut watch = Watch {
                directory,
                event,
                overlapped: Box::new(OVERLAPPED::default()),
                buffer: vec![0; BUFFER_WORDS],
                subfolders: !matches!(folder.kind, Kind::Databases(_) | Kind::Prompts),
            };
            watch.overlapped.hEvent = event;
            watch.arm().then_some(watch)
        }
    }

    fn arm(&mut self) -> bool {
        // SAFETY: the buffer and OVERLAPPED are heap-pinned for the life of the Watch; Drop cancels the I/O first.
        unsafe {
            ReadDirectoryChangesW(
                self.directory,
                self.buffer.as_mut_ptr().cast(),
                (self.buffer.len() * 4) as u32,
                i32::from(self.subfolders),
                FILE_NOTIFY_CHANGE_FILE_NAME
                    | FILE_NOTIFY_CHANGE_SIZE
                    | FILE_NOTIFY_CHANGE_LAST_WRITE,
                std::ptr::null_mut(),
                &mut *self.overlapped,
                None,
            ) != 0
        }
    }

    /// The changed `.jsonl` names (relative to the root), or `None` when the record buffer overflowed.
    fn changed_names(&self) -> Option<Result<Vec<PathBuf>, ()>> {
        let mut bytes = 0;
        // SAFETY: the I/O has completed (its event is signalled), so the result is ready.
        if unsafe { GetOverlappedResult(self.directory, &*self.overlapped, &mut bytes, 0) } == 0 {
            return Some(Err(()));
        }
        if bytes == 0 {
            return None;
        }
        let mut names = Vec::new();
        let base = self.buffer.as_ptr().cast::<u8>();
        let mut offset = 0usize;
        loop {
            // SAFETY: the system wrote `bytes` bytes of DWORD-aligned FILE_NOTIFY_INFORMATION records.
            let record = unsafe { &*base.add(offset).cast::<FILE_NOTIFY_INFORMATION>() };
            let length = record.FileNameLength as usize / 2;
            let name = unsafe { std::slice::from_raw_parts(record.FileName.as_ptr(), length) };
            let path = PathBuf::from(OsString::from_wide(name));
            if path.extension().is_some_and(|e| e == "jsonl") {
                names.push(path);
            }
            if record.NextEntryOffset == 0 {
                break;
            }
            offset += record.NextEntryOffset as usize;
        }
        Some(Ok(names))
    }
}

impl Drop for Watch {
    fn drop(&mut self) {
        // SAFETY: cancel before freeing the buffer the pending read writes into; then close what Watch owns.
        unsafe {
            CancelIo(self.directory);
            let mut ignored = 0;
            GetOverlappedResult(self.directory, &*self.overlapped, &mut ignored, 1);
            CloseHandle(self.directory);
            CloseHandle(self.event);
        }
    }
}

/// Set by the UI thread when another window comes to the front, so the watcher looks for agents started
/// with their own home folder (a new agent usually starts in a terminal that just came forward).
static NUDGE: std::sync::atomic::AtomicIsize = std::sync::atomic::AtomicIsize::new(0);

/// Wakes the watcher to look for new agent homes.
pub fn nudge() {
    let event = NUDGE.load(std::sync::atomic::Ordering::Relaxed) as HANDLE;
    if !event.is_null() {
        // SAFETY: the event lives as long as the process.
        unsafe { SetEvent(event) };
    }
}

/// Watches `folders`. Transcripts under `work` are Claude Work sessions, whose commands run in a VM the
/// process list cannot see.
pub fn spawn(window: HWND, folders: Vec<Folder>, work: Vec<PathBuf>) {
    let window = window as isize;
    std::thread::Builder::new()
        .name("transcripts".into())
        .stack_size(256 * 1024)
        .spawn(move || run(window as HWND, folders, work))
        .expect("start the transcript thread");
}

/// Background CPU and I/O priority plus EcoQoS for a worker thread.
pub(super) fn lower_priority() {
    let state = THREAD_POWER_THROTTLING_STATE {
        Version: THREAD_POWER_THROTTLING_CURRENT_VERSION,
        ControlMask: THREAD_POWER_THROTTLING_EXECUTION_SPEED,
        StateMask: THREAD_POWER_THROTTLING_EXECUTION_SPEED,
    };
    // SAFETY: plain calls on the current thread; failure (older Windows) only loses the hint.
    unsafe {
        SetThreadPriority(GetCurrentThread(), THREAD_MODE_BACKGROUND_BEGIN);
        SetThreadInformation(
            GetCurrentThread(),
            ThreadPowerThrottling,
            (&raw const state).cast(),
            size_of::<THREAD_POWER_THROTTLING_STATE>() as u32,
        );
    }
}

fn unix_now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0.0, |d| d.as_secs_f64())
}

/// Claude Code sessions as their status files describe them.
#[derive(Default)]
struct Statuses(Vec<(String, u32, bool)>);

impl Statuses {
    fn read(folders: &[Folder]) -> Statuses {
        let mut found = Vec::new();
        let mut places = Vec::new();
        for folder in folders {
            match folder.kind {
                Kind::Statuses => places.push(folder.path.clone()),
                Kind::Profiles => {
                    if let Ok(profiles) = std::fs::read_dir(&folder.path) {
                        places.extend(
                            profiles
                                .flatten()
                                .map(|p| p.path().join("home").join("sessions")),
                        );
                    }
                }
                Kind::Transcripts(_) | Kind::Databases(_) | Kind::Prompts => {}
            }
        }
        for folder in places {
            let Ok(entries) = std::fs::read_dir(&folder) else {
                continue;
            };
            for entry in entries.flatten() {
                let path = entry.path();
                let small = entry
                    .metadata()
                    .is_ok_and(|m| m.is_file() && m.len() < 64 * 1024);
                if small
                    && path.extension().is_some_and(|e| e == "json")
                    && let Ok(bytes) = std::fs::read(&path)
                    && let Some(status) = activity::parse_status(&bytes)
                {
                    found.push(status);
                }
            }
        }
        Statuses(found)
    }

    /// Live sessions' process ids, and the ids of those waiting for the user. A crashed process leaves its
    /// file behind; its session must not stay muted by it.
    fn live(&self) -> (HashSet<String>, HashMap<String, u32>) {
        let mut waiting = HashSet::new();
        let mut pids = HashMap::new();
        for (id, pid, is_waiting) in &self.0 {
            if procs::alive(*pid) {
                pids.insert(id.clone(), *pid);
                if *is_waiting {
                    waiting.insert(id.clone());
                }
            }
        }
        (waiting, pids)
    }
}

/// What the background-command checks keep between evaluations.
#[derive(Default)]
struct Commands {
    probe: ServiceProbe,
    /// Exit handles of the command processes found running, so their end wakes the thread.
    exits: HashMap<u32, procs::ExitWait>,
}

/// Whether any session works, checking background commands' processes only when there are any.
fn evaluate(
    activity: &mut Activity,
    statuses: &Statuses,
    commands: &mut Commands,
    work: &[PathBuf],
    now: f64,
) -> bool {
    let (waiting, pids) = statuses.live();
    if activity.commands().next().is_none() {
        commands.exits.clear();
        return activity.is_active(now, &waiting, &mut |_, _, _| false);
    }
    let parents: HashSet<u32> = pids.values().copied().collect();
    let processes = procs::processes(&|parent, name| {
        name == "claude" || name == "codex" || parents.contains(&parent)
    });
    let mut listening: Option<HashSet<u32>> = None;
    // Who holds each Claude command's output file, read once per evaluation.
    let mut holders: HashMap<String, Option<HashSet<u32>>> = HashMap::new();
    let mut found = HashSet::new();
    let probe = &mut commands.probe;
    let mut running = |path: &Path, provider: Provider, command: &BackgroundCommand| {
        // Claude Work runs commands in a VM the process list cannot see: trust the transcript for a while.
        if work.iter().any(|w| path.starts_with(w)) {
            return now < command.end + activity::TOOL_CALL_LIMIT;
        }
        // A Claude session's own process is its commands' parent; otherwise any agent CLI process may be.
        let parent = match provider {
            Provider::Claude => pids.get(&activity::session_id(path)).copied(),
            _ => None,
        };
        let agent = match provider {
            Provider::Codex => "codex",
            _ => "claude", // only Claude and Codex have background commands
        };
        for child in activity::command_candidates(&processes, command, parent, agent) {
            // A Claude background command holds its output file open; when that cannot be listed, the start-time
            // match stands (macOS `isCommandProcess`).
            if let Some(path) = &command.output_path
                && let Some(open) = holders
                    .entry(path.clone())
                    .or_insert_with(|| procs::holders(path))
                && !open.contains(&child.pid)
            {
                continue;
            }
            let service = probe.is_service(
                child.pid,
                &processes,
                now,
                &mut procs::command_line,
                &mut |pid| {
                    listening
                        .get_or_insert_with(procs::listening)
                        .contains(&pid)
                },
                &mut procs::cpu_seconds,
            );
            if !service {
                found.insert(child.pid);
                return true;
            }
        }
        false
    };
    let active = activity.is_active(now, &waiting, &mut running);
    activity.forget_ended(&mut running);
    let alive: HashSet<u32> = processes.iter().map(|p| p.pid).collect();
    commands.probe.retain(&|pid| alive.contains(&pid));
    commands.exits.retain(|pid, _| found.contains(pid));
    for pid in found {
        if commands.exits.len() + 8 >= MAXIMUM_WAIT_OBJECTS as usize {
            break; // ponytail: past the wait limit a command's end is noticed at the next row or deadline
        }
        if let std::collections::hash_map::Entry::Vacant(slot) = commands.exits.entry(pid)
            && let Some(wait) = procs::ExitWait::open(pid)
        {
            slot.insert(wait);
        }
    }
    active
}

/// Reads the tail of a transcript written before launch, once, for commands that still run (macOS reads its
/// first walk deeper for the same reason). Its rows predate launch, so they only restore commands and open
/// turns; nothing is earned.
fn catch_up(activity: &mut Activity, path: &Path, provider: Provider, now: f64) {
    const TAIL: u64 = 2 * 1024 * 1024;
    let Ok(mut file) = std::fs::File::open(path) else {
        return;
    };
    let Ok(size) = file.metadata().map(|m| m.len()) else {
        return;
    };
    let start = size.saturating_sub(TAIL);
    let mut tail = Vec::new();
    use std::io::{Read, Seek, SeekFrom};
    if file.seek(SeekFrom::Start(start)).is_err() || file.take(TAIL).read_to_end(&mut tail).is_err()
    {
        return;
    }
    let mut lines = tail.split(|&b| b == b'\n');
    if start > 0 {
        lines.next(); // starts mid-line
    }
    for line in lines {
        activity.record(path, provider, line, now);
    }
    activity.settle(path, now);
}

/// Transcripts under `root` whose name is in `names` or that changed since `since` (Unix seconds).
fn transcripts(root: &Path, names: &HashSet<String>, since: f64) -> Vec<PathBuf> {
    let mut found = Vec::new();
    let mut stack = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let Ok(entries) = std::fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            match entry.file_type() {
                Ok(t) if t.is_dir() => stack.push(path),
                Ok(_) if path.extension().is_some_and(|e| e == "jsonl") => {
                    let recent = entry
                        .metadata()
                        .and_then(|m| m.modified())
                        .ok()
                        .and_then(|m| m.duration_since(UNIX_EPOCH).ok())
                        .is_some_and(|m| m.as_secs_f64() >= since);
                    if recent || names.contains(&activity::session_id(&path)) {
                        found.push(path);
                    }
                }
                _ => {}
            }
        }
    }
    found
}

/// Agent homes found from running agents' environments (`AgentHomeDiscovery`), remembered across launches so
/// a short run is still found; a folder that no longer exists is dropped. Paths only.
struct Homes {
    known: Vec<(Provider, PathBuf)>,
    file: Option<PathBuf>,
    next: Instant,
}

/// The tools whose homes were found on running agents before.
pub fn known_homes() -> Vec<Provider> {
    Homes::load().known.into_iter().map(|h| h.0).collect()
}

impl Homes {
    const INTERVAL: Duration = Duration::from_secs(3);

    fn load() -> Homes {
        let file = std::env::var_os("APPDATA")
            .map(|d| PathBuf::from(d).join("PokeAIlday").join("agent-homes.json"));
        let saved: HashMap<String, Vec<PathBuf>> = file
            .as_ref()
            .and_then(|f| std::fs::read(f).ok())
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
        let mut known = Vec::new();
        for (key, provider) in [
            ("claude", Provider::Claude),
            ("codex", Provider::Codex),
            ("copilot", Provider::Copilot),
        ] {
            for path in saved.get(key).into_iter().flatten() {
                if path.is_dir() {
                    known.push((provider, path.clone()));
                }
            }
        }
        Homes {
            known,
            file,
            next: Instant::now(),
        }
    }

    /// Homes not seen before, at most every 3 s.
    fn discover(&mut self) -> Vec<(Provider, PathBuf)> {
        if Instant::now() < self.next {
            return Vec::new();
        }
        self.next = Instant::now() + Self::INTERVAL;
        let fresh: Vec<_> = procs::agent_homes()
            .into_iter()
            .filter(|h| !self.known.contains(h))
            .collect();
        if !fresh.is_empty() {
            self.known.extend(fresh.iter().cloned());
            self.save();
        }
        fresh
    }

    fn save(&self) {
        let Some(file) = &self.file else {
            return;
        };
        let list = |p: Provider| -> Vec<&PathBuf> {
            self.known
                .iter()
                .filter(|(k, _)| *k == p)
                .map(|(_, f)| f)
                .collect()
        };
        let json = serde_json::json!({"claude": list(Provider::Claude), "codex": list(Provider::Codex), "copilot": list(Provider::Copilot)});
        if let Some(dir) = file.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        let _ = std::fs::write(file, json.to_string());
    }
}

/// The folders a home adds: Codex `sessions`; Copilot `session-state`; Claude `projects` and its status files
/// in `sessions`.
fn home_folders(provider: Provider, home: &Path) -> Vec<Folder> {
    match provider {
        Provider::Codex => vec![
            Folder {
                path: home.join("sessions"),
                kind: Kind::Transcripts(Provider::Codex),
            },
            Folder {
                path: home.to_path_buf(),
                kind: Kind::Prompts,
            },
        ],
        Provider::Claude => vec![
            Folder {
                path: home.join("projects"),
                kind: Kind::Transcripts(Provider::Claude),
            },
            Folder {
                path: home.join("sessions"),
                kind: Kind::Statuses,
            },
        ],
        Provider::Copilot => vec![Folder {
            path: home.join("session-state"),
            kind: Kind::Transcripts(Provider::Copilot),
        }],
        Provider::Gemini | Provider::Antigravity => Vec::new(),
    }
}

/// The rollout the last prompt in a Codex home went to; a resumed one can be much older than this launch.
fn prompted_rollout(home: &Path, tracker: &UsageTracker) -> Option<PathBuf> {
    use std::io::{Read, Seek, SeekFrom};
    const TAIL: u64 = 64 * 1024;
    let mut file = std::fs::File::open(home.join("history.jsonl")).ok()?;
    let start = file.metadata().ok()?.len().saturating_sub(TAIL);
    file.seek(SeekFrom::Start(start)).ok()?;
    let mut tail = Vec::new();
    file.take(TAIL).read_to_end(&mut tail).ok()?;
    let session = activity::prompted_session(&tail)?;
    tracker.transcript_of(&session).map(Path::to_path_buf)
}

/// Reads what was appended to one transcript; whether anything was.
fn read_transcript(
    tracker: &mut UsageTracker,
    activity: &mut Activity,
    path: &Path,
    provider: Provider,
) -> bool {
    let now = unix_now();
    let result = tracker.read_file_with(path, provider, &mut |line| {
        activity.record(path, provider, line, now);
    });
    if result
        .as_ref()
        .is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound)
    {
        activity.forget(path);
    } else {
        activity.settle(path, now);
    }
    result.is_ok_and(|r| r.rows > 0)
}

/// Reads what was appended under a transcript folder (all of it after an overflowed change list).
fn read_folder(
    tracker: &mut UsageTracker,
    activity: &mut Activity,
    root: &Path,
    provider: Provider,
) {
    let now = unix_now();
    let mut read: Vec<PathBuf> = Vec::new();
    tracker.scan_with(root, provider, Scan::New, &mut |path, line| {
        activity.record(path, provider, line, now);
        if read.last().is_none_or(|p| p != path) {
            read.push(path.to_path_buf());
        }
    });
    for path in read {
        activity.settle(&path, now);
    }
}

fn run(window: HWND, mut folders: Vec<Folder>, work: Vec<PathBuf>) {
    lower_priority();
    // SAFETY: an auto-reset event kept for the life of the process.
    let nudged = unsafe { CreateEventW(std::ptr::null(), 0, 0, std::ptr::null()) };
    NUDGE.store(nudged as isize, std::sync::atomic::Ordering::Relaxed);
    let mut tracker = UsageTracker::default();
    let started = unix_now();
    let mut activity = Activity::new(started);
    let mut homes = Homes::load();
    for (provider, home) in homes.known.clone() {
        for folder in home_folders(provider, &home) {
            if !folders.iter().any(|f| f.path == folder.path) {
                folders.push(folder);
            }
        }
    }
    // What is already on disk at launch is history: only its sizes are recorded. The tails of live Claude
    // sessions and of recent Codex rollouts are read once for commands still running.
    let mut statuses = Statuses::read(&folders);
    let live: HashSet<String> = statuses.live().1.into_keys().collect();
    // Codex rollouts that may still be open in Codex, and when they last grew.
    let mut rollouts: HashMap<PathBuf, Instant> = HashMap::new();
    for folder in &folders {
        if let Kind::Transcripts(provider) = folder.kind {
            tracker.scan(&folder.path, provider, Scan::Baseline);
            let since = match provider {
                Provider::Claude => started - activity::TOOL_CALL_LIMIT,
                Provider::Codex => started - 24.0 * 3600.0,
                Provider::Gemini | Provider::Antigravity | Provider::Copilot => continue, // no background commands to restore
            };
            let names = if provider == Provider::Claude {
                live.clone()
            } else {
                HashSet::new()
            };
            for path in transcripts(&folder.path, &names, since) {
                catch_up(&mut activity, &path, provider, started);
                if provider == Provider::Codex {
                    rollouts.insert(path, Instant::now());
                }
            }
        }
    }
    activity.take_tokens(); // rows from before launch earn nothing
    let mut watches: Vec<Option<Watch>> = folders.iter().map(Watch::open).collect();
    // A folder that already had its baseline is read for new rows on each retry, so a folder that exists
    // but cannot be watched still counts, every 30 s, and a watch that broke loses nothing in between.
    let mut has_baseline: Vec<bool> = folders.iter().map(|f| f.path.is_dir()).collect();
    let mut commands = Commands::default();
    // The first look marks where each database's history ends.
    let mut databases = Databases::default();
    let mut open_files_due = Some(Instant::now());
    let mut open_files_read = Instant::now();
    let mut prompt_until = Instant::now();
    let mut posted_active = false;
    let mut next_retry = Instant::now() + Duration::from_millis(u64::from(MISSING_FOLDER_RETRY_MS));
    let mut last_compact = Instant::now();
    loop {
        let now = unix_now();
        // Wake for the next moment a turn goes quiet or a listener's quiet spell ends, never on a fixed beat.
        let mut timeout = [activity.next_change(now), commands.probe.next_check(now)]
            .into_iter()
            .flatten()
            .reduce(f64::min)
            .map_or(INFINITE, |at| {
                ((at - now) * 1000.0).ceil().clamp(0.0, 3.6e6) as u32 + 50
            });
        if watches.iter().any(Option::is_none) {
            timeout = timeout.min(
                next_retry
                    .saturating_duration_since(Instant::now())
                    .as_millis() as u32,
            );
        }
        if let Some(due) = open_files_due {
            let wait = due.saturating_duration_since(Instant::now());
            timeout = timeout.min(wait.as_millis() as u32 + 1);
        }
        let live: Vec<(usize, HANDLE)> = watches
            .iter()
            .enumerate()
            .filter_map(|(i, w)| w.as_ref().map(|w| (i, w.event)))
            .take(MAXIMUM_WAIT_OBJECTS as usize - 9)
            .collect();
        let handles: Vec<HANDLE> = live
            .iter()
            .map(|(_, h)| *h)
            .chain((!nudged.is_null()).then_some(nudged))
            .chain(commands.exits.values().map(procs::ExitWait::handle))
            .take(MAXIMUM_WAIT_OBJECTS as usize)
            .collect();
        // SAFETY: every handle is an event owned by a live Watch or a process handle owned by `commands`.
        let signalled = if handles.is_empty() {
            std::thread::sleep(Duration::from_millis(u64::from(
                timeout.min(MISSING_FOLDER_RETRY_MS),
            )));
            WAIT_TIMEOUT
        } else {
            unsafe { WaitForMultipleObjects(handles.len() as u32, handles.as_ptr(), 0, timeout) }
        };
        let index = signalled.wrapping_sub(WAIT_OBJECT_0) as usize;
        if signalled == WAIT_TIMEOUT {
            if Instant::now() >= next_retry {
                next_retry =
                    Instant::now() + Duration::from_millis(u64::from(MISSING_FOLDER_RETRY_MS));
                for i in 0..folders.len() {
                    if watches[i].is_some() {
                        continue;
                    }
                    match folders[i].kind {
                        Kind::Transcripts(provider) if has_baseline[i] => {
                            read_folder(&mut tracker, &mut activity, &folders[i].path, provider);
                        }
                        Kind::Transcripts(provider) => {
                            // A folder made after launch (an agent installed later) also starts from a baseline.
                            tracker.scan(&folders[i].path, provider, Scan::Baseline);
                            has_baseline[i] = folders[i].path.is_dir();
                        }
                        Kind::Databases(_) | Kind::Prompts => {}
                        Kind::Statuses | Kind::Profiles => statuses = Statuses::read(&folders),
                    }
                    watches[i] = Watch::open(&folders[i]);
                }
                // Also catches a write that was never announced.
                open_files_due = Some(Instant::now());
            }
        } else if index == live.len() && !nudged.is_null() {
            // Whoever sends a prompt often turns to another window while the agent works.
            let due = (open_files_read + DATABASE_INTERVAL).max(Instant::now());
            open_files_due = Some(open_files_due.map_or(due, |d| d.min(due)));
        } else if let Some(&(i, _)) = live.get(index) {
            let changes = watches[i].as_ref().and_then(Watch::changed_names);
            let names = match changes {
                Some(Err(())) => {
                    watches[i] = None; // the folder went away; it is reopened by the retry timer
                    None
                }
                Some(Ok(names)) => Some(Some(names)),
                None => Some(None),
            };
            if watches[i].as_mut().is_some_and(|w| !w.arm()) {
                watches[i] = None;
            }
            // Other files in a prompt folder change all the time; only its `.jsonl` files count.
            let prompted = folders[i].kind == Kind::Prompts
                && names
                    .as_ref()
                    .is_some_and(|n| n.as_ref().is_none_or(|n| !n.is_empty()));
            if prompted {
                prompt_until = Instant::now() + PROMPT_WINDOW;
                if let Some(path) = prompted_rollout(&folders[i].path, &tracker) {
                    rollouts.insert(path, Instant::now());
                }
            }
            if prompted || matches!(folders[i].kind, Kind::Databases(_)) {
                let due = (open_files_read + DATABASE_INTERVAL).max(Instant::now() + COALESCE);
                open_files_due = Some(open_files_due.map_or(due, |d| d.min(due)));
            } else if folders[i].kind != Kind::Prompts
                && let Some(names) = names
            {
                std::thread::sleep(COALESCE);
                match (&folders[i].kind, names) {
                    (Kind::Databases(_) | Kind::Prompts, _) => {}
                    (Kind::Statuses | Kind::Profiles, _) => statuses = Statuses::read(&folders),
                    // The change list overflowed: read the whole folder, which still only reads appended bytes.
                    (Kind::Transcripts(provider), None) => {
                        read_folder(&mut tracker, &mut activity, &folders[i].path, *provider);
                    }
                    (Kind::Transcripts(provider), Some(names)) => {
                        let provider = *provider;
                        for name in names.into_iter().collect::<HashSet<_>>() {
                            let path = folders[i].path.join(name);
                            read_transcript(&mut tracker, &mut activity, &path, provider);
                            if provider == Provider::Codex {
                                rollouts.insert(path, Instant::now());
                            }
                        }
                    }
                }
            }
        }
        // Agents started with their own home folder: watch it from now on.
        for (provider, home) in homes.discover() {
            for folder in home_folders(provider, &home) {
                if folders.iter().any(|f| f.path == folder.path) {
                    continue;
                }
                if let Kind::Transcripts(provider) = folder.kind {
                    tracker.scan(&folder.path, provider, Scan::Baseline);
                }
                has_baseline.push(folder.path.is_dir());
                watches.push(Watch::open(&folder));
                folders.push(folder);
            }
            statuses = Statuses::read(&folders);
        }
        let now = unix_now();
        if open_files_due.is_some_and(|due| Instant::now() >= due) {
            for folder in &folders {
                if let Kind::Databases(store) = folder.kind {
                    databases.read(&folder.path, store, &mut activity, now);
                }
            }
            for (path, grew) in &mut rollouts {
                if read_transcript(&mut tracker, &mut activity, path, Provider::Codex) {
                    *grew = Instant::now();
                }
            }
            open_files_read = Instant::now();
            open_files_due = None;
        }
        if open_files_due.is_none()
            && (databases.is_watching(&activity, now)
                || activity.has_open_codex_turn(now)
                || Instant::now() < prompt_until)
        {
            open_files_due = Some(open_files_read + OPEN_FILE_INTERVAL);
        }
        // A command's process ended (or any other wake): judge again.
        let active = evaluate(&mut activity, &statuses, &mut commands, &work, now);
        let tokens = activity.take_tokens();
        if tokens > 0 || active != posted_active {
            // SAFETY: posting to a window owned by the UI thread; failure means it is gone and we stop.
            if unsafe { PostMessageW(window, WM_APP_USAGE, tokens as usize, isize::from(active)) }
                == 0
            {
                return;
            }
            posted_active = active;
        }
        if last_compact.elapsed() >= Duration::from_secs(60) {
            tracker.compact(COMPACT_AFTER);
            activity.prune(now);
            rollouts.retain(|_, grew| grew.elapsed() < ROLLOUT_KEPT);
            last_compact = Instant::now();
        }
    }
}
