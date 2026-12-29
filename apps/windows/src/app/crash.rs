//! Query only Application Error 1000 for this executable, once on the analytics worker.
//! Never render a whole record or infer a crash from an unclean shutdown.
use super::wide;
use pokeailday::analytics::{Event, ProcessStamp, new_uuid};
use windows_sys::Win32::Foundation::FILETIME;
use windows_sys::Win32::System::EventLog::*;
use windows_sys::Win32::System::Threading::{GetCurrentProcess, GetProcessTimes};

pub(super) fn current() -> Option<ProcessStamp> {
    let [mut start, mut end, mut kernel, mut user] = [FILETIME::default(); 4];
    // SAFETY: the current process pseudo-handle needs no close. Outputs are distinct.
    if unsafe {
        GetProcessTimes(
            GetCurrentProcess(),
            &mut start,
            &mut end,
            &mut kernel,
            &mut user,
        )
    } == 0
    {
        return None;
    }
    Some(ProcessStamp {
        pid: std::process::id(),
        created: (u64::from(start.dwHighDateTime) << 32) | u64::from(start.dwLowDateTime),
        insert_id: new_uuid(),
    })
}

struct Handle(EVT_HANDLE);
impl Drop for Handle {
    fn drop(&mut self) {
        if self.0 != 0 {
            // SAFETY: this wrapper owns the event handle.
            unsafe {
                EvtClose(self.0);
            }
        }
    }
}

pub(super) fn previous(stamp: &ProcessStamp, version: &str) -> Option<Event> {
    let exe = std::env::current_exe().ok()?;
    let path = exe.to_str()?;
    let path = path.strip_prefix(r"\\?\").unwrap_or(path);
    // A double quote cannot occur in a Windows path.
    if path.contains('"') {
        return None;
    }
    let query = wide(format!(
        r#"*[System[Provider[@Name='Application Error'] and EventID=1000 and TimeCreated[timediff(@SystemTime) <= 432000000]] and EventData[Data[@Name='AppPath']="{path}"]]"#
    ));
    let fields = ["ProcessId", "ProcessCreationTime", "ExceptionCode"]
        .map(|name| wide(format!("Event/EventData/Data[@Name='{name}']")));
    let pointers = fields.each_ref().map(|s| s.as_ptr());
    // SAFETY: channel, query and selectors are terminated and live across the calls.
    let events = Handle(unsafe {
        EvtQuery(
            0,
            wide("Application").as_ptr(),
            query.as_ptr(),
            EvtQueryChannelPath | EvtQueryReverseDirection,
        )
    });
    if events.0 == 0 {
        return None;
    }
    let context =
        Handle(unsafe { EvtCreateRenderContext(3, pointers.as_ptr(), EvtRenderContextValues) });
    if context.0 == 0 {
        return None;
    }
    for _ in 0..8 {
        let mut event = Handle(0);
        let mut count = 0;
        // SAFETY: one writable event slot and a live query, bounded wait.
        if unsafe { EvtNext(events.0, 1, &mut event.0, 250, 0, &mut count) } == 0 || count != 1 {
            break;
        }
        let mut buffer = [EVT_VARIANT::default(); 64];
        let mut used = 0;
        // SAFETY: the buffer is aligned for EVT_VARIANT; the size passed is in bytes.
        if unsafe {
            EvtRender(
                context.0,
                event.0,
                EvtRenderEventValues,
                std::mem::size_of_val(&buffer) as u32,
                buffer.as_mut_ptr().cast(),
                &mut used,
                &mut count,
            )
        } == 0
            || count != 3
        {
            continue;
        }
        let number = |index: usize| -> Option<u64> {
            let v = &buffer[index];
            // SAFETY: inspect only the union member selected by the exact, non-array type.
            unsafe {
                if v.Type as i32 == EvtVarTypeUInt32 || v.Type as i32 == EvtVarTypeHexInt32 {
                    return Some(v.Anonymous.UInt32Val.into());
                }
                if v.Type as i32 == EvtVarTypeUInt64 || v.Type as i32 == EvtVarTypeHexInt64 {
                    return Some(v.Anonymous.UInt64Val);
                }
                if v.Type as i32 == EvtVarTypeString {
                    let p = v.Anonymous.StringVal;
                    // EvtRender stores strings in this buffer. Reject a missing terminator.
                    let start = buffer.as_ptr() as usize;
                    let offset = (p as usize).checked_sub(start)?;
                    if !offset.is_multiple_of(2) {
                        return None;
                    }
                    let len = (used as usize)
                        .min(std::mem::size_of_val(&buffer))
                        .checked_sub(offset)?
                        / 2;
                    let words = std::slice::from_raw_parts(p, len.min(20));
                    let s =
                        String::from_utf16(&words[..words.iter().position(|w| *w == 0)?]).ok()?;
                    return u64::from_str_radix(s.trim_start_matches("0x"), 16).ok();
                }
            }
            None
        };
        if let (Some(pid), Some(created), Some(code)) = (number(0), number(1), number(2))
            && let Some(crash) = stamp.diagnostic(pid, created, code, version)
        {
            return Some(crash);
        }
    }
    None
}
