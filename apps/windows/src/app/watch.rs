//! The one worker thread: waits on `ReadDirectoryChangesW` for the transcript folders, reads only the
//! files that changed, and posts the new tokens to the pet window. It never polls a folder that exists.

use super::{WM_APP_USAGE, wide};
use pokeailday::usage::{Provider, Scan, UsageTracker};
use std::collections::HashSet;
use std::ffi::OsString;
use std::os::windows::ffi::OsStringExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};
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
use windows_sys::Win32::System::Threading::{
    CreateEventW, GetCurrentThread, INFINITE, SetThreadInformation, SetThreadPriority,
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
const BUFFER_WORDS: usize = 16 * 1024; // 64 KiB of change records, DWORD-aligned

pub struct Root {
    pub path: PathBuf,
    pub provider: Provider,
}

struct Watch {
    directory: HANDLE,
    event: HANDLE,
    overlapped: Box<OVERLAPPED>,
    buffer: Vec<u32>,
}

impl Watch {
    fn open(path: &Path) -> Option<Watch> {
        let name = wide(path.as_os_str());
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
                1,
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

pub fn spawn(window: HWND, roots: Vec<Root>) {
    let window = window as isize;
    std::thread::Builder::new()
        .name("transcripts".into())
        .stack_size(256 * 1024)
        .spawn(move || run(window as HWND, roots))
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

fn run(window: HWND, roots: Vec<Root>) {
    lower_priority();
    let mut tracker = UsageTracker::default();
    // What is already on disk at launch is history: only its sizes are recorded, nothing is parsed.
    for root in &roots {
        tracker.scan(&root.path, root.provider, Scan::Baseline);
    }
    let mut watches: Vec<Option<Watch>> = roots.iter().map(|r| Watch::open(&r.path)).collect();
    // A folder that already had its baseline is read for new rows on each retry, so a folder that exists
    // but cannot be watched still counts, every 30 s, and a watch that broke loses nothing in between.
    let mut has_baseline: Vec<bool> = roots.iter().map(|r| r.path.is_dir()).collect();
    let post = |read: pokeailday::usage::ReadResult| {
        // SAFETY: posting to a window owned by the UI thread; failure means it is gone and we stop.
        read.rows == 0
            || unsafe {
                PostMessageW(
                    window,
                    WM_APP_USAGE,
                    read.tokens as usize,
                    read.rows as isize,
                )
            } != 0
    };
    let mut last_compact = Instant::now();
    loop {
        let missing = watches.iter().any(Option::is_none);
        let live: Vec<(usize, HANDLE)> = watches
            .iter()
            .enumerate()
            .filter_map(|(i, w)| w.as_ref().map(|w| (i, w.event)))
            .collect();
        let handles: Vec<HANDLE> = live.iter().map(|(_, h)| *h).collect();
        let timeout = if missing {
            MISSING_FOLDER_RETRY_MS
        } else {
            INFINITE
        };
        // SAFETY: every handle is an event owned by a live Watch.
        let signalled = if handles.is_empty() {
            std::thread::sleep(Duration::from_millis(u64::from(MISSING_FOLDER_RETRY_MS)));
            WAIT_TIMEOUT
        } else {
            unsafe { WaitForMultipleObjects(handles.len() as u32, handles.as_ptr(), 0, timeout) }
        };
        if signalled == WAIT_TIMEOUT {
            for (i, root) in roots.iter().enumerate() {
                if watches[i].is_none() {
                    if has_baseline[i] {
                        if !post(tracker.scan(&root.path, root.provider, Scan::New)) {
                            return;
                        }
                    } else {
                        // A folder made after launch (an agent installed later) also starts from a baseline.
                        tracker.scan(&root.path, root.provider, Scan::Baseline);
                        has_baseline[i] = root.path.is_dir();
                    }
                    watches[i] = Watch::open(&root.path);
                }
            }
            continue;
        }
        let Some(&(index, _)) = live.get(signalled.wrapping_sub(WAIT_OBJECT_0) as usize) else {
            continue;
        };
        let root = &roots[index];
        let changes = watches[index].as_ref().and_then(Watch::changed_names);
        let names = match changes {
            Some(Err(())) => {
                watches[index] = None; // the folder went away; it is reopened by the retry timer
                continue;
            }
            Some(Ok(names)) => Some(names),
            None => None,
        };
        if !watches[index].as_mut().is_some_and(Watch::arm) {
            watches[index] = None;
        }
        std::thread::sleep(COALESCE);
        let read = match names {
            Some(names) => {
                let mut total = pokeailday::usage::ReadResult::default();
                for name in names.into_iter().collect::<HashSet<_>>() {
                    if let Ok(read) = tracker.read_file(&root.path.join(name), root.provider) {
                        total.tokens += read.tokens;
                        total.rows += read.rows;
                    }
                }
                total
            }
            // The change list overflowed: read the whole folder, which still only reads appended bytes.
            None => tracker.scan(&root.path, root.provider, Scan::New),
        };
        if !post(read) {
            return;
        }
        if last_compact.elapsed() >= Duration::from_secs(60) {
            tracker.compact(COMPACT_AFTER);
            last_compact = Instant::now();
        }
    }
}
