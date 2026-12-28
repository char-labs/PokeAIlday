//! The process facts the activity reader needs, as macOS `AgentChildProcesses` and `ServiceProcessProbe` read
//! them: each process's parent, executable name and start time (Toolhelp32, `GetProcessTimes`), TCP listeners
//! (`GetExtendedTcpTable`), CPU time and the command line of a command's own process. Nothing else about a
//! process is read, and nothing leaves the machine. Called only on the transcript thread.

use pokeailday::activity::ChildProcess;
use std::collections::{HashMap, HashSet};
use windows_sys::Win32::Foundation::{
    CloseHandle, FILETIME, HANDLE, INVALID_HANDLE_VALUE, STILL_ACTIVE,
};
use windows_sys::Win32::NetworkManagement::IpHelper::{
    GetExtendedTcpTable, MIB_TCP6ROW_OWNER_PID, MIB_TCPROW_OWNER_PID, TCP_TABLE_OWNER_PID_LISTENER,
};
use windows_sys::Win32::Networking::WinSock::{AF_INET, AF_INET6};
use windows_sys::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW, TH32CS_SNAPPROCESS,
};
use windows_sys::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress};
use windows_sys::Win32::System::Threading::{
    GetExitCodeProcess, GetProcessTimes, OpenProcess, PROCESS_NAME_WIN32,
    PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_SYNCHRONIZE, QueryFullProcessImageNameW,
};

/// 100 ns ticks between 1601 and 1970.
const UNIX_EPOCH_TICKS: u64 = 116_444_736_000_000_000;

/// An open process handle, closed on drop.
struct Process(HANDLE);

impl Process {
    fn open(pid: u32, access: u32) -> Option<Process> {
        // SAFETY: a plain call; a null handle (no access, gone) is turned into None.
        let handle = unsafe { OpenProcess(access, 0, pid) };
        (!handle.is_null()).then_some(Process(handle))
    }

    /// Creation time (Unix seconds) and user plus kernel CPU seconds.
    fn times(&self) -> Option<(f64, f64)> {
        let zero = FILETIME {
            dwLowDateTime: 0,
            dwHighDateTime: 0,
        };
        let (mut created, mut exited, mut kernel, mut user) = (zero, zero, zero, zero);
        // SAFETY: four FILETIMEs owned by this frame.
        let ok =
            unsafe { GetProcessTimes(self.0, &mut created, &mut exited, &mut kernel, &mut user) };
        let ticks = |t: FILETIME| (u64::from(t.dwHighDateTime) << 32) | u64::from(t.dwLowDateTime);
        (ok != 0).then(|| {
            let started = ticks(created).saturating_sub(UNIX_EPOCH_TICKS) as f64 / 1e7;
            (started, (ticks(kernel) + ticks(user)) as f64 / 1e7)
        })
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        // SAFETY: the handle was opened by `Process::open` and is closed once.
        unsafe { CloseHandle(self.0) };
    }
}

fn exe_name(entry: &PROCESSENTRY32W) -> String {
    let end = entry
        .szExeFile
        .iter()
        .position(|&c| c == 0)
        .unwrap_or(entry.szExeFile.len());
    let name = String::from_utf16_lossy(&entry.szExeFile[..end]).to_lowercase();
    name.strip_suffix(".exe").map(str::to_owned).unwrap_or(name)
}

/// Every live process whose parent is also live, with that parent's executable name. Start times are read only
/// for children of a parent `wanted` names (the agent CLIs); the others never match a command and stay NaN.
pub fn processes(wanted: &dyn Fn(u32, &str) -> bool) -> Vec<ChildProcess> {
    // SAFETY: the snapshot handle is closed below; entries are plain structs sized by dwSize.
    let snapshot = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) };
    if snapshot == INVALID_HANDLE_VALUE {
        return Vec::new();
    }
    let mut entries = Vec::new();
    let mut entry = PROCESSENTRY32W {
        dwSize: size_of::<PROCESSENTRY32W>() as u32,
        ..Default::default()
    };
    // SAFETY: as above.
    let mut more = unsafe { Process32FirstW(snapshot, &mut entry) } != 0;
    while more {
        entries.push((
            entry.th32ProcessID,
            entry.th32ParentProcessID,
            exe_name(&entry),
        ));
        more = unsafe { Process32NextW(snapshot, &mut entry) } != 0;
    }
    // SAFETY: closing the snapshot taken above.
    unsafe { CloseHandle(snapshot) };
    let names: HashMap<u32, &str> = entries
        .iter()
        .map(|(pid, _, n)| (*pid, n.as_str()))
        .collect();
    entries
        .iter()
        .filter(|(pid, parent, _)| *pid != 0 && pid != parent)
        .filter_map(|(pid, parent, _)| {
            let parent_name = *names.get(parent)?;
            let started_at = if wanted(*parent, parent_name) {
                Process::open(*pid, PROCESS_QUERY_LIMITED_INFORMATION)
                    .and_then(|p| p.times())
                    .map_or(f64::NAN, |(started, _)| started)
            } else {
                f64::NAN
            };
            Some(ChildProcess {
                pid: *pid,
                parent_pid: *parent,
                parent_name: parent_name.to_owned(),
                started_at,
            })
        })
        .collect()
}

/// Whether the process still runs (a status file left by a crashed session must not keep it muted).
pub fn alive(pid: u32) -> bool {
    let Some(process) = Process::open(pid, PROCESS_QUERY_LIMITED_INFORMATION) else {
        return false;
    };
    let mut code = 0;
    // SAFETY: a handle owned by `process`.
    unsafe { GetExitCodeProcess(process.0, &mut code) != 0 && code == STILL_ACTIVE as u32 }
}

/// User and kernel CPU seconds the process has used.
pub fn cpu_seconds(pid: u32) -> f64 {
    Process::open(pid, PROCESS_QUERY_LIMITED_INFORMATION)
        .and_then(|p| p.times())
        .map_or(0.0, |(_, cpu)| cpu)
}

/// Processes with a TCP socket waiting for connections, IPv4 and IPv6.
pub fn listening() -> HashSet<u32> {
    let mut pids = HashSet::new();
    for family in [AF_INET, AF_INET6] {
        let mut size = 0u32;
        // SAFETY: the first call only reports the size; the second fills a buffer of that size.
        unsafe {
            GetExtendedTcpTable(
                std::ptr::null_mut(),
                &mut size,
                0,
                u32::from(family),
                TCP_TABLE_OWNER_PID_LISTENER,
                0,
            )
        };
        // Room for listeners opened between the two calls; u32 words keep the table aligned.
        let mut buffer = vec![0u32; (size as usize + 4096) / 4 + 1];
        size = (buffer.len() * 4) as u32;
        let status = unsafe {
            GetExtendedTcpTable(
                buffer.as_mut_ptr().cast(),
                &mut size,
                0,
                u32::from(family),
                TCP_TABLE_OWNER_PID_LISTENER,
                0,
            )
        };
        if status != 0 || buffer.is_empty() {
            continue;
        }
        let count = buffer[0] as usize;
        let rows = buffer[1..].as_ptr();
        // SAFETY: the table is `dwNumEntries` then that many rows, all within the filled buffer.
        unsafe {
            if family == AF_INET {
                let rows = std::slice::from_raw_parts(rows.cast::<MIB_TCPROW_OWNER_PID>(), count);
                pids.extend(rows.iter().map(|r| r.dwOwningPid));
            } else {
                let rows = std::slice::from_raw_parts(rows.cast::<MIB_TCP6ROW_OWNER_PID>(), count);
                pids.extend(rows.iter().map(|r| r.dwOwningPid));
            }
        }
    }
    pids
}

type NtQueryInformationProcess =
    unsafe extern "system" fn(HANDLE, u32, *mut core::ffi::c_void, u32, *mut u32) -> i32;

/// The command line, as Task Manager shows it; `None` when it cannot be read. `ProcessCommandLineInformation`
/// (Windows 8.1 and later) is looked up at run time like every newer API.
pub fn command_line(pid: u32) -> Option<String> {
    const PROCESS_COMMAND_LINE_INFORMATION: u32 = 60;
    let ntdll: Vec<u16> = "ntdll.dll\0".encode_utf16().collect();
    // SAFETY: ntdll is always loaded; the looked-up function has the documented signature.
    let query: NtQueryInformationProcess = unsafe {
        let module = GetModuleHandleW(ntdll.as_ptr());
        if module.is_null() {
            return None;
        }
        std::mem::transmute(GetProcAddress(
            module,
            c"NtQueryInformationProcess".as_ptr().cast(),
        )?)
    };
    let process = Process::open(pid, PROCESS_QUERY_LIMITED_INFORMATION)?;
    let mut buffer = vec![0usize; 512];
    for _ in 0..2 {
        let mut needed = 0u32;
        let bytes = (buffer.len() * size_of::<usize>()) as u32;
        // SAFETY: the buffer is writable for `bytes`; on success it starts with a UNICODE_STRING whose
        // characters lie inside the same buffer.
        let status = unsafe {
            query(
                process.0,
                PROCESS_COMMAND_LINE_INFORMATION,
                buffer.as_mut_ptr().cast(),
                bytes,
                &mut needed,
            )
        };
        if status >= 0 {
            let length = (buffer[0] & 0xFFFF) as usize / 2;
            let start = buffer[1] as *const u16;
            let base = buffer.as_ptr() as usize;
            let end = base + buffer.len() * size_of::<usize>();
            if start.is_null() || (start as usize) < base || start as usize + length * 2 > end {
                return None;
            }
            let text = unsafe { std::slice::from_raw_parts(start, length) };
            return Some(String::from_utf16_lossy(text));
        }
        if needed == 0 || needed > 1 << 20 {
            return None;
        }
        buffer = vec![0usize; needed as usize / size_of::<usize>() + 1];
    }
    None
}

/// A handle that is signalled when the process exits, for the watcher to wait on instead of polling.
pub struct ExitWait(Process);

impl ExitWait {
    pub fn open(pid: u32) -> Option<ExitWait> {
        Process::open(pid, PROCESS_SYNCHRONIZE).map(ExitWait)
    }

    pub fn handle(&self) -> HANDLE {
        self.0.0
    }
}

/// The executable name of a process (lowercase, without `.exe`), as the foreground hook needs it.
pub fn image_name(pid: u32) -> Option<String> {
    let process = Process::open(pid, PROCESS_QUERY_LIMITED_INFORMATION)?;
    let mut path = [0u16; 1024];
    let mut length = path.len() as u32;
    // SAFETY: the buffer and its length are owned by this frame.
    let ok = unsafe {
        QueryFullProcessImageNameW(
            process.0,
            PROCESS_NAME_WIN32,
            path.as_mut_ptr(),
            &mut length,
        )
    };
    if ok == 0 {
        return None;
    }
    let path = String::from_utf16_lossy(&path[..length as usize]).to_lowercase();
    let name = path.rsplit('\\').next()?;
    Some(name.strip_suffix(".exe").unwrap_or(name).to_owned())
}

/// The processes holding `path` open (Restart Manager, as macOS lists a process's open files); `None` when
/// they cannot be listed.
pub fn holders(path: &str) -> Option<HashSet<u32>> {
    use windows_sys::Win32::Foundation::ERROR_MORE_DATA;
    use windows_sys::Win32::System::RestartManager::{
        CCH_RM_SESSION_KEY, RM_PROCESS_INFO, RmEndSession, RmGetList, RmRegisterResources,
        RmStartSession,
    };
    if !std::path::Path::new(path).is_file() {
        return None;
    }
    let mut session = 0u32;
    let mut key = [0u16; CCH_RM_SESSION_KEY as usize + 1];
    let file: Vec<u16> = path.encode_utf16().chain([0]).collect();
    // SAFETY: the session is ended below; every buffer is owned by this frame and sized as passed.
    unsafe {
        if RmStartSession(&mut session, 0, key.as_mut_ptr()) != 0 {
            return None;
        }
        let names = [file.as_ptr()];
        let mut found = None;
        if RmRegisterResources(
            session,
            1,
            names.as_ptr(),
            0,
            std::ptr::null(),
            0,
            std::ptr::null(),
        ) == 0
        {
            let mut infos = vec![RM_PROCESS_INFO::default(); 8];
            for _ in 0..3 {
                let (mut needed, mut count, mut reasons) = (0u32, infos.len() as u32, 0u32);
                let status = RmGetList(
                    session,
                    &mut needed,
                    &mut count,
                    infos.as_mut_ptr(),
                    &mut reasons,
                );
                if status == 0 {
                    found = Some(
                        infos[..count as usize]
                            .iter()
                            .map(|i| i.Process.dwProcessId)
                            .collect(),
                    );
                    break;
                }
                if status != ERROR_MORE_DATA || needed > 4096 {
                    break;
                }
                infos = vec![RM_PROCESS_INFO::default(); needed as usize + 4];
            }
        }
        RmEndSession(session);
        found
    }
}

/// Copies `T` out of another process's memory.
fn read_remote<T: Copy + Default>(process: &Process, address: usize) -> Option<T> {
    use windows_sys::Win32::System::Diagnostics::Debug::ReadProcessMemory;
    let mut value = T::default();
    let mut read = 0usize;
    // SAFETY: writes at most size_of::<T>() bytes into `value`.
    let ok = unsafe {
        ReadProcessMemory(
            process.0,
            address as *const core::ffi::c_void,
            (&raw mut value).cast(),
            size_of::<T>(),
            &mut read,
        )
    };
    (ok != 0 && read == size_of::<T>()).then_some(value)
}

/// The values of `CLAUDE_CONFIG_DIR`, `CODEX_HOME` and `COPILOT_HOME` in another process's environment block (PEB →
/// `RTL_USER_PROCESS_PARAMETERS.Environment`, 64-bit layout). Other variables are not kept.
fn home_variables(pid: u32) -> Option<[Option<String>; 3]> {
    use windows_sys::Win32::System::Diagnostics::Debug::ReadProcessMemory;
    use windows_sys::Win32::System::Threading::PROCESS_VM_READ;
    const PROCESS_BASIC_INFORMATION: u32 = 0;
    const PEB_PROCESS_PARAMETERS: usize = 0x20;
    const PARAMETERS_ENVIRONMENT: usize = 0x80;
    const PARAMETERS_ENVIRONMENT_SIZE: usize = 0x3F0;
    let ntdll: Vec<u16> = "ntdll.dll\0".encode_utf16().collect();
    // SAFETY: ntdll is always loaded; the looked-up function has the documented signature.
    let query: NtQueryInformationProcess = unsafe {
        let module = GetModuleHandleW(ntdll.as_ptr());
        if module.is_null() {
            return None;
        }
        std::mem::transmute(GetProcAddress(
            module,
            c"NtQueryInformationProcess".as_ptr().cast(),
        )?)
    };
    let process = Process::open(pid, PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ)?;
    // ExitStatus, PebBaseAddress, AffinityMask, BasePriority, UniqueProcessId, InheritedFrom…
    let mut basic = [0usize; 6];
    let mut length = 0u32;
    // SAFETY: the buffer is the size passed.
    let status = unsafe {
        query(
            process.0,
            PROCESS_BASIC_INFORMATION,
            basic.as_mut_ptr().cast(),
            size_of_val(&basic) as u32,
            &mut length,
        )
    };
    if status < 0 || basic[1] == 0 {
        return None;
    }
    let parameters: usize = read_remote(&process, basic[1] + PEB_PROCESS_PARAMETERS)?;
    let environment: usize = read_remote(&process, parameters + PARAMETERS_ENVIRONMENT)?;
    let size: usize = read_remote(&process, parameters + PARAMETERS_ENVIRONMENT_SIZE)?;
    if environment == 0 || size == 0 || size > 1 << 20 {
        return None;
    }
    let mut block = vec![0u16; size / 2];
    let mut read = 0usize;
    // SAFETY: reads `size` bytes into a buffer of that size.
    let ok = unsafe {
        ReadProcessMemory(
            process.0,
            environment as *const core::ffi::c_void,
            block.as_mut_ptr().cast(),
            block.len() * 2,
            &mut read,
        )
    };
    if ok == 0 {
        return None;
    }
    let mut homes = [None, None, None];
    for entry in block[..read / 2].split(|&c| c == 0) {
        let entry = String::from_utf16_lossy(entry);
        let Some((name, value)) = entry.split_once('=') else {
            continue;
        };
        // An empty or relative value names no folder this app can find.
        let absolute = value.len() > 2 && (value.as_bytes()[1] == b':' || value.starts_with(r"\\"));
        let variable = ["CLAUDE_CONFIG_DIR", "CODEX_HOME", "COPILOT_HOME"]
            .iter()
            .position(|v| name.eq_ignore_ascii_case(v));
        if let Some(variable) = variable.filter(|_| absolute) {
            homes[variable] = Some(value.to_owned());
        }
    }
    Some(homes)
}

/// The home folders of running `claude`, `codex` and `copilot` processes (macOS `AgentHomes.running`). A `node` process
/// counts only when it runs the npm-installed CLI.
pub fn agent_homes() -> Vec<(pokeailday::usage::Provider, std::path::PathBuf)> {
    use pokeailday::usage::Provider;
    let mut homes = Vec::new();
    // SAFETY: the snapshot handle is closed below.
    let snapshot = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) };
    if snapshot == INVALID_HANDLE_VALUE {
        return homes;
    }
    let mut candidates = Vec::new();
    let mut entry = PROCESSENTRY32W {
        dwSize: size_of::<PROCESSENTRY32W>() as u32,
        ..Default::default()
    };
    let mut more = unsafe { Process32FirstW(snapshot, &mut entry) } != 0;
    while more {
        let name = exe_name(&entry);
        if matches!(name.as_str(), "claude" | "codex" | "copilot" | "node") {
            candidates.push((entry.th32ProcessID, name));
        }
        more = unsafe { Process32NextW(snapshot, &mut entry) } != 0;
    }
    unsafe { CloseHandle(snapshot) };
    for (pid, name) in candidates {
        let mut provider = match name.as_str() {
            "claude" => Some(Provider::Claude),
            "codex" => Some(Provider::Codex),
            "copilot" => Some(Provider::Copilot),
            _ => None,
        };
        if name == "node" {
            let Some(line) = command_line(pid) else {
                continue;
            };
            let line = line.replace('\\', "/").to_lowercase();
            provider = [
                ("@anthropic-ai/claude-code/", Provider::Claude),
                ("@openai/codex/", Provider::Codex),
                ("@github/copilot/", Provider::Copilot),
            ]
            .into_iter()
            .find(|(package, _)| line.contains(package))
            .map(|(_, provider)| provider);
        }
        let Some(provider) = provider else {
            continue;
        };
        let Some([claude, codex, copilot]) = home_variables(pid) else {
            continue;
        };
        let home = match provider {
            Provider::Claude => claude,
            Provider::Codex => codex,
            _ => copilot,
        };
        if let Some(home) = home {
            homes.push((provider, home.into()));
        }
    }
    homes.sort();
    homes.dedup();
    homes
}
