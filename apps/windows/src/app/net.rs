//! The update check's one request (docs/specs/2026-12-13-windows-settings.md): WinHTTP on a worker, a plain GET of
//! the release feed with no cookies, user or device data, at most `update::MAX_BYTES`, 10 s at each step.

use super::wide;
use windows_sys::Win32::Networking::WinHttp::*;

/// A WinHTTP handle closed when dropped.
struct Handle(*mut core::ffi::c_void);

impl Drop for Handle {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: a handle WinHTTP returned and nothing else closes.
            unsafe { WinHttpCloseHandle(self.0) };
        }
    }
}

/// The body of `https://{host}{path}` when it answers 200; None on any failure.
pub fn get(host: &str, path: &str) -> Option<Vec<u8>> {
    let (agent, host, verb, path) = (wide("PokeAIlday"), wide(host), wide("GET"), wide(path));
    // SAFETY: WinHTTP calls on our own strings and handles; each handle closes when its guard drops.
    unsafe {
        let session = Handle(WinHttpOpen(
            agent.as_ptr(),
            WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
            std::ptr::null(),
            std::ptr::null(),
            0,
        ));
        let session = if session.0.is_null() {
            // Before Windows 8.1 there is no automatic proxy: the system's default one.
            let fallback = Handle(WinHttpOpen(
                agent.as_ptr(),
                WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                std::ptr::null(),
                std::ptr::null(),
                0,
            ));
            if fallback.0.is_null() {
                return None;
            }
            fallback
        } else {
            session
        };
        WinHttpSetTimeouts(session.0, 10_000, 10_000, 10_000, 10_000);
        let connection = Handle(WinHttpConnect(
            session.0,
            host.as_ptr(),
            INTERNET_DEFAULT_HTTPS_PORT,
            0,
        ));
        if connection.0.is_null() {
            return None;
        }
        let request = Handle(WinHttpOpenRequest(
            connection.0,
            verb.as_ptr(),
            path.as_ptr(),
            std::ptr::null(),
            std::ptr::null(),
            std::ptr::null(),
            WINHTTP_FLAG_SECURE,
        ));
        if request.0.is_null()
            || WinHttpSendRequest(request.0, std::ptr::null(), 0, std::ptr::null(), 0, 0, 0) == 0
            || WinHttpReceiveResponse(request.0, std::ptr::null_mut()) == 0
        {
            return None;
        }
        let (mut status, mut size) = (0u32, 4u32);
        if WinHttpQueryHeaders(
            request.0,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            std::ptr::null(),
            (&raw mut status).cast(),
            &mut size,
            std::ptr::null_mut(),
        ) == 0
            || status != 200
        {
            return None;
        }
        let mut body = Vec::new();
        let mut chunk = [0u8; 8192];
        loop {
            let mut read = 0u32;
            if WinHttpReadData(
                request.0,
                chunk.as_mut_ptr().cast(),
                chunk.len() as u32,
                &mut read,
            ) == 0
            {
                return None;
            }
            if read == 0 {
                return Some(body);
            }
            body.extend_from_slice(&chunk[..read as usize]);
            if body.len() > pokeailday::update::MAX_BYTES {
                return None;
            }
        }
    }
}
