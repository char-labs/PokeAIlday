//! WinHTTP on a worker, 10 s at each step unless asked otherwise, no cookies. The update check (docs/specs/2026-12-13-windows-settings.md)
//! is a plain GET of the release feed with no user or device data, at most `update::MAX_BYTES`; analytics
//! (docs/specs/2026-12-14-windows-analytics.md) POSTs its JSON batches; the GitHub
//! profile pet (docs/specs/2026-12-23-windows-github-profile-pet.md) talks to GitHub once the user connected it.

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

/// One request. `headers` are `Name: value\r\n` lines.
pub struct Call<'a> {
    pub verb: &'a str,
    pub host: &'a str,
    pub port: u16,
    pub secure: bool,
    pub path: &'a str,
    pub headers: &'a str,
    pub body: &'a [u8],
    /// For each step: resolving, connecting, sending, receiving.
    pub timeout_ms: i32,
    pub max_bytes: usize,
}

impl Default for Call<'_> {
    fn default() -> Self {
        Call {
            verb: "GET",
            host: "",
            port: INTERNET_DEFAULT_HTTPS_PORT,
            secure: true,
            path: "/",
            headers: "",
            body: &[],
            timeout_ms: 10_000,
            max_bytes: pokeailday::update::MAX_BYTES,
        }
    }
}

/// The body of `https://{host}{path}` when it answers 200; None on any failure.
pub fn get(host: &str, path: &str) -> Option<Vec<u8>> {
    ok(&Call {
        host,
        path,
        ..Call::default()
    })
}

/// POSTs a JSON `body` to `{host}:{port}{path}`; the reply body when it answers 200.
pub fn post_json(host: &str, port: u16, secure: bool, path: &str, body: &[u8]) -> Option<Vec<u8>> {
    ok(&Call {
        verb: "POST",
        host,
        port,
        secure,
        path,
        headers: "Content-Type: application/json\r\n",
        body,
        ..Call::default()
    })
}

fn ok(call: &Call) -> Option<Vec<u8>> {
    send(call).filter(|(s, _)| *s == 200).map(|(_, body)| body)
}

/// The answer's status and body; None when none came or it is over `max_bytes`.
pub fn send(call: &Call) -> Option<(u32, Vec<u8>)> {
    let (agent, host) = (wide("PokeAIlday"), wide(call.host));
    let (verb, path, headers) = (wide(call.verb), wide(call.path), wide(call.headers));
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
        WinHttpSetTimeouts(
            session.0,
            call.timeout_ms,
            call.timeout_ms,
            call.timeout_ms,
            call.timeout_ms,
        );
        let connection = Handle(WinHttpConnect(session.0, host.as_ptr(), call.port, 0));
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
            if call.secure { WINHTTP_FLAG_SECURE } else { 0 },
        ));
        let (header, header_len) = if call.headers.is_empty() {
            (std::ptr::null(), 0)
        } else {
            (headers.as_ptr(), u32::MAX)
        };
        let (data, len) = if call.body.is_empty() {
            (std::ptr::null(), 0)
        } else {
            (call.body.as_ptr().cast(), call.body.len() as u32)
        };
        if request.0.is_null()
            || WinHttpSendRequest(request.0, header, header_len, data, len, len, 0) == 0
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
                return Some((status, body));
            }
            body.extend_from_slice(&chunk[..read as usize]);
            if body.len() > call.max_bytes {
                return None;
            }
        }
    }
}
